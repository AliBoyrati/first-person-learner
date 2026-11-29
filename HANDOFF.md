# Handoff

## Goal
Build the first "First Person Learner" mission: a bridge over a river between two villages, in Godot 4.7 (Forward+). Steps from the brief: 1 Godot setup, 2 project setup, 3 Blender + MCP, 4 asset pipeline, 5 bridge mission prototype.

## Done
- Step 1: Godot 4.7.2 in `tools/godot/` (git-ignored), launcher `tools/godot/godot`.
- Step 2: project, folders, README, MIT license, .gitignore. GitHub: https://github.com/AliBoyrati/first-person-learner (CI: headless import check).
- Step 3: Blender 5.3 at /Applications/Blender.app; MCP `mcp-for-blender` registered for Claude Code; add-on enabled, connection tested.

## In progress
- Committed: 2cd5fef asset pipeline (bridge parts, terrain), 894189f player + mission world (scenes/missions/bridge/bridge_mission.tscn is main scene).
- 4c village (tools/blender_scripts/village.py, rocks.py → assets/models/village/): building.
- 5c structural solver (scripts/structure/, tests/run_tests.gd, docs/design/bridge_physics.md): building. C24 timber (EN 338: f_m,k 24 MPa, E 11 GPa, 420 kg/m3), simply supported spans between supports, load path plank → beam → post/ground.
- 5b build tool (scripts/build/, scenes/build/): building. Keys 1-6 select, R rotate, F flip tall/flat, wheel post depth, E/click place, right click/X remove.
- Gemini (agy) can't run headless; Fable needs paid credits. Second reviewer = Opus's own checks.

## Next steps
1. Review + commit village; place villages in the mission scene (VillageWest/East).
2. Review + commit solver and build tool.
3. 5d: test run — 1500 kg ox cart (RigidBody3D) crosses at ~0.8 m/s; solver each physics frame; beam bend shader (exaggerated, labelled); failed beam → two falling RigidBody3D halves; unsupported pieces unfreeze; result panel (held / failed, max utilization, critical piece). Test button: key Enter + physical button on the bank.
4. Final review, README "how to play", push.

## Decisions
- River 6 m wide, shallow; posts in riverbed as mid supports.
- Physics: hybrid. Strength and bending from real beam formulas (C24 timber, stress = M/S, so tall side up = 2x stronger), collapse with Godot rigid bodies (a failed beam splits into 2 falling halves, unsupported pieces fall). Test load: 1500 kg ox cart. More stable and more educational than joint springs.
- Beams 0.10 x 0.20 m (2/3/4/6 m), planks 1.5 x 0.20 x 0.04 m, posts 0.20 m dia x 2.5 m.
- Assets: .glb in assets/models, meters, low-poly, Poly Haven CC0 textures at 1K.

- Village (4c): rocks = Poly Haven rock_07, rock_09, boulder_01 decimated by script to <1.5k tris; ground textures grass_ground, stony_dirt_path, brown_mud_02, river_small_rocks (1K); houses/well/fences scripted (no realistic CC0 exists, Kenney too stylised); water normal = Godot NoiseTexture2D; trees deferred (CC0 ones too heavy).
- User delegated all design decisions (2026-11-30): keep building to completion.

## Open questions
- None.
