"""A photo that was hard to read gets one more try. No network calls."""

from dataclasses import replace
from io import BytesIO

from fastapi.testclient import TestClient
from PIL import Image, ImageDraw
import pytest

from app.domain import Label
from app.main import new_app
from app.photo import clearer
from app.providers import ProviderError, configure
from tests.test_scans import snapshot, submit

FULL = Label(("Ingredients: Water, sugar",), ((("Nutrition", "Per 100 ml"), ("Total sugars", "14.9 g"), ("Sodium", "20 mg")),))
PART = Label(("Ingredients: Water, sugar",), ((("Nutrition", "Per 100 ml"), ("Total sugars", "14.9 g"), ("Sodium", "??")),))
OTHER = Label(("Ingredients: Water, sugar",), ((("Nutrition", "Per 100 ml"), ("Total sugars", "19.9 g"), ("Sodium", "20 mg")),))


class Reader:
    def __init__(self, *replies):
        self.replies, self.photos = list(replies), []

    async def read(self, jpeg):
        self.photos.append(jpeg)
        reply = self.replies.pop(0)
        if isinstance(reply, Exception):
            raise reply
        return reply


def scan(*replies, **settings):
    reader = Reader(*replies)
    routes = replace(configure({}), reader=reader, **settings)
    with TestClient(new_app(routes)) as client:
        _, _, data = snapshot(client, submit(client, notice=routes.revision))
    return data, reader


def codes(data):
    return [i["code"] for i in data["issues"] if i["section"] == "label"]


def test_a_clear_photo_is_read_once():
    data, reader = scan(FULL)
    assert len(reader.photos) == 1 and codes(data) == [] and data["state"] == "ready"


@pytest.mark.parametrize("first", [ProviderError("unreadable"), ProviderError("invalid_output"), Label()])
def test_a_failed_photo_is_cleared_up_and_marked(first):
    data, reader = scan(first, FULL)
    assert len(data["nutrients"]) == 2 and codes(data) == ["hard_to_read"] and data["state"] == "partial"
    assert reader.photos[0] != reader.photos[1]


def test_a_fault_on_the_way_sends_the_same_photo_again(monkeypatch):
    monkeypatch.setattr("app.main.RETRY_PAUSE", 0)
    data, reader = scan(ProviderError("unavailable"), FULL)
    assert codes(data) == [] and reader.photos[0] == reader.photos[1]


def test_unread_amounts_are_filled_only_by_a_reading_that_agrees():
    data, _ = scan(PART, FULL)
    assert {n["nutrientId"] for n in data["nutrients"]} == {"totalSugars", "sodium"} and codes(data) == ["hard_to_read"]
    data, _ = scan(PART, OTHER)
    assert [n["amount"] for n in data["nutrients"]] == ["14.9"] and codes(data) == ["partial_label"]


def test_two_failures_are_reported_and_the_first_reading_is_kept():
    data, reader = scan(ProviderError("unreadable"), ProviderError("unreadable"))
    assert data["state"] == "failed" and codes(data) == ["unreadable"] and len(reader.photos) == 2
    data, _ = scan(PART, ProviderError("unreadable"))
    assert [n["amount"] for n in data["nutrients"]] == ["14.9"]


def test_the_second_look_counts_towards_the_limit():
    data, reader = scan(ProviderError("unreadable"), FULL, limit=1)
    assert data["state"] == "failed" and len(reader.photos) == 1


def test_clearer_lifts_print_out_of_the_dark():
    photo = Image.new("RGB", (600, 600), (30, 27, 16))
    draw = ImageDraw.Draw(photo)
    for line in range(100, 500, 40):
        draw.rectangle((100, line, 500, line + 5), fill=(16, 14, 8))
    stream = BytesIO()
    photo.save(stream, "JPEG", quality=95)
    with Image.open(BytesIO(clearer(stream.getvalue()))) as out:
        assert out.size == (600, 600) and out.mode == "L"
        assert out.getpixel((300, 280)) - out.getpixel((300, 262)) > 100
