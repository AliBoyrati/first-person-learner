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

A river splits two small villages. Build a wooden bridge across it from beams, planks, posts and rope, then press **Test**: a weight crosses. If the design is too weak, the beams bend and the bridge collapses.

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
| `scenes/` | Godot scenes (`.tscn`) |
| `scripts/` | GDScript code |
| `assets/models/` | 3D models, exported as `.glb`, real-world scale in meters |
| `assets/textures/` | Textures and materials |
| `missions/` | Mission definitions |
| `docs/` | Design notes and `CREDITS.md` for third-party assets |
| `tools/` | Helper scripts, e.g. `tools/blender_scripts/` to regenerate assets |

## Contributing

Contributions are welcome. Keep code simple and commented — many people will learn from it. Third-party assets must be CC0 or similarly free, and logged in `docs/CREDITS.md`.

## License

[MIT](LICENSE). Third-party assets keep their own licenses, listed in `docs/CREDITS.md`.
