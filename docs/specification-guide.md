# Uttachathu · How to prepare the agent handoff

Proposed format · Specification only · 25 December 2026

Use [AWS AI-DLC Inception](https://github.com/awslabs/aidlc-workflows/blob/main/docs/reference/04-stages/inception.md) to organize decisions and dependencies. Borrow the requirements, design and tasks structure from [Kiro feature specs](https://kiro.dev/docs/specs/). The extra files below are project choices. Any coding agent that reads Markdown can use them.

## What the planning model must deliver

Keep one authoritative home for each decision. Reference stable IDs across files. Begin with the [PRD](requirements.md), [data plan](data-plan.md), [architecture](design.md) and [ordered tasks](tasks.md).

| File | What a smaller model needs from it |
| --- | --- |
| docs/requirements.md | Agreed release boundary, user journeys, numbered requirements and observable acceptance examples. Separate deferred ideas. |
| docs/ux.md | Annotated references, screen states and transitions, exact Tamil copy, long text, permissions, cancellation, partial results, accessibility and visual acceptance checks. |
| docs/design.md | Chosen platform, supported OS, component boundaries, provider choices, data flow, privacy, failure handling, time and cost limits, exact tool versions and verification commands. Record why each material choice was made. |
| docs/contracts/ | Versioned input and output definitions with valid, partial and invalid examples. Include source text, translated text, quantity, unit, basis, unknowns, evidence and the distinction between printed and calculated values. |
| docs/acceptance.md | Map each requirement to concrete input, expected output, forbidden output and automated or physical check. Include reviewed Tamil answers and edge cases. Keep the expected answers independent of the implementation. |
| docs/tasks.md | Ordered checklist of small tasks. Give each a stable ID, dependencies, scope, constraints, checks and completion evidence. Split large tasks into linked files only as needed. |
| AGENTS.md | Short starting instructions for the implementation agent, approved scope, commands, decision boundaries and where to resume. Preserve existing user instructions. |

## When the spec is ready

1. Agree on the demo device, launch fallback, real package, required sections and which experiences must ship. Freeze a dated scope revision.
2. Resolve each cross-component decision once. For example, the same printed unit and serving basis must reach the result and the speech renderer. Specify how unknowns propagate.
3. Give every committed requirement at least one success check and a failure check. Trace each to a task. Include actual repository paths and runnable commands for the chosen stack before marking a task ready.
4. Have a fresh reader walk through one scan using only the files. If they must guess how to handle an unreadable column, the specification still has a gap.

## Example task card

**Calculate whole-bottle sugar.** Illustrative format only. Follow the actual task IDs in the [task list](tasks.md).

| Field | Specification |
| --- | --- |
| Outcome | A shopper can see total sugars for a full bottle while retaining the printed per-100-ml value. |
| Trace | R4, A2 visual portion, A4. Speech is tested separately under R6. |
| Depends on | Approved nutrient record, agreed precision policy and a working test runner. |
| Change boundary | Portion calculation and its tests. Leave capture, translation, speech and source records unchanged. |
| Input | Synthetic record with total sugars 6 g per 100 ml, pack 250 ml, added sugars absent. |
| Expected | 6 × 250 ÷ 100 = 15 g total sugars per bottle, marked calculated. Retain 6 g per 100 ml as printed. Added sugars stay unknown. |
| Negative cases | A 250 g pack with only a volume basis, a missing denominator or an unreadable value yields no total. A printed zero remains zero. Re-selecting the bottle still yields 15 g. |
| Verification | Check the example and all negative cases, then run the regression suite. Supply exact commands when the stack is selected. Record results and changed files against the matching task. |
| Stop condition | If the approved record cannot express the serving basis, report that contract gap. Do not silently assume a serving size or change the expected answer. |

## How the implementation agent should proceed

After implementation is explicitly authorized, work through ready tasks in dependency order. Start with one complete path on the chosen phone — shortcut, camera, real English label, Tamil result, dismissal. A fixture can verify formatting. Only a real capture demonstrates that the whole path works.

For each task, read the referenced sections, add the relevant checks, implement the bounded change and run the specified checks. Fix failures within scope. Record status, evidence and any remaining physical verification in the task entry. Continue automatically when checks pass. If blocked, record the precise missing decision and continue independent work. Never weaken acceptance tests to make a task pass.

Reserve human review for the agreed scope, the first real scan on the phone and the final Tamil demo. Escalate a new decision affecting privacy, spend or product meaning if the spec leaves it unresolved. A passing build cannot establish whether a Tamil sentence sounds natural or a shortcut actually works from the lock screen.

## Device decision

**Flutter on Android first — physical OnePlus Nord.** Android supports [translucent activities](https://developer.android.com/reference/android/app/Activity#setTranslucent(boolean)) and [Quick Settings tiles](https://developer.android.com/develop/ui/views/quicksettings-tiles). The [original Nord manual, page 49](https://device.report/m/cbb02a1f4b760dcbd990a3ca264bc7138c13e6bbf8be103890c5944b30804b65.pdf#page=49) describes screen-off letter gestures for selected apps. It assigns power-button hold to the assistant or power menu. Check the installed OxygenOS version and settings. A tile takes a swipe and tap and does not satisfy a strict hardware-button requirement.

**Later target — standard iPhone 15.** It lacks the [Action button](https://support.apple.com/guide/shortcuts/run-shortcuts-with-the-action-button-apdfea15680b/ios). [Back Tap](https://support.apple.com/guide/shortcuts/run-shortcuts-tapping-iphone-apd897693606/ios) can run a shortcut. Test launch and return behavior before promising the design’s lock-screen effect.

**Physical check.** Test from another app while unlocked and again with the screen off. Record the gesture, unlock prompt, time to usable viewfinder, visible background and destination after dismissal. Treat the two starting states separately. If a hardware press is mandatory, resolve feasibility before committing to either platform.
