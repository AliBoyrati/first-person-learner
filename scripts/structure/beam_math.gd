class_name BeamMath
extends RefCounted
## Textbook beam formulas for a simply supported beam (pinned at both ends).
##
## Units (SI): lengths m, forces N, line loads N/m, moments N*m,
## stresses Pa, E in Pa, I in m^4, S in m^3.
##
## Section convention: b = horizontal width, h = vertical depth. Bending is
## about the horizontal axis, so a beam stands "tall" when h > b (strong way)
## and lies "flat" when h < b (weak way).


## Section modulus S = b h^2 / 6   (m^3). Bending stress = M / S.
static func section_modulus(b: float, h: float) -> float:
	return b * h * h / 6.0


## Second moment of area I = b h^3 / 12   (m^4). Stiffness is E * I.
static func second_moment(b: float, h: float) -> float:
	return b * h * h * h / 12.0


## Bending moment under a point load P at distance a from the left support,
## beam length L:   M(a) = P a (L - a) / L   (N*m). This is the moment right
## under the load, which is also the maximum for a single point load.
static func moment_point_load(p: float, a: float, length: float) -> float:
	return p * a * (length - a) / length


## Maximum moment from a uniform load w (N/m) over the whole span:
## M_max = w L^2 / 8   (N*m), at mid-span.
static func max_moment_uniform(w: float, length: float) -> float:
	return w * length * length / 8.0


## Maximum moment from several point loads (positions x_k from the left
## support, forces P_k). The moment diagram of point loads is a polyline whose
## peak is always under one of the loads, so we evaluate it exactly there:
##   R_left = sum P_k (L - x_k) / L
##   M(x_j) = R_left x_j - sum_{x_k < x_j} P_k (x_j - x_k)
## Loads are sorted by position and the sums accumulated, so this is O(n log n).
static func max_moment_point_loads(length: float, xs: PackedFloat64Array, ps: PackedFloat64Array) -> float:
	var count: int = xs.size()
	if count == 0:
		return 0.0
	var r_left: float = 0.0
	var loads: Array[Vector2] = []  # (x, P), sorted by x by Vector2's ordering
	for k in count:
		r_left += ps[k] * (length - xs[k]) / length
		loads.append(Vector2(xs[k], ps[k]))
	loads.sort()
	var m_max: float = 0.0
	var p_left: float = 0.0   # sum of P_k left of the current load
	var pm_left: float = 0.0  # sum of P_k * x_k left of the current load
	for load in loads:
		var m: float = r_left * load.x - (p_left * load.x - pm_left)
		m_max = maxf(m_max, m)
		p_left += load.y
		pm_left += load.y * load.x
	return m_max


## Bending stress sigma = M / S   (Pa).
static func bending_stress(moment: float, section_mod: float) -> float:
	return moment / section_mod


## Utilization = sigma / f_m,k. 1.0 means "at the characteristic strength".
static func utilization(sigma: float, f_m_k: float = Timber.F_M_K) -> float:
	return sigma / f_m_k


## Deflection under a point load P at distance a (measured at the load):
##   delta = P a^2 (L - a)^2 / (3 E I L)   (m)
## For a at mid-span this reduces to the familiar P L^3 / (48 E I).
static func deflection_point_load(p: float, a: float, length: float, e: float, i: float) -> float:
	var b: float = length - a
	return p * a * a * b * b / (3.0 * e * i * length)


## Mid-span deflection under a uniform load w (N/m):
##   delta = 5 w L^4 / (384 E I)   (m)
static func deflection_uniform(w: float, length: float, e: float, i: float) -> float:
	return 5.0 * w * pow(length, 4.0) / (384.0 * e * i)


## Deflection AT MID-SPAN under a point load P at distance a from the left
## support (superposition-friendly; use this when adding up several loads):
##   delta_mid = P a (3 L^2 - 4 a^2) / (48 E I)   for a <= L/2, mirrored otherwise.
## Equals P L^3 / (48 E I) for a = L/2. Indicative only.
static func deflection_point_load_midspan(p: float, a: float, length: float, e: float, i: float) -> float:
	var near: float = minf(a, length - a)
	return p * near * (3.0 * length * length - 4.0 * near * near) / (48.0 * e * i)
