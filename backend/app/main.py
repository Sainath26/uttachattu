"""Private single-process scan API."""

import asyncio
from contextlib import asynccontextmanager
from dataclasses import dataclass, field
from datetime import datetime, timedelta, timezone
from decimal import Decimal, InvalidOperation
from hashlib import sha256
from io import BytesIO
import re
import secrets

from fastapi import FastAPI, File, Form, Header, HTTPException, Request, UploadFile
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse, Response
from PIL import Image, ImageOps, UnidentifiedImageError
from pydantic import BaseModel, Field
import httpx

from .domain import REFERENCES, calculate, distinct_facts, read_facts
from .providers import ProviderError, configure, local_settings


MAX_BYTES = 5 * 1024 * 1024
MAX_PIXELS = 12_000_000
LOCALES = ("en-IN", "ta-IN", "te-IN")
PROCESSING_ERRORS = (ProviderError, httpx.HTTPError, TimeoutError)


def utcnow():
    return datetime.now(timezone.utc)


def fail(status, code):
    raise HTTPException(status, code)


class Change(BaseModel):
    revision: int
    requestId: str = Field(min_length=8, max_length=80)
    locale: str | None = None
    quantity: str | None = Field(default=None, max_length=24)
    unit: str | None = None
    evidenceId: str | None = None


class SectionRequest(BaseModel):
    revision: int
    requestId: str = Field(min_length=8, max_length=80)
    noticeRevision: str
    locale: str
    factId: str | None = None
    sectionId: str | None = None
    code: str | None = Field(default=None, max_length=12)


@dataclass
class Scan:
    id: str
    token: str
    locale: str
    expires: datetime
    revision: int = 1
    state: str = "reading"
    panels: list = field(default_factory=list)
    facts: list = field(default_factory=list)
    sections: list = field(default_factory=list)
    issues: list = field(default_factory=list)
    picks: set = field(default_factory=set)
    requests: dict = field(default_factory=dict)
    quantity: tuple | None = None
    job: asyncio.Task | None = None
    deleted: bool = False

    def bump(self):
        self.revision += 1

    def handle(self):
        return {"scanId": self.id, "accessToken": self.token, "revision": self.revision,
                "expiresAt": self.expires.isoformat(), "pollAfterMs": 600}

    def snapshot(self):
        facts, conflicts = distinct_facts(self.facts, self.picks)
        derived = calculate(facts, *self.quantity) if self.quantity else []
        return {"scanId": self.id, "revision": self.revision, "expiresAt": self.expires.isoformat(),
                "state": "partial" if self.state == "ready" and (self.issues or conflicts) else self.state,
                "pendingSections": ["label"] if self.state == "reading" else
                                   ["translation"] if self.state == "translating" else [],
                "locale": self.locale, "panels": self.panels, "facts": self.facts,
                "ingredients": [f for f in facts if f["type"] == "ingredients"],
                "declarations": [f for f in facts if f["type"] == "declaration"],
                "nutrients": [f for f in facts if f["type"] == "nutrient"],
                "packs": [f for f in facts if f["type"] == "pack"], "derived": derived,
                "localizedSections": self.sections, "issues": self.issues,
                "conflicts": conflicts, "pollAfterMs": 600}


