from decimal import Decimal

import pytest

from app.domain import (Block, Label, Table, allergens_in, calculate, codes_in, distinct_facts, ingredient_items,
                        read_facts, split_items)
from app.providers import parse_vision
from tests import labels


def nutrients(label, kind="quantity"):
    return {f["nutrientId"]: (f["amount"], f["unit"], f["comparison"]) for f in read_facts(label, "p1")
            if f["type"] == "nutrient" and f["basisKind"] == kind}


def one(name, value, heading="Per 100 g", blocks=()):
    return read_facts(Label(blocks, ((("Nutrition", heading), (name, value)),)), "p1")[-1]


def test_d1_chips_label_is_read_completely():
    facts = read_facts(labels.l2(), "p1")
    assert nutrients(labels.l2()) == {
        "energy": ("536", "kcal", None), "carbohydrate": ("53.0", "g", None), "totalSugars": ("2.9", "g", None),
        "addedSugars": ("1.0", "g", None), "transFat": ("0.1", "g", "lessThan"), "sodium": ("560", "mg", None)}
    assert nutrients(labels.l2(), "serve")["sodium"] == ("168", "mg", None)
    assert not any(f["status"] == "unreadable" for f in facts)
    assert [(f["qualifier"], f["value"], f["allergens"]) for f in facts if f["type"] == "declaration"] == [
        ("contains", "MILK, SOY", ["a_milk", "a_soy"]), ("mayContain", "NUTS", ["a_nut_unspecified"])]
    assert [(f["quantity"], f["unit"]) for f in facts if f["type"] == "pack"] == [("52", "g")]
    ingredients = next(f for f in facts if f["type"] == "ingredients")
    assert ingredients["value"] == ("Potato, Edible Vegetable Oil (Palmolein), Sugar, Salt, Maltodextrin, "
                                    "Acidity Regulator (INS 330)")
    assert not ingredients["incomplete"]
    assert len(ingredients["sourceIds"]) == 2
    assert all(f["region"] for f in facts)


def test_d8_hidden_heading_gives_no_amount():
    facts = read_facts(labels.l4(), "p1")
    assert not [f for f in facts if f["type"] == "nutrient"]
    assert {f["nutrientId"] for f in facts if f["status"] == "unreadable"} >= {"totalSugars", "sodium"}
    assert calculate(facts, Decimal(250), "ml") == []


def test_d10_limit_values_keep_their_comparison_when_scaled():
    rows = {r["nutrientId"]: r["displayAmount"] for r in calculate(read_facts(labels.l2(), "p1"), Decimal(52), "g")}
    assert rows["transFat"] == "<0.06"
    assert rows["sodium"] == "291.2"
    assert one("Trans Fat", "not more than 2 g")["comparison"] == "atMost"


@pytest.mark.parametrize("heading,expected", [
    ("100 g*", ("quantity", "100", "g")), ("Per 100g (Approx.)", ("quantity", "100", "g")),
    ("Amount per 100 g", ("quantity", "100", "g")), ("Per serve (30 g)", ("serve", "30", "g")),
    ("Per 100ml", ("quantity", "100", "ml")), ("Per serve", ("serve", None, None))])
def test_headings(heading, expected):
    fact = one("Protein", "6 g", heading)
    assert (fact["basisKind"], fact["basisQuantity"], fact["basisUnit"]) == expected


def test_serving_size_elsewhere_is_cited():
    fact = one("Protein", "2 g", "Per serve", ("Serving size: 30 g",))
    assert (fact["basisQuantity"], fact["basisUnit"]) == ("30", "g")
    assert "p1:b0" in fact["sourceIds"]


@pytest.mark.parametrize("name,value", [("Protein (g)", "6 mg"), ("Protein", "6"), ("Protein (g)", "6 9"), ("Protein", "traces")])
def test_unclear_rows_are_kept_as_unreadable(name, value):
    fact = one(name, value)
    assert (fact["status"], fact["nutrientId"]) == ("unreadable", "protein")


