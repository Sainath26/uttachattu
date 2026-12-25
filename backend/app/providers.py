"""Provider settings and adapters. Application records contain no vendor types."""

import asyncio
from base64 import b64decode
from dataclasses import dataclass
from enum import StrEnum
from hashlib import sha256
from html.parser import HTMLParser
import os
from pathlib import Path
import re
from typing import Protocol
from uuid import UUID

import httpx

from .domain import Label


class Capability(StrEnum):
    OCR = "ocr"
    TRANSLATION = "translation"
    EXPLANATION = "explanation"
    SPEECH = "speech"
    TRANSCRIPTION = "transcription"


class ProviderError(Exception):
    def __init__(self, code):
        self.code = code
        super().__init__(code)


class Reader(Protocol):
    async def read(self, jpeg: bytes) -> Label: ...


class Translator(Protocol):
    async def translate(self, text: str, locale: str) -> str: ...


class Explainer(Protocol):
    async def explain(self, reference: dict, locale: str) -> str | None: ...


class Speaker(Protocol):
    async def speak(self, text: str, locale: str) -> bytes: ...


class Transcriber(Protocol):
    async def transcribe(self, wav: bytes, locale: str) -> str: ...


@dataclass(frozen=True)
class Routes:
    reader: Reader
    translator: Translator
    explainer: Explainer
    speaker: Speaker | None
    transcriber: Transcriber | None
    fixture: bool
    notice: str
    revision: str
    limit: int
    access_key: str | None


class FixtureReader:
    async def read(self, jpeg):
        return Label(("Ingredients: Water, milk, sugar, acidity regulator (INS 330)",
                      "May contain peanuts", "Net quantity: 250 ml"),
                     ((("Nutrition", "Per 100 ml"), ("Total sugars", "6 g"),
                       ("Energy", "40 kcal"), ("Protein", "0 g")),))


class FixtureTranslator:
    async def translate(self, text, locale):
        if locale == "ta-IN":
            return {"Water": "தண்ணீர்", "milk": "பால்", "sugar": "சர்க்கரை",
                    "peanuts": "வேர்க்கடலை"}.get(text, text)
        if locale == "te-IN":
            return {"Water": "నీరు", "milk": "పాలు", "sugar": "చక్కెర",
                    "peanuts": "వేరుశెనగలు"}.get(text, text)
        return text


class ReferenceExplainer:
    async def explain(self, reference, locale):
        return reference.get(locale)


