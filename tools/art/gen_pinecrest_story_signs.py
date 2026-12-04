"""Paint the Pinecrest evacuation-story atlas (Halloween night, Oct 31 1987).

One 512x512 nearest-filtered texture holds every painted surface used by
props/story/pinecrest_story.gd, so the whole story layer draws its opaque
props with a single material:

- spray-stencilled plywood boards ("QUARANTINE / STAY UNDER COVER",
  "PARADE CANCELLED / CIVIL DEFENSE", "DECON & SHELTER" with left and right
  arrows, "EVACUATED 10-31-87 / NO ENTRY", a Civil Defense search mark and
  two blank sheets)
- QUARANTINE and CIVIL DEFENSE barrier tape strips
- the cancelled parade flyer, a Civil Defense notice, the Pinecrest Clarion
  front page, a check-in clipboard form, drum and case labels
- road signs (ROAD CLOSED, PARADE ROUTE, EVACUATION ROUTE) and the check-in
  banner
- a white patch that vertex-coloured geometry samples

Original pixel art in a hand-set 5x7 block font, with light overspray, drips
and wear so it reads as painted in a hurry. The cell table (CELLS) is the
contract with pinecrest_story.gd; keep both in sync. Needs Pillow. Writes
assets/textures/story_pinecrest_signs.png.
"""

from pathlib import Path
from random import Random

from PIL import Image, ImageDraw

OUT = Path(__file__).resolve().parents[2] / "assets" / "textures" / "story_pinecrest_signs.png"
SIZE = 512

# Cell rectangles in pixels: x, y, w, h. Mirrored in pinecrest_story.gd.
CELLS = {
    "board_quarantine": (0, 0, 256, 96),
    "board_parade": (256, 0, 256, 96),
    "board_decon_r": (0, 96, 256, 96),
    "board_decon_l": (256, 96, 256, 96),
    "ply_a": (0, 192, 128, 64),
    "ply_b": (128, 192, 128, 64),
    "search_x": (256, 192, 128, 64),
    "board_evac": (384, 192, 128, 64),
    "tape_q": (0, 256, 512, 16),
    "tape_cd": (0, 272, 512, 16),
    "flyer_parade": (0, 288, 64, 80),
    "flyer_cd": (64, 288, 64, 80),
    "newspaper": (128, 288, 96, 64),
    "clipboard": (224, 288, 48, 64),
    "drum_label": (272, 288, 64, 64),
    "hazmat_label": (336, 288, 64, 32),
    "folder": (336, 320, 64, 32),
    "sign_road_closed": (400, 288, 112, 48),
    "sign_parade_route": (400, 336, 112, 48),
    "sign_evac_route": (0, 368, 96, 64),
    "banner_checkin": (96, 368, 160, 48),
    "stripes_ow": (256, 368, 128, 16),
    "white": (448, 448, 64, 64),
}

PLY = (176, 138, 92)
PLY_DARK = (150, 112, 70)
PLY_LIGHT = (196, 160, 112)
BLACK = (24, 22, 22)
RED = (178, 36, 30)
ORANGE = (232, 118, 30)
YELLOW = (240, 200, 40)
WHITE = (236, 230, 214)
PAPER = (222, 214, 192)
BLUE = (34, 74, 150)

