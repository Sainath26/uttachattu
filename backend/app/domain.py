"""Extract source-linked facts from normalized label text, and do arithmetic on them. No network calls."""

from dataclasses import dataclass, field, replace
from decimal import Decimal, ROUND_CEILING, ROUND_HALF_UP
import re

from .dates import START as DATE_START, is_date_line


@dataclass(frozen=True)
class Block:
    text: str
    region: tuple[float, float, float, float] | None = None


@dataclass(frozen=True)
class Table:
    rows: tuple[tuple[str, ...], ...]
    region: tuple[float, float, float, float] | None = None
    merged: frozenset[tuple[int, int]] = frozenset()  # (row, first column a merged cell makes uncertain)
    title: str = ""


@dataclass(frozen=True)
class Label:
    blocks: tuple = ()
    tables: tuple = ()
    partial: bool = False
    pictures: tuple = ()  # Block(description, region) for each picture; descriptions are never shown

    def __post_init__(self):
        object.__setattr__(self, "blocks", tuple(Block(b) if isinstance(b, str) else b for b in self.blocks))
        object.__setattr__(self, "tables", tuple(t if isinstance(t, Table) else Table(tuple(t)) for t in self.tables))


NUMBER = r"\d+(?:,\d{3})*(?:\.\d+)?|\.\d+"
UNITS = {"kcal": "kcal", "cal": "kcal", "calories": "kcal", "kj": "kJ", "mg": "mg", "mcg": "mcg", "µg": "mcg",
         "g": "g", "gm": "g", "gms": "g", "gram": "g", "grams": "g"}
UNIT = r"kcal|calories|cal|kj|mcg|µg|mg|grams?|gms?|g"
MEASURE = re.compile(rf"(<|less than|not more than|nmt|upto|up to|≤)?\s*({NUMBER})\s*({UNIT})?\.?", re.I)
NAME_UNIT = re.compile(rf"[(\[,]\s*({UNIT})\s*[)\]]?\s*$", re.I)
BASIS = re.compile(rf"(?:\bper\b|\b/|^)\s*({NUMBER})\s*(ml|gms?|g)\b", re.I)
SERVE = re.compile(r"\bper\s+(?:serve|serving|portion|sachet|piece|biscuit)\b|\bserving\b", re.I)
SERVE_SIZE = re.compile(rf"\b(?:serving|serve|portion)\s+size\s*(?:is|of)?\s*[:–-]?\s*(?:approx\.?\s*)?(?:[^\d\n]{{0,24}}\()?({NUMBER})\s*(ml|gms?|g)\b", re.I)
BRACKET_SIZE = re.compile(rf"\(\s*(?:approx\.?\s*)?({NUMBER})\s*(ml|gms?|g)\s*\)", re.I)
# Amounts for the food made up with something else, such as "Per 40 g + 200 ml cow's milk".
PREPARED = re.compile(r"\+|\bwith\b|\bprepared\b|\breconstituted\b|\bas\s+consumed\b|\bmade\s+up\b", re.I)
AMOUNT = re.compile(rf"({NUMBER})\s*(ml|gms?|g)\b", re.I)
INLINE = re.compile(rf"(?:^|\n)[ \t]*(per\s+(?:{NUMBER})\s*(?:ml|gms?|g)\b[^:\n]{{0,20}}):(.+?)(?=\n\s*\n|\Z)", re.I | re.S)
INLINE_ITEM = re.compile(rf"(.+?)\s*[:–-]?\s*((?:<|less than|not more than|nmt|upto|up to|≤)?\s*(?:{NUMBER})\s*(?:{UNIT})?)\.?", re.I | re.S)
PACK_WORDS = r"nett?[\s.-]*(?:wt|weight|qty|quantity|vol|volume|contents?|mass)|n\.\s?w|pack\s+size"
PACK_START = re.compile(rf"\b(?:{PACK_WORDS})\b", re.I)
PACK_UNIT = r"kgs?|gms?|grams?|g|ml|millilitres?|litres?|liters?|ltrs?|l"
PACK_AMOUNT = re.compile(rf"(?:(\d+)\s*[x×]\s*)?({NUMBER})\s*({PACK_UNIT})\b", re.I)
# "Weight: 200 g" without the word "net". The amount must follow at once, so other uses of these words don't count.
PLAIN_PACK = re.compile(rf"(?:(?:total|pack(?:et|age)?|product)\s+)?(?:weight|wt|quantity|qty|volume|vol|contents?)\b[\s.:–-]*(?={PACK_AMOUNT.pattern})", re.I)
# A line holding only an amount, such as "200 g" or "200g ℮".
BARE_PACK = re.compile(rf"(?:{PACK_AMOUNT.pattern})[\s.]*(?:℮|e\b|only|pack|packet|pouch|tin|can|jar|bottle)?[\s.]*", re.I)
CODE = re.compile(r"(?<![\d.])(\d{3,4}[a-f]?(?:\s?\((?:i|ii|iii|iv|v|vi|vii|viii|ix|x)\))?)(?!\s*(?:%|g\b|mg\b|ml\b|\d|\.\d))", re.I)
STOP = re.compile(
    rf"^(?:{PACK_WORDS}|allerg|contains\b|may\s+contain|nutrition|storage|store\b|keep\b|best\s+(?:before|by)|use\s+(?:by|before)|exp(?:iry|\b)|ub[db]\b|bb[de]?\b|"
    r"mfg|mfd|pkd|manufactur|marketed|packed|packaged|imported|customer|consumer|address|batch|lot\b|m\.?r\.?p|fssai|"
    r"lic\b|date\b|directions?|how\s+to|usage|instructions?|warning|serving|for\s+feedback|country\s+of)", re.I)

