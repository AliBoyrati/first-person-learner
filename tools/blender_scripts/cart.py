"""Generate a low-poly two-axle wooden ox cart and export it as one .glb.

Run from the project root:

    /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup \
        --python tools/blender_scripts/cart.py

Needs the textures first:  python3 tools/blender_scripts/fetch_textures.py
Output: assets/models/cart/ox_cart.glb

Axes in Blender: +X = forward (the shafts point this way; Godot keeps +X),
Y = width (Blender +Y is the cart's left, Godot -Z after export), Z = up.
Origin = centre of the cart at ground level (z = 0 where the wheels touch).

The .glb holds 5 objects:
  cart_body                          origin (0, 0, 0)
  wheel_fl wheel_fr wheel_rl wheel_rr  each with its origin at its own axle
                                     centre (+-WHEEL_X, +-WHEEL_Y, WHEEL_Z), so
                                     Godot can spin them around their local Y.
The wheels are built around their own origin with the axle along local Y.
"""

import math
import os
import random
import sys

import bmesh
import bpy
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402

OUTPUT_DIR = os.path.join(common.PROJECT_ROOT, "assets", "models", "cart")
OUTPUT_NAME = "ox_cart"

# --- Materials ------------------------------------------------------------------
# key -> ("texture", Poly Haven id, tile size used only if info.json is missing)
#     or ("metal", (r, g, b), roughness, metallic)
MATERIALS = {
    "wood": ("texture", "rough_wood", 0.5),
    "bark": ("texture", "bark_brown_01", 1.0),
    "sack": ("texture", "hessian_230", 0.2688),
    "iron": ("metal", (0.03, 0.03, 0.03), 0.5, 0.8),
}

# --- Wheels (these must match the game's physics) --------------------------------
WHEEL_RADIUS = 0.50
WHEEL_WIDTH = 0.08          # tyre width
WHEEL_X = 0.75              # axle positions (wheelbase 1.5 m)
WHEEL_Y = 0.60              # wheel centres (track 1.2 m)
WHEEL_Z = 0.50              # wheel centre height = radius
RIM_SIDES = 16
TYRE_THICKNESS = 0.025      # iron band
FELLOE_THICKNESS = 0.07     # wooden rim under the tyre
SPOKES = 8
SPOKE_WIDTH = 0.045         # across the wheel
SPOKE_THICK = 0.04          # along the wheel's rim
HUB_RADIUS = 0.075
HUB_WIDTH = 0.12
HUB_SIDES = 8

# --- Bed and frame ---------------------------------------------------------------
BED_LENGTH = 2.0
BED_WIDTH = 1.4
FLOOR_Z = 0.75              # top of the plank floor
PLANK_THICK = 0.04
FLOOR_PLANKS = 5
SIDE_HEIGHT = 0.30          # low side boards above the floor
BOARD_THICK = 0.04
SILL_Y = 0.45               # the two long beams under the floor (and the shafts)
SILL_W, SILL_H = 0.08, 0.10
SHAFT_LENGTH = 1.5          # sticks out past the front of the bed
SHAFT_RISE = 0.16           # shafts climb this much per metre toward the ox
AXLE_SIZE = 0.09
STAKE = 0.05

# --- Load ------------------------------------------------------------------------
# (x, y, z of the centre, size x, y, z, yaw degrees)
SACKS = [
    (-0.55, -0.25, FLOOR_Z + 0.15, 0.62, 0.38, 0.30, 8),
    (-0.50, 0.22, FLOOR_Z + 0.15, 0.58, 0.36, 0.30, -12),
    (0.15, -0.25, FLOOR_Z + 0.15, 0.60, 0.38, 0.30, -5),
    (0.20, 0.24, FLOOR_Z + 0.15, 0.58, 0.36, 0.30, 14),
    (-0.30, 0.0, FLOOR_Z + 0.43, 0.60, 0.36, 0.28, 90),
]


