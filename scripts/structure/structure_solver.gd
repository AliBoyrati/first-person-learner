class_name StructureSolver
extends RefCounted
## Pure-logic structural solver for the timber bridge mission.
##
## No scene nodes are needed: feed it StructMember data, a "is this point solid
## ground?" callable, and the cart's wheel loads (see CartLoads).
##
## THE MODEL (deliberately simple, see docs/design/bridge_physics.md)
## ------------------------------------------------------------------
## 1. Supports. Every beam/plank rests on things below it:
##      a) ground under its underside (sampled every 0.25 m),
##      b) driven posts whose top touches its underside,
##      c) beams whose top touches its underside and that cross under it
##         (planks never support anything: no plank-on-plank).
##    Support positions are distances along the member's HORIZONTAL axis.
##    Members tilted more than 10 degrees (or vertical) are rejected: they
##      are never supported and never carry wheels.
## 2. Stability. A member stays up if it has a support and its centre of mass
##    lies between its outermost supports. A member on ONE support balances
##    only if its centre of mass is over that support. Members resting on
##    members that fell also fall.
## 3. Loads. Each wheel force lands on the top-most standing beam/plank under
##    it whose top is within WHEEL_HEIGHT_TOL of the wheel. Each member is cut
##    into simple spans between consecutive supports. Every span is treated
##    as SIMPLY SUPPORTED (continuity over supports is ignored: conservative
##    for the sagging moment of a span, but it UNDERESTIMATES interior support
##    reactions, by up to 25 % for two equal spans, and ignores the hogging
##    moment over interior supports). Reactions (lever rule) are passed down as
##    point loads to the supporting members, down to ground or driven posts.
##    Loads beyond the outer supports are cantilevers: the moment is P*e, and
##    the lever rule extrapolated gives the reactions, one of which can be
##    NEGATIVE (uplift). Uplift means the member would tip: it falls.
## 4. Checks. Per span: M = M_point + M_uniform (adding the two maxima is
##    conservative: they peak at slightly different places);
##      sigma = M / S,  utilization = sigma / f_m,k,  failed = utilization > 1.
##    Deflection is INDICATIVE only (midspan, simply supported).
##
## PERFORMANCE: supports, stability and the self-weight ("dead") load path are
## computed once and cached. solve_loads() only redoes the wheel lookup and the
## chain of members the wheels load. Call mark_dirty() after you move, add or
## remove members or change the ground; set_members()/set_ground_check() do it
## for you.
##
## FAILURES ARE NOT LATCHED: every solve starts from the intact structure, and
## utilization/failed reflect that solve only. The game must remember a break
## (e.g. keep the member broken once it appeared in failed_ids), or use
## latched_failed_ids, which accumulates until reset_failures().
##
## Units: SI (m, kg, N, Pa).

## Utilization above this breaks the member. 1.0 = the characteristic strength
## of C24. Real design uses safety factors, so this is the "it snaps" limit.
const BREAK_FACTOR: float = 1.0
## A future "design check" score would require utilization <= DESIGN_FACTOR.
## This is the material partial factor gamma_M = 1.3 (EN 1995) ONLY. A real
## design check also applies k_mod (0.6 to 0.9 by load duration/humidity) and
## load factors (1.35 permanent, 1.5 variable), so the true allowed
## utilization of characteristic strength is about 0.4. Not used by solve().
const DESIGN_FACTOR: float = 1.0 / 1.3

## Two surfaces count as touching if their heights differ by less than this, m.
const VERTICAL_TOL: float = 0.05
## Plan-view slack when deciding if a post/beam/wheel is over a member, m.
const OVERLAP_TOL: float = 0.05
## A wheel is carried by a member only if the wheel height is within this of
## the member's top surface, m.
const WHEEL_HEIGHT_TOL: float = 0.15
## Ground is tested at the underside every GROUND_SAMPLE_STEP metres, m.
const GROUND_SAMPLE_STEP: float = 0.25
## Numeric slack of the tipping check (centroid inside the support hull), m.
const TIP_TOL: float = 0.001
## A support reaction below -UPLIFT_REL * (total force on the member) is uplift.
const UPLIFT_REL: float = 0.001
## Supports closer than this along a member are merged into one, m.
const MERGE_TOL: float = 0.01
## Crossing members must differ in direction by at least this sine (about 6
## degrees); nearly parallel pieces are not treated as supporting each other.
const MIN_CROSS_SIN: float = 0.1
## Beams/planks tilted more than this (degrees) from horizontal are rejected.
const MAX_TILT_DEG: float = 10.0
## Real deck planks are nailed to the beams they lie on. When true, a PLANK
## whose supports are all beams cannot tip or lift off: negative reactions
## (uplift) are carried by the nails and passed down to the beams as upward
## forces, and an overhang is still checked as a cantilever. Beams on posts or
## ground can still tip. Per-solver override: StructureSolver.planks_nailed.
const PLANKS_NAILED: bool = true
## Horizontal length below which a beam/plank counts as vertical, m.
const MIN_HORIZONTAL_LENGTH: float = 0.001