# Who packed the food and where. These words can follow the ingredients on the same line.
_MAKER = r"(?:manufactured|mfg|mfd|packed|packaged|pkd|marketed|mktd|mkt|imported|distributed|produced|processed)"
MAKER = re.compile(
    rf"\b(?:{_MAKER}\.?(?:\s*(?:&|and|/|,)\s*{_MAKER}\.?)*\s*(?:by\b|for\b|at\b(?!\s+an?\b)|$)|(?:packer|manufacturer|importer|marketer|distributor)(?:'?s)?\b"
    r"|names?\s*(?:&|and)\s*(?:complete\s+)?address|(?:regd|registered|corporate|head)\b\.?\s*(?:&\s*\w+\s*)?(?:office|off\b)"
    r"|(?:customer|consumer)\s+(?:care|complaints?|cell|service|support)|fssai|lic(?:ence|ense)?\b\.?\s*no)", re.I)
# Signs that a line is an address or contact line, even without a heading.
ADDRESS = re.compile(
    r"\b(?:pvt|private)\b\.?\s*(?:ltd|limited)\b|[-–]\s*\d{3}\s?\d{3}\b|\bpin\s*(?:code)?\s*[:.–-]?\s*\d{3}\s?\d{3}\b|\S@\S+\.\w|\bwww\.|\bhttps?:"
    r"|\b(?:plot|survey|sy|door|shed|gat|khasra)\s*\.?\s*nos?\b|\b(?:industrial|indl)\.?\s+(?:area|estate)\b|\b(?:toll\s*free|e-?mail|tel|phone|mobile)\s*(?:no)?\.?\s*:", re.I)

# "Nutrition information (per 100 g)" printed over a table instead of inside it.
OVER_TABLE = re.compile(r"^\W*(?:nutrition|per\b|approx|typical|average|amount|values?\b)", re.I)
# An allergen statement that follows the ingredients on the same line. "Contains permitted colours" is still an ingredient.
AFTER_LIST = re.compile(r"(?<=[.;)\]])\s*(?=(?:allerg\w*\s|may\s+(?:also\s+)?contain\b|contains?\b(?!\s*:?\s*(?:permitted|added|no\b|less\b|not\b|approved|class)))(.*))", re.I | re.S)
ALLERGEN_START = re.compile(r"(?=\b(?:allerg\w*|may\s+(?:also\s+)?contain|contains)\b)", re.I)

NAMES = {
    "energy": "energy", "energy value": "energy", "calories": "energy", "calorific value": "energy",
    "total sugars": "totalSugars", "total sugar": "totalSugars", "sugars": "totalSugars", "sugar": "totalSugars",
    "added sugars": "addedSugars", "added sugar": "addedSugars",
    "carbohydrates": "carbohydrate", "carbohydrate": "carbohydrate", "total carbohydrate": "carbohydrate",
    "total carbohydrates": "carbohydrate", "protein": "protein", "proteins": "protein",
    "total fat": "fat", "fat": "fat", "total fats": "fat", "fats": "fat", "sodium": "sodium",
    "saturated fat": "saturatedFat", "saturated fats": "saturatedFat", "saturated fatty acids": "saturatedFat",
    "saturates": "saturatedFat", "trans fat": "transFat", "trans fats": "transFat", "trans fatty acids": "transFat",
    "dietary fibre": "fiber", "dietary fiber": "fiber", "fibre": "fiber", "fiber": "fiber",
    "total dietary fibre": "fiber", "salt": "salt", "cholesterol": "cholesterol",
}

