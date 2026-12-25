"""Extract conservative, source-linked facts from normalized OCR output."""

from dataclasses import dataclass
from decimal import Decimal, ROUND_HALF_UP
import re


@dataclass(frozen=True)
class Label:
    blocks: tuple[str, ...]
    tables: tuple[tuple[tuple[str, ...], ...], ...] = ()
    partial: bool = False


BASIS = re.compile(r"\bper\s+(\d+(?:\.\d+)?)\s*(ml|g)\b", re.I)
MEASURE = re.compile(r"(\d+(?:\.\d+)?)\s*(kcal|mg|g|kj)", re.I)
PACK = re.compile(r"\b(?:net\s+(?:quantity|volume|weight)|pack\s+size)\s*[:–-]?\s*(\d+(?:\.\d+)?)\s*(ml|g)\b", re.I)
NAMES = {
    "energy": "energy", "calories": "energy", "energy (kcal)": "energy",
    "total sugars": "totalSugars", "total sugar": "totalSugars",
    "added sugars": "addedSugars", "added sugar": "addedSugars",
    "carbohydrates": "carbohydrate", "carbohydrate": "carbohydrate",
    "protein": "protein", "total fat": "fat", "fat": "fat", "sodium": "sodium",
    "saturated fat": "saturatedFat", "trans fat": "transFat", "dietary fibre": "fiber",
    "dietary fiber": "fiber", "salt": "salt", "cholesterol": "cholesterol",
}


def read_facts(label: Label, panel: str) -> list[dict]:
    facts = []

    def add(kind, original, source, **fields):
        facts.append({"id": f"{panel}:{len(facts)}", "type": kind, "original": original,
                      "panelId": panel, "sourceIds": source, "status": "readable", **fields})

    for index, block in enumerate(label.blocks):
        for line in block.splitlines():
            line = line.strip()
            if not line:
                continue
            source = [f"{panel}:b{index}"]
            if re.match(r"^ingredients?\s*[:–-]", line, re.I):
                value = re.split(r"[:–-]", line, maxsplit=1)[1].strip()
                if value:
                    add("ingredients", line, source, value=value)
            elif match := re.match(r"^(may contain|contains)\s*:?\s+(.+)", line, re.I):
                add("declaration", line, source, value=match[2],
                    qualifier="mayContain" if match[1].lower() == "may contain" else "contains")
            elif match := PACK.search(line):
                add("pack", line, source, quantity=match[1], unit=match[2].lower())
            else:
                add("text", line, source)

    for table_index, table in enumerate(label.tables):
        headings = {}
        for row_index, cells in enumerate(table):
            if len(cells) < 2:
                continue
            prefix = f"{panel}:t{table_index}r{row_index}"
            nutrient = NAMES.get(cells[0].strip(" -–").lower())
            if not nutrient:
                for column, cell in enumerate(cells[1:], 1):
                    if match := BASIS.search(cell):
                        headings[column] = (match[1], match[2].lower(), f"{prefix}c{column}", cell)
                continue
            for column, cell in enumerate(cells[1:], 1):
                match = MEASURE.fullmatch(cell.strip())
                if match and column not in headings:
                    add("nutrient_fragment", f"{cells[0]} · {cell}", [f"{prefix}c0", f"{prefix}c{column}"])
                    facts[-1]["status"] = "unreadable"
                if column not in headings or not match:
                    continue
                quantity, unit, header_source, heading = headings[column]
                if Decimal(quantity) <= 0:
                    continue
                add("nutrient", f"{cells[0]} · {cell} · {heading}", [f"{prefix}c0", f"{prefix}c{column}", header_source],
                    nutrientId=nutrient, amount=match[1], unit=match[2].lower(),
                    basisQuantity=quantity, basisUnit=unit)
    return facts


def display_decimal(value: Decimal) -> str:
    rounded = value.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)
    if value > 0 and rounded == 0:
        return "<0.01"
    return format(rounded.normalize(), "f")


def calculate(facts, quantity, unit):
    results = []
    for fact in facts:
        if fact["type"] != "nutrient" or fact["basisUnit"] != unit:
            continue
        amount = Decimal(fact["amount"]) * quantity / Decimal(fact["basisQuantity"])
        results.append({"id": fact["id"], "nutrientId": fact["nutrientId"], "operation": "scale",
                        "inputFactIds": [fact["id"]], "quantity": str(quantity), "quantityUnit": unit,
                        "amount": format(amount, "f"), "displayAmount": display_decimal(amount), "unit": fact["unit"]})
    return results


def distinct_facts(facts, selections):
    groups = {}
    for fact in facts:
        if fact["type"] == "nutrient":
            key = (fact["type"], fact["nutrientId"], fact["unit"], Decimal(fact["basisQuantity"]), fact["basisUnit"])
        elif fact["type"] == "pack":
            key = ("pack", fact["unit"])
        else:
            key = (fact["type"], fact["original"])
        groups.setdefault(key, []).append(fact)
    resolved, conflicts = [], []
    for group in groups.values():
        values = {Decimal(f.get("amount", f.get("quantity", "0"))) for f in group}
        if len(values) > 1:
            picked = next((f for f in group if f["id"] in selections), None)
            if picked:
                resolved.append(picked)
            else:
                conflicts.append(group)
        else:
            resolved.append(group[0])
    return resolved, conflicts


REFERENCES = {
    "330": {
        "id": "codex:330",
        "url": "https://www.fao.org/gsfaonline/additives/details.html?id=173",
        "label": "INS 330",
        "en-IN": "Citric acid can be used to control acidity.",
        "ta-IN": "சிட்ரிக் அமிலம் புளிப்பைக் கட்டுப்படுத்த உதவும்.",
        "te-IN": "సిట్రిక్ యాసిడ్ పులుపును నియంత్రించడానికి ఉపయోగపడుతుంది.",
    },
}
