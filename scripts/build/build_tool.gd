class_name BuildTool
extends Node3D
## Lets the player place and remove timber pieces in first person.
##
## How it works, once per physics frame:
##   1. Shoot a ray from the camera (up to REACH metres) to find what we aim at.
##   2. compute_placement() turns that hit into a snapped position + rotation.
##   3. A see-through "ghost" copy of the piece is shown there, green if the
##      piece can be placed and red if not.
## Input (see project.godot): 1-6 pick a piece, R rotates (Shift+R: small
## steps), F flips a beam tall/flat, mouse wheel raises/lowers the top of a post,
## "interact" (E / left mouse) places, "remove_piece" (X / right mouse) removes.

## Fired whenever something the HUD shows has changed.
signal changed
## Fired when a piece is placed or removed.
signal pieces_changed

## How far from the camera we can build or remove, in metres.
const REACH: float = 4.0
## Positions snap to this grid in X and Z, in metres.
const GRID: float = 0.1
## A post is always buried at least this deep, in metres.
const MIN_EMBED: float = 0.5
## The mouse wheel moves a post's top by this much, within +-POST_OFFSET_MAX.
const POST_OFFSET_STEP: float = 0.1
const POST_OFFSET_MAX: float = 1.0
## Only surfaces facing up (normal.y above this) can be built on.
const MIN_UP_NORMAL: float = 0.7
## Beams and planks look for support this far above the aimed point, in metres.
const SUPPORT_RISE: float = 0.6
## Distance between the down-rays that look for support along a beam, in metres.
const SUPPORT_STEP: float = 0.25
## The overlap test uses a shape this much smaller (in total, per dimension),
## so pieces that merely touch are not counted as overlapping.
const OVERLAP_SHRINK: float = 0.02
const GHOST_OK: Color = Color(0.2, 1.0, 0.3, 0.45)
const GHOST_BAD: Color = Color(1.0, 0.2, 0.2, 0.45)

## The player (used to find the camera and to ignore the player in queries).
@export var player: Player
## The node new pieces are added to (the "BuildPieces" group node).
@export var build_pieces: Node3D

## Index into PieceCatalog.ORDER of the selected piece.
var selected_index: int = 0
## "tall" or "flat" (only beams can be flat).
var orientation: String = BuildPiece.TALL
## Height of the bridge deck (the bank ground), read from RiverInfo.
var deck_level: float = 0.0
## Mouse wheel offset of the post top relative to deck_level, in metres.
var post_top_offset: float = 0.0
## Set by compute_placement for posts: how deep the post is buried, in metres.
var last_post_embed: float = 0.0
## When false the tool does nothing and the ghost is hidden (cutscenes, tests).
var build_enabled: bool = true
## Piece id -> how many are left.
var inventory: Dictionary = PieceCatalog.make_inventory()
## Short sentence for the HUD, e.g. "Ready" or "Blocked by another piece".
var status_text: String = ""

# Rotation (degrees around Y) is remembered per piece, so planks keep running
# across the bridge when you switch away and back.
var _yaw_by_piece: Dictionary = {"plank": 90.0}
var _ghost: Node3D
var _ghost_material: StandardMaterial3D
var _aimed_hit: Dictionary = {}
var _can_place: bool = false
# What the ghost was last computed for. If it is the same, we skip the work.
var _last_key: Array = []
# One overlap query, reused every time (only the shape and position change).
var _overlap_query: PhysicsShapeQueryParameters3D
# Collision shapes by piece id: {shape: Shape3D, offset: Vector3}.
var _overlap_shapes: Dictionary = {}


func _ready() -> void:
	deck_level = float(RiverInfo.load_info()["ground_level"])
	_ghost_material = StandardMaterial3D.new()
	_ghost_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ghost_material.albedo_color = GHOST_OK
	# The overlap test only cares about other pieces and the player.
	_overlap_query = PhysicsShapeQueryParameters3D.new()
	_overlap_query.collision_mask = Layers.PIECES | Layers.PLAYER
	_rebuild_ghost()
	changed.emit()


# ---------------------------------------------------------------- input ----

func _unhandled_input(event: InputEvent) -> void:
	# Do nothing while the mouse is free (menus, or the click that recaptures it).
	if not build_enabled or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	for i: int in PieceCatalog.ORDER.size():
		if event.is_action_pressed("select_piece_%d" % (i + 1)):
			select_piece(i)
			return
	if event.is_action_pressed("rotate_piece"):
		rotate_piece(15.0 if Input.is_key_pressed(KEY_SHIFT) else 90.0)
	elif event.is_action_pressed("flip_piece"):
		flip_piece()
	elif event.is_action_pressed("drive_deeper"):
		change_post_offset(-POST_OFFSET_STEP)
	elif event.is_action_pressed("drive_shallower"):
		change_post_offset(POST_OFFSET_STEP)
	elif event.is_action_pressed("interact"):
		place_current()
	elif event.is_action_pressed("remove_piece"):
		remove_aimed()


