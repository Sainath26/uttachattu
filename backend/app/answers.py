"""Turn a validated plan and label facts into fixed, reviewed sentences. No network calls, no model output."""

from decimal import Decimal, ROUND_HALF_UP
import json
from pathlib import Path
import re

from .dates import between, read_dates, today
from .domain import ALLERGENS, allergens_in, maker_lines, preferred
from .who import who_rows

LOCALES = ("en-IN", "ta-IN", "te-IN", "hi-IN", "kn-IN")
TEXT = {locale: json.loads((Path(__file__).parent / "text" / f"{locale}.json").read_text(encoding="utf-8")) for locale in LOCALES}

# The verb after a plural name or a list, such as "నువ్వులు ఉన్నాయి". Longer phrases come first.
PLURAL_ENDING = {"te-IN": "లు", "kn-IN": "ಗಳು", "ta-IN": "கள்"}
PLURAL_VERBS = {
    "te-IN": (("ఉంది. దాని", "ఉన్నాయి. వాటి"), ("ఉందని", "ఉన్నాయని"), ("ఉంది", "ఉన్నాయి"), ("వస్తుంది", "వస్తాయి"), ("లేబుల్‌లో ఉంది, కానీ దానికి", "లేబుల్‌లో ఉన్నాయి, కానీ వాటికి"),
              ("కనిపించలేదు. అంటే ఇందులో అది లేదని", "కనిపించలేదు. అంటే ఇందులో అవి లేవని")),
    "kn-IN": (("ಇದೆ. ಅದು", "ಇವೆ. ಅವು"), ("ಇದೆ", "ಇವೆ")),
    "ta-IN": (("உள்ளது", "உள்ளன"),),
    "hi-IN": (("हो सकता है", "हो सकते हैं"), ("है", "हैं")),
}


def is_plural(name, locale):
    bare = re.sub(r"\s*\([^()]*\)", "", name).strip(" .")
    english = re.search(r"[a-rt-z]s$", bare, re.I) and locale in PLURAL_ENDING
    return "," in bare or bool(english) or bare.endswith(PLURAL_ENDING.get(locale, "\0"))


def agree(text, names, locale):
    """Make the verb after each plural name plural."""
    for name in names:
        if is_plural(name, locale):
            for one, many in PLURAL_VERBS.get(locale, ()):
                if f"{name} {one}" in text:
                    text = text.replace(f"{name} {one}", f"{name} {many}")
                    break
    return text


INTENTS = ("health_condition", "nutrient_amount", "ingredient_purpose", "ingredient_present", "allergen", "label_info", "off_topic")
CONDITIONS = ("none", "diabetes", "high_blood_pressure", "allergy", "other")
NUTRIENTS = {"total_sugars": "totalSugars", "added_sugars": "addedSugars", "sodium": "sodium", "energy": "energy",
             "protein": "protein", "carbohydrate": "carbohydrate", "fat": "fat"}
PORTIONS = ("not_stated", "whole_pack", "half_pack", "quarter_pack", "amount")

SHARE = {"whole_pack": Decimal(1), "half_pack": Decimal("0.5"), "quarter_pack": Decimal("0.25")}
MIN_TEASPOON_GRAMS = Decimal(2)

SUGGESTIONS = {
    "sugar_pack": {"intent": "nutrient_amount", "condition": "none", "nutrients": ["total_sugars", "added_sugars"]},
    "diabetes": {"intent": "health_condition", "condition": "diabetes", "nutrients": []},
    "high_blood_pressure": {"intent": "health_condition", "condition": "high_blood_pressure", "nutrients": []},
    "allergens": {"intent": "allergen", "condition": "none", "nutrients": []},
    "dates": {"intent": "label_info", "condition": "none", "nutrients": []},
}

