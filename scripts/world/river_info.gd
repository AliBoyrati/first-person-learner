class_name RiverInfo
extends RefCounted
## Reads the river numbers exported next to the terrain model.
##
## The Blender export script writes river_terrain.json. Reading the same file
## here keeps the water, walls and terrain in sync: change the numbers in
## Blender, re-export, and nothing in Godot needs editing.

const JSON_PATH: String = "res://assets/models/terrain/river_terrain.json"

## Used if the file is missing or broken, so the game still starts.
const DEFAULTS: Dictionary = {
	"terrain_size_x": 70.0,
	"terrain_size_y": 90.0,
	"ground_level": 0.0,
	"water_level": -0.5,
	"bed_level": -1.1,
	"water_width": 6.0,
}


## Returns the river info as a Dictionary (missing keys filled from DEFAULTS).
static func load_info() -> Dictionary:
	var info: Dictionary = DEFAULTS.duplicate()
	if not FileAccess.file_exists(JSON_PATH):
		push_warning("RiverInfo: %s not found, using defaults." % JSON_PATH)
		return info
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(JSON_PATH))
	if parsed is Dictionary:
		info.merge(parsed as Dictionary, true)
	else:
		push_warning("RiverInfo: could not parse %s, using defaults." % JSON_PATH)
	return info