## Cached per-member data.
class _Node:
	extends RefCounted
	var m: StructMember
	var horizontal: bool = true
	var reject_reason: String = ""  # geometric rejection ("" = fine)
	var hlen: float = 0.0           # horizontal length, m
	var sx: float = 0.0             # start point (plan)
	var sz: float = 0.0
	var axx: float = 0.0            # horizontal unit axis
	var axz: float = 0.0
	var half_w: float = 0.0
	var top: float = 0.0
	var raw: Array[Dictionary] = []    # all geometric supports
	var valid: Array[Dictionary] = []  # those whose support member stands
	var above: int = 0                 # ordering helper
	# self-weight (dead) load path, cached
	var dead_points: Array = []        # [{pos, force}] reactions from above
	var dead_react := PackedFloat64Array()
	var dead_util: float = 0.0
	var dead_defl: float = 0.0
	var dead_axial: float = 0.0
	# wheel (live) loads of the current solve
	var live_points: Array = []
	var touched: bool = false
	# output of _process()
	var out_react := PackedFloat64Array()
	var out_util: float = 0.0
	var out_defl: float = 0.0
	var out_tips: bool = false


var _members: Array[StructMember] = []
var _nodes: Dictionary = {}  # id -> _Node
var _horizontals: Array[_Node] = []
var _order: Array[_Node] = []  # standing nodes, top of structure first
var _ground_check: Callable = Callable()
var _dirty: bool = true
var _modified: bool = false  # live failures applied, base state must be restored
var _tipped: Dictionary = {}  # id -> true: fell by tipping/uplift
var _touched: Array[_Node] = []
var _dead_ground: float = 0.0
var _live_ground: float = 0.0
var _unsupported_wheels: Array[int] = []
var _new_failed: Array[_Node] = []
var _new_tipped: Array[_Node] = []
var _dead_failed: Array[_Node] = []
var _dead_tipped: Array[_Node] = []

## Instance copy of PLANKS_NAILED (changing it rebuilds the cached state).
var planks_nailed: bool = PLANKS_NAILED:
	set(value):
		planks_nailed = value
		_dirty = true

## Ids of members that ever failed since the last reset_failures().
var latched_failed_ids: Array[int] = []


func set_members(members: Array[StructMember]) -> void:
	_members = members.duplicate()
	_dirty = true


## ground_check(point: Vector3) -> bool, true when the point is inside solid
## ground (bank or riverbed).
func set_ground_check(ground_check: Callable) -> void:
	_ground_check = ground_check
	_dirty = true


## Call after members moved/changed or the ground changed.
func mark_dirty() -> void:
	_dirty = true


## Forget the latched failures (e.g. when the player resets the bridge).
func reset_failures() -> void:
	latched_failed_ids.clear()


# ---------------------------------------------------------------------------
# Supports (cached)
# ---------------------------------------------------------------------------

## Finds all supports of all members and works out which members stand
## (self weight only). Resets every member's results. solve_loads() calls it
## when the cache is dirty.
func build_supports() -> void:
	_nodes.clear()
	_horizontals.clear()
	for m in _members:
		var n := _Node.new()
		n.m = m
		n.horizontal = m.is_horizontal()
		_nodes[m.id] = n
		if n.horizontal:
			_horizontals.append(n)
			_init_horizontal(n)
	for n in _horizontals:
		if n.reject_reason == "":
			n.raw = _find_raw_supports(n)
	_dirty = false
	_reset_state()


func _reset_state() -> void:
	_tipped.clear()
	_touched.clear()
	for n in _nodes.values():
		n.touched = false
		n.live_points = []
		var m: StructMember = n.m
		m.failed = false
		m.utilization = 0.0
		m.deflection = 0.0
		m.axial_load = 0.0
	_stabilise()
	_modified = false