# ==================================================================================
class Part:
    """One object under construction: a bmesh plus the materials it uses."""

    def __init__(self, name, materials):
        self.name = name
        self.bm = bmesh.new()
        self.keys = []
        self.materials = materials     # shared dict key -> Blender material

    def paint(self, faces, key, grain=None):
        """Material slot + real-world box UVs (wood grain along the longest side)."""
        if key not in self.keys:
            self.keys.append(key)
        slot = self.keys.index(key)
        for face in faces:
            face.material_index = slot
        spec = MATERIALS[key]
        if spec[0] != "texture":
            return
        if grain is None:
            coords = [v.co for f in faces for v in f.verts]
            ext = [max(c[i] for c in coords) - min(c[i] for c in coords) for i in range(3)]
            grain = max(range(3), key=lambda i: ext[i])
        common.apply_box_uvs(self.bm, common.tile_size(spec[1], spec[2]), grain,
                             self.name, faces)

    def to_object(self, location=(0, 0, 0)):
        mesh = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(mesh)
        self.bm.free()
        for key in self.keys:
            mesh.materials.append(self.materials[key])
        obj = bpy.data.objects.new(self.name, mesh)
        obj.location = location
        bpy.context.scene.collection.objects.link(obj)
        return obj


def make_materials():
    out = {}
    for key, spec in MATERIALS.items():
        if spec[0] == "texture":
            out[key] = common.make_material(spec[1])
        else:
            m = common.make_plain_material(key, spec[1], spec[2])
            next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED"
                 ).inputs["Metallic"].default_value = spec[3]
            out[key] = m
    return out


def add_face(bm, verts, outward):
    face = bm.faces.new(verts)
    face.normal_update()
    if face.normal.dot(Vector(outward)) < 0:
        face.normal_flip()
    return face


def box(bm, lo, hi, skip=(), frame=None):
    """Axis-aligned box lo..hi (or in a frame (origin, sx, sy, sz)). Returns faces."""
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


def timber(part, lo, hi, skip=(), key="wood", grain=None):
    faces = box(part.bm, lo, hi, skip)
    part.paint(faces, key, grain)
    return faces


def ring_faces(bm, r_out, r_in, y0, y1, sides, skip=()):
    """A tube around the Y axis (outer wall, inner wall, two flat sides)."""
    def verts(r, y):
        return [bm.verts.new((r * math.cos(2 * math.pi * s / sides), y,
                              r * math.sin(2 * math.pi * s / sides))) for s in range(sides)]
    oa, ob, ia, ib = verts(r_out, y0), verts(r_out, y1), verts(r_in, y0), verts(r_in, y1)
    faces = []
    for s in range(sides):
        t = (s + 1) % sides
        mid = 2 * math.pi * (s + 0.5) / sides
        radial = (math.cos(mid), 0, math.sin(mid))
        inward = (-radial[0], 0, -radial[2])
        if "out" not in skip:
            f = add_face(bm, [oa[s], oa[t], ob[t], ob[s]], radial)
            f.smooth = True
            faces.append(f)
        if "in" not in skip:
            f = add_face(bm, [ia[s], ia[t], ib[t], ib[s]], inward)
            f.smooth = True
            faces.append(f)
        if "-y" not in skip:
            faces.append(add_face(bm, [oa[s], oa[t], ia[t], ia[s]], (0, -1, 0)))
        if "+y" not in skip:
            faces.append(add_face(bm, [ob[s], ob[t], ib[t], ib[s]], (0, 1, 0)))
    return faces


def cylinder_y(part, key, cx, cy, cz, radius, length, sides):
    """A round pin along Y (axle ends, hubs)."""
    bm = part.bm
    ring = [[bm.verts.new((cx + radius * math.cos(2 * math.pi * s / sides),
                           cy + end * length,
                           cz + radius * math.sin(2 * math.pi * s / sides)))
             for s in range(sides)] for end in (-0.5, 0.5)]
    faces = []
    for s in range(sides):
        t = (s + 1) % sides
        mid = 2 * math.pi * (s + 0.5) / sides
        f = add_face(bm, [ring[0][s], ring[0][t], ring[1][t], ring[1][s]],
                     (math.cos(mid), 0, math.sin(mid)))
        f.smooth = True
        faces.append(f)
    faces.append(add_face(bm, ring[0], (0, -1, 0)))
    faces.append(add_face(bm, ring[1], (0, 1, 0)))
    part.paint(faces, key, grain=1)
    return faces


