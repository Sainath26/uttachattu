"""Private single-process scan API."""

import asyncio
from contextlib import asynccontextmanager
from dataclasses import dataclass, field
from datetime import datetime, timedelta, timezone
from decimal import Decimal, InvalidOperation
from hashlib import sha256
from io import BytesIO
import logging
import re
import secrets
from time import monotonic
from typing import Literal
import wave

from fastapi import FastAPI, File, Form, Header, HTTPException, Request, UploadFile
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse, Response
from PIL import Image, ImageOps, UnidentifiedImageError
from pydantic import BaseModel, ConfigDict, Field
import httpx

from .answers import CARRIED, LOCALES, SUGGESTIONS, TEXT, agree, build, check_plan, date_lines, diet_lines, label_topic, nutrition_text, spoken_amount, suggestions, who_section
from .dates import read_dates
from .dishes import check_dish
from .domain import ALLERGENS, add_mark, allergens_in, calculate, detail_lines, distinct_facts, ingredient_items, maker_lines, read_facts, split_items
from .marks import find_mark
from .photo import clearer
from .providers import ProviderError, configure, local_settings
from .reference import References


MAX_BYTES = 5 * 1024 * 1024
MAX_PIXELS = 12_000_000
MAX_AUDIO_BYTES = 600 * 1024
MAX_AUDIO_SECONDS = 15.5  # 15 seconds, plus a little for the recorder's last buffer
MAX_QUESTIONS = 20
MAX_PHOTOS = 6  # ingredients, nutrition, the front, the date stamp, and two more tries
BATCH_LINES, BATCH_CHARS = 20, 1800
QUALIFIERS = {
    "en-IN": {"contains": "Contains {x}", "mayContain": "May contain {x}"},
    "ta-IN": {"contains": "{x} உள்ளது", "mayContain": "{x} இருக்கலாம்"},
    "te-IN": {"contains": "{x} ఉంది", "mayContain": "{x} ఉండవచ్చు"},
    "hi-IN": {"contains": "{x} है", "mayContain": "{x} हो सकता है"},
    "kn-IN": {"contains": "{x} ಇದೆ", "mayContain": "{x} ಇರಬಹುದು"},
}
LOG = logging.getLogger("uvicorn.error")
SECOND_LOOK_SECONDS = 20
RETRY_PAUSE = 1  # seconds before a photo is sent again after a fault on the way
READ_SECONDS = 35  # large, busy photos such as a rice bag take longer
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
    itemId: str | None = Field(default=None, max_length=12)
    answerId: str | None = Field(default=None, max_length=12)
    quantity: str | None = Field(default=None, max_length=24)
    unit: Literal["g", "ml"] | None = None


class Profile(BaseModel):
    """Codes only. An extra key, such as a name, is refused."""
    model_config = ConfigDict(extra="forbid")
    conditions: list[Literal["diabetes", "high_blood_pressure"]] = Field(default=[], max_length=2)
    allergens: list[Literal[tuple(ALLERGENS)]] = Field(default=[], max_length=len(ALLERGENS))


class Dish(BaseModel):
    model_config = ConfigDict(extra="forbid")
    noticeRevision: str
    text: str = Field(max_length=60)


class Question(BaseModel):
    model_config = ConfigDict(extra="forbid")
    text: str | None = Field(default=None, max_length=300)
    suggestion: Literal[tuple(SUGGESTIONS)] | None = None
    locale: str
    profile: Profile = Profile()
    followsAnswerId: str | None = Field(default=None, max_length=12)
    revision: int
    noticeRevision: str
    requestId: str = Field(min_length=8, max_length=80)


def positive(text):
    try:
        amount = Decimal(text)
    except InvalidOperation:
        fail(422, "invalid_quantity")
    if not amount.is_finite() or amount <= 0 or amount > 10000:
        fail(422, "invalid_quantity")
    return amount


def unread(facts):
    """Nutrients that are on the label but whose amount could not be read."""
    return {f["nutrientId"] for f in facts if f["type"] == "nutrient_fragment"} - {f["nutrientId"] for f in facts if f["type"] == "nutrient"}


