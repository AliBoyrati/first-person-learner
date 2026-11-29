class_name BridgeTest
extends Node3D
## Runs the bridge test: a loaded ox cart drives over the player's bridge.
##
## The flow, in plain steps:
##   1. BUILDING: the player places pieces (BuildTool does that).
##   2. start_test(): building is switched off, every piece becomes a
##      StructMember for the StructureSolver, pieces without support fall,
##      and the cart appears on the west bank.
##   3. RUNNING: every physics frame we ask "which wheels are on the bridge?",
##      hand those wheel loads to the solver, and draw the bending it reports
##      (exaggerated, see shaders/beam_bend.gdshader). A piece whose stress
##      goes over 100% of the wood's strength snaps into two halves, and
##      anything that lost its support falls.
##   4. FINISHED: success (the cart reaches the east bank) or failure (a piece
##      broke, the cart fell in the river, or time ran out). A result panel
##      explains what happened. reset() puts the player's design back.
##
## The solver is only math. Everything that touches the scene lives here.

## Fired when the test ends. `message` is the text shown on the result panel.
signal result_ready(success: bool, message: String)
## Fired whenever the state changes (HUD refresh).
signal state_changed

enum State { BUILDING, RUNNING, FINISHED }

const CART_SCENE: PackedScene = preload("res://scenes/mission/ox_cart.tscn")
const BEND_SHADER: Shader = preload("res://shaders/beam_bend.gdshader")

## Where the cart starts: on the west path, axle height above the ground.
const CART_START: Vector3 = Vector3(-12.0, 0.6, 0.0)
## Loaded cart mass, kg.
const CART_MASS: float = 1500.0
## The test is won when the cart centre passes this X while still on the deck.
const TARGET_X: float = 8.0
## Cart centre below this height means it is on the deck or bank, m.
const DECK_MIN_Y: float = -0.3
## Cart centre below this height means it fell into the river, m.
const RIVER_Y: float = -0.6
## Give up after this many seconds ("cart got stuck").
const TIMEOUT: float = 40.0
## After the outcome is known we let the physics play on for a moment, so the
## player can watch the collapse before the panel appears, seconds.
const OUTCOME_DELAY: float = 2.5
## Bending is drawn this many times bigger than it really is.
const EXAGGERATION: float = 20.0

@export var build_tool: BuildTool
@export var player: Player
## The red button on the signpost (found by aiming at it and pressing E).
@export var test_button: Node
@export var result_panel: ResultPanel

var state: State = State.BUILDING
var stress_view: bool = false
## The largest stress seen during this test (1.0 = at the wood's limit).
var peak_utilization: float = 0.0
## Short description of the piece that had the peak, e.g. "beam 4 m, tall".
var peak_description: String = ""
## Stress in the most recent solver run.
var current_utilization: float = 0.0
var cart: OxCart
## Time and result of the last test, for scripts and tests.
var elapsed: float = 0.0
var last_success: bool = false
var last_message: String = ""
## Solver timing (milliseconds per run).
var solver_ms_total: float = 0.0
var solver_ms_max: float = 0.0
var solver_runs: int = 0

var _solver: StructureSolver
var _members: Array[StructMember] = []
var _member_by_id: Dictionary = {}  # member id -> StructMember
var _piece_by_id: Dictionary = {}  # member id -> BuildPiece
var _saved_transforms: Dictionary = {}  # BuildPiece -> Transform3D
var _broken: Dictionary = {}  # BuildPiece -> true (replaced by halves)
var _debris: Node3D
var _bend_materials: Dictionary = {}  # piece id -> ShaderMaterial
var _height_cache: Dictionary = {}  # Vector2i -> terrain height
var _meshes: Dictionary = {}  # BuildPiece -> Array[MeshInstance3D], found once
var _last_bend: Dictionary = {}  # BuildPiece -> Vector3(deflection, drop, utilization)
var _failure_message: String = ""
var _outcome_known: bool = false
var _outcome_timer: float = 0.0
var _outcome_success: bool = false
var _outcome_message: String = ""


