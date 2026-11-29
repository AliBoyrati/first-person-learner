# Handoff

## Goal
Build the first "First Person Learner" mission: a bridge over a river between two villages, in Godot 4.7 (Forward+). Steps from the brief: 1 Godot setup, 2 project setup, 3 Blender + MCP, 4 asset pipeline, 5 bridge mission prototype.

## Done
- Step 1: Godot 4.7.2 in `tools/godot/` (git-ignored), launcher `tools/godot/godot`.
- Step 2: project, folders, README, MIT license, .gitignore. GitHub: https://github.com/AliBoyrati/first-person-learner (CI: headless import check).
- Step 3: Blender 5.3 at /Applications/Blender.app; MCP `mcp-for-blender` registered for Claude Code; add-on enabled, connection tested.

## In progress
- All core features committed and pushed (latest 362155d): assets, player, world + villages, placement tool, solver (25 tests, CI), test run (cart, bending, collapse, result panel, F9/F10 demos).
- Running: full gameplay review (reviewer); ox cart Blender asset (tools/blender_scripts/cart.py → assets/models/cart/ox_cart.glb, wheels separate objects).

## Next steps
1. Polish round from review + screenshots: hide build HUD during test/result, shrink key list, de-duplicate "R: reset" on result panel, wording "overloaded (over 100%)", swap primitive cart for ox_cart.glb (spin wheels).
2. README: how to play, controls, the engineering behind it; screenshot in docs/.
3. Final checks (tests, headless, screenshots), commit, push.

## Decisions
- River 6 m wide, shallow; posts in riverbed as mid supports.
- Physics: hybrid. Strength and bending from real beam formulas (C24 timber, stress = M/S, so tall side up = 2x stronger), collapse with Godot rigid bodies (a failed beam splits into 2 falling halves, unsupported pieces fall). Test load: 1500 kg ox cart. More stable and more educational than joint springs.
- Beams 0.10 x 0.20 m (2/3/4/6 m), planks 1.5 x 0.20 x 0.04 m, posts 0.20 m dia x 2.5 m.
- Assets: .glb in assets/models, meters, low-poly, Poly Haven CC0 textures at 1K.

- Village (4c): rocks = Poly Haven rock_07, rock_09, boulder_01 decimated by script to <1.5k tris; ground textures grass_ground, stony_dirt_path, brown_mud_02, river_small_rocks (1K); houses/well/fences scripted (no realistic CC0 exists, Kenney too stylised); water normal = Godot NoiseTexture2D; trees deferred (CC0 ones too heavy).
- User delegated all design decisions (2026-11-30): keep building to completion.

## Open questions
- None.
