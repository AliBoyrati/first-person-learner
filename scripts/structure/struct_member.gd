class_name StructMember
extends RefCounted
## Data for one placed timber piece (beam, plank or post). Plain data plus a
## few geometry helpers; no scene nodes, so the solver can run headless.
##
## Coordinates: Godot world space, Y up. Bridge spans along X, river along Z.
## Beams and planks: start/end are the centre-line of the section, so the
## member occupies  centre y +- height_h/2.
## Posts: start/end are the two ends of the vertical piece (bottom and top),
## and the section is width_b x height_h in plan.

enum Kind { BEAM, PLANK, POST }

var kind: Kind = Kind.BEAM
var id: int = 0
var start: Vector3 = Vector3.ZERO
var end: Vector3 = Vector3.ZERO
## Horizontal section size, m (the side that does NOT resist bending).
var width_b: float = 0.1
## Vertical section size, m (bending depth for beams and planks).
var height_h: float = 0.2
## Mass in kg = volume * density (see compute_mass()).
var mass: float = 0.0
## Posts only: true when the bottom is embedded in the ground >= 0.5 m.
var driven: bool = false

# --- Results, filled in by StructureSolver ---
## Bending stress / bending strength. 1.0 = at the strength limit.
var utilization: float = 0.0
## Estimated worst deflection, m.
var deflection: float = 0.0
## True when utilization exceeded StructureSolver.BREAK_FACTOR.
var failed: bool = false
## True when the member has enough support to stay up.
var supported: bool = false
## Why the member is not supported ("" when it is). For feedback to the player.
var unsupported_reason: String = ""
## Posts only: axial compression carried down into the ground, N.
var axial_load: float = 0.0


## Builds a member and computes its mass from the real volume.
static func create(p_kind: Kind, p_id: int, p_start: Vector3, p_end: Vector3,
		p_width_b: float, p_height_h: float, p_driven: bool = false) -> StructMember:
	var m := StructMember.new()
	m.kind = p_kind
	m.id = p_id
	m.start = p_start
	m.end = p_end
	m.width_b = p_width_b
	m.height_h = p_height_h
	m.driven = p_driven
	m.compute_mass()
	return m


## mass = b * h * length * density   (m^3 * kg/m^3 = kg)
func compute_mass() -> void:
	mass = width_b * height_h * length() * Timber.DENSITY_MEAN


## Centre-line length, m.
func length() -> float:
	return start.distance_to(end)


## Unit vector from start to end (zero vector for a zero-length member).
func axis() -> Vector3:
	var d: Vector3 = end - start
	if d.length() < 0.000001:
		return Vector3.ZERO
	return d.normalized()


## Unit vector from start to end projected onto the ground plane (XZ).
## Used to measure positions "along" a horizontal member.
func horizontal_axis() -> Vector3:
	var d := Vector3(end.x - start.x, 0.0, end.z - start.z)
	if d.length() < 0.000001:
		return Vector3.ZERO
	return d.normalized()


func is_horizontal() -> bool:
	return kind != Kind.POST


## Lowest world Y of the piece, m.
func bottom_y() -> float:
	var low: float = minf(start.y, end.y)
	if kind == Kind.POST:
		return low
	return low - height_h * 0.5


## Highest world Y of the piece, m.
func top_y() -> float:
	var high: float = maxf(start.y, end.y)
	if kind == Kind.POST:
		return high
	return high + height_h * 0.5
