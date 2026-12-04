"""Generate crisp 1987 nearest-filtered painted stencil sign & paper textures for
Maple Hollow's environmental storytelling (props/story/maple_hollow_story.gd).

Outputs (needs Pillow):
  assets/textures/story_maple_hollow_closed.png      (128x64)
  assets/textures/story_maple_hollow_chapel.png      (128x64)
  assets/textures/story_maple_hollow_checkpoint.png  (128x64)
  assets/textures/story_maple_hollow_map_flyer.png   (64x64: top=topo map, bottom=evac flyer)
"""

from math import cos, radians, sin
from pathlib import Path
from random import Random

from PIL import Image, ImageDraw

OUT_DIR = Path(__file__).resolve().parents[2] / "assets" / "textures"

# Crisp 5x7 block capitals, digits, and punctuation for 1987 stencils.
FONT_5X7 = {
    "A": ["01110", "10001", "10001", "11111", "10001", "10001", "10001"],
    "B": ["11110", "10001", "10001", "11110", "10001", "10001", "11110"],
    "C": ["01111", "10000", "10000", "10000", "10000", "10000", "01111"],
    "D": ["11110", "10001", "10001", "10001", "10001", "10001", "11110"],
    "E": ["11111", "10000", "10000", "11110", "10000", "10000", "11111"],
    "F": ["11111", "10000", "10000", "11110", "10000", "10000", "10000"],
    "G": ["01111", "10000", "10000", "10111", "10001", "10001", "01110"],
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
    ".": ["00000", "00000", "00000", "00000", "00000", "01100", "01100"],
    ">": ["10000", "01000", "00100", "00010", "00100", "01000", "10000"],
    "!": ["00100", "00100", "00100", "00100", "00100", "00000", "00100"],
    " ": ["00000", "00000", "00000", "00000", "00000", "00000", "00000"],
}


def draw_text(img: Image.Image, word: str, top: int, color: tuple, left: int | None = None,
              scale_x: int = 1, scale_y: int = 1, spacing: int = 1, bold: bool = False) -> None:
    char_w = 5 * scale_x + (1 if bold else 0)
    total_w = len(word) * (char_w + spacing) - spacing
    x0 = (img.width - total_w) // 2 if left is None else left
    for i, ch in enumerate(word):
        glyph = FONT_5X7.get(ch, FONT_5X7[" "])
        gx = x0 + i * (char_w + spacing)
        for ry, row in enumerate(glyph):
            for rx, bit in enumerate(row):
                if bit == "1":
                    for sy in range(scale_y):
                        for sx in range(scale_x + (1 if bold else 0)):
                            px = gx + rx * scale_x + sx
                            py = top + ry * scale_y + sy
                            if 0 <= px < img.width and 0 <= py < img.height:
                                img.putpixel((px, py), color)


def draw_trifoil(draw: ImageDraw.ImageDraw, cx: float, cy: float, r: float, bg: tuple, fg: tuple) -> None:
    draw.ellipse((cx - r, cy - r, cx + r, cy + r), fill=bg)
    for k in range(3):
        a = radians(-90 + k * 120)
        tip = (cx + cos(a) * (r * 0.20), cy + sin(a) * (r * 0.20))
        base = (cx + cos(a) * (r * 0.78), cy + sin(a) * (r * 0.78))
        half = r * 0.36
        px, py = -sin(a), cos(a)
        draw.polygon(
            [tip, (base[0] + px * half, base[1] + py * half), (base[0] - px * half, base[1] - py * half)],
            fill=fg,
        )


def add_wood_grain(img: Image.Image, rng: Random, delta: int = 10) -> None:
    px = img.load()
    for y in range(img.height):
        shift = rng.randint(-delta, delta)
        for x in range(img.width):
            r, g, b, a = px[x, y]
            jitter = shift + rng.randint(-4, 4)
            px[x, y] = (
                max(0, min(255, r + jitter)),
                max(0, min(255, g + jitter)),
                max(0, min(255, b + jitter)),
                a,
            )


