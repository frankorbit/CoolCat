#!/usr/bin/env python3
"""Build Mocha's 4x4 roaming atlas from the generated source drawings.

Usage: python3 scripts/build-mocha-atlas.py <source-dir> [--preview <png>]

Reads 01-母图 / 02-闭眼 / 03-无前腿 / 06-走路四帧 / 07-跑蹲跳 / 08-睡舔伸 from <source-dir> and the
raised front leg from Resources/characters/mocha-rig-parts.png (so run build-mocha-rig-assets.py first).
Writes Resources/characters/siamese-mocha-atlas.png and prints the baseline of every cell; paste that
line into MochaSprites.baselines (Sources/CatWalker.swift) and windows/src/core/CharacterSprites.hpp.

Cell order is the one CatWalker.drawCharacterCatSprite expects:
 0 sit      1 blink     2 left paw up  3 right paw up
 4-7 walk cycle
 8 run long 9 run short 10 crouch      11 leap
 12 sleep   13 groom    14 stretch     15 idle
Only Pillow is required.
"""
import re, sys
from pathlib import Path
from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
CELL = 512
K = 0.7                                   # master px -> rig px, same as build-mocha-rig-assets.py
SPLIT_X = 498                             # master x of the outline shared by the two front paws
EYE_BOXES = [(314, 318, 482, 466), (541, 318, 709, 466)]
TUFT = (400, 0, 612, 711)                 # chest fur that differs slightly between 01 and 03
MASTER_AXIS = 512                         # master x that sits on the cell's vertical centre line
SHOULDERS = [(415.0, 665.0), (582.0, 665.0)]   # master px, MochaRig.shoulders / K
SIT_HEIGHT = 0.938                        # sitting cat height / cell height; the head must stay inside the
                                          # peek-sprite crop of cell 0 (x .18-.82, y .04-.62 of the cell)
SIT_BASELINE = 0.98
WALK_WIDTH, WALK_BASELINE = 492, 0.92
RUN_WIDTH = 506                           # widest a frame of sheet 07 may be inside its cell
REST_SCALE, STRETCH_WIDTH = 1.353, 498    # sleep/groom match the sitting cat; the stretch only has to fit

source = Path(sys.argv[1]).expanduser()
preview = Path(sys.argv[sys.argv.index('--preview') + 1]) if '--preview' in sys.argv else None


def load(name):
    image = Image.open(source / name).convert('RGBA')
    alpha = image.getchannel('A').point(lambda a: 0 if a < 8 else a)
    image.putalpha(alpha)
    return image


def diff_mask(a, b, threshold=24):
    d = ImageChops.difference(a, b)
    r, g, bl, al = d.split()
    return ImageChops.lighter(ImageChops.lighter(r, g), ImageChops.lighter(bl, al)).point(lambda v: 255 if v > threshold else 0)


def fill_holes(mask):
    padded = Image.new('L', (mask.width + 2, mask.height + 2), 0)
    padded.paste(mask, (1, 1))
    ImageDraw.floodfill(padded, (0, 0), 128)
    return padded.point(lambda v: 0 if v == 128 else 255).crop((1, 1, mask.width + 1, mask.height + 1))


master, closed, legless = load('01-母图.png'), load('02-闭眼.png'), load('03-无前腿.png')
assert master.size == closed.size == legless.size == (1024, 1024)

# --- sitting cells, composed in master space -------------------------------------------------
band = Image.new('L', master.size, 0)
for box in EYE_BOXES:
    ImageDraw.Draw(band).rounded_rectangle((box[0] - 8, box[1] + 4, box[2] + 8, box[3] - 4), radius=24, fill=255)
blink = Image.composite(closed, master, band.filter(ImageFilter.GaussianBlur(4)))

legs = fill_holes(diff_mask(master, legless).filter(ImageFilter.MaxFilter(5)))
ImageDraw.Draw(legs).rectangle(TUFT, fill=0)

