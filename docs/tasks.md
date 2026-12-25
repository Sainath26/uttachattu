# Implementation order · Android demo

Read the [architecture](design.md) and [PRD](requirements.md) first. Record changed paths, verification and device evidence as each task advances. Use labeled fixtures when a live dependency is unavailable.

## Implementation status

| Task | Status and evidence |
| --- | --- |
| T01 | Flutter 3.50.4 with Dart 3.14.4, OpenJDK 21, Android SDK 36, NDK 28.2.13676358, CMake 3.22.1 and a project Python 3.12 environment installed. Dependencies locked. The APK was built in an ASCII staging directory and copied back to the workspace. |
| T02 | Typed capability interfaces and independently configurable OCR, translation and speech in `backend/app`. Explanation swap passes using two test implementations. The default explanation uses reviewed reference text. |
| T03 | Sarvam Vision adapter and opt-in trial implemented. One synthetic 91 KB image returned four blocks and one table in 1.75 seconds. All expected nutrients and the allergen qualifier matched. Physical packaging trial pending. |
| T04 | Decimal portions, label evidence, conflict handling and a sourced INS 330 explanation implemented. Backend checks pass for the 250 ml reference, unit mismatch, printed zero and missing headings. |
| T05 | FastAPI sessions, consent, revision checks, translation adapter and fixture mode implemented. Synthetic live API scan reached a Tamil result and calculated 15 g total sugars per bottle in 4.42 seconds. This is one backend run. |
| T06 | Flutter capture, crop review, results and Quick Settings tile implemented. Analyzer clean, two Dart tests passed and the debug APK passed signature verification. ADB reported no attached devices. Physical checks remain open. |
| T07 | Pending first integrated live scan on the Nord. ADB reported no attached devices. |
| T08 | English, Tamil and Telugu UI included. Additional locales and native speaker review pending. |
| T09 | Bulbul adapter and client playback implemented behind opt-in configuration. A live call returned valid MP3 audio for a synthetic Tamil label statement. Listening review on the phone and spoken follow-up remain open. |
| T10 | Local README and checks documented. Real pack, performance and physical device release checks remain open. |

## Setup snapshot

On 25 December 2026 the local Flutter version file reported 3.3.9 and its Dart SDK 2.18.5. The [camera package version table](https://pub.dev/packages/camera/versions) lists 0.12.2 with a minimum Dart SDK of 3.12. The [camera plugin](https://pub.dev/packages/camera) lists Android API 24 or newer. The Python launcher found no installed interpreters. Java 23 was present. ADB and the Sarvam key were not detected in the current environment. Recheck before installing anything.

Use a compatible stable Flutter SDK with Dart 3.12 or newer in an isolated location, Android SDK with a compatible JDK and Python 3.12 for the proposed FastAPI service. Do not upgrade the user's shared SDK in place. Pin resolved versions in the project and record the actual toolchain and lockfiles. Keep secrets out of the repo. No live service is required for unit tests.

## Work queue

| ID | Depends on | Scope and completion |
| --- | --- | --- |
| T01 | None | Verify toolchains. Set up mobile/ and backend/ with minimal build and test runners. Document exact versions and local run commands. Run the baseline checks below. |
| T02 | T01 | Define the [scan records](contracts/scans.md), [five provider interfaces](contracts/providers.md) and test adapters in backend/app. Implement configuration validation and test two explanation routes. Pass C08 without keys. |
| T03 | T02 | Implement only the Sarvam OCR adapter and opt-in [trial](design.md#ocr-trial). Verify current account access, disclosure and spend limit before live calls. Record Parse fidelity and timings. Run C03 and C09 adapter cases. If credentials are unavailable, keep the live trial pending. |
| T04 | T02 | Implement evidence normalization, portion arithmetic and source-backed explanations in backend/app/domain. No SDK imports. Pass C03, C04 and C10 using the [data plan](data-plan.md). |
| T05 | T02, T04 | Implement session API, privacy controls and Sarvam translation. Check the [wire contract](contracts/scans.md) with simulated delays and errors. Pass C07 and C09. Connect T03 when available. |
| T06 | T01 | Implement the [compact camera flow](ux.md) in mobile/lib and Android host integration in mobile/android. Include crop, metadata removal, permission denial, cancellation and the Quick Settings fallback. Run C01 and C02. |
| T07 | T05, T06 | Complete the first English-to-Tamil scan. Compare against source on the physical Nord using live T03. Record timings and the first complete scan before polishing. No hardcoded brand results. |
| T08 | T07 | Expand localized controls and Sarvam translations through the [language table](data-plan.md#language-coverage). Integrate the Sarvam explanation route. Verify C02, C03, C08 and C10 and list tested languages separately. |
| T09 | T07 | Add Bulbul playback and disabled-by-default optional questions. Enable Saaras only after text and listening work and the audio processing terms are verified. Pass C05 and applicable C06 cases. |
| T10 | T08, T09 core | Run the [release checks](acceptance.md), capture actual scope and limitations, prepare setup README and demo. Do not publish or submit without user authorization. |

## Baseline verification from the relevant directory

- Environment — `flutter --version`, `flutter doctor -v`, `flutter devices`, `adb devices`, `py -0p`. Check credential availability without printing secrets.
- From mobile/ — `flutter pub get`, `flutter analyze`, `flutter test`, `flutter build apk --debug`. With a connected approved test phone, run `flutter run` and record the physical cases separately.
- From backend/ — use a project-local Python environment with locked dependencies. Run `.\.venv\Scripts\python.exe -m pytest -q -m "not live"`. Register the live marker and isolate credentials. Run `.\.venv\Scripts\python.exe -m pytest -q -m live` only on consented samples within budget.
- For replacement checks, run the same API and domain suite twice with different registered test explanation adapters. Require identical nutrition output and unchanged routing for all other capabilities.

Use the status table for verification completed so far.
