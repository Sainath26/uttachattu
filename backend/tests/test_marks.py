from io import BytesIO

from PIL import Image, ImageDraw, ImageFilter
import pytest

from app.answers import TEXT, diet_lines, label_topic
from app.domain import Block, Label, add_mark, detail_lines, maker_lines, read_facts
from app.marks import find_mark

GREEN, BROWN, BLUE = (20, 130, 60), (125, 60, 30), (20, 60, 170)


def photo(colour=None, inner="dot", border="square", size=80, angle=0, back="white", spots=((600, 300),)):
    image = Image.new("RGB", (1000, 800), back)
    for left, top in spots if colour else ():
        mark = Image.new("RGB", (size * 4, size * 4), "white")
        draw, side = ImageDraw.Draw(mark), size * 4
        a, b = side * .24, side * .76
        draw_border = draw.rectangle if border == "square" else draw.ellipse
        draw_border((0, 0, side - 1, side - 1), outline=colour, width=side // 11)
        if inner == "dot":
            draw.ellipse((a, a, b, b), fill=colour)
        elif inner == "triangle":
            draw.polygon([(side / 2, a), (b, b), (a, b)], fill=colour)
        elif inner == "square":
            draw.rectangle((a, a, b, b), fill=colour)
        image.paste(mark.resize((size, size), Image.LANCZOS), (left, top))
    image = image.rotate(angle, fillcolor=back, resample=Image.BICUBIC).filter(ImageFilter.GaussianBlur(1))
    data = BytesIO()
    image.save(data, "JPEG", quality=85)
    return data.getvalue()


@pytest.mark.parametrize("size", (45, 80, 140))
@pytest.mark.parametrize("angle", (0, 4))
def test_both_marks_are_found(size, angle):
    assert find_mark(photo(GREEN, size=size, angle=angle))[0] == "veg"
    assert find_mark(photo(BROWN, "triangle", size=size, angle=angle))[0] == "nonveg"
    assert find_mark(photo(BROWN, size=size, angle=angle))[0] == "nonveg"


def test_the_mark_can_be_shown_on_the_photo():
    left, top, right, bottom = find_mark(photo(GREEN))[1]
    assert (left, top, right, bottom) == pytest.approx((.6, .375, .68, .475), abs=.01)


@pytest.mark.parametrize("data", [
    photo(), photo(BLUE), photo(GREEN, "none"), photo(GREEN, "square"), photo(GREEN, "triangle"),
    photo(GREEN, border="round"), photo(back=GREEN), photo(back=BROWN)],
    ids=("empty", "blue", "no dot", "inner square", "triangle", "round border", "green pack", "brown pack"))
def test_other_shapes_are_not_a_mark(data):
    assert find_mark(data) is None


def test_a_described_mark_needs_the_same_colour_in_the_photo():
    note = "A green square outline with a solid green circle inside."
    tilted = photo(GREEN, angle=0, border="round")
    assert find_mark(tilted, [(note, (.6, .375, .68, .475))])[0] == "veg"
    assert find_mark(photo(BROWN, border="round"), [(note, (.6, .375, .68, .475))]) is None
    assert find_mark(photo(), [(note, (.6, .375, .68, .475))]) is None


def test_two_different_marks_give_no_answer():
    facts = read_facts(Label(("Sugar",)), "p1")
    add_mark(facts, "p1", ("veg", (0, 0, .1, .1)))
    add_mark(facts, "p2", ("nonveg", (0, 0, .1, .1)))
    assert diet_lines(facts, "en-IN")[0] == TEXT["en-IN"]["diet"]["unclear"]


@pytest.mark.parametrize("line,expected", [
    ("100% VEGETARIAN", "veg"), ("Suitable for vegetarians", "veg"), ("NON-VEG", "nonveg"), ("Non Vegetarian", "nonveg"),
    ("Edible Vegetable Oil", None), ("Not suitable for vegetarians", None), ("Veg Biryani Masala", None)])
def test_printed_wording(line, expected):
    assert next((f["diet"] for f in read_facts(Label((line,)), "p1") if f["type"] == "diet"), None) == expected


def test_nothing_is_guessed_from_ingredients():
    sentence, ids = diet_lines(read_facts(Label(("INGREDIENTS: Chicken, Salt",)), "p1"), "en-IN")
    assert (sentence, ids) == (TEXT["en-IN"]["diet"]["missing"], [])


def test_the_maker_is_kept_as_printed_and_apart_from_other_lines():
    facts = read_facts(Label((
        "COMMODITY: RICE", "MFD", "11/2026", "MANUFACTURED BY: EXAMPLE FOODS PVT LTD,\nMAIN ROAD,\nSAMPLE TOWN - 500001",
        "BEST BEFORE: 12 MONTHS", "CUSTOMER CARE: 00000 00000")), "p1")
    maker = [line for _, line in maker_lines(facts)]
    assert maker == ["MANUFACTURED BY: EXAMPLE FOODS PVT LTD,", "MAIN ROAD,", "SAMPLE TOWN - 500001", "CUSTOMER CARE: 00000 00000"]
    assert not set(maker) & {line for _, line in detail_lines(facts)}


@pytest.mark.parametrize("question,expected", [
    ("Is this vegetarian?", "diet"), ("ఇది శాకాహారమా?", "diet"), ("ಇದು ಸಸ್ಯಾಹಾರವೇ?", "diet"), ("क्या यह शाकाहारी है?", "diet"),
    ("இது சைவமா?", "diet"), ("Who made this?", "maker"), ("దీన్ని ఏ కంపెనీ తయారు చేసింది?", "maker"),
    ("Does it have vegetable oil?", None), ("Is there veg oil?", None), ("When does it expire?", "date")])
def test_topics(question, expected):
    plan = {"intent": "label_info", "condition": "none", "target": "none"}
    assert label_topic(plan, question) == expected
    assert label_topic(plan | {"intent": "nutrient_amount"}, question) is None