# 5x7 block capitals, digits and the punctuation the signs need.
FONT = {
    "A": ["01110", "10001", "10001", "11111", "10001", "10001", "10001"],
    "B": ["11110", "10001", "10001", "11110", "10001", "10001", "11110"],
    "C": ["01111", "10000", "10000", "10000", "10000", "10000", "01111"],
    "D": ["11110", "10001", "10001", "10001", "10001", "10001", "11110"],
    "E": ["11111", "10000", "10000", "11110", "10000", "10000", "11111"],
    "F": ["11111", "10000", "10000", "11110", "10000", "10000", "10000"],
    "G": ["01111", "10000", "10000", "10011", "10001", "10001", "01111"],
    "H": ["10001", "10001", "10001", "11111", "10001", "10001", "10001"],
    "I": ["11111", "00100", "00100", "00100", "00100", "00100", "11111"],
    "J": ["00111", "00010", "00010", "00010", "00010", "10010", "01100"],
    "K": ["10001", "10010", "10100", "11000", "10100", "10010", "10001"],
    "L": ["10000", "10000", "10000", "10000", "10000", "10000", "11111"],
    "M": ["10001", "11011", "10101", "10101", "10001", "10001", "10001"],
    "N": ["10001", "11001", "10101", "10011", "10001", "10001", "10001"],
    "O": ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
    "P": ["11110", "10001", "10001", "11110", "10000", "10000", "10000"],
    "Q": ["01110", "10001", "10001", "10001", "10101", "10010", "01101"],
    "R": ["11110", "10001", "10001", "11110", "10100", "10010", "10001"],
    "S": ["01111", "10000", "10000", "01110", "00001", "00001", "11110"],
    "T": ["11111", "00100", "00100", "00100", "00100", "00100", "00100"],
    "U": ["10001", "10001", "10001", "10001", "10001", "10001", "01110"],
    "V": ["10001", "10001", "10001", "10001", "10001", "01010", "00100"],
    "W": ["10001", "10001", "10001", "10101", "10101", "10101", "01010"],
    "X": ["10001", "10001", "01010", "00100", "01010", "10001", "10001"],
    "Y": ["10001", "10001", "01010", "00100", "00100", "00100", "00100"],
    "Z": ["11111", "00001", "00010", "00100", "01000", "10000", "11111"],
    "0": ["01110", "10001", "10011", "10101", "11001", "10001", "01110"],
    "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
    "2": ["01110", "10001", "00001", "00010", "00100", "01000", "11111"],
    "3": ["11110", "00001", "00001", "01110", "00001", "00001", "11110"],
    "4": ["00010", "00110", "01010", "10010", "11111", "00010", "00010"],
    "5": ["11111", "10000", "11110", "00001", "00001", "10001", "01110"],
    "6": ["00110", "01000", "10000", "11110", "10001", "10001", "01110"],
    "7": ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
    "8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
    "9": ["01110", "10001", "10001", "01111", "00001", "00010", "01100"],
    "-": ["00000", "00000", "00000", "11111", "00000", "00000", "00000"],
    "&": ["01100", "10010", "10100", "01000", "10101", "10010", "01101"],
    "/": ["00001", "00010", "00010", "00100", "01000", "01000", "10000"],
    ".": ["00000", "00000", "00000", "00000", "00000", "01100", "01100"],
    ":": ["00000", "01100", "01100", "00000", "01100", "01100", "00000"],
    "!": ["00100", "00100", "00100", "00100", "00100", "00000", "00100"],
    "'": ["00100", "00100", "01000", "00000", "00000", "00000", "00000"],
    " ": ["00000"] * 7,
}

rng = Random(1987)


def text_width(s, scale, gap=1):
    return len(s) * (5 + gap) * scale - gap * scale


