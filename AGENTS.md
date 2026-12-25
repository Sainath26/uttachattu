# Uttachathu

Follow the user's current instructions. For implementation work, start with docs/tasks.md and the first unfinished task whose dependencies are met. Use docs/requirements.md for product scope, docs/design.md for architecture, docs/ux.md for screens and docs/contracts/ for interfaces. The older context/HANDOFF.md and simulated videos supply background. Later product decisions in docs/ take precedence.

- Keep Flutter Android-first. Isolate native host work and all model providers. The app calls the backend only.
- Keep label evidence, deterministic calculations and generated explanations separate. Preserve units, serving bases, qualifiers and unknowns.
- Keep real photos, recordings and API keys out of the repository. Use synthetic examples by default. Distinguish simulated checks from live and physical-device results.
- Run the checks for each task in docs/tasks.md and docs/acceptance.md. Record outcomes and remaining checks in the task list. Continue independent tasks when a live dependency is unavailable. Report concrete risks and unresolved decisions directly.
