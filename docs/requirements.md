# Uttachathu · Product requirements

Multilingual draft v0.4 · 25 December 2026 · Sarvam AI Year-End Hackathon

**User need** — A shopper should be able to understand what a supermarket product contains without having to read English, pronounce unfamiliar ingredients or speak to a phone in public.

**Demo story** — A shopper opens the scanner with a shortcut, captures an English label and sees the ingredients and nutrition in their preferred language. They can see how much sugar the whole bottle contains and choose to hear the result in a supported language.

## Agreed direction

1. **Read.** English is the first input language. Target all 22 scheduled Indian languages for display, with English available as the original. Start verification in Tamil. Show the information printed on the pack in the shopper’s language. The first result must work silently.
2. **Listen.** Offer read-aloud on request wherever supported. An initial read-aloud and a spoken conversation are separate capabilities. The earlier request to ask ingredient questions in Tamil remains a follow-up.
3. **Interpret.** Help shoppers understand quantities such as sugar and carbohydrates. Make clear which facts came from the label and which observations Uttachathu added.

The agreed focus is multilingual label interpretation with practical purchasing help. Personalized nutrition remains a future direction. See the [language and data plan](data-plan.md) for targets, test references and verification limits.

## Proposed hackathon scope

**First complete experience.** Open directly to the camera, scan an English ingredients list and nutrition table on a real Indian product, read both in Tamil, inspect the original wording and dismiss. If the panels are on opposite sides, show the first result immediately and offer a second capture of the same pack. Make Tamil read-aloud the next deliverable.

**Coverage.** The goal is access to all readable package information. Prioritize ingredients, additives, allergen statements, serving size, pack quantity and every visible nutrition row. Put additional readable text such as storage, preparation, dates, warnings and manufacturer details behind “மேலும்” (More). Keep printed names, identifiers and dates available verbatim. Mark unscanned areas and ambiguous dates. Never imply a complete package scan from one panel.

**Visual direction.** Keep the [basic still’s](../context/designs/basic.png) compact translucent panel, [capture transition](../context/designs/basic.mp4), [advanced still’s](../context/designs/advanced.png) readable figures and [storyboard’s](../context/designs/flow.jpg) in-place detail. Lead with localized facts and a “கேட்க” (Listen) control where the [advanced demo](../context/designs/advanced.mp4) shows a score. Preserve the surrounding context when supported. The simulated lock screen and timings are design references only.

## Proposed testable requirements

| ID | Behavior |
| --- | --- |
| R1 | After setup, the selected shortcut opens a compact camera directly. Honor system unlock and permissions. Close returns to the prior context and stops capture and playback. |
| R2 | Show capture guidance, progress, errors, retry and results in the selected language. Keep legible text and controls at enlarged text sizes. No microphone permission or spoken question is needed to read the result. |
| R3 | Preserve ingredient order, codes, qualifying words and allergen statements. Make original English available beside the translation on demand. Explain unfamiliar terms in the selected language using reviewed references and label these explanations separately. |
| R4 | Preserve decimals, units, column headers and serving bases for each nutrient. Distinguish total sugars from added sugars. Calculate portion totals only with compatible units and a confirmed quantity. Identify calculated values. |
| R5 | Show readable sections immediately. Mark obscured values as unreadable and request a closer shot in the selected language. Preserve confirmed sections when adding a panel. Ask about conflicts before merging. Starting another product clears all previous facts and audio. |
| R6 | On request, read the selected section aloud in its displayed language where supported with quantities, units, serving basis and qualifiers intact. Offer stop and replay. If speech fails, keep the card usable. |
| R7 | For a spoken follow-up, listen only on request. Answer in a supported selected language from the current scan and reviewed references. Let the shopper tap a term and ask “இதை எதுக்குச் சேர்க்கிறாங்க?” without pronouncing it. Clarify ambiguous references. |
| R8 | Show interpretation separately. State the quantity and basis. Use “high” only with a reviewed rule that applies to that product category, nutrient and unit. Without such a rule, give the quantity and comparison only. No overall health verdict or personal dietary advice. |
| R9 | Disclose cloud processing before upload. Discard app-held raw images and audio after processing by default. Verify provider retention before making broader privacy claims. |
| R10 | Suggest a supported phone language, allow a manual choice in native script and remember it. Switching languages uses the same scan and quantities. Stop old audio and discard stale responses. In text-only languages keep all reading functions and omit unavailable voice controls. |
| R11 | Build the shared scanner in Flutter and deliver Android first. Use native integration for OS-specific behavior. The scanner must still open directly if the preferred gesture is unavailable. |
| R12 | Configure label reading, translation, explanation, transcription and speech independently on the server. Replacing a supported provider requires no mobile release or changes to nutrition logic. Reject incompatible configuration before sending user data. |
| R13 | Before sending a cropped photo, identify the destination and retention terms and let the shopper cancel. Recheck this choice when the destination or terms change. Never switch providers silently after a failure. |

