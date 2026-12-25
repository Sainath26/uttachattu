"""Synthetic labels L1 to L5 from the acceptance checks."""

from app.domain import Block, Label
from app.providers import parse_vision


def result(blocks, table):
    """Shape text like the reader's response, so tests cover the table parser too."""
    rows = "".join("<tr>" + "".join(f"<td>{c}</td>" for c in row) + "</tr>" for row in table)
    page = [{"reading_order": i, "layout_tag": "paragraph", "text": text,
             "bbox_norm": [0.05, 0.05 + i * 0.05, 0.9, 0.09 + i * 0.05]} for i, text in enumerate(blocks)]
    page.append({"reading_order": 90, "layout_tag": "table", "text": f"<table>{rows}</table>", "bbox_norm": [0.05, 0.5, 0.95, 0.9]})
    return {"documents": [{"pages": [{"page_num": 1, "blocks": page}]}]}


L1_ROWS = [("Energy", "63 kcal"), ("Carbohydrate", "15.8 g"), ("Total Sugars", "14.9 g"),
           ("Added Sugars", "13.3 g"), ("Sodium", "21.9 mg")]
L1_TEXT = ["Ingredients: Water, Mango pulp, Sugar, Acidity regulators (INS 330, 331(iii))", "Net Quantity: 250 ml"]


def l1():
    return parse_vision(result(L1_TEXT, [("Nutrition", "Per 100 ml"), *L1_ROWS]))


def l2():
    raw = result(["INGREDIENTS: Potato, Edible Vegetable Oil (Palmolein),",
                  "Sugar, Salt, Maltodextrin, Acidity Regulator (INS 330)",
                  "CONTAINS MILK, SOY. MAY CONTAIN NUTS", "Net Wt. 52 g"],
                 [("", "Per 100 g", "Per serve (30 g)", "%RDA"), ("Energy (kcal)", "536", "160.8", "8"),
                  ("Total Carbohydrate (g)", "53.0", "15.9", ""), ("of which Sugars (g)", "2.9", "0.9", ""),
                  ("Added Sugars (g)", "1.0", "0.3", "1"), ("Trans Fat (g)", "&lt;0.1", "&lt;0.1", "0"),
                  ("Sodium (mg)", "560", "168", "8")])
    table = raw["documents"][0]["pages"][0]["blocks"][-1]
    table["text"] = table["text"].replace("<table>", '<table><tr><td colspan="4">NUTRITIONAL INFORMATION (Approx.)</td></tr>')
    return parse_vision(raw)


def l3():
    return Label((Block("Ingredients: Water, sugar, acidity regulator (INS 330)"), Block("Net quantity: 250 ml")),
                 ((("Nutrition", "Per 100 ml"), ("Total sugars", "6 g"), ("Energy", "40 kcal")),))


def l4():
    return parse_vision(result(L1_TEXT, [("Nutrition", ""), *L1_ROWS]))


def l5():
    return Label(("Ingredients: Wheat flour, sugar, palm oil, salt", "Net Weight: 1 kg"),
                 ((("Nutrition", "Per 100 g"), ("Total Sugars", "22 g"), ("Added Sugars", "20 g"), ("Sodium", "300 mg")),))
