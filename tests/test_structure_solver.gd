extends CaseBase
## Scenarios for StructureSolver. Y up, X along the bridge, Z across.

const BEAM := StructMember.Kind.BEAM
const PLANK := StructMember.Kind.PLANK
const POST := StructMember.Kind.POST


## Banks: solid ground where |x| >= bank_x and y <= 0 (surface at y = 0).
func _banks(bank_x: float) -> Callable:
	return func(p: Vector3) -> bool: return absf(p.x) >= bank_x - 0.001 and p.y <= 0.0


## Bank on the +X side only; the river bed is far below.
func _east_bank(bank_x: float) -> Callable:
	return func(p: Vector3) -> bool: return p.x >= bank_x - 0.001 and p.y <= 0.0


## Beam with its underside at y = 0. width_b/height_h as given.
func _beam(id: int, x0: float, x1: float, z: float, b: float, h: float) -> StructMember:
	return StructMember.create(BEAM, id, Vector3(x0, h * 0.5, z), Vector3(x1, h * 0.5, z), b, h)


func _make(members: Array[StructMember], ground: Callable) -> StructureSolver:
	var s := StructureSolver.new()
	s.set_members(members)
	s.set_ground_check(ground)
	return s


func _total_mass(members: Array[StructMember]) -> float:
	var total: float = 0.0
	for m in members:
		total += m.mass
	return total


## Two 4 m beams (0.1 x 0.2, on edge) at z = +-beam_z on the banks, plus a
## deck of the game's planks: 0.20 wide x 0.04 thick, 1.8 m long across the
## beams, laid edge to edge every 0.2 m from x = -1.9 to 1.9.
func _bridge_with_planks(beam_z: float) -> Array[StructMember]:
	var members: Array[StructMember] = []
	members.append(_beam(1, -2.0, 2.0, -beam_z, 0.1, 0.2))
	members.append(_beam(2, -2.0, 2.0, beam_z, 0.1, 0.2))
	for i in 20:
		var x: float = -1.9 + 0.2 * float(i)
		# Plank underside at the beam top (y = 0.2), centre at 0.2 + 0.02.
		members.append(StructMember.create(PLANK, 10 + i, Vector3(x, 0.22, -0.9),
				Vector3(x, 0.22, 0.9), 0.2, 0.04))
	return members


func _wheels(x: float) -> Array[Dictionary]:
	# 1500 kg cart heading along +X: wheels at x +-0.75, z +-0.6, 3679 N each.
	return CartLoads.wheel_loads(Vector3(x, 0.24, 0.0), Vector3.RIGHT, 1500.0)


func test_a_wheels_over_beams() -> void:
	# Beams at z = +-0.6, directly under the wheel tracks.
	var members := _bridge_with_planks(0.6)
	var solver := _make(members, _banks(1.9))
	var result: Dictionary = solver.solve_loads(_wheels(0.0))
	for m in members:
		check(m.supported, "member %d supported" % m.id)
		check(not m.failed, "member %d not failed" % m.id)
	check((result["failed_ids"] as Array).is_empty(), "no failures")
	check((result["unsupported_ids"] as Array).is_empty(), "nothing unsupported")
	check((result["unsupported_wheels"] as Array).is_empty(), "all wheels on the deck")
	# Hand calc, one beam: two wheel loads P = 1500*9.81/4 = 3679 N at 1.25 m
	# and 2.75 m of the 4 m span. Each support reaction = 3679 N, so
	# M = 3679 * 1.25 = 4599 N*m, sigma = M/S = 4599/6.667e-4 = 6.9 MPa,
	# utilization 0.287. Own weight and the 20 planks add a few percent.
	for id in [1, 2]:
		var u: float = members[id - 1].utilization
		check(u > 0.287 and u < 0.34, "beam %d utilization %s in 0.287..0.34" % [id, u])
	# Each wheel sits right over a beam: planks carry (almost) nothing.
	check(members[2].utilization < 0.05, "plank over beams barely stressed")
	# Equilibrium: members + all 4 wheels end up in the ground.
	var expected: float = _total_mass(members) * Timber.GRAVITY + 1500.0 * Timber.GRAVITY
	check_rel(result["ground_reaction_n"], expected, 1e-6, "ground reaction = total weight")
	check(solver.total_load_path_ok(Vector3(0.0, 0.5, 0.0)), "load path ok under cart")
	check(not solver.total_load_path_ok(Vector3(0.0, 0.5, 3.0)), "no deck beside the bridge")


