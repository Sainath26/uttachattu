from decimal import Decimal

import pytest

from app.domain import (Block, Label, Table, allergens_in, calculate, codes_in, detail_lines, distinct_facts, ingredient_items,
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
    table = Table((("Nutrition", "Per 100 g"), ("Protein", "6 g"), ("Sodium", "50 mg")), merged=frozenset({(2, 1)}))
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


def packs(*blocks, tables=((("Nutrition", "Per 100 g"), ("Total Sugars", "14.9 g")),)):
    facts = read_facts(Label(blocks, tables), "p1")
    return [(Decimal(f["quantity"]), f["unit"], f.get("inferred", False)) for f in facts if f["type"] == "pack"]


@pytest.mark.parametrize("blocks", [
    ("NET WEIGHT\n200 g",), ("NET WEIGHT", "200 g"), ("Net Wt.:", "200 gm"), ("NETT WT. 200g",), ("N.W. 200 g",), ("Net.Wt. 200 g",),
    ("NETWT 200 g",), ("Net-Weight: 200 g",), ("200 g Net Wt.",), ("Net Quantity: 1 N (200 g)",), ("Weight: 200 g",),
    ("Quantity: 200 g",), ("Qty. 200 grams",), ("Contents 200 g",), ("Total weight - 0.2 kg",), ("Packet weight 4 x 50 g",),
    ("Ingredients: Oats, Sugar, Salt", "Weight: 200 g")])
def test_labelled_pack_sizes_in_other_wording(blocks):
    assert packs(*blocks) == [(200, "g", False)]


def test_labelled_pack_size_in_a_table():
    assert packs(tables=((("Nutrition", "Per 100 g"), ("Total Sugars", "14.9 g")), (("Product", "Details"), ("Net Weight", "200 g")))) == [(200, "g", False)]


@pytest.mark.parametrize("blocks", [("200 g",), ("Masala Oats", "200g ℮"), ("200 GRAMS",), ("Net Weight\nMRP\n200 g\nRs 50",),
                                    ("Ingredients: Oats, Sugar, Salt", "200 g"), ("Serving size: 30 g", "30 g", "200 g"), ("100 g", "200 g")])
def test_a_lone_amount_is_the_pack_size_but_marked(blocks):
    assert packs(*blocks) == [(200, "g", True)]


@pytest.mark.parametrize("blocks", [
    ("100 g",), ("Serving size: 30 g", "30 g"), ("200 g", "400 g"), ("Protein\n20 g",), ("Total Sugars 12 g\n20 g",), ("14.9 g",), ("5 g",),
    ("Net Weight: see base of tin",), ("Drained weight: 120 g",), ("Gross weight 220 g",), ("Contents may settle. Mix 200 g with milk",),
    ("Add 200 g water",)])
def test_other_amounts_are_not_the_pack_size(blocks):
    assert packs(*blocks) == []


def test_a_labelled_size_beats_a_lone_amount_from_another_photo():
    facts = read_facts(Label(("200 g",)), "p1") + read_facts(Label(("Net Wt. 180 g",)), "p2")
    resolved, conflicts = distinct_facts(facts, set())
    assert [f["quantity"] for f in resolved if f["type"] == "pack"] == ["180"] and not conflicts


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


def muesli():
    """A made-up cereal label shaped like real ones: a column with milk, merged % cells and a per 100 g sentence."""
    html = ("<table><tr><th>NUTRIENTS</th><th>Per Serve (40 g)</th><th>Per 40g +200ml Cow's Milk</th><th>% RDA* Per serve</th></tr>"
            '<tr><td>Energy (kcal)</td><td>160</td><td>300</td><td rowspan="2">8</td></tr>'
            "<tr><td>Protein (g)</td><td>3.2</td><td>9.6</td></tr>"
            "<tr><td>~Total Sugars (g)</td><td>8.0</td><td>18.0</td><td>10</td></tr>"
            "<tr><td>Saturated Fat (g)</td><td>0.6</td><td>0</td><td>0</td></tr>"
            "<tr><td>Sodium (mg)</td><td>60</td><td></td><td>3</td></tr></table>")
    text = ("Biotin (mcg) 4.3\n\nPer 100 g: Energy (kcal) 400, Protein (g) 8, Total Sugars (g)\n20.1, Trans Fat (g) "
            "Polyunsaturated Fatty Acid (g) 3.6, Sodium (mg) 150\n\n*Recommended Dietary Allowance")
    return parse_vision({"documents": [{"pages": [{"page_num": 1, "blocks": [
        {"reading_order": 1, "layout_tag": "table", "text": html},
        {"reading_order": 2, "layout_tag": "paragraph", "text": text}]}]}]})


def test_amounts_with_milk_are_never_shown_as_the_food():
    assert nutrients(muesli(), "serve") == {
        "energy": ("160", "kcal", None), "protein": ("3.2", "g", None), "totalSugars": ("8.0", "g", None),
        "saturatedFat": ("0.6", "g", None), "sodium": ("60", "mg", None)}


def test_a_per_100_sentence_is_read():
    assert nutrients(muesli()) == {"energy": ("400", "kcal", None), "protein": ("8", "g", None),
                                   "totalSugars": ("20.1", "g", None), "sodium": ("150", "mg", None)}
    assert not any(f["status"] == "unreadable" for f in read_facts(muesli(), "p1"))


@pytest.mark.parametrize("heading", ["Per 30 g with 125 ml skimmed milk", "Per 200 ml as prepared", "30 g 150 ml milk"])
def test_other_prepared_headings(heading):
    assert one("Protein", "6 g", heading)["type"] != "nutrient"


def test_amounts_that_disagree_are_unclear():
    rows = (("Nutrition", "Per serve (30 g)", "Per 100 g"), ("Protein (g)", "3", "10"), ("Sodium (mg)", "168", "56"))
    facts = [f for f in read_facts(Label((), (rows,)), "p1")]
    assert [(f["nutrientId"], f["status"]) for f in facts] == [("protein", "readable")] * 2 + [("sodium", "unreadable")] * 2


def test_a_spanning_cell_keeps_later_headings_in_their_columns():
    html = ('<table><tr><th rowspan="2">Nutrients</th><th colspan="2">Amount</th></tr><tr><th>Per 100 g</th><th>Per serve (50 g)</th></tr>'
            "<tr><td>Protein (g)</td><td>8</td><td>4</td></tr></table>")
    label = parse_vision({"documents": [{"pages": [{"page_num": 1, "blocks": [
        {"reading_order": 1, "layout_tag": "table", "text": html}]}]}]})
    assert nutrients(label) == {"protein": ("8", "g", None)}


@pytest.mark.parametrize("blocks", [
    ("INGREDIENTS: Peanuts, Sugar, Iodised Salt. Packed by: Example Foods Pvt Ltd, Plot No. 12, Sample Town - 500001",),
    ("INGREDIENTS: Peanuts, Sugar,", "Iodised Salt. Packed by: Example Foods Pvt Ltd, Plot No. 12,", "Industrial Area, Sample Town - 500001"),
    ("INGREDIENTS: Peanuts, Sugar, Iodised Salt\n*Mfd. & Pkd. by: Example Foods,\nMain Road, Sample Town",),
    ("INGREDIENTS: Peanuts, Sugar, Iodised Salt\nExample Foods Pvt. Ltd.\nMain Road, Sample Town - 500 001",),
    ("INGREDIENTS: Peanuts, Sugar, Iodised Salt Name & Address of the Packer: Example Foods, Sample Town",),
    ("INGREDIENTS: Peanuts, Sugar, Iodised Salt. Customer Care: Example Foods, care@example.com",)])
def test_the_packers_address_is_not_an_ingredient(blocks):
    facts = read_facts(Label(blocks), "p1")
    assert [f["value"] for f in facts if f["type"] == "ingredients"] == ["Peanuts, Sugar, Iodised Salt"]
    assert "Example Foods" in " ".join(f["original"] for f in facts if f["type"] == "text")


def test_an_allergen_warning_after_the_address_is_kept():
    facts = read_facts(Label(("INGREDIENTS: Sugar, Salt. Packed by: Example Foods, Sample Town - 500001. Contains Milk",)), "p1")
    assert [f["value"] for f in facts if f["type"] == "ingredients"] == ["Sugar, Salt"]
    assert [(f["qualifier"], f["allergens"]) for f in facts if f["type"] == "declaration"] == [("contains", ["a_milk"])]


@pytest.mark.parametrize("value", [
    "Refined Flour (Maida), Packed Cell Yeast, Salt", "Spices (packed by hand), Salt",
    "Sugar, Salt, Emulsifier (INS 322), Cocoa processed at a facility that handles nuts"])
def test_similar_words_stay_in_the_ingredients(value):
    assert read_facts(Label(("INGREDIENTS: " + value,)), "p1")[0]["value"] == value


RICE_BAG = Label(("SONA MASOORI RICE", "COMMODITY : RAW RICE", "NET WEIGHT : 26 KG", "M.R.P. Rs. 1650.00",
                  "PACKED BY : EXAMPLE AGRO FOODS\nPLOT NO. 12, INDUSTRIAL AREA,\nSAMPLE TOWN - 500001", "BEST BEFORE : 12 MONTHS"))


def test_a_label_without_ingredients_still_gives_its_details():
    assert [line for _, line in detail_lines(read_facts(RICE_BAG, "p1"))] == [
        "SONA MASOORI RICE", "COMMODITY : RAW RICE", "NET WEIGHT : 26 KG", "M.R.P. Rs. 1650.00", "BEST BEFORE : 12 MONTHS"]
    assert detail_lines(read_facts(labels.l2(), "p1")) == []


ROWS = (("Energy", "482 kcal"), ("Total Sugars", "24.6 g"))


def over(*blocks, regions=None, tables=1):
    regions = regions or [None] * len(blocks)
    table = [Table(ROWS, (.05, .4, .95, .8) if regions[0] else None)] * tables
    return {k: v[0] for k, v in nutrients(Label(tuple(Block(t, r) for t, r in zip(blocks, regions)), tuple(table))).items()}


def test_a_heading_printed_over_the_table_gives_its_basis():
    assert over("NUTRITION INFORMATION (per 100 g)") == {"energy": "482", "totalSugars": "24.6"}
    assert over("Nutrition Facts", "Approx. values per 100 g") == {"energy": "482", "totalSugars": "24.6"}
    fact = next(f for f in read_facts(Label((Block("Nutrition per 100 ml"),), (Table(ROWS),)), "p1") if f["type"] == "nutrient")
    assert fact["basisUnit"] == "ml" and "p1:b0" in fact["sourceIds"]


@pytest.mark.parametrize("blocks,regions,tables", [
    (("Nutrition per serving (30 g) and per 100 g",), None, 1),  # which column is it?
    (("Nutrition per 100 g", "Per 30 g"), None, 1),
    (("Sugar 5 g per 100 g of product",), None, 1),
    (("Nutrition per 100 g with 200 ml milk",), None, 1),
    (("Nutrition per 100 g",), None, 2),
    (("Nutrition per 100 g",), [(.05, .85, .95, .88)], 1),  # under the table
    (("Nutrition per 100 g",), [(.05, .05, .95, .08)], 1),  # far above it
])
def test_an_uncertain_heading_over_the_table_is_not_used(blocks, regions, tables):
    assert over(*blocks, regions=regions, tables=tables) == {}


def test_allergens_after_the_ingredients_on_the_same_line_are_kept():
    facts = read_facts(Label(("INGREDIENTS: Wheat flour, sugar, emulsifier (INS 322). CONTAINS WHEAT AND SOY. MAY CONTAIN NUTS",)), "p1")
    assert [(f["type"], f.get("qualifier")) for f in facts] == [("ingredients", None), ("declaration", "contains"), ("declaration", "mayContain")]
    assert facts[0]["value"] == "Wheat flour, sugar, emulsifier (INS 322)"
    colours = read_facts(Label(("INGREDIENTS: Sugar, milk. CONTAINS PERMITTED NATURAL COLOUR (INS 160c), MILK SOLIDS",)), "p1")
    assert [f["type"] for f in colours] == ["ingredients"]
