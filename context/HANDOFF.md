# Uttachath | Project handoff for Codex

## Where we left off on 25 December 2026

Harish named the project Uttachath, a Tamil reference to nutrition. QuickScan was the working name in the visual prototypes. Use Uttachath going forward. The team is building for the [Sarvam AI Year-End Hackathon](https://www.sarvam.ai/year-end-hackathon). The previous discussion covered ideation, two visual prototypes, feasibility and a proposed specification structure. No working app or live inference results came out of that chat. Inspect the actual workspace for any existing work.

**Resume at the specification stage.** Read the repository instructions and existing docs. Draft a concise PRD in docs/requirements.md first, preserving existing work. Distinguish user requirements, proposed choices and questions that affect scope. Do not assume the team has committed to a platform. Continue the design discussion before implementing unless the user asks to code.

## Product intent

Get a useful answer about the food in front of you with minimal navigation. A quick gesture should bring up a small translucent camera panel over the current context. Capture a product or loose food, show the result in the same panel, correct it or dismiss it. Avoid a full-screen dashboard as the entry point. The desired trigger is a long press like Siri. Validate OS support and preserve the quick interaction even if the trigger changes.

## Visual references

Open designs/advanced.png and designs/flow.jpg first. The latter shows the intermediate screens. The videos are simulated interactions. They establish the intended look and pace, not measured latency or working OS integration.

- [Basic still](designs/basic.png) and [10-second demo](designs/basic.mp4) show activation, viewfinder, capture, animated transition to thumbnail and nutrition, and dismissal.
- [Advanced still](designs/advanced.png) and [31-second demo](designs/advanced.mp4) show a Yuka-inspired product scan at 0–16 seconds, followed by two loose bread slices at 17–31 seconds. The clock and wallpaper stay visible. Retain large, readable figures and put detail behind a tap.
- The shake, scores, ingredient flags and alternative are illustrative. The bread numbers use a reference loaf. Do not present any of the mock data as actual recognition or validated ratings.

## Two core journeys

1. **Packaged food.** Scan a barcode for an exact product lookup. Offer a label photo if the record is missing. A front photo can suggest a candidate, but a visually similar bottle can have a different recipe. Confirm before linking. Show calories and macros for the stated serving or whole pack, and clearly distinguish these from per-100-g or per-100-ml values. The richer vision adds ingredients, additive explanations, dietary alerts, an explainable rating, comparable alternatives and history. [Yuka](https://yuka.io/en/app/) is the reference. Its [published method](https://help.yuka.io/l/en/article/ijzgfvi1jq-how-are-food-products-scored) considers nutritional quality, additives and organic status. Defer a numerical score unless rules and input coverage can be validated. Treat missing allergen information as unknown and direct users to the label.
2. **Unpackaged portion.** Photograph two bread slices with no wrapper. Identify likely food, count separately visible pieces, show editable food type, quantity and assumed weight per slice. Display estimates for the actual portion. Changing 2 → 1 → 2 should recalculate immediately without another inference. Save the confirmed portion. An optional follow-up asks whether these slices came from a previously scanned loaf. Never infer an exact brand, recipe or weight solely from the photo.

Example acceptance fixture from [Warburtons wholemeal](https://www.warburtons.co.uk/products/breakfast/bread/wholemeal-medium-800g-2/). One average 44.8 g slice has 103 kcal, 4.7 g protein, 16.9 g carbohydrate, 1.3 g fat, 2.9 g fibre and 1.1 g sugars. Two slices double those figures to 206 kcal, 9.4 g protein, 33.8 g carbohydrate, 2.6 g fat, 5.8 g fibre and 2.2 g sugars. Use this only when testing that serving basis. Label other portion estimates and allow correction.

## Proposed architecture to evaluate

- Mobile client captures a still, decodes barcodes locally where possible and renders the compact card. FastAPI keeps provider credentials on the server. Discard raw photos after processing by default. Do not commit keys or private test photos.
- Barcode → [Open Food Facts](https://openfoodfacts.github.io/documentation/docs/Product-Opener/v2/products/get-product-by-code/) → verify product and serving basis. Check coverage for actual Indian products and licensing before redistributing data.
- Loose food → [Gemma 4 hosted on Sarvam Token Factory](https://docs.sarvam.ai/api/token-factory/models/gemma-4-31b) → validate food candidates, count, unit and ambiguity → map to a curated reference. Test counting on real devices. Gemma is a third-party model. [Sarvam Vision via Document AI](https://docs.sarvam.ai/api/api-guides-tutorials/models/sarvam-vision) is intended for documents. Test it on cropped nutrition panels and verify decimals, units and serving sizes.
- Nutrition comes from sourced records and deterministic arithmetic. Multiply per-serving values by count, or multiply per-100-g values by confirmed grams divided by 100. Keep mass and volume distinct. Retain source, basis and whether the result is estimated. Return unknowns instead of guessing.
- Start with a small verified dataset. Candidate references include [USDA FoodData Central](https://fdc.nal.usda.gov/) and [ICMR-NIN IFCT](https://nin.res.in/ebooks/IFCT2017_16122024.pdf). Check suitability for cooked dishes. SQLite is sufficient for a local demo. Supabase Postgres is an option for shared data. Proposed entities include foods, servings, nutrients, products, additives, preferences and confirmed scans.
- Optional language layer. Use Sarvam 105B for a Tamil or English explanation grounded in computed facts. Saaras can transcribe a question and Bulbul can read the response. Example question about three idlis: “இதுல எவ்வளவு புரோட்டீன் இருக்கு?” Keep voice off the critical path for the first card.

## Decisions still open

- Which device is available for the demo? Android Kotlin, Compose and CameraX with a translucent activity and a Quick Settings tile were suggested. Test unlock and launch behaviour on the actual device. On iPhone consider a Shortcut or supported Action Button. [Apple's locked camera extension](https://developer.apple.com/videos/play/wwdc2024/10204/) restricts network access. Plan an unlock and app handoff for cloud inference. Do not promise universal power-button remapping.
- Which foods, languages and advanced features are essential? Suggested first demo covers one verified packaged item, two bread slices, count correction and a short explanation. Expand after testing. A custom model, vector database and agent framework are unnecessary for this scope.
- [Official FAQ](https://www.sarvam.ai/year-end-hackathon/faq) lists at least one Sarvam product, 1,000 credits and a deadline of 00:00 IST on 30 December 2026. Plan to finish by 29 December. Verify registration, platform access and Discord submission instructions. The leaderboard update is separate from final submission.

## Proposed specification sequence

1. docs/requirements.md — audience, journeys, MVP, exclusions, numbered testable requirements, Given/When/Then acceptance examples, proposed success metrics and unresolved choices.
2. docs/design.md — architecture, APIs, storage, model contracts, privacy, failure paths and data provenance.
3. docs/ux.md — triggers, permissions, scanning, loading, uncertain matches, edits, errors, accessibility and dismissal.
4. docs/tasks.md — milestones, dependencies, tests and demo checklist. Add repository-specific guidance to AGENTS.md only if useful, respecting any existing instructions.

First technical experiment: try 30 varied real photos of packaged items, labels, bread, eggs, bananas, idlis and harder cases such as overlapping food or rice. Record food accuracy, exact count on countable items, label extraction errors, lookup coverage and end-to-end latency. Prior targets of 90% recognition, under one second to camera, under five seconds p95 to results and under 100 ms for edits are provisional goals. No benchmarks have been run.
