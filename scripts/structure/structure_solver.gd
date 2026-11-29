class_name StructureSolver
extends RefCounted
## Pure-logic structural solver for the timber bridge mission.
##
## No scene nodes are needed: feed it StructMember data, a "is this point solid
## ground?" callable, and one moving point load (the cart).
##
## THE MODEL (deliberately simple, see docs/design/bridge_physics.md)
## ------------------------------------------------------------------
## 1. Supports. Every horizontal member (beam/plank) rests on things below it:
##      a) ground under its underside (sampled every 0.25 m),
##      b) driven posts whose top touches its underside,
##      c) beams whose top touches its underside and that cross under it.
##    Support positions are stored as distances along the member's own axis.
## 2. Stability. A member stays up if it has at least one support site and its
##    centre of mass lies between its outermost supports (no tipping).
##    Members resting on unsupported or failed members become unsupported too.
## 3. Loads. The cart is a set of wheel point forces (see CartLoads). Each
##    lands on the top-most supported horizontal member under it. Each member is
##    cut into simple spans between consecutive supports. Every span is treated
##    as SIMPLY SUPPORTED (continuity over supports is ignored: conservative,
##    because a continuous beam has smaller mid-span moments).
##    Reactions of each span (lever rule) are passed down as point loads to the
##    members below, down to ground / driven posts, which absorb them.
## 4. Checks. Per span: M = M_point + M_uniform (adding the two maxima is
##    conservative: they really peak at slightly different places).
##      sigma = M / S,  utilization = sigma / f_m,k,  failed = utilization > 1.
##
## Units: SI (m, kg, N, Pa).

## Utilization above this breaks the member. 1.0 = the characteristic strength
## of C24. Real design uses safety factors, so this is the "it snaps" limit.
const BREAK_FACTOR: float = 1.0
## A future "design check" score would require utilization <= DESIGN_FACTOR
## (about 0.77), i.e. a flat 1.3 safety margin standing in for the partial
## factors of EN 1995 (load factors, k_mod, gamma_M). Not used by solve() yet.
const DESIGN_FACTOR: float = 1.0 / 1.3

## Two surfaces count as touching if their heights differ by less than this, m.
const VERTICAL_TOL: float = 0.05
## Plan-view slack when deciding if a post/beam is under a member, m.
const OVERLAP_TOL: float = 0.05
## Ground is tested at the underside every GROUND_SAMPLE_STEP metres, m.
const GROUND_SAMPLE_STEP: float = 0.25
## Centre-of-mass slack for the tipping check, m.
const CENTRE_TOL: float = 0.1
## Supports closer than this along a member are merged into one, m.
const MERGE_TOL: float = 0.01
## Crossing members must differ in direction by at least this sine (about 6
## degrees); nearly parallel pieces are not treated as supporting each other.
const MIN_CROSS_SIN: float = 0.1

var _members: Array[StructMember] = []
var _by_id: Dictionary = {}  # int -> StructMember
var _ground_check: Callable = Callable()
## All geometric supports found: id -> Array[Dictionary] of
## {pos, ref_id (-1 = ground), ref_pos, run (ground run id, -1 otherwise)}.
var _raw_supports: Dictionary = {}
## Raw supports that currently hold (support member still standing),
## sorted by pos and merged: id -> Array[Dictionary].
var _valid: Dictionary = {}
var _built: bool = false
var _ground_reaction: float = 0.0
var _unsupported_wheels: Array[int] = []


func set_members(members: Array[StructMember]) -> void:
	_members = members.duplicate()
	_by_id.clear()
	for m in _members:
		_by_id[m.id] = m
	_built = false


## ground_check(point: Vector3) -> bool, true when the point is inside solid
## ground (bank or riverbed).
func set_ground_check(ground_check: Callable) -> void:
	_ground_check = ground_check
	_built = false


# ---------------------------------------------------------------------------
# Supports
# ---------------------------------------------------------------------------