def worth(facts):
    """How much of a label was read: amounts first, then allergens and ingredients."""
    kinds = [f["type"] for f in facts]
    return kinds.count("nutrient"), -len(unread(facts)), sum(k in {"declaration", "ingredients", "pack"} for k in kinds)


def differs(first, second):
    """Whether two readings of one photo disagree on an amount. Then neither can be preferred."""
    def amounts(facts):
        return {(f["nutrientId"], f["unit"], f["basisKind"], f["basisQuantity"]): f["amount"] for f in facts if f["type"] == "nutrient"}
    one, two = amounts(first), amounts(second)
    return any(one[key] != two[key] for key in one.keys() & two.keys())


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
    hard: bool = False  # some photo was readable only after clearing it up, so its amounts need checking
    cut_off: bool = False  # the reader reported a partial result for some photo
    translations: dict = field(default_factory=dict)
    answers: list = field(default_factory=list)
    calls: dict = field(default_factory=dict)  # request ID to (input, task), so a repeat costs nothing
    asked: int = 0
    epoch: int = 0  # changes whenever earlier answers stop applying

    def bump(self):
        self.revision += 1

    def drop_answers(self):
        self.epoch += 1
        self.answers.clear()

    def clear(self):
        self.drop_answers()
        for task in [self.job, *(task for _, task in self.calls.values())]:
            if task:
                task.cancel()
        for store in (self.facts, self.sections, self.panels, self.requests, self.translations, self.calls, self.issues):
            store.clear()
        self.quantity = None

    def view(self):
        facts, conflicts = distinct_facts(self.facts, self.picks)
        return {"facts": facts, "conflicts": conflicts, "items": ingredient_items(facts),
                "partial": any(i["section"] == "label" for i in self.issues) or
                any(f.get("incomplete") for f in facts)}

    def handle(self):
        return {"scanId": self.id, "accessToken": self.token, "revision": self.revision,
                "expiresAt": self.expires.isoformat(), "pollAfterMs": 600}

    def snapshot(self):
        facts, conflicts = distinct_facts(self.facts, self.picks)
        derived = calculate(facts, *self.quantity) if self.quantity else []
        packs = [f for f in facts if f["type"] == "pack"]
        pack_totals = [line for pack in packs for line in calculate(facts, Decimal(pack["quantity"]), pack["unit"])]
        return {"scanId": self.id, "revision": self.revision, "expiresAt": self.expires.isoformat(),
                "state": "partial" if self.state == "ready" and (self.issues or conflicts) else self.state,
                "pendingSections": ["label"] if self.state == "reading" else
                                   ["translation"] if self.state == "translating" else [],
                "locale": self.locale, "panels": self.panels, "facts": self.facts,
                "ingredients": [f for f in facts if f["type"] == "ingredients"],
                "declarations": [f for f in facts if f["type"] == "declaration"],
                "nutrients": [f for f in facts if f["type"] == "nutrient"],
                "packs": packs, "packTotals": pack_totals, "derived": derived,
                "ingredientItems": [item | {"translation": self.translations.get(item["text"]), "allergens": list(allergens_in(item["text"]))}
                                    for item in ingredient_items(facts)],
                "suggestions": suggestions(facts) if self.state == "ready" else [],
                "localizedSections": self.sections, "issues": self.issues,
                "conflicts": conflicts, "pollAfterMs": 600}


