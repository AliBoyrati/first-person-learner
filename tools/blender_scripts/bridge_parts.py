"""Generate low-poly bridge building parts and export them as .glb.

Run from the project root:

    /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup \
        --python tools/blender_scripts/bridge_parts.py

Needs the textures first:  python3 tools/blender_scripts/fetch_textures.py
Output: assets/models/bridge/*.glb

Everything is in meters. Change a constant below and rerun to tweak a part.
Axes in Blender: X = length, Y = width, Z = up. (Godot gets Y-up after export.)
"""

import math
import os
import sys
from functools import partial

import bpy
from mathutils import Vector

# Make "import common" work when Blender runs this file.
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402

# --- Sizes (meters) -----------------------------------------------------------
BEAM_WIDTH = 0.10          # sawn timber beam: width (Y)
BEAM_HEIGHT = 0.20         # sawn timber beam: height (Z)
BEAM_LENGTHS = [2.0, 3.0, 4.0, 6.0]   # one model per length, named beam_<n>m
BEVEL = 0.008              # edge rounding on sawn timber (8 mm)

PLANK_LENGTH = 1.5         # deck plank: length (X)
PLANK_WIDTH = 0.20         # deck plank: width (Y)
PLANK_THICKNESS = 0.04     # deck plank: thickness (Z)

POST_HEIGHT = 2.5          # round log post: height (Z)
POST_DIAMETER = 0.20       # round log post: diameter
POST_SIDES = 8             # sides around the log (8 keeps it low-poly)
POST_TIP_RADIUS = 0.03     # radius of the pointed bottom end
POST_TIP_LENGTH = 0.30     # how far up the point reaches

ROPE_LENGTH = 1.0          # straight rope segment: length (X)
ROPE_DIAMETER = 0.016      # rope thickness (16 mm)
ROPE_SIDES = 6             # sides around the rope

COIL_OUTER_DIAMETER = 0.40 # whole coil, edge to edge
COIL_INNER_DIAMETER = 0.16 # hole in the middle of the coil
COIL_TURNS = 4             # how many times the rope winds round
COIL_STEPS_PER_TURN = 16   # smoothness of each turn (lower = fewer triangles)

# --- Texture tile sizes (meters covered by one copy of the image) -----------------
# Only used if assets/textures/<id>/info.json is missing. Normally the real
# size from Poly Haven is used (see common.tile_size).
WOOD_TILE_FALLBACK = 0.5
BARK_TILE_FALLBACK = 1.0
ROPE_TILE_FALLBACK = 0.05

# Texture ids (downloaded by fetch_textures.py)
WOOD_TEXTURE = "rough_wood"
BARK_TEXTURE = "bark_brown_01"
ROPE_TEXTURE = "hessian_230"


def part_name(prefix, length):
    """File name for a part, e.g. ("beam", 2.0) -> "beam_2m", ("plank", 1.5) -> "plank_1_5m"."""
    return f"{prefix}_{length:g}m".replace(".", "_")


def make_timber(name, material, length, width, height):
    """Sawn timber box, long side along X, origin at the center. Flat shaded."""
    bm = common.make_box_bmesh(length, width, height)
    common.bevel_all_edges(bm, BEVEL)
    tile = common.tile_size(WOOD_TEXTURE, WOOD_TILE_FALLBACK)
    common.apply_box_uvs(bm, tile, grain_axis=0, seed_name=name)  # grain along X
    return common.bmesh_to_object(bm, name, material, smooth=False)


def make_post(name, material):
    """Round log, standing on its pointed bottom end. Origin at bottom center."""
    r = POST_DIAMETER / 2.0
    points = [Vector((0, 0, 0)), Vector((0, 0, POST_TIP_LENGTH)), Vector((0, 0, POST_HEIGHT))]
    radii = [POST_TIP_RADIUS, r, r]
    tile = common.tile_size(BARK_TEXTURE, BARK_TILE_FALLBACK)
    bm = common.build_tube(points, radii, POST_SIDES, tile, ref_axis=(1, 0, 0), seed_name=name)
    return common.bmesh_to_object(bm, name, material, smooth=True)


def make_rope_segment(name, material):
    """Straight rope along X, origin at the center."""
    half = ROPE_LENGTH / 2.0
    points = [Vector((-half, 0, 0)), Vector((half, 0, 0))]
    radii = [ROPE_DIAMETER / 2.0] * 2
    tile = common.tile_size(ROPE_TEXTURE, ROPE_TILE_FALLBACK)
    bm = common.build_tube(points, radii, ROPE_SIDES, tile, ref_axis=(0, 0, 1), seed_name=name)
    return common.bmesh_to_object(bm, name, material, smooth=True)


def make_rope_coil(name, material):
    """Flat spiral of rope lying on the ground. Origin at bottom center."""
    rope_r = ROPE_DIAMETER / 2.0
    outer = COIL_OUTER_DIAMETER / 2.0 - rope_r   # center line of outermost turn
    inner = COIL_INNER_DIAMETER / 2.0 + rope_r   # center line of innermost turn
    steps = COIL_TURNS * COIL_STEPS_PER_TURN
    points = []
    for i in range(steps + 1):
        t = i / steps                              # 0 -> 1 along the rope
        angle = 2.0 * math.pi * COIL_TURNS * t
        radius = outer + (inner - outer) * t       # spiral inward
        height = rope_r + 0.9 * ROPE_DIAMETER * COIL_TURNS * t  # climb slightly
        points.append(Vector((radius * math.cos(angle), radius * math.sin(angle), height)))
    tile = common.tile_size(ROPE_TEXTURE, ROPE_TILE_FALLBACK)
    bm = common.build_tube(points, [rope_r] * len(points), ROPE_SIDES, tile, seed_name=name)
    return common.bmesh_to_object(bm, name, material, smooth=True)


def main():
    # (file name, texture id, builder) triples. Each builder is called as
    # builder(name, material) with a clean scene.
    parts = []
    for length in BEAM_LENGTHS:
        parts.append((part_name("beam", length), WOOD_TEXTURE,
                      partial(make_timber, length=length, width=BEAM_WIDTH, height=BEAM_HEIGHT)))
    parts.append((part_name("plank", PLANK_LENGTH), WOOD_TEXTURE,
                  partial(make_timber, length=PLANK_LENGTH, width=PLANK_WIDTH,
                          height=PLANK_THICKNESS)))
    parts.append((part_name("post", POST_HEIGHT), BARK_TEXTURE, make_post))
    parts.append((part_name("rope", ROPE_LENGTH), ROPE_TEXTURE, make_rope_segment))
    parts.append(("rope_coil", ROPE_TEXTURE, make_rope_coil))

    for name, texture, build in parts:
        common.clear_scene()
        obj = build(name, common.make_material(texture))
        common.export_glb(obj, name)


main()
