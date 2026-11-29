"""Generate the river terrain for the bridge mission and export it as .glb.

Run from the project root:

    /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup \
        --python tools/blender_scripts/riverbank.py

Needs the textures first:  python3 tools/blender_scripts/fetch_textures.py
Output: assets/models/terrain/river_terrain.glb
        assets/models/terrain/river_terrain.json  (the numbers below, for Godot)

Layout (Blender axes: X across the river, Y along it, Z up, meters):
  * The river flows along Y, centred on x = 0. The bridge crosses along X at y = 0.
  * Both banks are village ground at z = 0.
  * The water itself is NOT in this model. Godot adds a water plane at WATER_LEVEL.
"""

import json
import math
import os
import sys

import bpy
import bmesh

# Make "import common" work when Blender runs this file.
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402

# --- Sizes (meters). These are also written to river_terrain.json ---------------
TERRAIN_SIZE_X = 70.0      # across the river
TERRAIN_SIZE_Y = 90.0      # along the river
GROUND_LEVEL = 0.0         # village ground height
WATER_LEVEL = -0.5         # where Godot puts the water plane
BED_DEPTH = 1.1            # riverbed is this far below the ground (z = -1.1)
WATER_WIDTH = 6.0          # river width at the water surface
BED_HALF_WIDTH = 2.0       # flat riverbed spans +-this from the river centre line
BANK_TOP_HALF_WIDTH = 4.75 # bank meets the ground at +-this (top-of-bank gap 9.5 m)
MUD_STRIP = 1.0            # extra mud strip on the ground at the top of each bank
MEANDER_AMPLITUDE = 1.5    # river centre line swings +-this in x
MEANDER_LENGTH = 60.0      # one full sine wave along y
STRAIGHT_HALF_LENGTH = 6.0 # exactly straight within y = -6..+6 (bridge site)
PLOT_X_MIN, PLOT_X_MAX = 8.0, 30.0   # the flat village plots (each side)
PLOT_Y_HALF = 20.0                   # plots span y = -20..+20
NOISE_HEIGHT = 0.15        # ground bumps (+-) away from the plots
PATH_WIDTH = 2.0           # dirt path along x at y = 0

# Texture tile sizes: meters covered by one copy of the image. These are only
# fallbacks; the real size from Poly Haven (info.json) is used when available.
GRASS_TILE = 2.5
MUD_TILE = 2.0
PEBBLE_TILE = 1.5
PATH_TILE = 2.0

# Material order matters: the numbers are used as face material indices.
MATERIALS = ["grass_ground", "brown_mud_02", "river_small_rocks", "stony_dirt_path"]
FALLBACK_TILES = [GRASS_TILE, MUD_TILE, PEBBLE_TILE, PATH_TILE]
TILES = [common.tile_size(m, t) for m, t in zip(MATERIALS, FALLBACK_TILES)]
GRASS, MUD, PEBBLES, PATH = 0, 1, 2, 3

OUTPUT_DIR = os.path.join(common.PROJECT_ROOT, "assets", "models", "terrain")

# Distances from the river centre line where we put grid columns. Closer
# together near the water (finer cross-section), wider far away.
U_LINES = [0, 1, 2, 2.5, 3, 3.5, 4, BANK_TOP_HALF_WIDTH, BANK_TOP_HALF_WIDTH + MUD_STRIP,
           7, 8.5, 10, 12, 14, 16, 18, 20, 23, 26, 29, 32, 35]
# Bank profile: (distance from centre, height). Heights in between are interpolated.
# It passes through z = WATER_LEVEL exactly at WATER_WIDTH / 2.
BANK_PROFILE = [
    (BED_HALF_WIDTH, GROUND_LEVEL - BED_DEPTH),
    (WATER_WIDTH / 2, WATER_LEVEL),
    (4.0, -0.17),
    (BANK_TOP_HALF_WIDTH, GROUND_LEVEL),
]


# --- Small math helpers -----------------------------------------------------------
def smoothstep(a, b, x):
    """0 below a, 1 above b, a smooth S-curve in between."""
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3.0 - 2.0 * t)


def river_center_x(y):
    """The river centre line: a gentle sine, but dead straight near the bridge."""
    swing = smoothstep(STRAIGHT_HALF_LENGTH, STRAIGHT_HALF_LENGTH + 8.0, abs(y))
    return MEANDER_AMPLITUDE * math.sin(2 * math.pi * y / MEANDER_LENGTH) * swing


def river_height(d):
    """Ground height at distance d from the river centre line (the bank shape)."""
    if d <= BANK_PROFILE[0][0]:
        return BANK_PROFILE[0][1]
    for (d0, z0), (d1, z1) in zip(BANK_PROFILE, BANK_PROFILE[1:]):
        if d <= d1:
            return z0 + (z1 - z0) * (d - d0) / (d1 - d0)
    return GROUND_LEVEL


def distance_to_rect(x, y, x0, x1, y0, y1):
    """Distance from a point to a rectangle (0 when inside it)."""
    dx = max(x0 - x, 0.0, x - x1)
    dy = max(y0 - y, 0.0, y - y1)
    return math.hypot(dx, dy)


