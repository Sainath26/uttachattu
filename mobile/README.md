# Uttachathu Android app

The [project README](../README.md) has the backend setup and Android launch commands.

The Flutter app opens directly to the scanner. On Android, use the Quick Settings editor to add the **Scan food label** tile. The launcher icon opens the same scanner.

The debug build reaches the backend over `adb reverse tcp:8000 tcp:8000`. For a hosted service, pass its HTTPS URL to Flutter with `--dart-define=UTTACHATHU_API=https://your-backend.example`.
