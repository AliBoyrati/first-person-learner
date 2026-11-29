class_name CartLoads
extends RefCounted
## Turns a cart into wheel point loads for StructureSolver.solve_loads().
##
## Real-world basis: a two-axle ox cart or hand cart. A typical hand/farm cart
## has a wheelbase (axle to axle) of about 1.5 m and a track (wheel to wheel)
## of about 1.2 m. With the load centred, each of the 4 wheels carries a
## quarter of the weight: F = m * g / 4 (N). Wheels are small contact patches,
## so each is modelled as a point load.


## Four wheel loads for a cart whose centre is at cart_centre, pointing along
## heading (only its horizontal direction matters), total mass in kg.
## Wheels sit at +-wheelbase/2 along the heading and +-track/2 sideways, at the
## height of cart_centre (set that to the wheel contact height).
## Each entry: {"position": Vector3, "force": float (N, downward)}.
static func wheel_loads(cart_centre: Vector3, heading: Vector3, mass: float,
		wheelbase: float = 1.5, track: float = 1.2) -> Array[Dictionary]:
	var forward := Vector3(heading.x, 0.0, heading.z).normalized()
	var side: Vector3 = forward.cross(Vector3.UP)
	var force: float = mass * Timber.GRAVITY / 4.0
	var out: Array[Dictionary] = []
	for along in [-0.5, 0.5]:
		for across in [-0.5, 0.5]:
			var pos: Vector3 = cart_centre + forward * (wheelbase * along) \
					+ side * (track * across)
			out.append({"position": pos, "force": force})
	return out
