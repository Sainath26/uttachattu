# Uttachathu

**Know your food. Track your activity. On your phone.**

Uttachathu reads the small English print on a food packet and shows it in English, Tamil, Telugu, Hindi or Kannada. You can ask about the pack by voice and hear the answer. On Android, it also keeps a private diary of what you eat and how you move.

Our entry for the [Sarvam Year-End Hackathon](https://www.sarvam.ai/year-end-hackathon), built on five Sarvam AI services.

## Try it

1. **[Watch the demo](https://youtu.be/WuP3zKRFKOQ)** (3 minutes).
2. **[Scan a label in your browser](https://uttachattu-sqtr.vercel.app/app/)**, on a phone or a computer. There is nothing to install.
3. **[Download the Android app](https://github.com/Sainath26/uttachattu/releases/tag/v1.0.0)** for everything, including the diary. It needs Android 7 or newer on a 64-bit (arm64) phone.

No sign-up or code is needed. Two things to know first:

- The first connection can take up to a minute while our free server wakes.
- Everyone shares a limit of 100 calls to each Sarvam service, which starts again when the server restarts. If scans stop working, the limit may have run out.

There is also a [product page](https://uttachattu-sqtr.vercel.app).

| Read a label | Ask about it | See your day | Record a run |
| --- | --- | --- | --- |
| <img src="docs/shots/read-ta.webp" width="190" alt="A label read in Tamil, with 15 g of sugar in the whole pack"> | <img src="docs/shots/ask-en.webp" width="190" alt="A question about diabetes, answered with the sugar in the pack and advice to check with a doctor"> | <img src="docs/shots/today-3.webp" width="190" alt="Today's screen, with a deficit of 1,010 kcal"> | <img src="docs/shots/live-44.webp" width="190" alt="A run being recorded, with its route"> |

These are the app's own screens with example data.

## Where Sarvam AI comes in

| Sarvam service | What it does here |
| --- | --- |
| **Document AI** | Reads the text and tables in the label photo |
| **Sarvam Translate** | Puts ingredients and allergen statements into your language |
| **Saaras** | Turns a spoken question into text |
| **Sarvam 105B** | Works out what you are asking, and estimates the calories in a dish you type |
| **Bulbul** | Reads the result and the answers aloud |

**The language model never writes an answer or a label number.** Our own code finds the facts on the label, does the sums and writes the answer, and each fact points to the printed words behind it. The one number the model gives is the calorie estimate for a dish, which is marked as an estimate and can be changed.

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

## Privacy

- **You agree once.** Before the first photo is sent, one screen explains what goes to Sarvam: photos, label text, questions, voice recordings, dish names and text to be read aloud. It covers later scans too. The app asks again only if these notices change. To read them again, tap **?** and then **What you agreed to**.
- **You choose each photo.** A photo leaves the phone only when you tap **Send photo**, or **Scan** in the small panel.
- **Our server keeps little.** It has no database. A scan is held in memory and deleted after ten minutes, or sooner if you start another.
- **The Sarvam key stays on the server.** The app never holds it.
- **Sarvam may keep data.** It documents a [45-day default](https://docs.sarvam.ai/doc-ai/resources/data-retention) for Document AI photos and results. The period for its other services depends on your Sarvam workspace.
- **Names stay on the phone.** Only the allergies and conditions you tick are sent to our server with a question.
- **The diary stays on the phone.** Saved packs, food, routes and your profile are never sent to us or to Sarvam. If you ask for a dish's calories, only the name you typed is sent. It goes through our server, which doesn't keep it, to Sarvam. Removing the app deletes them, unless you save a copy first. That copy is a readable file with health and location data.
- **The map is your choice.** Maps come from [OpenFreeMap](https://openfreemap.org/), which can then tell roughly which area you are looking at. You can keep the route line without a map.
- **WHO is never contacted during a scan.** The app uses a saved copy of its information.

## Known limits

- **Hard photos.** Faint stamps, glare and tilted vegetarian marks can still be missed. We have used the app on an Android phone with real packs. Dates, the vegetarian mark, the maker and the WHO groups have been checked mostly with generated labels.
- **Activity recording** passes automated tests with made-up routes, but has not yet been tried on a real walk.
- **Languages.** The Tamil, Telugu, Hindi and Kannada wording still needs checking by fluent speakers. The detailed privacy notices are in English only, with a short summary in all five languages.

Always check the pack itself, especially for allergies and dates.

## What's next

- Many more real packs, voices and walks, and fluent speakers to check every language.
- A server that is always on, with limits for each person instead of one shared limit.
- A private signing key for the Android app, and a privacy policy.

## For developers

| Folder | What is in it |
| --- | --- |
| [mobile/](mobile/) | The Android app, in Flutter and Kotlin |
| [web/](web/) | The website, in React |
| [backend/](backend/) | The server, in Python with FastAPI |
| [docs/](docs/) | The product page |
| [specs/](specs/) | What we planned for each version |

[DEVELOPING.md](DEVELOPING.md) explains how to run, test and host each part.
