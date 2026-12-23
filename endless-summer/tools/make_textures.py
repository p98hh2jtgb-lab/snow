"""Draws every texture of the mod from scratch. Needs numpy, scipy and pillow.

Terrain colour = base + (macro - 0.5) + (detail - 0.5), so the base holds the green
and macro/detail are grey. The engine wants one exact pixel size per map, hence the copies.
"""
from pathlib import Path
import math, random
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy.ndimage import gaussian_filter

MOD = Path(__file__).resolve().parent.parent / 'mod'
ART = MOD / 'art/endlessSummer'
TERRAIN, GRASS, TRACKS = ART / 'terrain', ART / 'grass', ART / 'tracks'
N = 1024
rng = np.random.default_rng(7)
random.seed(7)


def noise(sigma):
    """Tileable smooth noise, mean 0, std 1."""
    n = gaussian_filter(rng.standard_normal((N, N)), sigma, mode='wrap')
    return (n - n.mean()) / n.std()


def save_sizes(arr, name, kind, sizes):
    img = Image.fromarray(np.clip(arr + 0.5, 0, 255).astype(np.uint8), 'RGB')
    for size in sizes:
        mode = Image.LANCZOS if size < N else Image.NEAREST  # repeated texels keep the big files small
        img.resize((size, size), mode).save(TERRAIN / f'{name}_{size}.{kind}.png', optimize=True)


def base(name, main, patch, amount):
    main, patch = np.array(main, float), np.array(patch, float)
    mix = np.clip(0.5 + 0.5 * noise(60), 0, 1)[..., None] * amount
    light = 1 + 0.05 * noise(18)[..., None] + 0.03 * noise(5)[..., None]
    save_sizes((main * (1 - mix) + patch * mix) * light, name, 'color', (512, 1024, 2048, 4096, 8192))


def blades(count, length):
    """Grey lawn seen from above and its height field, both tileable."""
    img = Image.new('L', (N, N), 60)
    draw = ImageDraw.Draw(img)
    for i in range(count):
        x, y, a = random.random() * N, random.random() * N, random.random() * math.tau
        l = length * random.uniform(0.6, 1.3)
        tone = int(60 + 170 * (i / count) * random.uniform(0.7, 1.0))
        for ox in (-N, 0, N):
            for oy in (-N, 0, N):
                x0, y0 = x + ox, y + oy
                if -60 < x0 < N + 60 and -60 < y0 < N + 60:
                    draw.line((x0, y0, x0 + l * math.cos(a), y0 + l * math.sin(a)), fill=tone, width=random.choice((2, 3, 4)))
    return gaussian_filter(np.asarray(img, float), 0.7, mode='wrap')


def terrain():
    base('es_lush_b', (72, 98, 40), (92, 112, 48), 0.9)
    base('es_moss_b', (98, 104, 76), (78, 98, 50), 0.9)
    macro = 127.5 + 26 * noise(40) + 12 * noise(12)
    save_sizes(np.repeat(macro[..., None], 3, 2), 'es_macro_b', 'color', (512, 1024, 2048))
    h = blades(26000, 34)
    grey = 127.5 + (h - h.mean()) / h.std() * 34
    save_sizes(np.repeat(grey[..., None], 3, 2), 'es_detail_b', 'color', (512, 1024, 2048))
    s = gaussian_filter(h, 1.0, mode='wrap') / 255 * 9
    dx = (np.roll(s, 1, 1) - np.roll(s, -1, 1)) / 2
    dy = (np.roll(s, -1, 0) - np.roll(s, 1, 0)) / 2
    n = np.dstack((dx, dy, np.ones_like(dx)))
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    save_sizes(n * 127.5 + 127.5, 'es_detail_nm', 'normal', (512, 1024, 2048))


# grass atlas: 2 x 2 cells, short / tall / yellow flowers / mixed flowers
CELL, SS = 512, 3
GREENS = [(74, 104, 36), (92, 124, 44), (110, 140, 56), (84, 116, 52), (126, 146, 66)]


def blade(draw, mask, x, height, lean, width, colour):
    base_y, steps = CELL * SS, 14
    left, right = [], []
    for i in range(steps + 1):
        t = i / steps
        cx, cy = x + lean * t * t, base_y - height * t
        w = width * (1 - t) ** 0.7 / 2
        left.append((cx - w, cy))
        right.append((cx + w, cy))
    for i in range(steps):
        shade = 0.55 + 0.6 * (i / steps)  # darker near the ground
        c = tuple(min(255, int(v * shade)) for v in colour)
        quad = [left[i], right[i], right[i + 1], left[i + 1]]
        draw.polygon(quad, fill=c)
        mask.polygon(quad, fill=255)
    return x + lean, base_y - height


def flower(draw, mask, x, y, r, petal, heart, petals):
    for d, col in ((draw, petal), (mask, 255)):
        for k in range(petals):
            a = math.tau * k / petals
            px, py = x + r * 0.62 * math.cos(a), y + r * 0.5 * math.sin(a)
            q = r * 0.46
            d.ellipse((px - q, py - q, px + q, py + q), fill=col)
    q = r * 0.34
    draw.ellipse((x - q, y - q, x + q, y + q), fill=heart)
    mask.ellipse((x - q, y - q, x + q, y + q), fill=255)