# --------------------------------------------------------- state changes ----

func get_selected_id() -> String:
	return PieceCatalog.ORDER[selected_index]


func get_yaw_deg() -> float:
	return _yaw_by_piece.get(get_selected_id(), 0.0)


## Only beams can lie flat. Planks and posts are always "tall".
func get_orientation() -> String:
	if PieceCatalog.get_kind(get_selected_id()) == PieceCatalog.Kind.BEAM:
		return orientation
	return BuildPiece.TALL


func select_piece(index: int) -> void:
	selected_index = clampi(index, 0, PieceCatalog.ORDER.size() - 1)
	_rebuild_ghost()
	changed.emit()


func rotate_piece(degrees: float) -> void:
	_yaw_by_piece[get_selected_id()] = fposmod(get_yaw_deg() + degrees, 360.0)
	changed.emit()


func flip_piece() -> void:
	orientation = BuildPiece.FLAT if orientation == BuildPiece.TALL else BuildPiece.TALL
	changed.emit()


## Mouse wheel: positive = the next post's top is higher than the deck.
func change_post_offset(delta: float) -> void:
	post_top_offset = snappedf(clampf(post_top_offset + delta, -POST_OFFSET_MAX, POST_OFFSET_MAX), 0.01)
	changed.emit()


## Turn building on or off. Off hides the ghost and ignores input.
func set_build_enabled(enabled: bool) -> void:
	build_enabled = enabled
	if not enabled and _ghost != null:
		_ghost.visible = false
	_can_place = false
	_aimed_hit = {}
	_last_key = []
	status_text = "" if enabled else "Test running"
	changed.emit()


## All pieces currently placed.
func get_pieces() -> Array[BuildPiece]:
	var result: Array[BuildPiece] = []
	for child: Node in build_pieces.get_children():
		if child is BuildPiece:
			result.append(child)
	return result


# -------------------------------------------------------------- ghost ------

func _physics_process(_delta: float) -> void:
	if player == null:
		return
	if not build_enabled:
		_ghost.visible = false
		return
	_aimed_hit = _cast_from_camera()
	if _aimed_hit.is_empty():
		_ghost.visible = false
		_can_place = false
		_last_key = []
		_set_status("Aim at the ground or a piece (reach %d m)" % int(REACH))
		return

	# Same aim, same piece, same turn as last frame: nothing to recompute.
	var key: Array = [_aimed_hit["position"], _aimed_hit["normal"],
			(_aimed_hit["collider"] as Object).get_instance_id(), selected_index,
			get_yaw_deg(), get_orientation(), post_top_offset]
	if key == _last_key:
		return
	_last_key = key

	var xform: Transform3D = compute_placement(
			_aimed_hit["position"], _aimed_hit["normal"], _aimed_hit["collider"])
	_ghost.visible = true
	_ghost.global_transform = xform
	var reason: String = get_block_reason(xform)
	# Only surfaces that face up can carry a piece (no floating pieces on walls).
	if reason.is_empty() and _aimed_hit["normal"].y <= MIN_UP_NORMAL:
		reason = "Aim at the top of a surface"
	_can_place = reason.is_empty()
	_ghost_material.albedo_color = GHOST_OK if _can_place else GHOST_BAD
	_set_status("Ready: click to place" if _can_place else reason)


func _set_status(text: String) -> void:
	if text != status_text:
		status_text = text
		changed.emit()