func _init_horizontal(n: _Node) -> void:
	var m: StructMember = n.m
	var dx: float = m.end.x - m.start.x
	var dz: float = m.end.z - m.start.z
	n.hlen = sqrt(dx * dx + dz * dz)
	n.sx = m.start.x
	n.sz = m.start.z
	n.half_w = m.width_b * 0.5
	n.top = m.top_y()
	if n.hlen < MIN_HORIZONTAL_LENGTH:
		n.reject_reason = "vertical (no horizontal length)"
		return
	n.axx = dx / n.hlen
	n.axz = dz / n.hlen
	var tilt: float = rad_to_deg(atan2(absf(m.end.y - m.start.y), n.hlen))
	if tilt > MAX_TILT_DEG:
		n.reject_reason = "tilted %.0f degrees (max %.0f)" % [tilt, MAX_TILT_DEG]


## Centre-line height of a horizontal member at distance d along it.
func _centre_y(n: _Node, d: float) -> float:
	return n.m.start.y + (n.m.end.y - n.m.start.y) * d / n.hlen


const _PRIO_POST: int = 0
const _PRIO_BEAM: int = 1
const _PRIO_GROUND: int = 2


func _find_raw_supports(n: _Node) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var m: StructMember = n.m
	var length: float = n.hlen

	# (a) Ground under the underside. The test point sits VERTICAL_TOL below
	# the underside, so a member resting on the surface, or floating up to
	# VERTICAL_TOL above it, still counts as touching. Contiguous solid samples
	# form a "run"; only the first and last sample of a run become supports.
	if _ground_check.is_valid():
		var steps: int = ceili(length / GROUND_SAMPLE_STEP)
		var run_id: int = -1
		var in_run: bool = false
		var last_solid: float = 0.0
		var run_start: float = 0.0
		for i in steps + 1:
			var d: float = minf(float(i) * GROUND_SAMPLE_STEP, length)
			var p := Vector3(n.sx + n.axx * d, _centre_y(n, d) - m.height_h * 0.5 - VERTICAL_TOL,
					n.sz + n.axz * d)
			var solid: bool = _ground_check.call(p)
			if solid and not in_run:
				in_run = true
				run_id += 1
				run_start = d
				last_solid = d
				found.append(_support(d, -1, 0.0, run_id, _PRIO_GROUND))
			elif solid:
				last_solid = d
			elif in_run:
				in_run = false
				if last_solid > run_start:
					found.append(_support(last_solid, -1, 0.0, run_id, _PRIO_GROUND))
		if in_run and last_solid > run_start:
			found.append(_support(last_solid, -1, 0.0, run_id, _PRIO_GROUND))

	for other in _horizontals_and_posts():
		var o: StructMember = other.m
		if o.id == m.id or other.reject_reason != "":
			continue
		var rel_x: float = o.start.x - n.sx
		var rel_z: float = o.start.z - n.sz
		if not other.horizontal:
			# (b) A driven post under the member's footprint.
			if not o.driven:
				continue
			var half: float = o.width_b * 0.5
			var along: float = rel_x * n.axx + rel_z * n.axz
			var lateral: float = absf(rel_x * n.axz - rel_z * n.axx)
			if along >= -half - OVERLAP_TOL and along <= length + half + OVERLAP_TOL \
					and lateral <= n.half_w + half + OVERLAP_TOL:
				var pos: float = clampf(along, 0.0, length)
				if absf(o.top_y() - (_centre_y(n, pos) - m.height_h * 0.5)) <= VERTICAL_TOL:
					found.append(_support(pos, o.id, 0.0, -1, _PRIO_POST))
		elif o.kind == StructMember.Kind.BEAM:
			# (c) A beam crossing under the member. Intersect the plan-view
			# centre-lines: start_m + s*u = start_o + t*v (Cramer's rule).
			var denom: float = n.axx * other.axz - n.axz * other.axx  # sine of the angle
			if absf(denom) < MIN_CROSS_SIN:
				continue
			var s: float = (rel_x * other.axz - rel_z * other.axx) / denom
			var t: float = (n.axz * rel_x - n.axx * rel_z) / denom
			if s >= -OVERLAP_TOL and s <= length + OVERLAP_TOL \
					and t >= -OVERLAP_TOL and t <= other.hlen + OVERLAP_TOL:
				var sc: float = clampf(s, 0.0, length)
				var tc: float = clampf(t, 0.0, other.hlen)
				var other_top: float = _centre_y(other, tc) + o.height_h * 0.5
				if absf(other_top - (_centre_y(n, sc) - m.height_h * 0.5)) <= VERTICAL_TOL:
					found.append(_support(sc, o.id, tc, -1, _PRIO_BEAM))
	return found


