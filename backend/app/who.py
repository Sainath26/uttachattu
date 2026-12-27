"""Group ingredients by what WHO publishes about them.

WHO does not grade ingredients. A, B and C are this app's own groups:
A: the WHO/FAO expert committee on additives (JECFA) saw no need for a numerical daily limit.
B: the committee set a daily limit.
C: WHO's healthy diet advice is to limit it (free sugars, salt, saturated fat, trans fat).
Everything else has no group. Nothing here says that a food is good, bad, safe or unsafe.
"""

import json
from pathlib import Path
import re

DATA = json.loads((Path(__file__).resolve().parents[1] / "reference" / "who.json").read_text(encoding="utf-8"))
BY_CODE = {code: entry for entry in DATA["additives"] for code in entry["codes"]}
BY_NAME = {name: entry for entry in DATA["additives"] for name in entry["names"]}
ADVICE = {entry["id"]: entry for entry in DATA["advice"]}

# Words that contain an ingredient's name without being it.
OTHER = re.compile(
    r"\bnon[- ]?hydrogenated\b|\b(?:no|without)\s+(?:added\s+)?(?:sugar|salt)\b|\b(?:sugar|salt)[- ]free\b|\bsugar\s+alcohols?\b|\bmilk\s+sugar\b"
    r"|\b(?:potassium|calcium|emulsifying|raising|mineral)\s+salt\b|\b(?:cocoa|peanut|groundnut|almond|cashew|nut|shea)\s+butter\b|\bbutter\s*(?:milk|beans?|fruit)\b"
    r"|\bcream\s+of\s+tartar\b|\b(?:ice|soya?|oat|rice)\s+cream\b", re.I)
FLAVOUR = re.compile(r"\bflavou?r", re.I)
FOODS = (
    ("transfat", re.compile(r"\bhydrogenated\b.*\b(?:oils?|fats?)\b|\b(?:oils?|fats?)\b.*\bhydrogenated\b|\bvanaspati\b", re.I)),
    ("sugars", re.compile(r"\b(?:sugar|jaggery|gur|honey|sucrose|glucose|dextrose|fructose|corn\s+syrup|invert\s+syrup|golden\s+syrup|liquid\s+glucose|fruit\s+juice\s+concentrate)\b", re.I)),
    ("salt", re.compile(r"\bsalt\b", re.I)),
    ("satfat", re.compile(r"\bpalm(?:\s*kernel)?\s*(?:oil|fat|stearin|olein)\b|\bpalmolein\b|^palm$|\bcoconut\s+oil\b|\bghee\b|\bbutter\b|\blard\b|\bcream\b|\bcheese\b", re.I)),
)


def _bare(text):
    """The name without brackets, whose contents are listed as ingredients of their own, or a percentage."""
    return " ".join(re.sub(r"[(\[].*|\d+(?:\.\d+)?\s*%", " ", text, flags=re.S).split()).strip(" .*")


def advice_for(text):
    name = OTHER.sub(" ", _bare(text))
    if FLAVOUR.search(name):
        return None
    return next((key for key, words in FOODS if words.search(name)), None)


def who_rows(items, translations=None):
    """One row per ingredient that WHO says something about, in group order, and how many have none."""
    rows, seen, silent = [], set(), set()
    parents = {item["parentId"] for item in items}
    for item in items:
        entries = [BY_CODE[code] for code in item["codes"] if code in BY_CODE]
        if not item["codes"] and (entry := BY_NAME.get(_bare(item["text"]).lower())):
            entries = [entry]
        for entry in entries:
            if entry["id"] not in seen:
                seen.add(entry["id"])
                rows.append({"group": entry["group"], "name": f"{entry['name']} (INS {entry['code']})", "advice": None,
                             "limit": entry.get("limit"), "title": entry["title"], "url": entry["url"], "factId": item["factId"]})
        silent |= {code for code in item["codes"] if code not in BY_CODE}
        if entries:
            continue
        if key := advice_for(item["text"]):
            name = _bare((translations or {}).get(item["text"]) or item["text"])
            if (key, name.lower()) not in seen:
                seen.add((key, name.lower()))
                rows.append({"group": "C", "name": name, "advice": key, "limit": None, "title": ADVICE[key]["title"],
                             "url": ADVICE[key]["url"], "factId": item["factId"]})
        elif not item["codes"] and item["id"] not in parents:  # a group such as "Spices (Chilli, Turmeric)" counts by its parts
            silent.add(_bare(item["text"]).lower())
    return sorted(rows, key=lambda row: row["group"]), len(silent)