## Finds all supports of all members and works out which members stand.
## Resets every member's results. solve() calls this itself.
func build_supports() -> void:
	_raw_supports.clear()
	for m in _members:
		m.failed = false
		m.utilization = 0.0
		m.deflection = 0.0
		m.axial_load = 0.0
		if m.is_horizontal():
			_raw_supports[m.id] = _find_raw_supports(m)
	_propagate()
	_built = true


func _find_raw_supports(m: StructMember) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var length: float = maxf(m.length(), 0.000001)
	var ax: Vector3 = m.horizontal_axis()

	# (a) Ground under the underside. The test point sits GROUND_TOL-ish below
	# the underside (VERTICAL_TOL), so a member resting on the surface, or
	# floating up to VERTICAL_TOL above it, still counts as touching.
	if _ground_check.is_valid():
		var steps: int = ceili(length / GROUND_SAMPLE_STEP)
		var run_id: int = -1
		var in_run: bool = false
		var last_solid_pos: float = 0.0
		for i in steps + 1:
			var d: float = minf(float(i) * GROUND_SAMPLE_STEP, length)
			var p: Vector3 = m.start + m.axis() * d
			p.y -= m.height_h * 0.5 + VERTICAL_TOL
			var solid: bool = _ground_check.call(p)
			if solid and not in_run:
				in_run = true
				run_id += 1
				found.append(_support(d, -1, 0.0, run_id))  # run start
				last_solid_pos = d
			elif solid:
				last_solid_pos = d
			elif in_run:
				in_run = false
				if last_solid_pos > found[found.size() - 1]["pos"]:
					found.append(_support(last_solid_pos, -1, 0.0, run_id))  # run end
		if in_run and last_solid_pos > found[found.size() - 1]["pos"]:
			found.append(_support(last_solid_pos, -1, 0.0, run_id))

	for other in _members:
		if other.id == m.id:
			continue
		# Vertical offset of the member's underside from the other's top.
		if absf(other.top_y() - m.bottom_y()) > VERTICAL_TOL:
			continue
		var rel := Vector3(other.start.x - m.start.x, 0.0, other.start.z - m.start.z)
		if other.kind == StructMember.Kind.POST:
			# (b) A driven post under the member's footprint.
			if not other.driven:
				continue
			var half: float = other.width_b * 0.5
			var along: float = rel.dot(ax)
			var lateral: float = absf(rel.x * ax.z - rel.z * ax.x)
			if along >= -half - OVERLAP_TOL and along <= length + half + OVERLAP_TOL \
					and lateral <= m.width_b * 0.5 + half + OVERLAP_TOL:
				found.append(_support(clampf(along, 0.0, length), other.id, 0.0, -1))
		elif other.kind == StructMember.Kind.BEAM:
			# (c) A beam crossing under the member. Intersect the two plan-view
			# centre-lines: start_m + s*u = start_o + t*v.
			var v: Vector3 = other.horizontal_axis()
			var denom: float = ax.x * v.z - ax.z * v.x  # sine of the crossing angle
			if absf(denom) < MIN_CROSS_SIN:
				continue
			var s: float = (rel.x * v.z - rel.z * v.x) / denom
			var t: float = (ax.z * rel.x - ax.x * rel.z) / denom
			var other_len: float = other.length()
			if s >= -OVERLAP_TOL and s <= length + OVERLAP_TOL \
					and t >= -OVERLAP_TOL and t <= other_len + OVERLAP_TOL:
				found.append(_support(clampf(s, 0.0, length), other.id,
						clampf(t, 0.0, other_len), -1))
	return found


func _support(pos: float, ref_id: int, ref_pos: float, run: int) -> Dictionary:
	return {"pos": pos, "ref_id": ref_id, "ref_pos": ref_pos, "run": run}


