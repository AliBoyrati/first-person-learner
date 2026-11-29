extends MeshInstance3D
## Sizes and places the water plane from river_terrain.json.
##
## The plane runs the full length of the terrain (along Z) and is a little
## wider than the river so its edges hide under the banks.

## Extra width on top of the river width so the water meets the banks.
@export var extra_width: float = 4.0


func _ready() -> void:
	var info: Dictionary = RiverInfo.load_info()
	var plane := PlaneMesh.new()
	# PlaneMesh size: x = width (across river), y = length (along Z).
	plane.size = Vector2(float(info["water_width"]) + extra_width, float(info["terrain_size_y"]))
	# Some subdivisions so a future wave shader has vertices to move.
	plane.subdivide_width = 4
	plane.subdivide_depth = 32
	mesh = plane
	position = Vector3(0.0, float(info["water_level"]), 0.0)
