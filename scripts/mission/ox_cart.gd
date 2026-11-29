class_name OxCart
extends RigidBody3D
## A simple ox cart: a box bed on four wheels, 1500 kg when loaded.
##
## It is a normal physics body, so it can tip and fall. We do not simulate an
## ox or wheel motors. Instead, while at least one wheel touches something,
## we push the cart's speed along X towards `drive_speed`. In the air
## nothing pushes it.
##
## The origin is at AXLE height, so the ground is WHEEL_RADIUS below it.
## Heading is +X. The picture comes from assets/models/cart/ox_cart.glb (its
## origin is at ground level, so it is placed WHEEL_RADIUS below our origin).
## The physics shapes are plain boxes and cylinders.

## Wheel numbers (metres). Same as CartLoads' defaults.
const WHEEL_RADIUS: float = 0.5
const WHEELBASE: float = 1.5
const TRACK: float = 1.2
## How hard the oxen pull, as an acceleration in m/s per second. Strong enough
## to climb the 0.2 m step from the ground onto the beams (needs about 13 m/s²).
const ACCELERATION: float = 20.0

## Target speed in m/s along +X.
@export var drive_speed: float = 0.8
## Turn driving off to stop the cart pushing itself.
var driving: bool = true

# Wheel pictures, in the order rear-left, rear-right, front-left, front-right.
# (Same order as CartLoads.wheel_loads for a cart heading along +X.)
@onready var _wheels: Array[Node3D] = [
	$Model/wheel_rl, $Model/wheel_rr, $Model/wheel_fl, $Model/wheel_fr]

# One reusable ray per wheel (straight down from the axle).
var _rays: Array[PhysicsRayQueryParameters3D] = []
# Last result per wheel: {collider: Object or null, position: Vector3}.
var _hits: Array[Dictionary] = []
var _hits_frame: int = -1
var _touching: bool = false


func _ready() -> void:
	collision_layer = Layers.CART
	collision_mask = Layers.MASK_CART
	# Only yaw is locked: the cart may pitch and roll, so it tips when falling.
	axis_lock_angular_y = true
	# Keeps it on its path across the bridge (the wheels sit on the beams).
	axis_lock_linear_z = true
	for i: int in _wheels.size():
		var ray := PhysicsRayQueryParameters3D.new()
		ray.collision_mask = Layers.MASK_CART
		ray.exclude = [get_rid()]
		_rays.append(ray)
		_hits.append({"collider": null, "position": Vector3.ZERO})


func _physics_process(delta: float) -> void:
	# Look under the wheels before the physics step (queries are only
	# allowed here, not inside _integrate_forces).
	_update_hits()
	_touching = false
	for hit: Dictionary in _hits:
		if hit["collider"] != null:
			_touching = true
	# Spin the wheel pictures: angle = distance / radius.
	var angle: float = -linear_velocity.x * delta / WHEEL_RADIUS
	for wheel: Node3D in _wheels:
		wheel.rotate_z(angle)


## The oxen pull: speed up towards drive_speed, but only with a wheel on
## something. (We change the velocity here, where the physics engine expects it.)
func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if driving and _touching:
		state.linear_velocity.x = move_toward(
				state.linear_velocity.x, drive_speed, ACCELERATION * state.step)


## Shoots the four rays once per physics frame (later calls in the same frame
## reuse the answer).
func _update_hits() -> void:
	var frame: int = Engine.get_physics_frames()
	if frame == _hits_frame:
		return
	_hits_frame = frame
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	for i: int in _wheels.size():
		var from: Vector3 = _wheels[i].global_position
		_rays[i].from = from
		_rays[i].to = from + Vector3.DOWN * (WHEEL_RADIUS + 0.08)
		var hit: Dictionary = space.intersect_ray(_rays[i])
		_hits[i] = {"collider": hit.get("collider"), "position": hit.get("position", Vector3.ZERO)}


## What is under each wheel: an array of 4 {collider, position} (collider is
## null for "nothing"), in the order rear-left, rear-right, front-left,
## front-right. `position` is the contact point on the surface below.
func get_wheel_hits() -> Array[Dictionary]:
	_update_hits()
	return _hits


func count_wheels_touching() -> int:
	var count: int = 0
	for hit: Dictionary in get_wheel_hits():
		if hit["collider"] != null:
			count += 1
	return count


## World position of the wheel with this index (see get_wheel_hits).
func get_wheel_position(index: int) -> Vector3:
	return _wheels[index].global_position
