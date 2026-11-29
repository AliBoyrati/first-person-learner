# Handoff

## Goal
Build the first "First Person Learner" mission: a bridge over a river between two villages, in Godot 4.7 (Forward+). Steps from the brief: 1 Godot setup, 2 project setup, 3 Blender + MCP, 4 asset pipeline, 5 bridge mission prototype.

## Done
- Step 1: Godot 4.7.2 in `tools/godot/` (git-ignored), launcher `tools/godot/godot`.
- Step 2: project, folders, README, MIT license, .gitignore. GitHub: https://github.com/AliBoyrati/first-person-learner (CI: headless import check).
- Step 3: Blender 5.3 at /Applications/Blender.app; MCP `mcp-for-blender` registered for Claude Code; add-on enabled, connection tested.

## In progress
- Step 4a: bridge parts built (`tools/blender_scripts/bridge_parts.py`, `fetch_textures.py`, `common.py` → `assets/models/bridge/*.glb`, external texture refs, 140 KB). In review (Claude reviewer + Fable). Known: wood texture repeats visibly (~0.7 m), fix UV tile size. Not committed yet.
- Step 4b: riverbank.py → assets/models/terrain/river_terrain.glb (+ .json with water level/width). Building.
- Step 5a: player controller (scripts/player/player.gd, scenes/player/player.tscn, scenes/dev/player_test.tscn), Jolt physics. Adding step-up logic. Not committed yet.
- 4a review fixes queued (send after riverbank agent finishes common.py): shared ring verts so smooth shading works (build_tube), cap UVs perpendicular to path, stale comments, names from constants (f"beam_{length:g}m"), fetch .part + atomic rename, CREDITS.md generated section only (keep hand-added credits), tile size from Poly Haven API dimensions + random UV offset per part, backface culling, note tested Blender 5.3.
- Gemini (agy) can't run headless reviews: needs a command permission rule. Using Fable as second reviewer instead.

## Next steps
1. Review 4a, check in Godot, commit.
2. 4b: riverbank + riverbed (river 6 m wide, ~0.6 m deep).
3. 4c: village (houses, well, fences, rocks; CC0 where complex), log in docs/CREDITS.md.
4. Step 5: FPS controller, world scene, beam placement, stress test.

## Decisions
- River 6 m wide, shallow; posts in riverbed as mid supports.
- Physics: rigid beams + breakable joints; strength from size, span, orientation.
- Beams 0.10 x 0.20 m (2/3/4/6 m), planks 1.5 x 0.20 x 0.04 m, posts 0.20 m dia x 2.5 m.
- Assets: .glb in assets/models, meters, low-poly, Poly Haven CC0 textures at 1K.

- Village (4c): rocks = Poly Haven rock_07, rock_09, boulder_01 decimated by script to <1.5k tris; ground textures grass_ground, stony_dirt_path, brown_mud_02, river_small_rocks (1K); houses/well/fences scripted (no realistic CC0 exists, Kenney too stylised); water normal = Godot NoiseTexture2D; trees deferred (CC0 ones too heavy).
- User delegated all design decisions (2026-11-30): keep building to completion.

## Open questions
- None.
