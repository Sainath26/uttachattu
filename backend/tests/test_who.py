import json
import re

import pytest

from app.answers import LOCALES, TEXT, build, label_topic, who_section
from app.domain import Label, ingredient_items, read_facts
from app.reference import References
from app.who import ADVICE, DATA, advice_for, who_rows


def items(text):
    return ingredient_items(read_facts(Label(("INGREDIENTS: " + text,)), "p1"))


def groups(text):
    return {row["name"]: row["group"] for row in who_rows(items(text))[0]}


def test_every_entry_comes_from_a_who_page_and_matches_what_it_printed():
    seen = [code for entry in DATA["additives"] for code in entry["codes"]] + [name for entry in DATA["additives"] for name in entry["names"]]
    assert len(seen) == len(set(seen))
    for entry in DATA["additives"]:
        assert entry["url"].startswith("https://apps.who.int/food-additives-contaminants-jecfa-database/Home/Chemical/")
        if entry["group"] == "A":
            assert "limit" not in entry and re.match(r"not (limited|specified)", entry["printed"], re.I)
        else:
            assert entry["group"] == "B" and re.fullmatch(rf"0[-–]{re.escape(entry['limit'])} mg/kg bw", entry["printed"])
    assert all(entry["url"].startswith("https://www.who.int/") for entry in ADVICE.values())


def test_ingredients_are_grouped():
    text = "Wheat Flour, Sugar, Edible Vegetable Oil (Palmolein), Salt, Emulsifiers (INS 322, INS 471), Colour (INS 110)"
    assert groups(text) == {"Lecithin (INS 322)": "A", "Sunset yellow FCF (INS 110)": "B", "Sugar": "C", "Palmolein": "C", "Salt": "C"}
    assert who_rows(items(text))[1] == 2  # wheat flour and INS 471


def test_an_additive_named_without_its_code_is_found():
    assert groups("Water, Citric Acid") == {"Citric acid (INS 330)": "A"}


@pytest.mark.parametrize("text,expected", [
    ("Jaggery", "sugars"), ("Liquid Glucose", "sugars"), ("Partially Hydrogenated Vegetable Fat", "transfat"), ("Butter", "satfat"),
    ("Iodised Salt 2%", "salt"), ("Peanut Butter", None), ("Cocoa Butter", None), ("Butter Milk", None), ("Emulsifying Salts", None),
    ("Potassium Salt", None), ("Non-Hydrogenated Vegetable Oil", None), ("Cheese Flavour", None), ("Sugar Free Syrup", None),
    ("Vegetable Oil", None), ("Rice", None)])
def test_who_advice_is_matched_to_whole_ingredients(text, expected):
    assert advice_for(text) == expected


@pytest.mark.parametrize("locale", LOCALES)
def test_the_groups_are_never_called_who_grades(locale):
    section = who_section(items("Sugar, Colour (INS 102)"), locale)
    assert section["about"] == TEXT[locale]["who"]["about"] and "WHO" in section["about"]
    assert "10" in section["groups"][0]["rows"][0]["note"]
    assert who_section(items("Rice"), locale) is None


def test_a_question_about_the_groups_is_answered():
    plan = {"intent": "off_topic", "condition": "none", "nutrients": [], "portion": "not_stated", "target": "none"}
    assert label_topic(plan, "Which ingredients are grade C?") == "who"
    assert label_topic(plan, "Who made this?") == "maker"
    facts = read_facts(Label(("INGREDIENTS: Sugar, Rice",)), "p1")
    view = {"facts": facts, "conflicts": [], "items": ingredient_items(facts), "partial": False}
    answer = build(plan, view, References(), "en-IN", topic="who")
    assert answer["status"] == "answered"
    assert answer["sentences"][0]["text"].startswith("C. WHO advises limiting: Sugar")
    json.dumps(answer["sentences"])