DIGITS = {ord(char): str(index % 10) for block in ("०१२३४५६७८९", "௦௧௨௩௪௫௬௭௮௯", "౦౧౨౩౪౫౬౭౮౯", "೦೧೨೩೪೫೬೭೮೯") for index, char in enumerate(block)}
AMOUNT = re.compile(
    r"(\d+(?:\.\d+)?)\s*(ml|millilit(?:er|re)s?|மில்லி|மி\.?லி|மிலி|మిల్లీ|మి\.?లీ|मिली|मि\.?ली|एमएल|எம்எல்|ఎంఎల్|ಮಿಲಿ|ಮಿಲೀ|ಮಿ\.?\s?ಲೀ|ಎಂಎಲ್"
    r"|grams?|gms?|g|கிராம்|గ్రాము|గ్రా|ग्राम|ग्रा|ಗ್ರಾ)", re.I)


def spoken_amount(text):
    """Read '30 ml' or '३० ग्राम' from a question. Milligrams are not a portion."""
    match = AMOUNT.search(text.translate(DIGITS))
    if not match:
        return None
    if re.match(r"ம்?கி|mg", match[2], re.I):
        return None
    unit = match[2].lower()
    volume = unit.startswith(("ml", "milli", "மி", "మి", "मि", "एम", "எம்", "ఎం", "ಮಿ", "ಎಂ"))
    if re.match(r"\s*(?:கி|గ్రా|ग्रा|ಗ್ರಾ)", text.translate(DIGITS)[match.end():]):
        return None  # a local word for milligram
    amount = Decimal(match[1])
    return (amount, "ml" if volume else "g") if 0 < amount <= 10000 else None


ENERGY_WORDS = re.compile(r"calor|energy|कैलोरी|ऊर्जा|கலோரி|ஆற்றல்|కేలరీ|క్యాలరీ|శక్తి|ಕ್ಯಾಲ|ಶಕ್ತಿ", re.I)
CARRIED = ("intent", "condition", "nutrients", "target")


def plan_schema(items):
    """The only values the model may return for this scan."""
    targets = ["none", "not_listed", *(item["id"] for item in items), *ALLERGENS]
    fields = {
        "intent": {"type": "string", "enum": list(INTENTS)},
        "condition": {"type": "string", "enum": list(CONDITIONS)},
        "nutrients": {"type": "array", "maxItems": 4, "items": {"type": "string", "enum": list(NUTRIENTS)}},
        "portion": {"type": "string", "enum": list(PORTIONS)},
        "target": {"type": "string", "enum": targets},
    }
    return {"type": "object", "additionalProperties": False, "required": list(fields), "properties": fields}


def names_no_topic(plan, question):
    """A portion with nothing else, such as "and in 50 g?". The model often guesses energy here."""
    if plan["portion"] == "not_stated":
        return False
    if plan["intent"] == "health_condition":
        return plan["condition"] == "none"
    if plan["intent"] == "nutrient_amount":
        return plan["nutrients"] in ([], ["energy"]) and not ENERGY_WORDS.search(question)
    return True


def check_plan(plan, items, previous=None, question=""):
    """Return a clean plan, or raise ValueError.

    The model never sees earlier questions. If this one gives only a portion, the previous topic is kept exactly.
    """
    fields = plan_schema(items)["properties"]
    if not isinstance(plan, dict) or set(plan) != set(fields):
        raise ValueError("fields")
    for name, rule in fields.items():
        value = plan[name]
        if name == "nutrients":
            if not isinstance(value, list) or len(value) > 4 or any(v not in NUTRIENTS for v in value):
                raise ValueError(name)
        elif not isinstance(value, str) or value not in rule["enum"]:
            raise ValueError(name)
    plan = dict(plan)
    if previous and names_no_topic(plan, question):
        plan |= {key: previous[key] for key in CARRIED}
    if plan["intent"] == "ingredient_present" and plan["target"] in ALLERGENS:
        plan["intent"] = "allergen"  # the same answer either way
    if plan["intent"] in {"nutrient_amount", "health_condition", "label_info", "off_topic"} and plan["target"] not in ALLERGENS:
        plan["target"] = "none"  # these answers don't use an ingredient
    return plan | {"nutrients": list(dict.fromkeys(plan["nutrients"]))}