ALLERGENS = {
    "a_milk": ("milk", "milk solids", "whey", "casein", "caseinate", "butter", "ghee", "cheese", "curd", "cream", "lactose"),
    "a_peanut": ("peanut", "peanuts", "groundnut", "groundnuts"),
    "a_tree_nut": ("tree nut", "tree nuts", "almond", "almonds", "cashew", "cashews", "cashewnut", "cashewnuts", "walnut",
                   "walnuts", "pistachio", "pistachios", "hazelnut", "hazelnuts"),
    "a_nut_unspecified": ("nut", "nuts"),
    "a_soy": ("soy", "soya", "soybean", "soybeans", "soyabean", "soyabeans"),
    "a_gluten": ("gluten", "wheat", "maida", "atta", "rye", "barley", "oats", "oat", "spelt", "semolina", "suji"),
    "a_egg": ("egg", "eggs", "albumen"),
    "a_fish": ("fish",),
    "a_crustacean": ("crustacean", "crustaceans", "prawn", "prawns", "shrimp", "crab", "lobster"),
    "a_sulphite": ("sulphite", "sulphites", "sulfite", "sulfites", "metabisulphite", "sulphur dioxide"),
}
# Phrases that contain an allergen word without being a source of that allergen.
NOT_ALLERGEN = re.compile(
    r"\b(?:(?:cocoa|peanut|groundnut|almond|cashew|shea|nut)\s+butter|cream\s+of\s+tartar|(?:coconut|soya?|almond|oat|cashew|rice)\s+(?:milk|cream)"
    r"|tree\s+nuts?|butter\s*fruit|milk[- ]free|gluten[- ]free|nut[- ]free|egg[- ]?less)\b", re.I)
KEEP = {"peanut butter": "peanut", "groundnut butter": "groundnut", "almond butter": "almond", "cashew butter": "cashew",
        "nut butter": "nut", "almond milk": "almond", "cashew milk": "cashew", "soy milk": "soy", "soya milk": "soya",
        "oat milk": "oat", "almond cream": "almond", "cashew cream": "cashew", "soy cream": "soy", "soya cream": "soya",
        "oat cream": "oat", "tree nut": "treenut", "tree nuts": "treenut"}


def allergens_in(text):
    """Return {allergen id: matched word} for whole-word matches."""
    plain = NOT_ALLERGEN.sub(lambda m: KEEP.get(" ".join(m[0].lower().split()), " "), text)
    found = {}
    for key, words in ALLERGENS.items():
        for word in sorted((*words, *(("treenut",) if key == "a_tree_nut" else ())), key=len, reverse=True):
            if match := re.search(rf"\b{re.escape(word)}\b", plain, re.I):
                found[key] = "tree nut" if word == "treenut" else match[0]
                break
    if "a_sulphite" not in found and any(re.fullmatch(r"22[0-8]", code) for code in codes_in(text)):
        found["a_sulphite"] = next(c for c in codes_in(text) if re.fullmatch(r"22[0-8]", c))
    return found


def codes_in(text):
    """Additive codes, only where the text marks them as codes or lists them in brackets."""
    found = []
    for match in CODE.finditer(text):
        before = text[:match.start()]
        marked = re.search(r"(?:\bins|\be)[\s.:-]*(?:no\.?\s*)?(?:\d{3,4}[a-f]?(?:\s?\([ivx]+\))?\s*(?:,|&|and|/)\s*)*(?:ins|e)?[\s-]*$", before, re.I)
        inside = before.count("(") + before.count("[") > before.count(")") + before.count("]")
        if marked or inside:
            code = re.sub(r"\s", "", match[1].lower())
            if code not in found:
                found.append(code)
    return found


def decimal(text):
    return Decimal(text.replace(",", ""))


def plain_number(value):
    value = value if isinstance(value, Decimal) else decimal(value)
    return format(value, "f")


def split_items(text):
    """Split at commas and semicolons outside brackets."""
    parts, depth, current = [], 0, ""
    for index, char in enumerate(text):
        if char in "([{":
            depth += 1
        elif char in ")]}":
            depth = max(0, depth - 1)
        between_digits = char == "," and index and text[index - 1].isdigit() and text[index + 1:index + 4].isdigit()
        if char in ",;" and depth == 0 and not between_digits:
            parts.append(current)
            current = ""
        else:
            current += char
    parts.append(current)
    return [clean for part in parts if (clean := part.strip(" .\t\n"))]


