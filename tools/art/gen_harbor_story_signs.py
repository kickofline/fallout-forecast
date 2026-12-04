"""Generate weathered 1987 Harbor Point stencil signage and nautical chart textures.

Writes nearest-filtered pixel-art PNGs to assets/textures/story_harbor_*.png
(requires Pillow). Run `godot --headless --path . --import` afterward so Godot
creates/refreshes matching .import files.
"""

from math import cos, radians, sin
from pathlib import Path
from random import Random

from PIL import Image, ImageDraw

OUT_DIR = Path(__file__).resolve().parents[2] / "assets" / "textures"

# Crisp 5x7 uppercase block stencil font (digits, space, hyphen, slash).
FONT_5X7 = {
    "A": ["01110", "10001", "10001", "11111", "10001", "10001", "10001"],
    "B": ["11110", "10001", "10001", "11110", "10001", "10001", "11110"],
    "C": ["01111", "10000", "10000", "10000", "10000", "10000", "01111"],
    "D": ["11110", "10001", "10001", "10001", "10001", "10001", "11110"],
    "E": ["11111", "10000", "10000", "11110", "10000", "10000", "11111"],
    "F": ["11111", "10000", "10000", "11110", "10000", "10000", "10000"],
    "G": ["01111", "10000", "10000", "10111", "10001", "10001", "01111"],
    "H": ["10001", "10001", "10001", "11111", "10001", "10001", "10001"],
    "I": ["11111", "00100", "00100", "00100", "00100", "00100", "11111"],
    "J": ["00111", "00010", "00010", "00010", "10010", "10010", "01100"],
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
    "W": ["10001", "10001", "10001", "10101", "10101", "11011", "10001"],
    "X": ["10001", "10001", "01010", "00100", "01010", "10001", "10001"],
    "Y": ["10001", "10001", "01010", "00100", "00100", "00100", "00100"],
    "Z": ["11111", "00001", "00010", "00100", "01000", "10000", "11111"],
    "0": ["01110", "10011", "10101", "10101", "11001", "10001", "01110"],
    "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
    "2": ["01110", "10001", "00001", "00110", "01000", "10000", "11111"],
    "3": ["11110", "00001", "00001", "01110", "00001", "00001", "11110"],
    "4": ["00010", "00110", "01010", "10010", "11111", "00010", "00010"],
    "5": ["11111", "10000", "11110", "00001", "00001", "10001", "01110"],
    "6": ["01110", "10000", "11110", "10001", "10001", "10001", "01110"],
    "7": ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
    "8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
    "9": ["01110", "10001", "10001", "01111", "00001", "00010", "01100"],
    "-": ["00000", "00000", "00000", "11111", "00000", "00000", "00000"],
    "/": ["00001", "00010", "00010", "00100", "01000", "01000", "10000"],
    ".": ["00000", "00000", "00000", "00000", "00000", "01100", "01100"],
    " ": ["00000", "00000", "00000", "00000", "00000", "00000", "00000"],
}


def draw_text(img: Image.Image, text: str, top: int, color: tuple, scale: int = 1,
              center_x: int | None = None, left: int | None = None, spacing: int = 1) -> None:
    glyph_w = 5 * scale
    step = glyph_w + spacing * scale
    total_w = len(text) * step - spacing * scale
    if left is None:
        cx = img.width // 2 if center_x is None else center_x
        left = cx - total_w // 2
    for idx, ch in enumerate(text.upper()):
        rows = FONT_5X7.get(ch, FONT_5X7[" "])
        gx = left + idx * step
        for ry, row in enumerate(rows):
            for rx, bit in enumerate(row):
                if bit == "1":
                    for sy in range(scale):
                        for sx in range(scale):
                            px = gx + rx * scale + sx
                            py = top + ry * scale + sy
                            if 0 <= px < img.width and 0 <= py < img.height:
                                img.putpixel((px, py), color)