## Replace the ghost with a copy of the selected piece's model.
func _rebuild_ghost() -> void:
	if _ghost != null:
		_ghost.queue_free()
	_ghost = Node3D.new()
	_ghost.name = "Ghost"
	_ghost.visible = false
	# Top level: the ghost uses world coordinates, whatever our own transform.
	_ghost.top_level = true
	add_child(_ghost)
	var scene: PackedScene = load(PieceCatalog.get_glb_path(get_selected_id()))
	var model: Node = scene.instantiate()
	_ghost.add_child(model)
	for node: Node in model.find_children("*", "MeshInstance3D", true, false):
		(node as MeshInstance3D).material_override = _ghost_material
		(node as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Ray from the camera, REACH metres long. Ignores the player's own body.
## The ghost has no collision, so it can never be hit.
func _cast_from_camera() -> Dictionary:
	var camera: Camera3D = player.get_viewport().get_camera_3d()
	if camera == null:
		return {}
	var from: Vector3 = camera.global_position
	var to: Vector3 = from - camera.global_basis.z * REACH
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.exclude = [player.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query)


# ------------------------------------------------------------ snapping -----

## The rotation of the selected piece: yaw around Y, then (if flat) a 90 degree
## roll around the piece's own long axis (X).
func _piece_basis() -> Basis:
	var basis := Basis(Vector3.UP, deg_to_rad(get_yaw_deg()))
	if get_orientation() == BuildPiece.FLAT:
		basis = basis * Basis(Vector3.RIGHT, PI / 2.0)
	return basis


## Turns "the ray hit this point" into the transform (origin + rotation) of
## the selected piece. The rules, in order:
##   1. X and Z snap to a 0.1 m grid.
##   2. Posts "auto-level": the TOP goes to deck_level (+ the mouse wheel
##      offset), so every post ends up the same height. The bottom is then
##      buried in the ground (or riverbed). If that would bury it less than
##      MIN_EMBED (aiming at high ground), it is pushed down to MIN_EMBED.
##      A post aimed at the top of another piece just stands on it.
##   3. Beams and planks rest on the HIGHEST support under them (see
##      _support_height), so they sit on a bank instead of sinking into it.
##   4. A beam or plank aimed at the top of a post sits exactly on the post top
##      and is centred over the post across its width.
## Posts have their origin at the bottom; other pieces at the centre.
func compute_placement(hit_position: Vector3, hit_normal: Vector3,
		hit_collider: Object) -> Transform3D:
	var id: String = get_selected_id()
	var kind: PieceCatalog.Kind = PieceCatalog.get_kind(id)
	var basis: Basis = _piece_basis()
	var size: Vector3 = PieceCatalog.get_size(id)
	var hit_piece := hit_collider as BuildPiece

	# Rule 1: grid snap.
	var pos := Vector3(snappedf(hit_position.x, GRID), 0.0, snappedf(hit_position.z, GRID))

	if kind == PieceCatalog.Kind.POST:
		# Rule 2.
		if hit_piece != null:
			last_post_embed = 0.0
			pos.y = hit_position.y
		else:
			var bottom_y: float = deck_level + post_top_offset - size.y
			bottom_y = minf(bottom_y, hit_position.y - MIN_EMBED)
			last_post_embed = hit_position.y - bottom_y
			pos.y = bottom_y
		return Transform3D(basis, pos)

	# Rule 4 (first, because it moves the piece sideways): landing on a post top.
	var bottom_y: float = hit_position.y
	var post_top_y: float = -INF
	if hit_piece != null and hit_piece.kind == PieceCatalog.Kind.POST and hit_normal.y > 0.9:
		post_top_y = hit_piece.global_position.y + PieceCatalog.get_size(hit_piece.piece_id).y
		# Slide the piece sideways (across its length) until the post is in the middle.
		var across: Vector3 = basis.x.cross(Vector3.UP).normalized()
		var to_post: Vector3 = hit_piece.global_position - pos
		to_post.y = 0.0
		pos += across * across.dot(to_post)

	# Rule 3: rest on the highest support under the piece.
	bottom_y = maxf(_support_height(pos, basis.x, size.x, hit_position.y), post_top_y)

	# Beams and planks: origin is the centre, so go up half the height.
	var section_h: float = size.y if get_orientation() == BuildPiece.TALL else size.z
	pos.y = bottom_y + section_h / 2.0
	return Transform3D(basis, pos)


## Height of the highest support under a piece, found by shooting short rays
## downwards every SUPPORT_STEP metres along its centre line. Each ray starts
## SUPPORT_RISE above the aimed height, so a bank rising along the beam is
## noticed. Only up-facing surfaces count. Falls back to `fallback_y`.
func _support_height(centre: Vector3, long_axis: Vector3, length: float,
		fallback_y: float) -> float:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var best: float = -INF
	var steps: int = ceili(length / SUPPORT_STEP)
	for i: int in steps + 1:
		var along: float = -length / 2.0 + length * float(i) / float(steps)
		var point: Vector3 = centre + long_axis * along
		var from := Vector3(point.x, fallback_y + SUPPORT_RISE, point.z)
		var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 6.0)
		if player != null:
			query.exclude = [player.get_rid()]
		var hit: Dictionary = space.intersect_ray(query)
		if not hit.is_empty() and hit["normal"].y > MIN_UP_NORMAL:
			best = maxf(best, hit["position"].y)
	return best if best > -INF else fallback_y


## Empty string when the piece can be placed, otherwise the reason why not.
func get_block_reason(xform: Transform3D) -> String:
	var id: String = get_selected_id()
	if inventory.get(id, 0) <= 0:
		return "None left: %s" % PieceCatalog.get_display_name(id)
	if _overlaps_something(id, xform):
		return "Blocked: overlaps a piece or you"
	return ""