# ==================================================================================
def build_wheel(name, materials):
    """One spoked wheel, centred on its own origin, axle along local Y."""
    part = Part(name, materials)
    bm = part.bm
    h = WHEEL_WIDTH / 2
    r_tyre_in = WHEEL_RADIUS - TYRE_THICKNESS
    r_felloe_in = r_tyre_in - FELLOE_THICKNESS
    # iron tyre (inner wall hidden by the felloe) and wooden felloe (outer wall hidden)
    part.paint(ring_faces(bm, WHEEL_RADIUS, r_tyre_in, -h, h, RIM_SIDES, skip=("in",)), "iron")
    part.paint(ring_faces(bm, r_tyre_in, r_felloe_in, -h * 0.96, h * 0.96, RIM_SIDES,
                          skip=("out",)), "bark", grain=0)
    # spokes: radial boxes from the hub to the felloe, end faces hidden
    for i in range(SPOKES):
        a = 2 * math.pi * i / SPOKES
        radial = Vector((math.cos(a), 0, math.sin(a)))
        tang = Vector((-math.sin(a), 0, math.cos(a)))
        frame = (Vector((0, 0, 0)), radial, Vector((0, 1, 0)), tang)
        faces = box(bm, (HUB_RADIUS * 0.8, -SPOKE_WIDTH / 2, -SPOKE_THICK / 2),
                    (r_felloe_in + 0.02, SPOKE_WIDTH / 2, SPOKE_THICK / 2),
                    skip=("-x", "+x"), frame=frame)
        part.paint(faces, "bark", grain=0)
    cylinder_y(part, "bark", 0, 0, 0, HUB_RADIUS, HUB_WIDTH, HUB_SIDES)
    return part


def build_sack(part, spec, index):
    x, y, z, sx, sy, sz, yaw = spec
    rng = random.Random(1000 + index)
    bm = part.bm
    start = set(bm.verts)
    bmesh.ops.create_uvsphere(bm, u_segments=8, v_segments=5, radius=0.5)
    new = [v for v in bm.verts if v not in start]
    c, s = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))
    for v in new:
        px, py, pz = v.co.x * sx * 2 * 0.5 * 2 / 2, v.co.y * sy, v.co.z * sz
        # lumpy sack: squash the bottom flat, bulge the middle, jitter a little
        pz = max(pz, -sz * 0.4)
        bulge = 1.0 + 0.12 * (1 - abs(v.co.z) * 2)
        px, py = px * bulge + rng.uniform(-0.02, 0.02), py * bulge + rng.uniform(-0.02, 0.02)
        v.co = Vector((x + px * c - py * s, y + px * s + py * c, z + pz))
    faces = list({f for v in new for f in v.link_faces})
    for f in faces:
        f.smooth = True
    part.paint(faces, "sack", grain=0)


