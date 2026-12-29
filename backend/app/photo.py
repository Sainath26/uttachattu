"""Make print stand out in a photo that was hard to read. Used only for a second try at reading it."""

from io import BytesIO

from PIL import Image, ImageChops, ImageFilter, ImageOps


def clearer(jpeg):
    """Even out shadows, folds and dim light, and return a grey JPEG.

    Each part of the photo is compared with the paper around it, so print in a dark corner ends up as clear as print in
    the light. Nothing is drawn or guessed: only light and dark are stretched.
    """
    with Image.open(BytesIO(jpeg), formats=["JPEG"]) as image:
        grey = image.convert("L")
    # The paper around each spot, worked out on a small copy because that is much faster.
    small = grey.resize((max(1, grey.width // 8), max(1, grey.height // 8)), Image.Resampling.BOX)
    size = max(3, min(small.size) // 24) | 1
    if small.getextrema()[1] < 140 or _noisy(grey):
        grey = grey.filter(ImageFilter.MedianFilter(3))  # grain from a dark room
    paper = small.filter(ImageFilter.GaussianBlur(size)).resize(grey.size, Image.Resampling.BILINEAR)
    # 128 is "as light as the surroundings". Print is darker, or lighter on a dark pack.
    detail = ImageChops.subtract(grey, paper, scale=1, offset=128)
    even = ImageOps.autocontrast(detail, cutoff=(0.1, 0.5))
    out = BytesIO()
    even.filter(ImageFilter.UnsharpMask(2, 80, 2)).save(out, "JPEG", quality=92)
    return out.getvalue()


def _noisy(grey):
    """Whether flat areas are grainy, judged on the middle of the photo."""
    width, height = grey.size
    middle = grey.crop((width // 3, height // 3, 2 * width // 3, 2 * height // 3))
    grain = ImageChops.difference(middle, middle.filter(ImageFilter.MedianFilter(3))).histogram()
    seen, half = 0, sum(grain) / 2
    for level, count in enumerate(grain):
        seen += count
        if seen >= half:
            return level >= 4
    return False
