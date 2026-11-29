class_name BuildPiece
extends RigidBody3D
## One timber piece placed in the world (a beam, plank or post).
##
## While building, the piece is "frozen" (it never moves), so the player can
## walk on it. Later the structure simulation can un-freeze it.
##
## Origin: beams and planks have their origin in the CENTRE of the piece.
## Posts have their origin at the BOTTOM centre (so a post's position is
## where it is driven into the ground).
##
## Orientation: "tall" keeps the model as it is. "flat" turns the piece 90
## degrees around its long axis, so the short side faces up. A beam is
## stronger tall (more material far from the bending axis).

## "tall" or "flat".
const TALL: String = "tall"
const FLAT: String = "flat"

## Collision layers (named in project.godot): 1 terrain, 2 pieces, 3 cart, 4 player.
const LAYER_PIECES: int = 2
## A piece collides with terrain (1), other pieces (2), the cart (4) and the player (8).
const MASK_PIECES: int = 1 | 2 | 4 | 8

## Which piece this is, e.g. "beam_4m" (see PieceCatalog).
var piece_id: String = ""
var kind: PieceCatalog.Kind = PieceCatalog.Kind.BEAM
var orientation: String = TALL
## Posts only: how deep the bottom is buried below the ground, in metres.
var driven_depth: float = 0.0


## Builds the visual and the collision shape. Call it once, right after
## creating the piece (before or after adding it to the scene).
func setup(p_piece_id: String, p_orientation: String = TALL) -> void:
	piece_id = p_piece_id
	kind = PieceCatalog.get_kind(piece_id)
	orientation = p_orientation

	# Frozen static: the piece does not fall or move, but still blocks the player.
	freeze = true
	freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	collision_layer = LAYER_PIECES
	collision_mask = MASK_PIECES
	add_to_group("build_pieces")

	var size: Vector3 = PieceCatalog.get_size(piece_id)
	var volume: float
	var shape_offset := Vector3.ZERO
	var collision := CollisionShape3D.new()
	collision.name = "CollisionShape3D"
	if kind == PieceCatalog.Kind.POST:
		var cylinder := CylinderShape3D.new()
		cylinder.radius = size.x / 2.0
		cylinder.height = size.y
		collision.shape = cylinder
		# The post's origin is at its bottom, so lift the shape by half its height.
		shape_offset = Vector3(0.0, size.y / 2.0, 0.0)
		volume = PI * cylinder.radius * cylinder.radius * size.y
	else:
		var box := BoxShape3D.new()
		box.size = size
		collision.shape = box
		volume = size.x * size.y * size.z
	collision.position = shape_offset
	add_child(collision)

	# Mass = volume x density (m³ x kg/m³ = kg).
	mass = volume * PieceCatalog.TIMBER_DENSITY

	var scene: PackedScene = load(PieceCatalog.get_glb_path(piece_id))
	var visual: Node = scene.instantiate()
	visual.name = "Visual"
	add_child(visual)


## The cross-section as seen from the side of the bridge (the vertical plane
## that contains the piece's long axis): x = width b, y = height h, in metres.
## A tall beam is 0.1 wide and 0.2 high; a flat one is 0.2 wide and 0.1 high.
## (Bending stiffness grows with b x h³, which is why tall is stronger.)
func get_section() -> Vector2:
	var size: Vector3 = PieceCatalog.get_size(piece_id)
	if orientation == FLAT:
		return Vector2(size.y, size.z)
	return Vector2(size.z, size.y)


## The two ends of the centre line, in world space.
## Beams/planks: along the piece's local X axis. Posts: bottom and top.
func get_endpoints() -> Array[Vector3]:
	var size: Vector3 = PieceCatalog.get_size(piece_id)
	if kind == PieceCatalog.Kind.POST:
		return [global_position, global_position + global_basis.y * size.y]
	var half: Vector3 = global_basis.x * (size.x / 2.0)
	return [global_position - half, global_position + half]


## Turns this piece into plain data for the StructureSolver.
## `member_id` is any number that is unique among the members you build.
## Beams and planks: the centre line and the side-view section (see
## get_section). Posts: bottom and top, with the plan-view section.
## A post counts as "driven" (a real support) when it is buried 0.5 m or more.
func to_member(member_id: int) -> StructMember:
	var ends: Array[Vector3] = get_endpoints()
	var section: Vector2 = get_section()
	if kind == PieceCatalog.Kind.POST:
		var size: Vector3 = PieceCatalog.get_size(piece_id)
		section = Vector2(size.x, size.z)
	var member: StructMember = StructMember.create(
			kind as StructMember.Kind, member_id, ends[0], ends[1],
			section.x, section.y, driven_depth >= 0.5)
	member.mass = mass
	return member