func _horizontals_and_posts() -> Array:
	return _nodes.values()


func _support(pos: float, ref_id: int, ref_pos: float, run: int, prio: int) -> Dictionary:
	return {"pos": pos, "ref_id": ref_id, "ref_pos": ref_pos, "run": run, "prio": prio}


## Decides which members stand (self weight only), iterating until stable: a
## member whose supports are themselves unsupported, failed or fallen loses
## them. Sets supported and unsupported_reason on every member.
func _propagate() -> void:
	for n in _nodes.values():
		var m: StructMember = n.m
		m.unsupported_reason = ""
		if not n.horizontal:
			m.supported = m.driven and not m.failed
			if not m.driven:
				m.unsupported_reason = "post not driven"
		elif n.reject_reason != "":
			m.supported = false
			m.unsupported_reason = n.reject_reason
		elif _tipped.has(m.id):
			m.supported = false
			m.unsupported_reason = "tips over under load"
		elif not m.failed:
			m.supported = true  # optimistic start, then remove
	var changed: bool = true
	var guard: int = 0
	while changed and guard <= _members.size() + 1:
		changed = false
		guard += 1
		for n in _horizontals:
			var m: StructMember = n.m
			if n.reject_reason != "" or m.failed or _tipped.has(m.id):
				continue
			n.valid = _valid_supports(n)
			var reason: String = _stability_problem(n)
			var ok: bool = reason == ""
			if ok != m.supported:
				m.supported = ok
				changed = true
			m.unsupported_reason = reason


## Raw supports whose supporting member still stands: sorted by position and
## merged. Within MERGE_TOL the stronger kind wins: post, then beam, then ground.
func _valid_supports(n: _Node) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for s in n.raw:
		var ref_id: int = s["ref_id"]
		if ref_id >= 0:
			var ref: StructMember = (_nodes[ref_id] as _Node).m
			if not ref.supported or ref.failed:
				continue
		out.append(s)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["pos"] != b["pos"]:
			return a["pos"] < b["pos"]
		return a["prio"] < b["prio"])
	var merged: Array[Dictionary] = []
	for s in out:
		if merged.is_empty():
			merged.append(s)
			continue
		var last: Dictionary = merged[merged.size() - 1]
		if float(s["pos"]) - float(last["pos"]) > MERGE_TOL:
			merged.append(s)
		elif int(s["prio"]) < int(last["prio"]):
			merged[merged.size() - 1] = s
	return merged


## "" when stable, otherwise why not. Needs a support, and the centre of mass
## (mid-length, members are uniform) must lie between the outermost supports.
## On a single support it must be over that support (within TIP_TOL).
func _stability_problem(n: _Node) -> String:
	if n.valid.is_empty():
		return "no support"
	if _nailed(n):
		return ""
	var lo: float = n.valid[0]["pos"]
	var hi: float = n.valid[n.valid.size() - 1]["pos"]
	var centre: float = n.hlen * 0.5
	if centre < lo - TIP_TOL or centre > hi + TIP_TOL:
		return "centre of mass outside its supports (tips over)"
	return ""


## True for a plank nailed down: all its (valid) supports are beams.
func _nailed(n: _Node) -> bool:
	if not planks_nailed or n.m.kind != StructMember.Kind.PLANK or n.valid.is_empty():
		return false
	for s in n.valid:
		var ref_id: int = s["ref_id"]
		if ref_id < 0 or (_nodes[ref_id] as _Node).m.kind != StructMember.Kind.BEAM:
			return false
	return true


## Topological order of standing members: a member comes before everything it
## rests on. (Kahn's algorithm on the valid supports.)
func _rebuild_order() -> void:
	_order.clear()
	var stack: Array[_Node] = []
	for n in _nodes.values():
		n.above = 0
	for n in _horizontals:
		if _standing(n):
			for s in n.valid:
				var ref_id: int = s["ref_id"]
				if ref_id >= 0:
					(_nodes[ref_id] as _Node).above += 1
	for n in _nodes.values():
		if _standing(n) and n.above == 0:
			stack.append(n)
	while not stack.is_empty():
		var n: _Node = stack.pop_back()
		_order.append(n)
		if n.horizontal:
			for s in n.valid:
				var ref_id: int = s["ref_id"]
				if ref_id >= 0:
					var ref: _Node = _nodes[ref_id]
					ref.above -= 1
					if ref.above == 0:
						stack.append(ref)


