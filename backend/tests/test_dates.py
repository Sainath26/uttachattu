from datetime import date

import pytest

from app.answers import LOCALES, date_lines, label_topic, suggestions
from app.dates import between, read_dates
from app.domain import Label, Table, read_facts

NOW = date(2026, 12, 27)


def read(*lines, **more):
    return read_dates(read_facts(Label(lines, **more), "p1"), NOW)


@pytest.mark.parametrize("line,expected", [
    ("BEST BEFORE: 12/03/2027", date(2027, 3, 12)), ("Expiry Date 12-03-27", date(2027, 3, 12)), ("EXP. 12.03.2027", date(2027, 3, 12)),
    ("USE BY 12 MAR 2027", date(2027, 3, 12)), ("EXP:12MAR27", date(2027, 3, 12)), ("Best Before 2027-03-12", date(2027, 3, 12)),
    ("BEST BEFORE 05/2027", date(2027, 5, 31)), ("USE BY MAY 2027", date(2027, 5, 31)), ("EXP FEB-28", date(2028, 2, 29)),
    ("Use before 03/25/2027", date(2027, 3, 25)), ("MFD 01/11/2026 EXP 30/04/2027 MRP 20.00", date(2027, 4, 30))])
def test_printed_dates(line, expected):
    assert (read(line)["status"], read(line)["date"]) == ("date", expected)


@pytest.mark.parametrize("lines,expected", [
    (("BEST BEFORE 6 MONTHS FROM MANUFACTURE", "MFG DATE: 15/11/2026"), date(2027, 5, 15)),
    (("PKD: 11/2026", "Best before six months from packaging"), date(2027, 5, 1)),
    (("Best before 90 days from the date of packing. Pkd on 01/12/2026",), date(2027, 3, 1)),
    (("BEST BEFORE", "9 MONTHS FROM MFD", "MFD", "31/05/2026"), date(2027, 2, 28))])
def test_time_is_counted_from_packing(lines, expected):
    assert (read(*lines)["status"], read(*lines)["date"]) == ("counted", expected)


def test_dates_under_their_headings():
    assert read("MFG DATE   EXP DATE", "01/11/2026   30/04/2027")["date"] == date(2027, 4, 30)
    headed = Table((("MFG DATE", "USE BY"), ("12 NOV 26", "11 AUG 27"), ("BATCH", "L22")))
    assert read(tables=(headed,))["date"] == date(2027, 8, 11)
    table = Table((("Batch", "A12"), ("Expiry Date", "30/04/2027")))
    assert read(tables=(table,))["date"] == date(2027, 4, 30)


@pytest.mark.parametrize("lines,status", [
    (("BEST BEFORE 6 MONTHS FROM PACKAGING",), "lasts"), (("MFG 11/2026",), "missing"), (("Rice",), "missing"),
    (("EXP 30/04/2027", "EXP 30/05/2027"), "unclear"), (("MFG 01/11/2026", "EXP 30/04/2026"), "unclear"),
    (("EXP 45/19/2027",), "missing"), (("Best before 6 months from packing", "PKD 01/05/2027"), "unclear"),
    (("Use within 3 days of opening",), "missing"), (("BEST BEFORE: SEE TOP OF PACK", "MRP 25.00", "Tel 040 12 34 56"), "missing")])
def test_doubtful_dates_give_no_date(lines, status):
    assert read(*lines)["status"] == status


@pytest.mark.parametrize("lines,expected,guessed", [
    (("UBD 14.05.27", "PKD 15.11.26"), date(2027, 5, 14), False), (("MFG.DT.11/26", "EXP.DT.05/27"), date(2027, 5, 31), False),
    (("B.B 14/05/27",), date(2027, 5, 14), False), (("P:15/11/26 E:14/05/27",), date(2027, 5, 14), False),
    (("MFD:", "USE BY:", "15/11/26", "14/05/27"), date(2027, 5, 14), False), (("EXP:I4/O5/27",), date(2027, 5, 14), False),
    (("15/11/26 L22 07:41", "14/05/27", "Rs.20.00"), date(2027, 5, 14), True), (("14/05/2027",), date(2027, 5, 14), True),
    (("PKD 15/11/26", "14/05/27"), date(2027, 5, 14), True), (("15 NOV 25 14 MAY 26",), date(2026, 5, 14), True)])
