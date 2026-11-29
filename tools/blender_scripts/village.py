"""Generate a small riverside village and export it as .glb files.

Run from the project root:

    /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup \
        --python tools/blender_scripts/village.py

Needs the textures first:  python3 tools/blender_scripts/fetch_textures.py
Output: assets/models/village/*.glb

Everything is in meters. Change a constant below and rerun to tweak a model.
Axes in Blender: X = length, Y = width, Z = up. (Godot gets Y-up after export.)
Every model has its origin at the bottom centre (ground contact at z = 0) and
its front (the door side) facing Blender -Y, which is Godot +Z after export.
The fence models are the exception: see FENCE below.

How the houses are built (so you can follow the code):
  * Each wall is a flat grid of quads. The grid lines run through the edges of
    the doors and windows, so the openings are simply grid cells we leave out.
  * Each opening gets a small recess (5 cm for the door) with a back face:
    dark glass for a window, timber for a door. The mesh stays a closed shell,
    with no real holes and no hidden room inside. That is cheap to draw.
  * The roof is a thin "chevron" slab (a tent shape) extruded along X.
"""

import math
import os
import random
import sys
import zlib

import bmesh
import bpy
from mathutils import Matrix, Vector

# Make "import common" work when Blender runs this file.
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402

OUTPUT_DIR = os.path.join(common.PROJECT_ROOT, "assets", "models", "village")

# --- Materials ------------------------------------------------------------------
# key -> ("texture", Poly Haven id, tile size used only if info.json is missing)
#     or ("plain", (r, g, b), roughness) for a flat color without a texture.
MATERIALS = {
    "plaster": ("texture", "white_stucco", 2.0),
    "stone": ("texture", "rough_block_wall", 3.0),
    "clay": ("texture", "clay_roof_tiles", 4.0),
    "slate": ("texture", "roof_slates_02", 3.0),
    "wood": ("texture", "rough_wood", 0.5),
    "bark": ("texture", "bark_brown_01", 1.0),
    "rope": ("texture", "hessian_230", 0.05),
    "glass": ("plain", (0.015, 0.02, 0.03), 0.1),
    "water": ("plain", (0.01, 0.03, 0.035), 0.05),
    "iron": ("plain", (0.03, 0.03, 0.03), 0.6),
}

# --- Rope (same proportions as bridge_parts.py) ---------------------------------
ROPE_DIAMETER = 0.016      # 16 mm
ROPE_SIDES = 6

# --- Houses (meters) ------------------------------------------------------------
PLINTH_OVERHANG = 0.03     # the stone plinth sticks out this far past the wall
WALL_HEIGHT = 2.6          # from the top of the plinth up to the eaves
DOOR_WIDTH = 0.9
DOOR_HEIGHT = 2.0
DOOR_RECESS = 0.05         # the door sits 5 cm behind the wall surface
WINDOW_WIDTH = 0.8
WINDOW_HEIGHT = 1.0
WINDOW_SILL = 0.9          # window bottom above the plinth top
WINDOW_RECESS = 0.08
ROOF_THICKNESS = 0.08
CHIMNEY_SIZE = 0.5

HOUSE_A = dict(
    name="house_small_a", length=5.0, width=4.0, plinth=0.4, pitch=35, overhang=0.3,
    wall="plaster", roof="clay",
    door=("front", 0.0),                          # (wall, centre along the wall)
    windows=[("front", -1.5), ("front", 1.5), ("back", 0.0)],
    chimney_x=1.9, porch=False,
)
HOUSE_B = dict(
    name="house_small_b", length=6.0, width=4.5, plinth=0.25, pitch=32, overhang=0.35,
    wall="stone", roof="slate",
    door=("front", -1.3),
    windows=[("front", 0.9), ("front", 2.3), ("back", -1.2), ("back", 1.2)],
    chimney_x=-2.3, porch=True,
)
PORCH_DEPTH = 1.4          # lean-to porch of house B: how far it reaches out

# --- Well -----------------------------------------------------------------------
WELL_OUTER_DIAMETER = 1.4
WELL_HEIGHT = 0.8
WELL_WALL = 0.25
WELL_WATER_DEPTH = 0.5     # water surface below the rim
WELL_SIDES = 16
WELL_POST = 0.12           # square timber posts
WELL_POST_HEIGHT = 2.0
WELL_BUCKET_HEIGHT = 0.28  # the wooden bucket is about 0.3 m
WELL_BUCKET_BOTTOM = 0.88  # bucket bottom above the ground (just over the rim)