def short_number(value):
    """Whole numbers from 10 up, one decimal below. Returns (text, whether rounding changed it)."""
    step = Decimal(1) if value >= 10 else Decimal("0.1")
    rounded = value.quantize(step, rounding=ROUND_HALF_UP)
    if rounded == 0 and value > 0:
        rounded = value.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP) or Decimal("0.01")
    text = format(rounded, "f")
    return (text.rstrip("0").rstrip(".") if "." in text else text), rounded != value


class Answer:
    def __init__(self, view, references, locale):
        self.view, self.references, self.locale = view, references, locale
        self.text = TEXT[locale]
        self.facts = {fact["nutrientId"]: fact for fact in reversed(self._ranked())}
        self.pack = next((f for f in view["facts"] if f["type"] == "pack"), None)
        self.sentences, self.used = [], {}
        self.portion = None

    def _ranked(self):
        facts = preferred(self.view["facts"])
        return sorted(facts, key=lambda f: (f["unit"] == "kJ", f["basisKind"] == "serve"))

    def say(self, template, origin, facts=(), references=(), **values):
        for reference in references:
            self.used[reference["id"]] = {"id": reference["id"], "title": reference["title"], "url": reference["url"]}
        text = self.text["templates"][template].format(**values)
        text = agree(text, [values[key] for key in ("ingredient", "allergen") if key in values], self.locale)
        self.sentences.append({"template": template, "text": text, "origin": origin,
                               "factIds": list(dict.fromkeys(facts)), "referenceIds": [r["id"] for r in references]})

    # Portions

    def measure(self, amount, unit):
        text, changed = short_number(amount)
        return f"{text} {self.text['units'][unit]}", changed

    def portion_name(self, portion):
        size = self.measure(portion["quantity"], portion["unit"])[0]
        if portion["kind"] in self.text["portions"]:
            return self.text["portions"][portion["kind"]].format(size=f" ({size})")
        return size

    def choose_portion(self, wanted, amount, previous):
        """Apply the five portion rules. The second value is True if the request could not be met."""
        pack = self.pack and (Decimal(self.pack["quantity"]), self.pack["unit"])
        if wanted == "amount" and amount:
            return {"kind": "amount", "quantity": amount[0], "unit": amount[1]}, False
        if wanted in SHARE:
            if pack:
                return {"kind": wanted, "quantity": pack[0] * SHARE[wanted], "unit": pack[1]}, False
            return self.printed_portion(), True
        if previous:
            return previous, False
        if pack:  # whatever its size, because the answer always names the amount
            return {"kind": "whole_pack", "quantity": pack[0], "unit": pack[1]}, False
        return self.printed_portion(serve_first=True), False

    def printed_portion(self, serve_first=False):
        facts = [f for f in self.view["facts"] if f["type"] == "nutrient" and f["basisQuantity"]]
        serve = next((f for f in facts if f["basisKind"] == "serve"), None)
        fact = (serve_first and serve) or next(iter(self.facts.values()), None)
        if not fact:
            return None
        kind = "serve" if fact["basisKind"] == "serve" else "basis"
        return {"kind": kind, "quantity": Decimal(fact["basisQuantity"]), "unit": fact["basisUnit"]}

    # Nutrients

    def nutrient(self, key, quiet=False):
        """State one amount. Returns (exact amount, fact) when it can be used for comparisons."""
        name = self.text["nutrients"][key]
        fact = self.facts.get(key)
        if any(f.get("nutrientId") == key for group in self.view["conflicts"] for f in group):
            if not quiet:
                ids = [f["id"] for group in self.view["conflicts"] for f in group if f.get("nutrientId") == key]
                self.say("conflict", "notice", ids, nutrient=name)
            return None
        if not fact:
            unread = next((f for f in self.view["facts"] if f.get("nutrientId") == key), None)
            if unread:
                self.say("unclear_amount", "notice", [unread["id"]], nutrient=name)
            elif not quiet:
                self.say("not_listed", "notice", nutrient=name)
            return None
        portion = self.portion
        if portion["unit"] != fact["basisUnit"]:
            portion = {"kind": "basis", "quantity": Decimal(fact["basisQuantity"]), "unit": fact["basisUnit"]}
            if not any(s["template"] == "cannot_scale" for s in self.sentences):
                self.say("cannot_scale", "notice", portion=self.portion_name(portion))
        amount = Decimal(fact["amount"]) * portion["quantity"] / Decimal(fact["basisQuantity"])
        text, changed = self.measure(amount, fact["unit"])
        style = fact.get("comparison") or ("about" if changed else None)
        value = self.text["values"][style].format(x=text) if style else text
        sources = [fact["id"]] + ([self.pack["id"]] if self.pack and portion["kind"] in SHARE else [])
        printed = portion["quantity"] == Decimal(fact["basisQuantity"])
        self.say("amount", "printed" if printed else "calculated", sources,
                 nutrient=name, portion=self.portion_name(portion), value=value)
        return None if fact.get("comparison") else (amount, fact, sources)

    def teaspoons(self, found):
        if found and found[1]["unit"] == "g" and found[0] >= MIN_TEASPOON_GRAMS:
            spoons = (found[0] * 12 / 50 * 2).quantize(Decimal(1), rounding=ROUND_HALF_UP) / 2
            self.say("teaspoons", "calculated", found[2], [self.references.guideline("teaspoon")], n=format(spoons.normalize(), "f"))

    def daily(self, found):
        guide = found and self.references.guideline(found[1]["nutrientId"])
        if guide and guide["unit"] == found[1]["unit"]:
            percent = (found[0] * 100 / Decimal(guide["amount"])).quantize(Decimal(1), rounding=ROUND_HALF_UP)
            amount = f"{int(guide['amount']):,} {self.text['units'][guide['unit']]}"
            self.say("daily", "calculated", found[2], [guide], percent=percent, reference=amount)

    def sugars(self):
        self.teaspoons(self.nutrient("totalSugars"))
        self.daily(self.nutrient("addedSugars"))

    # Allergens and ingredients

    def allergen(self, key):
        name = self.text["allergens"][key]
        related = {key} | ({"a_peanut", "a_tree_nut"} if key == "a_nut_unspecified" else set())
        declared = [f for f in self.view["facts"] if f["type"] == "declaration"]

        def printed(qualifier, wanted):
            return next((f for f in declared if f["qualifier"] == qualifier and wanted & set(f["allergens"])), None)

        if fact := printed("contains", related):
            return self.say("allergen_contains", "printed", [fact["id"]], allergen=name)
        for item in self.view["items"]:
            if related & set(allergens_in(item["text"])):
                return self.say("allergen_ingredient", "printed", [item["factId"]], ingredient=item["text"], allergen=name)
        nuts = {"a_nut_unspecified"} if key in {"a_peanut", "a_tree_nut"} else set()
        unnamed = nuts and printed("contains", nuts)
        if not unnamed and (fact := printed("mayContain", related)):
            return self.say("allergen_may", "printed", [fact["id"]], allergen=name)
        if fact := unnamed or (nuts and printed("mayContain", nuts)):
            return self.say("allergen_nut_type", "printed", [fact["id"]], printed=fact["original"], allergen=name)
        return self.say("allergen_not_found", "notice", allergen=name)

    def allergen_answer(self, keys):
        if not keys:
            self.say("ask_allergen", "notice")
            return "clarify"
        for key in keys:
            self.allergen(key)
        self.say("check_pack", "notice")
        return "answered"

    def purpose(self, target):
        item = next((i for i in self.view["items"] if i["id"] == target), None)
        if not item:
            self.say("not_in_text", "notice")
            return "not_on_label"
        entries = self.references.for_item(item, self.locale)
        for entry in entries:
            name = entry["name"] + (f" (INS {entry['code']})" if entry["code"] else "")
            self.say("explanation", "reference", [item["factId"]], [entry], ingredient=name, text=entry["text"])
            self.sentences[-1]["draft"] = entry["draft"]
        if not entries:
            self.say("no_explanation", "printed", [item["factId"]], ingredient=item["text"])
        return "answered" if entries else "not_on_label"

    def label_info(self):
        lines = [f for f in self.view["facts"] if f["type"] == "text" and re.search(
            r"best before|use by|expiry|mfg|mfd|pkd|manufactur|marketed|store|storage|keep|m\.?r\.?p|batch|refrigerat", f["original"], re.I)]
        for fact in lines[:3]:
            self.say("printed", "printed", [fact["id"]], printed=fact["original"])
        if not lines:
            self.say("not_in_text", "notice")
        return "answered" if lines else "not_on_label"


