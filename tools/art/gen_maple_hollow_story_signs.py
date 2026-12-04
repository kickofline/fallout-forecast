"""Generate the nearest-filtered 1987 sign and paper atlas for Maple Hollow's
environmental storytelling (props/story/maple_hollow_story.gd).

Output (needs Pillow): assets/textures/story_maple_hollow_signs.png (256x256)

  y   0- 63  FOREST CLOSED board        | PROCEED TO CHAPEL SHELTER board
  y  64-127  RANGER CHECKPOINT board    | CHURCH HALL EVACUATION POINT board
  y 128-191  HAYRIDE TO CANDLE WALK     | hand-painted NO RADIO note
  y 192-255  topo map + flyer | roster | candle walk poster | curfew notice

Keep the regions in sync with REGIONS in maple_hollow_story.gd.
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
    "G": ["01110", "10001", "10000", "10111", "10001", "10001", "01111"],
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
    "/": ["00001", "00010", "00010", "00100", "01000", "01000", "10000"],
    ":": ["00000", "01100", "01100", "00000", "01100", "01100", "00000"],
    "'": ["00100", "00100", "01000", "00000", "00000", "00000", "00000"],
}


def draw_text(img: Image.Image, word: str, top: int, color: tuple, left: int | None = None,
              scale_x: int = 1, scale_y: int = 1, spacing: int = 1, bold: bool = False,
              jitter: Random | None = None) -> None:
    char_w = 5 * scale_x + (1 if bold else 0)
    total_w = len(word) * (char_w + spacing) - spacing
    x0 = (img.width - total_w) // 2 if left is None else left
    for i, ch in enumerate(word):
        glyph = FONT_5X7.get(ch, FONT_5X7[" "])
        gx = x0 + i * (char_w + spacing)
        dy = jitter.randint(-1, 1) if jitter else 0
        for ry, row in enumerate(glyph):
            for rx, bit in enumerate(row):
                if bit == "1":
                    for sy in range(scale_y):
                        for sx in range(scale_x + (1 if bold else 0)):
                            px = gx + rx * scale_x + sx
                            py = top + dy + ry * scale_y + sy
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


def make_forest_closed() -> Image.Image:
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
    return img


def make_chapel_shelter() -> Image.Image:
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
    return img


def make_ranger_checkpoint() -> Image.Image:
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
    return img


def make_map_and_flyer() -> Image.Image:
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

    return img




def make_evacuation_point() -> Image.Image:
    """128x64: CIVIL DEFENSE / CHURCH HALL / EVACUATION POINT enamel plate."""
    w, h = 128, 64
    enamel = (226, 222, 206, 255)
    blue = (34, 62, 118, 255)
    yellow = (232, 188, 46, 255)
    black = (24, 24, 26, 255)
    rust = (118, 70, 38, 255)

    img = Image.new("RGBA", (w, h), enamel)
    rng = Random(198705)
    draw = ImageDraw.Draw(img)
    draw.rectangle((0, 0, w - 1, h - 1), outline=blue, width=3)
    draw.rectangle((3, 3, w - 4, 16), fill=blue)
    draw_trifoil(draw, 12.5, 9.5, 5.0, yellow, black)
    draw_text(img, "CIVIL DEFENSE", 6, enamel, left=24, spacing=1)
    draw_text(img, "CHURCH HALL", 21, black, scale_y=2, spacing=2, bold=True)
    draw.rectangle((6, 39, w - 7, 40), fill=blue)
    draw_text(img, "EVACUATION POINT", 45, blue, spacing=1, bold=False)
    add_weathering(img, rng, rust, (120, 112, 92, 255), [(7, 22), (w - 8, 22), (7, h - 9), (w - 8, h - 9)])
    return img


def make_hayride() -> Image.Image:
    """128x64: hand-lettered orange HAYRIDE TO CANDLE WALK plank."""
    w, h = 128, 64
    orange = (214, 112, 34, 255)
    black = (26, 20, 16, 255)
    cream = (236, 220, 180, 255)
    green = (60, 96, 44, 255)

    img = Image.new("RGBA", (w, h), orange)
    rng = Random(198706)
    add_wood_grain(img, rng, 9)
    draw = ImageDraw.Draw(img)
    # Plank seams
    for y in (21, 42):
        draw.line([(0, y), (w - 1, y)], fill=(150, 76, 26, 255))
    draw.rectangle((0, 0, w - 1, h - 1), outline=black, width=2)
    draw_text(img, "HAYRIDE", 4, black, scale_x=2, scale_y=2, spacing=2, bold=True, jitter=rng)
    draw_text(img, "TO CANDLE WALK", 26, cream, spacing=1, bold=True, jitter=rng)
    draw_text(img, "TONIGHT 7 PM", 46, black, spacing=1, bold=False, jitter=rng)
    # Little painted pumpkins in the bottom corners
    for cx in (9, w - 10):
        draw.ellipse((cx - 5, 47, cx + 5, 58), fill=(240, 150, 40, 255), outline=black)
        draw.line([(cx, 47), (cx + 1, 44)], fill=green, width=2)
        draw.point([(cx - 2, 51), (cx + 2, 51)], fill=black)
        draw.line([(cx - 2, 54), (cx + 2, 54)], fill=black)
    return img


def make_rangers_note() -> Image.Image:
    """128x64: spray-painted plywood: NO RADIO SINCE 9:40 / GO TO CHAPEL."""
    w, h = 128, 64
    ply = (176, 146, 104, 255)
    red = (170, 34, 30, 255)
    black = (30, 26, 24, 255)

    img = Image.new("RGBA", (w, h), ply)
    rng = Random(198707)
    add_wood_grain(img, rng, 12)
    draw = ImageDraw.Draw(img)
    # Knots and an edge-grain stripe
    for _ in range(3):
        kx, ky = rng.randrange(10, w - 10), rng.randrange(8, h - 8)
        draw.ellipse((kx - 3, ky - 2, kx + 3, ky + 2), outline=(128, 96, 62, 255))
    draw_text(img, "RANGERS", 4, red, scale_y=2, spacing=2, bold=True, jitter=rng)
    draw_text(img, "NO RADIO SINCE 9:40", 24, black, spacing=1, jitter=rng)
    draw_text(img, "GO TO CHAPEL", 38, red, scale_y=2, spacing=2, bold=True, jitter=rng)
    # Overspray drips under the red lines
    px = img.load()
    for _ in range(14):
        x = rng.randrange(14, w - 14)
        y0 = rng.choice([18, 53])
        for dy in range(rng.randrange(2, 7)):
            if y0 + dy < h:
                px[x, y0 + dy] = red
    return img


def make_roster() -> Image.Image:
    """64x64: clipboard evacuation roster, half the names never checked off."""
    w, h = 64, 64
    paper = (226, 220, 198, 255)
    ink = (36, 40, 70, 255)
    red = (176, 44, 36, 255)
    rule = (150, 178, 196, 255)
    rng = Random(198708)
    img = Image.new("RGBA", (w, h), paper)
    draw = ImageDraw.Draw(img)
    draw_text(img, "ROSTER", 2, ink, spacing=1, bold=True)
    draw_text(img, "10/31/87", 11, red, spacing=1)
    for i in range(8):
        y = 22 + i * 5
        draw.line([(2, y + 3), (61, y + 3)], fill=rule)
        # Scrawled "name"
        x = 12
        while x < 12 + rng.randrange(22, 40):
            draw.point((x, y + rng.randrange(0, 2)), fill=ink)
            x += rng.randrange(1, 3)
        if i < 4:
            draw.line([(4, y), (6, y + 2), (9, y - 1)], fill=ink)  # check
        elif i == 5:
            draw.line([(4, y - 1), (8, y + 2)], fill=red)
            draw.line([(8, y - 1), (4, y + 2)], fill=red)
    draw.line([(1, 0), (1, 63)], fill=(206, 120, 120, 255))
    return img


def make_candle_walk_poster() -> Image.Image:
    """64x64: orange church poster - CANDLE WALK OCT 31."""
    w, h = 64, 64
    orange = (226, 120, 40, 255)
    black = (24, 18, 16, 255)
    cream = (240, 226, 190, 255)
    img = Image.new("RGBA", (w, h), orange)
    draw = ImageDraw.Draw(img)
    draw.rectangle((0, 0, w - 1, h - 1), outline=black, width=1)
    # Pumpkin silhouette with candle-lit face
    draw.ellipse((20, 4, 44, 24), fill=black)
    draw.rectangle((31, 1, 33, 5), fill=(50, 80, 40, 255))
    draw.polygon([(25, 10), (29, 10), (27, 14)], fill=(250, 200, 80, 255))
    draw.polygon([(35, 10), (39, 10), (37, 14)], fill=(250, 200, 80, 255))
    draw.rectangle((26, 17, 38, 19), fill=(250, 200, 80, 255))
    draw_text(img, "CANDLE", 28, black, spacing=1, bold=True)
    draw_text(img, "WALK", 37, black, spacing=1, bold=True)
    draw.rectangle((2, 46, w - 3, 60), fill=black)
    draw_text(img, "OCT 31", 50, cream, spacing=1)
    return img


def make_curfew_notice() -> Image.Image:
    """64x64: stapled Civil Defense notice - STAY INDOORS AFTER DARK."""
    w, h = 64, 64
    paper = (232, 228, 214, 255)
    red = (178, 40, 34, 255)
    ink = (30, 30, 30, 255)
    rng = Random(198709)
    img = Image.new("RGBA", (w, h), paper)
    draw = ImageDraw.Draw(img)
    draw.rectangle((2, 2, w - 3, 13), fill=red)
    draw_text(img, "NOTICE", 4, paper, spacing=1, bold=True)
    draw_text(img, "STAY", 17, ink, spacing=1, bold=True)
    draw_text(img, "INDOORS", 26, ink, spacing=1, bold=True)
    draw_text(img, "AFTER DARK", 35, ink, spacing=1)
    for ly in (46, 50, 54):
        draw.rectangle((5, ly, 58 if ly != 54 else 40, ly), fill=(90, 90, 90, 255))
    # Rain-soaked bottom edge
    px = img.load()
    for y in range(h - 8, h):
        for x in range(w):
            if rng.random() < (y - (h - 8)) / 10.0:
                r, g, b, a = px[x, y]
                px[x, y] = (int(r * 0.82), int(g * 0.82), int(b * 0.80), a)
    return img


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    atlas = Image.new("RGBA", (256, 256), (0, 0, 0, 255))
    boards = [make_forest_closed(), make_chapel_shelter(), make_ranger_checkpoint(),
              make_evacuation_point(), make_hayride(), make_rangers_note()]
    for i, board in enumerate(boards):
        atlas.paste(board, ((i % 2) * 128, (i // 2) * 64))
    papers = [make_map_and_flyer(), make_roster(), make_candle_walk_poster(), make_curfew_notice()]
    for i, paper in enumerate(papers):
        atlas.paste(paper, (i * 64, 192))
    out = OUT_DIR / "story_maple_hollow_signs.png"
    atlas.convert("RGB").save(out)
    print("Wrote", out)


if __name__ == "__main__":
    main()
