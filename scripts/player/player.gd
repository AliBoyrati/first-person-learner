class_name Player
extends CharacterBody3D
## A reusable first-person player controller.
##
## Features: walking, sprinting, jumping, mouse look and an "interact" ray.
## All sizes are in metres and speeds in metres per second (real-world scale).
## Scene layout (see scenes/player/player.tscn):
##   Player (this script)
##   ├── CollisionShape3D
##   ├── Head (Node3D, at eye height; rotates up/down)
##   │   └── Camera3D
##   │       └── InteractRay (RayCast3D)
##   └── HUD (crosshair and hint text)

@export_group("Movement")
## Walking speed in m/s (about a brisk walk).
@export var walk_speed: float = 3.0
## Sprinting speed in m/s (about a jog).
@export var sprint_speed: float = 5.5
## How quickly we speed up or slow down on the ground (m/s per second).
@export var ground_acceleration: float = 30.0
## Same, but while in the air. Lower means less steering control mid-jump.
@export var air_acceleration: float = 4.0
## How high a jump reaches, in metres.
@export var jump_height: float = 0.5

## Tallest step (in metres) the player can walk up without jumping.
@export var max_step_height: float = 0.3

@export_group("Mouse look")
## Capture the mouse as soon as the scene starts. Turn off for menus or
## when another script decides when to capture it.
@export var capture_mouse_on_ready: bool = true
## Radians of rotation per pixel of mouse movement.
@export var mouse_sensitivity: float = 0.002
## Furthest you can look up or down, in degrees.
@export_range(1.0, 89.0) var max_pitch_degrees: float = 89.0

# Gravity comes from Project Settings > Physics > 3D, so it matches the world.
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

@onready var _head: Node3D = $Head
@onready var _interact_ray: RayCast3D = $Head/Camera3D/InteractRay


func _ready() -> void:
	# Start with the mouse captured so we can look around immediately.
	if capture_mouse_on_ready:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("cancel"):
		# Esc frees the mouse (so you can use the window or close it).
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		# Clicking in the window captures the mouse again.
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion \
			and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_look(event.relative)


## Turn the body left/right (yaw) and the head up/down (pitch).
func _look(mouse_delta: Vector2) -> void:
	rotate_y(-mouse_delta.x * mouse_sensitivity)
	_head.rotation.x -= mouse_delta.y * mouse_sensitivity
	var limit: float = deg_to_rad(max_pitch_degrees)
	_head.rotation.x = clampf(_head.rotation.x, -limit, limit)


func _physics_process(delta: float) -> void:
	# Gravity only pulls while we are in the air.
	if not is_on_floor():
		velocity.y -= _gravity * delta
	elif Input.is_action_just_pressed("jump"):
		# v = sqrt(2 * g * h) gives the take-off speed for a given jump height.
		velocity.y = sqrt(2.0 * _gravity * jump_height)

	# Read WASD / arrows. Vector is (x = left/right, y = back/forward).
	var input_dir: Vector2 = Input.get_vector(
			"move_left", "move_right", "move_forward", "move_back")
	# Turn the input into a world direction relative to where we face.
	var direction: Vector3 = (global_transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()

	var speed: float = sprint_speed if Input.is_action_pressed("sprint") else walk_speed
	var acceleration: float = ground_acceleration if is_on_floor() else air_acceleration

	# Move the horizontal velocity smoothly towards the wanted velocity.
	var horizontal := Vector2(velocity.x, velocity.z)
	var wanted := Vector2(direction.x, direction.z) * speed
	horizontal = horizontal.move_toward(wanted, acceleration * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.y

	# Only step up when walking on flat ground (not on a ramp) and not jumping.
	if is_on_floor() and velocity.y <= 0.0 and _is_floor_flat():
		_try_step_up(Vector3(velocity.x, 0.0, velocity.z))

	move_and_slide()


## True when the ground under us is nearly level (under 5 degrees).
func _is_floor_flat() -> bool:
	return get_floor_normal().angle_to(Vector3.UP) < deg_to_rad(5.0)


## Lets the player walk up small steps (stairs, kerbs) like a real person.
## A capsule body would otherwise just bump into them.
## Idea: if a steep surface blocks us, test "up, forward, down". If that ends
## on walkable ground, move the player onto the step in one go. Walls and
## tall objects fail the test (still blocked after going up), so they stay solid.
func _try_step_up(horizontal_velocity: Vector3) -> void:
	if horizontal_velocity.length() < 0.01:
		return

	var direction: Vector3 = horizontal_velocity.normalized()
	var start: Transform3D = global_transform

	# 1. Is something steep in the way? Look 5 cm ahead so we notice a step
	# before touching it. Gentle slopes (ramps) are not steps: leave them alone.
	var block := KinematicCollision3D.new()
	if not test_move(start, direction * 0.05, block):
		return
	if block.get_normal().angle_to(Vector3.UP) <= floor_max_angle:
		return

	# 2. Is there room above us to lift up by the step height?
	var up: Vector3 = Vector3.UP * max_step_height
	if test_move(start, up):
		return
	var raised: Transform3D = start.translated(up)

	# 3. From up there, is the way forward clear? (A wall or tall crate fails
	# here.) We look 40 cm ahead (more than the 30 cm body radius) so the body
	# ends up over the flat top of the step, not balanced on its edge.
	var far_ahead: Vector3 = direction * 0.4
	if test_move(raised, far_ahead):
		return
	var over_step: Transform3D = raised.translated(far_ahead)

	# 4. Move down again. We must land on ground that is flat enough to stand on.
	var down := KinematicCollision3D.new()
	if not test_move(over_step, -up, down):
		return
	if down.get_normal().angle_to(Vector3.UP) > floor_max_angle:
		return

	# Success: lift the player by the step height (up minus how far we fell)
	# and nudge it 10 cm forward so it is already past the edge of the step.
	global_position += Vector3.UP * (max_step_height + down.get_travel().y) + direction * 0.1


## The point in the world the player is looking at. If nothing is within
## reach, this is the far end of the interact ray (camera position plus
## forward direction times the ray length), so it always returns a usable point.
func get_aim_point() -> Vector3:
	_interact_ray.force_raycast_update()
	if _interact_ray.is_colliding():
		return _interact_ray.get_collision_point()
	return _interact_ray.to_global(_interact_ray.target_position)


## The object the player is looking at (within reach), or null.
func get_aimed_collider() -> Object:
	_interact_ray.force_raycast_update()
	if _interact_ray.is_colliding():
		return _interact_ray.get_collider()
	return null
