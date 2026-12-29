import asyncio
from dataclasses import replace
from decimal import Decimal
from io import BytesIO
import time

import httpx
import pytest
from fastapi.testclient import TestClient
from PIL import Image

from app.domain import Label, calculate, distinct_facts, read_facts
from app.main import new_app
from app.providers import Bulbul, FixtureTranslator, Sarvam, configure, parse_vision


def picture():
    stream = BytesIO()
    Image.new("RGB", (32, 32), "white").save(stream, "JPEG")
    return stream.getvalue()


def submit(client, *, notice="fixture-v1", request="unique-test-request", extra=None):
    return client.post("/v1/scans", files={"photo": ("label.jpg", picture(), "image/jpeg")},
                       data={"noticeRevision": notice, "locale": "ta-IN",
                             "requestId": request, "clientId": "test-client", **(extra or {})})


def snapshot(client, start):
    handle = start.json()
    url = f"/v1/scans/{handle['scanId']}"
    headers = {"Authorization": "Bearer " + handle["accessToken"], "X-Notice-Revision": "fixture-v1"}
    for _ in range(50):
        reply = client.get(url, headers=headers)
        assert reply.status_code == 200
        data = reply.json()
        if not data["pendingSections"]:
            return url, headers, data
        time.sleep(.01)
    pytest.fail("Scan did not complete")


def test_scan_and_portion_preserve_printed_values():
    with TestClient(new_app(configure({}))) as client:
        start = submit(client)
        assert start.status_code == 202
        url, headers, data = snapshot(client, start)
        assert data["localizedSections"][0]["text"].startswith("தண்ணீர், பால், சர்க்கரை")
        assert "வேர்க்கடலை இருக்கலாம்" in data["localizedSections"][1]["text"]
        change = client.patch(url, headers=headers, json={
            "revision": data["revision"], "requestId": "increase-size", "quantity": "250", "unit": "ml"})
        assert change.status_code == 200
        data = change.json()
        assert data["derived"][0]["displayAmount"] == "15"
        assert data["nutrients"][0]["amount"] == "6"
        assert not any(f["nutrientId"] == "addedSugars" for f in data["nutrients"])
        invalid = client.patch(url, headers=headers, json={
            "revision": data["revision"], "requestId": "incompatible", "quantity": "250", "unit": "g"})
        assert invalid.status_code == 422
        assert client.get(url, headers=headers).json()["derived"][0]["displayAmount"] == "15"


def test_notice_dedupe_and_deletion():
    with TestClient(new_app(configure({}))) as client:
        assert submit(client, notice="obsolete").status_code == 409
        first = submit(client)
        assert first.status_code == 202
        again = submit(client)
        assert again.json()["scanId"] == first.json()["scanId"]
        url, headers, _ = snapshot(client, first)
        assert client.get(url).status_code == 401
        assert client.delete(url, headers=headers).status_code == 204
        assert client.delete(url, headers=headers).status_code == 204
        assert client.get(url, headers=headers).status_code == 410


def test_partial_result_and_conflicts_cannot_create_total():
    first = Label(("Ingredients: Water, sugar",), ((("Nutrition", "Per 100 ml"), ("Total sugars", "14.9 g")),))
    second = Label((), ((("Nutrition", "Per 100 ml"), ("Total sugars", "19.9 g")),))
    unreadable = Label(("Ingredients: Water",), ((("Nutrition", ""), ("Total sugars", "1.5 g")),))
    facts = read_facts(first, "p1") + read_facts(second, "p2")
    retained, conflicts = distinct_facts(facts, set())
    assert calculate(retained, Decimal("250"), "ml") == []
    assert len(conflicts) == 1
    retained, _ = distinct_facts(facts, {conflicts[0][0]["id"]})
    assert calculate(retained, Decimal("250"), "ml")[0]["displayAmount"] == "37.25"
    incomplete = read_facts(unreadable, "p3")
    assert incomplete[0]["type"] == "ingredients"
    assert incomplete[1]["status"] == "unreadable"
    assert calculate(incomplete, Decimal("250"), "ml") == []


def test_sarvam_table_excludes_percentage_and_retains_units():
    table = "<table><tr><th>Nutrient</th><th>Per 100 ml</th><th>% RDA</th></tr>" \
            "<tr><td>Added Sugars</td><td>13.3 g</td><td>53.2%</td></tr></table>"
    parsed = parse_vision({"documents": [{"pages": [{"page_num": 1, "blocks": [
        {"reading_order": 1, "layout_tag": "table", "text": table}]}]}]})
    record = read_facts(parsed, "test")[0]
    assert (record["amount"], record["basisQuantity"]) == ("13.3", "100")
    assert len(record["sourceIds"]) == 3


def test_explanation_adapter_swap_keeps_nutrients_and_other_routes():
    class Replacement:
        async def explain(self, reference, locale):
            return "Test reference explanation."

    baseline = configure({})
    patched = replace(baseline, explainer=Replacement())
    assert all(getattr(baseline, attr) is getattr(patched, attr)
               for attr in ("reader", "translator", "speaker", "transcriber"))
    runs = []
    for route in (baseline, patched):
        with TestClient(new_app(route)) as client:
            url, headers, data = snapshot(client, submit(client))
            result = client.post(url + "/explanations", headers=headers, json={
                "factId": data["ingredients"][0]["id"], "code": "330", "locale": "ta-IN",
                "noticeRevision": "fixture-v1", "revision": data["revision"], "requestId": "example-explain"})
            assert result.status_code == 200
            runs.append((data["nutrients"], result.json()["text"]))
    assert runs[0][0] == runs[1][0]
    assert runs[0][1] != runs[1][1]


