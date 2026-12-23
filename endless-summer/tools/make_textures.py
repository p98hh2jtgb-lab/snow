"""Draws every texture of the mod from scratch. Needs numpy, scipy and pillow.

Terrain colour = base + (macro - 0.5) + (detail - 0.5), so the base holds the green
and macro/detail are grey. The engine wants one exact pixel size per map, hence the copies.
"""
from pathlib import Path
import math, random
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy.ndimage import gaussian_filter
from scipy.spatial import cKDTree

MOD = Path(__file__).resolve().parent.parent / 'mod'
ART = MOD / 'art/endlessSummer'
TERRAIN, GRASS, TRACKS, ROADS, WATER, AUTUMN, BRIDGE = (ART / name for name in ('terrain', 'grass', 'tracks', 'roads', 'water', 'autumn', 'bridge'))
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
        mode = Image.LANCZOS if size < img.width else Image.NEAREST  # repeated texels keep the big files small
        img.resize((size, size), mode).save(TERRAIN / f'{name}_{size}.{kind}.png', optimize=True)


def base(name, main, patch, amount, coarse=0.05, fine=0.03):
    main, patch = np.array(main, float), np.array(patch, float)
    mix = np.clip(0.5 + 0.5 * noise(60), 0, 1)[..., None] * amount
    light = 1 + coarse * noise(18)[..., None] + fine * noise(5)[..., None]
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


def normals(h):
    """Normal map of a tileable height field, in pixels"""
    dx = (np.roll(h, 1, 1) - np.roll(h, -1, 1)) / 2
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) / 2
    n = np.dstack((dx, dy, np.ones_like(dx)))
    return n / np.linalg.norm(n, axis=2, keepdims=True) * 127.5 + 127.5


def terrain():
    base('es_lush_b', (72, 98, 40), (92, 112, 48), 0.9)
    base('es_moss_b', (98, 104, 76), (78, 98, 50), 0.9)
    macro = 127.5 + 26 * noise(40) + 12 * noise(12)
    save_sizes(np.repeat(macro[..., None], 3, 2), 'es_macro_b', 'color', (512, 1024, 2048))
    h = blades(26000, 34)
    grey = 127.5 + (h - h.mean()) / h.std() * 34
    save_sizes(np.repeat(grey[..., None], 3, 2), 'es_detail_b', 'color', (512, 1024, 2048))
    save_sizes(normals(gaussian_filter(h, 1.0, mode='wrap') / 255 * 9), 'es_detail_nm', 'normal', (512, 1024, 2048))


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
    """One tyre track, seen from above, driven upwards. Four tyre widths long and tileable. A print is a quarter of it."""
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
    for name, b, o in (('print', colour[-w:], alpha[-w:]), ('road', colour, alpha)):
        Image.fromarray(b, 'RGB').save(TRACKS / f'es_track_{name}_b.color.png', optimize=True)
        Image.fromarray(o, 'L').save(TRACKS / f'es_track_{name}_o.data.png', optimize=True)


def stones(size, gap):
    """Pebbles packed side by side, seen from above: their grey and their height, both tileable."""
    count = int((size / gap) ** 2)
    points = rng.random((count, 2)) * size
    y, x = np.mgrid[0:size, 0:size] + 0.5
    near, which = cKDTree(points, boxsize=size).query(np.dstack((x, y)).reshape(-1, 2), k=2)
    height = np.clip((near[:, 1] - near[:, 0]) / gap * 1.6, 0, 1).reshape(size, size) ** 0.6
    tone = rng.normal(0, 1, count)[which[:, 0]].reshape(size, size)
    return 127.5 + 24 * tone + 60 * (height - height.mean()), height


# What the dirt roads can become: colour, colour of the patches. The grain on top is the same for all.
ROAD_LOOKS = {'asphalt': ((78, 78, 80), (66, 67, 70)), 'gravel': ((122, 117, 106), (104, 99, 89)), 'soil': ((74, 55, 38), (92, 71, 48))}


def roads():
    global rng
    rng = np.random.default_rng(11)  # the same result alone or after the others
    grey, height = stones(512, 5)
    save_sizes(np.repeat(np.clip(grey, 0, 255)[..., None], 3, 2), 'es_stone_b', 'color', (512, 1024, 2048))
    save_sizes(normals(gaussian_filter(height, 0.7, mode='wrap') * 1.6), 'es_stone_nm', 'normal', (512, 1024, 2048))
    grain = gaussian_filter(stones(256, 5)[0], 0.8, mode='wrap')
    for name, (main, patch) in ROAD_LOOKS.items():
        base(f'es_{name}_b', main, patch, 0.8, 0.03, 0)
        # for the decal roads that lie on the terrain, the shape comes from their own opacity map
        mean = (np.array(main, float) * 0.6 + np.array(patch, float) * 0.4)
        colour = mean * (1 + 0.0022 * (grain - grain.mean()))[..., None]
        Image.fromarray(np.clip(colour + 0.5, 0, 255).astype(np.uint8), 'RGB').save(ROADS / f'es_road_{name}_b.color.png', optimize=True)


# The colours of water from the shore to the deep: (how deep, colour)
WATER_LOOKS = {
    'lagoon': ((0, (160, 222, 204)), (0.12, (92, 206, 196)), (0.4, (34, 172, 184)), (1, (14, 122, 158))),
    'blue': ((0, (122, 180, 204)), (0.12, (60, 132, 182)), (0.4, (26, 96, 160)), (1, (12, 60, 122))),
    'green': ((0, (142, 182, 132)), (0.12, (76, 142, 98)), (0.4, (38, 116, 78)), (1, (18, 78, 56))),
    'lava': ((0, (58, 12, 4)), (0.03, (112, 20, 5)), (0.12, (164, 34, 7)), (0.4, (150, 28, 6)), (1, (138, 24, 6))), # dark crust at the shore
}


def water():
    x = np.linspace(0, 1, 256)
    for name, stops in WATER_LOOKS.items():
        row = np.stack([np.interp(x, [s[0] for s in stops], [s[1][i] for s in stops]) for i in range(3)], 1)
        img = np.repeat((row + 0.5).astype(np.uint8)[None], 16, 0)
        Image.fromarray(img, 'RGB').save(WATER / f'es_water_{name}_b.color.png', optimize=True)


