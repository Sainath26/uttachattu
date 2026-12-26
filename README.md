# Uttachathu

[See the product page](https://sainath26.github.io/uttachattu/)

Ask a food packet a question in your own language, and see the proof on the label.

Uttachathu scans an English label and shows the ingredients and nutrition in English, Tamil, Telugu, Hindi or Kannada. You can then ask about it by voice or text, such as "My father has diabetes. Can he drink this?". The answer gives the relevant label facts for the whole pack, points to the printed words behind each one, and can be read aloud.

It never says a food is safe or unsafe. If the label doesn't answer the question, it says so.

## How it works

The Android app uses Flutter and talks only to a FastAPI backend.

| Step | Done by |
| --- | --- |
| Read the photo | Sarvam Document AI |
| Translate ingredients and allergen statements | Sarvam Translate |
| Turn a spoken question into text | Sarvam Saaras |
| Work out what is being asked | Sarvam 105B, choosing only from fixed options |
| Find the facts, do the sums and write the answer | Our code, with fixed sentence templates |
| Explain an additive or ingredient | A small reference file with [cited sources](backend/reference/SOURCES.md) |
| Read the answer aloud | Sarvam Bulbul |

The language model never writes a number or a sentence that you see. Names in family profiles stay on the phone.

## Run locally

Use Python 3.12, Flutter 3.50.4, JDK 21 and Android SDK 36. On Windows, clone to an ASCII-only path for the Android build.

If you have the dedicated Windows toolchain installed, run `. .\scripts\Use-LocalToolchain.ps1` from the repository root to select it for your current terminal.

```powershell
Set-Location backend
py -3.12 -m venv .venv
& .venv/Scripts/python.exe -m pip install -r requirements.lock
& .venv/Scripts/python.exe -m uvicorn app.main:new_app --factory --host 127.0.0.1 --port 8000
```

In a second terminal, open the repository root and run the app on a connected Android phone or emulator.

```powershell
adb reverse tcp:8000 tcp:8000
Set-Location mobile
flutter pub get
flutter run
```

Tap **Open synthetic example** to try the flow without a Sarvam account. For a live scan, copy [.env.example](.env.example) to `.env` at the repository root, supply your Sarvam key and set a private demo access code. Restart the backend and enter the demo code in the app. The app displays the processing notice before upload.

## Checks

Run `python -m pytest -q -m "not live"` from the backend environment and `flutter analyze` and `flutter test` from `mobile/`. After changing a file in `backend/reference/`, run `python -m tools.build_reference`.

Live checks are opt-in because they use paid Sarvam calls. They use generated labels and generated speech.

```powershell
Set-Location backend
$env:UTTACHATHU_LIVE_TEST = '1'
& .venv/Scripts/python.exe -m pytest -q -s -m live
```

The app has not been tested on a phone, with real packets or with real voices yet. The Tamil, Telugu, Hindi and Kannada wording is a draft that fluent speakers still need to check.

Questions, voice and read-aloud are off by default in live mode. Turn them on with the settings in [.env.example](.env.example) after confirming the processing terms and your Sarvam data retention period.