func test_a2_wheels_outside_beams() -> void:
	# Beams at z = +-0.3: wheels (z = +-0.6) are 0.3 m beyond the beams, so each
	# plank is a cantilever. Plank 1.8 m, supports at 0.6 and 1.2 m.
	# Hand calc: wheel P = 3679 N is e = 0.3 m from the support; the whole
	# overhang (0.6 m) is self weight w = (0.2*0.04*1.8*420 kg)*9.81/1.8 = 33.0 N/m:
	# M = P*0.3 + w*0.6^2/2 = 1103.7 + 5.9 = 1109.6 N*m
	# S = 0.2*0.04^2/6 = 5.333e-5 m^3 -> sigma = 20.8 MPa -> utilization 0.867.
	var members := _bridge_with_planks(0.3)
	var solver := _make(members, _banks(1.9))
	var result: Dictionary = solver.solve_loads(_wheels(0.0))
	var plank: StructMember = members[2 + 6]  # plank at x = -0.7, under a wheel
	var p: float = 1500.0 * Timber.GRAVITY / 4.0
	var w: float = plank.mass * Timber.GRAVITY / 1.8
	var moment: float = p * 0.3 + w * 0.6 * 0.6 / 2.0
	var expected: float = moment / (0.2 * 0.04 * 0.04 / 6.0) / Timber.F_M_K
	check_near(plank.utilization, expected, 1e-6, "cantilever plank utilization")
	check_near(plank.utilization, 0.867, 0.002, "about 0.87")
	check(not plank.failed, "plank holds, but only just")
	check((result["failed_ids"] as Array).is_empty(), "no failures")
	check(result["critical_member_id"] == plank.id or members[0].utilization < plank.utilization,
			"planks are the critical members")
	# A heavier cart (2000 kg) breaks the cantilever planks: 0.867 * 4/3 = 1.16.
	var heavy: Dictionary = solver.solve_loads(CartLoads.wheel_loads(
			Vector3(0.0, 0.24, 0.0), Vector3.RIGHT, 2000.0))
	check(plank.failed, "2000 kg cart breaks the overhanging plank")
	check(not (heavy["failed_ids"] as Array).is_empty(), "failure reported")


func test_a3_cart_half_off_the_bridge() -> void:
	# Cart centre at x = 2.5: front wheels (x = 3.25) are past the deck (ends
	# at x = 2.0) and over open ground; they are reported, not carried.
	var members := _bridge_with_planks(0.6)
	var solver := _make(members, _banks(1.9))
	var result: Dictionary = solver.solve_loads(_wheels(2.5))
	var missing: Array = result["unsupported_wheels"]
	check(missing.size() == 2, "two wheels off the deck, got %s" % [missing])
	var wheels: Array[Dictionary] = _wheels(2.5)
	for index in missing:
		check(float((wheels[index]["position"] as Vector3).x) > 3.0, "the front wheels are the missing ones")
	var expected: float = _total_mass(members) * Timber.GRAVITY + 2.0 * 1500.0 * Timber.GRAVITY / 4.0
	check_rel(result["ground_reaction_n"], expected, 1e-6, "only carried wheels reach the ground")


func test_b_flat_beams_fail() -> void:
	# Two 6 m beams LAID FLAT (b 0.2, h 0.1) under the wheel tracks (z = +-0.6).
	# Per beam: two wheel loads P = 3679 N at 2.25 m and 3.75 m of the span:
	# M = 3679 * 2.25 = 8277 N*m, self weight w = 82.4 N/m adds wL^2/8 = 371 N*m.
	# S = 0.2*0.1^2/6 = 3.33e-4 -> sigma = 26 MPa -> utilization ~1.08 > 1.
	var b1 := _beam(1, -3.0, 3.0, -0.6, 0.2, 0.1)
	var b2 := _beam(2, -3.0, 3.0, 0.6, 0.2, 0.1)
	var members: Array[StructMember] = [b1, b2]
	var solver := _make(members, _banks(3.0))
	var result: Dictionary = solver.solve_loads(
			CartLoads.wheel_loads(Vector3(0.0, 0.1, 0.0), Vector3.RIGHT, 1500.0))
	check(b1.failed and b2.failed, "flat 6 m beams fail")
	check(b1.utilization > 1.0 and b1.utilization < 1.2, "utilization ~1.08, got %s" % b1.utilization)
	check((result["failed_ids"] as Array).size() == 2, "both reported failed")
	check((result["unsupported_wheels"] as Array).size() == 4, "cart falls through the broken deck")
	check(not solver.total_load_path_ok(Vector3(0.0, 0.5, 0.6)), "broken deck is not a load path")


