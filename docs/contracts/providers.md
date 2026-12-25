# Model capability contracts · v1

The server owns five independent routes. A route selects a registered adapter, model or operation, secret reference, timeout, supported locales, data destination, policy revision and usage limit. Only the adapter may depend on the provider SDK or response format. The [mobile contract](scans.md) is stable across providers.

| Capability | Input | Normalized output | First adapter |
| --- | --- | --- | --- |
| Label reading | Approved English crop, panel ID | Ordered English text blocks, tables with row and column indices and headers, source regions where available, unresolved regions and partial flag | [Sarvam Vision via Document AI Parse](https://docs.sarvam.ai/api/api-guides-tutorials/models/sarvam-vision) |
| Translation | Ordered untrusted text segments with stable IDs, source and target locales, protected tokens | One translation per input ID and target locale, protected tokens intact, failures explicit | [Sarvam Translate](https://docs.sarvam.ai/api/api-guides-tutorials/models/sarvam-translate) |
| Explanation | Selected ingredient or question, locale, validated fields, allowed fact IDs and reviewed excerpts | Short plain-language answer with supporting IDs, clarification request or unavailable | [Sarvam 105B via chat v2](https://docs.sarvam.ai/api/token-factory/chat-completions) |
| Speech synthesis | Exact authorized section text, locale and playback format | Valid audio in the agreed format and locale or unavailable | [Bulbul](https://docs.sarvam.ai/api/api-guides-tutorials/models/bulbul) |
| Transcription | Explicitly recorded short utterance and locale | Transcript, detected language if available, ambiguity flag | [Saaras](https://docs.sarvam.ai/api/api-guides-tutorials/models/saaras), later |

## Configuration and replacement

1. Build an allowlisted server registry keyed by capability and adapter name. Bind through one startup factory. Isolate credentials, provider URLs, model identifiers, limits, prompt formats, voice IDs and language aliases inside adapter configuration. The phone cannot supply them.
2. Validate all enabled routes at startup. Reject unknown registrations, missing credentials, mismatched modalities, incompatible output formats and unconfigured privacy terms. An intentionally disabled optional route is valid. Advertise only the intersection of enabled, tested locales, available UI translations and actual provider support. Maintain separate text, listening and question lists.
3. Pin a routing revision per scan. Restart the single demo process for a configuration change and let old sessions expire. If a new data recipient, data type or retention term is introduced, change the notice revision and obtain fresh consent before that transfer. Do not silently send a failed request to another vendor.
4. To change only explanations after the hackathon, implement or reuse a compatible adapter, for example for OpenAI. Give it an independent key and model settings. Test with synthetic records, check locale quality, retention, cost and latency, then change the explanation route and redeploy the service. Keep OCR, translation and both audio routes unchanged. Roll back by restoring the previous configuration. A new provider may need new adapter code. Existing compatible adapters can be selected by configuration.
5. Require the same contract tests for every adapter. Rerun A2, A3, A7, A9 and A10 from the [PRD](../requirements.md). A change in wording is allowed. A changed quantity, dropped qualifier, invented ingredient, unapproved transfer or broken mobile schema fails the swap.

## Failure and verification

- Keep vendor-specific job submission, polling and result fetching within the OCR adapter. Read only successful sections on partial completion. Never resubmit an ambiguous upload automatically. For safe status reads, honor Retry-After within the deadline. Bound retries to two after transient errors. A pending job is not an error.
- Map failures to invalid input, unreadable, unsupported language, throttled, timeout, unavailable, invalid output, policy changed or cancelled. Return safe codes and retry guidance. Keep raw provider errors off the phone and out of logs. Validate output shape, provenance and language before accepting it.
- Reject a translation if it changes protected values, reorders ingredient IDs, drops a qualifier or merges nutrition columns. Preserve source text and show a localized warning. Treat numeric strings as decimal data outside the translator. Render critical statements from reviewed templates.
- Explanation may refer only to supplied IDs. Require referenced facts to support the answer. Use templates for quantities, allergens and missing data. For a supported ingredient, constrain generated language to the reviewed explanation and omit unverified claims. Return unavailable if evidence is insufficient. No model edits the fact record.
- Use deterministic test adapters in automated checks. Include one synchronous reader and one delayed reader, malformed output, missing field, timeout, unsupported language and quota exhaustion. Assert the same normalized contract for valid cases. Test two explanation adapters with spies on the four other routes and on outgoing destinations. Keep live tests separate, opt-in and budgeted. Never present fixture results as live scans.
