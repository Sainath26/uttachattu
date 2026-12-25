"""Read-only lookups in the reviewed reference file."""

from pathlib import Path
import re
import sqlite3

PATH = Path(__file__).resolve().parents[1] / "reference" / "reference.sqlite"


class References:
    def __init__(self, path=PATH):
        self.db = sqlite3.connect(f"file:{Path(path).as_posix()}?mode=ro", uri=True, check_same_thread=False)
        self.db.row_factory = sqlite3.Row

    def _entry(self, key, locale):
        row = self.db.execute(
            "SELECT e.id, e.name, e.code, e.title, e.url, x.name AS local, x.text, x.review FROM lookup l "
            "JOIN entry e ON e.id = l.entry_id JOIN explanation x ON x.entry_id = e.id "
            "WHERE l.key = ? AND x.locale = ? AND e.status = 'checked'", (key, locale)).fetchone()
        return row and {"id": row["id"], "name": row["local"] or row["name"], "code": row["code"], "text": row["text"],
                        "draft": row["review"] != "approved", "title": row["title"], "url": row["url"]}

    def by_code(self, code, locale):
        """An exact code first, then the parent: 331(iii) falls back to 331."""
        code = re.sub(r"\s", "", code.lower())
        return self._entry("code:" + code, locale) or self._entry("code:" + code.split("(")[0], locale)

    def for_item(self, item, locale):
        """Every checked explanation that applies to one ingredient."""
        found = [entry for code in item["codes"] if (entry := self.by_code(code, locale))]
        name = " ".join(re.sub(r"[(\[].*|\d+(?:\.\d+)?\s*%", " ", item["text"]).lower().split()).strip(" .*")
        if not found and not item["codes"] and (entry := self._entry("name:" + name, locale)):
            found.append(entry)
        return list({entry["id"]: entry for entry in found}.values())

    def guideline(self, nutrient):
        row = self.db.execute("SELECT * FROM guideline WHERE nutrient = ?", (nutrient,)).fetchone()
        return dict(row) if row else None