def lava():
    """The glowing cracks between plates of crust. The water shader adds it to the colour, twice in two sizes."""
    size, n = 512, 26
    rng = np.random.default_rng(7)
    points = rng.random((n, 2)) * size
    tree = cKDTree(np.concatenate([points + (i * size, j * size) for i in (-1, 0, 1) for j in (-1, 0, 1)]))

    def wave(sigma):
        w = gaussian_filter(rng.standard_normal((size, size)), sigma, mode='wrap')
        return w / w.std()

    y, x = np.mgrid[:size, :size].astype(float)
    x, y = x + wave(14) * 7 + wave(4) * 1.6, y + wave(14) * 7 + wave(4) * 1.6
    near, _ = tree.query(np.stack([x, y], -1).reshape(-1, 2), k=2)
    gap = (near[:, 1] - near[:, 0]).reshape(size, size)
    wide = 5 + 3 * np.clip(wave(40), -1, 1.5)
    heat = np.clip(np.exp(-gap / wide) + 0.35 * np.exp(-gap / (wide * 4)), 0, 1) # a thin core and the glow around it
    stops = ((0, (120, 14, 0)), (0.35, (214, 58, 4)), (0.7, (255, 142, 18)), (1, (255, 216, 64)))
    colour = np.stack([np.interp(heat, [s[0] for s in stops], [s[1][i] for s in stops]) for i in range(3)], -1)
    img = np.dstack([colour, 255 * np.clip(heat * 1.15 - 0.06, 0, 1)])
    Image.fromarray((img + 0.5).astype(np.uint8), 'RGBA').save(WATER / 'es_lava_b.color.png', optimize=True)


def leaf_shape(kind):
    """Outline of a leaf, 1 long, with its stem down at y = -0.5: a list of (x, y)."""
    if kind == 'birch':
        side = [(0.30 * math.sin(math.pi * t ** 0.72) * (1 + 0.07 * (i % 2)), -0.38 + 0.88 * t) for i, t in enumerate(np.linspace(0, 1, 19))]
    elif kind == 'oak':
        side = [((0.05 + 0.24 * math.sin(math.pi * t ** 1.25)) * (1 + 0.34 * math.cos(math.tau * 4 * t + 2.6)), -0.36 + 0.86 * t) for t in np.linspace(0, 1, 41)]
    else:  # maple
        side = [(0.02, -0.26), (0.16, -0.34), (0.20, -0.24), (0.36, -0.22), (0.33, -0.10), (0.49, 0.02), (0.40, 0.08), (0.42, 0.18),
                (0.27, 0.15), (0.20, 0.13), (0.24, 0.30), (0.15, 0.29), (0.08, 0.38), (0.0, 0.5)]
    return [(max(0, x), y) for x, y in side] + [(-max(0, x), y) for x, y in reversed(side)]


SHAPES = {k: leaf_shape(k) for k in ('birch', 'oak', 'maple')}
LEAVES = [('birch', (240, 192, 42)), ('birch', (226, 168, 34)), ('birch', (246, 212, 76)), ('birch', (234, 180, 48)), ('maple', (238, 168, 34)), ('maple', (240, 194, 54)),
          ('maple', (222, 112, 28)), ('oak', (190, 118, 44)), ('oak', (156, 92, 38)), ('maple', (196, 60, 28)), ('birch', (200, 178, 60))]