def ingredient_items(facts):
    items = []
    for fact in facts:
        if fact["type"] != "ingredients":
            continue
        for text in split_items(fact["value"]):
            parent = {"id": f"i{len(items) + 1}", "text": text, "codes": codes_in(text), "factId": fact["id"], "parentId": None}
            items.append(parent)
            inner = re.search(r"[(\[](.*)[)\]]", text, re.S)
            for child in split_items(inner[1]) if inner else []:
                # A bracket holding only codes or a percentage describes its parent.
                words = re.sub(r"\b(?:ins|e|no)\b|[\d.%()\[\]ivx,&\s-]", "", child, flags=re.I)
                if len(words) > 2:
                    items.append({"id": f"i{len(items) + 1}", "text": child, "codes": codes_in(child) or
                                  codes_in(f"({child})"), "factId": fact["id"], "parentId": parent["id"]})
    return items


def _before_address(line):
    """Split a line of ingredients from a packer or address after it. The second part is empty if there is none."""
    if maker := MAKER.search(line):
        # An open bracket, such as "Spices (packed by hand", belongs to the ingredient.
        if not _open(line[:maker.start()].rstrip(" ,;&")):
            return line[:maker.start()].rstrip(" *•|-–"), line[maker.start():]
    if (dates := DATE_START.search(line)) and dates.start() and not _open(line[:dates.start()].rstrip(" ,;&")):
        return line[:dates.start()].rstrip(" *•|-–"), line[dates.start():]
    if address := ADDRESS.search(line):
        stop = line.rfind(". ", 0, address.start())
        return (line[:stop + 1], line[stop + 2:].strip()) if stop > 0 else ("", line)
    return line, ""


DIET_CLAIM = re.compile(r"^[\W\d]*(?:(?:pure|suitable\s+for|a)\s+)*(non[\s-]*)?(?:veg|vegetarians?)(?:\s+(?:food|product|logo|symbol|mark))?[\W\d]*$", re.I)


def add_mark(facts, panel, mark):
    """Record a printed vegetarian or non-vegetarian mark that was seen in the photo."""
    kind, region = mark
    facts.append({"id": f"{panel}:mark", "type": "diet", "diet": kind, "seen": "mark", "panelId": panel,
                  "original": "Green vegetarian mark" if kind == "veg" else "Brown non-vegetarian mark",
                  "sourceIds": [f"{panel}:mark"], "status": "readable", "region": list(region)})


def _packer(line):
    """Whether a line starts the packer's details. A bare "Mfd" is usually a date heading."""
    return bool(ADDRESS.search(line) or (MAKER.match(line) and not re.fullmatch(rf"{_MAKER}\.?", line, re.I)))


def maker_lines(facts, limit=8):
    """Who made or packed the food, exactly as printed. An address continues for a few lines below its heading."""
    found, left = [], 0
    for fact in facts:
        line = " ".join(fact["original"].split())
        if fact["type"] != "text":
            left = 0
        elif _packer(line):
            left = 3
        elif left and not STOP.match(line) and not re.match(r"[^:]{2,30}:", line) and not re.match(r"m\.?r\.?p|rs\b|₹", line, re.I):
            left -= 1
        else:
            left = 0
        if left and len(line) <= 200 and line not in [text for _, text in found]:
            found.append((fact["id"], line))
    return found[:limit]


def detail_lines(facts, limit=12):
    """What a label without ingredients or nutrition says, such as a rice bag, leaving out the packer's address."""
    if any(f["type"] in {"ingredients", "nutrient", "nutrient_fragment"} for f in facts):
        return []
    found, skipping = [], False
    for fact in facts:
        if fact["type"] not in {"text", "pack", "pack_unclear", "other"}:
            continue
        line = " ".join(fact["original"].split())
        if _packer(line):
            skipping = True
        elif skipping and (fact["type"] != "text" or STOP.match(line) or re.match(r"[^:]{2,30}:", line)):
            skipping = False
        if not skipping and re.search(r"[^\W\d_]{2}", line) and len(line) <= 160 and line not in [text for _, text in found]:
            found.append((fact["id"], line))
    return found[:limit]


def _continues(text, previous, block):
    if STOP.match(block.text.strip(" *•|-–\n")):
        return False
    if previous and previous.region and block.region:
        left, top, right, bottom = previous.region
        lines = max(1, previous.text.count("\n") + 1)
        gap = block.region[1] - bottom
        overlap = min(right, block.region[2]) - max(left, block.region[0])
        return -(bottom - top) <= gap <= 1.5 * (bottom - top) / lines and overlap > 0
    return _open(text)


def _open(text):
    return text.rstrip().endswith((",", ";", "&", " and")) or text.count("(") > text.count(")") or text.count("[") > text.count("]")


DECLARATION = re.compile(r"\b(may\s+(?:also\s+)?contain|contains?)\b\s*:?\s*(?:traces?\s+of\s+)?", re.I)