def add_weathering(img: Image.Image, rng: Random, rust_color: tuple, grime_color: tuple, bolts: list[tuple[int, int]]) -> None:
    px = img.load()
    w, h = img.size
    # Subtle rain streaks running downward from top edge and bolts
    for _ in range(18):
        sx = rng.randrange(3, w - 3)
        sy = rng.randrange(0, h // 3)
        length = rng.randrange(8, h // 2)
        for dy in range(length):
            y = sy + dy
            if y >= h:
                break
            r, g, b, a = px[sx, y]
            px[sx, y] = (int(r * 0.84), int(g * 0.85), int(b * 0.86), a)
    # Rust chips along perimeter
    for _ in range(32):
        if rng.random() < 0.5:
            x = rng.randrange(0, w)
            y = rng.choice([rng.randrange(0, 4), rng.randrange(h - 4, h)])
        else:
            x = rng.choice([rng.randrange(0, 4), rng.randrange(w - 4, w)])
            y = rng.randrange(0, h)
        px[x, y] = rust_color
    # Paint flecks / damp grime
    for _ in range(45):
        x = rng.randrange(4, w - 4)
        y = rng.randrange(4, h - 4)
        r, g, b, a = px[x, y]
        px[x, y] = (
            (r * 3 + grime_color[0]) // 4,
            (g * 3 + grime_color[1]) // 4,
            (b * 3 + grime_color[2]) // 4,
            a,
        )
    # Rusted bolt heads + small rust drip beneath each bolt
    for bx, by in bolts:
        for dy in range(-1, 2):
            for dx in range(-1, 2):
                if 0 <= bx + dx < w and 0 <= by + dy < h:
                    px[bx + dx, by + dy] = (54, 52, 48, 255) if abs(dx) + abs(dy) <= 1 else rust_color
        for dy in range(2, 7):
            if by + dy < h:
                r, g, b, a = px[bx, by + dy]
                px[bx, by + dy] = ((r * 2 + rust_color[0]) // 3, (g * 2 + rust_color[1]) // 3, (b * 2 + rust_color[2]) // 3, a)


def make_forest_closed() -> None:
    """128x64: FOREST CLOSED / ACID FALLOUT (weathered Civil Defense hazard board)."""
    w, h = 128, 64
    yellow = (228, 180, 44, 255)
    cream = (222, 208, 174, 255)
    black = (22, 20, 18, 255)
    red = (168, 42, 34, 255)
    rust = (114, 62, 30, 255)

    img = Image.new("RGBA", (w, h), yellow)
    rng = Random(198701)
    add_wood_grain(img, rng, 7)
    draw = ImageDraw.Draw(img)

    # Diagonal hazard stripes top & bottom
    for y in list(range(0, 7)) + list(range(h - 7, h)):
        for x in range(w):
            if ((x + y) // 7) % 2 == 0:
                img.putpixel((x, y), black)
    draw.rectangle((0, 7, w - 1, 8), fill=black)
    draw.rectangle((0, h - 9, w - 1, h - 8), fill=black)
    draw.rectangle((0, 0, 2, h - 1), fill=black)
    draw.rectangle((w - 3, 0, w - 1, h - 1), fill=black)

    # Pale inset band for secondary warning
    draw.rectangle((4, 27, w - 5, 43), fill=cream)
    draw.rectangle((4, 26, w - 5, 26), fill=black)
    draw.rectangle((4, 44, w - 5, 44), fill=black)

    # Small Civil Defense trifoil emblem on the left of the alert band
    draw_trifoil(draw, 14.5, 35.0, 6.5, black, yellow)

    draw_text(img, "FOREST CLOSED", 11, black, scale_x=1, scale_y=2, spacing=2, bold=True)
    draw_text(img, "ACID FALLOUT", 30, red, left=26, scale_x=1, scale_y=1, spacing=2, bold=True)
    draw_text(img, "NO ENTRY - OCT 87", 47, black, scale_x=1, scale_y=1, spacing=1, bold=False)

    add_weathering(img, rng, rust, (96, 82, 54, 255), [(7, 12), (w - 8, 12), (7, h - 13), (w - 8, h - 13)])
    img.save(OUT_DIR / "story_maple_hollow_closed.png")


def make_chapel_shelter() -> None:
    """128x64: PROCEED TO CHAPEL SHELTER (weathered directional refuge board)."""
    w, h = 128, 64
    cream = (218, 206, 174, 255)
    forest = (38, 66, 52, 255)
    yellow = (232, 188, 46, 255)
    black = (24, 24, 22, 255)
    rust = (112, 66, 34, 255)

    img = Image.new("RGBA", (w, h), cream)
    rng = Random(198702)
    add_wood_grain(img, rng, 8)
    draw = ImageDraw.Draw(img)

    # Dark Forestry border & header strip
    draw.rectangle((0, 0, w - 1, h - 1), outline=forest, width=3)
    draw.rectangle((3, 3, w - 4, 17), fill=forest)
    draw.rectangle((3, 18, w - 4, 19), fill=yellow)

    draw_trifoil(draw, 12.5, 10.0, 5.2, yellow, black)
    draw_text(img, "PROCEED TO", 7, yellow, left=25, scale_x=1, scale_y=1, spacing=2, bold=True)
    draw_text(img, "CHAPEL SHELTER", 23, black, scale_x=1, scale_y=2, spacing=1, bold=True)

    # Bottom directional bar with crisp arrow
    draw.rectangle((6, 44, w - 7, 57), fill=forest)
    draw_text(img, "COVERED REFUGE", 47, cream, left=11, scale_x=1, scale_y=1, spacing=1, bold=False)
    # Bold yellow arrow pointing right
    draw.rectangle((99, 49, 111, 52), fill=yellow)
    draw.polygon([(110, 46), (118, 50), (110, 55)], fill=yellow)

    add_weathering(img, rng, rust, (118, 108, 84, 255), [(7, 25), (w - 8, 25), (7, 39), (w - 8, 39)])
    img.save(OUT_DIR / "story_maple_hollow_chapel.png")


def make_ranger_checkpoint() -> None:
    """128x64: RANGER CHECKPOINT / STAY ON COVERED PATH (Forestry stencil sign)."""
    w, h = 128, 64
    olive = (44, 64, 52, 255)
    dark = (22, 28, 24, 255)
    yellow = (232, 186, 48, 255)
    cream = (226, 214, 182, 255)
    rust = (116, 66, 32, 255)

    img = Image.new("RGBA", (w, h), olive)
    rng = Random(198703)
    add_wood_grain(img, rng, 7)
    draw = ImageDraw.Draw(img)

    # Stencil frame & top yellow alert bar
    draw.rectangle((0, 0, w - 1, h - 1), outline=dark, width=3)
    draw.rectangle((3, 3, w - 4, 18), fill=yellow)
    draw.rectangle((3, 19, w - 4, 20), fill=dark)

    draw_text(img, "RANGER CHECKPOINT", 7, dark, scale_x=1, scale_y=1, spacing=1, bold=False)
    draw_text(img, "STAY ON", 25, cream, scale_x=1, scale_y=2, spacing=2, bold=True)
    draw_text(img, "COVERED PATH", 44, yellow, scale_x=1, scale_y=2, spacing=2, bold=True)

    add_weathering(img, rng, rust, (28, 36, 30, 255), [(7, 26), (w - 8, 26), (7, h - 8), (w - 8, h - 8)])
    img.save(OUT_DIR / "story_maple_hollow_checkpoint.png")


def make_map_and_flyer() -> None:
    """64x64 atlas: top half (y=0..31) topo map, bottom half (y=32..63) Civil Defense flyer."""
    w, h = 64, 64
    rng = Random(198704)
    paper = (214, 202, 174, 255)
    paper_flyer = (224, 216, 192, 255)
    contour = (126, 146, 110, 255)
    creek = (78, 128, 152, 255)
    trail = (146, 112, 82, 255)
    red = (186, 48, 40, 255)
    ink = (34, 32, 30, 255)
    yellow = (226, 182, 46, 255)

    img = Image.new("RGBA", (w, h), paper)
    draw = ImageDraw.Draw(img)

    # --- Top half (0..31): Maple Hollow Topo Map ---
    draw.rectangle((1, 1, 62, 30), outline=ink, width=1)
    # Contour ovals
    draw.ellipse((18, 4, 58, 27), outline=contour, width=1)
    draw.ellipse((24, 8, 52, 23), outline=contour, width=1)
    draw.ellipse((32, 11, 46, 19), outline=contour, width=1)
    # Mill Creek blue river on west side
    draw.line([(10, 2), (12, 10), (9, 20), (11, 29)], fill=creek, width=2)
    # Gravel logging road & trails
    draw.line([(3, 24), (24, 24), (44, 19), (60, 17)], fill=trail, width=1)
    draw.line([(24, 24), (24, 10), (42, 9)], fill=trail, width=1)
    draw.line([(34, 21), (42, 9)], fill=trail, width=1)
    # Red Ranger marker circle around Wayside Chapel & X on roadblocks
    draw.ellipse((37, 5, 47, 14), outline=red, width=1)
    draw.line([(4, 22), (8, 26)], fill=red, width=1)
    draw.line([(8, 22), (4, 26)], fill=red, width=1)
    draw.line([(55, 15), (59, 19)], fill=red, width=1)
    draw.line([(59, 15), (55, 19)], fill=red, width=1)
    # Fold creases
    draw.line([(32, 1), (32, 30)], fill=(184, 172, 146, 255), width=1)

    # --- Bottom half (32..63): Emergency Evacuation Flyer ---
    draw.rectangle((0, 32, 63, 63), fill=paper_flyer)
    draw.rectangle((2, 34, 61, 41), fill=red)
    draw_text(img, "ALERT", 34, (240, 232, 210, 255), left=17, scale_x=1, scale_y=1, spacing=1)
    draw_trifoil(draw, 11.0, 52.0, 6.5, ink, yellow)
    # Printed text blocks
    for ly in (45, 49, 53, 57):
        end_x = 58 if ly != 57 else 46
        draw.rectangle((22, ly, end_x, ly + 1), fill=ink)
    # Subtle paper grime
    px = img.load()
    for _ in range(40):
        x, y = rng.randrange(0, w), rng.randrange(0, h)
        r, g, b, a = px[x, y]
        px[x, y] = (int(r * 0.90), int(g * 0.89), int(b * 0.86), a)

    img.save(OUT_DIR / "story_maple_hollow_map_flyer.png")


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    make_forest_closed()
    make_chapel_shelter()
    make_ranger_checkpoint()
    make_map_and_flyer()
    print("Generated 4 Maple Hollow story textures in", OUT_DIR)


if __name__ == "__main__":
    main()
