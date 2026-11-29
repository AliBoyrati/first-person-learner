# Blender scripts

Headless Blender scripts that build low-poly, real-world-scale (meters) models
and export them as `.glb` for Godot. Run every command from the project root.

Tested with Blender 5.3.0, expected at `/Applications/Blender.app` (macOS).
For the Godot side (installing the editor, opening the project) see the [main README](../../README.md).

## Scripts

| File | What it does |
|---|---|
| `fetch_textures.py` | Downloads CC0 PBR textures (1K JPG: diffuse, normal, roughness) from Poly Haven into `assets/textures/<id>/` saves each texture's real-world size to `info.json`, and updates the generated table in `docs/CREDITS.md` (hand-written credits outside the markers are kept). Existing files are skipped. Plain Python, no Blender needed. |
| `common.py` | Helpers shared by the Blender scripts: clear scene, build a material from a texture folder, real-world UVs, edge bevel, tube builder, GLB export. Not run directly. |
| `bridge_parts.py` | Builds the bridge parts (beams, plank, log post, rope, rope coil) and exports them to `assets/models/bridge/`. Sizes are constants at the top of the file. |
| `village.py` | Builds the village (two houses, well, fences, gate, crate, woodpile) and exports them to `assets/models/village/`. Origin at bottom centre, door side facing -Y. Sizes and house specs are constants at the top. Fence panels are the exception: origin is the first post, posts at x=0 and x=2, so place panels 2 m apart (the shared post overlaps exactly). |
| `rocks.py` | Downloads Poly Haven `rock_07`, `rock_09`, `boulder_01` into `tools/blender_scripts/.cache/` (git-ignored), decimates them (about 800 / 800 / 1,500 triangles), scales them (0.6 / 1.0 / 2.0 m) and exports `rock_a`, `rock_b`, `boulder` to `assets/models/village/`. Copies their 1K textures to `assets/textures/<id>/` and writes the models credits section in `docs/CREDITS.md`. Needs internet on first run. |
| `riverbank.py` | Builds the river terrain for the bridge mission (70 x 90 m, river along Y, ground at z=0, water level z=-0.5, 4 materials on one mesh) and exports `assets/models/terrain/river_terrain.glb` plus `river_terrain.json` (water level, width, etc. for Godot). Sizes are constants at the top. The water itself is not in the model. |
| `cart.py` | Builds the two-axle ox cart (bed, shafts, sacks, 8-spoke wheels, about 1,800 triangles) and exports `assets/models/cart/ox_cart.glb`. Forward is +X, origin at the centre at ground level. Objects: `cart_body` plus `wheel_fl`, `wheel_fr`, `wheel_rl`, `wheel_rr`, each with its origin at its own axle centre (x = +-0.75, y = +-0.6, z = 0.5 in Blender) so Godot can spin them. Blender +Y is the left side. Sizes are constants at the top. |

## How to run

1. Download the textures (once):

   ```
   python3 tools/blender_scripts/fetch_textures.py
   ```

2. Generate the models:

   ```
   /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python tools/blender_scripts/bridge_parts.py
   ```

   Use `riverbank.py`, `village.py` and `rocks.py` the same way.
   Each exported file is printed with its size in meters and triangle count.

3. Let Godot import them (creates the `.import` files, which should be committed):

   ```
   tools/godot/godot --headless --editor --quit
   ```

## Notes

- Blender axes: X is the length of a part. Godot is Y-up; the exporter converts.
- Textures are mapped in meters, so long beams do not stretch the texture.
  The tile size is the texture's real size from Poly Haven (`assets/textures/<id>/info.json`);
  the `*_TILE_FALLBACK` constants are only used if that file is missing.
  Each part gets a repeatable random UV offset (seeded from its name), so parts do not all start on the same knot.
- Poly Haven has no rope texture, so rope uses `hessian_230` (jute fibre).
- The `.glb` files do not embed textures. They reference the shared files in
  `assets/textures/<id>/` by relative path (`../../textures/...`). One texture set
  is used by every model, so the `.glb` files are small (3 to 5 KB; `rope_coil` is about 21 KB and `river_terrain` about 130 KB because of their meshes) and the repo stays small.
  Run `fetch_textures.py` first, and keep `assets/textures/` next to `assets/models/`.
