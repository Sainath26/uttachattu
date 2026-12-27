from decimal import Decimal
from itertools import product
import re

import pytest

from app import answers
from app.answers import agree, TEXT, build, check_plan, plan_schema, short_number, spoken_amount
from app.domain import ALLERGENS, Label, distinct_facts, ingredient_items, read_facts
from app.reference import References
from tests import labels

REFERENCES = References()


def view(label, partial=False):
    facts, conflicts = distinct_facts(read_facts(label, "p1"), set())
    return {"facts": facts, "conflicts": conflicts, "items": ingredient_items(facts), "partial": partial}


def plan(intent="nutrient_amount", condition="none", nutrients=(), portion="not_stated", target="none"):
    return {"intent": intent, "condition": condition, "nutrients": list(nutrients), "portion": portion, "target": target}


def ask(label, locale="en-IN", options=None, **fields):
    return build(plan(**fields), view(label), REFERENCES, locale, **(options or {}))


def texts(answer):
    return [s["text"] for s in answer["sentences"]]


DOCTOR = "The label can't tell you what is safe for a particular person. Please check with a doctor."


def test_d2_diabetes_question_about_a_drink():
    answer = ask(labels.l1(), intent="health_condition", condition="diabetes")
    assert texts(answer) == [
        "Total sugars in the whole pack (250 millilitres): about 37 grams.", "That is about 9 level teaspoons.",
        "Added sugars in the whole pack (250 millilitres): about 33 grams.",
        "That is about 67% of the 50 grams a day used on Indian food labels for an average adult.",
        "Carbohydrate in the whole pack (250 millilitres): about 40 grams.", DOCTOR]
    assert {r["id"] for r in answer["references"]} == {"who:teaspoon", "fssai:added_sugar"}


def test_d3_follow_up_for_half():
    first = ask(labels.l1(), intent="health_condition", condition="diabetes")
    half = ask(labels.l1(), intent="health_condition", condition="diabetes", portion="half_pack")
    assert texts(half)[:4] == [
        "Total sugars in half the pack (125 millilitres): about 19 grams.", "That is about 4.5 level teaspoons.",
        "Added sugars in half the pack (125 millilitres): about 17 grams.",
        "That is about 33% of the 50 grams a day used on Indian food labels for an average adult."]
    kept = ask(labels.l1(), nutrients=["sodium"], options={"previous": half["portion"]})
    assert kept["understood"]["portion"] == {"kind": "half_pack", "quantity": "125", "unit": "ml"}
    assert first["understood"]["portion"]["quantity"] == "250"


def test_d4_missing_added_sugar_is_stated():
    answer = texts(ask(labels.l3(), intent="health_condition", condition="diabetes"))
    assert answer == ["Total sugars in the whole pack (250 millilitres): 15 grams.", "That is about 3.5 level teaspoons.",
                      "The label text I read doesn't give Added sugars.", DOCTOR]


def test_d5_blood_pressure():
    answer = texts(ask(labels.l2(), intent="health_condition", condition="high_blood_pressure"))
    assert answer == ["Sodium in the whole pack (52 grams): about 291 milligrams.",
                      "That is about 15% of the 2,000 milligrams a day used on Indian food labels for an average adult.", DOCTOR]


def test_d6_unnamed_nuts_may_include_peanuts():
    answer = ask(labels.l2(), intent="allergen", target="a_peanut")
    assert texts(answer)[0] == 'The label says "MAY CONTAIN NUTS" but doesn\'t name the type. It may include peanuts.'
    assert texts(ask(labels.l2(), intent="allergen", target="a_milk"))[0] == "The label says it contains milk."


def test_d7_absence_is_never_a_no():
    answer = ask(labels.l3(), intent="allergen", target="a_milk")
    assert texts(answer) == ["I didn't find milk in the text I read. That doesn't mean the food is free of it.",
                             "Check the packet itself before anyone with an allergy eats it."]
    assert answer["status"] == "not_on_label"


def test_ingredient_can_reveal_an_allergen():
    assert texts(ask(labels.l5(), intent="allergen", target="a_gluten"))[0].startswith("The ingredients include Wheat flour")


def test_d8_unreadable_heading_asks_for_a_photo():
    answer = ask(labels.l4(), nutrients=["total_sugars"])
    assert "couldn't read the amount clearly" in texts(answer)[0]
    assert not any(s["template"] == "amount" for s in answer["sentences"])


def test_d9_answers_are_for_the_scanned_pack_whatever_its_size():
    for size, total in (("200 g", "44 grams."), ("1 kg", "220 grams.")):
        label = Label((f"Net Weight: {size}",), labels.l5().tables)
        for portion in ("not_stated", "whole_pack"):
            first = texts(ask(label, nutrients=["total_sugars"], portion=portion))[0]
            assert first.startswith("Total sugars in the whole pack") and first.endswith(f": {total}")
    unknown = Label((), labels.l5().tables)
    assert texts(ask(unknown, nutrients=["total_sugars"]))[0] == "Total sugars in 100 grams: 22 grams."