DIET_WORDS = re.compile(r"\bnon[\s-]*veg|\bveg(?:etarian|gie)?s?\b(?!\s+(?:oil|fat))|शाकाहार|मांसाहार|वेज(?!ि)|சைவ|வெஜ்|శాకాహార|మాంసాహార|వెజ్|ಸಸ್ಯಾಹಾರ|ಮಾಂಸಾಹಾರ|ವೆಜ್", re.I)
WHO_WORDS = re.compile(r"\bWHO\b(?=\s+(?:say|grade|group|advi|rat|info|limit|recommend))|\bgrades?\b|world\s+health|గ్రేడ్|ग्रेड|கிரேடு|ಗ್ರೇಡ್|డబ్ల్యూ\s?హెచ్|डब्ल्यू\s?एच|ಡಬ್ಲ್ಯೂ\s?ಎಚ್|டபிள்யூ\s?எச்", re.I)
DATE_WORDS = re.compile(r"\bexpir|\bbest\s+before|\buse\s+by\b|how\s+long|\bshelf\s+life|until\s+when|till\s+when|how\s+many\s+(?:days|months)|\bdates?\b(?!\s+(?:syrup|palm|fruit))"
                        r"|గడువు|ఎక్స్‌?పైరీ|ఎన్ని\s*(?:రోజు|నెల)|ఎప్పటి\s*వరకు|ఎంత\s*కాలం|एक्सपायर|कब\s*तक|कितने\s*(?:दिन|महीने)|காலாவதி|எவ்வளவு\s*நாள்|எத்தனை\s*(?:நாள்|மாத)|எப்போது\s*வரை"
                        r"|ಮುಕ್ತಾಯ|ಎಕ್ಸ್‌?ಪೈರಿ|ಎಷ್ಟು\s*(?:ದಿನ|ತಿಂಗಳು|ಕಾಲ)|ಯಾವಾಗಿನವರೆಗೆ", re.I)
