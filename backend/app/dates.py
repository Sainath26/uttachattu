"""Read best-before details from label lines, and count the time left from today.

Dates are read day first, as printed in India. A date that is unclear, or that disagrees with another, gives no answer.
"""

import calendar
from datetime import date, datetime, timedelta, timezone
import re

INDIA = timezone(timedelta(hours=5, minutes=30))
MONTHS = {name: index for index, name in enumerate(("jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"), 1)}
WORDS = {name: index for index, name in enumerate(("one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"), 1)} | {
    "fifteen": 15, "eighteen": 18, "twenty four": 24, "twenty-four": 24}
_MONTH = r"(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)"
_YEAR = r"(?:20\d\d|\d\d)"
DATE = re.compile(
    rf"(?<!\d)(?<!\d[/.-])(?:(?P<iso>20\d\d)[-/](?P<isom>\d\d?)[-/](?P<isod>\d\d?)"
    rf"|(?P<d>\d\d?)\s*[-/. ]\s*(?P<m>\d\d?)\s*[-/. ]\s*(?P<y>{_YEAR})"
    rf"|(?P<nd>\d\d?)(?:st|nd|rd|th)?[\s./-]*(?P<nm>{_MONTH})[\s.,/'-]*(?P<ny>{_YEAR})"
    rf"|(?P<om>{_MONTH})[\s.,/'-]*(?P<oy>{_YEAR})"
    rf"|(?P<mm>0?[1-9]|1[0-2])\s*[-/]\s*(?P<my>{_YEAR}))(?![\d/])(?!\.\d)", re.I)
_MADE = r"(?:date\s+of\s+)?(?:mfg|mfd|manufactur(?:ed|ing|e)|pkd|pkg|packed|packing|packaged|packaging|dom|dop)\b"
LABEL = re.compile(
    rf"\b(?:(?P<best>best\s+(?:before|by)|b\.?b\.?[de]?\b)|(?P<expiry>use\s*(?:by|before)|ub[db]?\b|exp(?:iry|ires|iration|\.|d?\b)|consume\s+(?:by|before)|e\s*[:.]\s*(?=\d))"
    rf"|(?P<made>{_MADE}|[mp]\s*[:.]\s*(?=\d\d?\s*[/.-])))", re.I)
_COUNT = "|".join(sorted(WORDS, key=len, reverse=True))
LASTS = re.compile(rf"\b(?P<n>\d{{1,3}}|{_COUNT})\s*(?:\([^)]{{1,14}}\)\s*)?(?P<unit>days?|weeks?|months?|years?)\b(?P<rest>[^.;,\d]{{0,60}})", re.I)
MISREAD = re.compile(r"(?<![A-Za-z\d])[\dOoIl]{1,2}(?:\s?[/.-]\s?[\dOoIl]{1,2}){1,2}(?:[\dOoIl]{2})?(?![A-Za-z\d])")
OTHER = re.compile(r"\b(?:offer|valid|contest|copyright|licen[cs]e|lic|since|estd?|revised|tel|phone|ph)\b", re.I)
START = re.compile(rf"\b(?:best\s+(?:before|by)|use\s+(?:by|before)|exp(?:iry)?\.?\s*(?:date|dt)|(?:{_MADE})\.?\s*(?:date|dt|on)\b|date\s+of\s+(?:mfg|manufactur|pack|expiry))", re.I)


def _clean(line):
    """Undo common misreadings inside a printed date, such as the letter O for zero."""
    def digits(match):
        text = match[0]
        return text.translate(str.maketrans("OoIl", "0011")) if sum(char.isdigit() for char in text) >= 2 else text
    return MISREAD.sub(digits, " ".join(line.split()))


def _whole(match):
    """Whether a date is complete enough to be recognised without a heading."""
    g = match.groupdict()
    return bool(g["iso"] or g["d"] or g["nd"] or (g["om"] and g["om"].lower() != "may") or (g["my"] and len(g["my"]) == 4))


def is_date_line(line):
    match = DATE.match(_clean(line).lstrip(" *•:.-"))
    return bool(match and _whole(match) and _date(match, today()))


def today():
    return datetime.now(INDIA).date()


def _date(match, now):
    """(date, whether the day is printed), or None if it is not a likely date."""
    g = match.groupdict()
    year = g["iso"] or g["y"] or g["ny"] or g["oy"] or g["my"]
    year = int(year) if len(year) == 4 else 2000 + int(year)
    name = g["nm"] or g["om"]
    month = MONTHS[name[:3].lower()] if name else int(g["isom"] or g["m"] or g["mm"])
    day = g["isod"] or g["d"] or g["nd"]
    if day and g["m"] and month > 12 >= int(day):
        day, month = month, int(day)  # only month first makes sense, as on some imported packs
    if not now.year - 10 <= year <= now.year + 15:
        return None
    try:
        return date(year, month, int(day) if day else 1), bool(day)
    except ValueError:
        return None


def _later(start, count, unit):
    if unit in ("day", "week"):
        return start + timedelta(days=count * (7 if unit == "week" else 1))
    months = start.month - 1 + count * (12 if unit == "year" else 1)
    year, month = start.year + months // 12, months % 12 + 1
    return date(year, month, min(start.day, calendar.monthrange(year, month)[1]))