func _standing(n: _Node) -> bool:
	return n.m.supported and not n.m.failed


## Propagate + order + self-weight load path, repeated until nothing new
## breaks or tips under its own weight.
func _stabilise() -> void:
	var guard: int = 0
	while guard <= _members.size() + 1:
		guard += 1
		_propagate()
		_rebuild_order()
		_compute_dead()
		if _dead_failed.is_empty() and _dead_tipped.is_empty():
			break
		for n in _dead_failed:
			n.m.failed = true
		for n in _dead_tipped:
			_tipped[n.m.id] = true


# ---------------------------------------------------------------------------
# Loads
# ---------------------------------------------------------------------------

## Single point load of load_mass (kg) at load_position. Thin wrapper over
## solve_loads(); prefer CartLoads.wheel_loads() for a realistic cart.
func solve(load_position: Vector3, load_mass: float) -> Dictionary:
	var single: Array[Dictionary] = [
		{"position": load_position, "force": load_mass * Timber.GRAVITY}]
	return solve_loads(single)


## Checks every member for a set of downward point loads.
## Each load is {"position": Vector3 (world), "force": float (N, downward)}.
## A load lands on the top-most standing beam/plank under it, whose top is
## within WHEEL_HEIGHT_TOL of the load. A load that is not over any such
## member is ignored (the cart falls there) and its index is reported in
## "unsupported_wheels". Members that break (or tip) are removed and the
## loads recomputed (progressive collapse) until stable. Every call starts
## from the intact structure (failures are not latched, see latched_failed_ids).
## Returns {max_utilization, critical_member_id, failed_ids, unsupported_ids,
## unsupported_wheels (indices into `loads`), ground_reaction_n,
## latched_failed_ids}. Per-member results are written onto the StructMembers.
func solve_loads(loads: Array[Dictionary]) -> Dictionary:
	if _dirty:
		build_supports()
	elif _modified:
		_reset_state()
	var guard: int = 0
	while guard <= _members.size():
		guard += 1
		_compute_live(loads)
		if _new_failed.is_empty() and _new_tipped.is_empty():
			break
		_modified = true
		for n in _new_failed:
			n.m.failed = true  # keeps the utilization it failed with
		for n in _new_tipped:
			_tipped[n.m.id] = true
		_stabilise()
	return _summary()


## True if a standing deck member (beam/plank) is under the point and its top
## is within WHEEL_HEIGHT_TOL of the point's height (ignore_height = true
## checks the plan position only).
func total_load_path_ok(load_position: Vector3, ignore_height: bool = false) -> bool:
	if _dirty:
		build_supports()
	return _find_deck(load_position, not ignore_height) != null


## Self weight only: loads every standing member from the top down.
func _compute_dead() -> void:
	_dead_failed.clear()
	_dead_tipped.clear()
	_dead_ground = 0.0
	for n in _nodes.values():
		n.dead_points = []
		n.dead_axial = 0.0
		n.dead_util = 0.0
		n.dead_defl = 0.0
		if not n.m.failed:
			n.m.utilization = 0.0
			n.m.deflection = 0.0
			n.m.axial_load = 0.0
	for n in _order:
		if not n.horizontal:
			var total: float = n.m.mass * Timber.GRAVITY
			for pl in n.dead_points:
				total += float(pl["force"])
			n.dead_axial = total
			n.m.axial_load = total
			_dead_ground += total
			continue
		_process(n, n.dead_points)
		n.dead_react = n.out_react
		n.dead_util = n.out_util
		n.dead_defl = n.out_defl
		n.m.utilization = n.out_util
		n.m.deflection = n.out_defl
		if n.out_util > BREAK_FACTOR:
			_dead_failed.append(n)
		elif n.out_tips:
			_dead_tipped.append(n)
		for i in n.valid.size():
			var s: Dictionary = n.valid[i]
			var ref_id: int = s["ref_id"]
			if ref_id < 0:
				_dead_ground += n.out_react[i]
			else:
				(_nodes[ref_id] as _Node).dead_points.append(
						{"pos": s["ref_pos"], "force": n.out_react[i]})


