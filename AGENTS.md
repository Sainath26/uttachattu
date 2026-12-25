# Uttachathu

Follow the user's current instructions. Specs are versioned in specs/, and specs/README.md says which version is active. v0.1 describes what is built today. v0.2 is active and ready to build. Where they differ, v0.2 wins. For implementation work, start with the active version's tasks.md and the first unfinished task whose dependencies are met. Use requirements.md for product scope, design.md for architecture, ux.md for screens and contracts/ for interfaces in the same folder. The older context/HANDOFF.md and simulated videos supply background. Later product decisions in specs/ take precedence.

- docs/ holds the public product page for GitHub Pages. Update it when a feature ships.
- Keep Flutter Android-first. Isolate native host work and all model providers. The app calls the backend only.
- Keep label evidence, deterministic calculations and generated explanations separate. Preserve units, serving bases, qualifiers and unknowns.
- Keep real photos, recordings and API keys out of the repository. Use synthetic examples by default. Distinguish simulated checks from live and physical-device results.
- Run the checks for each task in the active version's tasks.md and acceptance.md. Record outcomes and remaining checks in the task list. Continue independent tasks when a live dependency is unavailable. Report concrete risks and unresolved decisions directly.
