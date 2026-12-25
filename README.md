# Uttachathu

Read the fine print on packaged food in your own language. Uttachathu scans an English label, shows the ingredients and nutrition in English, Tamil or Telugu, and calculates totals for the pack size. The original label stays available alongside the result.

The Android app uses Flutter. FastAPI sends approved label crops to Sarvam Vision and translates readable text with Sarvam Translate. Nutrition arithmetic runs in the backend using the printed units and serving basis.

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

Run `python -m pytest -q` from the backend environment and `flutter analyze` and `flutter test` from `mobile/`. The live OCR trial is opt-in.

```powershell
Set-Location backend
& .venv/Scripts/python.exe -m tools.ocr_trial --live
```

The first Sarvam trial used a generated label. Real-pack accuracy, physical-device shortcut behavior and end-to-end latency need device testing. See [implementation status](docs/tasks.md) and [architecture](docs/design.md).

Optional read-aloud uses Bulbul. Enable it with the speech settings in [.env.example](.env.example) after confirming the applicable processing terms.
