# Uttachathu · Architecture

25 December 2026 · Design for implementation · No live measurements

**Decided** — Flutter and Dart, Android first, native integration where necessary. All external model calls must be replaceable independently. Use Sarvam for the hackathon. **Proposed engineering choices** — a single FastAPI service, short-lived in-memory sessions and a Sarvam Vision trial. Verify the physical shortcut and cloud performance before promising either.

## System boundaries

| Component | Owns | Must stay outside |
| --- | --- | --- |
| Flutter mobile app | Camera, crop and metadata removal, localized controls, original preview, scan state, audio playback | Model SDKs, secrets, provider job states, nutrition inference |
| Android host | Translucent activity, Quick Settings launch and return, integration with available system gestures | Business logic and vendor integrations |
| FastAPI service | HTTP validation, consent checks, timeouts, sessions, routing, usage and cancellation | Product facts embedded for a particular brand |
| Nutrition logic | Validate print evidence, match rows and columns, calculate portions, retrieve reviewed references | Network calls, generated quantities, provider types |
| Backend adapters | Map [capabilities](contracts/providers.md) to vendor requests, results and failures | UI state, approval of facts, calculation of amounts |

Use the official [Flutter camera plugin](https://pub.dev/packages/camera) with audio disabled for stills. Release the camera on background or close and reacquire on return if still scanning. Use [platform channels](https://docs.flutter.dev/platform-integration/platform-channels) only for host behavior the plugin cannot expose. Try [transparent activity mode](https://api.flutter.dev/javadoc/io/flutter/embedding/android/FlutterActivity.CachedEngineIntentBuilder.html) on the Nord. If preview rendering or launch time suffers, keep the compact panel on an opaque backdrop. Record this as a visual compromise. Do not request system-wide overlay or assistant privileges. See [device checks](specification-guide.md#device-decision).

## One scan

1. Flutter requests the available languages and current processing notice. Show camera permission and cloud choices separately. Capture a still on explicit action. Crop and re-encode it locally without location or camera metadata. Keep the preview stream local.
2. Submit the approved crop using the [mobile API](contracts/scans.md). The service checks policy, file size, actual format, dimensions and limits before routing. Pin the configured routes for that session.
3. The OCR adapter submits one image, polls within a deadline and converts provider output to blocks and table cells. Discard app-controlled image buffers after submission. Provider job IDs and download links stay inside the adapter.
4. Validate each field against its source. Keep readable ingredients if the table fails. Never infer an absent decimal or a heading. Require confirmation on conflicting captures. Keep derived numbers separate from printed fields.
5. Translate only the selected language’s text. Use localized templates for nutrition facts and allergen qualifiers. Show validated content while other sections are pending. Neither explanation nor audio delays the first card.
6. On request, send only the selected term, supporting facts and reviewed references to the explanation service. Speech reads the same localized content. A language change reuses the fact record. A new product invalidates old work.
7. Close stops camera and sound immediately, cancels pending backend work where possible and drops transient scan data. An upstream job already accepted may finish and remain subject to its own retention policy.

## OCR trial

The documented [Sarvam Vision](https://docs.sarvam.ai/api/api-guides-tutorials/models/sarvam-vision) path is a hosted document service. The [SDK](https://docs.sarvam.ai/api/getting-started/sdks) supports Parse and Extract with job submission, status and results. This architecture assumes no on-device Sarvam OCR library.

- Start with Parse for the original wording, layout and column context. Use approved English JPEG crops from three packs. Include a flat panel, a curved label, a glare case and a table with both per-serving and per-100 values. Record manual transcriptions before inference.
- Measure image size, upload, queue and processing, result retrieval, validation, translation, first readable card, billable usage, retries and missing fields per attempt. Separate the first run from repeat scans. The [data plan](data-plan.md) defines the larger 30-photo check. Do not estimate p95 performance from a single successful demo.
- If Parse loses structure, benchmark Extract separately on the same approved crops and compare field evidence against the manual readings. [Parse and Extract expose different results](https://docs.sarvam.ai/doc-ai/resources/troubleshooting). Do not run both automatically. Reject any adapter unable to preserve required evidence.
- The target is a useful Tamil result in under five seconds at p95. If slow, show actual progress and report the miss. If fields are unreliable, offer a tighter crop or reduce scope to verified sections. Reconsider local OCR only as an explicit product change. It would require an on-device client path and a new privacy review.

## Privacy, cost and operation

- Use HTTPS, server-only keys and a private or access-controlled demo backend. Do not embed provider keys or a shared privileged backend token in the app. Keep the app’s session token in memory and out of URLs and logs.
- The first disclosure must cover the image destination, purpose, retention, and subsequent text/audio processing. [Sarvam Document AI](https://docs.sarvam.ai/doc-ai/resources/data-retention) currently documents **45 days** for uploads and results by default. Confirm account terms before the first live test. Do not extend that statement to speech or chat. Verify those policies before enabling each route.
- One service process for the demo. Keep structured facts and localized text in RAM for at most 10 minutes per scan or until deletion. No disk history, persistent media, raw model logs or database required. Keep reviewed reference data versioned separately. A restart expires scans. Multiple workers would require shared session state.
- Proposed initial limits are one OCR submission per panel, up to three panels per session, one active scan per client and two concurrent OCR jobs per service. Use a bounded queue, reject overload with a retry delay and cap total spend in backend configuration. Confirm actual account limits and costs before enabling live routes. Logs contain opaque correlation ID, capability, routing revision, timing, status and usage only.
- Treat words on packaging and generated content as untrusted data. No actions, external lookups or tool execution from label text. Use source-linked fields for numbers, ingredients and qualifiers. Discard unsafe or unsupported explanations. No health verdict.
- See [acceptance checks](acceptance.md) and [implementation order](tasks.md).
