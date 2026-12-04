"""Generate fx/fx_atlas.png: the combat VFX sprite sheet.

8 x 8 cells of 32 x 32 px, hand-tuned procedural pixel art: posterised
colour steps and hard alpha edges so it stays crisp under nearest filtering
and the 240-line VHS post. Cell indices are mirrored in fx/combat_fx.gd.

    0-7   fireball flipbook (hot core -> broken red -> soot)
    8-15  smoke puff flipbook (top-lit, erodes over time), greyscale
    16-19 muzzle flash, front-on stars
    20-23 muzzle flash, side flames (base at the bottom, tip at the top)
    24 soft spark  25 tracer streak  26 glint  27 hard dot
    28 shock ring  29 bullet hole    30 droplet 31 splash crown (static)
    32-35 acid splats (greyscale, tinted in the shader)
    36-37 scorch marks  38-39 dust clumps
    40-43 ichor spray flipbook  44-47 water splash flipbook
    48-51 electric arcs  52-55 steam wisps

Run: python fx/gen_fx_atlas.py   (needs numpy + Pillow)
"""

from pathlib import Path

import numpy as np
from PIL import Image

CELL = 32
GRID = 8
rng = np.random.default_rng(1987)


def value_noise(size: int, scale: int, seed: int) -> np.ndarray:
    r = np.random.default_rng(seed)
    g = r.random((scale + 2, scale + 2))
    xs = np.linspace(0, scale, size, endpoint=False)
    x0 = xs.astype(int)
    f = xs - x0
    f = f * f * (3 - 2 * f)
    a = g[np.ix_(x0, x0)]
    b = g[np.ix_(x0, x0 + 1)]
    c = g[np.ix_(x0 + 1, x0)]
    d = g[np.ix_(x0 + 1, x0 + 1)]
    fy = f[:, None]
    fx = f[None, :]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy


def fbm(seed: int, octaves=(3, 6, 12), weights=(0.55, 0.3, 0.15)) -> np.ndarray:
    out = np.zeros((CELL, CELL))
    for i, (o, w) in enumerate(zip(octaves, weights)):
        out += value_noise(CELL, o, seed * 31 + i) * w
    return out


yy, xx = np.mgrid[0:CELL, 0:CELL]
U = (xx + 0.5) / CELL * 2 - 1  # -1..1, x right
V = (yy + 0.5) / CELL * 2 - 1  # -1..1, y down
R = np.sqrt(U * U + V * V)
TH = np.arctan2(V, U)


def post(v: np.ndarray, steps: int) -> np.ndarray:
    return np.floor(np.clip(v, 0, 0.999) * steps) / (steps - 1)


def rgba(rgb: np.ndarray, a: np.ndarray) -> np.ndarray:
    out = np.zeros((CELL, CELL, 4))
    out[..., :3] = rgb
    out[..., 3] = a
    return out


def ramp(t: np.ndarray, stops) -> np.ndarray:
    out = np.zeros((CELL, CELL, 3))
    for threshold, colour in stops:
        out[t >= threshold] = np.array(colour) / 255.0
    return out


