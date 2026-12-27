# Reference data

`python -m tools.build_reference` checks these files and rebuilds `reference.sqlite`.

- `additives_off.json` contains data from [Open Food Facts](https://world.openfoodfacts.org), available under the [Open Database License 1.0](https://opendatacommons.org/licenses/odbl/1-0/). Downloaded 25 December 2026. `reference.sqlite` includes it, so the SQLite file is shared under the same licence.
- `additives.json`, `ingredients.json`, `functions.json` and `guidelines.json` are our own wording. Each entry names the source that was read.
- An `unverified` entry is one whose function we could not confirm in a source we could open. The app does not explain it.
- All explanations are drafts until the project owner (English) or a fluent speaker (Tamil, Telugu, Hindi, Kannada) marks them `approved`.
- Codex blocks automated access. The INS 330 source was read when v0.1 was built and was not reopened for v0.2.
- `who.json` holds acceptable daily intakes from the [WHO JECFA database](https://apps.who.int/food-additives-contaminants-jecfa-database/) and advice from the [WHO healthy diet fact sheet](https://www.who.int/news-room/fact-sheets/detail/healthy-diet), read on 27 December 2026. It is read directly, not through `reference.sqlite`. WHO does not grade ingredients: groups A, B and C are our own, explained in `app/who.py`. It covers 57 additives. An additive is left out if its record was not found, was withdrawn or gave no such limit.