def test_routes_are_selected_independently_and_notice_tracks_processor_changes():
    settings = {
        "UTTACHATHU_MODE": "sarvam",
        "SARVAM_API_KEY": "not-a-real-key",
        "UTTACHATHU_ACCESS_KEY": "local-test",
        "UTTACHATHU_SARVAM_NOTICE": "Synthetic sample",
        "UTTACHATHU_TRANSLATION": "fixture",
    }
    initial = configure(settings)
    voiced = configure(settings | {"UTTACHATHU_SPEECH": "sarvam",
                                    "UTTACHATHU_SPEECH_NOTICE": "Synthetic text"})
    assert isinstance(voiced.speaker, Bulbul)
    assert initial.speaker is None
    assert type(initial.reader) is type(voiced.reader)
    assert isinstance(voiced.translator, FixtureTranslator)
    assert initial.revision != voiced.revision
    with pytest.raises(ValueError, match="Unknown translation adapter"):
        configure(settings | {"UTTACHATHU_TRANSLATION": "unregistered"})


def test_live_mode_can_be_open_to_everyone():
    settings = {"UTTACHATHU_MODE": "sarvam", "SARVAM_API_KEY": "not-a-real-key", "UTTACHATHU_SARVAM_NOTICE": "Synthetic sample"}
    for code in ({}, {"UTTACHATHU_ACCESS_KEY": ""}):
        with TestClient(new_app(configure(settings | code))) as client:
            assert client.get("/v1/capabilities").json()["fixture"] is False
            # A phone that still remembers the old code keeps working.
            assert client.get("/v1/capabilities", headers={"X-Demo-Key": "old"}).status_code == 200
    for missing in ("SARVAM_API_KEY", "UTTACHATHU_SARVAM_NOTICE"):
        with pytest.raises(ValueError, match="Live adapters require"):
            configure(settings | {missing: ""})


def test_a_rice_bag_shows_and_reads_its_details():
    said = []

    class Reader:
        async def read(self, jpeg):
            return Label(("COMMODITY : RAW RICE", "NET WEIGHT : 26 KG", "PACKED BY : EXAMPLE FOODS", "SAMPLE TOWN - 500001"))

    class Speaker:
        async def speak(self, text, locale):
            said.append(text)
            return b"audio"

    class Translator:
        async def translate(self, text, locale):
            return text.replace("RAW RICE", "அரிசி")

    routes = replace(configure({}), reader=Reader(), speaker=Speaker(), translator=Translator())
    with TestClient(new_app(routes)) as client:
        url, headers, data = snapshot(client, submit(client, notice=routes.revision))
        section = data["localizedSections"][0]
        assert (section["kind"], section["text"]) == ("details", "COMMODITY : அரிசி\nNET WEIGHT : 26 KG")
        reply = client.post(url + "/speech", headers=headers, json={
            "revision": data["revision"], "requestId": "read-details", "noticeRevision": routes.revision,
            "locale": "ta-IN", "sectionId": "details"})
        assert reply.status_code == 200
        assert said == ["இந்த லேபிளில் உள்ளவை. " + section["text"]]


def test_a_new_scan_replaces_one_whose_delete_was_lost():
    with TestClient(new_app(configure({}))) as client:
        url, headers, _ = snapshot(client, submit(client))
        second = submit(client, request="second-test-request")
        assert second.status_code == 202
        assert client.get(url, headers=headers).status_code == 410
        assert snapshot(client, second)[2]["state"] in {"ready", "partial"}


def test_six_photos_can_be_added_for_one_pack():
    with TestClient(new_app(configure({}))) as client:
        most = client.get("/v1/capabilities").json()["maxPhotos"]
        assert most == 6
        url, headers, data = snapshot(client, submit(client))
        for count in range(2, most + 2):
            reply = client.post(url + "/panels", headers=headers, files={"photo": ("label.jpg", picture(), "image/jpeg")},
                                data={"noticeRevision": "fixture-v1", "revision": data["revision"], "requestId": f"photo-number-{count}"})
            assert reply.status_code == (202 if count <= most else 429)
            if count <= most:
                for _ in range(50):
                    data = client.get(url, headers=headers).json()
                    if not data["pendingSections"]:
                        break
                    time.sleep(.01)


def test_a_brief_network_fault_while_waiting_is_ridden_out(monkeypatch):
    calls = []

    def handler(request):
        calls.append(request.url.path)
        if request.method == "POST":
            return httpx.Response(200, json={"job_id": "12345678-1234-1234-1234-123456789012"})
        if request.url.path.endswith("/status"):
            if sum(path.endswith("/status") for path in calls) == 1:
                raise httpx.ReadTimeout("slow")
            return httpx.Response(200, json={"status": "completed"})
        return httpx.Response(200, json={"documents": []})

    async def no_wait(_):
        pass

    monkeypatch.setattr("app.providers.asyncio.sleep", no_wait)
    assert asyncio.run(Sarvam("key", httpx.MockTransport(handler)).read(b"photo")).blocks == ()


def test_only_the_health_check_works_without_the_access_code():
    with TestClient(new_app(configure({"UTTACHATHU_ACCESS_KEY": "right"}))) as client:
        assert client.get("/health").json() == {"ok": True, "fixture": True}
        for path in ("/v1/capabilities", "/health/", "/openapi.json"):
            assert client.get(path).status_code == 401
            assert client.get(path, headers={"X-Demo-Key": "wrong"}).status_code == 401
        assert client.get("/v1/capabilities", headers={"X-Demo-Key": "right"}).status_code == 200