def stencil(img, s, cx, top, scale, color, gap=1, spray=0.0, drips=0, bridges=True):
    """Centre a word on cx. Stencil bridges split closed bowls like a cut
    stencil; spray adds overspray speckle; drips run paint down a few strokes."""
    px = img.load()
    w = text_width(s, scale, gap)
    left = int(round(cx - w / 2))
    strokes = []
    for i, ch in enumerate(s):
        glyph = FONT[ch]
        gx = left + i * (5 + gap) * scale
        for y, row in enumerate(glyph):
            for x, bit in enumerate(row):
                if bit != "1":
                    continue
                # Stencil bridge: break the vertical bowls on row 3 of round letters.
                if bridges and scale >= 2 and ch in "OQDB0C" and y == 3 and x in (0, 4):
                    continue
                for sy in range(scale):
                    for sx in range(scale):
                        X, Y = gx + x * scale + sx, top + y * scale + sy
                        if 0 <= X < img.width and 0 <= Y < img.height:
                            px[X, Y] = color + (255,)
                            strokes.append((X, Y))
    if spray > 0 and strokes:
        for _ in range(int(len(strokes) * spray)):
            X, Y = strokes[rng.randrange(len(strokes))]
            X += rng.randint(-2, 2)
            Y += rng.randint(-2, 2)
            if 0 <= X < img.width and 0 <= Y < img.height:
                base = px[X, Y]
                px[X, Y] = tuple(int(base[k] * 0.45 + color[k] * 0.55) for k in range(3)) + (255,)
    for _ in range(drips):
        X, Y = strokes[rng.randrange(len(strokes))]
        for d in range(rng.randint(3, 9) * max(1, scale // 2)):
            if Y + d < img.height:
                px[X, Y + d] = color + (255,)
    return strokes


def plywood(img, box, base=PLY, seed=0):
    x0, y0, w, h = box
    r = Random(seed)
    d = ImageDraw.Draw(img)
    d.rectangle((x0, y0, x0 + w - 1, y0 + h - 1), fill=base + (255,))
    # Grain: long wavy streaks, a couple of knots and patch plugs.
    for _ in range(h // 3):
        y = y0 + r.randrange(h)
        x = x0 + r.randrange(w // 2)
        length = r.randint(w // 4, w)
        shade = PLY_DARK if r.random() < 0.6 else PLY_LIGHT
        for k in range(length):
            yy = y + int(1.2 * ((k // 9) % 3 - 1))
            if x + k < x0 + w and y0 <= yy < y0 + h and r.random() < 0.85:
                img.putpixel((x + k, yy), shade + (255,))
    for _ in range(2 + w // 96):
        kx, ky = x0 + r.randrange(6, w - 6), y0 + r.randrange(4, h - 4)
        d.ellipse((kx - 3, ky - 2, kx + 3, ky + 2), fill=(118, 84, 52, 255))
        d.point((kx, ky), fill=(84, 58, 36, 255))
    # Darker weathered rim and nail heads along the edges.
    d.rectangle((x0, y0, x0 + w - 1, y0 + h - 1), outline=(132, 98, 62, 255))
    for nx in range(x0 + 6, x0 + w - 4, 22):
        for ny in (y0 + 3, y0 + h - 4):
            d.point((nx, ny), fill=(60, 60, 64, 255))
    # Rain streaks from the top edge.
    for _ in range(w // 12):
        sx = x0 + r.randrange(w)
        for k in range(r.randint(4, h // 2)):
            if r.random() < 0.7:
                p = img.getpixel((sx, y0 + k))
                img.putpixel((sx, y0 + k), tuple(int(c * 0.86) for c in p[:3]) + (255,))


def arrow(img, cx, cy, length, thick, head, color, direction):
    d = ImageDraw.Draw(img)
    s = 1 if direction > 0 else -1
    tail = cx - s * length // 2
    tip = cx + s * length // 2
    neck = tip - s * head
    d.rectangle((min(tail, neck), cy - thick // 2, max(tail, neck), cy + thick // 2), fill=color + (255,))
    d.polygon([(neck, cy - head), (tip, cy), (neck, cy + head)], fill=color + (255,))


def cd_emblem(img, cx, cy, r, ring=BLUE, tri=RED, field=WHITE):
    """Civil Defense mark: a red triangle with the letters CD in a white disc."""
    d = ImageDraw.Draw(img)
    d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=ring + (255,))
    d.ellipse((cx - r + 2, cy - r + 2, cx + r - 2, cy + r - 2), fill=field + (255,))
    t = r - 3
    d.polygon([(cx, cy - t), (cx + int(t * 0.87), cy + t // 2), (cx - int(t * 0.87), cy + t // 2)], fill=tri + (255,))
    if r >= 12:
        stencil(img, "CD", cx, cy - 3, 1, WHITE, bridges=False)


def paper(img, box, base, seed):
    x0, y0, w, h = box
    r = Random(seed)
    d = ImageDraw.Draw(img)
    d.rectangle((x0, y0, x0 + w - 1, y0 + h - 1), fill=base + (255,))
    for _ in range(w * h // 40):
        X, Y = x0 + r.randrange(w), y0 + r.randrange(h)
        p = img.getpixel((X, Y))
        img.putpixel((X, Y), tuple(max(0, c - r.randint(6, 22)) for c in p[:3]) + (255,))
    # Rain-soaked blotch.
    bx, by = x0 + r.randrange(w), y0 + r.randrange(h)
    for _ in range(60):
        X, Y = bx + r.randint(-6, 6), by + r.randint(-5, 5)
        if x0 <= X < x0 + w and y0 <= Y < y0 + h:
            p = img.getpixel((X, Y))
            img.putpixel((X, Y), tuple(int(c * 0.82) for c in p[:3]) + (255,))


def lines(img, x0, x1, y0, y1, step, color, ragged=True, seed=0):
    r = Random(seed)
    d = ImageDraw.Draw(img)
    for y in range(y0, y1, step):
        end = x1 - (r.randrange((x1 - x0) // 3) if ragged else 0)
        d.line((x0, y, end, y), fill=color + (255,))


def main():
    img = Image.new("RGBA", (SIZE, SIZE), (90, 90, 90, 255))
    d = ImageDraw.Draw(img)

    # --- Boards ------------------------------------------------------------
    x, y, w, h = CELLS["board_quarantine"]
    plywood(img, CELLS["board_quarantine"], seed=1)
    stencil(img, "QUARANTINE", x + w // 2, y + 14, 3, RED, spray=0.25, drips=7)
    stencil(img, "STAY UNDER COVER", x + w // 2, y + 56, 2, BLACK, spray=0.18, drips=3)
    d.line((x + 30, y + 80, x + w - 30, y + 80), fill=BLACK + (255,), width=2)

    x, y, w, h = CELLS["board_parade"]
    plywood(img, CELLS["board_parade"], base=(168, 132, 90), seed=2)
    stencil(img, "PARADE", x + w // 2, y + 8, 3, ORANGE, spray=0.2, drips=4)
    stencil(img, "CANCELLED", x + w // 2, y + 36, 2, BLACK, spray=0.2, drips=2)
    # Slapdash strike-through over the parade date.
    stencil(img, "10-31 7PM", x + w // 2, y + 56, 1, (90, 60, 40), bridges=False)
    d.line((x + 96, y + 59, x + 160, y + 61), fill=RED + (255,), width=2)
    cd_emblem(img, x + 26, y + 77, 12)
    stencil(img, "CIVIL DEFENSE", x + w // 2 + 14, y + 72, 2, RED, spray=0.15, drips=2)

    for key, direction in (("board_decon_r", 1), ("board_decon_l", -1)):
        x, y, w, h = CELLS[key]
        plywood(img, CELLS[key], base=(172, 136, 88), seed=3 + direction)
        stencil(img, "DECON & SHELTER", x + w // 2, y + 12, 2, BLACK, spray=0.2, drips=3)
        arrow(img, x + w // 2, y + 62, 150, 14, 22, RED, direction)

    plywood(img, CELLS["ply_a"], seed=5)
    plywood(img, CELLS["ply_b"], base=(158, 124, 84), seed=6)

    # Civil Defense house-search mark: an X with date, team and count.
    x, y, w, h = CELLS["search_x"]
    plywood(img, CELLS["search_x"], base=(164, 128, 86), seed=7)
    cx, cy = x + w // 2, y + h // 2
    for k in range(-1, 2):
        d.line((cx - 26 + k, cy - 26, cx + 26 + k, cy + 26), fill=ORANGE + (255,), width=3)
        d.line((cx + 26 + k, cy - 26, cx - 26 + k, cy + 26), fill=ORANGE + (255,), width=3)
    stencil(img, "10/31", cx, y + 3, 1, ORANGE, bridges=False)
    stencil(img, "CD4", x + 18, cy - 3, 1, ORANGE, bridges=False)
    stencil(img, "OK", x + w - 18, cy - 3, 1, ORANGE, bridges=False)
    stencil(img, "0", cx, y + h - 11, 1, ORANGE, bridges=False)

    x, y, w, h = CELLS["board_evac"]
    plywood(img, CELLS["board_evac"], base=(170, 134, 90), seed=8)
    stencil(img, "EVACUATED", x + w // 2, y + 8, 2, RED, spray=0.2, drips=3)
    stencil(img, "10-31-87", x + w // 2, y + 28, 1, BLACK, bridges=False)
    stencil(img, "NO ENTRY", x + w // 2, y + 42, 2, BLACK, spray=0.15, drips=2)

    # --- Barrier tape ------------------------------------------------------
    x, y, w, h = CELLS["tape_q"]
    d.rectangle((x, y, x + w - 1, y + h - 1), fill=YELLOW + (255,))
    d.line((x, y + 1, x + w, y + 1), fill=BLACK + (255,))
    d.line((x, y + h - 2, x + w, y + h - 2), fill=BLACK + (255,))
    phrase = "QUARANTINE - DO NOT CROSS - "
    pw = len(phrase) * 6
    for k in range(0, w + pw, pw):
        stencil(img, phrase.strip(), x + k + pw // 2 - 3, y + 4, 1, BLACK, bridges=False)
    x, y, w, h = CELLS["tape_cd"]
    for k in range(0, w, 16):
        d.polygon([(x + k, y + h), (x + k + 8, y), (x + k + 16, y), (x + k + 8, y + h)], fill=RED + (255,))
        d.polygon([(x + k + 8, y + h), (x + k + 16, y), (x + k + 24, y), (x + k + 16, y + h)], fill=WHITE + (255,))
    for k in range(0, w, 128):
        d.rectangle((x + k + 30, y + 3, x + k + 98, y + 12), fill=WHITE + (255,))
        stencil(img, "CIVIL DEF", x + k + 64, y + 4, 1, RED, bridges=False)

    # --- Paper -------------------------------------------------------------
    x, y, w, h = CELLS["flyer_parade"]
    paper(img, CELLS["flyer_parade"], (236, 140, 52), 11)
    stencil(img, "PINECREST", x + w // 2, y + 4, 1, BLACK, bridges=False)
    stencil(img, "PARADE", x + w // 2, y + 14, 1, BLACK, bridges=False)
    d.ellipse((x + 18, y + 26, x + 46, y + 52), fill=(214, 92, 22, 255), outline=BLACK + (255,))
    d.rectangle((x + 30, y + 22, x + 33, y + 27), fill=(60, 80, 40, 255))
    for ex in (x + 25, x + 36):
        d.polygon([(ex, y + 37), (ex + 3, y + 32), (ex + 6, y + 37)], fill=(255, 214, 90, 255))
    d.rectangle((x + 25, y + 42, x + 40, y + 45), fill=(255, 214, 90, 255))
    stencil(img, "OCT 31", x + w // 2, y + 56, 1, BLACK, bridges=False)
    stencil(img, "7PM", x + w // 2, y + 66, 1, BLACK, bridges=False)
    # Somebody scrawled across it.
    d.line((x + 4, y + 70, x + w - 6, y + 12), fill=RED + (255,), width=2)

    x, y, w, h = CELLS["flyer_cd"]
    paper(img, CELLS["flyer_cd"], PAPER, 12)
    cd_emblem(img, x + w // 2, y + 12, 9)
    stencil(img, "NOTICE", x + w // 2, y + 25, 1, BLACK, bridges=False)
    lines(img, x + 6, x + w - 6, y + 36, y + 58, 3, (90, 86, 80), seed=3)
    d.rectangle((x + 4, y + 61, x + w - 5, y + 73), fill=RED + (255,))
    stencil(img, "STAY IN", x + w // 2, y + 64, 1, WHITE, bridges=False)

    x, y, w, h = CELLS["newspaper"]
    paper(img, CELLS["newspaper"], (210, 204, 186), 13)
    stencil(img, "CLARION", x + w // 2, y + 3, 1, BLACK, bridges=False)
    d.line((x + 4, y + 12, x + w - 5, y + 12), fill=BLACK + (255,))
    stencil(img, "ACID FRONT", x + w // 2, y + 16, 1, BLACK, bridges=False)
    stencil(img, "NEARS TOWN", x + w // 2, y + 25, 1, BLACK, bridges=False)
    d.rectangle((x + 6, y + 36, x + 38, y + 58), fill=(96, 94, 90, 255))
    d.ellipse((x + 14, y + 40, x + 30, y + 52), fill=(60, 58, 56, 255))
    lines(img, x + 44, x + w - 6, y + 36, y + 60, 3, (80, 78, 74), seed=4)

    x, y, w, h = CELLS["clipboard"]
    d.rectangle((x, y, x + w - 1, y + h - 1), fill=(120, 84, 48, 255))
    paper(img, (x + 3, y + 6, w - 6, h - 9), (232, 228, 214), 14)
    d.rectangle((x + 16, y + 1, x + 31, y + 8), fill=(170, 172, 176, 255))
    stencil(img, "CHECK", x + w // 2, y + 11, 1, BLUE, bridges=False)
    lines(img, x + 6, x + w - 6, y + 22, y + h - 6, 4, (110, 120, 150), ragged=False, seed=5)
    for yy in range(y + 23, y + h - 8, 4):
        if rng.random() < 0.7:
            d.line((x + 7, yy - 1, x + 7 + rng.randrange(8, 26), yy - 1), fill=(40, 50, 110, 255))

    x, y, w, h = CELLS["drum_label"]
    d.rectangle((x, y, x + w - 1, y + h - 1), fill=YELLOW + (255,))
    for k in range(0, w, 8):
        d.rectangle((x + k, y, x + k + 3, y + 5), fill=BLACK + (255,))
        d.rectangle((x + k + 4, y + h - 6, x + k + 7, y + h - 1), fill=BLACK + (255,))
    cd_emblem(img, x + w // 2, y + 26, 14)
    stencil(img, "WATER", x + w // 2, y + 45, 1, BLACK, bridges=False)
    for _ in range(90):
        X, Y = x + rng.randrange(w), y + rng.randrange(h)
        img.putpixel((X, Y), (150, 96, 40, 255))

    x, y, w, h = CELLS["hazmat_label"]
    d.rectangle((x, y, x + w - 1, y + h - 1), fill=ORANGE + (255,))
    d.rectangle((x + 2, y + 2, x + w - 3, y + h - 3), outline=BLACK + (255,))
    stencil(img, "HAZMAT", x + w // 2, y + 6, 1, BLACK, bridges=False)
    stencil(img, "CD KIT", x + w // 2, y + 18, 1, BLACK, bridges=False)

    x, y, w, h = CELLS["folder"]
    paper(img, CELLS["folder"], (214, 182, 116), 15)
    d.rectangle((x + 4, y + 2, x + 24, y + 6), fill=(200, 168, 104, 255))
    stencil(img, "EVAC", x + w // 2, y + 12, 1, (110, 40, 30), bridges=False)
    lines(img, x + 8, x + w - 8, y + 23, y + 30, 3, (120, 100, 70), seed=6)

    # --- Road signs and banner ---------------------------------------------
    x, y, w, h = CELLS["sign_road_closed"]
    d.rectangle((x, y, x + w - 1, y + h - 1), fill=WHITE + (255,))
    d.rectangle((x + 2, y + 2, x + w - 3, y + h - 3), outline=BLACK + (255,), width=2)
    stencil(img, "ROAD", x + w // 2, y + 8, 2, BLACK, bridges=False)
    stencil(img, "CLOSED", x + w // 2, y + 26, 2, BLACK, bridges=False)

    x, y, w, h = CELLS["sign_parade_route"]
    d.rectangle((x, y, x + w - 1, y + h - 1), fill=ORANGE + (255,))
    d.rectangle((x + 2, y + 2, x + w - 3, y + h - 3), outline=BLACK + (255,), width=2)
    stencil(img, "PARADE", x + w // 2, y + 8, 2, BLACK, bridges=False)
    stencil(img, "ROUTE", x + w // 2, y + 26, 2, BLACK, bridges=False)

    x, y, w, h = CELLS["sign_evac_route"]
    d.rectangle((x, y, x + w - 1, y + h - 1), fill=BLUE + (255,))
    d.rectangle((x + 2, y + 2, x + w - 3, y + h - 3), outline=WHITE + (255,), width=2)
    stencil(img, "EVACUATION", x + w // 2, y + 7, 1, WHITE, bridges=False)
    stencil(img, "ROUTE", x + w // 2, y + 17, 1, WHITE, bridges=False)
    d.ellipse((x + w // 2 - 15, y + 28, x + w // 2 + 15, y + 58), fill=WHITE + (255,))
    arrow(img, x + w // 2, y + 43, 22, 4, 7, BLUE, 1)

    x, y, w, h = CELLS["banner_checkin"]
    paper(img, CELLS["banner_checkin"], (230, 226, 210), 16)
    d.rectangle((x + 1, y + 1, x + w - 2, y + h - 2), outline=BLUE + (255,), width=2)
    cd_emblem(img, x + 22, y + h // 2, 14)
    stencil(img, "CIVIL DEFENSE", x + 96, y + 8, 1, BLUE, bridges=False)
    stencil(img, "CHECK-IN", x + 96, y + 20, 2, RED, bridges=False)
    for _ in range(4):
        sx = x + rng.randrange(w)
        for k in range(rng.randint(6, h - 4)):
            p = img.getpixel((sx, y + k))
            img.putpixel((sx, y + k), tuple(int(c * 0.85) for c in p[:3]) + (255,))

    # Type I barricade rail: reflective orange and white diagonal stripes.
    x, y, w, h = CELLS["stripes_ow"]
    d.rectangle((x, y, x + w - 1, y + h - 1), fill=WHITE + (255,))
    for k in range(-16, w, 16):
        d.polygon([(x + max(0, k), y + h - 1), (x + min(w - 1, k + 8 + h - 1), y),
                   (x + min(w - 1, k + 16 + h - 1), y), (x + max(0, k + 8), y + h - 1)], fill=ORANGE + (255,))
    d.rectangle((x, y, x + w - 1, y + h - 1), outline=(120, 110, 96, 255))

    x, y, w, h = CELLS["white"]
    d.rectangle((x, y, x + w - 1, y + h - 1), fill=(255, 255, 255, 255))

    OUT.parent.mkdir(parents=True, exist_ok=True)
    img.save(OUT)
    print(f"wrote {OUT}")


if __name__ == "__main__":
    main()
