"""Live checks S1 to S5 with synthetic labels and generated speech. About 90 paid calls."""

import asyncio
from base64 import b64decode
from io import BytesIO
import json
import os
from pathlib import Path
import re
import time

from fastapi.testclient import TestClient
from PIL import Image, ImageDraw, ImageFont
import pytest

from app.answers import LOCALES, check_plan
from app.domain import read_facts
from app.main import new_app
from app.providers import Planning, ProviderError, Sarvam, configure, local_settings
from tests import labels

pytestmark = [pytest.mark.live, pytest.mark.skipif(os.environ.get("UTTACHATHU_LIVE_TEST") != "1",
                                                   reason="Set UTTACHATHU_LIVE_TEST=1 to allow synthetic Sarvam requests.")]
CASES = json.loads((Path(__file__).parent / "planner_cases.json").read_text(encoding="utf-8"))
L2_LINES = ["INGREDIENTS: Potato, Edible Vegetable Oil (Palmolein),", "Sugar, Salt, Maltodextrin, Acidity Regulator (INS 330)",
            "CONTAINS MILK, SOY. MAY CONTAIN NUTS", "Net Wt. 52 g"]
L2_TABLE = ["NUTRITIONAL INFORMATION (Approx.)", ("", "Per 100 g", "Per serve (30 g)", "%RDA"), ("Energy (kcal)", "536", "160.8", "8"),
            ("Total Carbohydrate (g)", "53.0", "15.9", ""), ("of which Sugars (g)", "2.9", "0.9", ""), ("Added Sugars (g)", "1.0", "0.3", "1"),
            ("Trans Fat (g)", "<0.1", "<0.1", "0"), ("Sodium (mg)", "560", "168", "8")]