MAKER_WORDS = re.compile(r"\bwho\s+(?:made|makes|packed|produced)|manufactur|\bmaker\b|\bcompany\b|\bbrand\b|\bpacke[dr]\s+by|\baddress\b|कंपनी|निर्माता|किसने|நிறுவன|தயாரித்த|தயாரிப்பாள|కంపెనీ|తయారీదారు|తయారు\s*చేసి|ಕಂಪನಿ|ತಯಾರಕ|ತಯಾರಿಸಿ", re.I)


def label_topic(plan, question):
    """A question about the vegetarian mark or the maker, which the planner has no separate intent for."""
    general = plan["intent"] in {"label_info", "off_topic"} or (
        plan["intent"] in {"ingredient_present", "ingredient_purpose", "health_condition"} and
        plan["target"] in {"none", "not_listed"} and plan["condition"] in {"none", "other"})
    if not general:
        return None
    if DATE_WORDS.search(question):
        return "date"
    return "diet" if DIET_WORDS.search(question) else "who" if WHO_WORDS.search(question) else "maker" if MAKER_WORDS.search(question) else None


def date_lines(facts, locale, now=None):
    """(sentences, fact IDs, whether anything was found) on how long the pack can be used, counted from today."""
    now = now or today()
    text, found = TEXT[locale]["dates"], read_dates(facts, now)

    def amount(count, unit):
        return text[unit][count != 1].format(n=count)

    def written(day, exact=True):
        return f"{day.day} {text['months'][day.month - 1]} {day.year}" if exact else f"{text['months'][day.month - 1]} {day.year}"

    status = found["status"]
    if status in {"missing", "unclear"}:
        return [text[status]], found["factIds"], status != "missing"
    if status == "lone":
        return [text["lone"].format(date=written(found["date"], found["exact"]))], found["factIds"], True
    if status == "lasts":
        return [text["lasts"].format(length=amount(found["count"], found["unit"]))], found["factIds"], True
    lines, end = [], found["date"]
    if status == "counted":
        lines.append(text["counted"].format(length=amount(found["count"], found["unit"]), made=written(found["made"], found["exact"]), date=written(end)))
    months, days = between(min(now, end), max(now, end))
    parts = [amount(months, "month")] * bool(months) + [amount(days, "day")] * bool(days)
    span = text["join"].format(a=parts[0], b=parts[1]) if len(parts) == 2 else "".join(parts)
    state = "today" if end == now else "left" if end > now else "passed"
    lines.append(agree(text[state].format(label=text[found["kind"]], date=written(end), span=span), [span], locale))
    if found["guessed"]:
        lines.append(text["guessed"])
    if state != "passed":
        lines.append(text["opened"])
    return lines, found["factIds"], True