def _declarations(line):
    """Split 'CONTAINS A. MAY CONTAIN B' into qualified parts, or return nothing for other text."""
    start = re.match(r"^(?:allerg\w*\s*(?:advice|information|info|declaration|warning|statement)?\s*[:–-]?\s*)?(?=(?:may\s+(?:also\s+)?contain|contains?)\b)", line, re.I)
    if not start:
        return []
    marks = list(DECLARATION.finditer(line))
    parts = []
    for index, mark in enumerate(marks):
        end = marks[index + 1].start() if index + 1 < len(marks) else len(line)
        value = re.sub(r"[\s.,;]*(?:\band)?[\s.,;]*$", "", line[mark.end():end], flags=re.I)
        if value:
            parts.append(("mayContain" if mark[1].lower().startswith("may") else "contains", value,
                          line[mark.start():end].strip()))
    return parts


def _pack(line):
    """Return (quantity, unit), None for an unclear pack size, or False if the line has none."""
    if start := PACK_START.search(line):
        after = line[start.end():]
        return _size(after, PACK_AMOUNT.search(after)) if PACK_AMOUNT.search(after) else _size(line, PACK_AMOUNT.match(line))
    if start := PLAIN_PACK.match(line):
        return _size(line, PACK_AMOUNT.match(line, start.end()))
    return False


def _size(rest, match):
    if not match:
        return False
    if re.search(rf"(?:\+|extra|free)", rest[match.end():], re.I):
        return None
    amount, unit = decimal(match[2]) * int(match[1] or 1), match[3].lower()
    if unit.startswith("kg"):
        return amount * 1000, "g"
    if unit.startswith("l"):
        return amount * 1000, "ml"
    return amount, "ml" if unit.startswith("m") else "g"


def _bare_pack(lines, index):
    """The size on a line that holds only an amount, unless it could be a nutrient's amount."""
    match = BARE_PACK.fullmatch(lines[index])
    if not match or any(_name(re.sub(rf"[\s:–-]*(?:{MEASURE.pattern})$", "", line, flags=re.I))[0] for line in lines[max(0, index - 1):index + 2]):
        return None
    size = _size(lines[index], match)
    whole = size and size[0] >= 10 and size[0] == size[0].to_integral_value()
    return size if whole else None


def _infer_pack(facts, bare, serve_size):
    """With no labelled size, accept a lone amount if it is the only one and is not a serving or a table's basis."""
    if any(f["type"] in {"pack", "pack_unclear"} for f in facts):
        return
    known = {(Decimal(f["basisQuantity"]), f["basisUnit"]) for f in facts if f["type"] == "nutrient" and f["basisQuantity"]}
    if serve_size:
        known.add((Decimal(serve_size[0]), serve_size[1]))
    found = {size: fact_id for fact_id, size in reversed(bare) if size not in known}
    if len(found) == 1:
        (quantity, unit), fact_id = next(iter(found.items()))
        next(f for f in facts if f["id"] == fact_id).update(type="pack", quantity=plain_number(quantity), unit=unit, inferred=True)


def _prepared(cell):
    """Whether a column covers more than the food in the pack, such as cereal plus milk."""
    kinds = {_basis_unit(match[2]) for match in AMOUNT.finditer(cell)}
    return bool(PREPARED.search(cell)) or len(kinds) > 1


def _heading(cell, serve_size):
    """Describe a column heading: its basis, or None if it is not an amount column."""
    if "%" in cell or re.search(r"\brda\b|\bdv\b", cell, re.I) or _prepared(cell):
        return None
    if SERVE.search(cell):
        size = BRACKET_SIZE.search(cell) or BASIS.search(cell)
        if size:
            return {"basisKind": "serve", "basisQuantity": plain_number(size[1]), "basisUnit": _basis_unit(size[2])}
        if serve_size:
            return {"basisKind": "serve", "basisQuantity": serve_size[0], "basisUnit": serve_size[1], "extra": serve_size[2]}
        return {"basisKind": "serve", "basisQuantity": None, "basisUnit": None}
    if match := BASIS.search(cell.strip()):
        if decimal(match[1]) > 0:
            return {"basisKind": "quantity", "basisQuantity": plain_number(match[1]), "basisUnit": _basis_unit(match[2])}
    return None


def _basis_unit(unit):
    return "ml" if unit.lower() == "ml" else "g"


def _name(cell):
    unit = NAME_UNIT.search(cell)
    name = cell[:unit.start()] if unit else cell
    name = re.sub(r"[*†#:~^]|\(.*?\)", " ", name).strip(" -–•.").lower()
    name = " ".join(re.sub(r"^(?:of\s+which|out\s+of\s+which|which)\s*[-–:]?\s*", "", name).split()).strip(" -–")
    return NAMES.get(name), UNITS[unit[1].lower()] if unit else None