func test_c_single_support_unsupported() -> void:
	# Beam from x=-2..4; only the last metre touches the east bank.
	var beam := _beam(1, -2.0, 4.0, 0.0, 0.1, 0.2)
	var members: Array[StructMember] = [beam]
	var solver := _make(members, _east_bank(3.0))
	var result: Dictionary = solver.solve(Vector3(0.0, 0.5, 0.0), 0.0)
	check(not beam.supported, "cantilever on one bank falls")
	check((result["unsupported_ids"] as Array).has(1), "reported unsupported")


func test_d_driven_vs_undriven_post() -> void:
	# Beam x=-4..4, post at x=-3.5 in the river, east bank from x=3.
	for driven in [true, false]:
		var beam := _beam(1, -4.0, 4.0, 0.0, 0.1, 0.2)
		var post := StructMember.create(POST, 2, Vector3(-3.5, -2.0, 0.0),
				Vector3(-3.5, 0.0, 0.0), 0.15, 0.15, driven)
		var members: Array[StructMember] = [beam, post]
		var solver := _make(members, _east_bank(3.0))
		var result: Dictionary = solver.solve(Vector3(0.0, 0.5, 0.0), 0.0)
		if driven:
			check(beam.supported and not beam.failed, "beam on driven post + bank stands")
			check(post.supported, "driven post supported")
			check((result["unsupported_ids"] as Array).is_empty(), "nothing unsupported")
			check(post.axial_load > 0.0, "post carries load")
		else:
			check(not beam.supported, "beam on undriven post falls")
			check(not post.supported, "undriven post unsupported")


func test_e_plank_between_beams() -> void:
	var members: Array[StructMember] = []
	members.append(_beam(1, -2.0, 2.0, -0.5, 0.1, 0.2))
	members.append(_beam(2, -2.0, 2.0, 0.5, 0.1, 0.2))
	var plank := StructMember.create(PLANK, 3, Vector3(0.0, 0.25, -0.7),
			Vector3(0.0, 0.25, 0.7), 0.3, 0.1)
	members.append(plank)
	var solver := _make(members, _banks(1.9))
	solver.solve(Vector3(0.0, 0.5, 0.0), 1000.0)
	# Plank 1.4 m, supports at 0.2 and 1.2 m (beams 1.0 m apart), load at 0.7 m.
	var p: float = 1000.0 * Timber.GRAVITY
	var w: float = plank.mass * Timber.GRAVITY / 1.4
	var s_mod: float = 0.3 * 0.1 * 0.1 / 6.0
	var moment: float = p * 1.0 / 4.0 + w * 1.0 / 8.0  # P L/4 + w L^2/8
	var expected: float = moment / s_mod / Timber.F_M_K
	check_near(plank.utilization, expected, 1e-6, "plank utilization (hand calc %s)" % expected)
	check(plank.utilization > 0.2 and plank.utilization < 0.21, "plank util ~0.206")
	# Deflection: P a^2 b^2 / (3 E I L) + 5 w L^4 / (384 E I), L = 1 m, a = 0.5 m
	var i_sec: float = 0.3 * pow(0.1, 3.0) / 12.0
	var defl: float = p * 0.25 * 0.25 / (3.0 * Timber.E0_MEAN * i_sec) \
			+ 5.0 * w / (384.0 * Timber.E0_MEAN * i_sec)
	check_near(plank.deflection, defl, 1e-7, "plank deflection")
	check(not plank.failed, "plank holds")


func test_f_tall_vs_flat_ratio() -> void:
	var results: Array[float] = []
	for dims in [Vector2(0.1, 0.2), Vector2(0.2, 0.1)]:  # (b, h): tall, then flat
		var beam := _beam(1, -2.0, 2.0, 0.0, dims.x, dims.y)
		var members: Array[StructMember] = [beam]
		var solver := _make(members, _banks(1.9))
		solver.solve(Vector3(0.0, 0.5, 0.0), 1000.0)
		results.append(beam.utilization)
	check_rel(results[1] / results[0], 2.0, 0.01, "flat/tall utilization ratio")