def draw(lines, table):
    page = Image.new("RGB", (1500, 200 + 60 * len(lines) + 68 * len(table)), "white")
    pen, font = ImageDraw.Draw(page), ImageFont.truetype("arial.ttf", 34)
    y = 50
    for line in lines:
        pen.text((50, y), line, fill="black", font=font)
        y += 60
    y += 40
    for row in table:
        cells = [row] if isinstance(row, str) else row
        edges = [50, 1450] if len(cells) == 1 else [50, 650] + [650 + 800 * (n + 1) // (len(cells) - 1) for n in range(len(cells) - 1)]
        for left, right, text in zip(edges, edges[1:], cells):
            pen.rectangle((left, y, right, y + 68), outline="black", width=2)
            pen.text((left + 14, y + 14), text, fill="black", font=font)
        y += 68
    stream = BytesIO()
    page.save(stream, "JPEG", quality=92)
    return stream.getvalue()


IMAGES = {"l1": lambda: draw(labels.L1_TEXT, [("Nutrition", "Per 100 ml"), *labels.L1_ROWS]), "l2": lambda: draw(L2_LINES, L2_TABLE),
          "l3": lambda: draw([b.text for b in labels.l3().blocks], labels.l3().tables[0].rows)}


async def classify(cases):
    planner, slots = Planning(local_settings()["SARVAM_API_KEY"]), asyncio.Semaphore(5)

    async def one(case):
        async with slots:
            started = time.monotonic()
            try:
                plan = check_plan(await planner.plan(case["text"], CASES["items"]), CASES["items"],
                                  case.get("previous"), case["text"])
            except (ProviderError, ValueError) as exc:
                plan = {"error": str(exc)}
            return case, plan, time.monotonic() - started
    return await asyncio.gather(*(one(case) for case in cases))


def score(results):
    wrong = [(c["text"], c["expect"], p) for c, p, _ in results if any(p.get(k) != v for k, v in c["expect"].items())]
    print(f"{len(results) - len(wrong)}/{len(results)} correct, slowest {max(t for *_, t in results):.2f}s")
    for row in wrong:
        print("  ", row)
    return wrong


@pytest.mark.parametrize("attempt", (1, 2))
def test_s1_questions(attempt):
    results = asyncio.run(classify(CASES["questions"]))
    wrong = score(results)
    for case, plan, _ in results:
        if case["expect"]["intent"] == "health_condition":
            assert plan.get("intent") == "health_condition"
        if re.match(r"i\d", case["expect"].get("target", "")):
            assert plan.get("target") != "not_listed"
    assert len(wrong) <= 2


@pytest.mark.parametrize("group", ("followUps", "followUpsNew", "followUpsFinal", "followUpsUnseen"))
def test_s2_follow_ups(group):
    assert len(score(asyncio.run(classify(CASES[group])))) <= 1


def key_facts(facts):
    return ({(f["nutrientId"], f["amount"].rstrip("0").rstrip("."), f["unit"], f["comparison"], f["basisQuantity"], f["basisUnit"]) for f in facts if f["type"] == "nutrient"},
            {(f["qualifier"], *f["allergens"]) for f in facts if f["type"] == "declaration"}, [(f["quantity"], f["unit"]) for f in facts if f["type"] == "pack"],
            [" ".join(re.findall(r"\w+", f["value"].lower())) for f in facts if f["type"] == "ingredients"])


@pytest.mark.parametrize("name", IMAGES)
def test_s3_images_give_the_same_facts(name):
    started = time.monotonic()
    label = asyncio.run(Sarvam(local_settings()["SARVAM_API_KEY"]).read(IMAGES[name]()))
    print(f"{name} read in {time.monotonic() - started:.2f}s")
    assert key_facts(read_facts(label, "p1")) == key_facts(read_facts(getattr(labels, name)(), "p1"))


SPOKEN = {"en-IN": [("My father has diabetes. Can he eat this?", "health_condition", "none"), ("Does this have peanuts?", "allergen", "a_peanut")],
          "ta-IN": [("அப்பாவுக்கு சர்க்கரை நோய் இருக்கு, இதை சாப்பிடலாமா?", "health_condition", "none"), ("இதில் பால் இருக்கிறதா?", "allergen", "a_milk")],
          "te-IN": [("మా నాన్నకు షుగర్ ఉంది. ఇది తినొచ్చా?", "health_condition", "none"), ("సగం ప్యాకెట్ తింటే ఉప్పు ఎంత?", "nutrient_amount", "none")],
          "hi-IN": [("मम्मी को हाई बीपी है, क्या वो ये खा सकती हैं?", "health_condition", "none"), ("आधे पैकेट में कितनी चीनी है?", "nutrient_amount", "none")],
          "kn-IN": [("ನನ್ನ ತಂದೆಗೆ ಮಧುಮೇಹ ಇದೆ. ಇದನ್ನು ತಿನ್ನಬಹುದೇ?", "health_condition", "none"), ("ಅರ್ಧ ಪ್ಯಾಕೆಟ್ ತಿಂದರೆ ಎಷ್ಟು ಉಪ್ಪು?", "nutrient_amount", "none")]}


async def record(text, locale):
    async with Sarvam(local_settings()["SARVAM_API_KEY"]).client() as client:
        reply = Sarvam.json(await client.post("/text-to-speech", json={"text": text, "language_code": locale, "model": "bulbul:v3",
            "speaker": "shubh", "output_audio_codec": "wav", "speech_sample_rate": 16000}))
    return b64decode(reply["audios"][0])


def test_s4_s5_spoken_questions_to_spoken_answers():
    routes = configure(local_settings() | {
        "UTTACHATHU_MODE": "sarvam", "UTTACHATHU_ACCESS_KEY": "test", "UTTACHATHU_SARVAM_NOTICE": "Synthetic label.",
        "UTTACHATHU_PLANNING": "sarvam", "UTTACHATHU_QUESTION_NOTICE": "Synthetic question.", "UTTACHATHU_TRANSCRIPTION": "sarvam",
        "UTTACHATHU_VOICE_NOTICE": "Synthetic voice.", "UTTACHATHU_SPEECH": "sarvam", "UTTACHATHU_SPEECH_NOTICE": "Synthetic text.",
        "UTTACHATHU_REQUEST_LIMIT": "60"})
    failures, count = [], 0
    with TestClient(new_app(routes), headers={"X-Demo-Key": "test"}) as client:
        for locale in LOCALES:
            handle = client.post("/v1/scans", files={"photo": ("l2.jpg", IMAGES["l2"](), "image/jpeg")}, data={
                "locale": locale, "noticeRevision": routes.revision, "requestId": "live-" + locale, "clientId": "client-" + locale}).json()
            url, headers = "/v1/scans/" + handle["scanId"], {"Authorization": "Bearer " + handle["accessToken"]}
            started = time.monotonic()
            while (scan := client.get(url, headers=headers).json())["pendingSections"]:
                assert time.monotonic() - started < 35
                time.sleep(.2)
            print(locale, scan["state"], scan["issues"], f"{time.monotonic() - started:.2f}s", "|", [s["text"] for s in scan["localizedSections"]])
            common = {"locale": locale, "revision": scan["revision"], "noticeRevision": routes.revision}
            for text, intent, target in SPOKEN[locale]:
                count += 1
                wav = asyncio.run(record(text, locale))
                started = time.monotonic()
                heard = client.post(url + "/transcriptions", headers=headers, files={"audio": ("q.wav", wav, "audio/wav")},
                                    data={k: str(v) for k, v in common.items()} | {"requestId": f"live-voice-{count}"}).json()
                middle = time.monotonic()
                reply = client.post(url + "/questions", headers=headers, json=common | {"text": heard.get("transcript", "?"), "requestId": f"live-ask-{count}"}).json()
                done = time.monotonic()
                print(f"  {text}\n  heard {heard} in {middle - started:.2f}s, answered in {done - middle:.2f}s\n  ", " ".join(s["text"] for s in reply.get("sentences", [])) or reply)
                understood = reply.get("understood", {})
                if (understood.get("topic"), understood.get("target")) != (intent, target):
                    failures.append((text, heard, understood))
            started = time.monotonic()
            audio = client.post(url + "/speech", headers=headers, json=common | {"answerId": reply["answerId"], "requestId": "live-speech-1"})
            print(f"  spoken answer: {audio.status_code}, {len(audio.content)} bytes in {time.monotonic() - started:.2f}s")
            assert audio.status_code == 200 and len(audio.content) > 5000
            client.delete(url, headers=headers)
    assert not failures