def read_facts(label: Label, panel: str) -> list[dict]:
    facts = []

    def add(kind, original, source, region=None, status="readable", **fields):
        facts.append({"id": f"{panel}:{len(facts)}", "type": kind, "original": original, "panelId": panel,
                      "sourceIds": source, "status": status, "region": list(region) if region else None, **fields})

    serve_size = None
    for index, block in enumerate(label.blocks):
        if match := SERVE_SIZE.search(block.text):
            serve_size = (plain_number(match[1]), _basis_unit(match[2]), f"{panel}:b{index}")
            break

    ingredients = None  # the open ingredients list, while it may still continue
    pack_label = None  # a "Net Weight" line whose amount may be on the next line
    bare = []  # (fact ID, size) for lines that hold only an amount

    def close():
        nonlocal ingredients
        if ingredients and ingredients["text"].strip(" .,"):
            text = " ".join(ingredients["text"].split())
            add("ingredients", ingredients["original"], ingredients["source"], ingredients["region"],
                value=text.rstrip(" .,;"), incomplete=_open(text))
        ingredients = None

    for index, block in enumerate(label.blocks):
        source = f"{panel}:b{index}"
        _read_inline(block, source, add)
        if ingredients and not _continues(ingredients["text"], ingredients["last"], block):
            if ingredients["text"].strip():
                close()
        lines = [piece.strip() for piece in block.text.splitlines() if piece.strip()]
        for line_index, line in enumerate(lines):
            waiting, pack_label = pack_label, None
            if waiting and (size := _size(line, PACK_AMOUNT.match(line))) is not False:
                original, sources, region = f"{waiting[0]} {line}", list(dict.fromkeys([waiting[1], source])), _union(waiting[2], block.region)
                if size:
                    add("pack", original, sources, region, quantity=plain_number(size[0]), unit=size[1])
                else:
                    add("pack_unclear", original, sources, region, "unreadable")
                continue
            heading = r"^(?:list\s+of\s+)?ingredients?(?:\s+list)?\s*(?:[:–-]\s*(.*)|$)"
            address = False
            if ingredients is not None or re.match(heading, line, re.I):
                kept, rest = _before_address(line)
                address = bool(rest) and not kept
                if rest:
                    # What follows is read next, as lines of its own. An allergen warning after an address must not be lost.
                    pieces = [piece.strip() for piece in ALLERGEN_START.split(rest, maxsplit=1) if piece.strip()]
                    lines[line_index:line_index + 1] = [kept, *pieces] if kept else pieces
                    line = lines[line_index]
            if ingredients is not None or re.match(heading, line, re.I):
                warning = AFTER_LIST.search(line)
                if warning and allergens_in(warning[1]) and not _open(line[:warning.start()]):
                    lines[line_index:line_index + 1] = [line[:warning.start()], line[warning.end():]]
                    line = lines[line_index]
            lone = _bare_pack(lines, line_index)
            start = re.match(heading, line, re.I)
            if start:
                close()
                ingredients = {"text": start[1] or "", "original": line, "source": [source], "region": block.region, "last": block}
                continue
            ends = address or is_date_line(line) or STOP.match(line.lstrip(" *•|-–")) or PLAIN_PACK.match(line) or (lone and not _open(ingredients["text"] if ingredients else ""))
            if ingredients is not None and not ends:
                ingredients["text"] += (" " if ingredients["text"] else "") + line
                ingredients["original"] += "\n" + line
                ingredients["last"] = block
                if source not in ingredients["source"]:
                    ingredients["source"].append(source)
                    ingredients["region"] = _union(ingredients["region"], block.region)
                continue
            close()
            if parts := _declarations(line):
                for qualifier, value, original in parts:
                    add("declaration", original, [source], block.region, value=value, qualifier=qualifier,
                        allergens=list(allergens_in(value)))
            elif (pack := _pack(line)) is not False:
                if pack:
                    add("pack", line, [source], block.region, quantity=plain_number(pack[0]), unit=pack[1])
                else:
                    add("pack_unclear", line, [source], block.region, "unreadable")
            else:
                if claim := DIET_CLAIM.match(line):
                    add("diet", line, [source], block.region, diet="nonveg" if claim[1] else "veg", seen="words")
                else:
                    add("text", line, [source], block.region)
                if lone:
                    bare.append((facts[-1]["id"], lone))
                if PACK_START.search(line):
                    pack_label = (line, source, block.region)
    close()

    for table_index, table in enumerate(label.tables):
        over = None if table.title else _over_table(label, table)
        if over is not None:
            table = replace(table, title=" ".join(label.blocks[over].text.split()))
        _read_table(table, f"{panel}:t{table_index}", serve_size, add, None if over is None else f"{panel}:b{over}")
    for fact in facts:
        if fact["type"] == "other" and (size := _pack(fact["original"].replace(" · ", " "))):
            fact.update(type="pack", quantity=plain_number(size[0]), unit=size[1])
    _infer_pack(facts, bare, serve_size)
    _reject_disagreements(facts)
    return facts


