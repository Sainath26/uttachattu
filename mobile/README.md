# Uttachathu Android app

The [project README](../README.md) has the backend setup and Android launch commands.

The Flutter app opens directly to the scanner. On Android, use the Quick Settings editor to add the **Scan food label** tile. The launcher icon opens the same scanner.

## Where things are

| File | What it holds |
| --- | --- |
| `lib/main.dart` | Scanner, results, WHO groups, first-scan guide and agreement screen |
| `lib/ask.dart` | Questions, voice, answers and the proof on the photo |
| `lib/profiles.dart` | Family profiles, kept on the phone |
| `lib/portion.dart` | "How much will you eat?", worked out on the phone from the pack totals |
| `lib/reminders.dart` | Best before reminders, kept on the phone and shown by Android |
| `lib/share.dart` | The summary picture and Android's share screen |
| `lib/blur.dart` | Warns about a blurred photo before it is sent |
| `lib/voice.dart` | Plays audio, one part or everything in turn |
| `lib/look.dart` | Colours, fonts and shared parts, matching the [product page](https://sainath26.github.io/uttachattu/) |
| `lib/haptics.dart` | Every vibration, one name for each moment. None depends on what is in the food |
| `lib/copy.dart` | All wording in the five languages. A test fails if a phrase is missing in one |
| `lib/api.dart` | Calls to the backend |
| `fonts/` | The Anek fonts, under the [SIL Open Font License](fonts/OFL.txt) |

Colours never rate a food. Green and yellow are only the brand, and pale amber marks allergens or something the label left unclear.

## Agreement

The app asks for agreement once, before the first photo is sent. It saves the backend's `noticeRevision` and asks again only when that changes. Android asks for the microphone separately, the first time it is used.

## Build

The debug build reaches the backend over `adb reverse tcp:8000 tcp:8000`. For a hosted service, pass its HTTPS URL to Flutter with `--dart-define=UTTACHATHU_API=https://your-backend.example`.

The release build is still signed with the debug key. Add your own signing key before you publish it.

Run `flutter analyze` and `flutter test` before you push.