## Wheel loads on top of the cached self-weight state. Only the members the
## wheels load, and those below them, are re-evaluated.
func _compute_live(wheel_loads: Array[Dictionary]) -> void:
	_new_failed.clear()
	_new_tipped.clear()
	_unsupported_wheels.clear()
	_live_ground = 0.0
	for n in _touched:  # back to the self-weight results
		n.live_points = []
		n.touched = false
		if not n.m.failed:  # a broken member keeps the numbers it broke with
			n.m.utilization = n.dead_util
			n.m.deflection = n.dead_defl
			n.m.axial_load = n.dead_axial
	_touched.clear()

	for w_index in wheel_loads.size():
		var wl: Dictionary = wheel_loads[w_index]
		var at: Vector3 = wl["position"]
		var deck: _Node = _find_deck(at, true)
		if deck == null:
			_unsupported_wheels.append(w_index)
			continue
		var along: float = clampf((at.x - deck.sx) * deck.axx + (at.z - deck.sz) * deck.axz,
				0.0, deck.hlen)
		deck.live_points.append({"pos": along, "force": float(wl["force"])})
		_touch(deck)

	for n in _order:  # top of the structure first
		if not n.touched:
			continue
		if not n.horizontal:
			# TODO: check buckling (Euler: P_cr = pi^2 E I / (K L)^2) and
			# crushing; for now a driven post simply carries what it is given.
			var extra: float = 0.0
			for pl in n.live_points:
				extra += float(pl["force"])
			n.m.axial_load = n.dead_axial + extra
			_live_ground += extra
			continue
		_process(n, n.dead_points + n.live_points)
		n.m.utilization = n.out_util
		n.m.deflection = n.out_defl
		if n.out_util > BREAK_FACTOR:
			_new_failed.append(n)
		elif n.out_tips:
			_new_tipped.append(n)
		# Pass on only the change caused by the wheels; the self-weight part is
		# already in the lower members' dead loads.
		for i in n.valid.size():
			var delta: float = n.out_react[i] - n.dead_react[i]
			var s: Dictionary = n.valid[i]
			var ref_id: int = s["ref_id"]
			if ref_id < 0:
				_live_ground += delta
			else:
				var ref: _Node = _nodes[ref_id]
				ref.live_points.append({"pos": s["ref_pos"], "force": delta})
				_touch(ref)


func _touch(n: _Node) -> void:
	if not n.touched:
		n.touched = true
		_touched.append(n)


## Top-most standing beam/plank whose footprint contains the point (plan
## view) and, with check_height, whose top is within WHEEL_HEIGHT_TOL of it.
func _find_deck(point: Vector3, check_height: bool) -> _Node:
	var best: _Node = null
	var best_lateral: float = 0.0
	for n in _horizontals:
		var m: StructMember = n.m
		if not m.supported or m.failed:
			continue
		var dx: float = point.x - n.sx
		var dz: float = point.z - n.sz
		var along: float = dx * n.axx + dz * n.axz
		if along < -OVERLAP_TOL or along > n.hlen + OVERLAP_TOL:
			continue
		var lateral: float = absf(dx * n.axz - dz * n.axx)
		if lateral > n.half_w + OVERLAP_TOL:
			continue
		if check_height and absf(point.y - n.top) > WHEEL_HEIGHT_TOL:
			continue
		# Top-most wins; among members at the same height (neighbouring planks)
		# the one whose centre-line is closest to the point.
		if best == null or n.top > best.top + 0.001 \
				or (absf(n.top - best.top) <= 0.001 and lateral < best_lateral):
			best = n
			best_lateral = lateral
	return best