def draw_hazard_stripe_bar(img: Image.Image, y0: int, y1: int, col_a: tuple, col_b: tuple, period: int = 12) -> None:
    for y in range(y0, y1):
        for x in range(img.width):
            c = col_a if ((x + y) // (period // 2)) % 2 == 0 else col_b
            img.putpixel((x, y), c)


def add_bolts(draw: ImageDraw.ImageDraw, w: int, h: int, inset: int = 4) -> None:
    steel = (78, 84, 82, 255)
    dark = (26, 28, 30, 255)
    for bx, by in ((inset, inset), (w - inset - 2, inset), (inset, h - inset - 2), (w - inset - 2, h - inset - 2)):
        draw.rectangle((bx, by, bx + 2, by + 2), fill=dark)
        draw.rectangle((bx, by, bx + 1, by + 1), fill=steel)


def weather_board(img: Image.Image, seed: int, rust_amount: int = 90, drips: int = 9) -> None:
    rng = Random(seed)
    w, h = img.size
    rust = (118, 62, 34, 255)
    grime = (36, 42, 38, 255)
    # Subtle salt-grime & enamel wear blotches.
    for _ in range(170):
        x, y = rng.randrange(1, w - 1), rng.randrange(1, h - 1)
        r, g, b, a = img.getpixel((x, y))
        delta = rng.choice((-18, -12, 10))
        img.putpixel((x, y), (max(0, min(255, r + delta)),
                              max(0, min(255, g + delta)),
                              max(0, min(255, b + delta)), a))
    # Edge rust chips along the perimeter.
    for _ in range(rust_amount):
        if rng.random() < 0.65:
            x = rng.randrange(0, w)
            y = rng.choice((rng.randrange(0, 5), rng.randrange(h - 5, h)))
        else:
            x = rng.choice((rng.randrange(0, 5), rng.randrange(w - 5, w)))
            y = rng.randrange(0, h)
        img.putpixel((x, y), rust if rng.random() < 0.7 else grime)
    # Vertical storm rain-rust streaks dripping from top bolts and rim.
    for _ in range(drips):
        sx = rng.randrange(4, w - 4)
        length = rng.randrange(6, 22)
        for dy in range(length):
            if rng.random() < 0.72:
                r, g, b, a = img.getpixel((sx, dy))
                img.putpixel((sx, dy), (int(r * 0.76), int(g * 0.74), int(b * 0.68), a))


def make_quarantine_board() -> None:
    """128x64: PORT QUARANTINE / NO DEPARTURES (red header on weathered cream board)."""
    w, h = 128, 64
    cream = (224, 214, 188, 255)
    red = (178, 42, 38, 255)
    dark = (24, 26, 28, 255)
    amber = (228, 178, 44, 255)

    img = Image.new("RGBA", (w, h), cream)
    draw = ImageDraw.Draw(img)
    draw.rectangle((0, 0, w - 1, h - 1), outline=dark, width=2)
    # Top red header banner.
    draw.rectangle((3, 3, w - 4, 24), fill=red)
    draw_text(img, "PORT QUARANTINE", 7, cream, scale=1, spacing=1)
    # Emphasize header with second crisp bold pass offset by 1px vertically.
    draw_text(img, "PORT QUARANTINE", 14, cream, scale=1, spacing=1)
    # Actually draw clean double-height-feeling text on red band: clear and redraw cleanly.
    draw.rectangle((3, 3, w - 4, 23), fill=red)
    draw_text(img, "PORT QUARANTINE", 8, (242, 234, 214, 255), scale=1, spacing=2)
    # Bold main directive.
    draw_text(img, "NO DEPARTURES", 29, dark, scale=1, spacing=2)
    draw_text(img, "NO DEPARTURES", 30, dark, scale=1, spacing=2)
    # Subline & bottom caution bar.
    draw_text(img, "USCG ORDER 10/31/87", 43, red, scale=1, spacing=1)
    draw_hazard_stripe_bar(img, h - 9, h - 3, amber, dark, period=12)
    add_bolts(draw, w, h, inset=4)
    weather_board(img, seed=19871, rust_amount=95, drips=10)
    img.save(OUT_DIR / "story_harbor_quarantine.png")


def make_vessels_board() -> None:
    """128x64: VESSELS HELD / SEEK SHELTER (Civil Defense safety yellow board)."""
    w, h = 128, 64
    yellow = (232, 186, 42, 255)
    dark = (22, 24, 26, 255)
    red = (176, 44, 36, 255)
    cream = (238, 228, 200, 255)

    img = Image.new("RGBA", (w, h), yellow)
    draw = ImageDraw.Draw(img)
    draw.rectangle((0, 0, w - 1, h - 1), outline=dark, width=3)
    draw.rectangle((4, 4, w - 5, h - 5), outline=dark, width=1)

    # Left Civil Defense radiation/shelter disc emblem.
    cx, cy, r = 20.5, 31.5, 13.0
    draw.ellipse((cx - r, cy - r, cx + r, cy + r), fill=dark)
    for k in range(3):
        a = radians(-90 + k * 120)
        tip = (cx + cos(a) * 2.5, cy + sin(a) * 2.5)
        base = (cx + cos(a) * 10.0, cy + sin(a) * 10.0)
        px, py = -sin(a) * 4.5, cos(a) * 4.5
        draw.polygon([tip, (base[0] + px, base[1] + py), (base[0] - px, base[1] - py)], fill=yellow)

    # Right text block.
    draw.rectangle((38, 8, w - 8, 23), fill=dark)
    draw_text(img, "VESSELS HELD", 12, cream, scale=1, center_x=80, spacing=1)
    draw_text(img, "SEEK SHELTER", 29, dark, scale=1, center_x=80, spacing=1)
    draw_text(img, "SEEK SHELTER", 30, dark, scale=1, center_x=80, spacing=1)
    draw.rectangle((38, 43, w - 8, 55), fill=red)
    draw_text(img, "SLIPS SEALED", 46, cream, scale=1, center_x=80, spacing=1)

    add_bolts(draw, w, h, inset=5)
    weather_board(img, seed=19872, rust_amount=85, drips=8)
    img.save(OUT_DIR / "story_harbor_vessels.png")


def make_biohazard_board() -> None:
    """128x64: BIO-HAZARD SECTOR / KEEP CLEAR (dark charcoal + orange/amber stencil)."""
    w, h = 128, 64
    charcoal = (30, 34, 36, 255)
    orange = (232, 114, 36, 255)
    amber = (238, 192, 52, 255)
    cream = (232, 222, 198, 255)

    img = Image.new("RGBA", (w, h), charcoal)
    draw = ImageDraw.Draw(img)
    draw_hazard_stripe_bar(img, 0, 7, amber, charcoal, period=12)
    draw_hazard_stripe_bar(img, h - 7, h, amber, charcoal, period=12)
    draw.rectangle((0, 7, w - 1, h - 8), outline=orange, width=2)

    # Warning triangle on left with exclamation mark.
    tri = [(21, 14), (35, 48), (7, 48)]
    draw.polygon(tri, fill=orange, outline=amber)
    draw.rectangle((20, 24, 22, 37), fill=charcoal)
    draw.rectangle((20, 41, 22, 44), fill=charcoal)

    # Bold stencil warning text on right.
    draw_text(img, "BIO-HAZARD", 14, orange, scale=1, center_x=82, spacing=2)
    draw_text(img, "BIO-HAZARD", 15, orange, scale=1, center_x=82, spacing=2)
    draw_text(img, "SECTOR", 28, cream, scale=1, center_x=82, spacing=2)
    draw.line((44, 38, 118, 38), fill=amber, width=1)
    draw_text(img, "KEEP CLEAR", 43, amber, scale=1, center_x=82, spacing=2)

    add_bolts(draw, w, h, inset=4)
    weather_board(img, seed=19873, rust_amount=80, drips=7)
    img.save(OUT_DIR / "story_harbor_biohazard.png")


def make_nautical_chart() -> None:
    """96x64: 1987 Harbor Point nautical chart with red quarantine grease-pencil marks."""
    w, h = 96, 64
    paper = (212, 206, 184, 255)
    water = (152, 186, 184, 255)
    land = (186, 178, 152, 255)
    grid = (122, 144, 140, 255)
    ink = (36, 48, 52, 255)
    red = (184, 46, 42, 255)

    img = Image.new("RGBA", (w, h), paper)
    draw = ImageDraw.Draw(img)
    draw.rectangle((2, 2, w - 3, h - 3), outline=ink, width=1)
    # Harbor tidal basin & land blocks.
    draw.rectangle((4, 4, w - 5, h - 5), fill=water)
    # North cannery shore & piers.
    draw.rectangle((4, 4, w - 5, 22), fill=land)
    draw.rectangle((10, 22, 18, 46), fill=land)  # West pier
    draw.rectangle((26, 22, 33, 38), fill=land)  # Rescue pier
    draw.rectangle((42, 28, 62, 42), fill=land)  # Fish exchange island
    draw.rectangle((48, 22, 56, 28), fill=land)  # Lift bridge
    draw.rectangle((72, 22, 82, 46), fill=land)  # Pilots walk
    draw.rectangle((42, 46, w - 5, h - 5), fill=land)  # Outer wharf
    # Chart lat/lon grid lines.
    for x in range(12, w - 4, 14):
        draw.line((x, 4, x, h - 5), fill=grid, width=1)
    for y in range(12, h - 4, 12):
        draw.line((4, y, w - 5, y), fill=grid, width=1)
    # Compass rose in SW water corner.
    cx, cy = 22, 52
    draw.ellipse((cx - 7, cy - 7, cx + 7, cy + 7), outline=ink, width=1)
    draw.line((cx, cy - 8, cx, cy + 8), fill=ink, width=1)
    draw.line((cx - 8, cy, cx + 8, cy), fill=ink, width=1)
    # Red grease-pencil quarantine X marks on Tide Lock, West Pier, Outer Wharf.
    for mx, my in ((86, 34), (14, 34), (52, 34), (66, 54)):
        draw.line((mx - 5, my - 5, mx + 5, my + 5), fill=red, width=2)
        draw.line((mx - 5, my + 5, mx + 5, my - 5), fill=red, width=2)
    draw.ellipse((34, 18, 88, 58), outline=red, width=1)
    draw_text(img, "SEALED", 8, red, scale=1, center_x=50, spacing=1)
    weather_board(img, seed=19874, rust_amount=30, drips=4)
    img.save(OUT_DIR / "story_harbor_chart.png")


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    make_quarantine_board()
    make_vessels_board()
    make_biohazard_board()
    make_nautical_chart()
    print("Wrote 4 Harbor Point story textures to", OUT_DIR)


if __name__ == "__main__":
    main()
