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
| `riverbank.py` | Builds the river terrain for the bridge mission (70 x 90 m, river along Y, ground at z=0, water level z=-0.5, 4 materials on one mesh) and exports `assets/models/terrain/river_terrain.glb` plus `river_terrain.json` (water level, width, etc. for Godot). Sizes are constants at the top. The water itself is not in the model. |

## How to run

1. Download the textures (once):

   ```
   python3 tools/blender_scripts/fetch_textures.py
   ```

2. Generate the models:

   ```
   /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python tools/blender_scripts/bridge_parts.py
   ```

   Use `riverbank.py` the same way for the terrain.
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