swift = (ROOT / 'Sources/MochaRig.swift').read_text()
m = re.search(r'armRaised = Arm\(atlas: CGRect\(x: (\d+), y: (\d+), width: (\d+), height: (\d+)\), pivot: CGPoint\(x: ([\d.]+), y: ([\d.]+)\)', swift)
assert m, 'armRaised constants not found in MochaRig.swift'
ax, ay, aw, ah = (int(v) for v in m.groups()[:4])
pivot = (float(m.group(5)), float(m.group(6)))
parts = Image.open(ROOT / 'Resources/characters/mocha-rig-parts.png').convert('RGBA')
arm = parts.crop((ax, ay, ax + aw, ay + ah))
arm = arm.resize((round(aw / K), round(ah / K)), Image.LANCZOS)
pivot = (pivot[0] / K, pivot[1] / K)


def inner_edge(side):
    """Per-row x where the leg being removed ends: just before the other leg's own inner outline.
    Higher up the two outlines are apart with belly between them; near the paws they merge into one line."""
    px, edge, centre = master.load(), {}, SPLIT_X + 2
    dark = lambda x, y: sum(px[x, y][:3]) < 200
    step = 1 if side == 0 else -1
    for y in range(master.height):
        x = centre
        while abs(x - centre) < 40 and not dark(x, y): x += step
        if abs(x - centre) == 40:
            edge[y] = centre
            continue
        near = far = x
        while abs(near - step - centre) < 14 and dark(near - step, y): near -= step
        while abs(far + step - centre) < 40 and dark(far + step, y): far += step
        edge[y] = max(near, far - 6) if side == 0 else min(near, far + 6)
    return edge


def paw_up(side):
    """Master with one front leg replaced by the rig's raised leg (0 = viewer's left)."""
    half, edge = Image.new('L', master.size, 0), inner_edge(side)
    draw = ImageDraw.Draw(half)
    for y, x in edge.items():
        draw.line([(0, y), (x - 1, y)] if side == 0 else [(x + 1, y), (1023, y)], fill=255)
    removed = ImageChops.multiply(legs, half).filter(ImageFilter.GaussianBlur(0.8))
    out = Image.composite(legless, master, removed)
    image, px = (arm, pivot[0]) if side == 0 else (arm.transpose(Image.FLIP_LEFT_RIGHT), arm.width - pivot[0])
    out.alpha_composite(image, (round(SHOULDERS[side][0] - px), round(SHOULDERS[side][1] - pivot[1])))
    return out


def sit_cell(image):
    box = master.getbbox()                      # every sitting cell shares the master's placement
    scale = SIT_HEIGHT * CELL / (box[3] - box[1])
    size = round(1024 * scale)
    small = image.resize((size, size), Image.LANCZOS)
    cell = Image.new('RGBA', (CELL, CELL), (0, 0, 0, 0))
    paste(cell, small, CELL / 2 - MASTER_AXIS * scale, SIT_BASELINE * CELL - box[3] * scale)
    return cell


def paste(cell, image, x, y):
    """alpha_composite that tolerates negative offsets."""
    x, y = round(x), round(y)
    sx, sy = max(0, -x), max(0, -y)
    crop = image.crop((sx, sy, min(image.width, CELL - x), min(image.height, CELL - y)))
    lost = image.getbbox()
    assert lost and x + lost[0] >= 0 and y + lost[1] >= 0 and x + lost[2] <= CELL and y + lost[3] <= CELL, \
        f'artwork would be cropped by the cell: {lost} at {(x, y)}'
    cell.alpha_composite(crop, (max(0, x), max(0, y)))


def side_cell(frame, scale, box, bottom=None):
    """Place a side-view frame: `box` (source px) is centred horizontally, its bottom lands on `bottom`."""
    big = frame.resize((round(frame.width * scale), round(frame.height * scale)), Image.LANCZOS)
    cell = Image.new('RGBA', (CELL, CELL), (0, 0, 0, 0))
    width, height = (box[2] - box[0]) * scale, (box[3] - box[1]) * scale
    y = (bottom if bottom is not None else (CELL + height) / 2) - box[3] * scale
    paste(cell, big, (CELL - width) / 2 - box[0] * scale, y)
    return cell


