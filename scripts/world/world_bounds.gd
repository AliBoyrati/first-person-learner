extends Node3D
## Builds four invisible walls around the terrain so the player cannot walk off.
##
## Size comes from river_terrain.json (via RiverInfo). The terrain is centred
## on the origin: X is across the river, Z is along it.

const WALL_THICKNESS: float = 2.0
const WALL_HEIGHT: float = 20.0


func _ready() -> void:
	var info: Dictionary = RiverInfo.load_info()
	var half_x: float = float(info["terrain_size_x"]) * 0.5
	var half_z: float = float(info["terrain_size_y"]) * 0.5
	var size_x: float = half_x * 2.0
	var size_z: float = half_z * 2.0
	var t: float = WALL_THICKNESS

	# Each wall sits just OUTSIDE the terrain edge. Y centre is below ground
	# so the walls also reach down past the river bed.
	var y: float = WALL_HEIGHT * 0.5 - 5.0
	_add_wall("WallWest", Vector3(-half_x - t * 0.5, y, 0.0), Vector3(t, WALL_HEIGHT, size_z + t * 2.0))
	_add_wall("WallEast", Vector3(half_x + t * 0.5, y, 0.0), Vector3(t, WALL_HEIGHT, size_z + t * 2.0))
	_add_wall("WallNorth", Vector3(0.0, y, -half_z - t * 0.5), Vector3(size_x, WALL_HEIGHT, t))
	_add_wall("WallSouth", Vector3(0.0, y, half_z + t * 0.5), Vector3(size_x, WALL_HEIGHT, t))


func _add_wall(wall_name: String, pos: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.name = wall_name
	body.position = pos
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	collider.shape = box
	body.add_child(collider)
	add_child(body)