def draw_leaf(draw, mask, kind, colour, x, y, size, angle, squeeze=1.0, shade=1.0):
    """A leaf with its stem and veins. squeeze: narrower when it is seen from the side."""
    c, s = math.cos(angle), math.sin(angle)

    def at(px, py):
        px, py = px * squeeze * size, -py * size
        return x + px * c - py * s, y + px * s + py * c

    body = tuple(min(255, int(v * shade)) for v in colour)
    vein = tuple(min(255, int(v * shade * 0.74)) for v in colour)
    outline = [at(*q) for q in SHAPES[kind]]
    thin = max(1, round(size * 0.022))
    for d, a, b in ((draw, body, vein), (mask, 255, 255)):
        if d:
            d.polygon(outline, fill=a)
            d.line((*at(0, -0.52), *at(0, 0.36)), fill=b, width=thin)
    if size > 14:
        for t in (-0.2, 0.0, 0.18):
            for side in (-1, 1):
                draw.line((*at(0, t), *at(side * 0.2, t + 0.15)), fill=vein, width=max(1, thin // 2))


def autumn_ground():
    base('es_fall_b', (138, 110, 40), (108, 100, 42), 0.75, 0.05, 0.03)
    grass_h = blades(26000, 34)
    grey = 127.5 + (grass_h - grass_h.mean()) / grass_h.std() * 26
    colour = Image.fromarray(np.clip(np.repeat(grey[..., None], 3, 2) + (6, 2, -8), 0, 255).astype(np.uint8), 'RGB')
    height = Image.fromarray(np.clip(grass_h * 0.45, 0, 255).astype(np.uint8), 'L')
    d, h = ImageDraw.Draw(colour), ImageDraw.Draw(height)
    for i in range(1900):  # a tile is 4 m wide, so a leaf is 7 to 11 cm
        kind, tone = random.choice(LEAVES)
        x, y, size, a = random.random() * N, random.random() * N, random.uniform(17, 28), random.random() * math.tau
        k = random.uniform(0.72, 1.05)
        for ox in (-N, 0, N):
            for oy in (-N, 0, N):
                if -40 < x + ox < N + 40 and -40 < y + oy < N + 40:
                    draw_leaf(d, None, 'oak', (70, 62, 60), x + ox + 1.5, y + oy + 2, size * 1.05, a)  # its shadow
                    draw_leaf(d, None, kind, tone, x + ox, y + oy, size, a, shade=k)
                    draw_leaf(h, None, kind, (int(110 + 100 * i / 1900),), x + ox, y + oy, size, a)
    save_sizes(gaussian_filter(np.asarray(colour, float), (0.5, 0.5, 0), mode='wrap'), 'es_leaves_b', 'color', (512, 1024, 2048))
    relief = gaussian_filter(np.asarray(height, float), 1.1, mode='wrap')
    save_sizes(normals(relief / 255 * 6), 'es_leaves_nm', 'normal', (512, 1024, 2048))


def fern(draw, mask, x, angle, length, colour):
    """A frond of bracken. It starts at `angle` from upright and bends down to its side."""
    y, steps, side = CELL * SS, 30, 1 if angle >= 0 else -1
    for i in range(1, steps + 1):
        t = i / steps
        a = angle + side * 0.95 * t * t
        ux, uy = math.sin(a), -math.cos(a)
        nx, ny = x + ux * length / steps, y + uy * length / steps
        for d, c in ((draw, (96, 62, 34)), (mask, 255)):
            d.line((x, y, nx, ny), fill=c, width=8)
        x, y = nx, ny
        if t < 0.2:
            continue
        reach = length * 0.25 * (1 - t) ** 0.7 + 12
        tone = tuple(min(255, int(v * random.uniform(0.82, 1.12) * (0.7 + 0.35 * t))) for v in colour)
        for k in (-1, 1):  # two leaflets, they point a little to the tip
            px, py = -uy * k * 0.92 + ux * 0.4, ux * k * 0.92 + uy * 0.4
            w = length / steps * 0.42
            leaflet = ((x - ux * w, y - uy * w), (x + px * reach * 0.6 - ux * w, y + py * reach * 0.6 - uy * w), (x + px * reach, y + py * reach),
                       (x + px * reach * 0.55 + ux * w, y + py * reach * 0.55 + uy * w), (x + ux * w, y + uy * w))
            for d, c in ((draw, tone), (mask, 255)):
                d.polygon(leaflet, fill=c)


def shrub(draw, mask, tones, kinds, count):
    """Thin twigs with coloured leaves"""
    size = CELL * SS
    twigs = []
    for i in range(15):
        a = (i / 14 - 0.5) * 1.6 + random.uniform(-0.08, 0.08)
        l = size * random.uniform(0.6, 0.86) * (1 - 0.3 * abs(a))
        x0 = size * (0.5 + random.uniform(-0.05, 0.05))
        tip = (x0 + l * math.sin(a), size - l * math.cos(a))
        twigs.append((x0, tip))
        for d, c in ((draw, (74, 52, 38)), (mask, 255)):
            d.line((x0, size, *tip), fill=c, width=8)
    for i in range(count):
        x0, tip = random.choice(twigs)
        t = random.uniform(0.16, 1.02)
        x, y = x0 + (tip[0] - x0) * t + random.gauss(0, 42), size + (tip[1] - size) * t + random.gauss(0, 42)
        r = random.uniform(64, 104)
        x, y = max(r, min(size - r, x)), max(r, min(size - r * 0.5, y))
        draw_leaf(draw, mask, random.choice(kinds), random.choice(tones), x, y, r, random.uniform(0, math.tau), random.uniform(0.55, 1), 0.62 + 0.5 * i / count)


def autumn_plants():
    """4 x 2 cells: gold grass, grass that is still a little green, tall grass with seeds, bracken, three shrubs, late flowers"""
    global GREENS
    size, keep = CELL * SS, GREENS
    gold = [(206, 168, 72), (190, 148, 56), (222, 186, 96), (172, 132, 52), (198, 160, 64)]
    pale = [(150, 144, 60), (172, 152, 62), (132, 130, 54), (188, 158, 72), (120, 124, 50)]
    white, violet = ((226, 220, 224), (214, 160, 50), 9, 22), ((150, 104, 186), (232, 190, 70), 9, 24)

    def meadow(tones, *how):
        global GREENS
        GREENS = tones
        return cell(*how)

    def special(paint, ground):
        colour, mask = Image.new('RGB', (size, size), ground), Image.new('L', (size, size), 0)
        paint(ImageDraw.Draw(colour), ImageDraw.Draw(mask))
        return colour.resize((CELL, CELL), Image.LANCZOS), mask.resize((CELL, CELL), Image.LANCZOS)

    def seeds(d, m):
        for _ in range(34):
            x = size * (0.5 + max(-0.3, min(0.3, random.gauss(0, 0.15))))
            lean, height = (x - size / 2) * random.uniform(0.2, 0.6) + random.uniform(-0.06, 0.06) * size, size * random.uniform(0.6, 0.93)
            tone = random.choice(gold)
            tx, ty = blade(d, m, x, height, lean, 10 * SS * 0.6, tone)
            for k in range(9):  # the ear
                ex, ey = tx - lean * 0.022 * k, ty + 17 * k + 6
                for g, c in ((d, tuple(min(255, int(v * random.uniform(0.9, 1.2))) for v in tone)), (m, 255)):
                    g.ellipse((ex - 11, ey - 16, ex + 11, ey + 12), fill=c)
        for _ in range(26):
            x = size * (0.5 + random.gauss(0, 0.13))
            blade(d, m, x, size * random.uniform(0.25, 0.55), random.uniform(-0.12, 0.12) * size, 12 * SS, random.choice(pale))

    def bracken(d, m):
        for a in (-0.95, 0.9, -0.6, 0.55, -0.28, 0.3, 0.02):
            fern(d, m, size * (0.5 + 0.05 * a), a, size * random.uniform(0.74, 0.86) * (1 - 0.48 * abs(a)), random.choice([(196, 112, 42), (178, 92, 36), (214, 144, 56)]))

    cells = [meadow(gold, 90, 0.35, 0.92, 17), meadow(pale, 90, 0.3, 0.85, 17), special(seeds, (190, 150, 64)), special(bracken, (176, 98, 40)),
             special(lambda d, m: shrub(d, m, [(232, 160, 36), (240, 188, 52), (216, 130, 30)], ('birch', 'oak'), 430), (216, 150, 40)),
             special(lambda d, m: shrub(d, m, [(206, 66, 30), (184, 40, 28), (224, 104, 34)], ('maple', 'birch'), 380), (196, 70, 32)),
             special(lambda d, m: shrub(d, m, [(242, 200, 60), (226, 178, 44), (198, 172, 60)], ('birch',), 460), (226, 180, 50)),
             meadow(pale, 46, 0.25, 0.6, 14, [violet, white, violet, violet, white, violet, violet])]
    GREENS = keep
    colour, mask = Image.new('RGB', (4 * CELL, 2 * CELL)), Image.new('L', (4 * CELL, 2 * CELL))
    for i, (c, m) in enumerate(cells):
        at = (i % 4 * CELL, i // 4 * CELL)
        colour.paste(c, at)
        mask.paste(m, at)
    colour.save(AUTUMN / 'es_autumn_plants_b.color.png', optimize=True)
    mask.save(AUTUMN / 'es_autumn_plants_o.data.png', optimize=True)


def falling_leaves():
    """16 pictures of one leaf that tumbles, for the engine's precipitation. One file per colour."""
    cell_size, big = 128, 512
    for name, kind, tone in (('gold', 'birch', (244, 192, 44)), ('rust', 'maple', (226, 104, 30))):
        atlas = Image.new('RGBA', (4 * cell_size,) * 2)
        for i in range(16):
            t = math.tau * i / 16
            img, mask = Image.new('RGB', (big, big), tone), Image.new('L', (big, big), 0)
            flip = math.cos(t)
            draw_leaf(ImageDraw.Draw(img), ImageDraw.Draw(mask), kind, tone, big / 2, big / 2, big * 0.86, t + 0.7 * math.sin(2 * t),
                      math.copysign(max(0.16, abs(flip)), flip), 0.86 + 0.18 * flip)
            img.putalpha(mask)
            atlas.paste(img.resize((cell_size,) * 2, Image.LANCZOS), (i % 4 * cell_size, i // 4 * cell_size))
        atlas.save(AUTUMN / f'es_leaf_{name}.color.png', optimize=True)


def autumn():
    global rng
    rng = np.random.default_rng(23)  # the same result alone or after the others
    random.seed(23)
    autumn_ground()
    autumn_plants()
    falling_leaves()


def bridge_picture(arr, name, kind, size=1024, step=1, tall=None):
    """`step` 4: only every fourth shade, which nobody sees in rough stone, but the file is half as big"""
    img = Image.fromarray(np.clip(np.round(arr / step) * step + 0.5, 0, 255).astype(np.uint8), 'RGB')
    img.resize((size, tall or size), Image.LANCZOS).save(BRIDGE / f'es_bridge_{name}.{kind}.png', optimize=True)


def bridge():
    """The new look of a bridge. Every picture is the same upside down, whichever way the engine counts v."""
    global rng
    rng = np.random.default_rng(41)
    v, u = np.mgrid[0:N, 0:N] / N

    # the road: as wide as the picture, 12 m long. A double yellow line in the middle, white ones at the edges
    grain, blots = noise(0.8), noise(30)
    tyres = sum(np.exp(-((u - m) / 0.045) ** 2) for m in (0.16, 0.36, 0.64, 0.84))
    tone = 47 + 6 * grain + 2.5 * blots + 5 * tyres
    road = np.dstack((tone, tone * 1.01, tone * 1.05))
    height = 0.5 * noise(1.2)
    worn = np.clip(0.93 + 0.05 * noise(3) + 0.03 * grain, 0.7, 1)
    for middle, wide, colour in ((0.4862, 0.0115, (228, 164, 34)), (0.5138, 0.0115, (228, 164, 34)), (0.042, 0.015, (226, 226, 220)), (0.958, 0.015, (226, 226, 220))):
        line = np.clip((wide / 2 - np.abs(u - middle)) * N + 0.5, 0, 1) * worn
        road = road * (1 - line[..., None]) + np.array(colour, float) * (0.94 + 0.04 * grain[..., None]) * line[..., None]
        height = height * (1 - 0.7 * line)
    bridge_picture(road, 'road_b', 'color', step=4)
    bridge_picture(normals(height), 'road_nm', 'normal', step=8)

    # light stone, 2 m long. Round v = 0 a wall from top to bottom with a sunk panel, round v = 0.5 plain
    def smooth(d, soft):
        return np.clip(d / soft + 0.5, 0, 1)
    w = np.abs((v + 0.5) % 1 - 0.5)                     # distance from v = 0
    x = np.abs(u - 0.5)                                 # distance from the middle of the panel
    sunk = np.minimum(smooth(0.43 - x, 0.012), smooth(0.155 - w, 0.012))
    inner = np.minimum(smooth(0.395 - x, 0.012), smooth(0.12 - w, 0.012))
    joint = smooth(0.0035 - np.minimum(u, 1 - u), 0.004)
    joint = np.maximum(joint, smooth(0.0035 - np.abs(w - 0.25), 0.004))
    speck = noise(0.9)
    tone = 1 + 0.035 * speck + 0.035 * noise(25) + 0.02 * noise(4)
    stone = np.array((199, 188, 168), float) * tone[..., None]
    stone *= (1 - 0.17 * (sunk - inner) - 0.42 * joint)[..., None]
    height = 5 * (1 - sunk) + 4 * inner - 4 * joint + 0.35 * speck
    bridge_picture(stone, 'stone_b', 'color', step=4)
    bridge_picture(normals(gaussian_filter(height, 1, mode='wrap')), 'stone_nm', 'normal', step=4)

    race_bridge()
    stone_bridge()
    sea_bridge()
    royal_bridge()
    brick_bridge()
    timber_bridge()
    night_bridge()
    garden_bridge()


def line_at(u, middle, wide):
    return np.clip((wide / 2 - np.abs(u - middle)) * N + 0.5, 0, 1)


def paint(picture, where, colour, grain):
    where = where[..., None]
    return picture * (1 - where) + np.array(colour, float) * (0.95 + 0.04 * grain[..., None]) * where


def race_bridge():
    """The race track: a road with kerbs, barriers with arrows, chequers, a board of lights, flags"""
    v, u = np.mgrid[0:N, 0:N] / N
    grain = noise(0.8)
    rubber = sum(np.exp(-((u - m) / 0.055) ** 2) for m in (0.3, 0.42, 0.58, 0.7))
    tone = 52 + 5 * grain + 2 * noise(30) - 11 * rubber * (0.8 + 0.2 * noise(9))
    road = np.dstack((tone, tone, tone * 1.03))
    edge = np.minimum(u, 1 - u)
    kerb = np.clip((0.088 - edge) * N + 0.5, 0, 1)
    red = np.clip(np.sin(v * 16 * np.pi) * 40 + 0.5, 0, 1)
    worn = 0.93 + 0.05 * noise(4)
    road = paint(road, kerb, (232, 230, 224), grain)
    road = paint(road, kerb * red * np.clip(worn, 0, 1), (200, 24, 20), grain)
    road = paint(road, line_at(edge, 0.101, 0.014), (228, 228, 224), grain)
    bridge_picture(road, 'race_road_b', 'color', step=4)

    # four rows, and below them the same four the other way round: every row is there from above and from below
    big = 2 * N
    img = Image.new('RGB', (big, big), (14, 14, 16))
    d = ImageDraw.Draw(img)
    row = big // 4
    d.rectangle((0, 0, big, row), fill=(232, 232, 230))         # white arrows on red
    for k in range(-1, 8):
        x, w = k * big / 8, big / 16
        d.polygon([(x, 0), (x + w, 0), (x + w + row * 0.35, row / 2), (x + w, row), (x, row), (x + row * 0.35, row / 2)], fill=(196, 20, 20))
    for y in (0, row - 26):
        d.rectangle((0, y, big, y + 26), fill=(20, 20, 24))
    side = row / 4
    for i in range(4):                                          # chequers
        for k in range(16):
            d.rectangle((k * side, row + i * side, (k + 1) * side, row + (i + 1) * side), fill=(236, 236, 234) if (i + k) % 2 else (16, 16, 18))
    pitch = row // 16                                           # a board of lights: arrows that point the way
    for i in range(16):
        for k in range(64):
            lane = (k - abs(i - 7.5) * -1) % 16
            on = 2 <= i <= 13 and 3 <= lane < 7
            frame = i in (0, 15)
            c = (255, 176, 26) if on else (210, 24, 20) if frame else (38, 36, 36)
            x, y = k * big / 64 + pitch / 2, 2 * row + i * pitch + pitch / 2
            r = pitch * (0.4 if on or frame else 0.26)
            d.ellipse((x - r, y - r, x + r, y + r), fill=c)
    for k, (a, b) in enumerate((((204, 22, 22), (240, 240, 238)), (None, None), ((250, 196, 20), (20, 20, 24)), ((22, 74, 170), (240, 240, 238)))):
        x0, y0, w = k * big // 4, 3 * row, big // 4             # flags
        if a:
            d.rectangle((x0, y0, x0 + w, big), fill=a)
            d.rectangle((x0, y0 + row * 0.36, x0 + w, y0 + row * 0.64), fill=b)
        else:
            for i in range(6):
                for j in range(6):
                    d.rectangle((x0 + j * w / 6, y0 + i * row / 6, x0 + (j + 1) * w / 6, y0 + (i + 1) * row / 6), fill=(240, 240, 238) if (i + j) % 2 else (16, 16, 18))
    half = np.asarray(img.resize((N, N), Image.LANCZOS), float) * (1 + 0.02 * noise(1.5) + 0.02 * noise(20))[..., None]
    race = np.concatenate([half] + [half[k * N // 4:(k + 1) * N // 4] for k in (3, 2, 1, 0)])
    race = Image.fromarray(np.clip(race + 0.5, 0, 255).astype(np.uint8), 'RGB').quantize(128, dither=Image.Dither.NONE).convert('RGB')
    race.save(BRIDGE / 'es_bridge_race_b.color.png', optimize=True)


def stone_bridge():
    """The old town: a street of small stones and a balustrade"""
    v, u = np.mgrid[0:N, 0:N] / N
    grain = noise(0.8)
    rows, columns = 72, 60
    r = np.floor(v * rows).astype(int)
    shift = np.where(r % 2, 0.5, 0.0)
    c = np.floor(u * columns + shift).astype(int) % columns
    fx, fy = (u * columns + shift) % 1 - 0.5, (v * rows) % 1 - 0.5
    tones = rng.normal(0, 1, (rows, columns))[r, c]
    dome = np.clip(1 - (np.abs(fx) / 0.47) ** 5, 0, 1) * np.clip(1 - (np.abs(fy) / 0.45) ** 5, 0, 1)
    tone = (118 + 13 * tones + 5 * grain + 5 * noise(40)) * (0.42 + 0.58 * dome)
    street = np.dstack((tone * 1.02, tone, tone * 0.96))
    height = 5.5 * dome + 0.4 * tones + 0.4 * grain
    slabs = np.clip((0.055 - np.minimum(u, 1 - u)) * N + 0.5, 0, 1)       # pale slabs along both sides
    gap = np.maximum(line_at((v * 12) % 1, 0.5, 0.03), line_at(np.minimum(u, 1 - u), 0.055, 0.004))
    pale = np.array((190, 180, 162), float) * (1 + 0.03 * grain + 0.03 * noise(16))[..., None] * (1 - 0.5 * gap)[..., None]
    street = street * (1 - slabs[..., None]) + pale * slabs[..., None]
    height = height * (1 - slabs) + (4 - 4 * gap) * slabs
    dash = line_at(u, 0.5, 0.013) * (np.abs((v * 2) % 1 - 0.5) < 0.24)     # a broken line of white stones
    street = street * (1 - 0.9 * dash[..., None]) + np.dstack([(214 + 6 * tones) * (0.5 + 0.5 * dome)] * 3) * 0.9 * dash[..., None]
    bridge_picture(street, 'street_b', 'color', step=4)
    bridge_picture(normals(gaussian_filter(height, 0.7, mode='wrap')), 'street_nm', 'normal', step=8)

    # 2 m of balustrade, from its foot to its rail
    w = np.abs(v - 0.5) * 2                                              # 0 in the middle, 1 at the top and the foot
    half = 0.5 * np.interp(w, [0, 0.05, 0.12, 0.2, 0.42, 0.62, 0.72, 0.76, 0.8, 0.84, 1], [0.7, 0.7, 0.42, 0.44, 0.78, 0.66, 0.46, 0.46, 0.8, 0.8, 0.8])
    fx = (u * 8) % 1 - 0.5
    bulge = np.sqrt(np.clip(1 - (fx / half) ** 2, 0, 1))
    rail = np.clip((w - 0.83) * 60, 0, 1)
    solid = np.clip((half - np.abs(fx)) * 40 + 0.5, 0, 1)
    shade = np.where(solid > 0.5, 0.62 + 0.38 * bulge ** 0.6, 0.16) * (1 - rail) + rail
    groove = np.maximum(line_at(w, 0.845, 0.018), line_at(w, 0.93, 0.012))
    shade = shade * (1 - 0.35 * groove)
    tone = 1 + 0.03 * noise(0.9) + 0.045 * noise(22) + 0.02 * noise(4)
    bridge_picture(np.array((208, 196, 172), float) * (shade * tone)[..., None], 'balus_b', 'color', step=4)
    height = 26 * bulge * solid * (1 - rail) + 30 * rail - 5 * groove + 0.3 * grain
    bridge_picture(normals(gaussian_filter(height, 1.2, mode='wrap')), 'balus_nm', 'normal', step=4)

    # 4 m of a wall of big blocks, for the arches
    rows, columns = 8, 5
    r = np.floor(v * rows).astype(int)
    shift = np.array([0, 0.5, 0.2, 0.7, 0.05, 0.55, 0.3, 0.8])[r]
    c = np.floor(u * columns + shift).astype(int) % columns
    fx, fy = (u * columns + shift) % 1, (v * rows) % 1
    away = np.minimum(np.minimum(fx, 1 - fx) * N / columns, np.minimum(fy, 1 - fy) * N / rows)   # pixels to the next joint
    block = np.clip((away - 2.5) / 6, 0, 1)
    tones, warm = rng.normal(0, 1, (rows, columns))[r, c], rng.normal(0, 1, (rows, columns))[r, c]
    rough = noise(6)
    tone = (1 + 0.075 * tones + 0.045 * noise(1) + 0.05 * rough + 0.06 * noise(45)) * (0.55 + 0.45 * block)
    wall = np.dstack((192 + 5 * warm, 178 + 2 * warm, 152 - 5 * warm)) * tone[..., None]
    bridge_picture(wall, 'block_b', 'color', step=4)
    bridge_picture(normals(gaussian_filter(7 * block + 2.2 * rough + 0.7 * noise(1.5), 0.8, mode='wrap')), 'block_nm', 'normal', step=8)

    # flowers: four round bunches: red and pink, violet and yellow, cherry blossoms, daisies. No side is up, so they can hang any way.
    big = 1024
    colour, mask = Image.new('RGB', (4 * big, big), (52, 84, 34)), Image.new('L', (4 * big, big), 0)
    d, m = ImageDraw.Draw(colour), ImageDraw.Draw(mask)
    for b, petals in enumerate(([(206, 28, 40), (226, 52, 84), (238, 120, 150), (244, 236, 232)], [(126, 74, 176), (164, 112, 206), (240, 236, 240), (238, 192, 64)],
                                [(246, 176, 200), (250, 206, 220), (240, 148, 182), (252, 232, 238)], [(250, 248, 240), (246, 244, 232), (250, 214, 70), (248, 236, 170)])):
        spots = []
        for _ in range(620):
            a, q = random.uniform(0, math.tau), big * 0.43 * math.sqrt(random.random()) * random.uniform(0.86, 1.06)
            spots.append((big * (b + 0.5) + q * math.cos(a), big * 0.5 + q * math.sin(a), a, q))
        for i, (x, y, a, q) in enumerate(spots):
            l, wide, tilt = random.uniform(44, 74), random.uniform(13, 21), a + random.uniform(-0.9, 0.9)
            tip = (x + l * math.cos(tilt), y + l * math.sin(tilt))
            tip = (min(max(tip[0], b * big + 8), (b + 1) * big - 8), min(max(tip[1], 8), big - 8))
            sx, sy = -math.sin(tilt) * wide, math.cos(tilt) * wide
            leaf = [(x, y), ((x + tip[0]) / 2 + sx, (y + tip[1]) / 2 + sy), tip, ((x + tip[0]) / 2 - sx, (y + tip[1]) / 2 - sy)]
            g = random.uniform(0.55, 1.15) * (0.7 + 0.4 * i / 620)
            d.polygon(leaf, fill=tuple(int(min(255, k * g)) for k in (74, 122, 44)))
            m.polygon(leaf, fill=255)
        for i in range(330 if b == 2 else 150):  # a cherry tree in bloom has hardly a leaf
            x, y, a, q = random.choice(spots)
            r = random.uniform(22, 38)
            x, y = min(max(x, b * big + r + 6), (b + 1) * big - r - 6), min(max(y, r + 6), big - r - 6)
            c = random.choice(petals)
            g = random.uniform(0.8, 1.08)
            flower(d, m, x, y, r, tuple(int(min(255, k * g)) for k in c), (244, 206, 84), 5)
    colour.resize((2 * N, N // 2), Image.LANCZOS).save(BRIDGE / 'es_bridge_bloom_b.color.png', optimize=True)
    mask.resize((2 * N, N // 2), Image.LANCZOS).save(BRIDGE / 'es_bridge_bloom_o.data.png', optimize=True)


def edges_of(cells, count_u, count_v, shift):
    """Tiles in rows, every row moved by `shift`: distance to the next joint in shares of a tile, and the tile's own two random numbers"""
    v, u = np.mgrid[0:N, 0:N] / N
    r = np.floor(v * count_v).astype(int)
    x = u * count_u + shift[r % len(shift)]
    c = np.floor(x).astype(int) % count_u
    fx, fy = x % 1, (v * count_v) % 1
    a, b = (cells.normal(0, 1, (count_v, count_u))[r, c] for _ in range(2))
    return np.minimum(fx, 1 - fx), np.minimum(fy, 1 - fy), a, b


def streaks(across, along):
    """Tileable noise that runs along u, like the grain of wood"""
    n = gaussian_filter(rng.standard_normal((N, N)), (across, along), mode='wrap')
    return (n - n.mean()) / n.std()


def dashes(u, v, wide):
    return line_at(u, 0.5, wide) * (np.abs((v * 2) % 1 - 0.5) < 0.25)


def sea_bridge():
    """By the sea: a white wall with a band of painted tiles, and a road of sand-coloured stones between rows of blue ones"""
    v, u = np.mgrid[0:N, 0:N] / N
    grain, trowel = noise(0.9), noise(12)
    wall = np.array((240, 238, 230), float) * (1 + 0.012 * grain + 0.022 * trowel)[..., None]
    height = 1.6 * trowel + 0.3 * grain
    w = np.abs(v - 0.5)
    x, y = (u * 8) % 1 - 0.5, (v * 4 + 0.5) % 1 - 0.5             # one tile, a quarter of a metre
    band = np.clip((0.125 - w) * N / 2 + 0.5, 0, 1)
    r, a = np.hypot(x, y), np.arctan2(y, x)
    soft = lambda d: np.clip(d * N / 8 + 0.5, 0, 1)
    ink = np.maximum(soft(0.30 + 0.10 * np.cos(4 * a) - r) * soft(r - 0.2 - 0.07 * np.cos(4 * a)), soft(0.09 - r))
    corner = np.hypot(0.5 - np.abs(x), 0.5 - np.abs(y))
    ink = np.maximum(ink, soft(0.25 - corner) * soft(corner - 0.15))
    yellow = soft(0.1 - corner)
    joint = soft(0.018 - np.minimum(0.5 - np.abs(x), 0.5 - np.abs(y)))
    tile = np.array((246, 247, 246), float) * np.ones((N, N, 1))
    tile = paint(tile, ink, (24, 72, 158), grain)
    tile = paint(tile, yellow, (240, 184, 52), grain)
    tile = paint(tile, joint, (196, 198, 196), grain)
    wall = wall * (1 - band[..., None]) + tile * band[..., None]
    height = height * (1 - band) + (5 - 4 * joint) * band
    edge = line_at(w, 0.143, 0.02)
    wall = paint(wall, edge, (28, 84, 170), grain)
    height = height + 5 * edge
    bridge_picture(wall, 'sea_b', 'color', step=3, tall=512)
    bridge_picture(normals(gaussian_filter(height, 1.1, mode='wrap')), 'sea_nm', 'normal', step=5, tall=512)

    fx, fy, tones, warm = edges_of(rng, 26, 44, np.array([0, 0.5]))
    away = np.minimum(fx * 1.1, fy)
    stone = np.clip(away * 14, 0, 1)
    tone = (1 + 0.055 * tones + 0.02 * noise(1) + 0.035 * noise(40)) * (0.62 + 0.38 * stone)
    road = np.dstack((196 + 5 * warm, 176 + 2 * warm, 142 - 4 * warm)) * tone[..., None]
    side = np.minimum(u, 1 - u)
    row = np.floor(v * 44).astype(int)
    blue = (side < 1 / 26) & (row % 2 == 0)
    white = (side < 1 / 26) & (row % 2 == 1)
    road = np.where(blue[..., None], np.array((30, 88, 170)) * tone[..., None], np.where(white[..., None], np.array((240, 238, 230)) * tone[..., None], road))
    road = paint(road, dashes(u, v, 0.016) * (0.4 + 0.6 * stone), (244, 243, 238), grain)
    bridge_picture(road, 'sea_road_b', 'color', step=5)


def royal_bridge():
    """The king's bridge: rings of white marble with golden roses, and a red road like a carpet"""
    v, u = np.mgrid[0:N, 0:N] / N
    grain = noise(0.9)
    w = np.abs(v - 0.5) * 2
    rail = np.clip((w - 0.76) * 60, 0, 1)
    ring, bulge = np.zeros((N, N)), np.zeros((N, N))
    for shift in (0, 0.5):                                               # two rows of rings, one over the other
        x, y = ((u * 4 + shift) % 1 - 0.5) / 2, (v - 0.5) * 1.0
        r = np.abs(np.hypot(x, y) - (0.205 if shift else 0.215)) / 0.034
        bulge = np.maximum(bulge, np.sqrt(np.clip(1 - r ** 2, 0, 1)) * (1 if shift else 0.86))
        ring = np.maximum(ring, np.clip((1 - r) * 9 + 0.5, 0, 1))
    x, y = ((u * 8) % 1 - 0.5) / 4, v - 0.5
    r, a = np.hypot(x, y), np.arctan2(y, x)
    rose = np.clip((0.052 + 0.011 * np.cos(6 * a) - r) * 260, 0, 1)
    veins = np.exp(-(np.abs(noise(26) + 0.5 * noise(7)) / 0.05) ** 2)
    marble = np.array((238, 236, 232), float) * (1 + 0.01 * grain - 0.10 * veins + 0.02 * noise(20))[..., None]
    shade = (0.66 + 0.34 * bulge) * ring * (1 - rail) + rail
    groove = np.maximum(line_at(w, 0.79, 0.014), line_at(w, 0.9, 0.05) * 0)
    wall = marble * (np.maximum(shade, 0.17) * (1 - 0.3 * groove))[..., None]
    gilt = np.maximum(rose, line_at(w, 0.875, 0.045))
    gold = np.array((214, 160, 58), float) * (0.72 + 0.28 * np.clip(1 - r / 0.06, 0, 1) + 0.18 * (w > 0.8))[..., None]
    wall = wall * (1 - gilt[..., None]) + gold * gilt[..., None]
    bridge_picture(wall, 'royal_b', 'color', step=3, tall=512)
    height = 22 * bulge * (1 - rail) + 26 * rail - 5 * groove + 24 * np.sqrt(np.clip(1 - (r / 0.06) ** 2, 0, 1)) * rose + 3 * line_at(w, 0.875, 0.045)
    bridge_picture(normals(gaussian_filter(height, 1.3, mode='wrap')), 'royal_nm', 'normal', step=5, tall=512)

    tone = 1 + 0.06 * grain + 0.03 * noise(30)
    road = np.dstack((138 * tone, 34 * tone, 32 * tone))
    side = np.minimum(u, 1 - u)
    slab = np.clip((0.05 - side) * N + 0.5, 0, 1)
    gap = np.maximum(line_at((v * 12) % 1, 0.5, 0.03), line_at(side, 0.05, 0.004))
    pale = np.array((226, 222, 212), float) * (1 + 0.02 * grain - 0.4 * gap)[..., None]
    road = road * (1 - slab[..., None]) + pale * slab[..., None]
    road = paint(road, line_at(side, 0.066, 0.01), (222, 170, 66), grain)
    road = paint(road, dashes(u, v, 0.014), (238, 234, 226), grain)
    bridge_picture(road, 'royal_road_b', 'color', step=5)


def brick_bridge():
    """2 m of old red bricks"""
    fx, fy, tones, warm = edges_of(rng, 9, 24, np.array([0, 0.5]))
    away = np.minimum(fx * N / 9, fy * N / 24)
    brick = np.clip((away - 3) / 3, 0, 1)
    grain, rough = noise(1), noise(5)
    tone = 1 + 0.12 * tones + 0.05 * grain + 0.05 * rough + 0.06 * noise(60)
    clay = np.dstack((150 + 10 * warm, 66 + 5 * warm, 46 + 2 * warm)) * tone[..., None]
    lime = np.array((178, 168, 150), float) * (0.9 + 0.05 * grain + 0.06 * rough)[..., None]
    bridge_picture(clay * brick[..., None] + lime * (1 - brick[..., None]), 'brick_b', 'color', step=6)
    bridge_picture(normals(gaussian_filter(6 * brick + 1.2 * rough + 0.6 * tones, 0.9, mode='wrap')), 'brick_nm', 'normal', step=8)


def timber_bridge():
    """Boards 2 m long and wide for walls and beams, and a road of planks"""
    v, u = np.mgrid[0:N, 0:N] / N
    grain, wide, fine = streaks(2.2, 70), streaks(9, 160), streaks(0.8, 24)
    fx, fy, tones, warm = edges_of(rng, 1, 8, np.array([0.13, 0.62, 0.35, 0.87, 0.02, 0.5, 0.24, 0.74]))
    gap = np.clip((np.minimum(fx * N, fy * N / 8) - 1.5) / 3, 0, 1)
    shift = np.array([0.13, 0.62, 0.35, 0.87, 0.02, 0.5, 0.24, 0.74])[np.floor(v * 8).astype(int)]
    nail = np.zeros((N, N))
    for off in (0.02, 0.98):
        for at in (0.25, 0.75):
            nail = np.maximum(nail, np.clip(1 - np.hypot(((u + shift) % 1 - off) * N, ((v * 8) % 1 - at) * N / 8) / 6, 0, 1) > 0.15)
    tone = (1 + 0.11 * tones + 0.10 * grain + 0.07 * wide + 0.035 * fine) * (0.3 + 0.7 * gap)
    wood = np.dstack((156 + 7 * warm, 106 + 3 * warm, 62 + warm)) * tone[..., None] * (1 - 0.6 * nail)[..., None]
    bridge_picture(wood, 'wood_b', 'color', step=6)
    bridge_picture(normals(gaussian_filter(8 * gap + 1.3 * grain + 0.5 * fine, 0.9, mode='wrap')), 'wood_nm', 'normal', step=8)

    grain, fine = streaks(1.2, 60), streaks(0.7, 14)
    fx, fy, tones, warm = edges_of(rng, 1, 48, np.zeros(1))
    gap = np.clip((fy * N / 48 - 0.8) / 1.8, 0, 1)
    worn = sum(np.exp(-((u - m) / 0.06) ** 2) for m in (0.22, 0.4, 0.6, 0.78))
    bolt = np.max([line_at(u, m, 0.006) for m in (0.03, 0.27, 0.5, 0.73, 0.97)], axis=0) * (np.abs((v * 48) % 1 - 0.5) < 0.12)
    tone = (1 + 0.13 * tones + 0.09 * grain + 0.04 * fine + 0.07 * worn) * (0.28 + 0.72 * gap)
    road = np.dstack((146 + 6 * warm, 112 + 3 * warm, 76 + warm)) * tone[..., None] * (1 - 0.55 * bolt)[..., None]
    bridge_picture(road, 'plank_b', 'color', step=6)
    bridge_picture(normals(gaussian_filter(5 * gap + 0.8 * grain, 0.7, mode='wrap')), 'plank_nm', 'normal', step=8)


def night_bridge():
    """The bridge of light: white slabs cut like a diamond, and a black road with lines as blue as the lamps"""
    v, u = np.mgrid[0:N, 0:N] / N
    grain = noise(0.8)
    x, y = (u * 4) % 1, np.abs(v - 0.5) * 2
    k = np.floor(u * 4).astype(int) % 2
    up = np.where(k, x, 1 - x) > y                                       # triangles, each side lit in another way
    tone = np.where(up, 0.98 - 0.10 * k, 0.86 + 0.08 * k)
    joint = np.minimum(np.abs(np.where(k, x, 1 - x) - y) / 1.8 * N / 4, np.minimum(x, 1 - x) * N / 4)
    tone = tone * (1 - 0.35 * np.clip(2.6 - joint, 0, 1))
    tone = np.where(y > 0.9, 0.95, tone)
    bridge_picture(np.array((226, 231, 236), float) * tone[..., None], 'tech_b', 'color', 512, step=2, tall=256)

    side = np.minimum(u, 1 - u)
    tone = 31 + 5 * grain + 2 * noise(30)
    road = np.dstack((tone, tone * 1.04, tone * 1.14))
    road = paint(road, line_at(side, 0.05, 0.016), (40, 200, 236), grain)
    road = paint(road, line_at(side, 0.075, 0.006), (190, 90, 240), grain)
    road = paint(road, dashes(u, v, 0.014), (226, 240, 246), grain)
    bridge_picture(road, 'night_road_b', 'color', step=4)


def garden_bridge():
    """The bridge of a Japanese garden: a red frame round a paper wall, and a path of grey stones with moss between them"""
    v, u = np.mgrid[0:N, 0:N] / N
    grain = noise(0.9)
    x, w = u * 2, np.abs(v - 0.5) * 2                                    # metres, and 0 in the middle, 1 at the rail and the foot
    post = np.clip((0.07 - np.minimum(x % 1, 1 - x % 1)) * N / 2 + 0.5, 0, 1)
    beam = np.clip((w - 0.7) * N / 2 + 0.5, 0, 1)
    fx, fy = (x * 6) % 1, (v * 5) % 1                                    # slim bars before the paper
    bars = np.maximum(line_at(np.minimum(fx, 1 - fx) / 6, 0, 0.018), line_at(np.minimum(fy, 1 - fy) / 5, 0, 0.018))
    paper = np.array((240, 226, 192), float) * (1 + 0.012 * grain + 0.03 * noise(24))[..., None]
    wall = paint(paper, bars, (112, 26, 18), grain)
    frame = np.maximum(post, beam)
    lacquer = np.array((190, 36, 22), float) * (1 + 0.015 * grain + 0.03 * noise(30))[..., None]
    wall = wall * (1 - frame[..., None]) + lacquer * frame[..., None]
    wall = paint(wall, line_at(w, 0.735, 0.03) * (1 - post), (216, 168, 70), grain)
    bridge_picture(wall, 'lattice_b', 'color', step=3, tall=512)
    height = 12 * frame + 4 * bars * (1 - frame) - 3 * line_at(w, 0.735, 0.03)
    bridge_picture(normals(gaussian_filter(height, 1.6, mode='wrap')), 'lattice_nm', 'normal', step=5, tall=512)

    fx, fy, tones, warm = edges_of(rng, 6, 12, np.array([0, 0.42, 0.18, 0.7, 0.3, 0.55]))
    wobble = 1.8 * noise(9)
    away = np.minimum(fx * N / 6, fy * N / 12) + wobble
    slab = np.clip((away - 5) / 3, 0, 1)
    rough = noise(4)
    tone = (128 + 11 * tones + 5 * rough + 4 * grain + 5 * noise(40))
    road = np.dstack((tone + 2 * warm, tone, tone - 3 - 2 * warm))
    moss = np.dstack((82 + 9 * rough, 108 + 10 * rough, 48 + 5 * rough)) * (0.9 + 0.1 * grain)[..., None]
    road = road * slab[..., None] + moss * (1 - slab[..., None])
    bridge_picture(road, 'slab_b', 'color', step=5)
    bridge_picture(normals(gaussian_filter(5 * slab + 0.9 * rough, 1, mode='wrap')), 'slab_nm', 'normal', step=8)


def icon():
    img = Image.new('RGB', (500, 240), (112, 178, 222))
    d = ImageDraw.Draw(img)
    d.ellipse((370, 24, 450, 104), fill=(252, 214, 84))
    d.ellipse((-160, 130, 360, 420), fill=(120, 160, 62))
    d.ellipse((180, 150, 700, 440), fill=(92, 134, 48))
    img.resize((250, 120), Image.LANCZOS).save(MOD / 'ui/modules/apps/EndlessSummer/app.png')


if __name__ == '__main__':
    for folder in (TERRAIN, GRASS, TRACKS, ROADS, WATER, AUTUMN, BRIDGE):
        folder.mkdir(parents=True, exist_ok=True)
    terrain()
    grass()
    tracks()
    icon()
    roads()
    water()
    lava()
    autumn()
    bridge()