def test_amounts_units_and_missing_pack():
    small = ask(labels.l1(), nutrients=["total_sugars"], portion="amount", options={"amount": (Decimal(30), "ml")})
    assert texts(small)[0] == "Total sugars in 30 millilitres: about 4.5 grams."
    assert ask(labels.l1(), nutrients=["total_sugars"], portion="amount")["status"] == "clarify"
    wrong = texts(ask(labels.l1(), nutrients=["total_sugars"], portion="amount", options={"amount": (Decimal(30), "g")}))
    assert wrong[0].startswith("I couldn't work that amount out") and "100 millilitres" in wrong[1]
    bare = Label((), ((("Nutrition", "Per 100 g"), ("Total Sugars", "2 g")),))
    assert texts(ask(bare, nutrients=["total_sugars"], portion="half_pack"))[0].startswith("I couldn't work that amount out")


def test_limits_and_conflicts():
    label = Label((), ((("Nutrition", "Per 100 g"), ("Total Sugars", "<0.5 g")),))
    assert texts(ask(label, nutrients=["total_sugars"])) == ["Total sugars in 100 grams: less than 0.5 grams."]
    facts = read_facts(labels.l1(), "p1")
    other = [f | {"id": "p2:0", "amount": "19.9"} for f in facts if f.get("nutrientId") == "totalSugars"]
    resolved, conflicts = distinct_facts(facts + other, set())
    both = {"facts": resolved, "conflicts": conflicts, "items": [], "partial": True}
    answer = build(plan(nutrients=["total_sugars"]), both, REFERENCES, "en-IN")
    assert [s["template"] for s in answer["sentences"]] == ["conflict", "partial"]


def test_profiles():
    father = {"conditions": ["diabetes", "high_blood_pressure"], "allergens": []}
    both = ask(labels.l1(), intent="health_condition", options={"profile": father})
    assert [s["template"] for s in both["sentences"]].count("doctor") == 1
    assert any(t.startswith("Sodium") for t in texts(both)) and any(t.startswith("Total sugars") for t in texts(both))
    named = ask(labels.l1(), intent="health_condition", condition="diabetes",
                options={"profile": {"conditions": ["high_blood_pressure"], "allergens": []}})
    assert not any(t.startswith("Sodium") for t in texts(named))
    unknown = ask(labels.l1(), intent="health_condition")
    assert [s["template"] for s in unknown["sentences"]] == ["cannot_judge", "doctor"]
    milk = ask(labels.l2(), intent="health_condition", options={"profile": {"conditions": [], "allergens": ["a_milk"]}})
    assert texts(milk)[0] == "The label says it contains milk."
    assert ask(labels.l1(), intent="allergen")["status"] == "clarify"


def test_d17_only_checked_entries_are_explained():
    raising = Label(("Ingredients: Flour, Raising agent (INS 500), Emulsifier (INS 322)",))
    assert ask(raising, intent="ingredient_purpose", target="i2")["sentences"][0]["template"] == "no_explanation"
    answer = ask(raising, "te-IN", intent="ingredient_purpose", target="i3")
    assert answer["sentences"][0]["draft"] is True


ABSOLUTE = re.compile(r"\b(?:un)?(?:safe|healthy)\b|\b(?:good|bad|harmful|high|low|avoid)\b|सुरक्षित|हानिकारक|பாதுகாப்பான|ஆரோக்கிய|సురక్షిత|ఆరోగ్యకర|ಸುರಕ್ಷಿತ|ಆರೋಗ್ಯಕರ|ಹಾನಿಕಾರಕ", re.I)


def test_d11_every_plan_language_and_label():
    count = 0
    for name, locale in product(("l1", "l2", "l3", "l4", "l5"), answers.LOCALES):
        current = view(getattr(labels, name)(), partial=True)
        targets = plan_schema(current["items"])["properties"]["target"]["enum"]
        cases = [plan("health_condition", c, portion=p) for c in answers.CONDITIONS for p in answers.PORTIONS]
        cases += [plan("nutrient_amount", nutrients=[n], portion=p) for n in answers.NUTRIENTS for p in answers.PORTIONS]
        cases += [plan(i, target=t) for i in ("ingredient_purpose", "ingredient_present", "allergen", "label_info", "off_topic") for t in targets]
        for case in cases:
            answer = build(case, current, REFERENCES, locale, amount=(Decimal(40), "g"))
            assert answer["sentences"]
            for sentence in answer["sentences"]:
                count += 1
                assert "{" not in sentence["text"] and "None" not in sentence["text"]
                if sentence["origin"] in {"printed", "calculated"}:
                    assert sentence["factIds"], sentence
                if sentence["origin"] == "reference":
                    assert sentence["referenceIds"]
                if sentence["template"] != "doctor":
                    assert not ABSOLUTE.search(sentence["text"]), sentence
    assert count > 2000