## Decides which members stand, iterating until stable: a member whose
## supports are themselves unsupported (or failed) loses them.
func _propagate() -> void:
	for m in _members:
		if m.is_horizontal():
			if not m.failed:
				m.supported = true  # optimistic start, then remove
		else:
			m.supported = m.driven and not m.failed
	var changed: bool = true
	var guard: int = 0
	while changed and guard <= _members.size() + 1:
		changed = false
		guard += 1
		for m in _members:
			if not m.is_horizontal() or m.failed:
				continue
			var valid: Array[Dictionary] = _valid_supports(m)
			_valid[m.id] = valid
			var ok: bool = _is_stable(m, valid)
			if ok != m.supported:
				m.supported = ok
				changed = true


## Raw supports whose supporting member still stands, sorted and merged.
func _valid_supports(m: StructMember) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for s in _raw_supports[m.id]:
		var ref_id: int = s["ref_id"]
		if ref_id >= 0:
			var ref: StructMember = _by_id[ref_id]
			if not ref.supported or ref.failed:
				continue
		out.append(s)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["pos"] < b["pos"])
	var merged: Array[Dictionary] = []
	for s in out:
		if merged.is_empty() or float(s["pos"]) - float(merged[merged.size() - 1]["pos"]) > MERGE_TOL:
			merged.append(s)
	return merged


## Stable when it has any support and its centre of mass (mid-length, the
## members are uniform) lies between the outermost supports (+ CENTRE_TOL).
## One point support under the centre balances; two supports both on one side
## of the centre make it tip. (Slightly stricter than "needs 2 supports".)
func _is_stable(m: StructMember, valid: Array[Dictionary]) -> bool:
	if valid.is_empty():
		return false
	var lo: float = valid[0]["pos"]
	var hi: float = valid[valid.size() - 1]["pos"]
	var centre: float = m.length() * 0.5
	return centre >= lo - CENTRE_TOL and centre <= hi + CENTRE_TOL


# ---------------------------------------------------------------------------
# Loads
# ---------------------------------------------------------------------------

## Single point load of load_mass (kg) at load_position. Thin wrapper over
## solve_loads(); prefer CartLoads.wheel_loads() for a realistic cart.
func solve(load_position: Vector3, load_mass: float) -> Dictionary:
	var single: Array[Dictionary] = [
		{"position": load_position, "force": load_mass * Timber.GRAVITY}]
	return solve_loads(single)


## Computes loads and checks every member for a set of downward point loads.
## Each load is {"position": Vector3 (world), "force": float (N, downward)}.
## A load lands on the top-most standing beam/plank under it; a load that is
## not over any standing deck member is ignored (the cart falls there) and its
## index is reported in "unsupported_wheels". Members that fail are removed
## and the loads recomputed (progressive collapse) until stable.
## Returns {max_utilization, critical_member_id, failed_ids, unsupported_ids,
## unsupported_wheels (indices into `loads`), ground_reaction_n}. Per-member
## results are written onto the StructMembers.
func solve_loads(loads: Array[Dictionary]) -> Dictionary:
	build_supports()
	var guard: int = 0
	while guard <= _members.size():
		guard += 1
		var newly_failed: Array[StructMember] = _solve_pass(loads)
		if newly_failed.is_empty():
			break
		for m in newly_failed:
			m.failed = true  # keeps the utilization it failed with
		_propagate()
	return _summary()


## True if a standing deck member (beam/plank) is under the point.
func total_load_path_ok(load_position: Vector3) -> bool:
	if not _built:
		build_supports()
	return _find_deck_member(load_position) != null


