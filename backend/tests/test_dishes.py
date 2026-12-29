import json

import httpx
import pytest
from fastapi.testclient import TestClient

from app.dishes import UNITS, check_dish
from app.main import new_app
from app.providers import Planning, configure

DOSA = {"kind": "food", "unit": "piece", "count": 2, "grams": 90, "kcalPer100g": 170}


def ask(client, text="2 dosa", notice="fixture-v1", **more):
    return client.post("/v1/dishes", json={"text": text, "noticeRevision": notice, **more})


def test_one_piece_is_worked_out_from_its_weight():
    assert check_dish(DOSA) == {"unit": "piece", "count": 2, "grams": 90, "kcal": 153}
    assert check_dish(DOSA | {"count": .5, "unit": "plate"})["count"] == .5
    assert check_dish(DOSA | {"kind": "neither"}) is None


@pytest.mark.parametrize("wrong", [
    {"kcalPer100g": 901}, {"kcalPer100g": -1}, {"grams": 0}, {"grams": 5000}, {"count": 0}, {"count": 51},
    {"count": "2"}, {"grams": True}, {"unit": "bucket"}, {"kind": "yes"}, {"grams": float("nan")}, {"kcalPer100g": None}])
def test_numbers_that_cannot_be_right_are_refused(wrong):
    with pytest.raises(ValueError):
        check_dish(DOSA | wrong)


def test_endpoint_reads_the_dish_and_the_number():
    with TestClient(new_app(configure({}))) as client:
        assert client.get("/v1/capabilities").json()["dishes"] is True
        assert ask(client).json() == {"known": True, "unit": "piece", "count": 2, "grams": 90, "kcal": 153}
        assert ask(client, "இட்லி").json()["kcal"] == 52
        assert ask(client, "table").json() == {"known": False}
        assert ask(client, notice="old").status_code == 409
        for bad in ("", "   ", "x" * 61):
            assert ask(client, bad).status_code == 422
        assert ask(client, name="Amma").status_code == 422  # nothing else may be sent along


def test_endpoint_needs_the_access_code_and_keeps_to_the_limit():
    with TestClient(new_app(configure({"UTTACHATHU_ACCESS_KEY": "k"}))) as client:
        assert ask(client).status_code == 401
        client.headers["X-Demo-Key"] = "k"
        replies = [ask(client).status_code for _ in range(101)]
        assert replies[:100] == [200] * 100 and replies[100] == 503


def test_live_request_carries_only_the_dish():
    seen = []

    def reply(request):
        seen.append(json.loads(request.content))
        return httpx.Response(200, json={"choices": [{"message": {"tool_calls": [{"function": {"arguments": json.dumps(DOSA)}}]}}]})

    import asyncio
    assert asyncio.run(Planning("key", httpx.MockTransport(reply)).dish("2 dosa")) == DOSA
    body = seen[0]
    assert body["model"] == "sarvam-105b" and json.loads(body["messages"][1]["content"]) == {"dish": "2 dosa"}
    assert body["tools"][0]["function"]["parameters"]["properties"]["unit"]["enum"] == list(UNITS)
