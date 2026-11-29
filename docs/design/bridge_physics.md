# Bridge physics: what the game calculates

The timber bridge mission does not use a physics engine to decide whether a
bridge holds. It uses the same hand calculations a structural engineer uses for
a quick check. The code is in `scripts/structure/` and runs without any scene,
so it is easy to test (`tests/`).

All units are SI: metres, kilograms, newtons (N), pascals (Pa = N/m²).
Y is up, the bridge spans along X, the river runs along Z.

## What is modelled

- **Pieces:** beams, planks (both lie roughly horizontal) and posts (vertical).
- **Material:** softwood strength class C24 (`timber.gd`, from EN 338):
  - bending strength f_m,k = 24 MPa
  - stiffness E = 11 GPa
  - density 420 kg/m³
- **Load:** the cart, as four wheel point forces (`cart_loads.gd`). A two-axle
  hand/ox cart has a wheelbase of about 1.5 m and a track of about 1.2 m; with
  the load centred each wheel carries F = m · g / 4 (g = 9.81 m/s²). A 1500 kg
  cart puts 3679 N on each wheel. One cart as a single point would be far too
  harsh on planks, because real wheels spread the weight over two lines.
- **Own weight:** every piece weighs volume × density and loads what is below it.

## How a bridge is checked

1. **Supports.** For each beam/plank the solver finds what it rests on:
   ground under it (tested every 0.25 m), driven posts under it, or beams
   crossing under it. Tolerance: surfaces within 0.05 m count as touching.
   Pieces tilted more than 10° from horizontal (or vertical) are never
   supported and never carry wheels. Positions and spans use the horizontal
   length. Only beams support other pieces from below: **a plank never
   supports anything (no plank-on-plank)**, and a driven post beats ground or
   a beam when supports lie within 1 cm of each other.
2. **Does it stand?** A piece needs support, and the centre of its weight
   must lie between its outermost supports, otherwise it tips and falls. On a
   **single support** it balances only if the centre of weight, including the
   loads on it, is exactly over that support (1 mm slack). Under load the
   rule is: **no support may lift off** (a negative reaction, uplift, means the
   piece tips and falls). A piece resting on something that fell also falls.
   Each piece reports why it is unsupported in `unsupported_reason`.
   Exception: **planks are nailed** to the beams they lie on (`PLANKS_NAILED`,
   or `solver.planks_nailed`). A plank resting only on beams never tips or lifts
   off; its overhangs are still checked as cantilevers. Beams on posts or
   ground can still tip.
3. **Load path.** Each wheel's force lands on the top-most piece under it,
   **provided the wheel is within 0.15 m of that piece's top surface**
   (a wheel far below or above a deck is not carried).
   **One wheel loads one plank** (the closest, if several overlap): planks do
   not share a wheel.
   A wheel that is not over any standing piece is ignored (the cart falls
   there) and reported as an unsupported wheel.
   A piece with only one support (or overhangs) is checked as a cantilever:
   M = P·e + w·e²/2 on each side of the support, with e the overhang length.
   That piece is cut into spans between its supports. Each span passes its
   load to the supports at both ends (the lever rule), and those loads are
   passed on to the pieces below, down to the ground or a driven post.
4. **Bending check** for each span:

   | Quantity | Formula |
   |---|---|
   | Section modulus | S = b·h² / 6 |
   | Second moment of area | I = b·h³ / 12 |
   | Moment, point load P at distance a | M = P·a·(L − a) / L |
   | Moment, own weight w (N/m) | M = w·L² / 8 |
   | Stress | σ = M / S |
   | **Utilization** | σ / f_m,k |
   | Deflection, point load | δ = P·a²·(L − a)² / (3·E·I·L) |
   | Deflection, own weight | δ = 5·w·L⁴ / (384·E·I) |

   b is the horizontal width, h the vertical depth. Because S grows with h²,
   **a beam on edge is twice as strong as the same beam flat** when h = 2b.
5. **Deflection** is an indicative midspan estimate (simply supported spans,
   loads superposed); it is not used for breaking.
6. **Break.** Utilization above 1.0 means the piece breaks. The cart then
   falls onto whatever is below, and the check repeats (progressive collapse).

Worked example 1: 100 × 200 mm beam, 4 m span, 750 kg at mid-span.
P = 7358 N, M = 7358 N·m, S = 6.67·10⁻⁴ m³, σ = 11.0 MPa, utilization 0.46.

Worked example 2 (game plank, 0.20 m wide × 0.04 m thick, 1500 kg cart):
- Wheels over the beams: the plank hardly bends, the beam takes two wheel
  loads: M = 3679 × 1.25 = 4599 N·m, σ = 6.9 MPa, utilization about 0.29.
