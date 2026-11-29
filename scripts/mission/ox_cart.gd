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
## Heading is +X. Layers: the cart is on layer 3 and hits terrain and pieces.

const LAYER_CART: int = 4  # bit value of layer 3
const MASK_CART: int = 1 | 2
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

@onready var _wheels: Array[Node3D] = [
	$WheelRL, $WheelRR, $WheelFL, $WheelFR]


func _ready() -> void:
	collision_layer = LAYER_CART
	collision_mask = MASK_CART
	# Only yaw is locked: the cart may pitch and roll, so it tips when falling.
	axis_lock_angular_y = true
	# Keeps it on its path across the bridge (the wheels sit on the beams).
	axis_lock_linear_z = true


func _physics_process(delta: float) -> void:
	if driving and count_wheels_touching() > 0:
		linear_velocity.x = move_toward(linear_velocity.x, drive_speed, ACCELERATION * delta)
	# Spin the wheel pictures: angle = distance / radius.
	for wheel: Node3D in _wheels:
		var spin: Node3D = wheel.get_node("Spin")
		spin.rotate_z(-linear_velocity.x * delta / WHEEL_RADIUS)


## What is under each wheel? Returns 4 colliders (or null for "nothing"),
## in the order rear-left, rear-right, front-left, front-right.
func get_wheel_colliders() -> Array[Object]:
	var result: Array[Object] = []
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	for wheel: Node3D in _wheels:
		var from: Vector3 = wheel.global_position
		var to: Vector3 = from + Vector3.DOWN * (WHEEL_RADIUS + 0.08)
		var query := PhysicsRayQueryParameters3D.create(from, to, MASK_CART)
		query.exclude = [get_rid()]
		var hit: Dictionary = space.intersect_ray(query)
		result.append(hit.get("collider") as Object)
	return result


func count_wheels_touching() -> int:
	var count: int = 0
	for collider: Object in get_wheel_colliders():
		if collider != null:
			count += 1
	return count


## World position of the wheel with this index (see get_wheel_colliders).
func get_wheel_position(index: int) -> Vector3:
	return _wheels[index].global_position