func _ready() -> void:
	_debris = Node3D.new()
	_debris.name = "Debris"
	add_child(_debris)
	if result_panel != null:
		result_panel.reset_requested.connect(reset)


# ---------------------------------------------------------------- input ----

## _input runs before the BuildTool's input, so the red button can take "E"
## before the tool would try to place a piece.
##
## Keys: Enter, F9 and F10 only work while building. R is "rotate" while
## building, but "reset" while the result panel shows (project.godot gives the
## same key to both actions; the state decides which one acts). Backspace
## stops a running test.
func _input(event: InputEvent) -> void:
	# Typing into a text box must not trigger game keys.
	var focused: Control = get_viewport().gui_get_focus_owner()
	if focused is LineEdit or focused is TextEdit:
		return
	if event.is_action_pressed("toggle_stress_view"):
		set_stress_view(not stress_view)
	elif state == State.BUILDING:
		if event.is_action_pressed("start_test"):
			start_test()
		elif event.is_action_pressed("load_demo_bridge"):
			load_demo(true)
		elif event.is_action_pressed("load_demo_bad"):
			load_demo(false)
		elif event.is_action_pressed("interact") and _aiming_at_button():
			start_test()
			get_viewport().set_input_as_handled()
	elif state == State.RUNNING and event.is_action_pressed("abort_test"):
		reset()
		get_viewport().set_input_as_handled()
	elif state == State.FINISHED and event.is_action_pressed("reset_test"):
		reset()
		get_viewport().set_input_as_handled()


func _aiming_at_button() -> bool:
	if player == null or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return false
	var collider: Object = player.get_aimed_collider()
	return collider != null and collider == test_button


# ----------------------------------------------------------- start/reset ---

func start_test() -> void:
	if state != State.BUILDING:
		return
	build_tool.set_build_enabled(false)
	_saved_transforms.clear()
	_broken.clear()
	_failure_message = ""
	_outcome_known = false
	_meshes.clear()
	_last_bend.clear()
	peak_utilization = 0.0
	peak_description = ""
	current_utilization = 0.0
	elapsed = 0.0
	solver_ms_total = 0.0
	solver_ms_max = 0.0
	solver_runs = 0

	for piece: BuildPiece in build_tool.get_pieces():
		_saved_transforms[piece] = piece.global_transform
		_meshes[piece] = _find_meshes(piece)
		_apply_bend_material(piece)
	_rebuild_solver()

	cart = CART_SCENE.instantiate() as OxCart
	add_child(cart)
	cart.global_position = CART_START
	state = State.RUNNING
	state_changed.emit()


## Puts everything back the way the player built it.
func reset() -> void:
	if state == State.BUILDING:
		return
	if cart != null:
		cart.queue_free()
		cart = null
	for child: Node in _debris.get_children():
		child.queue_free()
	for piece: BuildPiece in _saved_transforms:
		piece.visible = true
		piece.collision_layer = Layers.PIECES
		piece.collision_mask = Layers.MASK_PIECES
		piece.freeze = true
		piece.linear_velocity = Vector3.ZERO
		piece.angular_velocity = Vector3.ZERO
		piece.global_transform = _saved_transforms[piece]
		for mesh: MeshInstance3D in _meshes[piece]:
			mesh.material_override = null
	_saved_transforms.clear()
	_meshes.clear()
	_last_bend.clear()
	_broken.clear()
	_members.clear()
	_member_by_id.clear()
	_piece_by_id.clear()
	_outcome_known = false
	state = State.BUILDING
	if result_panel != null:
		result_panel.hide_result()
	build_tool.set_build_enabled(true)
	state_changed.emit()


func set_stress_view(on: bool) -> void:
	stress_view = on
	for material: ShaderMaterial in _bend_materials.values():
		material.set_shader_parameter("stress_view", 1.0 if on else 0.0)


# ------------------------------------------------------------- the solver --

