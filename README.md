# Uttachathu

**Know your food. Track your activity. On your phone.**

Uttachathu reads the small English print on a food packet and shows it in English, Tamil, Telugu, Hindi or Kannada. On Android, it also keeps a private diary of what you eat and how you move, and shows what each day and month add up to.

**[See the product page](https://uttachattu-sqtr.vercel.app)**, **[scan a label in your browser](https://uttachattu-sqtr.vercel.app/app/)** or **[download the Android test version](https://github.com/Sainath26/uttachattu/releases/tag/v0.1.1-test)**. Scanning needs an access code from the team for now, and the first connection can take up to a minute while the free server wakes. The Android app has everything. It needs Android 7 or newer on a 64-bit (arm64) phone, and the download page has the steps.

| Read a label | Ask about it | See your day | Record a run |
| --- | --- | --- | --- |
| <img src="docs/shots/read-ta.webp" width="190" alt="A label read in Tamil, with 15 g of sugar in the whole pack"> | <img src="docs/shots/ask-en.webp" width="190" alt="A question about diabetes, answered with the sugar in the pack and advice to check with a doctor"> | <img src="docs/shots/today-3.webp" width="190" alt="Today's screen, with a deficit of 1,010 kcal"> | <img src="docs/shots/live-44.webp" width="190" alt="A run being recorded, with its route"> |

These are the app's own screens with example data.

## The problem

- **The label is tiny, and it's in English.** That's little help if you can't read it, or the person you cook for can't.
- **It leaves you the maths.** It says 6 g of sugar for 100 ml, but the bottle holds 250 ml.
- **Then the packet is gone.** So is what it told you, and your walk is in some other app.

Uttachathu started as a scanner that did one thing: read the label in your language. Then it learned to remember your packs, add up your meals and follow your runs.

## What it does

### Scan and understand, in the browser and on Android

- **Ingredients, allergens and nutrition**, with the sugar worked out for the whole pack. Tap a common additive to see what it does.
- **Your portion.** Slide to half the pack, or count three biscuits, to see the sugar, energy and sodium in that amount.
- **Best before date**, and how long is left from today. It also works from "best before 6 months from packing" and a packing date. If a date has no heading, the app says how it was read and asks you to check the pack.
- **A reminder** one, three or seven days before that date.
- **Vegetarian or non-vegetarian mark**, when the printed mark or wording is seen. It is never guessed from the ingredients.
- **Who made or packed it**, exactly as printed.
- **What WHO says** about additives, sugar, salt and fats, in [three groups](#the-who-groups).
- **A check for your family.** The result says which saved allergens the label mentions. This happens on your own device.
- **Packs without an ingredients list**, such as a rice bag. You still get the details that are printed.

One pack can have up to six photos. The app takes two in a row and keeps the sharper one. It warns you before you send one that looks blurred or too dark. If a photo cannot be read, or some amounts are unclear, the backend evens out its light and reads it once more. A result from such a copy says to check the pack.

### Ask and listen, in the browser and on Android

- **Ask by voice or text**, such as "My father has diabetes. Can he drink this?", "Is this vegetarian?" or "How long can I use it?".
- **See the proof.** Each fact in the answer points to the printed words behind it.
- **Hear everything** with one button, or play any part by itself.
- **Share a picture** of the result. It never includes family profiles or questions.

It never says a food is safe or unsafe. If the label doesn't answer the question, it says so.

### Eat, move and add it up, on Android

The app opens on **Today**, and no account is needed.

- **Saved packs.** Every scan is saved as text, never as a photo. Search, open it without internet, rename it or delete it.
- **What you ate.** Take it from a saved pack, and the calories come from the label. Or type a dish, such as "2 dosa", and Sarvam AI estimates its calories. You can change the amount and the number, and the entry is marked as an estimate. If the calories aren't known, the day is marked incomplete instead of counting them as zero.
- **Walks, runs and rides.** GPS records the route with the screen off. You see it on a map, or as a line only, with the distance, pace, climb and time for each kilometre. Gym, yoga, swimming and other activities can be added by hand.
- **Deficit or surplus** for each day and month. This needs your height, weight, age and sex. Everything else works without them.
- **Your copy.** Save the diary to a file, restore it, or delete everything.

| Number | How it is worked out |
| --- | --- |
| Calories at rest | The [Mifflin-St Jeor formula](https://pubmed.ncbi.nlm.nih.gov/2305711/), for adults only |
| Calories from activity | (MET − 1) × weight × hours, with values from the [2024 Adult Compendium](https://pacompendium.com/) |
| Deficit | Rest + activity − food |

These are estimates, and housework and other daily movement are not counted. Under 18, no deficit is shown. The app sets no weight goals and never calls a day good or bad.

### Quick to reach, on Android

- **A small scan panel** opens over whatever is on screen. Open it by holding the power button (once Uttachathu is chosen as the digital assistant app), from a home screen button or from quick settings.
- **Vibrations** follow the scan and tick as you slide the ruler.
- **A walkthrough** introduces the app, and you can open it again at any time.

### The WHO groups

WHO does not grade ingredients. A, B and C are our own groups, based on what WHO publishes, and the app says so on screen.

| Group | Meaning | Example |
| --- | --- | --- |
| A | The joint FAO/WHO expert committee on food additives saw no need for a daily limit | Citric acid (INS 330) |
| B | The committee set a daily limit, which the app shows | Sunset yellow FCF (INS 110) |
| C | WHO advises limiting it | Sugar, salt, palm oil, hydrogenated fat |

A group is not a verdict on the food, because the amount matters. Ingredients we have no WHO information for get no group. The data covers 57 additives and is listed in [SOURCES.md](backend/reference/SOURCES.md).

## How it works

The Android app uses Flutter and the website uses React. Both talk only to our own server, a FastAPI backend, which calls Sarvam AI and checks what comes back.

| Step | Done by |
| --- | --- |
| Read the photo | Sarvam Document AI |
| Translate ingredients and allergen statements | Sarvam Translate |
| Turn a spoken question into text | Sarvam Saaras |
| Work out what is being asked | Sarvam 105B, choosing only from fixed options |
| Estimate the calories of a dish you type | Sarvam 105B, and our code rejects impossible values |
| Find the facts, work out dates and totals, and write the answer | Our code, with fixed sentence templates |
| Find the vegetarian mark | Our code checks its shape and colour in the photo, helped by Document AI's description |
| Group ingredients by WHO information | A small reference file read from WHO's own pages |
| Explain an additive or ingredient | A small reference file with [cited sources](backend/reference/SOURCES.md) |
| Read the answer aloud | Sarvam Bulbul |
| Add up food, activity and the deficit | Our code, on the phone |

The language model never writes an answer or a label number. The one number it gives is the calorie estimate for a dish you type, which is marked as an estimate and can be changed.

## Privacy

- **You agree once.** Before the first photo is sent, one screen explains what goes to Sarvam: photos, questions, voice recordings and text to be read aloud. It covers later scans too. The app asks again only if these notices change. To read them again, tap **?** and then **What you agreed to**.
- **You choose each photo.** A photo leaves the phone only when you tap **Send photo**, or **Scan** in the small panel.
- **Our server keeps little.** It has no database. A scan is held in memory and deleted after ten minutes, or sooner if you start another.
- **The Sarvam key stays on the server.** The app never holds it.
- **Sarvam may keep data.** It documents a [45-day default](https://docs.sarvam.ai/doc-ai/resources/data-retention) for Document AI photos and results. The period for its other services depends on your Sarvam workspace.
- **Names stay on the phone.** Only the allergies and conditions you tick are sent to our server with a question.
- **The diary stays on the phone.** Saved packs, food, routes and your profile are never sent to us or to Sarvam. If you ask for a dish's calories, only the name you typed is sent, and our server doesn't keep it. Removing the app deletes them, unless you save a copy first. That copy is a readable file with health and location data.
- **The map is your choice.** Maps come from [OpenFreeMap](https://openfreemap.org/), which can then tell roughly which area you are looking at. You can keep the route line without a map.
- **WHO is never contacted during a scan.** The app uses a saved copy of its information.

## Run with the online backend

You do not need Python or a Sarvam key for this. Connect an Android phone with USB debugging on, open the repository root in VS Code with the Flutter extension, choose **Uttachathu (online backend)** under **Run and Debug**, and press **F5**. Or use a terminal:

```powershell
Set-Location mobile
flutter pub get
flutter run --dart-define=UTTACHATHU_API=https://uttachathu-ad4u.onrender.com
```

Open [the health page](https://uttachathu-ad4u.onrender.com/health) first and wait for `"ok":true`, because the free server sleeps when nobody is using it. The app then asks for the access code. Get it privately from the team, and never commit it.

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

Tap **Open synthetic example** to try the flow without a Sarvam account. For a live scan, copy [.env.example](.env.example) to `.env` at the repository root, supply your Sarvam key and set a private demo access code. Restart the backend and enter the demo code in the app. The app shows your processing notices once, on the agreement screen before the first photo. If you change a notice, everyone is asked to agree again.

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

The diary and activity recording are new. They pass automated tests with made-up food and routes, but have not yet been tried on a real walk.

The Tamil, Telugu, Hindi and Kannada wording is a draft that fluent speakers still need to check.

The detailed privacy notices are in English only. The short summary above them is in all five languages.

Questions, voice and read-aloud are off by default in live mode. Turn them on with the settings in [.env.example](.env.example) after confirming the processing terms and your Sarvam data retention period.

### Put the backend online

[render.yaml](render.yaml) sets the backend up on [Render](https://render.com). Choose **New > Blueprint**, pick this repository, and type in your Sarvam key and a long, private access code. Then build the app with the address Render gives you:

```powershell
flutter build apk --release --dart-define=UTTACHATHU_API=https://your-service.onrender.com
```

The free plan sleeps after 15 minutes without use, so the first scan after a break can fail while it wakes. The call limit starts again each time the server restarts.

### Before a public launch

- Use an always-on plan. Scans are held in memory, so run a single server process.
- Replace the shared demo code with limits for each user, and review `UTTACHATHU_REQUEST_LIMIT`, which stops each paid service after a set number of calls.
- Sign the release build with a private key. It uses the debug key now.
- Publish a privacy policy and translate the detailed notices.
- Have fluent speakers check the wording, and try many more real packs.