def cell(count, low, high, width, flowers=()):
    size = CELL * SS
    colour, mask = Image.new('RGB', (size, size), (84, 112, 44)), Image.new('L', (size, size), 0)
    d, m = ImageDraw.Draw(colour), ImageDraw.Draw(mask)
    def one(lo, hi, w, spread=0.36):
        x = size * (0.5 + max(-spread, min(spread, random.gauss(0, 0.17))))
        lean = (x - size / 2) * random.uniform(0.1, 0.5) + random.uniform(-0.07, 0.07) * size
        lean = max(size * 0.03 - x, min(size * 0.97 - x, lean))
        return blade(d, m, x, size * random.uniform(lo, hi), lean, w * SS * random.uniform(0.7, 1.2), random.choice(GREENS))
    for _ in range(count):
        one(low, high, width)
    for petal, heart, petals, r in flowers:
        x, y = one(0.55, 0.88, 6, 0.3)
        r *= SS
        flower(d, m, max(r * 1.2, min(size - r * 1.2, x)), max(r * 1.2, y), r, petal, heart, petals)
    return colour.resize((CELL, CELL), Image.LANCZOS), mask.resize((CELL, CELL), Image.LANCZOS)


def grass():
    yellow = ((236, 196, 40), (200, 140, 24), 7, 26)
    white = ((236, 236, 228), (232, 184, 40), 9, 24)
    red = ((204, 44, 30), (40, 24, 24), 5, 30)
    violet = ((140, 96, 190), (236, 200, 80), 6, 22)
    cells = [cell(90, 0.35, 0.92, 17), cell(60, 0.5, 0.97, 13),
             cell(46, 0.25, 0.6, 14, [yellow] * 8), cell(46, 0.25, 0.6, 14, [white, red, white, violet, red, white, violet])]
    colour, mask = Image.new('RGB', (2 * CELL,) * 2), Image.new('L', (2 * CELL,) * 2)
    for i, (c, m) in enumerate(cells):
        at = (i % 2 * CELL, i // 2 * CELL)
        colour.paste(c, at)
        mask.paste(m, at)
    colour.save(GRASS / 'es_grass_b.color.png', optimize=True)
    mask.save(GRASS / 'es_grass_o.data.png', optimize=True)


def tracks():
    """One tyre track, seen from above. Both decals are square. The long one has the track in the middle quarter and
    nothing beside it, the print is the first quarter of its length."""
    w, h = 256, 1024
    x = np.linspace(-1, 1, w)[None, :]
    y = np.arange(h)[:, None] / h
    grain = gaussian_filter(rng.standard_normal((h, w)), 2.2, mode='wrap')
    clods = gaussian_filter(rng.standard_normal((h, w)), 9, mode='wrap')
    grain, clods = grain / grain.std(), clods / clods.std()
    chevron = np.cos(math.tau * (16 * y + 1.1 * np.abs(x)))  # 16 rows of tread blocks, four in a print
    lugs = np.clip(chevron * 3 + 0.4 + 0.5 * grain, 0, 1) * (np.abs(np.abs(x) - 0.42) < 0.34)
    edge = np.clip((0.94 - np.abs(x) + 0.05 * clods) / 0.22, 0, 1)
    alpha = edge * np.clip(0.52 + 0.33 * lugs + 0.10 * clods + 0.05 * grain, 0, 0.95)
    soil, straw = np.array((58, 46, 28), float), np.array((96, 92, 48), float)
    mix = np.clip(0.42 - 0.35 * lugs + 0.16 * clods + 0.1 * grain, 0, 1)[..., None]
    colour = soil * (1 - mix) + straw * mix
    colour, alpha = np.clip(colour, 0, 255).astype(np.uint8), (alpha * 255).astype(np.uint8)
    beside = (h - w) // 2
    wide = np.empty((h, h, 3), np.uint8)
    wide[:] = soil
    wide[:, beside:beside + w] = colour
    for name, b, o in (('print', colour[:w], alpha[:w]), ('long', wide, np.pad(alpha, ((0, 0), (beside, beside))))):
        Image.fromarray(b, 'RGB').save(TRACKS / f'es_track_{name}_b.color.png', optimize=True)
        Image.fromarray(o, 'L').save(TRACKS / f'es_track_{name}_o.data.png', optimize=True)


def icon():
    img = Image.new('RGB', (500, 240), (112, 178, 222))
    d = ImageDraw.Draw(img)
    d.ellipse((370, 24, 450, 104), fill=(252, 214, 84))
    d.ellipse((-160, 130, 360, 420), fill=(120, 160, 62))
    d.ellipse((180, 150, 700, 440), fill=(92, 134, 48))
    img.resize((250, 120), Image.LANCZOS).save(MOD / 'ui/modules/apps/EndlessSummer/app.png')


if __name__ == '__main__':
    TERRAIN.mkdir(parents=True, exist_ok=True)
    GRASS.mkdir(parents=True, exist_ok=True)
    TRACKS.mkdir(parents=True, exist_ok=True)
    terrain()
    grass()
    tracks()
    icon()