def read_dates(facts, now=None):
    """Return {status, ...} for the label's best-before details.

    status: date (printed), counted (from the packing date), lasts (no packing date read), lone (one past date that could
    be either), unclear, or missing. `guessed` means that a date had no heading, so its meaning was worked out.
    """
    now = now or today()
    found = {"best": [], "expiry": [], "made": []}
    lasts, loose = [], []
    waiting, pending, age = [], [], 0  # headings, then dates, that have not been paired yet
    for fact in facts:
        if fact["type"] not in {"text", "other"}:
            continue
        line = _clean(fact["original"])
        for match in LASTS.finditer(line):
            before = [label for label in LABEL.finditer(line, 0, match.start()) if not label["made"]]
            if not before and not any(kind != "made" for kind, _ in waiting):
                continue
            if re.search(r"\bopen", match["rest"], re.I):
                continue  # "use within 3 days of opening"
            count = match["n"].lower()
            lasts.append((int(count) if count.isdigit() else WORDS[" ".join(count.split())], match["unit"].lower().rstrip("s"),
                          "best" if not before or before[-1]["best"] else "expiry", fact["id"]))
            # The heading belongs to this length of time, so it must not also claim the packing date.
            begin = before[-1].start() if before else match.start()
            line = line[:begin] + " " * (match.end() - begin) + line[match.end():]
            if not before:
                waiting = [entry for entry in waiting if entry[0] == "made"]
        matches = [(m, value) for m in DATE.finditer(line) if (value := _date(m, now))]
        dates = [(m.start(), value) for m, value in matches]
        whole = {m.start() for m, _ in matches if _whole(m)} if not OTHER.search(line) else set()
        labels = [(m.start(), m.lastgroup, fact["id"]) for m in LABEL.finditer(line)]
        unused, used = [], set()
        for index, (place, kind, fact_id) in enumerate(labels):
            end = labels[index + 1][0] if index + 1 < len(labels) else len(line) + 1
            own = next(((spot, value) for spot, value in dates if place < spot < end), None)
            if own:
                used.add(own[0])
                found[kind].append((*own[1], [fact_id]))
            else:
                unused.append((kind, fact_id))
        left = [(value, fact["id"], spot in whole) for spot, value in dates if spot not in used]
        if labels:
            loose += pending
            waiting, pending, age = (unused if pending else waiting + unused), [], 0
            loose += left
        elif left and waiting:
            # Headings first, on one line or several, and the dates below them in the same order.
            pending += left
            if len(pending) >= len(waiting):
                if len(pending) == len(waiting):
                    for (kind, fact_id), (value, date_id, _) in zip(waiting, pending):
                        found[kind].append((*value, [fact_id, date_id]))
                else:
                    loose += pending
                waiting, pending = [], []
        else:
            loose += left
            age += 1
            if age > 2:
                loose += pending
                waiting, pending = [], []
    loose += pending

    def single(entries):
        return entries[0] if len({entry[:2] for entry in entries}) == 1 else None

    guessed = False
    bare = {value: fact_id for value, fact_id, whole in loose if whole}
    if bare and not found["expiry"] and not found["best"] and len(bare) <= 3:
        packed = single(found["made"])
        last, first = max(bare), min(bare)
        if lasts and not found["made"] and first[0] <= now:
            found["made"].append((*first, [bare[first]]))
            guessed = True
        elif not lasts and (len(bare) > 1 or last[0] > now or (packed and last[0] > packed[0])):
            found["expiry"].append((*last, [bare[last]]))  # food cannot be packed in the future, or after it expires
            guessed = True
        elif not lasts and not found["made"]:
            return {"status": "lone", "date": last[0], "exact": last[1], "factIds": [bare[last]]}
    made = single(found["made"])
    everything = [fact_id for group in found.values() for entry in group for fact_id in entry[2]] + [entry[3] for entry in lasts]
    unclear = {"status": "unclear", "factIds": list(dict.fromkeys(everything))}
    for kind in ("expiry", "best"):
        if not found[kind]:
            continue
        end = single(found[kind])
        if not end or (made and end[0] < made[0].replace(day=1)):
            return unclear
        day = end[0] if end[1] else end[0].replace(day=calendar.monthrange(end[0].year, end[0].month)[1])  # "05/2027" means all of May
        return {"status": "date", "kind": kind, "date": day, "exact": end[1], "factIds": end[2], "guessed": guessed}
    if lasts:
        count, unit, kind, fact_id = lasts[0]
        if len({entry[:2] for entry in lasts}) > 1 or (found["made"] and not made) or (made and made[0] > now):
            return unclear
        if not made:
            return {"status": "lasts", "kind": kind, "count": count, "unit": unit, "factIds": [fact_id]}
        # With only a month printed, count from its first day, so that the answer is never too late.
        return {"status": "counted", "kind": kind, "count": count, "unit": unit, "made": made[0], "exact": made[1],
                "date": _later(made[0], count, unit), "factIds": [fact_id, *made[2]], "guessed": guessed}
    return {"status": "missing", "factIds": []}


def between(start, end):
    """Whole months and the days left over. Up to 45 days is given in days only."""
    days = (end - start).days
    if days <= 45:
        return 0, days
    months = (end.year - start.year) * 12 + end.month - start.month
    if _later(start, months, "month") > end:
        months -= 1
    return months, (end - _later(start, months, "month")).days
