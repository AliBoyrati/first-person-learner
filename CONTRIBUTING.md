# Contributing to First Person Learner

Thanks for helping! Anyone can contribute: code, 3D models, missions, translations, or ideas.

## Ground rules

- **Keep it simple and commented.** Many contributors will learn from this code.
- **Small pull requests.** One feature or fix per PR.
- **Real-world scale.** Models are in meters and exported as `.glb` to `assets/models/`.
- **Free assets only.** Third-party assets must be CC0 (e.g. Poly Haven, Kenney, ambientCG) and logged in `docs/CREDITS.md`.
- **Reproducible assets.** If you generate a model with a Blender script, commit the script in `tools/blender_scripts/`.

## Before opening a PR

Check the project loads without errors (the GitHub "Godot check" runs the same test):

```sh
godot --headless --editor --quit
```

## License

By contributing, you agree your work is released under the [MIT License](LICENSE).