## Acceptance examples for review

| ID | Given | When | Then |
| --- | --- | --- | --- |
| A1 · R1–R3 | A shopper has declined microphone access | They scan “Ingredients: milk, sugar” | Show “உட்பொருட்கள்” and “பால், சர்க்கரை” in order. No sound or microphone prompt. |
| A2 · R4, R6 | A test drink lists 6 g total sugars per 100 ml and a 250 ml bottle | The shopper selects the bottle and taps Listen | Display and speak 15 g total sugars for the bottle. Preserve the printed basis. Added sugars remain unknown if unlisted. |
| A3 · R3, R5 | The pack says “May contain peanuts” | The label is read or spoken | Preserve possibility in Tamil, “வேர்க்கடலை இருக்கலாம்”. If glare hides the qualifier, request a retake. Never assert presence or absence from that fragment. |
| A4 · R4, R5 | A second panel has “1.5 g” with an obscured column heading | It is added to the current scan | Keep the first result. Request the heading. Withhold derived totals until the basis is known. |
| A5 · R5, R7 | Two ingredients are visible and none selected | The shopper asks “இது என்ன?” | Ask which term they mean in Tamil. Accept a tap without rescanning. |
| A6 · R8 | The drink in A2 has no approved comparison rule | The shopper opens the explanation | Explain the 6 g to 15 g calculation. Omit “high sugar” and “unhealthy”. |
| A7 · R2, R10 | The drink in A2 is displayed in Tamil | Switch to Hindi and then Urdu | Keep 15 g per bottle, preserve the source and avoid recapture. Verify right-to-left layout in Urdu and hide unavailable speech. |
| A8 · R1, R11 | The Nord has no suitable side-button mapping | Launch via Quick Settings after setup | Open the compact camera without a dashboard. Dismiss back to the prior context. |
| A9 · R4, R12 | The A2 test drink also lists INS 330 and both explanation adapters support the selected language | Request the ingredient explanation, switch only the explanation route, then repeat the scan and explanation | Keep the same mobile build, OCR, translation, speech, sugar values and source. Only the new explanation service receives the second question. |
| A10 · R9, R13 | Cloud photo processing is declined or the notice is outdated | Attempt capture | No image reaches a server. Offer the current notice or close. |

## Proposed validation

- Give five Tamil readers a real pack. With audio off, aim for four to find an ingredient and correctly identify the sugar quantity and its basis within 30 seconds without coaching.
- Compare 30 photos against hand-checked labels, including glare, curved packs, obscured decimals and multiple columns. Separate correct reads, wrong answers and retake requests. Any invented ingredient, altered allergen qualifier or wrong unit in an accepted result blocks release of that flow.
- On the demo phone, target under one second from shortcut activation after unlock to usable camera and under five seconds from capture to first useful Tamil result at the 95th percentile. Time audio separately. No benchmarks yet.

## Delivery priorities

- **Device.** Flutter, Android first on the physical OnePlus Nord, with Kotlin for [device-specific integration](specification-guide.md#device-decision). The iPhone 15 is a later target.
- **Test pack.** Start with the [manufacturer examples](data-plan.md#starting-test-set), then verify actual packs against what is printed. The shake in the prototypes is illustrative.
- **Release scope.** First deliver R1–R5, R9–R13 and R8 portion arithmetic. Then add R6 where supported. Spoken follow-up (R7) and extra label sections follow once the first scan works. Omit threshold-based ratings for this demo.
- **Deferred proposals.** Barcode lookup, loose food and editable portions, product ranking, numerical health scores and history. The [original handoff](../context/HANDOFF.md) preserves those journeys.
- **Integration.** The [hackathon rules](https://www.sarvam.ai/year-end-hackathon/faq) require a Sarvam product. Start with Sarvam for all model calls, including the OCR trial. See the [architecture](design.md) and [provider contracts](contracts/providers.md). Test actual labels and speech before claiming coverage.