def fireball(k: int) -> np.ndarray:
    p = k / 7.0
    n = fbm(11 + k // 2) * 0.7 + fbm(40 + k) * 0.3
    radius = 0.62 + 0.3 * p
    d = R / radius + (n - 0.5) * (0.55 + 0.5 * p)
    heat = (1 - d) * (1.25 - p * 1.05) + (n - 0.5) * 0.5
    inside = d < 1.0
    # Late frames break apart into holes.
    inside &= n > p * 0.5 - 0.05
    colour = ramp(heat, [(-9, (70, 40, 38)), (0.06, (150, 44, 26)), (0.2, (232, 92, 30)),
                         (0.38, (255, 168, 54)), (0.56, (255, 224, 120)), (0.74, (255, 252, 226))])
    alpha = np.where(inside, np.where(heat < 0.06, 0.55, 1.0), 0.0)
    return rgba(colour, alpha)


def smoke(k: int) -> np.ndarray:
    p = k / 7.0
    n = fbm(70 + k // 3) * 0.75 + fbm(90 + k) * 0.25
    radius = 0.62 + 0.3 * p
    lumps = 0.12 * np.sin(TH * 5 + k * 0.4) + 0.08 * np.sin(TH * 9 - k)
    d = R / radius + (n - 0.5) * 0.7 + lumps * (1 - R)
    cover = np.clip((1 - d) * 2.2, 0, 1) * (1.0 - p * 0.55)
    cover = np.where(n < p * 0.55, cover * 0.35, cover)
    light = 0.58 + 0.42 * np.clip(-V * 0.8 - U * 0.25 + (n - 0.5) * 0.6 + 0.2, 0, 1)
    shade = post(light, 4) * 0.55 + 0.45
    alpha = post(cover, 5)
    return rgba(np.repeat(shade[..., None], 3, axis=2), alpha)


def star(k: int) -> np.ndarray:
    spikes = [4, 5, 6, 7][k]
    off = rng.random() * 6
    jag = 0.22 + 0.25 * np.abs(np.sin(TH * spikes / 2 + off)) ** 3
    jag += 0.12 * value_noise(CELL, 8, 300 + k)[yy, xx]
    d = R / (0.3 + jag * 1.2)
    heat = 1 - d
    colour = ramp(heat, [(-9, (255, 120, 40)), (0.25, (255, 190, 80)), (0.5, (255, 240, 170)), (0.72, (255, 255, 250))])
    return rgba(colour, np.where(d < 1, 1.0, 0.0))


def side_flame(k: int) -> np.ndarray:
    # V: -1 top (tip) .. 1 bottom (base at the muzzle).
    along = (1 - V) / 2  # 0 at base .. 1 at the tip
    n = value_noise(CELL, 6, 400 + k)
    width = (0.7 - along * 0.62) * (0.8 + 0.4 * n) + 0.05 * np.sin(along * 18 + k * 2)
    d = np.abs(U) / np.maximum(width, 0.02)
    inside = (d < 1) & (along < 0.92 - 0.12 * n)
    heat = (1 - d) * (1.1 - along * 0.8)
    colour = ramp(heat, [(-9, (255, 110, 40)), (0.25, (255, 186, 76)), (0.5, (255, 238, 160)), (0.7, (255, 255, 248))])
    return rgba(colour, np.where(inside, 1.0, 0.0))


def soft_dot() -> np.ndarray:
    a = post(np.clip(1 - R, 0, 1) ** 1.6 * 1.2, 5)
    c = ramp(1 - R, [(-9, (255, 220, 160)), (0.55, (255, 255, 240))])
    return rgba(c, a)


def streak() -> np.ndarray:
    head = (1 - (V + 1) / 2)  # 1 at the top (head) .. 0 at the tail
    across = np.clip(1 - np.abs(U) * 1.25, 0, 1)
    core = np.abs(U) < 0.3
    a = np.clip(across * 1.6, 0, 1) * (0.15 + 0.85 * head ** 1.4)
    c = np.where(core[..., None], np.ones(3), np.array([1.0, 0.86, 0.6]))
    return rgba(c, post(a, 6))


def glint() -> np.ndarray:
    arm = np.minimum(np.abs(U), np.abs(V))
    line = np.clip(1 - arm * 9, 0, 1) * np.clip(1 - R, 0, 1)
    core = np.clip(1 - R * 3.5, 0, 1)
    a = post(np.clip(line * 1.6 + core, 0, 1), 4)
    return rgba(np.ones((CELL, CELL, 3)), a)


def hard_dot() -> np.ndarray:
    return rgba(np.ones((CELL, CELL, 3)), np.where(R < 0.7, 1.0, 0.0))


def ring() -> np.ndarray:
    n = value_noise(CELL, 10, 501)
    band = np.abs(R - 0.8) < 0.1 + 0.05 * n
    inner = np.clip((R - 0.45) / 0.35, 0, 1) * 0.35 * (R < 0.8)
    a = np.where(band, 1.0, post(inner, 3))
    return rgba(np.ones((CELL, CELL, 3)), a)


def bullet_hole() -> np.ndarray:
    n = value_noise(CELL, 7, 502)
    d = R / (0.42 + 0.22 * n)
    cracks = (np.abs(np.sin(TH * 3 + n * 4)) < 0.12) & (R < 0.9)
    shade = np.where(d < 0.5, 0.05, np.where(d < 1, 0.3, 0.45))
    a = np.where(d < 1, 1.0, np.where(cracks, 0.7, 0.0))
    return rgba(np.repeat(shade[..., None], 3, 2), a)


def droplet() -> np.ndarray:
    d = np.sqrt(U * U * 4 + np.where(V < 0, V * V * 0.6, V * V * 1.6))
    a = np.where(d < 0.75, 1.0, 0.0)
    shade = np.where((U < -0.05) & (V > -0.2) & (V < 0.2), 1.0, 0.8)
    return rgba(np.repeat(shade[..., None], 3, 2), a)


def crown(p: float, seed: int) -> np.ndarray:
    n = value_noise(CELL, 10, seed)
    base_y = 0.88
    y_up = np.clip(base_y - V, 0.0, 2.0)
    arc = np.sin(np.pi * min(p * 1.05 + 0.15, 0.96))
    # Flared liquid splash cup with jagged asymmetric upward spikes.
    flare = (0.24 + 0.44 * p) + y_up * (0.28 + 0.16 * p)
    spikes = (0.34 + 0.62 * np.abs(np.sin(U * 8.2 + n * 4.0)) ** 1.25
              + 0.18 * np.sin(U * 14.5 + seed * 0.7)) * (0.45 + 0.72 * arc)
    in_cup = (V <= base_y) & (y_up < spikes) & (np.abs(U) < flare)
    # Hollow the upper center slightly on later frames so it breaks into a true crown.
    hollow_w = np.maximum(0.0, flare - (0.32 - 0.12 * p) - 0.12 * n)
    hollow = (y_up > 0.22 + 0.14 * (1.0 - p)) & (np.abs(U) < hollow_w)
    wall = in_cup & (~hollow)
    pool = (np.abs(V - base_y) < 0.09) & (np.abs(U) < (0.38 + 0.50 * p))
    # Arcing satellite droplets flicked off the jagged crown tips.
    r2 = np.random.default_rng(seed + 17)
    drops = np.zeros_like(wall)
    for _ in range(9):
        vx = (r2.random() * 2.0 - 1.0) * 0.92
        vy = 0.55 + r2.random() * 0.85
        cx = vx * (0.22 + 0.82 * p)
        cy = base_y - (vy * (0.25 + 0.95 * p) - 0.42 * p * p)
        rad = (0.075 + r2.random() * 0.05) * (1.0 - 0.35 * p)
        drops |= (U - cx) ** 2 + (V - cy) ** 2 < rad * rad
    fade = 1.0 - max(p - 0.68, 0.0) * 1.85
    a = np.where(wall | pool | drops, fade, 0.0)
    # Darker dense base -> bright luminous tips and flying droplets.
    shade = np.where(drops, 1.0, np.where(y_up > spikes * 0.55, 1.0, np.where(y_up > 0.20, 0.82, 0.62)))
    return rgba(np.repeat(shade[..., None], 3, 2), a)


def splat(seed: int) -> np.ndarray:
    n = fbm(seed) * 0.8 + value_noise(CELL, 12, seed + 5) * 0.2
    d = R / 0.62 + (n - 0.5) * 1.3
    lobes = 0.18 * np.sin(TH * (5 + seed % 3) + seed)
    body = d - lobes < 0.8
    r2 = np.random.default_rng(seed)
    sats = np.zeros_like(body)
    for _ in range(7):
        ang = r2.random() * np.pi * 2
        dist = 0.65 + r2.random() * 0.3
        rad = 0.05 + r2.random() * 0.07
        sats |= (U - np.cos(ang) * dist) ** 2 + (V - np.sin(ang) * dist) ** 2 < rad * rad
    shade = 0.55 + 0.25 * post(n, 3) + np.where((d < 0.35) & (n > 0.55), 0.2, 0)
    a = (body | sats).astype(float)
    return rgba(np.repeat(shade[..., None], 3, 2), a)


def scorch(seed: int) -> np.ndarray:
    n = fbm(seed)
    d = R + (n - 0.5) * 0.5
    a = post(np.clip((1 - d) * 1.6, 0, 1), 4)
    shade = np.where(d < 0.45, 0.05, 0.18) + 0.08 * post(n, 3)
    return rgba(np.repeat(shade[..., None], 3, 2), a)


def dust(seed: int) -> np.ndarray:
    n = fbm(seed)
    grain = value_noise(CELL, 16, seed + 3)
    d = R / 0.75 + (n - 0.5) * 0.8
    a = post(np.clip((1 - d) * 1.8, 0, 1), 4) * (grain > 0.25)
    shade = 0.7 + 0.3 * post(grain, 3)
    return rgba(np.repeat(shade[..., None], 3, 2), a)


def spray(k: int) -> np.ndarray:
    p = k / 3.0
    a = np.zeros((CELL, CELL))
    r2 = np.random.default_rng(600)
    for i in range(16):
        ang = r2.random() * np.pi * 2
        speed = 0.3 + r2.random() * 0.6
        rad = (0.16 - 0.03 * k) * (0.6 + r2.random() * 0.8)
        cx = np.cos(ang) * speed * (0.2 + p * 0.9)
        cy = np.sin(ang) * speed * (0.2 + p * 0.9) + p * p * 0.25
        a = np.maximum(a, ((U - cx) ** 2 + (V - cy) ** 2 < rad * rad).astype(float))
    core = np.clip(0.4 - p * 0.35, 0, 1)
    a = np.maximum(a, (R < core).astype(float))
    shade = np.where(V < -0.1, 1.0, 0.75)
    return rgba(np.repeat(shade[..., None], 3, 2), a)


def arc(seed: int) -> np.ndarray:
    r2 = np.random.default_rng(seed)
    a = np.zeros((CELL, CELL))
    x = CELL // 2
    for y in range(2, CELL - 2):
        x = int(np.clip(x + r2.integers(-2, 3), 4, CELL - 5))
        a[y, x] = 1.0
        a[y, x + 1] = 0.6
        if r2.random() < 0.12:
            bx = x
            for yy2 in range(y, min(CELL - 2, y + 6)):
                bx = int(np.clip(bx + r2.choice([-1, 1]) * 1, 1, CELL - 2))
                a[yy2, bx] = 0.7
    c = np.ones((CELL, CELL, 3))
    return rgba(c, a)


def steam(seed: int) -> np.ndarray:
    n = fbm(seed)
    sway = 0.25 * np.sin((V + 1) * 3 + seed)
    width = 0.25 + 0.35 * (1 - (V + 1) / 2)
    d = np.abs(U - sway * (1 - V) / 2) / width + (n - 0.5) * 0.9
    a = post(np.clip((1 - d) * 1.4, 0, 1) * np.clip((V + 1) * 0.9, 0, 1), 4) * 0.8
    return rgba(np.ones((CELL, CELL, 3)) * 0.92, a)


def build() -> Image.Image:
    cells = [fireball(k) for k in range(8)]
    cells += [smoke(k) for k in range(8)]
    cells += [star(k) for k in range(4)]
    cells += [side_flame(k) for k in range(4)]
    cells += [soft_dot(), streak(), glint(), hard_dot(), ring(), bullet_hole(), droplet(), crown(0.5, 700)]
    cells += [splat(800 + i) for i in range(4)]
    cells += [scorch(900), scorch(901), dust(950), dust(951)]
    cells += [spray(k) for k in range(4)]
    cells += [crown(k / 3.0, 1000) for k in range(4)]
    cells += [arc(1100 + i) for i in range(4)]
    cells += [steam(1200 + i) for i in range(4)]
    sheet = np.zeros((CELL * GRID, CELL * GRID, 4))
    for i, cell in enumerate(cells):
        y, x = divmod(i, GRID)
        sheet[y * CELL:(y + 1) * CELL, x * CELL:(x + 1) * CELL] = cell
    data = (np.clip(sheet, 0, 1) * 255 + 0.5).astype(np.uint8)
    return Image.fromarray(data, "RGBA")


if __name__ == "__main__":
    out = Path(__file__).with_name("fx_atlas.png")
    build().save(out)
    print("wrote", out)
