# Uttachathu

[See the product page](https://sainath26.github.io/uttachattu/)

Ask a food packet a question in your own language, and see the proof on the label.

Uttachathu scans an English label and shows the ingredients and nutrition in English, Tamil, Telugu, Hindi or Kannada. You can then ask about it by voice or text, such as "My father has diabetes. Can he drink this?". The answer gives the relevant label facts for the whole pack, points to the printed words behind each one, and can be read aloud.

It never says a food is safe or unsafe. If the label doesn't answer the question, it says so.

## What it shows

- **Ingredients, allergens and nutrition**, with the sugar worked out for the whole pack.
- **Best before date**, and how long is left from today. It also works from "best before 6 months from packing" and a packing date. If a date has no heading, the app says how it was read and asks you to check the pack.
- **Vegetarian or non-vegetarian mark**, when the printed mark or wording is seen. It is never guessed from the ingredients.
- **Who made or packed it**, exactly as printed.
- **What WHO says** about additives, sugar, salt and fats, in three groups.
- **Other label details**, for packs without an ingredients list, such as a rice bag.

Each part can be read aloud. One pack can have up to six photos, and a scan is deleted after ten minutes. A short guide explains the first scan.

### The WHO groups

WHO does not grade ingredients. A, B and C are our own groups, based on what WHO publishes, and the app says so on screen.

| Group | Meaning | Example |
| --- | --- | --- |
| A | The joint FAO/WHO expert committee on food additives saw no need for a daily limit | Citric acid (INS 330) |
| B | The committee set a daily limit, which the app shows | Sunset yellow FCF (INS 110) |
| C | WHO advises limiting it | Sugar, salt, palm oil, hydrogenated fat |

A group is not a verdict on the food, because the amount matters. Ingredients we have no WHO information for get no group. The data covers 57 additives and is listed in [SOURCES.md](backend/reference/SOURCES.md).

## How it works

The Android app uses Flutter and talks only to a FastAPI backend.

| Step | Done by |
| --- | --- |
| Read the photo | Sarvam Document AI |
| Translate ingredients and allergen statements | Sarvam Translate |
| Turn a spoken question into text | Sarvam Saaras |
| Work out what is being asked | Sarvam 105B, choosing only from fixed options |
| Find the facts, work out dates and totals, and write the answer | Our code, with fixed sentence templates |
| Find the vegetarian mark | Our code checks its shape and colour in the photo, helped by Document AI's description |
| Group ingredients by WHO information | A small reference file read from WHO's own pages |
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

## Where it stands

We have used the app on an Android phone with real packs, and fixed problems found that way. The newest parts (dates, the vegetarian mark, the maker and the WHO groups) have been checked mostly with generated labels, so they need more real packs. Faint stamps, glare and tilted marks can still be missed. Always check the pack itself, especially for allergies and dates.

The Tamil, Telugu, Hindi and Kannada wording is a draft that fluent speakers still need to check.

Questions, voice and read-aloud are off by default in live mode. Turn them on with the settings in [.env.example](.env.example) after confirming the processing terms and your Sarvam data retention period.