def union(boxes):
    return (min(b[0] for b in boxes), min(b[1] for b in boxes), max(b[2] for b in boxes), max(b[3] for b in boxes))


cells = [None] * 16
cells[0] = sit_cell(master)
cells[1] = sit_cell(blink)
cells[2] = sit_cell(paw_up(0))
cells[3] = sit_cell(paw_up(1))
cells[15] = sit_cell(master)

walk_sheet = load('06-走路四帧.png')
walk = [walk_sheet.crop((i % 2 * 512, i // 2 * 512, i % 2 * 512 + 512, i // 2 * 512 + 512)) for i in range(4)]
walk_box = union([f.getbbox() for f in walk])        # one transform for the cycle: head and torso stay registered
walk_scale = WALK_WIDTH / (walk_box[2] - walk_box[0])
for i, frame in enumerate(walk):
    cells[4 + i] = side_cell(frame, walk_scale, walk_box, WALK_BASELINE * CELL)

run_sheet = load('07-跑蹲跳.png')
run = [run_sheet.crop((i % 2 * 512, i // 2 * 512, i % 2 * 512 + 512, i // 2 * 512 + 512)) for i in range(4)]
width = lambda f: f.getbbox()[2] - f.getbbox()[0]
# The long run frame is wider than a walk frame, so the run pair has to be a little smaller than the walk
# (the old atlas had the same ratio). The crouch fits at walk scale; the leap is as large as its cell allows.
run_scale = RUN_WIDTH / max(width(run[0]), width(run[1]))
scales = [run_scale, run_scale, min(walk_scale, RUN_WIDTH / width(run[2])), min(walk_scale, RUN_WIDTH / width(run[3]))]
for i, frame in enumerate(run):
    cells[8 + i] = side_cell(frame, scales[i], frame.getbbox())

rest_sheet = load('08-睡舔伸.png')
rest = [rest_sheet.crop((i * 512, 0, i * 512 + 512, rest_sheet.height)) for i in range(3)]
rest = [f.crop((0, f.getbbox()[1] - 4, 512, f.getbbox()[3] + 4)) for f in rest]
cells[12] = side_cell(rest[0], REST_SCALE, rest[0].getbbox())
cells[13] = side_cell(rest[1], REST_SCALE, rest[1].getbbox(), SIT_BASELINE * CELL)
cells[14] = side_cell(rest[2], STRETCH_WIDTH / (rest[2].getbbox()[2] - rest[2].getbbox()[0]), rest[2].getbbox())

atlas = Image.new('RGBA', (CELL * 4, CELL * 4), (0, 0, 0, 0))
baselines = []
for i, cell in enumerate(cells):
    atlas.alpha_composite(cell, (i % 4 * CELL, i // 4 * CELL))
    measured = cell.getbbox()[3] / CELL
    # Frames that alternate in one cycle must share a baseline, or the registered body would bob.
    baselines.append(SIT_BASELINE if i < 4 or i in (13, 15) else WALK_BASELINE if i < 8 else round(measured - 0.003, 2))
out = ROOT / 'Resources/characters/siamese-mocha-atlas.png'
atlas.save(out, optimize=True)
print('wrote', out, atlas.size, f'{out.stat().st_size / 1024:.0f} KB')
print(f'scales: sit {SIT_HEIGHT * CELL / (master.getbbox()[3] - master.getbbox()[1]):.3f} walk {walk_scale:.3f} run/crouch/leap {scales[0]:.3f}/{scales[2]:.3f}/{scales[3]:.3f}')
print('baselines: [' + ','.join(f'{b:.2f}' for b in baselines) + ']')
for i, cell in enumerate(cells):
    print(i, cell.getbbox())

if preview:
    sheet = Image.new('RGBA', atlas.size, (170, 180, 175, 255))
    sheet.alpha_composite(atlas)
    draw = ImageDraw.Draw(sheet)
    for i in range(1, 4):
        draw.line([(i * CELL, 0), (i * CELL, CELL * 4)], fill=(255, 0, 0, 255))
        draw.line([(0, i * CELL), (CELL * 4, i * CELL)], fill=(255, 0, 0, 255))
    sheet.convert('RGB').save(preview)
