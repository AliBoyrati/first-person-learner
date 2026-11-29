# First Person Learner

**Learn real jobs by doing them, in first person.**

First Person Learner is a free, open-source game where anyone — any age, any country — learns real work by actually doing it. You don't watch a video about building a bridge: you pick up the beams, place them, and test whether your bridge holds.

## Mission

Make practical, real-world skills free and playable for everyone.

- **Learn by doing.** Every mission is a real job, done hands-on in first person.
- **Rank up by performing.** Your rank comes from how well you do the work, not from time spent. A high rank should mean something, like a qualification.
- **Free forever.** MIT-licensed, runs on modest computers, no paywalls.

## Vision

Over time, First Person Learner grows into a living world where every job connects: the carpenter's beams build the bridge, the bridge lets the farmer reach the market, and so on. Players don't just play the world — they help build it, by contributing missions, assets and code.

## First mission: the bridge

A 6 m river splits two small villages. Build a timber bridge across it from beams, planks and posts, then press the red **Test** button: a loaded 1,500 kg ox cart drives across. If your design is too weak, the beams bend and snap, and the cart ends up in the river.

![The ox cart crossing a player-built bridge](docs/images/bridge_test.jpg)

The strength is real engineering, not guesswork. Beams are C24 softwood (EN 338), and the game uses the same beam formulas an engineer would, so the lessons carry over to real life:

- **Tall side up is twice as strong** as the same beam laid flat.
- **Shorter spans are much stronger.** Drive posts into the riverbed to shorten them.
- **Put beams under the wheels.** Planks are thin, so a wheel between beams bends them a lot.

See [docs/design/bridge_physics.md](docs/design/bridge_physics.md) for the formulas and the simplifications.

![A bridge that failed, with the reason and a tip](docs/images/bridge_failed.jpg)

### How to play

| Key | Action |
|---|---|
| WASD, mouse | Walk and look |
| Shift / Space | Sprint / jump |
| 1–6 | Pick a beam (2, 3, 4 or 6 m), a plank or a post |
| R (Shift+R) | Turn the piece 90° (15°) |
| F | Flip a beam: tall or flat |
| Mouse wheel | Raise or lower a post |
| Click or E | Place the piece |
| Right-click or X | Pick a piece back up |
| E on the red button, or Enter | Start the test |
| V | Show stress colours (green = fine, red = near breaking) |
| Backspace | Stop the test |
| R (after a test) | Reset and keep building |
| H | Hide or show the key help |
| F9 / F10 | Load a demo bridge that holds / one that breaks |
| Esc | Free the mouse |

During the test, the bar at the top shows how close the most stressed piece is to breaking. 100% means it breaks. The bending is drawn 20× larger than real so you can see it.

## Running the project

You need **Godot 4.7** (standard build, not .NET). Get it from <https://godotengine.org/download>.

1. Clone this repository.
2. Open Godot, click **Import**, and select `project.godot` in this folder.
3. Press **F5** to play.

**Optional — project-local Godot.** You can put Godot inside `tools/godot/` (ignored by git) and run it from the project folder:

```sh
# macOS: place Godot.app in tools/godot/, plus a small launcher script `tools/godot/godot`
tools/godot/godot --version          # check the version
tools/godot/godot -e                 # open the editor
tools/godot/godot --headless --quit  # check the project loads without errors
```

## Project layout

| Folder | What's in it |
|---|---|
| `scenes/` | Godot scenes (`.tscn`). The bridge mission is `scenes/missions/bridge/bridge_mission.tscn`. |
| `scripts/` | GDScript code: `player/`, `build/` (placing pieces), `structure/` (the timber engineering solver), `mission/` (the cart test), `world/` |
| `tests/` | Unit tests. Run with `godot --headless --script tests/run_tests.gd` (after opening the project once). |
| `shaders/` | Water and beam-bending shaders |
| `assets/models/` | 3D models, exported as `.glb`, real-world scale in meters |
| `assets/textures/` | Textures and materials |
| `missions/` | Mission definitions |
| `docs/` | Design notes and `CREDITS.md` for third-party assets |
| `tools/` | Helper scripts. `tools/blender_scripts/` regenerates every model with headless Blender (see its README). |

## Contributing

Contributions are welcome. Keep code simple and commented — many people will learn from it. Third-party assets must be CC0 or similarly free, and logged in `docs/CREDITS.md`.

## License

[MIT](LICENSE). Third-party assets keep their own licenses, listed in `docs/CREDITS.md`.
