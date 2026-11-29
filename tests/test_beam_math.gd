extends CaseBase
## Hand-checked beam numbers. Section b=0.1 m, h=0.2 m, 4 m span, P=7500 N.


func test_section_properties() -> void:
	# S = 0.1 * 0.2^2 / 6 = 6.667e-4 m^3 ; I = 0.1 * 0.2^3 / 12 = 6.667e-5 m^4
	check_near(BeamMath.section_modulus(0.1, 0.2), 6.6667e-4, 1e-7, "S")
	check_near(BeamMath.second_moment(0.1, 0.2), 6.6667e-5, 1e-9, "I")


func test_point_load_mid_span() -> void:
	# M = P a (L-a)/L = 7500 * 2 * 2 / 4 = 7500 N*m
	var m: float = BeamMath.moment_point_load(7500.0, 2.0, 4.0)
	check_near(m, 7500.0, 1e-6, "M")
	# sigma = 7500 / 6.667e-4 = 11.25 MPa
	var sigma: float = BeamMath.bending_stress(m, BeamMath.section_modulus(0.1, 0.2))
	check_near(sigma, 11.25e6, 1e3, "sigma")
	check_near(BeamMath.utilization(sigma), 11.25 / 24.0, 1e-4, "utilization")


func test_point_load_off_centre() -> void:
	# a = 1 m: M = 7500 * 1 * 3 / 4 = 5625 N*m
	check_near(BeamMath.moment_point_load(7500.0, 1.0, 4.0), 5625.0, 1e-6, "M(a=1)")


func test_uniform_load() -> void:
	# w = 1000 N/m over 4 m: M = 1000 * 16 / 8 = 2000 N*m
	check_near(BeamMath.max_moment_uniform(1000.0, 4.0), 2000.0, 1e-6, "M uniform")


func test_deflections() -> void:
	var e: float = Timber.E0_MEAN
	var i: float = BeamMath.second_moment(0.1, 0.2)
	# P L^3 / (48 E I) = 7500 * 64 / (48 * 11e9 * 6.667e-5) = 0.01364 m
	check_near(BeamMath.deflection_point_load(7500.0, 2.0, 4.0, e, i), 0.01364, 1e-5, "delta point")
	# 5 w L^4 / (384 E I) = 5 * 1000 * 256 / (384 * 11e9 * 6.667e-5) = 0.004545 m
	check_near(BeamMath.deflection_uniform(1000.0, 4.0, e, i), 0.004545, 1e-5, "delta uniform")


func test_multiple_point_loads() -> void:
	# Two 1000 N loads at 1 m and 3 m of a 4 m span: R = 1000 each,
	# peak M = 1000 * 1 = 1000 N*m under either load.
	var xs := PackedFloat64Array([1.0, 3.0])
	var ps := PackedFloat64Array([1000.0, 1000.0])
	check_near(BeamMath.max_moment_point_loads(4.0, xs, ps), 1000.0, 1e-6, "two loads")
	# A single load must agree with the closed form.
	var x1 := PackedFloat64Array([2.0])
	var p1 := PackedFloat64Array([7500.0])
	check_near(BeamMath.max_moment_point_loads(4.0, x1, p1), 7500.0, 1e-6, "one load")