## One load-distribution pass over all standing members. Returns the members
## that exceed BREAK_FACTOR in this pass.
func _solve_pass(wheel_loads: Array[Dictionary]) -> Array[StructMember]:
	_ground_reaction = 0.0
	_unsupported_wheels = []
	var loads: Dictionary = {}  # id -> Array of {pos, force}: point loads
	var above: Dictionary = {}  # id -> number of standing members resting on it
	var ready: Array[StructMember] = []
	for m in _members:
		if m.failed:
			continue
		m.utilization = 0.0
		m.deflection = 0.0
		m.axial_load = 0.0
		if m.supported:
			loads[m.id] = []
			above[m.id] = 0
	for m in _members:
		if m.supported and not m.failed and m.is_horizontal():
			for s in _valid[m.id]:
				var ref_id: int = s["ref_id"]
				if ref_id >= 0:
					above[ref_id] += 1

	# Each wheel load lands on the top-most deck member under it.
	for w_index in wheel_loads.size():
		var wl: Dictionary = wheel_loads[w_index]
		var at: Vector3 = wl["position"]
		var deck: StructMember = _find_deck_member(at)
		if deck == null:
			_unsupported_wheels.append(w_index)
			continue
		loads[deck.id].append({"pos": _along(deck, at), "force": float(wl["force"])})

	# Process from the top of the structure downwards: a member is handled
	# only after everything resting on it has passed its loads down.
	for m in _members:
		if loads.has(m.id) and above[m.id] == 0:
			ready.append(m)
	var newly_failed: Array[StructMember] = []
	while not ready.is_empty():
		var m: StructMember = ready.pop_back()
		var refs: Array[int] = []
		if m.kind == StructMember.Kind.POST:
			# TODO: check buckling (Euler: P_cr = pi^2 E I / (K L)^2) and
			# crushing; for now a driven post simply carries what it is given.
			var total: float = m.mass * Timber.GRAVITY
			for pl in loads[m.id]:
				total += float(pl["force"])
			m.axial_load = total
			_ground_reaction += total
		else:
			refs = _process_member(m, loads)
			if m.utilization > BREAK_FACTOR:
				newly_failed.append(m)
		for ref_id in refs:
			above[ref_id] -= 1
			if above[ref_id] == 0:
				ready.append(_by_id[ref_id])
	return newly_failed


## Distributes loads on one beam/plank over its supports and checks bending.
## Returns the ids of the members it passed reactions to.
func _process_member(m: StructMember, loads: Dictionary) -> Array[int]:
	var length: float = maxf(m.length(), 0.000001)
	var w: float = m.mass * Timber.GRAVITY / length  # self-weight, N/m
	var sup: Array[Dictionary] = _valid[m.id]
	var n: int = sup.size()
	var point_loads: Array = loads[m.id]
	var s_mod: float = BeamMath.section_modulus(m.width_b, m.height_h)
	var i_sec: float = BeamMath.second_moment(m.width_b, m.height_h)
	var reactions := PackedFloat64Array()
	reactions.resize(n)

	if n == 1:
		# Balanced on a single support: no span to bend, it takes everything.
		reactions[0] = m.mass * Timber.GRAVITY
		for pl in point_loads:
			reactions[0] += float(pl["force"])
	else:
		var first: float = sup[0]["pos"]
		var last: float = sup[n - 1]["pos"]
		# Overhangs act as cantilevers: M = w e^2 / 2 (self-weight) + P e.
		var left_over: float = first
		var right_over: float = length - last
		var left_moment: float = w * left_over * left_over * 0.5
		var right_moment: float = w * right_over * right_over * 0.5
		reactions[0] += w * left_over
		reactions[n - 1] += w * right_over

		# Sort the point loads into spans (or overhangs).
		var span_x: Array[PackedFloat64Array] = []
		var span_p: Array[PackedFloat64Array] = []
		for i in n - 1:
			span_x.append(PackedFloat64Array())
			span_p.append(PackedFloat64Array())
		for pl in point_loads:
			var a: float = pl["pos"]
			var p: float = pl["force"]
			if a <= first:
				reactions[0] += p  # on the overhang: all to the nearest support
				left_moment += p * (first - a)
			elif a >= last:
				reactions[n - 1] += p
				right_moment += p * (a - last)
			else:
				for i in n - 1:
					if a <= float(sup[i + 1]["pos"]):
						span_x[i].append(a - float(sup[i]["pos"]))
						span_p[i].append(p)
						break

		var worst_util: float = 0.0
		var worst_defl: float = 0.0
		for i in n - 1:
			var s0: float = sup[i]["pos"]
			var ls: float = float(sup[i + 1]["pos"]) - s0
			# Lever rule: each support takes its share of the span's loads.
			reactions[i] += w * ls * 0.5
			reactions[i + 1] += w * ls * 0.5
			for k in span_x[i].size():
				reactions[i] += span_p[i][k] * (ls - span_x[i][k]) / ls
				reactions[i + 1] += span_p[i][k] * span_x[i][k] / ls
			# A span lying fully on one stretch of ground does not bend.
			var run_a: int = sup[i]["run"]
			if run_a >= 0 and run_a == int(sup[i + 1]["run"]):
				continue
			# Conservative: add the maxima of the two load cases.
			var moment: float = BeamMath.max_moment_uniform(w, ls) \
					+ BeamMath.max_moment_point_loads(ls, span_x[i], span_p[i])
			var util: float = BeamMath.utilization(BeamMath.bending_stress(moment, s_mod))
			var defl: float = BeamMath.deflection_uniform(w, ls, Timber.E0_MEAN, i_sec)
			for k in span_x[i].size():
				defl += BeamMath.deflection_point_load(span_p[i][k], span_x[i][k], ls,
						Timber.E0_MEAN, i_sec)
			worst_util = maxf(worst_util, util)
			worst_defl = maxf(worst_defl, defl)
		worst_util = maxf(worst_util, BeamMath.utilization(
				BeamMath.bending_stress(maxf(left_moment, right_moment), s_mod)))
		m.utilization = worst_util
		m.deflection = worst_defl

	# Pass reactions down.
	var refs: Array[int] = []
	for i in n:
		var ref_id: int = sup[i]["ref_id"]
		if ref_id < 0:
			_ground_reaction += reactions[i]
		else:
			loads[ref_id].append({"pos": sup[i]["ref_pos"], "force": reactions[i]})
			refs.append(ref_id)
	return refs


