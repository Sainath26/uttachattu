"""Opt-in integration check using a synthetic test label and real Sarvam calls."""

import asyncio
import os
import time

from fastapi.testclient import TestClient
import pytest

from app.main import new_app
from app.providers import Bulbul, configure, local_settings
from tools.ocr_trial import fixture


@pytest.mark.live
def test_synthetic_label_reaches_tamil_result():
    if os.environ.get("UTTACHATHU_LIVE_TEST") != "1":
        pytest.skip("Set UTTACHATHU_LIVE_TEST=1 to allow synthetic Sarvam requests.")
    settings = local_settings()
    routes = configure(settings | {
        "UTTACHATHU_MODE": "sarvam",
        "UTTACHATHU_ACCESS_KEY": "integration-test",
        "UTTACHATHU_SARVAM_NOTICE": "Synthetic test label submitted to Sarvam.",
        "UTTACHATHU_REQUEST_LIMIT": "20",
    })
    with TestClient(new_app(routes), headers={"X-Demo-Key": "integration-test"}) as client:
        started = time.monotonic()
        reply = client.post("/v1/scans",
            files={"photo": ("test.jpg", fixture(), "image/jpeg")},
            data={"locale": "ta-IN", "noticeRevision": routes.revision,
                  "requestId": "live-ocr-test", "clientId": "test-runner"})
        assert reply.status_code == 202
        handle = reply.json()
        path = "/v1/scans/" + handle["scanId"]
        headers = {"Authorization": "Bearer " + handle["accessToken"]}
        try:
            while time.monotonic() < started + 33:
                snapshot = client.get(path, headers=headers).json()
                if not snapshot["pendingSections"]:
                    break
                time.sleep(.25)
            assert not snapshot["pendingSections"], snapshot["state"]
            assert snapshot["state"] == "ready", snapshot["issues"]
            localized = snapshot["localizedSections"]
            assert {row["locale"] for row in localized} == {"ta-IN"}
            assert any("இருக்கலாம்" in row["text"] for row in localized)
            reply = client.patch(path, headers=headers, json={
                "revision": snapshot["revision"], "requestId": "live-portion",
                "quantity": "250", "unit": "ml",
            })
            assert reply.status_code == 200
            quantities = {x["nutrientId"]: x["displayAmount"] for x in reply.json()["derived"]}
            assert quantities["totalSugars"] == "15"
            assert quantities["addedSugars"] == "11.25"
            print(f"Synthetic scan to Tamil and portion calculation: {time.monotonic() - started:.2f}s")
        finally:
            client.delete(path, headers=headers)


@pytest.mark.live
def test_bulbul_returns_mp3_for_tamil_label_text():
    if os.environ.get("UTTACHATHU_LIVE_TEST") != "1":
        pytest.skip("Set UTTACHATHU_LIVE_TEST=1 to allow synthetic Sarvam requests.")
    key = local_settings().get("SARVAM_API_KEY")
    assert key, "Configure a local Sarvam API key."
    audio = asyncio.run(Bulbul(key).speak("மொத்த சர்க்கரை ஆறு கிராம்.", "ta-IN"))
    assert len(audio) > 128
