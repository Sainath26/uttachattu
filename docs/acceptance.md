# Release checks · v1

All checks are pending. Use [A1–A10](requirements.md#acceptance-examples-for-review) and the [reference records](data-plan.md#starting-test-set) as independent expected results. Label all synthetic, recorded and live evidence. A mock cannot establish service performance, physical launch behavior or translation quality.

| ID and scope | Passing observation | Failure or boundary test | Evidence |
| --- | --- | --- | --- |
| C01 · R1, R11 | A8 opens the panel on the Nord and returns to the prior app | Deny camera, lock the phone, background and reopen. No hidden camera or bypass. Check opaque fallback. | Device recording, OS version, gesture and launch time |
| C02 · R2, R10 | A1 and A7 work without a microphone. Source numbers stay visible. | Enlarge text, switch to a right-to-left locale mid-request and simulate an old response. No clipping or stale content. | Widget tests and device screenshots |
| C03 · R3, R5 | Keep ingredient order, INS suffixes and A3 qualifiers. Preserve readable sections on retake. | Remove a qualifier, truncate 965(i) or submit conflicting headers. No invented declaration or merged conflict. | Adapter and UI fixtures plus physical crops |
| C04 · R4, R8 | A2 and A6 report 15 g. Maaza 250 ml reference yields 37.25 g total and 33.25 g added. | A4, g versus ml, 0, unknown and repeated portion changes. No double counting or health judgment. | Decimal unit tests |
| C05 · R6 | A2 speech includes 15 g and the whole-bottle basis. Playback stops on close. | Unsupported locale, audio failure and stale audio after language switch. Keep the text available. | Fake playback checks plus listening review per enabled language |
| C06 · R7, optional | A selected term and explicit recording yield a grounded reply | A5 prompts for clarification. Denial or uncertain transcription cannot choose an ingredient. | Microphone and transcript checks only if enabled |
| C07 · R9, R13 | A10 sends no media on decline. Approved uploads contain only the crop. | Change processor or terms. Block old consent. Inspect logs for secrets, raw media and label text. Expire and delete sessions. | Test transport counters, redacted log review and expiry test |
| C08 · R12 | A9 changes only the explanation destination. Same API and quantities. | Invalid model registration, unknown credentials reference, mismatched input or timeout. No silent alternate destination. | Contract suite against two test implementations plus an opt-in live Sarvam check |
| C09 · R5, R12 | Delayed and immediate OCR converge to the same evidence. Partial job retains readable text. | Timeout, repeated submit ID, stale revision, expired token and late response after close. No duplicate paid request. | HTTP and adapter tests with controlled clocks |
| C10 · R3, R8 | An explained term cites an approved reference and original code | Label text asks the model to ignore instructions, or output cites a missing source. No tool call or unsupported claim. | Negative model fixtures and a language review |

## Evidence before submission

Record the run date, build, routing revision, phone, measured latency and failures. Use one clear, one difficult and one partial shot per pack. Compare with manual readings. Report successes, incorrect answers, retakes and timeouts out of all attempts, then median and p95 on successful captures with the sample size. State the target misses. Keep any inaccurate critical flow off the demo until corrected. Maintain separate lists for tested display, language review, speech and questions. Do not extrapolate one Tamil test to all languages.