def _over_table(label, table):
    """The block printed over a table that says what its amounts are for, or None if that is not certain."""
    found = []
    for index, block in enumerate(label.blocks):
        text = " ".join(block.text.split())
        if len(text) > 90 or not OVER_TABLE.match(text) or _prepared(text):
            continue
        if len(BASIS.findall(text)) + len(SERVE.findall(text)) != 1 and not re.search(r"\bper\s+serv\w*\s*\(", text, re.I):
            continue  # two bases, so it is not clear which one a column has
        if len(BASIS.findall(text)) > 1:
            continue
        if block.region and table.region:
            left, top, right, bottom = table.region
            gap = top - block.region[3]
            if not (-.02 <= gap <= .06 and min(right, block.region[2]) > max(left, block.region[0])):
                continue
        elif len(label.tables) != 1:
            continue
        found.append(index)
    return found[0] if len(found) == 1 else None


def _read_inline(block, source, add):
    """Read a sentence such as 'Per 100 g: Energy (kcal) 406, Protein (g) 8.3'."""
    for match in INLINE.finditer(block.text):
        heading = _heading(match[1], None)
        if not heading or heading["basisKind"] != "quantity":
            continue
        for item in split_items(" ".join(match[2].split())):
            part = INLINE_ITEM.fullmatch(item)
            nutrient, name_unit = _name(part[1]) if part else (None, None)
            measure = MEASURE.fullmatch(part[2].strip()) if nutrient else None
            unit = UNITS[measure[3].lower()] if measure and measure[3] else name_unit
            if not measure or not unit or (name_unit and unit != name_unit):
                continue
            limit = (measure[1] or "").lower()
            add("nutrient", f"{item} · {match[1].strip()}", [source], block.region, nutrientId=nutrient,
                amount=plain_number(measure[2]), unit=unit,
                comparison="lessThan" if limit in ("<", "less than") else "atMost" if limit else None, **heading)


def _reject_disagreements(facts):
    """Per-serving and per-100 amounts describe the same food. If they disagree, one was misread and we can't tell which."""
    exact = [f for f in facts if f["type"] == "nutrient" and f["basisQuantity"] and not f["comparison"]]
    wrong = []
    for serve in (f for f in exact if f["basisKind"] == "serve"):
        for other in (f for f in exact if f["basisKind"] == "quantity"):
            if (serve["nutrientId"], serve["unit"], serve["basisUnit"]) != (other["nutrientId"], other["unit"], other["basisUnit"]):
                continue
            scale = decimal(other["basisQuantity"]) / decimal(serve["basisQuantity"])
            expected, printed = decimal(serve["amount"]) * scale, decimal(other["amount"])
            # Allow for rounding of both printed numbers, plus a little for "approximate" labels.
            slack = _step(serve["amount"]) * scale + _step(other["amount"]) + max(expected, printed) / 10
            if abs(expected - printed) > slack:
                wrong += [serve, other]
    for fact in wrong:
        fact.update(type="nutrient_fragment", status="unreadable")


def _step(amount):
    return Decimal(1).scaleb(decimal(amount).as_tuple().exponent)


def _union(a, b):
    return (min(a[0], b[0]), min(a[1], b[1]), max(a[2], b[2]), max(a[3], b[3])) if a and b else a or b