def test_stamps_as_printed_on_packs(lines, expected, guessed):
    found = read(*lines)
    assert (found["status"], found["date"], found["guessed"]) == ("date", expected, guessed)


def test_a_date_without_a_heading():
    assert read("15/11/26 B12")["status"] == "lone"  # packed or expired: it could be either
    found = read("Best before 6 months from packing", "Rs 20", "15/11/26 B12")
    assert (found["status"], found["date"], found["guessed"]) == ("counted", date(2027, 5, 15), True)
    assert "check it on the pack" in " ".join(lines("14/05/2027"))


@pytest.mark.parametrize("line", ["Offer valid till 14/05/27", "Tel 040-12-34-56", "1/2 cup", "Rs 25.00", "Lic No 10012022000123", "May 10 g"])
def test_other_numbers_are_not_dates(line):
    assert read(line)["status"] == "missing"


def test_a_stamp_below_the_ingredients_is_not_an_ingredient():
    facts = read_facts(Label(("INGREDIENTS: Sugar, Salt\n15/11/26 B12\n14/05/27",)), "p1")
    assert next(f["value"] for f in facts if f["type"] == "ingredients") == "Sugar, Salt"
    assert read_dates(facts, NOW)["date"] == date(2027, 5, 14)


def test_time_between():
    assert between(NOW, date(2027, 1, 6)) == (0, 10)
    assert between(NOW, date(2027, 3, 12)) == (2, 13)
    assert between(NOW, date(2027, 6, 27)) == (6, 0)


def lines(text, locale="en-IN"):
    return date_lines(read_facts(Label((text,)), "p1"), locale, NOW)[0]


def test_sentences():
    assert lines("BEST BEFORE 12/03/2027")[0] == "Best before: 12 March 2027. 2 months and 13 days left from today."
    assert lines("EXP 28/12/2026")[0] == "Use by: 28 December 2026. 1 day left from today."
    assert lines("EXP 27/12/2026")[0].endswith("That is today.")
    assert lines("EXP 17/12/2026") == ["Use by: 17 December 2026. This date passed 10 days ago."]


@pytest.mark.parametrize("locale", LOCALES)
def test_every_language_fills_every_sentence(locale):
    for text in ("EXP 12/03/2027", "EXP 27/12/2026", "EXP 01/01/2026", "Best before 6 months from packing. PKD 11/2026", "Best before 1 year from packing", "14/05/2027", "15/11/26", "Rice"):
        assert all(line and "{" not in line for line in lines(text, locale))


def test_the_verb_is_plural_in_telugu():
    assert "13 రోజులు ఉన్నాయి" in lines("EXP 12/03/2027", "te-IN")[0]
    assert "1 రోజు ఉంది" in lines("EXP 28/12/2026", "te-IN")[0]


def test_dates_are_not_ingredients():
    facts = read_facts(Label(("INGREDIENTS: Sugar, Salt. Best before 6 months from packaging. Pkd: 15/11/2026",)), "p1")
    assert next(f["value"] for f in facts if f["type"] == "ingredients") == "Sugar, Salt"
    assert read_dates(facts, NOW)["date"] == date(2027, 5, 15)


@pytest.mark.parametrize("question,expected", [
    ("When does it expire?", "date"), ("How long can I use this?", "date"), ("దీని గడువు ఎప్పుడు?", "date"), ("ఎన్ని రోజులు వాడవచ్చు?", "date"),
    ("इसे कब तक खा सकते हैं?", "date"), ("ಎಷ್ಟು ದಿನ ಬಳಸಬಹುದು?", "date"), ("எவ்வளவு நாள் பயன்படுத்தலாம்?", "date"), ("Is there date syrup?", None)])
def test_questions(question, expected):
    assert label_topic({"intent": "label_info", "condition": "none", "target": "none"}, question) == expected


def test_the_question_is_suggested_only_with_a_date():
    assert "dates" in suggestions(read_facts(Label((f"EXP 12/03/{date.today().year + 1}",)), "p1"))
    assert "dates" not in suggestions(read_facts(Label(("Rice",)), "p1"))
