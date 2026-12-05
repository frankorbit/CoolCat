#!/usr/bin/env python3
"""Build Resources/characters/mocha-rig-parts.png from the five Mocha source drawings.

Usage: build-mocha-rig-assets.py <source-dir> [--debug <dir>]

Source drawings (1024x1024 unless noted, all pixel-aligned edits of the first one):
  01-母图.png          full seated front view
  02-闭眼.png          same, eyes closed
  03-无前腿.png        same, front legs removed
  04-无头无前腿.png    same, head removed as well
  05-前腿姿态表.png    1536x1024, one front leg in four poses (rest, key press, mouse reach, raised)

The script cuts every layer out of those drawings (nothing is repainted), packs them into one atlas and
prints the Swift constants that Sources/MochaRig.swift embeds. Rig space is master pixels * K, which is
3 atlas pixels per canvas point at the size Mocha is drawn. Needs Pillow only.
"""
import math, sys
from pathlib import Path
from PIL import Image, ImageChops, ImageDraw, ImageFilter

K = 0.7                 # master px -> rig px
ARM_K = K * 0.95        # pose-sheet px -> rig px (sheet paws are slightly larger than the master's)
SPLIT_X = 498           # master x of the shared outline between the two front paws
EYE_BOXES = [(314, 318, 482, 466), (541, 318, 709, 466)]   # master px: left, right
MASTER_BROWN = (112, 75, 62)

root = Path(__file__).resolve().parents[1]
src = Path(sys.argv[1])
debug = Path(sys.argv[sys.argv.index('--debug') + 1]) if '--debug' in sys.argv else None
if debug: debug.mkdir(parents=True, exist_ok=True)
load = lambda name: Image.open(src / name).convert('RGBA')
master, closed, legless, torso_src, sheet = (load(n) for n in
    ['01-母图.png', '02-闭眼.png', '03-无前腿.png', '04-无头无前腿.png', '05-前腿姿态表.png'])
assert master.size == closed.size == legless.size == torso_src.size == (1024, 1024)


def diff_mask(a, b, threshold=24):
    d = ImageChops.difference(a, b)
    g = ImageChops.lighter(Image.merge('RGB', d.split()[:3]).convert('L'), d.split()[3])
    return g.point(lambda v: 255 if v > threshold else 0)


def fill_holes(mask):
    padded = Image.new('L', (mask.width + 2, mask.height + 2), 0)
    padded.paste(mask, (1, 1))
    ImageDraw.floodfill(padded, (0, 0), 128)
    return padded.crop((1, 1, mask.width + 1, mask.height + 1)).point(lambda v: 0 if v == 128 else 255)


def cut(image, mask):
    out = image.copy()
    out.putalpha(ImageChops.multiply(image.split()[3], mask))
    return out


def scaled(image, factor):
    size = (max(1, round(image.width * factor)), max(1, round(image.height * factor)))
    return image.convert('RGBa').resize(size, Image.LANCZOS).convert('RGBA')


parts = {}     # name -> (image at rig scale, rig-space origin or None)

def add_master_part(name, image):
    box = image.split()[3].point(lambda v: 255 if v > 8 else 0).getbbox()
    box = (max(0, box[0] - 4), max(0, box[1] - 4), min(1024, box[2] + 4), min(1024, box[3] + 4))
    parts[name] = (scaled(image.crop(box), K), (box[0] * K, box[1] * K))


# Head: everything the headless edit removed, down to just below the chin outline. The neck shadow and
# the fur tips beside the neck stay with the torso. CHIN lists the lower edge of that outline in the
# master drawing (x, y); the outline thins out under the muzzle, so it is measured, not detected.
head_mask = fill_holes(diff_mask(legless, torso_src)).filter(ImageFilter.MaxFilter(3))
CHIN = [(335, 525), (350, 535), (365, 543), (380, 550), (395, 555), (410, 560), (425, 563), (440, 565), (455, 566),
        (575, 566), (590, 565), (605, 562), (620, 558), (635, 552), (650, 546), (665, 538), (680, 530), (695, 519), (710, 505)]