## Builds StructMembers from the pieces still standing and finds their
## supports ONCE. Pieces with no support are let go (they fall).
func _rebuild_solver() -> void:
	_members.clear()
	_member_by_id.clear()
	_piece_by_id.clear()
	var next_id: int = 0
	for piece: BuildPiece in _saved_transforms:
		if _broken.has(piece) or not piece.freeze:
			continue
		var member: StructMember = piece.to_member(next_id)
		_members.append(member)
		_member_by_id[next_id] = member
		_piece_by_id[next_id] = piece
		next_id += 1
	_solver = StructureSolver.new()
	_solver.set_members(_members)
	_solver.set_ground_check(_is_ground)
	_solver.build_supports()
	_release_unsupported()


## Anything the solver says does not stand is un-frozen and falls. If that
## changed the structure we rebuild the solver (cheap: a few dozen members).
func _release_unsupported() -> void:
	var released: bool = false
	for member: StructMember in _members:
		if not member.supported:
			_release(_piece_by_id[member.id] as BuildPiece)
			released = true
	if released:
		_rebuild_solver()


func _release(piece: BuildPiece) -> void:
	piece.freeze = false
	_set_bend(piece, 0.0, 0.0, 0.0)


func _is_ground(point: Vector3) -> bool:
	return point.y <= _terrain_height(point.x, point.z)


## Height of the terrain surface at (x, z): a ray from high above, looking
## only at layer 1 and only at the "terrain" group (houses and signs are on
## layer 1 too). Cached, because the ground never changes.
func _terrain_height(x: float, z: float) -> float:
	var key := Vector2i(roundi(x * 100.0), roundi(z * 100.0))
	if _height_cache.has(key):
		return _height_cache[key]
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(
			Vector3(x, 20.0, z), Vector3(x, -20.0, z), Layers.TERRAIN)
	var ignore: Array[RID] = []
	var height: float = -INF
	for attempt: int in 4:
		query.exclude = ignore
		var hit: Dictionary = space.intersect_ray(query)
		if hit.is_empty():
			break
		if (hit["collider"] as Node).is_in_group("terrain"):
			height = (hit["position"] as Vector3).y
			break
		ignore.append(hit["rid"])
	_height_cache[key] = height
	return height


# ----------------------------------------------------------- each frame ----

func _physics_process(delta: float) -> void:
	if state != State.RUNNING:
		return
	elapsed += delta

	if _outcome_known:
		_outcome_timer -= delta
		if _outcome_timer <= 0.0:
			_finish(_outcome_success, _outcome_message)
		return

	_solve_frame()
	if not _outcome_known:
		_check_end_conditions()


## Wheel loads -> solver -> bending, and handle any breakage.
func _solve_frame() -> void:
	var loads: Array[Dictionary] = _bridge_wheel_loads()
	var started: int = Time.get_ticks_usec()
	var result: Dictionary = _solver.solve_loads(loads)
	var spent: float = float(Time.get_ticks_usec() - started) / 1000.0
	solver_ms_total += spent
	solver_ms_max = maxf(solver_ms_max, spent)
	solver_runs += 1

	# Breakage first. A piece that breaks changes who is supported, so we
	# repeat (with the same loads) until nothing more breaks: a cascade.
	var guard: int = 0
	while not (result["failed_ids"] as Array).is_empty() and guard < 10:
		guard += 1
		_track_peak(result)
		_handle_failures(result["failed_ids"] as Array)
		_rebuild_solver()
		result = _solver.solve_loads(loads)
	_track_peak(result)
	_show_bending()


## One load per wheel that is on a BuildPiece, each at that wheel's own spot:
## the wheel's X and Z, and the height of the surface it touches (the solver
## checks that the load is at deck height). Wheels on the ground carry nothing
## the bridge needs to know about.
func _bridge_wheel_loads() -> Array[Dictionary]:
	var force: float = CART_MASS * Timber.GRAVITY / 4.0
	var loads: Array[Dictionary] = []
	var hits: Array[Dictionary] = cart.get_wheel_hits()
	for i: int in hits.size():
		if hits[i]["collider"] is BuildPiece:
			loads.append({"position": hits[i]["position"], "force": force})
	return loads


