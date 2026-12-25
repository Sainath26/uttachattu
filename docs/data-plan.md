# Uttachathu · Language and data plan

25 December 2026 · Flutter Android demo plan for the [multilingual PRD](requirements.md)

The current pack supplies the product facts. No training dataset, product catalogue, account or scan history is required to answer the first question. Keep three things separate — what the label says, what arithmetic establishes and what a reference explains.

## Language coverage

These are provider capabilities, with no app results verified yet. Use the [Sarvam Translate language list](https://docs.sarvam.ai/api/api-guides-tutorials/models/sarvam-translate) and [Bulbul voice list](https://docs.sarvam.ai/api/api-guides-tutorials/models/bulbul).

| Target | Languages and Sarvam codes |
| --- | --- |
| Text and read-aloud | Tamil ta-IN, Hindi hi-IN, Bengali bn-IN, Gujarati gu-IN, Kannada kn-IN, Malayalam ml-IN, Marathi mr-IN, Odia od-IN, Punjabi pa-IN, Telugu te-IN |
| Text | Assamese as-IN, Bodo brx-IN, Dogri doi-IN, Kashmiri ks-IN, Konkani kok-IN, Maithili mai-IN, Manipuri mni-IN, Nepali ne-IN, Sanskrit sa-IN, Santali sat-IN, Sindhi sd-IN, Urdu ur-IN |
| Source and optional read-aloud | English en-IN |

Localize fixed controls, errors, unit names and headings once. Translate new label text only for the selected language. Split long input at ingredient or sentence boundaries below the provider’s 2,000-character limit. Keep the original text on tap. Avoid sending the whole label 22 times. Cache translations only for the active scan and language. Store the language preference separately.

Verify each language independently for native-script display, line wrapping, direction, preserved numbers and qualifiers. Exercise right-to-left scripts and mixed English codes. Mark unreviewed translations as previews. Do not silently read a different language. Track speech separately, including decimals and milligrams. [Saaras](https://docs.sarvam.ai/api/api-guides-tutorials/models/saaras) can be evaluated for optional questions later.

## From a photo to an answer

1. **Read the package.** Frame the English label locally. After disclosure and opt-in, send only a cropped still via the backend to [Sarvam Vision](https://docs.sarvam.ai/api/api-guides-tutorials/models/sarvam-vision). Start with Document AI Parse. Preserve text, table structure and available source regions. Show the original crop locally during the scan.
2. **Build a single record.** Keep the original text and location, panel, ingredient order, exact additive code, allergen qualifier, nutrient name, decimal amount, unit, denominator and pack size. Distinguish missing, illegible, conflicting and printed zero. Preserve percentage-of-daily-intake columns separately. Require a rescan or confirmation when the column or decimal is uncertain.
3. **Calculate.** Multiply a per-100 value by confirmed quantity divided by 100 in the same unit family. Use decimal arithmetic and round only the final display. Retain the printed number and mark calculated totals. Never count added sugars a second time on top of total sugars. Do not infer pack volume from a rounded serving count.
4. **Translate.** Send only necessary label text from the backend to the configured translator. Keep values, units, ingredient codes and qualifiers attached to their original fields. Render quantities from the record. If a critical translation fails validation, show the original with a localized warning. Stop short of guesses.
5. **Explain and speak.** Use the same record for the card and spoken answer. A small reference list can map exact additive codes to typical functions, with a source and review date. Example — [Codex INS 330](https://www.fao.org/gsfaonline/additives/details.html?id=173) identifies citric acid. A cropped “33…” remains unresolved. Give no rating or allergen clearance.

**Privacy and fallback.** Keep the live preview on device. Declining cloud OCR ends the upload path. Remove metadata and avoid logging images, label text or credentials. If recognition fails, offer a tighter crop. Do not upload elsewhere on error. No Google ML Kit dependency in the demo. [Document AI currently retains uploads and results for 45 days by default](https://docs.sarvam.ai/doc-ai/resources/data-retention). Any photo upload needs clear disclosure and a user choice.

## Starting test set

These manufacturer references were checked on 25 December 2026. They seed expected answers for controlled tests only. The production scan must read the actual package, even if a manufacturer changes the recipe. Physical photos and live inference are still outstanding.

| Reference | What to check |
| --- | --- |
| [Maaza Original, India](https://www.coca-cola.com/in/en/brands/maaza) | For the listed 14.9 g total and 13.3 g added sugars per 100 ml, a confirmed 250 ml yields 37.25 g total and 33.25 g added. A 200 ml portion yields 29.8 g and 26.6 g. Keep the percentage column separate. |
| [Amul Kool Protein Vanilla, 180 ml](https://shop.amul.com/en/product/amul-kool-protein-milkshake-or-vanilla-180-ml-or-pack-of-8) | Keep 10 g protein and 133 kcal per pack. Preserve the milk declaration and code 965(i). A no-added-sugar claim gives no numeric total sugar value. |
| [Amul 55% Dark Chocolate, 150 g](https://shop.amul.com/product/amul-55percent-dark-chocolate-150-g-or-pack-of-2) | Keep cocoa percentage distinct from pack mass and retain codes 322 and 476. Do not interpret the two-bar retail bundle as one portion. |
| Synthetic negative cases | Hide a heading, obscure a decimal, truncate “may contain”, or change ml to g. Expect partial results or a retake. A printed 0 must still display as 0. |

## Build order and evidence

1. **First end-to-end scan.** Run the [OCR trial](design.md#ocr-trial) before polishing UI. Capture an English panel on the physical Nord, show the Tamil result and original, then dismiss. Verify the shortcut and return behavior from another app. Use a Quick Settings tile if a hardware shortcut is unavailable.
2. **Portable facts.** Test the three references and negative cases. Switch languages without recapture or changed values. Check Tamil, Hindi and Urdu first to cover distinct scripts and direction. Expand through the full table above.
3. **Audio.** Read the selected section on request. Stop on language change or dismissal. Test all supported voices using the same sugar example. The silent flow must still work when speech fails.
4. **Demo evidence.** Target 30 physical photos across 10 packs with a clear shot, difficult angle and partial capture for each. Record wrong answers, correct answers, retakes, time to first readable result and service cost separately. Track script rendering, translation review and audio checks per language. Report the numbers actually tested.

Only consider barcode caching after the live label path works. A future catalogue match should never silently overwrite the label in hand.