def chin(x):
    for (x0, y0), (x1, y1) in zip(CHIN, CHIN[1:]):
        if x0 <= x <= x1: return round(y0 + (y1 - y0) * (x - x0) / (x1 - x0)) + 2
    raise ValueError(x)
torso_image = torso_src.copy()
hpx, tpx, lpx = head_mask.load(), torso_image.load(), legless.load()
for x in range(340, 701):
    # Under the chin the torso keeps what the full drawing shows there, not the redrawn neck stub.
    for y in range(chin(x) + 1, 1024):
        if hpx[x, y]: tpx[x, y] = lpx[x, y]
        hpx[x, y] = 0
    # Behind the head the neck continues upward in the colour found just below the chin, so a lifted
    # or tilted head never uncovers the stub's rim.
    under = lpx[x, chin(x) + 8]
    if under[3] > 200 and under[0] > 150:
        for y in range(chin(x) - 48, chin(x) + 1): tpx[x, y] = under
add_master_part('torso', torso_image)
add_master_part('head', cut(master, head_mask))

# Closed eyes: the two eye patches of the closed-eye drawing with soft edges, limited to the head.
band = Image.new('L', master.size, 0)
for box in EYE_BOXES: ImageDraw.Draw(band).rounded_rectangle((box[0] - 8, box[1] + 4, box[2] + 8, box[3] - 4), radius=24, fill=255)
band = band.filter(ImageFilter.GaussianBlur(4))
add_master_part('closedEyes', cut(closed, ImageChops.multiply(band, head_mask)))

# Lid curves per eye, sampled across its width: centre of the open eye's upper lash, its lower outline,
# and the centre of the closed-eye arc. A blink moves the first two onto the third.
dark = lambda p: p[3] > 128 and p[0] < 90
mpx, cpx = master.load(), closed.load()
lids = []
for box in EYE_BOXES:
    samples = []
    for x in range(box[0], box[2], 6):
        opened = [y for y in range(box[1] + 4, box[3]) if dark(mpx[x, y])]
        shut = [y for y in range(box[1] + 4, box[3]) if dark(cpx[x, y])]
        if len(opened) > 20 and len(shut) > 8:
            samples.append((x, opened[0] + 7, opened[-1] - 2, (shut[0] + shut[-1]) / 2))
    lids.append(samples)

# Resting front legs: the exact master pixels the legless edit removed. The chest tufts above the legs
# differ between the two drawings, so that zone stays with the torso drawing.
leg_mask = diff_mask(master, legless).filter(ImageFilter.MaxFilter(3))
ImageDraw.Draw(leg_mask).rectangle((400, 0, 612, 711), fill=0)
# Fill each leg between its outlines. The fill fades in over its first rows: the leg has no drawn top
# edge, and its cream is a shade off the torso's.
px = leg_mask.load()
for y in range(leg_mask.height):
    t = max(0.0, min(1.0, (y - 712) / 70)); fade = round(255 * t * t * (3 - 2 * t))
    for lo, hi in ((0, SPLIT_X), (SPLIT_X, leg_mask.width)):
        xs = [x for x in range(lo, hi) if px[x, y]]
        if len(xs) > 1:
            for x in range(xs[0], xs[-1] + 1): px[x, y] = max(px[x, y], fade)
half = Image.new('L', master.size, 0)
ImageDraw.Draw(half).rectangle((0, 0, SPLIT_X - 1, 1024), fill=255)
add_master_part('legLeft', cut(master, ImageChops.multiply(leg_mask, half)))
add_master_part('legRight', cut(master, ImageChops.multiply(leg_mask, ImageChops.invert(half))))