## True if the piece would overlap another BuildPiece or the player.
## We ignore the terrain on purpose: posts are SUPPOSED to be pushed into the
## ground, and a beam lying on a slope would otherwise often be "blocked".
func _overlaps_something(id: String, xform: Transform3D) -> bool:
	if not _overlap_shapes.has(id):
		_overlap_shapes[id] = _make_overlap_shape(id)
	var entry: Dictionary = _overlap_shapes[id]
	_overlap_query.shape = entry["shape"]
	_overlap_query.transform = xform * Transform3D(Basis.IDENTITY, entry["offset"])
	var hits: Array[Dictionary] = get_world_3d().direct_space_state.intersect_shape(_overlap_query, 16)
	for hit: Dictionary in hits:
		var collider: Object = hit["collider"]
		if collider is BuildPiece or collider is Player:
			return true
	return false


## The (slightly shrunk) shape used to test a piece for overlaps, made once
## per piece id. Returns {shape, offset}.
func _make_overlap_shape(id: String) -> Dictionary:
	var size: Vector3 = PieceCatalog.get_size(id)
	if PieceCatalog.get_kind(id) == PieceCatalog.Kind.POST:
		var cylinder := CylinderShape3D.new()
		cylinder.radius = size.x / 2.0 - OVERLAP_SHRINK / 2.0
		cylinder.height = size.y - OVERLAP_SHRINK
		return {"shape": cylinder, "offset": Vector3(0.0, size.y / 2.0, 0.0)}
	var box := BoxShape3D.new()
	box.size = size - Vector3.ONE * OVERLAP_SHRINK
	return {"shape": box, "offset": Vector3.ZERO}


# --------------------------------------------------- place and remove ------

## Place the selected piece where the ghost is (if allowed).
func place_current() -> void:
	if _aimed_hit.is_empty() or not _can_place:
		return
	var collider: Object = _aimed_hit["collider"]
	if not is_instance_valid(collider):
		return
	# Check again with the CURRENT aim, turn and flip: the player may have
	# pressed R or F since the ghost was last updated.
	var xform: Transform3D = compute_placement(
			_aimed_hit["position"], _aimed_hit["normal"], collider)
	if not get_block_reason(xform).is_empty() or _aimed_hit["normal"].y <= MIN_UP_NORMAL:
		return
	var depth: float = 0.0
	if PieceCatalog.get_kind(get_selected_id()) == PieceCatalog.Kind.POST:
		depth = last_post_embed
	place_piece_at(get_selected_id(), xform.origin, get_yaw_deg(), get_orientation(), depth)


## Creates a piece at `position` (its origin, see BuildPiece) and takes one
## from the inventory. Returns null if none are left. Does no overlap check.
func place_piece_at(piece_id: String, position: Vector3, yaw_deg: float,
		piece_orientation: String, depth: float = 0.0) -> BuildPiece:
	if inventory.get(piece_id, 0) <= 0:
		return null
	var piece := BuildPiece.new()
	piece.setup(piece_id, piece_orientation)
	piece.driven_depth = depth
	build_pieces.add_child(piece)
	var basis := Basis(Vector3.UP, deg_to_rad(yaw_deg))
	if piece_orientation == BuildPiece.FLAT:
		basis = basis * Basis(Vector3.RIGHT, PI / 2.0)
	piece.global_transform = Transform3D(basis, position)
	inventory[piece_id] -= 1
	_last_key = []  # the world changed: recompute the ghost
	changed.emit()
	pieces_changed.emit()
	return piece


## Remove the piece we are aiming at and give it back to the inventory.
func remove_aimed() -> void:
	var collider: Object = _aimed_hit.get("collider")
	if collider != null and is_instance_valid(collider) and collider is BuildPiece:
		remove_piece(collider as BuildPiece)


## `removed` is a Variant so that passing a piece that was already freed
## is harmless (a typed BuildPiece parameter would make GDScript raise an error).
func remove_piece(removed: Variant) -> void:
	# Removing twice (or removing something already gone) must do nothing.
	if not is_instance_valid(removed) or not removed is BuildPiece:
		return
	var piece: BuildPiece = removed
	if piece.get_parent() == null:
		return
	inventory[piece.piece_id] += 1
	# The aimed piece is going away: forget it so nothing uses it again.
	_aimed_hit = {}
	_can_place = false
	_last_key = []
	# Take it out of the tree at once so queries stop seeing it this frame.
	piece.get_parent().remove_child(piece)
	piece.queue_free()
	changed.emit()
	pieces_changed.emit()