def ground_noise(x, y, d):
    """Gentle bumps (+- NOISE_HEIGHT). Switched off on the plots, near the
    bridge approach and near the river, so those stay flat and predictable."""
    ax = abs(x)
    keep_flat = min(
        distance_to_rect(ax, y, PLOT_X_MIN, PLOT_X_MAX, -PLOT_Y_HALF, PLOT_Y_HALF),
        distance_to_rect(ax, y, 0.0, PLOT_X_MIN, -5.0, 5.0),
    )
    weight = smoothstep(0.0, 4.0, keep_flat) * smoothstep(5.5, 8.0, d)
    # Two sine waves added together look random enough and are deterministic.
    wave = (math.sin(x * 0.45 + 1.3) * math.cos(y * 0.37 + 0.4)
            + math.sin(x * 0.17 - y * 0.23 + 2.0)) / 2.0
    return NOISE_HEIGHT * weight * wave


def terrain_height(x, y):
    """Final ground height at a world position."""
    d = abs(x - river_center_x(y))
    z = river_height(d) if d < BANK_TOP_HALF_WIDTH else GROUND_LEVEL
    return z + ground_noise(x, y, d)


# --- Building the mesh -----------------------------------------------------------
def y_lines():
    """Rows along the river: 1 m steps near the bridge, 2.5 m far away."""
    half = TERRAIN_SIZE_Y / 2
    near = [float(v) for v in range(-20, 21)]
    far = [20 + 2.5 * i for i in range(1, int((half - 20) / 2.5) + 1)]
    return [-v for v in reversed(far)] + near + far


def column_x(u, y):
    """World x of a grid column. u is the distance across from the river centre.
    Columns follow the meander near the river and fade back to straight lines,
    so the outer edge of the terrain is a clean rectangle."""
    follow = 1.0 - smoothstep(10.0, 25.0, abs(u))
    return u + river_center_x(y) * follow


def choose_material(xc, yc, d):
    """Pick a material for a face from where its centre is."""
    if d < BED_HALF_WIDTH:
        return PEBBLES
    if d < BANK_TOP_HALF_WIDTH + MUD_STRIP:
        # Dirt path takes over from the top of the bank, so it leads to the water.
        on_path = abs(yc) < PATH_WIDTH / 2 and abs(xc) <= PLOT_X_MAX and d > BANK_TOP_HALF_WIDTH
        return PATH if on_path else MUD
    if abs(yc) < PATH_WIDTH / 2 and abs(xc) <= PLOT_X_MAX:
        return PATH
    return GRASS


def build_terrain():
    """Make the terrain object: one mesh, 4 materials, smooth shaded."""
    us = [-u for u in reversed(U_LINES[1:])] + U_LINES
    ys = y_lines()

    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.verify()
    # One vertex per grid point.
    grid = []
    for y in ys:
        row = []
        for u in us:
            x = column_x(u, y)
            row.append(bm.verts.new((x, y, terrain_height(x, y))))
        grid.append(row)

    # One quad per grid cell. Counter-clockwise seen from above = normal points up.
    for j in range(len(ys) - 1):
        for i in range(len(us) - 1):
            quad = [grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i]]
            face = bm.faces.new(quad)
            face.smooth = True
            xc = sum(v.co.x for v in quad) / 4
            yc = sum(v.co.y for v in quad) / 4
            d = abs(xc - river_center_x(yc))
            face.material_index = choose_material(xc, yc, d)
            # Real-world UVs: top-down, 1 tile = TILES[material] meters.
            tile = TILES[face.material_index]
            for loop in face.loops:
                loop[uv_layer].uv = (loop.vert.co.x / tile, loop.vert.co.y / tile)

    mesh = bpy.data.meshes.new("river_terrain")
    bm.to_mesh(mesh)
    bm.free()
    for asset_id in MATERIALS:
        mesh.materials.append(common.make_material(asset_id))
    obj = bpy.data.objects.new("river_terrain", mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def height_at(obj, x, y):
    """Measure the real mesh height by shooting a ray straight down."""
    hit, location, _normal, _index = obj.ray_cast((x, y, 10.0), (0, 0, -1))
    return location.z if hit else None


def write_json():
    """Save the key numbers so Godot code can read them."""
    data = {
        "terrain_size_x": TERRAIN_SIZE_X,
        "terrain_size_y": TERRAIN_SIZE_Y,
        "ground_level": GROUND_LEVEL,
        "water_level": WATER_LEVEL,
        "bed_level": GROUND_LEVEL - BED_DEPTH,
        "water_width": WATER_WIDTH,
        "bank_top_width": BANK_TOP_HALF_WIDTH * 2,
        "straight_half_length": STRAIGHT_HALF_LENGTH,
        "note": "Blender axes: X across the river, Y along it, Z up. "
                "In Godot (Y-up) Blender Y becomes -Z. River centre is x = 0 at the bridge.",
    }
    path = os.path.join(OUTPUT_DIR, "river_terrain.json")
    with open(path, "w") as f:
        json.dump(data, f, indent=2)
        f.write("\n")
    print(f"WROTE {os.path.relpath(path, common.PROJECT_ROOT)}")


def main():
    common.clear_scene()
    terrain = build_terrain()
    common.export_glb(terrain, "river_terrain", OUTPUT_DIR)
    write_json()
    bb = [terrain.matrix_world @ v.co for v in terrain.data.vertices]
    lo = [min(v[i] for v in bb) for i in range(3)]
    hi = [max(v[i] for v in bb) for i in range(3)]
    print(f"BBOX min={tuple(round(c, 3) for c in lo)} max={tuple(round(c, 3) for c in hi)}")
    for x in (0, 3, -3, 10, -10, 25):
        print(f"HEIGHT z({x},0) = {height_at(terrain, x, 0):.3f}")


main()