def test_languages_have_the_same_text():
    english = TEXT["en-IN"]
    fields = {name: set(re.findall(r"{(\w+)}", text)) for name, text in english["templates"].items()}
    for locale, text in TEXT.items():
        assert {n: set(re.findall(r"{(\w+)}", t)) for n, t in text["templates"].items()} == fields, locale
        for group in ("values", "units", "nutrients", "portions", "allergens"):
            assert text[group].keys() == english[group].keys()
        assert set(text["allergens"]) == set(ALLERGENS)
        if locale != "en-IN":
            assert not [n for n, t in text["templates"].items() if t == english["templates"][n] and n != "explanation"]


@pytest.mark.parametrize("value,expected", [("37.25", ("37", True)), ("15", ("15", False)), ("4.47", ("4.5", True)),
                                             ("0", ("0", False)), ("0.04", ("0.04", False)), ("100", ("100", False)), ("9.96", ("10", True))])
def test_short_numbers(value, expected):
    assert short_number(Decimal(value)) == expected


@pytest.mark.parametrize("text,expected", [
    ("How much sugar in 30 ml?", (30, "ml")), ("३० ग्राम में कितनी चीनी?", (30, "g")), ("50 மில்லி குடித்தால்?", (50, "ml")),
    ("25 గ్రాములు తింటే?", (25, "g")), ("100 மில்லிலிட்டர்", (100, "ml")), ("20 मिलीलीटर", (20, "ml")),
    ("೩೦ ಗ್ರಾಂ ತಿಂದರೆ ಎಷ್ಟು ಸಕ್ಕರೆ?", (30, "g")), ("50 ಮಿಲಿ ಕುಡಿದರೆ?", (50, "ml")), ("100 ಮಿಲಿಲೀಟರ್", (100, "ml")), ("20 ಮಿ.ಲೀ", (20, "ml")),
    ("100 ಮಿಲಿಗ್ರಾಂ", None),
    ("100 மில்லிகிராம்", None), ("100 మిల్లీగ్రాములు", None), ("100 मिलीग्राम", None), ("100 mg", None), ("half", None), ("0 g", None)])
def test_spoken_amounts(text, expected):
    assert spoken_amount(text) == (expected and (Decimal(expected[0]), expected[1]))


def test_plans_outside_the_schema_are_refused():
    items = view(labels.l1())["items"]
    good = plan("ingredient_purpose", target="i4")
    assert check_plan(good, items) == good
    for bad in ({**good, "extra": 1}, {**good, "target": "i99"}, {**good, "intent": "say_safe"}, {**good, "nutrients": "all"},
                {**good, "condition": None}, [], {k: v for k, v in good.items() if k != "portion"}):
        with pytest.raises(ValueError):
            check_plan(bad, items)


def test_follow_up_on_the_same_topic_keeps_it_exactly():
    items = view(labels.l1())["items"]
    before = {k: v for k, v in plan("health_condition", "diabetes", ["added_sugars"]).items() if k != "portion"}
    guess = plan("nutrient_amount", nutrients=["energy"], portion="half_pack")
    assert check_plan(guess, items, before, "and in half?") == before | {"portion": "half_pack"}
    assert check_plan(guess, items, before, "calories in half?")["nutrients"] == ["energy"]
    assert check_plan(guess, items, None, "and in half?")["nutrients"] == ["energy"]
    assert check_plan(plan("off_topic"), items, before, "Tell me a joke")["intent"] == "off_topic"
    assert check_plan(plan("ingredient_present", target="a_milk"), items)["intent"] == "allergen"
    assert check_plan(plan(target="i3"), items)["target"] == "none"


@pytest.mark.parametrize("locale,name,text,expected", [
    ("te-IN", "నువ్వులు", "నువ్వులు ఉంది", "నువ్వులు ఉన్నాయి"),
    ("te-IN", "గోధుమ", "గోధుమ ఉంది", "గోధుమ ఉంది"),
    ("te-IN", "గోధుమ, సోయా", "గోధుమ, సోయా ఉంది", "గోధుమ, సోయా ఉన్నాయి"),
    ("te-IN", "గింజలు (నట్స్)", "ఇందులో గింజలు (నట్స్) ఉందని", "ఇందులో గింజలు (నట్స్) ఉన్నాయని"),
    ("te-IN", "Sesame Seeds", "Sesame Seeds ఉంది. దాని", "Sesame Seeds ఉన్నాయి. వాటి"),
    ("te-IN", "నువ్వులు", "నువ్వులు ఉండవచ్చు", "నువ్వులు ఉండవచ్చు"),
    ("kn-IN", "ಬೀಜಗಳು", "ಬೀಜಗಳು ಇದೆ", "ಬೀಜಗಳು ಇವೆ"),
    ("ta-IN", "கொட்டைகள்", "கொட்டைகள் உள்ளது", "கொட்டைகள் உள்ளன"),
    ("hi-IN", "दूध, सोया", "दूध, सोया हो सकता है", "दूध, सोया हो सकते हैं"),
    ("en-IN", "Nuts", "Contains Nuts", "Contains Nuts")])
def test_verbs_agree_with_plural_names(locale, name, text, expected):
    assert agree(text, [name], locale) == expected