def new_app(routes=None):
    routes = routes or configure(local_settings())
    scans = {}
    creations = {}
    active_reads = 0
    uploads = 0
    paid = dict.fromkeys(("translation", "planning", "transcription", "speech", "dishes"), 0)
    references = References()

    def spend(kind):
        """Count one paid call against that service's own limit."""
        if paid[kind] >= routes.limit:
            raise ProviderError("budget_exhausted")
        paid[kind] += 1

    def cleanup():
        now = utcnow()
        for scan in list(scans.values()):
            if now >= scan.expires:
                scan.clear()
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
        # The host checks /health without a code. It says only that the server is running.
        if routes.access_key and request.url.path != "/health" and not secrets.compare_digest(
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

    def show(scan):
        data = scan.snapshot()
        for item in data["ingredientItems"]:
            item["explained"] = bool(references.for_item(item, scan.locale))
        return data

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

    async def translate_lines(lines, locale, done):
        """Fill `done` with {line: translation}. Lines that fail are left out."""
        if locale == "en-IN":
            done.update({line: line for line in lines})
            return
        batches = []
        for line in dict.fromkeys(lines):
            if not batches or len(batches[-1]) >= BATCH_LINES or sum(map(len, batches[-1])) + len(batches[-1]) + len(line) > BATCH_CHARS:
                batches.append([])
            batches[-1].append(line)
        slots = asyncio.Semaphore(4)

        async def call(text):
            async with slots:
                spend("translation")
                return await routes.translator.translate(text, locale)

        async def single(line):
            try:
                done[line] = " ".join((await call(line)).split())
            except PROCESSING_ERRORS:
                pass

        async def batch(group):
            if len(group) > 1:
                try:
                    reply = [" ".join(line.split()) for line in (await call("\n".join(group))).strip().split("\n")]
                    if len(reply) == len(group) and all(reply) and all(
                            re.findall(r"\d+", old) == re.findall(r"\d+", new) for old, new in zip(group, reply)):
                        done.update(zip(group, reply))
                        return
                except PROCESSING_ERRORS:
                    pass
            await asyncio.gather(*(single(line) for line in group))

        await asyncio.gather(*(batch(group) for group in batches))

    async def translate_scan(scan):
        scan.state = "translating"
        scan.bump()
        scan.sections = []
        scan.issues = [i for i in scan.issues if i["section"] != "translation"]
        resolved = distinct_facts(scan.facts, scan.picks)[0]
        wanted = [f for f in resolved if f["type"] in {"ingredients", "declaration"}]
        # The original English wording is always kept beside the translation.
        parts = {f["id"]: split_items(re.sub(r"\s+", " ", f["value"])) for f in wanted}
        lines = [" ".join(i["text"].split()) for i in ingredient_items(resolved)] + [p for group in parts.values() for p in group]
        details = detail_lines(resolved)
        lines += [line for _, line in details]
        done = {}
        try:
            async with asyncio.timeout(10):
                await translate_lines(lines, scan.locale, done)
        except TimeoutError:
            issue(scan, "translation", "timeout")
        else:
            if any(line not in done for line in lines):
                issue(scan, "translation", "translation_unavailable")
        scan.translations = {i["text"]: done.get(" ".join(i["text"].split())) for i in ingredient_items(resolved)}
        for fact in wanted:
            group = parts[fact["id"]]
            missing = [part for part in group if part not in done]
            if len(missing) == len(group):
                text, language = fact["original"], "en-IN"
            else:
                text, language = ", ".join(done.get(part, part) for part in group), scan.locale
                if wording := QUALIFIERS[language].get(fact.get("qualifier")):
                    text = agree(wording.format(x=text), [text], language)
            scan.sections.append({"id": fact["id"], "locale": language, "sourceIds": [fact["id"]], "text": text,
                                  "original": fact["original"], "origin": "printed", "kind": fact["type"],
                                  "untranslated": missing, "playback": routes.speaker is not None and language == scan.locale})
        if details:
            missing = [line for _, line in details if line not in done]
            language = "en-IN" if len(missing) == len(details) else scan.locale
            scan.sections.append({"id": "details", "locale": language, "sourceIds": [fact_id for fact_id, _ in details],
                                  "text": "\n".join(done.get(line, line) for _, line in details),
                                  "original": "\n".join(line for _, line in details), "origin": "printed", "kind": "details",
                                  "untranslated": missing, "playback": routes.speaker is not None and language == scan.locale})
        def printed_section(name, text, ids):
            scan.sections.append({"id": name, "locale": scan.locale, "sourceIds": ids, "text": text, "original": text,
                                  "origin": "printed", "kind": name.split("_")[0], "untranslated": [], "playback": routes.speaker is not None})

        if who := who_section(ingredient_items(resolved), scan.locale, scan.translations):
            facts = [row["factId"] for part in who["groups"] for row in part["rows"]]
            printed_section("who", "\n".join([*who["lines"], who["about"]]), list(dict.fromkeys(facts)))
            scan.sections[-1] |= {"origin": "reference", "groups": who["groups"], "about": who["about"], "rest": who["rest"]}
        lines, ids, found = date_lines(resolved, scan.locale)
        printed_section("date" if found else "date_missing", "\n".join(lines), ids)
        dates = read_dates(resolved)
        if dates["status"] in {"date", "counted"}:
            # The app can set a reminder on the phone for this day.
            scan.sections[-1]["until"] = dates["date"].isoformat()
        sentence, ids = diet_lines(resolved, scan.locale)
        printed_section("diet" if ids else "diet_missing", sentence, ids)
        # Names, addresses and phone numbers stay as printed, because a translated one could not be used.
        if maker := maker_lines(resolved):
            printed_section("maker", "\n".join(line for _, line in maker), [fact_id for fact_id, _ in maker])
        scan.state = "ready"
        scan.bump()

    async def read_photo(data, panel):
        """Read a photo, and look a second time if that failed or left amounts unread.

        Returns the label, its facts, and whether they come from a cleared-up copy.
        """
        nonlocal uploads
        label, facts, problem = None, [], None
        try:
            async with asyncio.timeout(READ_SECONDS):
                label = await routes.reader.read(data)
            facts = read_facts(label, panel)
        except PROCESSING_ERRORS as exc:
            problem = exc
        if facts and not label.partial and not unread(facts):
            return label, facts, False
        if uploads < routes.limit:
            uploads += 1
            # After a fault on the way there, the same photo is worth sending again. Otherwise a clearer copy is.
            busy = getattr(problem, "code", None) in {"throttled", "unavailable"} or isinstance(problem, httpx.HTTPError)
            try:
                async with asyncio.timeout(SECOND_LOOK_SECONDS):
                    if busy:
                        await asyncio.sleep(RETRY_PAUSE)
                    copy = data if busy else await asyncio.to_thread(clearer, data)
                    again = await routes.reader.read(copy)
                more = read_facts(again, panel)
                better = more and (not facts or (worth(more) > worth(facts) and not differs(facts, more)))
                LOG.info("Second look: %d facts, %s", len(more), "used" if better else "not used")
                if better:
                    return again, more, not busy
            except (*PROCESSING_ERRORS, OSError, ValueError) as exc:
                LOG.info("Second look failed: %s", type(exc).__name__)
        if problem:
            raise problem
        return label, facts, False

    async def process(scan, data, panel):
        nonlocal active_reads
        began = monotonic()
        try:
            label, scanned, hard = await read_photo(data, panel)
            scan.hard = scan.hard or hard
            # Counts only: what the label says is never logged.
            LOG.info("Photo read in %.1f s: %d text blocks, %d tables, %d facts", monotonic() - began, len(label.blocks), len(label.tables), len(scanned))
            try:
                mark = await asyncio.to_thread(find_mark, data, [(p.text, p.region) for p in label.pictures])
            except (OSError, ValueError):
                mark = None
            if mark:
                add_mark(scanned, panel, mark)
            if not scanned:
                raise ProviderError("unreadable")
            scan.facts.extend(scanned)
            # A later photo can supply what an earlier one missed, so judge all of them together.
            scan.cut_off = scan.cut_off or label.partial
            readable = {f["nutrientId"] for f in scan.facts if f["type"] == "nutrient"}
            scan.issues = [i for i in scan.issues if i["section"] != "label"]
            if scan.cut_off or not readable or any(
                    f["status"] == "unreadable" and f.get("nutrientId") not in readable for f in scan.facts):
                issue(scan, "label", "partial_label")
            elif scan.hard:
                issue(scan, "label", "hard_to_read")
            scan.picks.clear()
        except PROCESSING_ERRORS as exc:
            code = "timeout" if isinstance(exc, TimeoutError) else getattr(exc, "code", "unavailable")
            LOG.warning("Photo not read after %.1f s: %s (%s)", monotonic() - began, code, type(exc.__cause__ or exc).__name__)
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
                "questionLocales": LOCALES if routes.planner else [],
                "voiceLocales": LOCALES if routes.planner and routes.transcriber else [],
                "questionNotice": routes.question_notice, "voiceNotice": routes.voice_notice,
                "dishes": routes.planner is not None,
                "noticeRevision": routes.revision, "photoNotice": routes.notice,
                "fixture": routes.fixture, "maxBytes": MAX_BYTES, "maxPixels": MAX_PIXELS, "maxPhotos": MAX_PHOTOS}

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
        open_read_slot()
        # A phone has one scan at a time. Its request to delete the last one may have been lost, so a new scan replaces it.
        for (owner, _), (_, old) in creations.items():
            if owner == clientId and not old.deleted:
                old.deleted = True
                old.clear()
        scan = Scan(secrets.token_urlsafe(12), secrets.token_urlsafe(24), locale, utcnow() + timedelta(minutes=10))
        scans[scan.id] = scan
        creations[key] = (digest, scan)
        scan.panels = [{"id": "p1"}]
        enqueue(scan, data, "p1")
        return scan.handle()

    @app.get("/v1/scans/{scan_id}")
    async def get(scan_id: str, authorization: str | None = Header(default=None)):
        return show(find_scan(scan_id, authorization))

    @app.post("/v1/scans/{scan_id}/panels", status_code=202)
    async def append(scan_id: str, photo: UploadFile = File(), revision: int = Form(),
                     noticeRevision: str = Form(), requestId: str = Form(),
                     authorization: str | None = Header(default=None)):
        scan = find_scan(scan_id, authorization)
        check_notice(noticeRevision)
        data = await image_bytes(photo)
        identity = ("panel", sha256(data).hexdigest())
        if not check_write(scan, revision, requestId, identity):
            return show(scan)
        if len(scan.panels) >= MAX_PHOTOS:
            fail(429, "too_many_panels")
        open_read_slot()
        panel = f"p{len(scan.panels) + 1}"
        scan.panels.append({"id": panel})
        scan.requests[requestId] = identity
        scan.drop_answers()
        scan.state = "reading"
        scan.bump()
        enqueue(scan, data, panel)
        return show(scan)

    @app.patch("/v1/scans/{scan_id}")
    async def change(scan_id: str, body: Change, authorization: str | None = Header(default=None),
                     x_notice_revision: str | None = Header(default=None)):
        scan = find_scan(scan_id, authorization)
        identity = ("change", body.locale, body.quantity, body.unit, body.evidenceId)
        if not check_write(scan, body.revision, body.requestId, identity):
            return show(scan)
        if sum(x is not None for x in (body.locale, body.quantity, body.evidenceId)) != 1:
            fail(422, "one_change_required")
        if body.locale:
            check_notice(x_notice_revision)
            check_locale(body.locale)
            scan.locale = body.locale
            scan.drop_answers()
            scan.state = "translating"
            scan.sections = []
            scan.job = asyncio.create_task(translate_scan(scan))
        elif body.quantity is not None:
            amount = positive(body.quantity)
            if not any(f.get("basisUnit") == body.unit for f in distinct_facts(scan.facts, scan.picks)[0]):
                fail(422, "incompatible_unit")
            scan.quantity = (amount, body.unit)
        else:
            for group in distinct_facts(scan.facts, scan.picks)[1]:
                if any(f["id"] == body.evidenceId for f in group):
                    scan.picks.add(body.evidenceId)
                    scan.drop_answers()
                    break
            else:
                fail(422, "invalid_evidence")
        scan.requests[body.requestId] = identity
        scan.bump()
        return show(scan)

    def check_current(scan, body):
        check_notice(body.noticeRevision)
        if scan.revision != body.revision or scan.locale != body.locale:
            fail(409, "stale_revision")

    async def once(scan, request_id, identity, work):
        """Run a paid request once per request ID. A repeat waits for, or reuses, the first result."""
        if request_id in scan.requests:
            fail(409, "request_id_reused")
        if request_id not in scan.calls:
            scan.calls[request_id] = (identity, asyncio.create_task(work()))
        known, task = scan.calls[request_id]
        if known != identity:
            fail(409, "request_id_reused")
        try:
            return await asyncio.shield(task)
        except asyncio.CancelledError:
            if task.cancelled():
                fail(410, "expired")
            raise

    @app.post("/v1/scans/{scan_id}/explanations")
    async def explain(scan_id: str, body: SectionRequest, authorization: str | None = Header(default=None)):
        scan = find_scan(scan_id, authorization)
        check_current(scan, body)
        item = next((i for i in scan.view()["items"] if i["id"] == body.itemId or
                     body.itemId is None and i["factId"] == body.factId and body.code in i["codes"]), None)
        entries = references.for_item(item, scan.locale) if item else []
        if body.itemId is None:
            entries = [entry for entry in entries if entry["code"] == body.code]
        texts = []
        for entry in entries:
            async with asyncio.timeout(10):
                if text := await routes.explainer.explain(entry, scan.locale):
                    texts.append(text)
        if not texts:
            return {"available": False}
        return {"available": True, "text": "\n".join(texts), "draft": any(e["draft"] for e in entries),
                "sourceIds": [item["factId"]],
                "references": [{"id": e["id"], "title": e["title"], "url": e["url"]} for e in entries]}

    async def make_plan(question, items, previous):
        """One retry, within 8 seconds in total."""
        try:
            async with asyncio.timeout(8):
                for attempt in range(2):
                    try:
                        spend("planning")
                        async with asyncio.timeout(5 if attempt == 0 else 8):
                            return check_plan(await routes.planner.plan(question, items), items, previous, question)
                    except (*PROCESSING_ERRORS, ValueError):
                        continue
        except TimeoutError:
            pass
        fail(503, "answer_unavailable")

    @app.post("/v1/scans/{scan_id}/questions")
    async def ask(scan_id: str, body: Question, authorization: str | None = Header(default=None)):
        scan = find_scan(scan_id, authorization)
        question = " ".join((body.text or "").split())
        if bool(question) == bool(body.suggestion):
            fail(422, "one_question_required")
        identity = ("question", body.model_dump_json())

        async def work():
            follows = scan.answers[-1] if body.followsAnswerId else None
            view, epoch = scan.view(), scan.epoch
            if body.suggestion:
                plan = {"portion": "not_stated", "target": "none"} | SUGGESTIONS[body.suggestion]
            else:
                plan = await make_plan(question, view["items"], follows and
                                       {key: follows["plan"][key] for key in CARRIED})
            if scan.epoch != epoch:
                fail(410 if scan.deleted else 409, "expired" if scan.deleted else "stale_revision")
            answer = build(plan, view, references, scan.locale, profile=body.profile.model_dump(),
                           amount=spoken_amount(question), previous=follows and follows["portion"],
                           show_all_allergens=body.suggestion == "allergens",
                           topic=label_topic(plan, question) if question else "date" if body.suggestion == "dates" else None)
            answer_id = f"q{scan.asked}"
            scan.answers.append({"id": answer_id, "plan": plan, "portion": answer.pop("portion"),
                                 "text": " ".join(s["text"] for s in answer["sentences"])})
            return {"answerId": answer_id, "revision": scan.revision, "locale": scan.locale, **answer,
                    "playback": routes.speaker is not None}

        if body.requestId not in scan.calls:
            check_current(scan, body)
            if scan.state != "ready":
                fail(409, "scan_busy")
            if question and not routes.planner:
                fail(422, "question_unavailable")
            if body.followsAnswerId and (not scan.answers or scan.answers[-1]["id"] != body.followsAnswerId):
                fail(409, "stale_answer")
            if scan.asked >= MAX_QUESTIONS:
                fail(429, "question_limit")
            scan.asked += 1
        return await once(scan, body.requestId, identity, work)

    def check_audio(data):
        if len(data) > MAX_AUDIO_BYTES:
            fail(413, "audio_too_long")
        try:
            with wave.open(BytesIO(data)) as sound:
                if (sound.getnchannels(), sound.getsampwidth(), sound.getframerate()) != (1, 2, 16000):
                    fail(415, "wav_required")
                if sound.getnframes() > MAX_AUDIO_SECONDS * 16000:
                    fail(413, "audio_too_long")
                if not sound.getnframes():
                    fail(422, "speech_not_heard")
        except (wave.Error, EOFError):
            fail(415, "wav_required")

    @app.post("/v1/scans/{scan_id}/transcriptions")
    async def transcribe(scan_id: str, audio: UploadFile = File(), locale: str = Form(), revision: int = Form(),
                         noticeRevision: str = Form(), requestId: str = Form(min_length=8, max_length=80),
                         authorization: str | None = Header(default=None)):
        scan = find_scan(scan_id, authorization)
        if not (routes.transcriber and routes.planner):
            fail(422, "voice_unavailable")
        check_notice(noticeRevision)
        data = await audio.read(MAX_AUDIO_BYTES + 1)
        await audio.close()
        check_audio(data)
        if requestId not in scan.calls and (scan.revision != revision or scan.locale != locale):
            fail(409, "stale_revision")
        names = (re.sub(r"[(\[].*", "", item["text"]).strip()[:64] for item in scan.view()["items"])
        terms = list(dict.fromkeys(name for name in names if name))[:50]

        async def work():
            try:
                spend("transcription")
                async with asyncio.timeout(8):
                    text = await routes.transcriber.transcribe(data, locale, terms)
            except PROCESSING_ERRORS:
                fail(503, "voice_failed")
            if not text.strip():
                fail(422, "speech_not_heard")
            return {"transcript": text.strip()[:300], "locale": locale}

        return await once(scan, requestId, ("transcription", locale, sha256(data).hexdigest()), work)

    def spoken_text(scan, body):
        """Only text this scan already shows can be read aloud. A section starts with its heading, so a listener knows the topic."""
        if body.answerId:
            return next((a["text"] for a in scan.answers if a["id"] == body.answerId), None)
        if body.sectionId == "allergens_unclear":
            # Someone listening must also hear that no allergen statement was read.
            if scan.state != "ready" or any(f["type"] == "declaration" for f in scan.view()["facts"]):
                return None
            kind, text = "declaration", TEXT[scan.locale]["allergens_unclear"]
        elif body.sectionId == "nutrition":
            portion = None
            if body.quantity and body.unit:
                portion = {"kind": "amount", "quantity": positive(body.quantity), "unit": body.unit}
            kind, text = "nutrition", nutrition_text(scan.view(), references, scan.locale, portion)
        else:
            kind, text = next(((p["kind"], p["text"]) for p in scan.sections
                               if p["id"] == body.sectionId and p["locale"] == body.locale), (None, None))
        return f"{TEXT[scan.locale]['headings'][kind]}. {text}" if text else None

    @app.post("/v1/scans/{scan_id}/speech")
    async def speak(scan_id: str, body: SectionRequest, authorization: str | None = Header(default=None)):
        scan = find_scan(scan_id, authorization)
        check_current(scan, body)
        text = spoken_text(scan, body)
        if not text or not routes.speaker:
            fail(422, "speech_unavailable")
        prior = scan.requests.get(body.requestId)
        identity = ("speech", body.sectionId, body.answerId, body.quantity, body.unit, body.revision)
        if prior is not None:
            fail(410 if prior == identity else 409, "audio_expired" if prior == identity else "request_id_reused")
        scan.requests[body.requestId] = identity
        try:
            spend("speech")
            async with asyncio.timeout(10):
                audio = await routes.speaker.speak(text, body.locale)
        except PROCESSING_ERRORS as exc:
            if getattr(exc, "code", "") == "budget_exhausted":
                fail(429, "budget_exhausted")
            fail(503, "speech_unavailable")
        return Response(audio, media_type="audio/mpeg")

    @app.post("/v1/dishes")
    async def dish(body: Dish):
        """Typical calories of one piece or bowl. Nothing is kept, not even the name."""
        check_notice(body.noticeRevision)
        text = " ".join(body.text.split())
        if not text:
            fail(422, "invalid_input")
        if not routes.planner:
            fail(422, "dish_unavailable")
        for attempt in range(2):
            try:
                spend("dishes")
                async with asyncio.timeout(6):
                    found = check_dish(await routes.planner.dish(text))
                return {"known": found is not None, **(found or {})}
            except (*PROCESSING_ERRORS, ValueError):
                continue
        fail(503, "dish_unavailable")

    @app.delete("/v1/scans/{scan_id}", status_code=204)
    async def delete(scan_id: str, authorization: str | None = Header(default=None)):
        scan = find_scan(scan_id, authorization, allow_deleted=True)
        scan.deleted = True
        scan.clear()
        return Response(status_code=204)

    return app