def brown_fill(image):
    """Seal-brown paw fill without outlines (eroded so thin antialiased edges drop out)."""
    def test(p):
        r, g, b, a = p
        return 255 if a > 128 and 100 < r < 175 and g < 115 and r - b > 45 else 0
    mask = Image.new('L', image.size)
    mask.putdata([test(p) for p in image.getdata()])
    return mask.filter(ImageFilter.MinFilter(7))


def points(mask):
    px = mask.load()
    return [(x, y) for y in range(mask.height) for x in range(mask.width) if px[x, y]]


def centroid(pts):
    return (sum(p[0] for p in pts) / len(pts), sum(p[1] for p in pts) / len(pts))


paw = centroid(points(ImageChops.multiply(brown_fill(master), ImageChops.multiply(leg_mask, half))))
paw_right = centroid(points(ImageChops.multiply(brown_fill(master), ImageChops.multiply(leg_mask, ImageChops.invert(half)))))

# Arm poses: split the sheet by empty columns, straighten each pose so shoulder -> paw points down,
# fade the shoulder cap into nothing and match the paw brown to the master.
alpha = sheet.split()[3].point(lambda v: 255 if v > 40 else 0)
apx = alpha.load()
columns = [any(apx[x, y] for y in range(0, sheet.height, 2)) for x in range(sheet.width)] + [False]
runs, start = [], None
for x, filled in enumerate(columns):
    if filled and start is None: start = x
    if not filled and start is not None: runs.append((start, x)); start = None