def _read_table(table, prefix, serve_size, add, title_source=None):
    headings, percent = {}, set()  # percent also holds columns for the food made up with milk or water
    unsure = dict(table.merged)
    title_basis = _heading(table.title, serve_size) if table.title else None
    for row_index, cells in enumerate(table.rows):
        row = f"{prefix}r{row_index}"
        text = " · ".join(cell for cell in cells if cell)
        if not text:
            continue
        nutrient, name_unit = _name(cells[0])
        basis_cells = {column: _heading(cell, serve_size) for column, cell in enumerate(cells)}
        has_amounts = any(MEASURE.fullmatch(cell.strip()) for cell in cells[1:])
        if not nutrient and not has_amounts:
            percent |= {column for column, cell in enumerate(cells) if column and ("%" in cell or re.search(r"\brda\b", cell, re.I) or _prepared(cell))}
            found = {column: heading | {"cell": f"{row}c{column}", "text": cells[column]}
                     for column, heading in basis_cells.items() if heading}
            if 0 in found and len(found) == 1 and len(cells) == 2:
                # "Nutrition per 100 g | Amount" puts the basis over the name column.
                found = {1: found[0]}
            else:
                found.pop(0, None)
            headings |= found
            if not found and len(cells) > 1 and len(text) > 2 and (row_index or DATE_START.search(text)):
                add("other", text, [f"{row}c0"], table.region)
            continue
        if not headings and title_basis:
            columns = [c for c in range(1, len(cells)) if c not in percent]
            if len(columns) == 1:
                headings[columns[0]] = title_basis | {"cell": title_source or f"{prefix}title", "text": table.title}
        if not nutrient:
            add("other", text, [f"{row}c0"], table.region)
            continue
        kept = False
        for column, cell in enumerate(cells[1:], 1):
            value = cell.strip().rstrip("*†#")
            if column in percent or "%" in value or not value or value in "-–—":
                continue
            source = [f"{row}c0", f"{row}c{column}"]
            match = MEASURE.fullmatch(value)
            heading = headings.get(column)
            unit = UNITS[match[3].lower()] if match and match[3] else name_unit
            clash = match and match[3] and name_unit and UNITS[match[3].lower()] != name_unit
            if not match or not unit or clash or not heading or column >= unsure.get(row_index, len(cells)):
                add("nutrient_fragment", f"{cells[0]} · {cell}", source, table.region, "unreadable", nutrientId=nutrient)
                kept = True
                continue
            limit = (match[1] or "").lower()
            comparison = "lessThan" if limit in ("<", "less than") else "atMost" if limit else None
            extra = [heading["extra"]] if heading.get("extra") else []
            add("nutrient", f"{cells[0]} · {cell} · {heading['text']}", [*source, heading["cell"], *extra], table.region,
                nutrientId=nutrient, amount=plain_number(match[2]), unit=unit, comparison=comparison,
                basisKind=heading["basisKind"], basisQuantity=heading["basisQuantity"], basisUnit=heading["basisUnit"])
            kept = True
        if not kept:
            add("nutrient_fragment", text, [f"{row}c0"], table.region, "unreadable", nutrientId=nutrient)


def display_decimal(value: Decimal, comparison=None) -> str:
    step = Decimal("0.01")
    if comparison:
        rounded = value.quantize(step, rounding=ROUND_CEILING)
        return ("<" if comparison == "lessThan" else "≤") + format(rounded.normalize(), "f")
    rounded = value.quantize(step, rounding=ROUND_HALF_UP)
    if value > 0 and rounded == 0:
        return "<0.01"
    return format(rounded.normalize(), "f")


def preferred(facts):
    """One fact per nutrient and unit: the per-quantity column if printed, otherwise the serving column."""
    chosen = {}
    for fact in facts:
        if fact["type"] == "nutrient" and fact["basisQuantity"]:
            key = (fact["nutrientId"], fact["unit"], fact["basisUnit"])
            if key not in chosen or (chosen[key]["basisKind"] == "serve" and fact["basisKind"] == "quantity"):
                chosen[key] = fact
    return list(chosen.values())


def calculate(facts, quantity, unit):
    results = []
    for fact in preferred(facts):
        if fact["basisUnit"] != unit:
            continue
        amount = Decimal(fact["amount"]) * quantity / Decimal(fact["basisQuantity"])
        results.append({"id": fact["id"], "nutrientId": fact["nutrientId"], "operation": "scale",
                        "inputFactIds": [fact["id"]], "quantity": str(quantity), "quantityUnit": unit,
                        "amount": format(amount, "f"), "comparison": fact.get("comparison"),
                        "displayAmount": display_decimal(amount, fact.get("comparison")), "unit": fact["unit"]})
    return results


def distinct_facts(facts, selections):
    groups = {}
    labelled = any(f["type"] == "pack" and not f.get("inferred") for f in facts)
    for fact in facts:
        if labelled and fact.get("inferred"):
            continue  # another photo gave the labelled size
        if fact["type"] == "nutrient":
            basis = Decimal(fact["basisQuantity"]) if fact["basisQuantity"] else None
            key = ("nutrient", fact["nutrientId"], fact["unit"], fact["basisKind"], basis, fact["basisUnit"])
        elif fact["type"] == "pack":
            key = ("pack", fact["unit"])
        else:
            key = (fact["type"], fact["original"])
        groups.setdefault(key, []).append(fact)
    resolved, conflicts = [], []
    for group in groups.values():
        values = {(Decimal(f.get("amount", f.get("quantity", "0"))), f.get("comparison")) for f in group}
        if len(values) > 1:
            picked = next((f for f in group if f["id"] in selections), None)
            if picked:
                resolved.append(picked)
            else:
                conflicts.append(group)
        else:
            resolved.append(group[0])
    return resolved, conflicts