def test_unknown_rows_and_merged_cells_are_not_dropped():
    assert one("Vitamin C", "12 mg")["type"] == "other"
    table = Table((("Nutrition", "Per 100 g"), ("Protein", "6 g"), ("Sodium", "50 mg")), merged=frozenset({2}))
    facts = read_facts(Label((), (table,)), "p1")
    assert [(f["nutrientId"], f["status"]) for f in facts] == [("protein", "readable"), ("sodium", "unreadable")]


def test_title_row_can_give_the_basis():
    html = '<table><tr><th colspan="2">Nutrition per 100 g</th></tr><tr><td>Protein</td><td>6 g</td></tr></table>'
    label = parse_vision({"documents": [{"pages": [{"page_num": 1, "blocks": [
        {"reading_order": 1, "layout_tag": "table", "text": html}]}]}]})
    assert nutrients(label) == {"protein": ("6", "g", None)}


@pytest.mark.parametrize("line,expected", [
    ("Net Wt. 52 g", ("52", "g")), ("NET QTY: 1 kg", ("1000", "g")), ("Net Quantity: 1.5 L", ("1500.0", "ml")),
    ("Net Weight: 90g", ("90", "g")), ("Net Contents 4 x 25 g", ("100", "g")), ("Net Vol. 1 litre", ("1000", "ml")),
    ("Net Qty 100 g + 20 g extra", None)])
def test_pack_sizes(line, expected):
    fact = read_facts(Label((line,)), "p1")[0]
    if expected is None:
        assert fact["status"] == "unreadable"
    else:
        assert fact["type"] == "pack"
        assert (Decimal(fact["quantity"]), fact["unit"]) == (Decimal(expected[0]), expected[1])


def test_ingredients_as_a_heading_and_where_they_stop():
    facts = read_facts(Label(("INGREDIENTS", "Potato, Oil, Salt", "Store in a cool, dry place")), "p1")
    assert [f["type"] for f in facts] == ["ingredients", "text"]
    assert facts[0]["value"] == "Potato, Oil, Salt"


def test_distant_block_is_not_joined_to_ingredients():
    far = Label((Block("Ingredients: Potato, oil,", (0.1, 0.1, 0.5, 0.14)), Block("Crunchy goodness", (0.1, 0.6, 0.5, 0.64))))
    fact = read_facts(far, "p1")[0]
    assert fact["value"] == "Potato, oil"
    assert fact["incomplete"]


def test_items_codes_and_children():
    items = ingredient_items(read_facts(labels.l1(), "p1"))
    assert [i["text"] for i in items] == ["Water", "Mango pulp", "Sugar", "Acidity regulators (INS 330, 331(iii))"]
    assert items[3]["codes"] == ["330", "331(iii)"]
    chips = ingredient_items(read_facts(labels.l2(), "p1"))
    assert next(i for i in chips if i["text"] == "Palmolein")["parentId"] == "i2"
    assert codes_in("Mango pulp (18.8%)") == [] and codes_in("Colour (110), Salt 250 g") == ["110"]
    assert codes_in("Preservative E202 and INS 211") == ["202", "211"]
    assert split_items("Salt, Spices (Chilli, Cumin); Sugar") == ["Salt", "Spices (Chilli, Cumin)", "Sugar"]


@pytest.mark.parametrize("text,expected", [
    ("coconut, nutmeg", set()), ("cocoa butter", set()), ("peanut butter", {"a_peanut"}), ("nuts", {"a_nut_unspecified"}),
    ("tree nuts", {"a_tree_nut"}), ("milk solids", {"a_milk"}), ("coconut milk", set()), ("soy milk", {"a_soy"}),
    ("Preservative (INS 223)", {"a_sulphite"}), ("Eggplant", set()), ("maida", {"a_gluten"})])
def test_allergen_words(text, expected):
    assert set(allergens_in(text)) == expected


def test_serving_column_never_conflicts_with_per_100():
    kept, conflicts = distinct_facts(read_facts(labels.l2(), "p1"), set())
    assert conflicts == []
    assert sum(f["type"] == "nutrient" for f in kept) == 12
