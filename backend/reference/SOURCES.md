# Reference data

`python -m tools.build_reference` checks these files and rebuilds `reference.sqlite`.

- `additives_off.json` contains data from [Open Food Facts](https://world.openfoodfacts.org), available under the [Open Database License 1.0](https://opendatacommons.org/licenses/odbl/1-0/). Downloaded 25 December 2026. `reference.sqlite` includes it, so the SQLite file is shared under the same licence.
- `additives.json`, `ingredients.json`, `functions.json` and `guidelines.json` are our own wording. Each entry names the source that was read.
- An `unverified` entry is one whose function we could not confirm in a source we could open. The app does not explain it.
- All explanations are drafts until the project owner (English) or a fluent speaker (Tamil, Telugu, Hindi) marks them `approved`.
- Codex blocks automated access. The INS 330 source was read when v0.1 was built and was not reopened for v0.2.