def who_section(items, locale, translations=None):
    """The WHO groups for these ingredients, as rows to show and as sentences to read. None if WHO says nothing about them."""
    text = TEXT[locale]["who"]
    rows, silent = who_rows(items, translations)
    if not rows:
        return None
    for row in rows:
        row["note"] = text[row["advice"]] if row["advice"] else text["limit"].format(x=row["limit"]) if row["limit"] else ""
    groups = [{"group": group, "title": text[group], "rows": [row for row in rows if row["group"] == group]}
              for group in "ABC" if any(row["group"] == group for row in rows)]
    lines = [f"{part['group']}. {part['title']}: " + "; ".join(row["name"] + (f", {row['note']}" if row["note"] else "") for row in part["rows"]) + "."
             for part in groups]
    return {"groups": groups, "about": text["about"], "rest": text["rest"].format(n=silent) if silent else "", "lines": lines}


def diet_lines(facts, locale):
    """(sentence, fact IDs) for the vegetarian mark or wording. Only what is printed, never a guess from ingredients."""
    text, found = TEXT[locale]["diet"], [f for f in facts if f["type"] == "diet"]
    if len({f["diet"] for f in found}) > 1:
        return text["unclear"], [f["id"] for f in found]
    if mark := next((f for f in found if f["seen"] == "mark"), None):
        return text[mark["diet"]], [mark["id"]]
    if found:
        return TEXT[locale]["templates"]["printed"].format(printed=found[0]["original"]), [found[0]["id"]]
    return text["missing"], []