## Top-most standing beam/plank whose footprint contains the point (plan view).
func _find_deck_member(point: Vector3) -> StructMember:
	var best: StructMember = null
	var best_lateral: float = 0.0
	for m in _members:
		if not m.is_horizontal() or not m.supported or m.failed:
			continue
		var length: float = m.length()
		var rel := Vector3(point.x - m.start.x, 0.0, point.z - m.start.z)
		var ax: Vector3 = m.horizontal_axis()
		var along: float = rel.dot(ax)
		var lateral: float = absf(rel.x * ax.z - rel.z * ax.x)
		if along < -OVERLAP_TOL or along > length + OVERLAP_TOL:
			continue
		if lateral > m.width_b * 0.5 + OVERLAP_TOL:
			continue
		# Top-most wins; among members at the same height (neighbouring planks)
		# the one whose centre-line is closest to the point.
		var higher: bool = best != null and m.top_y() > best.top_y() + 0.001
		var level: bool = best != null and absf(m.top_y() - best.top_y()) <= 0.001
		if best == null or higher or (level and lateral < best_lateral):
			best = m
			best_lateral = lateral
	return best


## Distance along a horizontal member's axis of the point's plan position.
func _along(m: StructMember, point: Vector3) -> float:
	var rel := Vector3(point.x - m.start.x, 0.0, point.z - m.start.z)
	return clampf(rel.dot(m.horizontal_axis()), 0.0, m.length())


func _summary() -> Dictionary:
	var max_util: float = 0.0
	var critical: int = -1
	var failed_ids: Array[int] = []
	var unsupported_ids: Array[int] = []
	for m in _members:
		if m.utilization > max_util:
			max_util = m.utilization
			critical = m.id
		if m.failed:
			failed_ids.append(m.id)
		elif not m.supported:
			unsupported_ids.append(m.id)
	return {
		"max_utilization": max_util,
		"critical_member_id": critical,
		"failed_ids": failed_ids,
		"unsupported_ids": unsupported_ids,
		"unsupported_wheels": _unsupported_wheels.duplicate(),
		"ground_reaction_n": _ground_reaction,
	}