def new_app(routes=None):
    routes = routes or configure(local_settings())
    scans = {}
    creations = {}
    active_reads = 0
    uploads = 0
    speech_calls = 0

    def cleanup():
        now = utcnow()
        for scan in list(scans.values()):
            if now >= scan.expires:
                if scan.job:
                    scan.job.cancel()
                scan.facts.clear()
                scan.sections.clear()
                scan.panels.clear()
                scan.requests.clear()
                scan.quantity = None
                if now > scan.expires + timedelta(minutes=1):
                    scans.pop(scan.id, None)
        for key, (_, session) in list(creations.items()):
            if session.expires <= now:
                creations.pop(key, None)

    @asynccontextmanager
    async def lifespan(app):
        async def sweep():
            while True:
                await asyncio.sleep(5)
                cleanup()
        task = asyncio.create_task(sweep())
        try:
            yield
        finally:
            pending = [s.job for s in scans.values() if s.job and not s.job.done()]
            for item in [task, *pending]:
                item.cancel()
            await asyncio.gather(task, *pending, return_exceptions=True)

    app = FastAPI(title="Uttachathu", lifespan=lifespan, docs_url=None, redoc_url=None)

    @app.middleware("http")
    async def no_cache(request: Request, next_handler):
        if routes.access_key and not secrets.compare_digest(
            request.headers.get("X-Demo-Key", "").encode(), routes.access_key.encode()
        ):
            return JSONResponse({"code": "access_required"}, 401)
        response = await next_handler(request)
        response.headers["Cache-Control"] = "no-store"
        return response

    @app.exception_handler(HTTPException)
    async def public_error(request, error):
        return JSONResponse({"code": str(error.detail)}, error.status_code)

    @app.exception_handler(RequestValidationError)
    async def validation_error(request, error):
        return JSONResponse({"code": "invalid_input"}, 422)

    def check_notice(revision):
        if revision != routes.revision:
            fail(409, "policy_changed")

    def check_locale(locale):
        if locale not in LOCALES:
            fail(422, "unsupported_locale")

    def find_scan(scan_id, authorization, allow_deleted=False):
        cleanup()
        scan = scans.get(scan_id)
        if not scan or not secrets.compare_digest(
            (authorization or "").encode(), ("Bearer " + scan.token).encode()
        ):
            fail(401, "scan_access_required")
        if utcnow() >= scan.expires or (scan.deleted and not allow_deleted):
            fail(410, "expired")
        return scan

    def issue(scan, section, code):
        scan.issues.append({"section": section, "code": code,
                            "retryAction": "retake" if section == "label" else "retry"})

    def open_read_slot():
        nonlocal active_reads, uploads
        if active_reads >= 2:
            fail(429, "busy")
        if uploads >= routes.limit:
            fail(429, "budget_exhausted")
        active_reads += 1
        uploads += 1

    async def image_bytes(photo):
        if photo.content_type != "image/jpeg":
            fail(415, "jpeg_required")
        try:
            payload = await photo.read(MAX_BYTES + 1)
            if len(payload) > MAX_BYTES:
                fail(413, "image_too_large")
            with Image.open(BytesIO(payload), formats=["JPEG"]) as image:
                if image.width * image.height > MAX_PIXELS:
                    fail(413, "image_too_large")
                clean = BytesIO()
                source = ImageOps.exif_transpose(image).convert("RGB")
                source.info.clear()
                source.save(clean, "JPEG", quality=92)
                return clean.getvalue()
        except Image.DecompressionBombError:
            fail(413, "image_too_large")
        except (UnidentifiedImageError, OSError, ValueError):
            fail(415, "invalid_jpeg")
        finally:
            await photo.close()

    async def translate_scan(scan):
        scan.state = "translating"
        scan.bump()
        scan.sections = []
        scan.issues = [i for i in scan.issues if i["section"] != "translation"]
        ends = ("contains", "mayContain")
        qualifier_text = {
            "en-IN": ("Contains", "May contain"),
            "ta-IN": ("உள்ளது", "இருக்கலாம்"),
            "te-IN": ("ఉంది", "ఉండవచ్చు"),
        }
        try:
            async with asyncio.timeout(10):
                for fact in distinct_facts(scan.facts, scan.picks)[0]:
                    if fact["type"] not in {"ingredients", "declaration"}:
                        continue
                    raw = fact["value"]
                    try:
                        # Split list separators outside parentheses, preserving printed order.
                        parts = re.split(r",\s*(?![^()]*\))", raw)
                        translated = ", ".join([await routes.translator.translate(p, scan.locale) for p in parts])
                        qualifier = fact.get("qualifier")
                        if qualifier in ends:
                            wording = qualifier_text[scan.locale][ends.index(qualifier)]
                            translated = f"{wording} {translated}" if scan.locale == "en-IN" else f"{translated} {wording}"
                        language = scan.locale
                    except PROCESSING_ERRORS:
                        issue(scan, "translation", "translation_unavailable")
                        translated, language = fact["original"], "en-IN"
                    scan.sections.append({"id": fact["id"], "locale": language, "sourceIds": [fact["id"]],
                                          "text": translated, "original": fact["original"], "origin": "printed",
                                          "kind": fact["type"], "playback": routes.speaker is not None})
                    scan.bump()
        except TimeoutError:
            issue(scan, "translation", "timeout")
        scan.state = "ready"
        scan.bump()

    async def process(scan, data, panel):
        nonlocal active_reads
        try:
            async with asyncio.timeout(20):
                label = await routes.reader.read(data)
            scanned = read_facts(label, panel)
            if (label.partial or any(f["status"] == "unreadable" for f in scanned) or
                    not any(f["type"] == "nutrient" for f in scanned)):
                issue(scan, "label", "partial_label")
            if not scanned:
                raise ProviderError("unreadable")
            scan.facts.extend(scanned)
            scan.picks.clear()
        except PROCESSING_ERRORS as exc:
            code = "timeout" if isinstance(exc, TimeoutError) else getattr(exc, "code", "unavailable")
            issue(scan, "label", code)
            if not scan.facts:
                scan.state = "failed"
                scan.bump()
                return
        finally:
            del data
        await translate_scan(scan)

    def enqueue(scan, data, panel):
        def release_slot(_):
            nonlocal active_reads
            active_reads -= 1

        scan.job = asyncio.create_task(process(scan, data, panel))
        scan.job.add_done_callback(release_slot)

    def check_write(scan, revision, request_id, payload):
        if not 8 <= len(request_id) <= 80:
            fail(422, "invalid_request_id")
        prior = scan.requests.get(request_id)
        if prior is not None:
            if prior != payload:
                fail(409, "request_id_reused")
            return False
        if scan.revision != revision:
            fail(409, "stale_revision")
        if scan.state in {"reading", "translating"}:
            fail(409, "scan_busy")
        return True

    @app.get("/health")
    async def health():
        return {"ok": True, "fixture": routes.fixture}

    @app.get("/v1/capabilities")
    async def capabilities():
        return {"textLocales": LOCALES,
                "speechLocales": LOCALES if routes.speaker else [],
                "questionLocales": LOCALES if routes.transcriber else [],
                "noticeRevision": routes.revision, "photoNotice": routes.notice,
                "fixture": routes.fixture, "maxBytes": MAX_BYTES, "maxPixels": MAX_PIXELS}

    @app.post("/v1/scans", status_code=202)
    async def start(photo: UploadFile = File(), locale: str = Form(),
                    noticeRevision: str = Form(), requestId: str = Form(),
                    clientId: str = Form(min_length=8, max_length=80)):
        check_notice(noticeRevision)
        check_locale(locale)
        if not 8 <= len(requestId) <= 80:
            fail(422, "invalid_request_id")
        data = await image_bytes(photo)
        digest = (sha256(data).hexdigest(), locale)
        key = (clientId, requestId)
        cleanup()
        if key in creations:
            previous, scan = creations[key]
            if previous != digest:
                fail(409, "request_id_reused")
            if scan.deleted:
                fail(410, "expired")
            return scan.handle()
        if any(cid == clientId and not scan.deleted for (cid, _), (_, scan) in creations.items()):
            fail(409, "active_scan")
        open_read_slot()
        scan = Scan(secrets.token_urlsafe(12), secrets.token_urlsafe(24), locale, utcnow() + timedelta(minutes=10))
        scans[scan.id] = scan
        creations[key] = (digest, scan)
        scan.panels = [{"id": "p1"}]
        enqueue(scan, data, "p1")
        return scan.handle()

    @app.get("/v1/scans/{scan_id}")
    async def get(scan_id: str, authorization: str | None = Header(default=None)):
        return find_scan(scan_id, authorization).snapshot()

    @app.post("/v1/scans/{scan_id}/panels", status_code=202)
    async def append(scan_id: str, photo: UploadFile = File(), revision: int = Form(),
                     noticeRevision: str = Form(), requestId: str = Form(),
                     authorization: str | None = Header(default=None)):
        scan = find_scan(scan_id, authorization)
        check_notice(noticeRevision)
        data = await image_bytes(photo)
        identity = ("panel", sha256(data).hexdigest())
        if not check_write(scan, revision, requestId, identity):
            return scan.snapshot()
        if len(scan.panels) >= 3:
            fail(429, "too_many_panels")
        open_read_slot()
        panel = f"p{len(scan.panels) + 1}"
        scan.panels.append({"id": panel})
        scan.requests[requestId] = identity
        scan.state = "reading"
        scan.bump()
        enqueue(scan, data, panel)
        return scan.snapshot()

    @app.patch("/v1/scans/{scan_id}")
    async def change(scan_id: str, body: Change, authorization: str | None = Header(default=None),
                     x_notice_revision: str | None = Header(default=None)):
        scan = find_scan(scan_id, authorization)
        identity = ("change", body.locale, body.quantity, body.unit, body.evidenceId)
        if not check_write(scan, body.revision, body.requestId, identity):
            return scan.snapshot()
        if sum(x is not None for x in (body.locale, body.quantity, body.evidenceId)) != 1:
            fail(422, "one_change_required")
        if body.locale:
            check_notice(x_notice_revision)
            check_locale(body.locale)
            scan.locale = body.locale
            scan.state = "translating"
            scan.sections = []
            scan.job = asyncio.create_task(translate_scan(scan))
        elif body.quantity is not None:
            try:
                amount = Decimal(body.quantity)
            except InvalidOperation:
                fail(422, "invalid_quantity")
            if not amount.is_finite() or amount <= 0 or amount > 10000:
                fail(422, "invalid_quantity")
            if not any(f.get("basisUnit") == body.unit for f in distinct_facts(scan.facts, scan.picks)[0]):
                fail(422, "incompatible_unit")
            scan.quantity = (amount, body.unit)
        else:
            for group in distinct_facts(scan.facts, scan.picks)[1]:
                if any(f["id"] == body.evidenceId for f in group):
                    scan.picks.add(body.evidenceId)
                    break
            else:
                fail(422, "invalid_evidence")
        scan.requests[body.requestId] = identity
        scan.bump()
        return scan.snapshot()

    @app.post("/v1/scans/{scan_id}/explanations")
    async def explain(scan_id: str, body: SectionRequest, authorization: str | None = Header(default=None)):
        scan = find_scan(scan_id, authorization)
        check_notice(body.noticeRevision)
        if scan.revision != body.revision or scan.locale != body.locale:
            fail(409, "stale_revision")
        fact = next((f for f in scan.facts if f["id"] == body.factId and f["type"] == "ingredients"), None)
        code = body.code or ""
        reference = REFERENCES.get(code)
        if not fact or not reference or not re.search(rf"(?<![\d.]){re.escape(code)}(?![\d.(])", fact["original"]):
            return {"available": False}
        async with asyncio.timeout(10):
            text = await routes.explainer.explain(reference, scan.locale)
        return {"available": bool(text), "text": text, "sourceIds": [fact["id"]],
                "references": [{"id": reference["id"], "url": reference["url"]}]}

    @app.post("/v1/scans/{scan_id}/speech")
    async def speak(scan_id: str, body: SectionRequest, authorization: str | None = Header(default=None)):
        nonlocal speech_calls
        scan = find_scan(scan_id, authorization)
        check_notice(body.noticeRevision)
        if scan.revision != body.revision or scan.locale != body.locale:
            fail(409, "stale_revision")
        part = next((p for p in scan.sections if p["id"] == body.sectionId and p["locale"] == body.locale), None)
        if not part or not routes.speaker:
            fail(422, "speech_unavailable")
        prior = scan.requests.get(body.requestId)
        identity = ("speech", body.sectionId, body.revision)
        if prior is not None:
            fail(410 if prior == identity else 409, "audio_expired" if prior == identity else "request_id_reused")
        if speech_calls >= routes.limit:
            fail(429, "budget_exhausted")
        speech_calls += 1
        scan.requests[body.requestId] = identity
        try:
            async with asyncio.timeout(10):
                audio = await routes.speaker.speak(part["text"], body.locale)
        except PROCESSING_ERRORS:
            fail(503, "speech_unavailable")
        return Response(audio, media_type="audio/mpeg")

    @app.delete("/v1/scans/{scan_id}", status_code=204)
    async def delete(scan_id: str, authorization: str | None = Header(default=None)):
        scan = find_scan(scan_id, authorization, allow_deleted=True)
        scan.deleted = True
        if scan.job:
            scan.job.cancel()
        scan.facts.clear()
        scan.sections.clear()
        scan.panels.clear()
        scan.requests.clear()
        scan.quantity = None
        return Response(status_code=204)

    return app