def build(plan, view, references, locale, *, profile=None, amount=None, previous=None, show_all_allergens=False, topic=None):
    """Compose the answer. `view` holds facts, conflicts, items and partial for the current scan."""
    answer = Answer(view, references, locale)
    profile = profile or {"conditions": [], "allergens": []}
    intent, target = plan["intent"], plan["target"]
    conditions = [plan["condition"]] if plan["condition"] != "none" else []
    allergens = [target] if target in ALLERGENS else []
    status, needs_portion = "answered", intent in {"health_condition", "nutrient_amount"}
    if topic:
        intent, needs_portion = topic, False

    if intent == "health_condition":
        if not conditions:
            conditions = list(profile["conditions"]) + (["allergy"] if profile["allergens"] else [])
        conditions = conditions or ["other"]
        if "allergy" in conditions and conditions == ["allergy"]:
            intent, needs_portion = "allergen", False
    if intent == "allergen" and not allergens:
        allergens = list(profile["allergens"])
        if show_all_allergens and not allergens:
            allergens = sorted({key for f in view["facts"] if f["type"] == "declaration" for key in f["allergens"]} |
                               {key for item in view["items"] for key in allergens_in(item["text"])}, key=list(ALLERGENS).index)
            if not allergens:
                allergens = list(ALLERGENS)[:3]

    if plan["portion"] == "amount" and not amount and needs_portion:
        answer.say("ask_amount", "notice")
        status, needs_portion, intent = "clarify", False, None
    if needs_portion:
        answer.portion, missed = answer.choose_portion(plan["portion"], amount, previous)
        if missed and answer.portion:
            answer.say("cannot_scale", "notice", portion=answer.portion_name(answer.portion))

    if intent == "health_condition":
        if "diabetes" in conditions:
            answer.sugars()
            answer.nutrient("carbohydrate", quiet=True)
        if "high_blood_pressure" in conditions:
            answer.daily(answer.nutrient("sodium"))
        if "allergy" in conditions:
            answer.allergen_answer(allergens or profile["allergens"])
        if "other" in conditions:
            answer.say("cannot_judge", "notice")
        answer.say("doctor", "notice")
    elif intent == "nutrient_amount":
        wanted = [NUTRIENTS[n] for n in plan["nutrients"]] or ["energy"]
        for key in wanted:
            found = answer.nutrient(key)
            if key == "totalSugars":
                answer.teaspoons(found)
            answer.daily(found)
    elif intent == "allergen":
        status = answer.allergen_answer(allergens)
    elif intent == "ingredient_purpose":
        status = answer.purpose(target)
    elif intent == "ingredient_present":
        item = next((i for i in view["items"] if i["id"] == target), None)
        if target in ALLERGENS:
            status = answer.allergen_answer([target])
        elif item:
            answer.say("listed", "printed", [item["factId"]], ingredient=item["text"])
        else:
            answer.say("not_in_text", "notice")
            status = "not_on_label"
    elif intent == "diet":
        sentence, ids = diet_lines(view["facts"], locale)
        answer.sentences.append({"template": "diet", "text": sentence, "origin": "printed" if ids else "notice", "factIds": ids, "referenceIds": []})
    elif intent == "who":
        section = who_section(view["items"], locale)
        for part, line in zip(section["groups"], section["lines"]) if section else ():
            for row in part["rows"]:
                answer.used[row["url"]] = {"id": row["url"], "title": row["title"], "url": row["url"]}
            answer.sentences.append({"template": "who", "text": line, "origin": "reference", "factIds": list(dict.fromkeys(r["factId"] for r in part["rows"])),
                                     "referenceIds": [row["url"] for row in part["rows"]]})
        answer.sentences.append({"template": "who", "text": TEXT[locale]["who"]["about" if section else "none"], "origin": "notice", "factIds": [], "referenceIds": []})
    elif intent == "date":
        lines, ids, found = date_lines(view["facts"], locale)
        for line in lines:
            answer.sentences.append({"template": "date", "text": line, "origin": "calculated" if found else "notice", "factIds": ids, "referenceIds": []})
    elif intent == "maker":
        lines = maker_lines(view["facts"])
        for fact_id, line in lines:
            answer.say("printed", "printed", [fact_id], printed=line)
        if not lines:
            answer.say("not_in_text", "notice")
    elif intent == "label_info":
        status = answer.label_info()
    elif intent == "off_topic":
        answer.say("off_topic", "notice")
        status = "off_topic"

    if status in {"answered", "not_on_label"}:
        if not any(s["origin"] != "notice" for s in answer.sentences):
            status = "not_on_label"
        if view["partial"]:
            answer.say("partial", "notice")
    portion = answer.portion and {"kind": answer.portion["kind"], "quantity": format(answer.portion["quantity"].normalize(), "f"),
                                  "unit": answer.portion["unit"]}
    return {"status": status, "sentences": answer.sentences, "references": list(answer.used.values()), "portion": answer.portion,
            "understood": {"topic": plan["intent"], "conditions": conditions if plan["intent"] == "health_condition" else [],
                           "nutrients": plan["nutrients"], "target": target, "portion": portion}}


def nutrition_text(view, references, locale, portion=None):
    """The four main rows for the amount on screen, for reading aloud."""
    answer = Answer(view, references, locale)
    answer.portion = portion or answer.printed_portion()
    for key in ("energy", "totalSugars", "addedSugars", "sodium"):
        if answer.portion and key in answer.facts:
            answer.nutrient(key, quiet=True)
    return " ".join(s["text"] for s in answer.sentences)


def suggestions(facts):
    """Suggested questions this label can answer."""
    found = {fact["nutrientId"] for fact in preferred(facts)}
    sugar = bool(found & {"totalSugars", "addedSugars"})
    return [name for name, shown in (("sugar_pack", sugar), ("dates", read_dates(facts)["status"] in {"date", "counted"}), ("allergens", True), ("diabetes", sugar),
                                     ("high_blood_pressure", "sodium" in found)) if shown]