assert len(runs) == 4, f'expected four poses on the sheet, found {len(runs)}'
arm_meta = {}
for name, (x0, x1) in zip(['armRest', 'armPress', 'armReach', 'armRaised'], runs):
    box = alpha.crop((x0, 0, x1, sheet.height)).getbbox()
    pad = 90
    pose = Image.new('RGBA', (x1 - x0 + pad * 2, box[3] - box[1] + pad * 2), (0, 0, 0, 0))
    pose.paste(sheet.crop((x0, box[1], x1, box[3])), (pad, pad))
    # Brown correction, weighted so cream and its shadow tone stay untouched.
    data = []
    for r, g, b, a in pose.getdata():
        w = max(0.0, min(1.0, (200 - r) / 50)) if r > 85 else 0.0
        if w > 0 and r - b > 30:
            r = round(r * (1 - w + w * MASTER_BROWN[0] / 142)); g = round(g * (1 - w + w * MASTER_BROWN[1] / 93))
            b = round(b * (1 - w + w * MASTER_BROWN[2] / 72))
        data.append((r, g, b, a))
    pose.putdata(data)

    def analyse(image):
        opaque = points(image.split()[3].point(lambda v: 255 if v > 128 else 0))
        brown = points(brown_fill(image))
        paw_c = centroid(brown)
        far = max(opaque, key=lambda p: (p[0] - paw_c[0]) ** 2 + (p[1] - paw_c[1]) ** 2)
        pivot = centroid([p for p in opaque if (p[0] - far[0]) ** 2 + (p[1] - far[1]) ** 2 < 70 ** 2])
        return paw_c, pivot, brown

    paw_c, pivot, _ = analyse(pose)
    lean = math.degrees(math.atan2(paw_c[0] - pivot[0], paw_c[1] - pivot[1]))
    straight = pose.convert('RGBa').rotate(-lean, resample=Image.BICUBIC, expand=True).convert('RGBA')
    paw_c, pivot, brown = analyse(straight)
    assert abs(paw_c[0] - pivot[0]) < 6, (name, paw_c, pivot)
    top = straight.split()[3].point(lambda v: 255 if v > 40 else 0).getbbox()[1]
    wrist = sorted(p[1] for p in brown)[len(brown) // 50] - 4
    # Feather: nothing at the very top of the cap, solid a little below the shoulder joint.
    fade_end = pivot[1] + 22
    spx = straight.load()
    for y in range(straight.height):
        t = max(0.0, min(1.0, (y - top - 4) / (fade_end - top - 4)))
        t = t * t * (3 - 2 * t)
        if t < 1:
            for x in range(straight.width):
                r, g, b, a = spx[x, y]
                if a: spx[x, y] = (r, g, b, round(a * t))
    box = straight.split()[3].point(lambda v: 255 if v > 8 else 0).getbbox()
    box = (box[0] - 3, box[1] - 3, box[2] + 3, box[3] + 3)
    image = scaled(straight.crop(box), ARM_K)
    arm_meta[name] = dict(pivotX=(pivot[0] - box[0]) * ARM_K, pivotY=(pivot[1] - box[1]) * ARM_K,
                          wristY=(wrist - box[1]) * ARM_K, pawY=(paw_c[1] - box[1]) * ARM_K)
    parts[name] = (image, None)
    if debug:
        shown = Image.new('RGBA', straight.size, (120, 140, 150, 255)); shown.alpha_composite(straight)
        d = ImageDraw.Draw(shown)
        for p, colour in ((pivot, 'red'), (paw_c, 'yellow')): d.ellipse((p[0] - 5, p[1] - 5, p[0] + 5, p[1] + 5), outline=colour, width=2)
        d.line((0, wrist, shown.width, wrist), fill='lime')
        shown.convert('RGB').save(debug / f'{name}.jpg', quality=90)

# Shelf-pack the atlas.
PAD, WIDTH = 2, 1024
x = y = shelf = 0
rects = {}
for name, (image, _) in parts.items():
    if x + image.width + PAD > WIDTH: x, y, shelf = 0, y + shelf + PAD, 0
    rects[name] = (x, y, image.width, image.height)
    x += image.width + PAD; shelf = max(shelf, image.height)
atlas = Image.new('RGBA', (WIDTH, y + shelf), (0, 0, 0, 0))
for name, (image, _) in parts.items(): atlas.paste(image, rects[name][:2])
out = root / 'Resources/characters/mocha-rig-parts.png'
atlas.save(out, optimize=True)
if debug:
    shown = Image.new('RGBA', atlas.size, (120, 140, 150, 255)); shown.alpha_composite(atlas)
    shown.convert('RGB').save(debug / 'atlas.jpg', quality=88)

f = lambda v: f'{v:.1f}'
print(f'// Generated by scripts/build-mocha-rig-assets.py — atlas {atlas.width}x{atlas.height}, rig space = master px * {K}.')
print(f'static let atlasSize = CGSize(width: {atlas.width}, height: {atlas.height})')
for name in ['torso', 'head', 'closedEyes', 'legLeft', 'legRight']:
    r, o = rects[name], parts[name][1]
    print(f'static let {name} = Part(atlas: CGRect(x: {r[0]}, y: {r[1]}, width: {r[2]}, height: {r[3]}), origin: CGPoint(x: {f(o[0])}, y: {f(o[1])}))')
for name, m in arm_meta.items():
    r = rects[name]
    print(f'static let {name} = Arm(atlas: CGRect(x: {r[0]}, y: {r[1]}, width: {r[2]}, height: {r[3]}), '
          f'pivot: CGPoint(x: {f(m["pivotX"])}, y: {f(m["pivotY"])}), wristY: {f(m["wristY"])}, pawY: {f(m["pawY"])})')
for name, samples in zip(['lidLeft', 'lidRight'], lids):
    rows = ', '.join(f'Lid(x: {f(x * K)}, open: {f(a * K)}, low: {f(b * K)}, shut: {f(c * K)})' for x, a, b, c in samples)
    print(f'static let {name} = [{rows}]')
print(f'static let restPawLeft = CGPoint(x: {f(paw[0] * K)}, y: {f(paw[1] * K)})')
print(f'static let restPawRight = CGPoint(x: {f(paw_right[0] * K)}, y: {f(paw_right[1] * K)})')
print(f'wrote {out}', file=sys.stderr)