class TableParser(HTMLParser):
    """Keep columns aligned. Decline merged tables that lack simple header evidence."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.rows = []
        self.row = None
        self.cell = None
        self.ambiguous = False

    def handle_starttag(self, tag, attrs):
        if tag == "tr":
            self.row = []
        if tag in {"td", "th"}:
            if any(key in {"colspan", "rowspan"} and value != "1" for key, value in attrs):
                self.ambiguous = True
            self.cell = []
        if tag == "br" and self.cell is not None:
            self.cell.append(" ")

    def handle_data(self, data):
        if self.cell is not None:
            self.cell.append(data)

    def handle_endtag(self, tag):
        if tag in {"td", "th"} and self.cell is not None and self.row is not None:
            self.row.append(" ".join("".join(self.cell).split()))
            self.cell = None
        if tag == "tr" and self.row is not None:
            self.rows.append(tuple(self.row))
            self.row = None


def parse_vision(result, partial=False):
    blocks, tables = [], []
    try:
        docs = result["documents"]
        for doc in docs:
            partial = partial or bool(doc.get("partial") or doc.get("error"))
            for page in sorted(doc.get("pages") or [], key=lambda p: p["page_num"]):
                for block in sorted(page["blocks"], key=lambda b: b["reading_order"]):
                    value = block["text"]
                    if block["layout_tag"] == "table":
                        parser = TableParser()
                        parser.feed(value)
                        if parser.ambiguous or not parser.rows:
                            partial = True
                        else:
                            tables.append(tuple(parser.rows))
                    elif block["layout_tag"] not in {"image", "figure", "signature"}:
                        blocks.append(value)
    except (KeyError, TypeError, ValueError, AttributeError) as exc:
        raise ProviderError("invalid_output") from exc
    return Label(tuple(blocks), tuple(tables), partial)


class Sarvam:
    BASE = "https://api.sarvam.ai"

    def __init__(self, key, transport=None):
        self.headers = {"api-subscription-key": key}
        self.transport = transport

    def client(self):
        return httpx.AsyncClient(base_url=self.BASE, headers=self.headers,
                                 timeout=8, transport=self.transport)

    @staticmethod
    def json(response):
        try:
            if response.status_code == 429:
                raise ProviderError("throttled")
            response.raise_for_status()
            answer = response.json()
            if not isinstance(answer, dict):
                raise ValueError
            return answer
        except (httpx.HTTPError, ValueError) as exc:
            raise ProviderError("unavailable" if response.is_error else "invalid_output") from exc

    async def read(self, jpeg):
        async with self.client() as client:
            job = self.json(await client.post("/doc-ai/v1/job/parse",
                files={"file": ("label.jpg", jpeg, "image/jpeg")},
                data={"language": "en-IN", "output_format": "html"}))
            try:
                job_id = str(UUID(job["job_id"]))
            except (KeyError, ValueError, TypeError, AttributeError) as exc:
                raise ProviderError("invalid_output") from exc
            route = "/doc-ai/v1/job/" + job_id
            while True:
                reply = await client.get(route + "/status")
                if reply.status_code in (429, 502, 503, 504):
                    try:
                        delay = max(1, float(reply.headers.get("Retry-After", "1")))
                    except ValueError:
                        delay = 1
                    await asyncio.sleep(delay)
                    reply = await client.get(route + "/status")
                status = self.json(reply).get("status")
                if status in {"completed", "partially_completed"}:
                    return parse_vision(self.json(await client.get(route + "/results")),
                                        status == "partially_completed")
                if status not in {"pending", "running", "processing", "queued", "in_progress"}:
                    raise ProviderError("unreadable")
                await asyncio.sleep(1)

    async def translate(self, text, locale):
        if locale == "en-IN":
            return text
        if len(text) > 2000:
            raise ProviderError("invalid_input")
        async with self.client() as client:
            reply = self.json(await client.post("/translate", json={
                "input": text, "source_language_code": "en-IN",
                "target_language_code": locale, "model": "sarvam-translate:v1",
                "numerals_format": "international",
            }))
        value = reply.get("translated_text")
        if not isinstance(value, str) or not value.strip():
            raise ProviderError("invalid_output")
        if re.findall(r"\d+(?:\.\d+)?", value) != re.findall(r"\d+(?:\.\d+)?", text):
            raise ProviderError("invalid_output")
        return value


class Bulbul(Sarvam):
    async def speak(self, text, locale):
        if len(text) > 2500:
            raise ProviderError("invalid_input")
        async with self.client() as client:
            reply = self.json(await client.post("/text-to-speech", json={
                "text": text, "language_code": locale,
                "model": "bulbul:v3", "speaker": "shubh", "output_audio_codec": "mp3",
            }))
        try:
            encoded = reply["audios"][0]
            if len(encoded) > 4_000_000:
                raise ValueError
            audio = b64decode(encoded, validate=True)
        except (KeyError, IndexError, TypeError, ValueError) as exc:
            raise ProviderError("invalid_output") from exc
        if len(audio) < 4 or not (audio.startswith(b"ID3") or audio[0] == 0xff and audio[1] & 0xe0 == 0xe0):
            raise ProviderError("invalid_output")
        return audio


def local_settings():
    settings = {}
    path = Path(__file__).resolve().parents[2] / ".env"
    if path.is_file():
        for line in path.read_text(encoding="utf-8-sig").splitlines():
            key, separator, value = line.partition("=")
            if separator and key.strip().isidentifier():
                settings[key.strip()] = value.strip().strip('"').strip("'")
    return settings | dict(os.environ)


def configure(settings):
    mode = settings.get("UTTACHATHU_MODE", "fixture")
    if mode not in {"sarvam", "fixture"}:
        raise ValueError("Unknown UTTACHATHU_MODE")
    def route(capability, default, accepted):
        name = settings.get("UTTACHATHU_" + capability.upper(), default)
        if name not in accepted:
            raise ValueError(f"Unknown {capability} adapter")
        return name

    ocr = route("ocr", mode, {"fixture", "sarvam"})
    translation = route("translation", mode, {"fixture", "sarvam"})
    route("explanation", "reference", {"reference"})
    speech = route("speech", "disabled", {"disabled", "sarvam"})
    route("transcription", "disabled", {"disabled"})
    live = "sarvam" in (ocr, translation, speech)
    key = settings.get("SARVAM_API_KEY")
    access_key = settings.get("UTTACHATHU_ACCESS_KEY")
    notice = settings.get("UTTACHATHU_SARVAM_NOTICE")
    speech_notice = settings.get("UTTACHATHU_SPEECH_NOTICE")
    if live and not (key and access_key and notice):
        raise ValueError("Live adapters require a local API key, private access key and processing notice")
    if speech == "sarvam" and not speech_notice:
        raise ValueError("Speech requires a processing notice")
    if not live:
        return Routes(FixtureReader(), FixtureTranslator(), ReferenceExplainer(), None, None, True,
                      "Local test server only. This mode uses a fixed synthetic label.",
                      "fixture-v1", 100, access_key)
    disclosure = " ".join(filter(None, [notice, speech_notice if speech == "sarvam" else None]))
    revision = "route-" + sha256(f"{ocr}/{translation}/{speech}/{disclosure}".encode()).hexdigest()[:16]
    limit = int(settings.get("UTTACHATHU_REQUEST_LIMIT", "30"))
    if limit < 1:
        raise ValueError("UTTACHATHU_REQUEST_LIMIT must be positive")
    return Routes(Sarvam(key) if ocr == "sarvam" else FixtureReader(),
                  Sarvam(key) if translation == "sarvam" else FixtureTranslator(),
                  ReferenceExplainer(), Bulbul(key) if speech == "sarvam" else None, None,
                  ocr == "fixture", disclosure, revision, limit, access_key)
