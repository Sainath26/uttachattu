# Mobile API · v1

All paths below start with /v1. Flutter speaks only this API. The service translates [adapter](providers.md) outputs into these records. This is a design contract for the coding agent.

## Requests

| Method and path | Request and response |
| --- | --- |
| GET /capabilities | Returns enabled text, read-aloud and question locale lists, notice revision, localized notices by data type, allowed media types, limits and feature flags. Include processor names for disclosure. Exclude vendor model IDs, credentials and endpoints. |
| POST /scans | After consent, multipart JPEG crop up to 5 MiB and 12 megapixels, locale, notice revision and random client request ID. Return 202 with opaque scan ID, separate random access token, revision, expiry and suggested polling delay. |
| GET /scans/{id} | Return current snapshot with revision and progress. Respect suggested delay and back off while waiting. Never show a result from an old scan or an older revision. |
| POST /scans/{id}/panels | Same upload limits, current revision and new request ID. Append a panel for the same product. Keep prior facts until conflicts are resolved. Return 202. |
| PATCH /scans/{id} | Current revision, request ID and one of locale, selected quantity with unit, or selected evidence ID for a conflict. Return 200 with recalculation or 202 for pending translation. Do not resubmit the photo. |
| POST /scans/{id}/explanations | Fact ID or selected term, locale and revision. Return supported text and reference IDs, a prompt to clarify or unavailable. |
| POST /scans/{id}/speech | Section ID, revision and locale. Return audio/mpeg for that exact section or a typed error. Never accept arbitrary text for synthesis. |
| POST /scans/{id}/questions | Optional later feature. Up to 15 seconds of mono PCM WAV, locale, revision and optional selected term. Return transcript and the explanation response. Require a separate audio notice and microphone action. |
| DELETE /scans/{id} | Cancel work and discard session contents. Idempotent 204 for an authorized deletion. Ignore late responses. |

Require the scan token as a bearer credential for scan-specific requests. Scope it to one scan. Check the processing notice revision on every transfer. A changed notice requires a new explicit choice. Use private demo access in addition to scan tokens. Responses containing user data must not be cached by proxies.

Use a unique request ID for all operations that incur spend or mutate a scan. Replaying a matching ID within the session returns the existing operation or an expired-result error if transient media has been discarded. Reusing it with different input returns 409. Scope creation retries to the authenticated client. Keep only a memory-resident deduplication record during the session. Reject stale writes with 409 and refresh. Serialize panel updates. On a language switch cancel old playback and ignore superseded translation results.

## Snapshot

| Field | Meaning |
| --- | --- |
| scanId, revision, expiresAt | Opaque identity, monotonically increasing revision, UTC expiry time |
| state, pendingSections | reading, translating, partial, ready or failed. Partial can have pending work. Poll only while work remains. |
| locale, panels | Requested language tag and ordered source panel IDs with readable sections and retake reasons |
| facts | Immutable printed facts, each with stable ID, type, original English fragment, panel and source block or cell IDs, optional crop coordinates and status |
| ingredients, declarations | Ordered fact references, exact additive IDs and qualifier from contains, mayContain or unknown. Never infer absence. |
| nutrients | Fact reference, nutrient ID, decimal string, unit, basis quantity and unit or stated serving, plus source header references. Percentages occupy a separate field. |
| derived | Separate calculated results with operation, input fact IDs, selected quantity and unit, output decimal and unit |
| localizedSections | Ordered display sections with locale, source IDs, text, printed or calculated or explanation origin, original wording and playback availability |
| issues | Section, public error code, retry action and optional delay. Localize messages in the client. |

**Status examples**

- Readable. The English source has 6 g total sugars per 100 ml. Store decimal “6”, unit g, basis “100” ml and references to the value and header. A confirmed 250 ml yields a separate “15” g derived entry. Keep exact decimals through calculation. Show up to two fractional digits, rounded half up once at display, with a less-than indication for positive values below display precision.
- Partial. The value reads “1.5 g” but the heading is missing. Keep the raw fragment, flag the basis unreadable and omit the derived entry. Keep the readable ingredients. Missing, unreadable and conflicting values are distinct from a printed zero.
- Invalid. A proposed total uses a mass quantity against a volume basis. Return 422 incompatible_unit and leave the previous selection intact. A provider response missing required evidence cannot become a confirmed value.

## Time and error handling

Initial budgets are proposals. At five seconds show a continued progress message. End OCR after 20 seconds and translation after 10 seconds per requested section. End optional speech or explanation calls after 10 seconds. Bound the entire scan attempt to 30 seconds. Do not repeat paid submissions automatically after timeout. Keep completed sections and offer retry or a new crop.

Use 400 for invalid input, 401 or 403 for missing access, 409 for revision or consent changes, 410 for expired sessions, 413 for excessive size, 415 for unsupported media, 422 for incompatible quantity or locale, 429 for a limit and 503 for temporary unavailability. Use a stable error code, affected section, retry guidance and correlation ID. A failed background job reports issues in the snapshot. Never expose a vendor error body.
