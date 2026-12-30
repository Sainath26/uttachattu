# Developing Uttachathu

How to run, test and host each part. For what the app does, see the [README](README.md).

## Get the code

```powershell
git clone https://github.com/Sainath26/uttachattu.git
Set-Location uttachattu
```

On Windows, clone to a path with only plain English letters, because the Android build needs it.

## Run with the online backend

You do not need Python or a Sarvam key for this. Connect an Android phone with USB debugging on, open the repository root in VS Code with the Flutter extension, choose **Uttachathu (online backend)** under **Run and Debug**, and press **F5**. Or use a terminal:

```powershell
Set-Location mobile
flutter pub get
flutter run --dart-define=UTTACHATHU_API=https://uttachathu-ad4u.onrender.com
```

Open [the health page](https://uttachathu-ad4u.onrender.com/health) first and wait for `"ok":true`, because the free server sleeps when nobody is using it.

## The website

The site is online at [uttachattu-sqtr.vercel.app](https://uttachattu-sqtr.vercel.app), and each push to `main` updates it.

[web/](web/) is one site with two pages: the product page at `/` and the [scanner](https://uttachattu-sqtr.vercel.app/app/) at `/app/`. The scanner does what the Android app does, using the browser's camera or a chosen photo. A few things differ:

- There is no diary or activity recording.
- There is no small panel, because a website cannot open over other apps.
- A reminder is saved as a calendar file, because a website cannot set a phone notification for a later day.
- Vibration works only in browsers that support it. Safari on iPhone does not.
- Photos, questions and recordings pass through Vercel on the way to our server. The agreement screen says so.

To run it with Node 22 or newer:

```powershell
Set-Location web
npm ci
$env:UTTACHATHU_API = 'https://uttachathu-ad4u.onrender.com'   # leave out to use a backend on port 8000
npm run dev
```

The product page is built from [docs/index.html](docs/index.html), so edit it there. The wording comes from the Android app: after changing `mobile/lib/copy.dart`, run `npm run words`. `npm run build` and `npm test` check the site.

To put your own copy online, import this repository in [Vercel](https://vercel.com/new) and leave **Root Directory** empty, even if Vercel suggests `web`. [vercel.json](vercel.json) holds the build settings and the backend's address. It needs no secrets.

## Run locally

Use Python 3.12, Flutter 3.50.4, JDK 21 and Android SDK 36.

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

Tap **Open synthetic example** to try the flow without a Sarvam account. For a live scan, copy [.env.example](.env.example) to `.env` at the repository root, and supply your Sarvam key. Restart the backend. If you set the optional access code, the app asks for it. The app shows your processing notices once, on the agreement screen before the first photo. If you change a notice, everyone is asked to agree again.

In a copy you run yourself, questions, voice and read-aloud are off until you turn them on with the settings in [.env.example](.env.example). Confirm the processing terms and your Sarvam data retention period first. The online server has them on.

## Checks

Run `python -m pytest -q -m "not live"` from the backend environment and `flutter analyze` and `flutter test` from `mobile/`. After changing a file in `backend/reference/`, run `python -m tools.build_reference`.

Live checks are opt-in because they use paid Sarvam calls. They use generated labels and generated speech.

```powershell
Set-Location backend
$env:UTTACHATHU_LIVE_TEST = '1'
& .venv/Scripts/python.exe -m pytest -q -s -m live
```

## Put the backend online

[render.yaml](render.yaml) sets the backend up on [Render](https://render.com). Choose **New > Blueprint**, pick this repository, and type in your Sarvam key. Anyone can then use the server, up to its call limit. To ask for a code instead, add `UTTACHATHU_ACCESS_KEY` in Render. Then build the app with the address Render gives you:

```powershell
flutter build apk --release --dart-define=UTTACHATHU_API=https://your-service.onrender.com
```

The free plan sleeps after 15 minutes without use, so the first connection after a break can take up to a minute. Scans are held in memory, so run a single server process. The call limit starts again each time the server restarts.
