"""Downscale 256px renders to 64px pixel-art icons with a 1px dark outline."""
import glob
import os
import sys

from PIL import Image

src, dst, sheet_path = sys.argv[1], sys.argv[2], sys.argv[3]
OUTLINE = (23, 24, 36, 255)
os.makedirs(dst, exist_ok=True)
icons = []
for path in sorted(glob.glob(os.path.join(src, "*.png"))):
    im = Image.open(path).convert("RGBA")
    # Crop to content with a margin so every item fills the icon the same way.
    box = im.getchannel("A").point(lambda a: 255 if a > 24 else 0).getbbox()
    if box:
        w, h = box[2] - box[0], box[3] - box[1]
        side = int(max(w, h) * 1.12)
        cx, cy = (box[0] + box[2]) // 2, (box[1] + box[3]) // 2
        canvas = Image.new("RGBA", (side, side), (0, 0, 0, 0))
        canvas.paste(im.crop((cx - side // 2, cy - side // 2, cx - side // 2 + side, cy - side // 2 + side)), (0, 0))
        im = canvas
    # 62px body leaves room for the outline ring inside 64.
    small = im.resize((62, 62), Image.BOX)
    px = small.load()
    for y in range(62):
        for x in range(62):
            r, g, b, a = px[x, y]
            px[x, y] = (r, g, b, 255) if a >= 110 else (23, 24, 36, 0)
    out = Image.new("RGBA", (64, 64), (23, 24, 36, 0))
    out.paste(small, (1, 1))
    o = out.load()
    solid = [[o[x, y][3] == 255 for x in range(64)] for y in range(64)]
    for y in range(64):
        for x in range(64):
            if solid[y][x]:
                continue
            if any(0 <= x + dx < 64 and 0 <= y + dy < 64 and solid[y + dy][x + dx]
                   for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                o[x, y] = OUTLINE
    name = os.path.basename(path)
    out.save(os.path.join(dst, name))
    icons.append(out)

sheet = Image.new("RGBA", (8 * 128, 3 * 128), (40, 40, 48, 255))
for i, icon in enumerate(icons):
    sheet.alpha_composite(icon.resize((128, 128), Image.NEAREST), ((i % 8) * 128, (i // 8) * 128))
sheet.save(sheet_path)
print(len(icons), "icons")