func _track_peak(result: Dictionary) -> void:
	current_utilization = result["max_utilization"]
	if current_utilization > peak_utilization:
		peak_utilization = current_utilization
		var piece := _piece_by_id.get(result["critical_member_id"]) as BuildPiece
		peak_description = _describe_short(piece) if piece != null else ""


func _handle_failures(failed_ids: Array) -> void:
	# The piece with the highest stress explains the failure to the player.
	var worst: StructMember
	for id: int in failed_ids:
		var member: StructMember = _member_by_id[id]
		if worst == null or member.utilization > worst.utilization:
			worst = member
		var piece: BuildPiece = _piece_by_id[id]
		if piece.kind == PieceCatalog.Kind.POST:
			_release(piece)  # posts just fall over
		else:
			_break_in_two(piece)
			_broken[piece] = true
	if _failure_message.is_empty():
		_failure_message = _failure_text(_piece_by_id[worst.id])
	_begin_outcome(false, _failure_message)


## Replaces a piece with two half-length RigidBody3Ds that fall apart.
func _break_in_two(piece: BuildPiece) -> void:
	var size: Vector3 = PieceCatalog.get_size(piece.piece_id)
	var half_length: float = size.x * 0.5
	var start: Transform3D = piece.global_transform
	piece.visible = false
	piece.collision_layer = 0
	piece.collision_mask = 0
	var glb: PackedScene = load(PieceCatalog.get_glb_path(piece.piece_id))
	for side: float in [-1.0, 1.0]:
		var half := RigidBody3D.new()
		half.collision_layer = Layers.PIECES
		half.collision_mask = Layers.MASK_PIECES
		half.mass = piece.mass * 0.5
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(half_length, size.y, size.z)
		shape.shape = box
		half.add_child(shape)
		# The same model, squeezed to half its length (the texture squeezes too).
		var visual: Node3D = glb.instantiate() as Node3D
		visual.scale = Vector3(0.5, 1.0, 1.0)
		half.add_child(visual)
		_debris.add_child(half)
		half.global_transform = start * Transform3D(
				Basis.IDENTITY, Vector3(side * half_length * 0.5, 0.0, 0.0))
		# A small push: downward, and away from the break.
		var push: Vector3 = start.basis.x * side * 0.4 + Vector3.DOWN * 0.6
		half.apply_central_impulse(push * half.mass)


func _check_end_conditions() -> void:
	var at: Vector3 = cart.global_position
	if at.x >= TARGET_X and at.y > DECK_MIN_Y:
		var text: String = "The bridge held! Peak stress: %d%% of the wood's strength" % roundi(peak_utilization * 100.0)
		if not peak_description.is_empty():
			text += " (%s)" % peak_description
		_begin_outcome(true, text)
	elif at.y < RIVER_Y:
		_begin_outcome(false, "The bridge failed: the cart fell into the river. Tip: every beam must rest on the bank or on a post, and planks must cover the wheel path.")
	elif elapsed > TIMEOUT:
		_begin_outcome(false, "The bridge failed: the cart got stuck. Tip: planks must cover the whole way across, with no big gaps.")


func _begin_outcome(success: bool, message: String) -> void:
	if _outcome_known:
		return  # the first outcome (and its message) stands
	_outcome_known = true
	_outcome_success = success
	_outcome_message = message
	_outcome_timer = OUTCOME_DELAY if not success else 1.0


func _finish(success: bool, message: String) -> void:
	state = State.FINISHED
	last_success = success
	last_message = message
	if cart != null:
		cart.driving = false
	if result_panel != null:
		result_panel.show_result(success, message)
	result_ready.emit(success, message)
	state_changed.emit()


# --------------------------------------------------------------- texts -----

