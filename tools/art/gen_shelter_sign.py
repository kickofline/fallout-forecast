"""Paint the Civil Defense "FALLOUT SHELTER" sign as a 64x64 nearest texture.

Original pixel art in the style of the 1960s-80s US marker: a yellow enamel
plate, black border, black disc with three yellow triangles pointing at the
centre, and FALLOUT / SHELTER in a hand-set 5x7 block font. Light wear (rust
speckle, chipped corners) keeps it 1987. Writes
assets/textures/fallout_shelter_sign.png (needs Pillow).
"""

from math import cos, radians, sin
from pathlib import Path
from random import Random

from PIL import Image, ImageDraw

OUT = Path(__file__).resolve().parents[2] / "assets" / "textures" / "fallout_shelter_sign.png"
SIZE = 64
YELLOW = (238, 196, 38, 255)
YELLOW_DIM = (206, 162, 30, 255)
BLACK = (20, 18, 16, 255)
RUST = (122, 70, 32, 255)
STEEL = (88, 86, 80, 255)

# 5x7 block capitals, only the letters the sign needs.
FONT = {
    "F": ["11111", "10000", "10000", "11110", "10000", "10000", "10000"],
    "A": ["01110", "10001", "10001", "11111", "10001", "10001", "10001"],
    "L": ["10000", "10000", "10000", "10000", "10000", "10000", "11111"],
    "O": ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
    "U": ["10001", "10001", "10001", "10001", "10001", "10001", "01110"],
    "T": ["11111", "00100", "00100", "00100", "00100", "00100", "00100"],
    "S": ["01111", "10000", "10000", "01110", "00001", "00001", "11110"],
    "H": ["10001", "10001", "10001", "11111", "10001", "10001", "10001"],
    "E": ["11111", "10000", "10000", "11110", "10000", "10000", "11111"],
    "R": ["11110", "10001", "10001", "11110", "10100", "10010", "10001"],
}


def text(img, word, top):
    width = len(word) * 6 - 1
    left = (SIZE - width) // 2
    for i, ch in enumerate(word):
        for y, row in enumerate(FONT[ch]):
            for x, bit in enumerate(row):
                if bit == "1":
                    img.putpixel((left + i * 6 + x, top + y), BLACK)


def main():
    img = Image.new("RGBA", (SIZE, SIZE), YELLOW)
    draw = ImageDraw.Draw(img)
    # Black border band, then a thin yellow keyline inside it.
    draw.rectangle((0, 0, SIZE - 1, SIZE - 1), outline=BLACK, width=3)
    # Shelter symbol: black disc, three yellow triangles pointing inward.
    cx, cy, r = 31.5, 20.5, 15.0
    draw.ellipse((cx - r, cy - r, cx + r, cy + r), fill=BLACK)
    for k in range(3):
        a = radians(-90 + k * 120)
        tip = (cx + cos(a) * 3.2, cy + sin(a) * 3.2)
        base_mid = (cx + cos(a) * 11.4, cy + sin(a) * 11.4)
        half = 5.4
        px, py = -sin(a), cos(a)
        draw.polygon([tip, (base_mid[0] + px * half, base_mid[1] + py * half),
                      (base_mid[0] - px * half, base_mid[1] - py * half)], fill=YELLOW)
    text(img, "FALLOUT", 39)
    text(img, "SHELTER", 49)
    # Wear: dim enamel blotches, rust speckle, two bolt holes.
    rng = Random(1987)
    for _ in range(40):
        x, y = rng.randrange(3, SIZE - 3), rng.randrange(3, SIZE - 3)
        if img.getpixel((x, y)) == YELLOW:
            img.putpixel((x, y), YELLOW_DIM)
    for _ in range(14):
        x, y = rng.randrange(1, SIZE - 1), rng.choice([rng.randrange(1, 6), rng.randrange(SIZE - 6, SIZE - 1)])
        img.putpixel((x, y), RUST)
    for corner in ((0, 0), (SIZE - 1, 0), (0, SIZE - 1), (SIZE - 1, SIZE - 1)):
        img.putpixel(corner, RUST)
    for bx in (6, SIZE - 7):
        draw.rectangle((bx - 1, 34, bx, 35), fill=STEEL)
    img.save(OUT)


if __name__ == "__main__":
    main()
