"""A bounded live OCR trial. Default invocation only prints the test description."""

import argparse
import asyncio
from io import BytesIO
from pathlib import Path
import time

from PIL import Image, ImageDraw, ImageFont

from app.domain import read_facts
from app.providers import Sarvam, local_settings


def fixture():
    image = Image.new("RGB", (1080, 740), "white")
    pen = ImageDraw.Draw(image)
    regular = ImageFont.truetype("arial.ttf", 34)
    bold = ImageFont.truetype("arialbd.ttf", 42)
    for y, text, font in (
        (35, "TEST LABEL — SYNTHETIC SAMPLE", bold),
        (130, "Ingredients: water, sugar, citric acid (INS 330)", regular),
        (185, "May contain peanuts", regular), (240, "Net quantity: 250 ml", regular),
    ):
        pen.text((45, y), text, fill="black", font=font)
    values = [("Nutrition information", "Per 100 ml"), ("Total sugars", "6 g"),
              ("Added sugars", "4.5 g"), ("Energy", "40 kcal"), ("Protein", "0 g")]
    for slot, (label, value) in enumerate(values):
        y = 325 + slot * 64
        pen.rectangle((45, y, 1020, y + 64), outline="black", width=2)
        pen.line((710, y, 710, y + 64), fill="black", width=2)
        pen.text((60, y + 12), label, fill="black", font=regular)
        pen.text((730, y + 12), value, fill="black", font=regular)
    output = BytesIO()
    image.save(output, "JPEG", quality=92)
    return output.getvalue()


async def run(path):
    key = local_settings().get("SARVAM_API_KEY")
    if not key:
        raise SystemExit("Configure SARVAM_API_KEY in the ignored .env.")
    image = Path(path).read_bytes() if path else fixture()
    if len(image) > 5 * 1024 * 1024:
        raise SystemExit("Crop the example below 5 MiB.")
    provider = Sarvam(key)
    started = time.monotonic()
    async with asyncio.timeout(45):
        label = await provider.read(image)
    facts = read_facts(label, "trial")
    print(f"{'Physical' if path else 'Synthetic'} trial | {time.monotonic() - started:.2f}s | {len(image)} bytes")
    print(f"OCR returned {len(label.blocks)} blocks and {len(label.tables)} tables. Partial: {label.partial}")
    for fact in facts:
        if fact["type"] != "text":
            print(fact["original"])
    if not path:
        expected = {("totalSugars", "6"), ("addedSugars", "4.5"), ("energy", "40"), ("protein", "0")}
        read = {(fact["nutrientId"], fact["amount"]) for fact in facts if fact["type"] == "nutrient"}
        if read != expected or not any(f.get("qualifier") == "mayContain" for f in facts):
            raise SystemExit("Live result did not preserve the expected sugar, energy, protein and allergen fields.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--live", action="store_true")
    parser.add_argument("--approved-jpeg", help="Consented crop outside the repository")
    args = parser.parse_args()
    if args.live:
        asyncio.run(run(args.approved_jpeg))
    else:
        print("Pass --live to submit one synthetic test image to Sarvam Document AI.")