func _describe_short(piece: BuildPiece) -> String:
	if piece.kind == PieceCatalog.Kind.PLANK:
		return "plank"
	if piece.kind == PieceCatalog.Kind.POST:
		# A post is upright: its "length" is its height.
		return "post, %.1f m high" % PieceCatalog.get_size(piece.piece_id).y
	return "beam %d m, %s" % [roundi(PieceCatalog.get_size(piece.piece_id).x), piece.orientation]


func _failure_text(piece: BuildPiece) -> String:
	var length: int = roundi(PieceCatalog.get_size(piece.piece_id).x)
	var what: String = "a plank"
	var tips: PackedStringArray = []
	if piece.kind == PieceCatalog.Kind.BEAM:
		what = "a %d m beam %s" % [length, "laid flat" if piece.orientation == BuildPiece.FLAT else "standing tall"]
		if piece.orientation == BuildPiece.FLAT:
			tips.append("tall side up is twice as strong")
		if length >= 4:
			tips.append("add a post to shorten the span")
		if tips.is_empty():
			tips.append("add a post under it or a second beam beside it")
	elif piece.kind == PieceCatalog.Kind.PLANK:
		tips.append("put the beams closer together so the planks span less")
	else:
		what = "a post"
		tips.append("drive posts at least 0.5 m into the ground")
	return "The bridge failed: %s was overloaded (over 100%% of its strength) and snapped. Tip: %s." % [
			what, "; ".join(tips)]


# ------------------------------------------------------------- visuals -----

## The piece's meshes (searched once at the start of a test, then reused).
func _find_meshes(piece: BuildPiece) -> Array[MeshInstance3D]:
	var result: Array[MeshInstance3D] = []
	var visual: Node = piece.get_node_or_null("Visual")
	if visual != null:
		for node: Node in visual.find_children("*", "MeshInstance3D", true, false):
			result.append(node as MeshInstance3D)
	return result


## Gives beams and planks the bending shader. The shader copies the textures
## from the model's own material, so the wood looks the same.
func _apply_bend_material(piece: BuildPiece) -> void:
	if piece.kind == PieceCatalog.Kind.POST:
		return
	for mesh: MeshInstance3D in _meshes[piece]:
		if not _bend_materials.has(piece.piece_id):
			var source := mesh.get_active_material(0) as StandardMaterial3D
			_bend_materials[piece.piece_id] = _make_bend_material(source)
		mesh.material_override = _bend_materials[piece.piece_id]
		mesh.set_instance_shader_parameter(
				"member_length", PieceCatalog.get_size(piece.piece_id).x)
	_last_bend.erase(piece)
	_set_bend(piece, 0.0, 0.0, 0.0)


func _make_bend_material(source: StandardMaterial3D) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = BEND_SHADER
	material.set_shader_parameter("EXAGGERATION", EXAGGERATION)
	material.set_shader_parameter("stress_view", 1.0 if stress_view else 0.0)
	if source != null:
		material.set_shader_parameter("albedo_texture", source.albedo_texture)
		material.set_shader_parameter("normal_texture", source.normal_texture)
		material.set_shader_parameter("roughness_texture", source.roughness_texture)
		material.set_shader_parameter("albedo_color", source.albedo_color)
		material.set_shader_parameter("roughness", source.roughness)
		material.set_shader_parameter("normal_scale", source.normal_scale)
		material.set_shader_parameter("uv1_scale", source.uv1_scale)
		material.set_shader_parameter("uv1_offset", source.uv1_offset)
	return material


func _set_bend(piece: BuildPiece, deflection: float, drop: float, utilization: float) -> void:
	if piece.kind == PieceCatalog.Kind.POST:
		return
	# Only talk to the renderer when a number really changed.
	var now := Vector3(deflection, drop, utilization)
	var before: Vector3 = _last_bend.get(piece, Vector3(INF, INF, INF))
	if now.is_equal_approx(before):
		return
	_last_bend[piece] = now
	for mesh: MeshInstance3D in _meshes[piece]:
		mesh.set_instance_shader_parameter("deflection", deflection)
		mesh.set_instance_shader_parameter("drop", drop)
		mesh.set_instance_shader_parameter("utilization", utilization)


