"""Check the reference source files and rebuild reference.sqlite."""

import json
from pathlib import Path
import sqlite3
import sys

ROOT = Path(__file__).resolve().parents[1] / "reference"
LOCALES = ("en-IN", "ta-IN", "te-IN", "hi-IN", "kn-IN")


def load(folder=ROOT):
    return {name: json.loads((Path(folder) / f"{name}.json").read_text(encoding="utf-8"))
            for name in ("additives", "additives_off", "functions", "ingredients", "guidelines", "sources")}


def check_text(owner, text):
    for locale in LOCALES:
        entry = text.get(locale) or {}
        if not entry.get("explanation", "").strip():
            raise ValueError(f"{owner}: no {locale} explanation")
        if entry.get("review") not in {"draft", "approved"}:
            raise ValueError(f"{owner}: bad {locale} review status")


def rows(data):
    """Return (entries, keys, texts, guidelines) in a fixed order, or raise ValueError."""
    entries, keys, texts, seen = [], [], [], {}

    def key(value, owner):
        value = value.lower().strip()
        if value in seen:
            raise ValueError(f"{owner}: {value} is already used by {seen[value]}")
        seen[value] = owner
        keys.append((value, owner))

    for name, text in data["functions"].items():
        check_text(name, text)
    for item in data["additives"] + data["ingredients"]:
        source = data["sources"].get(item.get("source"))
        status = item.get("status")
        if status not in {"checked", "unverified"}:
            raise ValueError(f"{item['id']}: bad status")
        if not source or not source.get("url") or not source.get("readOn"):
            raise ValueError(f"{item['id']}: missing source")
        text = data["functions"].get(item["function"]) if "function" in item else item.get("text")
        if status == "checked":
            if not text:
                raise ValueError(f"{item['id']}: no explanation")
            check_text(item["id"], text)
        entries.append((item["id"], item["name"], item.get("code"), status, source["title"], source["url"], source["readOn"]))
        if item.get("code"):
            key("code:" + item["code"], item["id"])
        for alias in dict.fromkeys(a.lower() for a in (item["name"], *item.get("aliases", []))):
            key("name:" + alias, item["id"])
        if status == "checked":
            for locale in LOCALES:
                texts.append((item["id"], locale, text[locale].get("name", ""), text[locale]["explanation"], text[locale]["review"]))
    for code in data["additives_off"]["entries"]:
        if "code:" + code not in seen:
            raise ValueError(f"Open Food Facts code {code} has no entry")
    guides = [(g["id"], g["nutrient"], g["amount"], g["unit"], g["wording"], g["title"], g["url"]) for g in data["guidelines"]]
    off = [(code, v["name"], ",".join(v["classes"])) for code, v in data["additives_off"]["entries"].items()]
    return tuple(sorted(group, key=repr) for group in (entries, keys, texts, guides, off))


def build(target=ROOT / "reference.sqlite", folder=ROOT):
    entries, keys, texts, guides, off = rows(load(folder))
    target = Path(target)
    target.unlink(missing_ok=True)
    db = sqlite3.connect(target)
    with db:
        db.executescript("""
            CREATE TABLE entry (id TEXT PRIMARY KEY, name TEXT, code TEXT, status TEXT, title TEXT, url TEXT, read_on TEXT);
            CREATE TABLE lookup (key TEXT PRIMARY KEY, entry_id TEXT REFERENCES entry);
            CREATE TABLE explanation (entry_id TEXT, locale TEXT, name TEXT, text TEXT, review TEXT, PRIMARY KEY (entry_id, locale));
            CREATE TABLE guideline (id TEXT PRIMARY KEY, nutrient TEXT, amount TEXT, unit TEXT, wording TEXT, title TEXT, url TEXT);
            CREATE TABLE open_food_facts (code TEXT PRIMARY KEY, name TEXT, classes TEXT);""")
        db.executemany("INSERT INTO entry VALUES (?,?,?,?,?,?,?)", entries)
        db.executemany("INSERT INTO lookup VALUES (?,?)", keys)
        db.executemany("INSERT INTO explanation VALUES (?,?,?,?,?)", texts)
        db.executemany("INSERT INTO guideline VALUES (?,?,?,?,?,?,?)", guides)
        db.executemany("INSERT INTO open_food_facts VALUES (?,?,?)", off)
    db.close()
    return len(entries), sum(e[3] == "checked" for e in entries), sum(t[4] == "draft" for t in texts)


if __name__ == "__main__":
    total, checked, drafts = build()
    sys.stdout.write(f"{total} entries, {checked} with a checked source, {drafts} draft texts\n")