- Beams moved inward so the wheels are 0.3 m outside them: each plank is a
  cantilever, M = 3679 × 0.3 + own weight ≈ 1110 N·m, S = 5.33·10⁻⁵ m³,
  σ = 20.8 MPa, utilization 0.87. A 2000 kg cart would break it.
Lesson: put the beams under the wheel tracks.

## Simplifications (on purpose)

- Every span is **simply supported**. Ignoring continuity is conservative for
  the sagging moment in a span, but it **underestimates interior support
  reactions (up to 25 % for two equal spans)** and ignores hogging moments
  over interior supports.
- Point-load moment and own-weight moment are **added**, although their peaks
  are at slightly different places. Conservative.
- Overhangs past the outer supports are cantilevers (M = w·e²/2 + P·e). The
  reactions come from the lever rule extended past the support; a negative
  one means uplift, so the piece tips.
- A span lying fully on one patch of ground does not bend.
- Posts only carry compression. **No buckling or crushing check yet** (TODO).
- No shear, bearing, joints, lateral/torsional buckling, moisture, creep,
  dynamic or moving-load effects. The cart is a static point.
- Pieces are assumed uniform, straight and defect-free; each wheel is a point
  and the weight is split equally over the four wheels.
- Crossing pieces must differ in direction by at least about 6°; side-by-side
  parallel pieces do not support each other.
- A piece is lost if it tips: its centre of mass must be between supports.
- The 1.0 limit is the *characteristic* strength (the 5 % value from EN 338),
  not a design value. `DESIGN_FACTOR` (1/1.3 ≈ 0.77) is only the material
  partial factor γ_M = 1.3. A full EN 1995 design check also applies k_mod
  (0.6 to 0.9) and load factors (1.35 / 1.5), which brings the allowed
  utilization of the characteristic strength to about 0.4. It is reserved for
  a future "would this pass a design check" score; nothing uses it yet.

## Tuning

Everything is a named constant:

| Constant | File | Meaning |
|---|---|---|
| `F_M_K`, `E0_MEAN`, `DENSITY_MEAN`, `GRAVITY` | `timber.gd` | material |
| `BREAK_FACTOR` | `structure_solver.gd` | utilization at which a piece breaks |
| `DESIGN_FACTOR` | `structure_solver.gd` | future design-check threshold |
| `VERTICAL_TOL`, `OVERLAP_TOL` | `structure_solver.gd` | how close counts as touching (m) |
| `WHEEL_HEIGHT_TOL` | `structure_solver.gd` | wheel to deck top distance (m) |
| `MAX_TILT_DEG` | `structure_solver.gd` | steepest beam/plank still accepted |
| `GROUND_SAMPLE_STEP` | `structure_solver.gd` | ground test spacing (m) |
| `TIP_TOL`, `UPLIFT_REL`, `MERGE_TOL`, `MIN_CROSS_SIN` | `structure_solver.gd` | tipping, uplift, merging, crossing |

To make the game easier, use a stronger material class (for example C30: f_m,k = 30 MPa, E = 12 GPa, 460 kg/m³).
To make it more realistic, break pieces at `DESIGN_FACTOR` instead of
`BREAK_FACTOR`.

## Using the solver

```gdscript
var solver := StructureSolver.new()
solver.set_members(members)                       # Array[StructMember]
solver.set_ground_check(func(p: Vector3) -> bool: return terrain_is_solid(p))
var wheels := CartLoads.wheel_loads(cart_position, cart_heading, cart_mass_kg)
var result := solver.solve_loads(wheels)   # each: {"position": Vector3, "force": N}
# result: max_utilization, critical_member_id, failed_ids, unsupported_ids,
#         unsupported_wheels (indices into `wheels`), ground_reaction_n
# solve(position, mass) is a single-point-load shortcut.
#
# Supports are cached. Call solver.mark_dirty() after moving, adding or
# removing members or changing the ground (set_members/set_ground_check do it).
# A solve takes about 0.25 ms for 100 members and 4 wheels.
```

Per-piece results (`utilization`, `deflection`, `failed`, `supported`,
`unsupported_reason`, `axial_load`) are written onto each `StructMember`.

**Failures are not latched.** Every solve starts from the intact bridge, so
`failed` and `utilization` describe that solve only (the heaviest moment of
the cart's trip is the one that matters). The game must remember a break, or
use `latched_failed_ids` (returned in the result; accumulates until
`solver.reset_failures()`). Build members with
`StructMember.create(...)`, which computes the mass.

## Tests

```
tools/godot/godot --headless --script tests/run_tests.gd
```