## Sends the solver's deflections to the shader. Planks follow the beams
## under them (a plank on a sagging beam sags with it).
func _show_bending() -> void:
	for member: StructMember in _members:
		var piece: BuildPiece = _piece_by_id[member.id]
		if member.kind == StructMember.Kind.PLANK:
			_set_bend(piece, member.deflection, _beam_drop_under(member), member.utilization)
		elif member.kind == StructMember.Kind.BEAM:
			_set_bend(piece, member.deflection, 0.0, member.utilization)


## Average bending (metres) of the beams that a plank lies across, at the
## plank's centre.
func _beam_drop_under(plank: StructMember) -> float:
	var centre: Vector3 = (plank.start + plank.end) * 0.5
	var total: float = 0.0
	var count: int = 0
	for beam: StructMember in _members:
		if beam.kind != StructMember.Kind.BEAM:
			continue
		var along: float = (centre - beam.start).dot(beam.axis())
		if along < 0.0 or along > beam.length():
			continue
		# Sideways distance from the plank centre to the beam's centre line.
		var offset: Vector3 = centre - (beam.start + beam.axis() * along)
		offset.y = 0.0
		if offset.length() > plank.length() * 0.5:
			continue
		total += beam.deflection * sin(PI * along / beam.length())
		count += 1
	return total / float(count) if count > 0 else 0.0


# --------------------------------------------------------- demo designs ----

## Clears the design and places a ready-made one.
## good = true: a bridge that holds. false: one that breaks.
func load_demo(good: bool) -> void:
	if state != State.BUILDING:
		return
	for piece: BuildPiece in build_tool.get_pieces():
		build_tool.remove_piece(piece)
	for z: float in [-0.6, 0.6]:
		if good:
			_place_good_design(z)
		else:
			_place_bad_design(z)
	if good:
		# Planks across both beams, every 0.2 m. Their length runs along Z.
		for i: int in 40:
			var x: float = -3.9 + 0.2 * float(i)
			build_tool.place_piece_at("plank", Vector3(x, build_tool.deck_level + 0.22, 0.0), 90.0, BuildPiece.TALL)


## Beams on posts at x = -1.5 and +1.5: 4 m + 3 m + 4 m, end to end.
## Each beam rests on the bank or on a post. Tall side up.
func _place_good_design(z: float) -> void:
	var deck: float = build_tool.deck_level  # height of the bank surface
	var post_bottom: float = deck - PieceCatalog.get_size("post").y
	for post_x: float in [-1.5, 1.5]:
		build_tool.place_piece_at("post", Vector3(post_x, post_bottom, z), 0.0, BuildPiece.TALL, 1.4)
	var y: float = deck + 0.1  # a tall beam is 0.2 m high: centre 0.1 m up
	build_tool.place_piece_at("beam_4m", Vector3(-3.5, y, z), 0.0, BuildPiece.TALL)
	build_tool.place_piece_at("beam_3m", Vector3(0.0, y, z), 0.0, BuildPiece.TALL)
	build_tool.place_piece_at("beam_4m", Vector3(3.5, y, z), 0.0, BuildPiece.TALL)


## A weak design: a long beam laid flat with one post far from the bank.
func _place_bad_design(z: float) -> void:
	var deck: float = build_tool.deck_level
	var post_bottom: float = deck - PieceCatalog.get_size("post").y
	build_tool.place_piece_at("post", Vector3(1.2, post_bottom, z), 0.0, BuildPiece.TALL, 1.4)
	var y: float = deck + 0.05  # a flat beam is 0.1 m high
	build_tool.place_piece_at("beam_6m", Vector3(-1.8, y, z), 0.0, BuildPiece.FLAT)
	build_tool.place_piece_at("beam_4m", Vector3(3.2, y, z), 0.0, BuildPiece.FLAT)