## Distributes the loads on one beam/plank over its supports and checks it.
## `points` are the point loads on it: [{pos (m along), force (N)}]. Includes
## its own weight. Writes out_react (one reaction per valid support, N),
## out_util, out_defl, out_tips.
func _process(n: _Node, points: Array) -> void:
	var m: StructMember = n.m
	var length: float = n.hlen
	var w: float = m.mass * Timber.GRAVITY / length  # self weight per metre of plan length
	var sup: Array[Dictionary] = n.valid
	var count: int = sup.size()
	var s_mod: float = BeamMath.section_modulus(m.width_b, m.height_h)
	var i_sec: float = BeamMath.second_moment(m.width_b, m.height_h)
	var reactions := PackedFloat64Array()
	reactions.resize(count)

	var first: float = sup[0]["pos"]
	var last: float = sup[count - 1]["pos"]
	# Overhangs act as cantilevers: M = w e^2 / 2 (self weight) + P e (loads).
	var left_over: float = first
	var right_over: float = length - last
	var left_moment: float = w * left_over * left_over * 0.5
	var right_moment: float = w * right_over * right_over * 0.5
	var total_force: float = m.mass * Timber.GRAVITY
	var moment_sum: float = total_force * length * 0.5  # for the centroid

	# Self weight of the overhangs acts at half their length beyond the support.
	if count >= 2:
		_overhang_left(reactions, sup, w * left_over, left_over * 0.5)
		_overhang_right(reactions, sup, w * right_over, right_over * 0.5)

	# Sort the point loads into spans (or overhangs).
	var span_x: Array[PackedFloat64Array] = []
	var span_p: Array[PackedFloat64Array] = []
	for i in maxi(count - 1, 0):
		span_x.append(PackedFloat64Array())
		span_p.append(PackedFloat64Array())
	for pl in points:
		var a: float = pl["pos"]
		var p: float = pl["force"]
		total_force += p
		moment_sum += p * a
		if a <= first:
			left_moment += p * (first - a)
			if count >= 2:
				_overhang_left(reactions, sup, p, first - a)
		elif a >= last:
			right_moment += p * (a - last)
			if count >= 2:
				_overhang_right(reactions, sup, p, a - last)
		else:
			for i in count - 1:
				if a <= float(sup[i + 1]["pos"]):
					span_x[i].append(a - float(sup[i]["pos"]))
					span_p[i].append(p)
					break

	var worst_util: float = BeamMath.utilization(
			BeamMath.bending_stress(maxf(left_moment, right_moment), s_mod))
	var worst_defl: float = 0.0
	for i in count - 1:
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
		worst_util = maxf(worst_util, BeamMath.utilization(BeamMath.bending_stress(moment, s_mod)))
		# Indicative deflection at midspan (simply supported, superposed).
		var defl: float = BeamMath.deflection_uniform(w, ls, Timber.E0_MEAN, i_sec)
		for k in span_x[i].size():
			defl += BeamMath.deflection_point_load_midspan(span_p[i][k], span_x[i][k], ls,
					Timber.E0_MEAN, i_sec)
		worst_defl = maxf(worst_defl, defl)

	# Tipping. One support: the centroid of self weight + loads must be over it.
	# Several: no reaction may be negative (that support would lift off).
	var tips: bool = false
	if _nailed(n):
		if count == 1:
			reactions[0] = total_force
	elif count == 1:
		reactions[0] = total_force
		tips = absf(moment_sum / total_force - first) > TIP_TOL
	else:
		for i in count:
			if reactions[i] < -UPLIFT_REL * total_force:
				tips = true
	n.out_react = reactions
	n.out_util = worst_util
	n.out_defl = worst_defl
	n.out_tips = tips


## A force F at distance `arm` beyond the first support (left overhang) is
## shared with the lever rule extrapolated over the first span:
## R_first = F (ls + arm)/ls, R_second = -F arm/ls (negative = uplift).
func _overhang_left(reactions: PackedFloat64Array, sup: Array[Dictionary], force: float, arm: float) -> void:
	var ls: float = float(sup[1]["pos"]) - float(sup[0]["pos"])
	reactions[0] += force * (ls + arm) / ls
	reactions[1] -= force * arm / ls


func _overhang_right(reactions: PackedFloat64Array, sup: Array[Dictionary], force: float, arm: float) -> void:
	var c: int = sup.size()
	var ls: float = float(sup[c - 1]["pos"]) - float(sup[c - 2]["pos"])
	reactions[c - 1] += force * (ls + arm) / ls
	reactions[c - 2] -= force * arm / ls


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
			if not latched_failed_ids.has(m.id):
				latched_failed_ids.append(m.id)
		elif not m.supported:
			unsupported_ids.append(m.id)
	return {
		"max_utilization": max_util,
		"critical_member_id": critical,
		"failed_ids": failed_ids,
		"unsupported_ids": unsupported_ids,
		"unsupported_wheels": _unsupported_wheels.duplicate(),
		"ground_reaction_n": _dead_ground + _live_ground,
		"latched_failed_ids": latched_failed_ids.duplicate(),
	}
