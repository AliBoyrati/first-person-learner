extends CaseBase


func test_four_wheels_heading_x() -> void:
	var loads: Array[Dictionary] = CartLoads.wheel_loads(Vector3(1.0, 0.5, 2.0), Vector3.RIGHT, 1500.0)
	check(loads.size() == 4, "four wheels")
	var total: float = 0.0
	var centre := Vector3.ZERO
	for l in loads:
		total += l["force"]
		centre += (l["position"] as Vector3) / 4.0
		var pos: Vector3 = l["position"]
		check_near(pos.y, 0.5, 1e-9, "wheel height")
		check_near(absf(pos.x - 1.0), 0.75, 1e-6, "wheelbase/2 along heading")
		check_near(absf(pos.z - 2.0), 0.6, 1e-6, "track/2 sideways")
	check_near(total, 1500.0 * 9.81, 1e-6, "forces add up to m g")
	check_near(float(loads[0]["force"]), 1500.0 * 9.81 / 4.0, 1e-6, "quarter each")
	check_near(centre.distance_to(Vector3(1.0, 0.5, 2.0)), 0.0, 1e-6, "centred on the cart")


func test_heading_rotates_wheels() -> void:
	# Heading along Z (any length, any pitch): wheelbase now runs along Z.
	var loads: Array[Dictionary] = CartLoads.wheel_loads(Vector3.ZERO, Vector3(0.0, 0.3, 5.0), 400.0, 2.0, 1.0)
	for l in loads:
		var pos: Vector3 = l["position"]
		check_near(absf(pos.z), 1.0, 1e-6, "wheelbase 2 m along Z")
		check_near(absf(pos.x), 0.5, 1e-6, "track 1 m along X")