def build_body(materials):
    part = Part("cart_body", materials)
    bm = part.bm
    x0, x1 = -BED_LENGTH / 2, BED_LENGTH / 2
    hy = BED_WIDTH / 2
    sill_z0 = FLOOR_Z - PLANK_THICK - SILL_H
    plank_z0 = FLOOR_Z - PLANK_THICK

    # floor planks, running along X
    w = BED_WIDTH / FLOOR_PLANKS
    for i in range(FLOOR_PLANKS):
        ya = -hy + i * w
        timber(part, (x0, ya + 0.004, plank_z0), (x1, ya + w - 0.004, FLOOR_Z))
    # two long sills under the floor; the front part continues as the shafts
    for sgn in (-1, 1):
        yc = sgn * SILL_Y
        timber(part, (x0, yc - SILL_W / 2, sill_z0), (x1, yc + SILL_W / 2, sill_z0 + SILL_H),
               skip=("-x",))
        # shaft: a box that rises toward the ox
        start = set(bm.verts)
        faces = timber(part, (x1, yc - SILL_W / 2, sill_z0), (x1 + SHAFT_LENGTH, yc + SILL_W / 2,
                                                              sill_z0 + SILL_H), skip=("-x",))
        for v in [v for v in bm.verts if v not in start]:
            v.co.z += (v.co.x - x1) * SHAFT_RISE
        # ... plus a bolster block between each sill and each axle
        for ax in (-WHEEL_X, WHEEL_X):
            timber(part, (ax - 0.05, yc - SILL_W / 2, WHEEL_Z + AXLE_SIZE / 2),
                   (ax + 0.05, yc + SILL_W / 2, sill_z0), skip=("+z", "-z"))
    # spreader and yoke bar across the shafts
    for xs, size in ((x1 + 0.75, 0.05), (x1 + SHAFT_LENGTH - 0.05, 0.06)):
        zs = sill_z0 + SILL_H / 2 + (xs - x1) * SHAFT_RISE
        timber(part, (xs - size / 2, -SILL_Y, zs - size / 2), (xs + size / 2, SILL_Y, zs + size / 2),
               skip=("+y", "-y"), grain=1)
    # axles (square beams) with iron pin ends past the wheel hubs
    for ax in (-WHEEL_X, WHEEL_X):
        timber(part, (ax - AXLE_SIZE / 2, -WHEEL_Y, WHEEL_Z - AXLE_SIZE / 2),
               (ax + AXLE_SIZE / 2, WHEEL_Y, WHEEL_Z + AXLE_SIZE / 2), skip=("+y", "-y"), grain=1)
        for sgn in (-1, 1):
            cylinder_y(part, "iron", ax, sgn * (WHEEL_Y + 0.045), WHEEL_Z, 0.03, 0.09, 6)

    # low side boards (two planks high), tail and front boards, corner and middle stakes
    gap = 0.012
    plank_h = (SIDE_HEIGHT - gap) / 2
    for sgn in (-1, 1):
        y_in = sgn * (hy - BOARD_THICK)
        y_lo, y_hi = sorted((y_in, sgn * hy))
        for k in range(2):
            z0 = FLOOR_Z + k * (plank_h + gap)
            timber(part, (x0, y_lo, z0), (x1, y_hi, z0 + plank_h), skip=("-x", "+x", "-z"))
    for xs in (x0, x1):
        a, b = sorted((xs, xs - math.copysign(BOARD_THICK, xs)))
        for k in range(2):
            z0 = FLOOR_Z + k * (plank_h + gap)
            timber(part, (a, -hy + BOARD_THICK, z0), (b, hy - BOARD_THICK, z0 + plank_h),
                   skip=("+y", "-y", "-z"), grain=1)
    for sgn in (-1, 1):
        for xs in (x0 + STAKE / 2, 0.0, x1 - STAKE / 2):
            ys = sgn * (hy + STAKE / 2)
            timber(part, (xs - STAKE / 2, ys - STAKE / 2, FLOOR_Z - 0.02),
                   (xs + STAKE / 2, ys + STAKE / 2, FLOOR_Z + SIDE_HEIGHT + 0.08),
                   skip=("-z",), grain=2)

    for i, spec in enumerate(SACKS):
        build_sack(part, spec, i)
    return part


def main():
    common.clear_scene()
    materials = make_materials()
    objs = [build_body(materials).to_object()]
    for name, sx, sy in (("wheel_fl", 1, 1), ("wheel_fr", 1, -1),
                         ("wheel_rl", -1, 1), ("wheel_rr", -1, -1)):
        objs.append(build_wheel(name, materials).to_object(
            (sx * WHEEL_X, sy * WHEEL_Y, WHEEL_Z)))

    os.makedirs(OUTPUT_DIR, exist_ok=True)
    path = os.path.join(OUTPUT_DIR, OUTPUT_NAME + ".glb")
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.export_scene.gltf(
        filepath=path, export_format="GLB", use_selection=True, export_apply=True,
        export_yup=True, export_materials="EXPORT", export_keep_originals=True)
    common._drop_duplicate_image_data(path)

    total = 0
    for o in objs:
        d, n = o.dimensions, common.triangle_count(o)
        total += n
        print(f"OBJECT {o.name}  origin=({o.location.x:.2f},{o.location.y:.2f},{o.location.z:.2f})"
              f"  size(m) X={d.x:.3f} Y={d.y:.3f} Z={d.z:.3f}  tris={n}")
    print(f"EXPORTED {OUTPUT_NAME}.glb  tris={total}  bytes={os.path.getsize(path)}")


main()