# --- Fence ----------------------------------------------------------------------
# FENCE: unlike the other models the origin is the base of the FIRST post
# (x = 0), because the fence is a repeating panel. fence_2m has posts at x = 0
# and x = 2, so you place the next panel 2 m further along X. The second post
# of one panel and the first post of the next panel are then at the same spot
# (identical geometry), which is how the "shared post" works. Use fence_post
# only for a loose end post (it is centred on x = 0 like the panel's posts).
FENCE_POST = 0.1           # square post
FENCE_POST_HEIGHT = 1.1
FENCE_RAIL_HEIGHT = 0.08
FENCE_RAIL_DEPTH = 0.06
FENCE_RAIL_Z = (0.45, 0.85)  # bottom of each rail
GATE_LEAF_THICKNESS = 0.04

# --- Small props ----------------------------------------------------------------
CRATE_SIZE = 0.6
WOODPILE_LOG_LENGTH = 0.5
WOODPILE_LOG_RADIUS = 0.065
WOODPILE_ROWS = [8, 7, 6, 5]   # logs per row, bottom to top
LOG_SIDES = 8


# ==================================================================================
# Small mesh-building toolkit
# ==================================================================================
class Part:
    """One model under construction: a bmesh plus the materials it uses."""

    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()
        self.keys = []             # material keys, in material slot order

    def paint(self, faces, key, uv="box", grain=None):
        """Give faces a material and real-world UVs.

        uv "box":   projected along each face's dominant axis (like a cube).
        uv "slope": rows of tiles parallel to the X axis (for roofs).
        grain:      0/1/2 = X/Y/Z, which way the wood grain runs. None = the
                    longest direction of the faces (right for beams and planks).
        """
        if key not in self.keys:
            self.keys.append(key)
        slot = self.keys.index(key)
        for face in faces:
            face.material_index = slot
        kind, a, b = MATERIALS[key]
        if kind != "texture":
            return
        tile = common.tile_size(a, b)
        if uv == "slope":
            common.apply_slope_uvs(self.bm, tile, self.name, faces)
            return
        if grain is None and key not in ("wood", "bark"):
            grain = 2          # walls, stone, plaster: the texture's "up" is always up
        if grain is None:
            coords = [v.co for f in faces for v in f.verts]
            extent = [max(c[i] for c in coords) - min(c[i] for c in coords) for i in range(3)]
            grain = max(range(3), key=lambda i: extent[i])
        common.apply_box_uvs(self.bm, tile, grain, self.name, faces)

    def to_object(self):
        """Make the scene object (flat shading, except faces marked smooth)."""
        mesh = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(mesh)          # keeps each face's smooth flag
        self.bm.free()
        for key in self.keys:
            mesh.materials.append(make_material(key))
        obj = bpy.data.objects.new(self.name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        return obj


def make_material(key):
    kind, a, b = MATERIALS[key]
    if kind == "texture":
        return common.make_material(a)
    return common.make_plain_material(key, a, b)


def add_face(bm, verts, outward):
    """Make a face and flip it if its normal does not point along `outward`."""
    face = bm.faces.new(verts)
    face.normal_update()               # bmesh does not fill in the normal by itself
    if face.normal.dot(Vector(outward)) < 0:
        face.normal_flip()
    return face


def box(bm, lo, hi, skip=(), frame=None):
    """An axis-aligned box from corner lo to corner hi. Returns its faces.

    frame: optional (origin, s_axis, n_axis, t_axis): lo/hi are then (s, n, t)
    coordinates in that frame (used to place things on a wall: s along the
    wall, n out of the wall, t up). Default is the world X, Y, Z.
    skip: faces to leave out, "-x" "+x" "-y" "+y" "-z" "+z" (in frame axes),
    e.g. the bottom, which is never seen.
    """
    origin, sx, sy, sz = frame or (Vector((0, 0, 0)), Vector((1, 0, 0)),
                                   Vector((0, 1, 0)), Vector((0, 0, 1)))
    v = [[[bm.verts.new(origin + sx * x + sy * y + sz * z) for z in (lo[2], hi[2])]
          for y in (lo[1], hi[1])] for x in (lo[0], hi[0])]
    quads = (
        ("-x", [v[0][0][0], v[0][1][0], v[0][1][1], v[0][0][1]], -sx),
        ("+x", [v[1][0][0], v[1][1][0], v[1][1][1], v[1][0][1]], sx),
        ("-y", [v[0][0][0], v[1][0][0], v[1][0][1], v[0][0][1]], -sy),
        ("+y", [v[0][1][0], v[1][1][0], v[1][1][1], v[0][1][1]], sy),
        ("-z", [v[0][0][0], v[1][0][0], v[1][1][0], v[0][1][0]], -sz),
        ("+z", [v[0][0][1], v[1][0][1], v[1][1][1], v[0][1][1]], sz),
    )
    return [add_face(bm, q, out) for name, q, out in quads if name not in skip]


def timber(part, lo, hi, skip=(), frame=None):
    """A box of sawn wood with the grain along its longest side."""
    faces = box(part.bm, lo, hi, skip, frame)
    part.paint(faces, "wood")
    return faces


def prism(bm, poly, x0, x1):
    """Extrude a polygon given as (y, z) points along X from x0 to x1."""
    area = sum(p[0] * q[1] - q[0] * p[1] for p, q in zip(poly, poly[1:] + poly[:1]))
    if area < 0:                       # make it counter-clockwise
        poly = poly[::-1]
    ring0 = [bm.verts.new((x0, y, z)) for y, z in poly]
    ring1 = [bm.verts.new((x1, y, z)) for y, z in poly]
    faces = [add_face(bm, ring0, (-1, 0, 0)), add_face(bm, ring1, (1, 0, 0))]
    n = len(poly)
    for i in range(n):
        j = (i + 1) % n
        dy, dz = poly[j][0] - poly[i][0], poly[j][1] - poly[i][1]
        outward = (0, dz, -dy)         # right-hand side of a counter-clockwise edge
        faces.append(add_face(bm, [ring0[i], ring0[j], ring1[j], ring1[i]], outward))
    return faces


def gable_roof(part, key, half_width, eave_z, pitch_deg, x0, x1, overhang, thickness):
    """A gable roof slab with its ridge along X.

    The underside runs from the top of the wall at y = +-half_width (height
    eave_z) up to the ridge at y = 0. Returns the ridge height of the underside.
    """
    slope = math.tan(math.radians(pitch_deg))
    thick_v = thickness / math.cos(math.radians(pitch_deg))
    y_out = half_width + overhang
    z_eave = eave_z - overhang * slope
    z_ridge = eave_z + half_width * slope
    poly = [(-y_out, z_eave), (0, z_ridge), (y_out, z_eave),
            (y_out, z_eave + thick_v), (0, z_ridge + thick_v), (-y_out, z_eave + thick_v)]
    part.paint(prism(part.bm, poly, x0, x1), key, uv="slope")
    return z_ridge


def cylinder(part, key, center, axis, radius, length, sides, caps=True, smooth=True, seed=""):
    """A round log along one world axis (0 = X, 1 = Y, 2 = Z), centred on `center`.

    UVs follow the log: U around it, V along it, in meters.
    """
    bm = part.bm
    a_axis, b_axis = [i for i in range(3) if i != axis]
    kind, tex, fallback = MATERIALS[key]
    tile = common.tile_size(tex, fallback)
    off_u, off_v = common.uv_offset(part.name + seed)
    if key not in part.keys:
        part.keys.append(key)
    slot = part.keys.index(key)
    circumference = 2 * math.pi * radius
    uv_layer = bm.loops.layers.uv.verify()

    rings = []
    for end in (-0.5, 0.5):
        ring = []
        for s in range(sides):
            angle = 2 * math.pi * s / sides
            p = Vector(center)
            p[axis] += end * length
            p[a_axis] += radius * math.cos(angle)
            p[b_axis] += radius * math.sin(angle)
            ring.append(bm.verts.new(p))
        rings.append(ring)
    axis_dir = Vector((0, 0, 0))
    axis_dir[axis] = 1
    faces = []
    for s in range(sides):
        s2 = (s + 1) % sides
        angle_mid = 2 * math.pi * (s + 0.5) / sides
        out = Vector((0, 0, 0))
        out[a_axis], out[b_axis] = math.cos(angle_mid), math.sin(angle_mid)
        f = add_face(bm, [rings[0][s], rings[0][s2], rings[1][s2], rings[1][s]], out)
        f.smooth = smooth
        u0, u1 = s / sides * circumference, (s + 1) / sides * circumference
        # The loop order of f follows the (possibly flipped) vertex order,
        # so we set each loop's UV from its own vertex.
        for loop in f.loops:
            idx = rings[0].index(loop.vert) if loop.vert in rings[0] else rings[1].index(loop.vert)
            u = u0 if idx == s else u1
            v = 0.0 if loop.vert in rings[0] else length
            loop[uv_layer].uv = (u / tile + off_u, v / tile + off_v)
        f.material_index = slot
        faces.append(f)
    if caps:
        for ring, sign in ((rings[0], -1), (rings[1], 1)):
            f = add_face(bm, ring, axis_dir * sign)
            for loop in f.loops:
                co = loop.vert.co
                loop[uv_layer].uv = (co[a_axis] / tile + off_u, co[b_axis] / tile + off_v)
            f.material_index = slot
            faces.append(f)
    return faces


def hollow_cone(part, key, cx, cy, z0, z1, r_out0, r_out1, r_in0, r_in1, z_in0,
                sides, outer_bottom=False, inner_bottom=False, seed=""):
    """A round bowl or ring: outer wall, inner wall and a flat rim on top.

    Radii are given at the bottom (0) and at the top (1) of each wall. The
    inner wall starts at z_in0. Used for the well wall and the bucket.
    The walls are smooth shaded, the rim and bottoms are flat. UVs are
    "unrolled" around the wall in meters.
    """
    bm = part.bm
    kind, tex, fallback = MATERIALS[key]
    tile = common.tile_size(tex, fallback)
    off_u, off_v = common.uv_offset(part.name + seed)
    if key not in part.keys:
        part.keys.append(key)
    slot = part.keys.index(key)
    uv_layer = bm.loops.layers.uv.verify()

    def ring(z, r):
        return [bm.verts.new((cx + r * math.cos(2 * math.pi * s / sides),
                              cy + r * math.sin(2 * math.pi * s / sides), z))
                for s in range(sides)]

    out_b, out_t = ring(z0, r_out0), ring(z1, r_out1)
    in_b, in_t = ring(z_in0, r_in0), ring(z1, r_in1)
    faces = []

    def wall(bot, top, r_bot, r_top, z_bot, inward):
        for s in range(sides):
            s2 = (s + 1) % sides
            mid = 2 * math.pi * (s + 0.5) / sides
            out = Vector((math.cos(mid), math.sin(mid), 0)) * (-1 if inward else 1)
            f = add_face(bm, [bot[s], bot[s2], top[s2], top[s]], out)
            f.smooth = True
            for loop in f.loops:
                idx = bot.index(loop.vert) if loop.vert in bot else top.index(loop.vert)
                if idx == s2 and s2 == 0:
                    idx = sides                      # last face: U keeps growing
                r = r_bot if loop.vert in bot else r_top
                u = idx / sides * 2 * math.pi * r
                loop[uv_layer].uv = (u / tile + off_u, loop.vert.co.z / tile + off_v)
            f.material_index = slot
            faces.append(f)

    wall(out_b, out_t, r_out0, r_out1, z0, False)
    wall(in_b, in_t, r_in0, r_in1, z_in0, True)
    # Flat rim between the two top rings
    for s in range(sides):
        s2 = (s + 1) % sides
        faces.append(add_face(bm, [out_t[s], out_t[s2], in_t[s2], in_t[s]], (0, 0, 1)))
    if outer_bottom:
        faces.append(add_face(bm, out_b, (0, 0, -1)))
    if inner_bottom:
        faces.append(add_face(bm, in_b, (0, 0, 1)))
    flat = [f for f in faces if not f.smooth]
    common.apply_box_uvs(bm, tile, 2, part.name + seed, flat)
    for f in flat:
        f.material_index = slot
    return faces


# ==================================================================================
# Walls with doors and windows
# ==================================================================================
class Wall:
    """A flat wall: a point `origin`, a direction S along it and N out of it."""

    def __init__(self, origin, s_axis, n_axis, s_min, s_max):
        self.origin = Vector(origin)
        self.s_axis = Vector(s_axis)
        self.n_axis = Vector(n_axis)
        self.s_min, self.s_max = s_min, s_max

    def point(self, s, t, n=0.0):
        return self.origin + self.s_axis * s + Vector((0, 0, t)) + self.n_axis * n

    def frame(self):
        return (self.origin, self.s_axis, self.n_axis, Vector((0, 0, 1)))


def r6(value):
    """Round so equal coordinates compare equal (grid lines are float numbers)."""
    return round(value, 6)


def wall_panel(part, wall, t_list, holes, wall_key):
    """Build one wall as a quad grid with recessed openings.

    holes: list of dicts with s0, s1, t0, t1, recess, back (material key of
    the back face: "glass" or "wood"). All walls of a house share the same
    t_list (grid heights), so their corner edges have identical vertices and
    no hairline cracks can open up between them.
    Returns the list of s grid lines (the gable triangle needs them).
    """
    bm = part.bm
    holes = [{k: (r6(v) if isinstance(v, float) else v) for k, v in h.items()} for h in holes]
    s_list = sorted({r6(wall.s_min), r6(wall.s_max)}
                    | {r6(h["s0"]) for h in holes} | {r6(h["s1"]) for h in holes})
    t_list = sorted({r6(t) for t in t_list}
                    | {r6(h["t0"]) for h in holes} | {r6(h["t1"]) for h in holes})
    verts = {}

    def vert(s, t):
        if (s, t) not in verts:
            verts[(s, t)] = bm.verts.new(wall.point(s, t))
        return verts[(s, t)]

    def in_hole(s0, s1, t0, t1):
        return any(h["s0"] - 1e-6 <= s0 and s1 <= h["s1"] + 1e-6 and
                   h["t0"] - 1e-6 <= t0 and t1 <= h["t1"] + 1e-6 for h in holes)

    faces = []
    for s0, s1 in zip(s_list, s_list[1:]):
        for t0, t1 in zip(t_list, t_list[1:]):
            if not in_hole(s0, s1, t0, t1):
                faces.append(add_face(bm, [vert(s0, t0), vert(s1, t0), vert(s1, t1),
                                           vert(s0, t1)], wall.n_axis))
    part.paint(faces, wall_key)

    up = Vector((0, 0, 1))
    for h in holes:
        s0, s1, t0, t1, d = h["s0"], h["s1"], h["t0"], h["t1"], h["recess"]
        back = {(s, t): bm.verts.new(wall.point(s, t, -d)) for s in (s0, s1) for t in (t0, t1)}
        rim = {(s, t): vert(s, t) for s in (s0, s1) for t in (t0, t1)}
        reveal = [
            add_face(bm, [rim[s0, t0], rim[s1, t0], back[s1, t0], back[s0, t0]], up),
            add_face(bm, [rim[s0, t1], rim[s1, t1], back[s1, t1], back[s0, t1]], -up),
            add_face(bm, [rim[s0, t0], rim[s0, t1], back[s0, t1], back[s0, t0]], wall.s_axis),
            add_face(bm, [rim[s1, t0], rim[s1, t1], back[s1, t1], back[s1, t0]], -wall.s_axis),
        ]
        part.paint(reveal, wall_key)
        back_face = add_face(bm, [back[s0, t0], back[s1, t0], back[s1, t1], back[s0, t1]],
                             wall.n_axis)
        part.paint([back_face], h["back"], grain=2)   # door boards run up and down
    return s_list


def add_window(part, wall, s_center, t0):
    """Timber frame, cross bars and sill for a window opening (glass is the back face)."""
    f = wall.frame()
    s0, s1 = s_center - WINDOW_WIDTH / 2, s_center + WINDOW_WIDTH / 2
    t1 = t0 + WINDOW_HEIGHT
    bar, mullion = 0.06, 0.03
    near, far = -WINDOW_RECESS + 0.01, -0.02       # frame sits inside the recess
    for lo, hi in (
        ((s0, near, t0), (s0 + bar, far, t1)),                      # left
        ((s1 - bar, near, t0), (s1, far, t1)),                      # right
        ((s0 + bar, near, t0), (s1 - bar, far, t0 + bar)),          # bottom
        ((s0 + bar, near, t1 - bar), (s1 - bar, far, t1)),          # top
        ((s_center - mullion / 2, near, t0 + bar), (s_center + mullion / 2, far, t1 - bar)),
        ((s0 + bar, near, (t0 + t1) / 2 - mullion / 2), (s1 - bar, far, (t0 + t1) / 2 + mullion / 2)),
    ):
        timber(part, lo, hi, skip=("-y",), frame=f)
    timber(part, (s0 - 0.05, -0.03, t0 - 0.04), (s1 + 0.05, 0.06, t0), skip=("-y", "-z"), frame=f)  # sill


def add_door(part, wall, s_center, t0):
    """Door frame, two ledger boards and a handle (the door itself is the back face)."""
    f = wall.frame()
    s0, s1 = s_center - DOOR_WIDTH / 2, s_center + DOOR_WIDTH / 2
    t1 = t0 + DOOR_HEIGHT
    frame_w = 0.07
    for lo, hi in (
        ((s0 - frame_w, 0.0, t0), (s0, 0.03, t1 + frame_w)),
        ((s1, 0.0, t0), (s1 + frame_w, 0.03, t1 + frame_w)),
        ((s0, 0.0, t1), (s1, 0.03, t1 + frame_w)),
        # two ledger boards across the door boards
        ((s0 + 0.02, -DOOR_RECESS, t0 + 0.3), (s1 - 0.02, -DOOR_RECESS + 0.02, t0 + 0.42)),
        ((s0 + 0.02, -DOOR_RECESS, t1 - 0.45), (s1 - 0.02, -DOOR_RECESS + 0.02, t1 - 0.33)),
    ):
        timber(part, lo, hi, skip=("-y", "-z"), frame=f)
    handle = box(part.bm, (s1 - 0.14, -DOOR_RECESS + 0.02, t0 + 0.95),
                 (s1 - 0.11, -DOOR_RECESS + 0.06, t0 + 1.12), skip=("-y",), frame=f)
    part.paint(handle, "iron")


def build_house(part, spec):
    """Plinth, four walls, gables, roof, chimney, door steps (and porch)."""
    bm = part.bm
    L, W, plinth = spec["length"], spec["width"], spec["plinth"]
    wx = L / 2 - PLINTH_OVERHANG
    wy = W / 2 - PLINTH_OVERHANG
    eave_z = plinth + WALL_HEIGHT
    slope = math.tan(math.radians(spec["pitch"]))
    ridge_z = eave_z + wy * slope

    # Stone plinth (no bottom face: it sits on the ground)
    part.paint(box(bm, (-L / 2, -W / 2, 0), (L / 2, W / 2, plinth), skip=("-z",)), "stone")

    walls = {
        "front": Wall((0, -wy, 0), (1, 0, 0), (0, -1, 0), -wx, wx),
        "back": Wall((0, wy, 0), (1, 0, 0), (0, 1, 0), -wx, wx),
        "left": Wall((-wx, 0, 0), (0, 1, 0), (-1, 0, 0), -wy, wy),
        "right": Wall((wx, 0, 0), (0, 1, 0), (1, 0, 0), -wy, wy),
    }
    holes = {name: [] for name in walls}
    door_wall, door_s = spec["door"]
    holes[door_wall].append(dict(s0=door_s - DOOR_WIDTH / 2, s1=door_s + DOOR_WIDTH / 2,
                                 t0=plinth, t1=plinth + DOOR_HEIGHT,
                                 recess=DOOR_RECESS, back="wood"))
    window_t0 = plinth + WINDOW_SILL
    for wall_name, s in spec["windows"]:
        holes[wall_name].append(dict(s0=s - WINDOW_WIDTH / 2, s1=s + WINDOW_WIDTH / 2,
                                     t0=window_t0, t1=window_t0 + WINDOW_HEIGHT,
                                     recess=WINDOW_RECESS, back="glass"))
    # Grid heights shared by every wall (see wall_panel)
    t_list = [plinth, eave_z] + [h["t0"] for hs in holes.values() for h in hs] \
                              + [h["t1"] for hs in holes.values() for h in hs]
    for name, wall in walls.items():
        s_lines = wall_panel(part, wall, t_list, holes[name], spec["wall"])
        if name in ("left", "right"):
            # Gable triangle (a fan: base vertices at every grid line, apex at the ridge)
            base = [bm.verts.new(wall.point(s, eave_z)) for s in s_lines]
            apex = bm.verts.new(wall.point(0, ridge_z))
            part.paint([add_face(bm, base + [apex], wall.n_axis)], spec["wall"])
    for wall_name, s in spec["windows"]:
        add_window(part, walls[wall_name], s, window_t0)
    add_door(part, walls[door_wall], door_s, plinth)

    # Roof and chimney
    roof_x = wx + spec["overhang"]
    gable_roof(part, spec["roof"], wy, eave_z, spec["pitch"], -roof_x, roof_x,
               spec["overhang"], ROOF_THICKNESS)
    cx, half = spec["chimney_x"], CHIMNEY_SIZE / 2
    chimney_top = ridge_z + 0.9
    part.paint(box(bm, (cx - half, -half, ridge_z - 0.4), (cx + half, half, chimney_top),
                   skip=("-z",)), "stone")
    part.paint(box(bm, (cx - half - 0.06, -half - 0.06, chimney_top),
                   (cx + half + 0.06, half + 0.06, chimney_top + 0.08), skip=("-z",)), "stone")

    if door_wall == "front" and not spec["porch"]:
        # Two stone steps up to the door
        f = walls["front"].frame()
        part.paint(box(bm, (door_s - 0.65, PLINTH_OVERHANG, 0), (door_s + 0.65, 0.35, plinth),
                       skip=("-y", "-z"), frame=f), "stone")
        part.paint(box(bm, (door_s - 0.65, 0.35, 0), (door_s + 0.65, 0.8, plinth / 2),
                       skip=("-z",), frame=f), "stone")
    if spec["porch"]:
        build_porch(part, walls["front"], door_s, plinth, wy)


def build_porch(part, wall, door_s, plinth, wy):
    """A lean-to roof on two timber posts over a stone slab, in front of the door."""
    f = wall.frame()
    half = 1.1
    part.paint(box(part.bm, (door_s - half, PLINTH_OVERHANG, 0), (door_s + half, PORCH_DEPTH, plinth),
                   skip=("-y", "-z"), frame=f), "stone")
    z_high, z_low, thick = 2.65, 2.35, 0.07
    # The roof slab leans down away from the wall: a parallelogram seen from the side.
    y0, y1 = -wy, -wy - PORCH_DEPTH - 0.1
    poly = [(y0, z_high), (y1, z_low), (y1, z_low + thick), (y0, z_high + thick)]
    part.paint(prism(part.bm, poly, door_s - half - 0.1, door_s + half + 0.1), "wood", uv="slope")
    for side in (-1, 1):
        n = PORCH_DEPTH - 0.1
        # Underside height at the post, so the post top touches the roof
        z_top = z_high - (z_high - z_low) * (n / (PORCH_DEPTH + 0.1))
        timber(part, (door_s + side * (half - 0.1) - 0.06, n - 0.06, plinth),
               (door_s + side * (half - 0.1) + 0.06, n + 0.06, z_top), skip=("-z",), frame=f)


# ==================================================================================
# Well, fence, props
# ==================================================================================
def build_well(part, spec=None):
    bm = part.bm
    r_out = WELL_OUTER_DIAMETER / 2
    r_in = r_out - WELL_WALL
    water_z = WELL_HEIGHT - WELL_WATER_DEPTH
    hollow_cone(part, "stone", 0, 0, 0, WELL_HEIGHT, r_out, r_out, r_in, r_in, water_z,
                WELL_SIDES)
    part.paint([add_face(bm, [bm.verts.new((r_in * math.cos(2 * math.pi * s / WELL_SIDES),
                                            r_in * math.sin(2 * math.pi * s / WELL_SIDES), water_z))
                              for s in range(WELL_SIDES)], (0, 0, 1))], "water")

    # Two posts, a cross beam and a small gable roof over them
    post_x = r_out + WELL_POST / 2 + 0.04
    for side in (-1, 1):
        timber(part, (side * post_x - WELL_POST / 2, -WELL_POST / 2, 0),
               (side * post_x + WELL_POST / 2, WELL_POST / 2, WELL_POST_HEIGHT), skip=("-z",))
    beam_z = WELL_POST_HEIGHT - 0.28
    timber(part, (-post_x - 0.15, -0.07, beam_z), (post_x + 0.15, 0.07, beam_z + 0.12))
    gable_roof(part, "clay", 0.3, WELL_POST_HEIGHT - 0.3 * math.tan(math.radians(35)), 35,
               -post_x - 0.2, post_x + 0.2, 0.2, 0.05)

    # Bucket hanging on a rope above the water
    b0 = WELL_BUCKET_BOTTOM
    b1 = b0 + WELL_BUCKET_HEIGHT
    hollow_cone(part, "wood", 0, 0, b0, b1, 0.11, 0.14, 0.095, 0.125, b0 + 0.02, 8,
                outer_bottom=True, inner_bottom=True, seed="bucket")
    cylinder(part, "rope", (0, 0, (b1 + beam_z) / 2), 2, ROPE_DIAMETER / 2, beam_z - b1,
             ROPE_SIDES, caps=False, seed="rope")


def build_fence_post(part, spec=None):
    """One post, centred on x = 0, base at z = 0."""
    h = FENCE_POST / 2
    timber(part, (-h, -h, 0), (h, h, FENCE_POST_HEIGHT), skip=("-z",))


def build_fence_panel(part, spec=None):
    """Two posts (x = 0 and x = 2) and two rails between them."""
    h = FENCE_POST / 2
    for x in (0.0, 2.0):
        timber(part, (x - h, -h, 0), (x + h, h, FENCE_POST_HEIGHT), skip=("-z",))
    for z in FENCE_RAIL_Z:
        # The rail ends touch the posts, so their end faces are never seen.
        timber(part, (h, -FENCE_RAIL_DEPTH / 2, z), (2.0 - h, FENCE_RAIL_DEPTH / 2, z + FENCE_RAIL_HEIGHT),
               skip=("-x", "+x"))


def build_gate(part, spec=None):
    """A 1 m gate between two posts at x = 0 and x = 1 (same spacing idea as the fence)."""
    h = FENCE_POST / 2
    for x in (0.0, 1.0):
        timber(part, (x - h, -h, 0), (x + h, h, FENCE_POST_HEIGHT), skip=("-z",))
    gap = 0.02
    x0, x1 = h + gap, 1.0 - h - gap
    t = GATE_LEAF_THICKNESS / 2
    stile = 0.07
    z_bot, z_top = 0.3, 0.95
    timber(part, (x0, -t, z_bot), (x0 + stile, t, z_top))              # hinge stile
    timber(part, (x1 - stile, -t, z_bot), (x1, t, z_top))              # latch stile
    for z in (z_bot, z_top - 0.07):
        timber(part, (x0 + stile, -t, z), (x1 - stile, t, z + 0.07), skip=("-x", "+x"))
    # Diagonal brace, rotated about the Y axis
    inner_w = x1 - x0 - 2 * stile
    inner_h = (z_top - 0.07) - (z_bot + 0.07)
    length = math.hypot(inner_w, inner_h)
    faces = box(part.bm, (-length / 2, -t, -0.03), (length / 2, t, 0.03))
    verts = {v for f in faces for v in f.verts}
    angle = -math.atan2(inner_h, inner_w)
    bmesh.ops.rotate(part.bm, cent=(0, 0, 0), matrix=Matrix.Rotation(angle, 3, "Y"), verts=list(verts))
    bmesh.ops.translate(part.bm, vec=((x0 + x1) / 2, 0, (z_bot + z_top) / 2), verts=list(verts))
    part.paint(faces, "wood", grain=0)


def build_crate(part, spec=None):
    """A slatted wooden crate: corner posts, a core and two slats per side."""
    s = CRATE_SIZE
    h = s / 2
    post = 0.05
    core = h - post / 2 - 0.005
    # Corner posts
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = sx * (h - post / 2), sy * (h - post / 2)
            timber(part, (x - post / 2, y - post / 2, 0), (x + post / 2, y + post / 2, s), skip=("-z",))
    # Core (visible between the slats), set back from the post faces
    part.paint(box(part.bm, (-core, -core, 0.02), (core, core, s - 0.02), skip=("-z",)), "wood")
    # Horizontal slats on all four sides, slightly proud of the core
    slat_h, slat_t = 0.1, 0.02
    for z in (0.08, 0.25, 0.42):
        for sign in (-1, 1):
            timber(part, (-h + post, sign * h - (slat_t if sign > 0 else 0), z),
                   (h - post, sign * h + (0 if sign > 0 else slat_t), z + slat_h), skip=("-x", "+x"))
            timber(part, (sign * h - (slat_t if sign > 0 else 0), -h + post, z),
                   (sign * h + (0 if sign > 0 else slat_t), h - post, z + slat_h), skip=("-y", "+y"))


def build_woodpile(part, spec=None):
    """A neat stack of split logs lying along Y, as high as 4 rows."""
    rng = random.Random(zlib.crc32(part.name.encode()))
    spacing = 2 * WOODPILE_LOG_RADIUS + 0.005
    for row, count in enumerate(WOODPILE_ROWS):
        x0 = -(count - 1) / 2 * spacing
        z = WOODPILE_LOG_RADIUS + row * spacing * 0.88   # rows nest into the gaps below
        for i in range(count):
            r = WOODPILE_LOG_RADIUS * rng.uniform(0.85, 1.0)   # never below the ground
            x = x0 + i * spacing + rng.uniform(-0.01, 0.01)
            cylinder(part, "bark", (x, 0, z), 1, r, WOODPILE_LOG_LENGTH, LOG_SIDES,
                     seed=f"{row}_{i}")


# ==================================================================================
def main():
    models = [
        ("house_small_a", build_house, HOUSE_A),
        ("house_small_b", build_house, HOUSE_B),
        ("well", build_well, None),
        ("fence_2m", build_fence_panel, None),
        ("fence_post", build_fence_post, None),
        ("fence_gate_1m", build_gate, None),
        ("crate", build_crate, None),
        ("woodpile", build_woodpile, None),
    ]
    for name, build, spec in models:
        common.clear_scene()
        part = Part(name)
        build(part, spec)
        obj = part.to_object()
        common.export_glb(obj, name, OUTPUT_DIR)


main()
