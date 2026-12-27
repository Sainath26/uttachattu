"""Find the printed vegetarian or non-vegetarian mark in a photo: a dot or triangle inside a square of the same colour.

It reports only a mark that is there. It never guesses from ingredients, and a doubtful shape counts as not found.
"""

from io import BytesIO
import re

from PIL import Image, ImageChops, ImageStat

LONG_SIDE = 2400
MIN_SIDE = 18  # pixels; anything smaller is too blurred to tell apart
MAX_RUNS = 400_000  # a very busy photo is skipped, so that it cannot hold up the scan
# Hue (0-255) ranges, then the lowest colourfulness and the darkest and lightest brightness.
COLOURS = {"veg": (((50, 122),), 60, 35, 225), "nonveg": (((0, 24), (246, 255)), 85, 40, 200)}
NOTE = {"veg": re.compile(r"\bgreen\b.*\b(?:circle|dot)\b|\b(?:circle|dot)\b.*\bgreen\b", re.I | re.S),
        "nonveg": re.compile(r"\b(?:brown|red|maroon)\b.*\b(?:circle|dot|triangle)\b|\b(?:circle|dot|triangle)\b.*\b(?:brown|red|maroon)\b", re.I | re.S)}


def _mask(hsv, colour):
    hues, low, dark, light = colour
    hue, saturation, value = hsv
    wanted = hue.point([255 if any(a <= n <= b for a, b in hues) else 0 for n in range(256)])
    wanted = ImageChops.multiply(wanted, saturation.point([255 if n >= low else 0 for n in range(256)]))
    return ImageChops.multiply(wanted, value.point([255 if dark <= n <= light else 0 for n in range(256)]))


def _shapes(mask):
    """Connected areas as [left, top, right, bottom, pixels, pixels inside the outline]."""
    width, height = mask.size
    data, runs, parent, above = mask.tobytes(), [], [], []

    def root(index):
        while parent[index] != index:
            parent[index] = parent[parent[index]]
            index = parent[index]
        return index

    for y in range(height):
        current, position = [], 0
        for run in re.finditer(rb"\xff+", data[y * width:(y + 1) * width]):
            index = len(runs)
            if index >= MAX_RUNS:
                return []
            left, right = run.span()
            runs.append((y, left, right))
            parent.append(index)
            current.append(index)
            while position < len(above) and runs[above[position]][2] < left:
                position += 1
            touching = position
            while touching < len(above) and runs[above[touching]][1] <= right:
                parent[root(above[touching])] = root(index)
                touching += 1
        above = current
    shapes, rows = {}, {}
    for index, (y, left, right) in enumerate(runs):
        key = root(index)
        shape = shapes.setdefault(key, [left, y, right, y + 1, 0, 0])
        shape[0], shape[2], shape[3] = min(shape[0], left), max(shape[2], right), y + 1
        shape[4] += right - left
        first, last = rows.get((key, y), (left, right))
        rows[key, y] = min(first, left), max(last, right)
    for (key, _), (left, right) in rows.items():
        shapes[key][5] += right - left
    return list(shapes.values())


def _framed(mask, grey, ring, dot):
    """Whether the ring has four full sides, and only pale space between it and the dot."""
    left, top, right, bottom = ring[:4]
    width, height = right - left, bottom - top
    inside = mask.crop((left, top, right, bottom))
    across, down = max(2, width // 4), max(2, height // 4)
    sides = [inside.crop((0, 0, width, down)).getprojection()[0], inside.crop((0, height - down, width, height)).getprojection()[0],
             inside.crop((0, 0, across, height)).getprojection()[1], inside.crop((width - across, 0, width, height)).getprojection()[1]]
    if any(sum(side) < .9 * len(side) for side in sides):
        return False
    coloured = inside.histogram()[255]
    if coloured > 1.12 * (ring[4] + dot[4]):
        return False
    shades = grey.crop((left, top, right, bottom))
    return ImageStat.Stat(shades, ImageChops.invert(inside)).mean[0] - ImageStat.Stat(shades, inside).mean[0] >= 35


def _drawn(mask, grey, kind):
    shapes = [s for s in _shapes(mask) if s[4] >= 20]
    limit = max(mask.size) / 3
    dots = [s for s in shapes if .6 <= (s[2] - s[0]) / (s[3] - s[1]) <= 1.6]
    for ring in shapes:
        width, height = ring[2] - ring[0], ring[3] - ring[1]
        area = width * height
        if not (MIN_SIDE <= min(width, height) and max(width, height) <= limit and .75 <= width / height <= 1.33
                and .1 <= ring[4] / area <= .62 and ring[5] / area >= .83):  # a round border fills only .79 of its box
            continue
        for dot in dots:
            wide, tall = dot[2] - dot[0], dot[3] - dot[1]
            fill = dot[4] / (wide * tall)
            centred = (abs(dot[0] + dot[2] - ring[0] - ring[2]) <= .25 * width and abs(dot[1] + dot[3] - ring[1] - ring[3]) <= .3 * height)
            sized = .25 <= wide / width <= .8 and .25 <= tall / height <= .8
            shaped = .66 <= fill <= .92 if kind == "veg" else .4 <= fill <= .92
            if dot is not ring and centred and sized and shaped and _framed(mask, grey, ring, dot):
                return ring[:4]
    return None


def find_mark(jpeg, notes=()):
    """Return (kind, region) for the mark in a photo, or None. `notes` are the reader's (description, region) for each picture.

    A mark is accepted if its shape is clear, or if the reader described one and the colour there agrees.
    """
    image = Image.open(BytesIO(jpeg)).convert("RGB")
    image.thumbnail((LONG_SIDE, LONG_SIDE))
    hsv, grey = image.convert("HSV").split(), image.convert("L")
    masks = {kind: _mask(hsv, colour) for kind, colour in COLOURS.items()}
    width, height = image.size
    found = {}
    for kind, mask in masks.items():
        if box := _drawn(mask, grey, kind):
            found[kind] = (box[0] / width, box[1] / height, box[2] / width, box[3] / height)
    for text, region in notes:
        if not region or not re.search(r"\bsquare\b", text, re.I):
            continue
        box = tuple(round(v * side) for v, side in zip(region, (width, height, width, height)))
        wide, tall = box[2] - box[0], box[3] - box[1]
        if min(wide, tall) < MIN_SIDE or not .6 <= wide / tall <= 1.67 or max(wide, tall) > max(width, height) / 3:
            continue
        share = {kind: mask.crop(box).histogram()[255] / (wide * tall) for kind, mask in masks.items()}
        for kind, other in (("veg", "nonveg"), ("nonveg", "veg")):
            if NOTE[kind].search(text[:400]) and share[kind] >= .08 and share[kind] > 4 * share[other]:
                found.setdefault(kind, region)
    return next(iter(found.items())) if len(found) == 1 else None
