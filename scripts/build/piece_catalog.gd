class_name PieceCatalog
extends RefCounted
## Static data about every piece the player can build with.
##
## Nothing here is a node: it is just a lookup table, so any script can ask
## "how big is a 4 m beam?" with PieceCatalog.get_size("beam_4m").
## All sizes are in metres.

## What a piece is used for. Beams and planks lie flat, posts stand upright.
enum Kind { BEAM, PLANK, POST }

## Density of C24 structural timber (a common softwood grade), in kg/m³.
const TIMBER_DENSITY: float = 420.0

## The order the number keys 1-6 pick pieces in.
const ORDER: Array[String] = [
	"beam_2m", "beam_3m", "beam_4m", "beam_6m", "plank", "post",
]

## One entry per piece.
## size: Vector3(length along X, height along Y, width along Z) in the
## piece's default "tall" orientation. For a beam that is 0.2 m tall and
## 0.1 m wide, so a beam standing "tall" is stiffer than one lying "flat".
## count: how many of this piece the player starts with.
const PIECES: Dictionary = {
	"beam_2m": {
		"name": "Beam 2 m", "kind": Kind.BEAM, "count": 6,
		"glb": "res://assets/models/bridge/beam_2m.glb",
		"size": Vector3(2.0, 0.2, 0.1),
	},
	"beam_3m": {
		"name": "Beam 3 m", "kind": Kind.BEAM, "count": 6,
		"glb": "res://assets/models/bridge/beam_3m.glb",
		"size": Vector3(3.0, 0.2, 0.1),
	},
	"beam_4m": {
		"name": "Beam 4 m", "kind": Kind.BEAM, "count": 4,
		"glb": "res://assets/models/bridge/beam_4m.glb",
		"size": Vector3(4.0, 0.2, 0.1),
	},
	"beam_6m": {
		"name": "Beam 6 m", "kind": Kind.BEAM, "count": 2,
		"glb": "res://assets/models/bridge/beam_6m.glb",
		"size": Vector3(6.0, 0.2, 0.1),
	},
	"plank": {
		"name": "Plank 1.5 m", "kind": Kind.PLANK, "count": 40,
		"glb": "res://assets/models/bridge/plank_1_5m.glb",
		"size": Vector3(1.5, 0.04, 0.2),
	},
	"post": {
		"name": "Post 2.5 m", "kind": Kind.POST, "count": 6,
		"glb": "res://assets/models/bridge/post_2_5m.glb",
		"size": Vector3(0.2, 2.5, 0.2),
	},
}


static func has_piece(id: String) -> bool:
	return PIECES.has(id)


static func get_display_name(id: String) -> String:
	return PIECES[id]["name"]


static func get_glb_path(id: String) -> String:
	return PIECES[id]["glb"]


static func get_kind(id: String) -> Kind:
	return PIECES[id]["kind"]


static func get_size(id: String) -> Vector3:
	return PIECES[id]["size"]


static func get_start_count(id: String) -> int:
	return PIECES[id]["count"]


## A fresh inventory: a Dictionary of piece id -> how many are left.
static func make_inventory() -> Dictionary:
	var inventory: Dictionary = {}
	for id: String in ORDER:
		inventory[id] = get_start_count(id)
	return inventory
