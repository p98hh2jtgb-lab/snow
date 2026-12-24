"""Draws every texture of Endless Roads from scratch. Needs numpy, scipy and pillow.

Terrain colour = base + (macro - 0.5) + (detail - 0.5), so the base holds the colour
and macro/detail are grey. The engine wants one exact pixel size per map, hence the copies.
"""
from pathlib import Path
import math, random, shutil
import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy.ndimage import gaussian_filter
from scipy.spatial import cKDTree

MOD = Path(__file__).resolve().parent.parent / 'mod'
ART = MOD / 'art/endlessRoads'
TERRAIN, ROADS, BRIDGE, JUMP, CITY = (ART / name for name in ('terrain', 'roads', 'bridge', 'jump', 'city'))
APP = MOD / 'ui/modules/apps/EndlessRoads'
PHOTOS = Path(__file__).resolve().parent / 'photos'
SUMMER = MOD.parent.parent / 'endless-summer/mod/art/endlessSummer'  # the lava, the grass and the soft shades of the ground are the same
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


def normals(h):
    """Normal map of a tileable height field, in pixels"""
    dx = (np.roll(h, 1, 1) - np.roll(h, -1, 1)) / 2
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) / 2
    n = np.dstack((dx, dy, np.ones_like(dx)))
    return n / np.linalg.norm(n, axis=2, keepdims=True) * 127.5 + 127.5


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
ROAD_LOOKS = {'asphalt': ((78, 78, 80), (66, 67, 70)), 'gravel': ((122, 117, 106), (104, 99, 89)), 'soil': ((74, 55, 38), (92, 71, 48)),
              'black': ((38, 39, 43), (30, 31, 35)), 'worn': ((132, 129, 122), (106, 104, 100)), 'red': ((128, 60, 46), (104, 48, 39))}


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


# The jump: one picture with the sides of trains and lorries, one with signs, and lava --------------

CELL_W, CELL_H = 1024, 256  # pixels of one side in the picture, drawn twice as big


class Side:
    """The side of a wagon, `long` x `high` metres. Drawn in metres from the lower left corner: the colours, and how far things stick out"""
    def __init__(self, long, high, colour):
        self.kx, self.ky, self.high = 2 * CELL_W / long, 2 * CELL_H / high, high
        self.long = long
        self.img = Image.new('RGB', (2 * CELL_W, 2 * CELL_H), colour)
        self.rise = Image.new('L', (2 * CELL_W, 2 * CELL_H), 100)
        self.d, self.h = ImageDraw.Draw(self.img), ImageDraw.Draw(self.rise)

    def at(self, x, y):
        return x * self.kx, (self.high - y) * self.ky

    def box(self, x0, y0, x1, y1, colour=None, rise=None, round_=0):
        a, b = self.at(x0, y1), self.at(x1, y0)
        for draw, fill in ((self.d, colour), (self.h, rise)):
            if fill is not None:
                draw.rounded_rectangle((*a, *b), round_ * self.kx, fill=fill)

    def window(self, x0, y0, x1, y1, frame=(26, 28, 30)):
        self.box(x0 - 0.05, y0 - 0.05, x1 + 0.05, y1 + 0.05, frame, 112, 0.08)
        self.box(x0, y0, x1, y1, (44, 58, 70), 88, 0.05)
        a, b = self.at(x0 + (x1 - x0) * 0.1, y1 - 0.06), self.at(x0 + (x1 - x0) * 0.42, y0 + 0.06)
        self.d.polygon([(a[0], b[1]), (a[0] + (b[0] - a[0]) * 0.5, a[1]), (b[0], a[1]), (a[0] + (b[0] - a[0]) * 0.55, b[1])], fill=(84, 104, 118))

    def ribs(self, x0, y0, x1, y1, pitch, share=0.5, low=70, high=130, tint=0.9):
        """Pressed steel: upright ribs"""
        x = x0
        while x < x1 - 0.01:
            e = min(x1, x + pitch * share)
            self.box(x, y0, e, y1, None, high)
            self.box(e, y0, min(x1, x + pitch), y1, None, low)
            a, b = self.at(e, y1), self.at(min(x1, x + pitch), y0)
            if b[0] - a[0] >= 1:
                patch = self.img.crop((int(a[0]), int(a[1]), int(b[0]) + 1, int(b[1]) + 1)).point(lambda c: int(c * tint))
                self.img.paste(patch, (int(a[0]), int(a[1])))
            x += pitch

    def louvres(self, x0, y0, x1, y1, colour=(34, 36, 38)):
        self.box(x0, y0, x1, y1, colour, 80)
        y = y0 + 0.04
        while y < y1 - 0.05:
            self.box(x0 + 0.05, y, x1 - 0.05, y + 0.045, tuple(int(c * 1.7) for c in colour), 118)
            y += 0.1

    def text(self, x, y, size, text, colour, stretch=1.0):
        """`size` metres high, its lower left corner at (x, y)"""
        words(self.img, text, *self.at(x, y + size), size * self.ky, colour, self.kx / self.ky * stretch)

    def door(self, x0, y0, x1, y1, colour):
        self.box(x0, y0, x1, y1, tuple(int(c * 0.55) for c in colour), 84)
        self.box(x0 + 0.04, y0 + 0.04, x1 - 0.04, y1 - 0.04, colour, 108)

    def rivets(self, x0, x1, y, pitch=0.25):
        x = x0
        while x < x1:
            self.box(x - 0.018, y - 0.018, x + 0.018, y + 0.018, None, 150)
            x += pitch

    def dirt(self, amount=1.0):
        """Rust and dust from below, streaks from above"""
        a = np.asarray(self.img, float)
        h, w = a.shape[:2]
        rough = gaussian_filter(rng.standard_normal((h, w)), (9, 5))
        rough /= rough.std()
        streak = gaussian_filter(rng.standard_normal((h, w)), (90, 2.2))
        streak /= streak.std()
        y = np.linspace(0, 1, h)[:, None]
        grime = np.clip(0.55 * np.clip((y - 0.62) / 0.38, 0, 1) ** 1.6 + 0.07 * rough + 0.08 * np.clip(streak, 0, 3) * (1 - 0.5 * y), 0, 0.75) * amount
        a = a * (1 - grime[..., None]) + np.array((92, 72, 54), float) * grime[..., None]
        a *= (1 + 0.012 * rng.standard_normal((h, w)))[..., None]
        self.img = Image.fromarray(np.clip(a + 0.5, 0, 255).astype(np.uint8))
        return self


def words(img, text, x, y, high, colour, stretch=1.0, bold=0.035):
    """Letters `high` pixels tall, their upper left corner at (x, y)"""
    font = ImageFont.load_default(200)
    x0, y0, x1, y1 = font.getbbox(text, stroke_width=int(200 * bold))
    mask = Image.new('L', (int(x1 - x0), int(y1 - y0)))
    ImageDraw.Draw(mask).text((-x0, -y0), text, 255, font, stroke_width=int(200 * bold))
    wide = max(1, int((x1 - x0) * high / (y1 - y0) * stretch))
    mask = mask.resize((wide, max(1, int(high))), Image.LANCZOS)
    img.paste(Image.new('RGB', mask.size, colour), (int(x), int(y)), mask)
    return wide


def loco(colour, stripe, number):
    s = Side(15, 3.3, colour)
    s.box(0, 0, 15, 0.42, (30, 32, 34), 112)
    s.box(0, 0.42, 15, 0.5, stripe, 104)
    s.box(0, 1.05, 15, 1.5, stripe, 100)
    s.box(0, 3.12, 15, 3.3, (52, 54, 56), 120)
    for x in (4.1, 5.9, 7.7, 9.5):
        s.louvres(x, 1.72, x + 1.35, 2.82)
    for x in (0.75, 13.25):
        s.window(x, 1.85, x + 1.0, 2.75)
    for x in (2.15, 12.05):
        s.door(x, 0.5, x + 0.8, 2.85, colour)
        s.box(x, 1.05, x + 0.8, 1.5, stripe, 108)
        s.window(x + 0.17, 1.95, x + 0.63, 2.65)
        s.box(x - 0.12, 0.7, x - 0.07, 2.4, (210, 206, 196), 170)
        s.box(x + 0.87, 0.7, x + 0.92, 2.4, (210, 206, 196), 170)
    for x in (3.5, 7.45, 11.4):
        s.rivets(x, x + 0.01, 1.0)
        s.box(x, 0.5, x + 0.03, 3.12, tuple(int(c * 0.6) for c in colour), 78)
    s.text(6.2, 1.09, 0.36, number, colour)
    s.rivets(0.2, 14.9, 3.05)
    return s.dirt(0.8)


def ends():
    """Four faces of 2.9 x 3.3 m: the front of each engine, and the end of a wagon"""
    s = Side(12, 3.3, (60, 60, 62))
    for k, (colour, stripe) in enumerate((((176, 30, 26), (232, 226, 210)), ((28, 66, 128), (240, 196, 52)), ((40, 92, 60), (232, 226, 210)))):
        x = 3 * k
        s.box(x, 0, x + 3, 3.3, colour, 100)
        s.box(x, 0, x + 3, 0.42, (30, 32, 34), 112)
        s.box(x, 1.05, x + 3, 1.5, stripe, 100)
        s.box(x + 0.1, 0.42, x + 2.9, 0.95, (236, 190, 40), 104)      # a warning in yellow and black
        for i in range(8):
            a, b = s.at(x + 0.1 + i * 0.36, 0.95), s.at(x + 0.28 + i * 0.36, 0.42)
            s.d.polygon([(a[0] + 30, a[1]), (b[0] + 30, a[1]), (b[0], b[1]), (a[0], b[1])], fill=(24, 24, 26))
        s.box(x + 2.9, 0, x + 3, 3.3, colour)
        s.window(x + 0.3, 1.85, x + 1.4, 2.8)
        s.window(x + 1.6, 1.85, x + 2.7, 2.8)
        for lamp in (0.5, 2.5):
            c = s.at(x + lamp, 1.27)
            for r, tone in ((0.2, (40, 42, 44)), (0.15, (255, 246, 214))):
                s.d.ellipse((c[0] - r * s.kx, c[1] - r * s.ky, c[0] + r * s.kx, c[1] + r * s.ky), fill=tone)
    s.box(9, 0, 12, 3.3, (74, 58, 50), 100)
    s.ribs(9.1, 0.3, 11.9, 3.1, 0.4, 0.5)
    s.box(9.0, 0, 12, 0.25, (34, 34, 36), 120)
    s.box(9.0, 3.1, 12, 3.3, (50, 42, 38), 120)
    return s.dirt(0.7)


def box_car(colour, text, pale):
    s = Side(12.5, 2.9, colour)
    s.ribs(0.1, 0.18, 12.4, 2.72, 0.42, 0.22, 92, 150, 1.0)
    s.box(4.6, 0.18, 7.9, 2.72, tuple(int(c * 0.88) for c in colour), 118)
    s.ribs(4.7, 0.25, 7.8, 2.62, 0.62, 0.86, 90, 128, 0.72)
    s.box(4.4, 2.66, 10.6, 2.76, (46, 46, 48), 170)                   # the rail of the door
    s.box(4.4, 0.12, 10.6, 0.2, (46, 46, 48), 170)
    s.box(7.55, 1.0, 7.65, 1.7, (206, 200, 186), 175)
    s.box(0, 0, 12.5, 0.12, (40, 36, 34), 126)
    s.box(0, 2.78, 12.5, 2.9, tuple(int(c * 0.7) for c in colour), 130)
    s.text(0.9, 1.3, 0.62, text, pale, 0.9)
    s.text(9.0, 0.5, 0.24, 'ES 48 217', pale)
    s.text(9.0, 1.6, 0.2, 'MAX 62 t', pale)
    return s.dirt()


def container(colour, text, pale):
    s = Side(12.2, 2.6, colour)
    s.ribs(0.14, 0.16, 12.06, 2.46, 0.275, 0.5, 66, 134, 0.86)
    s.box(0, 0, 12.2, 0.16, tuple(int(c * 0.8) for c in colour), 150)
    s.box(0, 2.46, 12.2, 2.6, tuple(int(c * 0.85) for c in colour), 150)
    for x in (0, 12.06):
        s.box(x, 0, x + 0.14, 2.6, tuple(int(c * 0.8) for c in colour), 150)
        for y in (0, 2.46):
            s.box(x, y, x + 0.14, y + 0.14, (54, 54, 56), 165)
    s.text(2.4, 0.78, 1.02, text, pale, 0.95)
    s.text(10.0, 2.05, 0.2, 'ESMU 607', pale)
    return s.dirt(0.85)


def tank(colour, band, text):
    s = Side(11.6, 4.0, colour)                                       # from the bottom over the side to the top
    for x in (0.1, 2.9, 5.7, 8.5, 11.3):
        s.box(x, 0, x + 0.16, 4, tuple(int(c * 0.82) for c in colour), 128)
    s.box(0, 1.5, 11.6, 2.0, band, 101)
    s.text(3.3, 2.16, 0.62, text, band, 1.0)
    for x, tone in ((9.0, (230, 120, 20)), (9.7, (240, 240, 236))):   # signs for dangerous goods
        s.box(x, 0.95, x + 0.55, 1.4, (20, 20, 20), 108)
        s.box(x + 0.04, 0.98, x + 0.51, 1.37, tone, 108)
    s.rivets(0.2, 11.5, 0.5)
    s.rivets(0.2, 11.5, 3.6)
    return s.dirt(0.9)


def hopper(colour):
    s = Side(12.5, 2.3, colour)
    s.ribs(0.05, 0.1, 12.45, 2.1, 1.03, 0.14, 92, 165, 1.0)
    s.box(0, 2.1, 12.5, 2.3, tuple(int(c * 0.8) for c in colour), 160)
    s.box(0, 0, 12.5, 0.1, (40, 38, 36), 150)
    s.text(4.3, 0.8, 0.7, 'COAL', (214, 206, 190), 0.95)
    return s.dirt(1.3)


def coach(colour, lower):
    s = Side(14, 2.9, colour)
    s.box(0, 0, 14, 1.0, lower, 100)
    s.box(0, 1.0, 14, 1.08, (226, 184, 74), 108)
    s.box(0, 2.62, 14, 2.9, tuple(int(c * 0.8) for c in colour), 112)
    for i in range(7):
        s.window(2.05 + i * 1.45, 1.25, 3.2 + i * 1.45, 2.25)
    for x in (0.45, 12.6):
        s.door(x, 0.06, x + 0.95, 2.5, lower)
        s.window(x + 0.22, 1.3, x + 0.73, 2.25)
        s.box(x - 0.1, 0.5, x - 0.05, 1.8, (226, 184, 74), 170)
    s.text(5.6, 0.36, 0.34, 'SUMMER EXPRESS', (232, 210, 150), 0.95)
    s.rivets(0.2, 13.9, 2.7)
    return s.dirt(0.5)


def lorry():
    """2.4 m of the side of the cab, its front, the doors of the trailer, and the front of the trailer"""
    s = Side(12, 3.0, (206, 208, 208))
    paint_ = (222, 222, 218)
    s.box(0, 0, 3, 3, paint_, 100)                                    # the side: the front is on the right
    s.box(0, 0, 3, 0.5, (40, 42, 44), 112)
    s.door(1.35, 0.5, 2.75, 2.45, paint_)
    s.window(1.55, 1.45, 2.65, 2.3)
    s.window(0.35, 1.6, 1.0, 2.2)
    s.box(1.45, 1.1, 1.7, 1.16, (50, 50, 52), 150)
    s.box(0, 0.86, 3, 1.02, (196, 34, 28), 101)
    s.box(3, 0, 6, 3, paint_, 100)                                    # the front
    s.box(3, 0, 6, 0.45, (40, 42, 44), 120)
    s.window(3.25, 1.6, 5.75, 2.5)
    s.louvres(3.7, 0.62, 5.3, 1.4)
    s.box(3, 0.86, 3.65, 1.02, (196, 34, 28), 101)
    s.box(5.35, 0.86, 6, 1.02, (196, 34, 28), 101)
    for x in (3.15, 5.35):
        s.box(x, 0.52, x + 0.5, 0.78, (255, 246, 214), 118, 0.05)
    s.box(6, 0, 9, 3, (188, 190, 190), 100)                           # the doors at the back
    for x in (6.08, 7.55):
        s.door(x, 0.15, x + 1.37, 2.85, (196, 198, 198))
    for x in (6.5, 7.2, 7.8, 8.5):
        s.box(x, 0.1, x + 0.05, 2.9, (110, 112, 114), 170)
    for x in (6.1, 8.6):
        s.box(x, 0.02, x + 0.3, 0.14, (206, 26, 20), 120)
    s.box(9, 0, 12, 3, (170, 172, 174), 100)
    s.ribs(9.1, 0.1, 11.9, 2.9, 0.35, 0.5)
    return s.dirt(0.5)


def jump_picture(cells, name, columns, step, relief=6.0):
    """Every cell twice, the second time upside down in the other half: so it stands the right way up, whichever way the engine counts v."""
    rows = math.ceil(len(cells) / columns)
    colour = np.zeros((rows * CELL_H, columns * CELL_W, 3))
    rise = np.full((rows * CELL_H, columns * CELL_W), 100.0)
    for i, s in enumerate(cells):
        y, x = i // columns * CELL_H, i % columns * CELL_W
        colour[y:y + CELL_H, x:x + CELL_W] = np.asarray(s.img.resize((CELL_W, CELL_H), Image.LANCZOS), float)
        rise[y:y + CELL_H, x:x + CELL_W] = np.asarray(s.rise.resize((CELL_W, CELL_H), Image.LANCZOS), float)
    colour, rise = np.concatenate((colour, colour[::-1])), np.concatenate((rise, rise[::-1]))
    colour = np.clip(np.round(colour / step) * step + 0.5, 0, 255).astype(np.uint8)
    Image.fromarray(colour, 'RGB').save(JUMP / f'es_jump_{name}_b.color.png', optimize=True)
    if relief:
        n = normals(rise / 100 * relief)
        Image.fromarray(np.clip(np.round(n / 4) * 4 + 0.5, 0, 255).astype(np.uint8), 'RGB').save(JUMP / f'es_jump_{name}_nm.normal.png', optimize=True)


def jump_signs():
    """Ten digits and M in one row, below it KM/H, START and an arrow"""
    size = 128
    img = Image.new('RGB', (16 * size, 4 * size), (22, 24, 28))
    d = ImageDraw.Draw(img)
    white, yellow = (244, 244, 238), (252, 196, 28)
    d.rectangle((0, 0, 16 * size, 2 * size), fill=yellow)
    for k, c in enumerate('0123456789M'):                              # 1 cell wide, 2 high, black on yellow
        font = ImageFont.load_default(200)
        x0, _, x1, _ = font.getbbox(c, stroke_width=8)
        stretch = min(1.0, 0.8 * size / ((x1 - x0) * 1.35 * size / 150))
        wide = words(Image.new('RGB', (1, 1)), c, 0, 0, 1.45 * size, white, stretch * 0.86)
        words(img, c, (k + 0.5) * size - wide / 2, 0.28 * size, 1.45 * size, (20, 20, 22), stretch * 0.86)
    wide = words(Image.new('RGB', (1, 1)), 'KM/H', 0, 0, 1.0 * size, white, 1.0)
    words(img, 'KM/H', 13.5 * size - wide / 2, 0.5 * size, 1.0 * size, (20, 20, 22), 1.0)
    for x, text, tone in ((0, 'START', white), (6, 'JUMP', yellow)):   # 6 cells wide, 2 high
        wide = words(Image.new('RGB', (1, 1)), text, 0, 0, 1.3 * size, white, 1.02)
        words(img, text, (x + 3) * size - wide / 2, 2.35 * size, 1.3 * size, tone, 1.02)
    d.rectangle((12 * size, 2 * size, 16 * size, 4 * size), fill=(204, 24, 20))
    for k in range(4):                                                 # arrows up the ramp
        x = (12 + k) * size
        d.polygon([(x + 0.12 * size, 3.7 * size), (x + 0.5 * size, 2.3 * size), (x + 0.88 * size, 3.7 * size), (x + 0.5 * size, 3.2 * size)], fill=white)
    a = np.asarray(img)
    Image.fromarray(np.concatenate((a, a[::-1])), 'RGB').quantize(64, dither=Image.Dither.NONE).convert('RGB').save(JUMP / 'es_jump_signs_b.color.png', optimize=True)


def jump_lava():
    """Dark plates of crust and what glows between them, 16 m wide"""
    crack = Image.open(SUMMER / 'water/es_lava_b.color.png').resize((N, N), Image.LANCZOS)
    a = np.asarray(crack, float)
    heat = np.clip(a[..., 3:] / 255, 0, 1)
    rough = noise(2) * 5 + noise(12) * 6
    crust = np.dstack((46 + rough, 22 + rough * 0.6, 16 + rough * 0.5)) + np.array((70, 14, 0), float) * np.clip(noise(40) * 0.5 + 0.5, 0, 1.4)[..., None]
    lava_ = crust * (1 - heat) + a[..., :3] * heat
    save = lambda arr, name: Image.fromarray(np.clip(np.round(arr / 3) * 3 + 0.5, 0, 255).astype(np.uint8), 'RGB').save(JUMP / name, optimize=True)
    save(lava_, 'es_jump_lava_b.color.png')
    save(a[..., :3] * heat ** 1.5, 'es_jump_lava_g.color.png')


def cracks(size, count, bend):
    """Distance to the next crack between `count` plates, in pixels, tileable, and a random number for each plate"""
    points = rng.random((count, 2)) * size
    y, x = np.mgrid[0:size, 0:size].astype(float)
    for sigma, much in ((40, bend), (9, bend * 0.3)):
        x, y = x + noise(sigma) * much, y + noise(sigma) * much
    near, which = cKDTree(points, boxsize=size).query(np.dstack((x % size, y % size)).reshape(-1, 2), k=2)
    return (near[:, 1] - near[:, 0]).reshape(size, size), rng.normal(0, 1, count)[which[:, 0]].reshape(size, size)


def jump_ground():
    """The hard terrain behind the jump: trodden earth with stones in it, and rock. Both 6 m wide"""
    global rng
    rng = np.random.default_rng(83)

    def save(colour, height, name, relief):
        colour = np.clip(np.round(colour / 3) * 3, 0, 255).astype(np.uint8)
        Image.fromarray(colour, 'RGB').save(JUMP / f'es_jump_{name}_b.color.png', optimize=True)
        n = np.round(normals(gaussian_filter(height, 0.8, mode='wrap') * relief) / 3) * 3
        Image.fromarray(np.clip(n, 0, 255).astype(np.uint8), 'RGB').save(JUMP / f'es_jump_{name}_nm.normal.png', optimize=True)

    lumps = 0.5 * noise(26) + 0.35 * noise(9) + 0.2 * noise(3)
    wet = np.clip(0.5 + 0.55 * noise(48), 0, 1)[..., None]
    earth = (np.array((139, 98, 66), float) * (1 - wet) + np.array((104, 72, 49), float) * wet) * (1 + 0.075 * lumps + 0.05 * noise(1.2))[..., None]
    height = lumps * 2.2
    y, x = np.mgrid[0:N, 0:N].astype(float)
    for count, small, big in ((900, 2.5, 5), (150, 6, 13)): # stones, mostly sunk in
        for px, py, r in zip(rng.random(count) * N, rng.random(count) * N, rng.uniform(small, big, count)):
            tone, a, flat = rng.uniform(0.75, 1.25), rng.uniform(0, math.pi), rng.uniform(0.6, 0.95)
            w = int(r) + 3
            ix, iy = np.arange(int(px) - w, int(px) + w + 1), np.arange(int(py) - w, int(py) + w + 1)
            dx, dy = np.meshgrid(ix - px, iy - py)
            u, v = dx * math.cos(a) + dy * math.sin(a), (dy * math.cos(a) - dx * math.sin(a)) / flat
            d = np.sqrt(u * u + v * v) / r * (1 + 0.12 * np.sin(np.arctan2(v, u) * 5 + a * 9))
            on = np.ix_(iy % N, ix % N)
            cover = np.clip((1 - d) * r / 1.5, 0, 1)
            round_ = np.sqrt(np.clip(1 - d * d, 0, 1))
            earth[on] = earth[on] * (1 - cover[..., None]) + np.array((158, 132, 108), float) * tone * (0.72 + 0.34 * round_)[..., None] * cover[..., None]
            earth[on] *= (1 - 0.35 * np.clip(1 - np.abs(d - 1.12) * 5, 0, 1) * (1 - cover))[..., None] # its shadow
            height[on] += round_ * r * 0.55 * cover
    save(earth, height, 'dirt', 0.55)

    big, plate = cracks(N, 26, 22)
    fine, chip = cracks(N, 240, 9)
    layers = np.sin((np.mgrid[0:N, 0:N][0] + 26 * noise(60) + 5 * noise(12)) / N * 2 * math.pi * 9) # beds of stone, one above the other
    dark = 0.42 * np.exp(-big / 5) + 0.22 * np.exp(-fine / 2.5)
    light = 1 + 0.08 * plate + 0.05 * chip + 0.07 * layers + 0.06 * noise(5) + 0.05 * noise(1.1)
    rust = np.clip(0.5 + 0.5 * noise(70), 0, 1)[..., None]
    rock = (np.array((156, 104, 74), float) * (1 - rust) + np.array((134, 108, 90), float) * rust) * (light * (1 - dark))[..., None]
    save(rock, 5 * (1 - np.exp(-big / 7)) + 2.2 * (1 - np.exp(-fine / 3.5)) + 1.6 * chip + 2 * layers + 1.2 * noise(4), 'rock', 0.6)


def jump_ruins():
    """What stands about on the hard ground and in the scenes: burnt rock with fire in its cracks, concrete, the signs of a closed road"""
    global rng
    rng = np.random.default_rng(97)

    def save(colour, name, step=3):
        Image.fromarray(np.clip(np.round(colour / step) * step, 0, 255).astype(np.uint8), 'RGB').save(JUMP / f'es_jump_{name}.color.png', optimize=True)

    def relief(height, name, much=0.6):
        n = np.round(normals(gaussian_filter(height, 0.8, mode='wrap') * much) / 3) * 3
        Image.fromarray(np.clip(n, 0, 255).astype(np.uint8), 'RGB').save(JUMP / f'es_jump_{name}_nm.normal.png', optimize=True)

    # burnt rock, 6 m wide. Not every crack glows
    big, plate = cracks(N, 22, 26)
    fine, chip = cracks(N, 260, 9)
    alive = np.clip(0.75 + 0.8 * noise(70), 0, 1)
    wide = 3.5 + 4.5 * alive
    heat = np.clip(1.25 - big / wide, 0, 1) * alive
    halo = np.exp(-big / 22) * alive
    light = 1 + 0.12 * plate + 0.08 * chip + 0.08 * noise(5) + 0.06 * noise(1.1)
    rock = np.array((58, 50, 46), float) * (light * (1 - 0.35 * np.exp(-fine / 2.5)))[..., None] + np.array((60, 15, 2), float) * halo[..., None]
    hot = np.array((255, 92, 10), float) * np.clip(heat * 1.6, 0, 1)[..., None] + np.array((0, 120, 40), float) * np.clip(heat * 2 - 0.9, 0, 1)[..., None]
    save(rock * (1 - np.clip(heat * 1.5, 0, 1))[..., None] + hot, 'crust_b')
    save(hot + np.array((62, 12, 0), float) * (halo * (1 - heat))[..., None], 'crust_g')
    relief(5 * (1 - np.exp(-big / 7)) + 2.2 * (1 - np.exp(-fine / 3.5)) + 1.6 * chip + 1.2 * noise(4), 'crust')

    # concrete, 4 m wide
    big, plate = cracks(N, 9, 30)
    stain = np.clip(0.5 + 0.5 * noise(60), 0, 1)[..., None]
    pits = np.clip(noise(1.6) - 1.9, 0, 1)
    grey = (np.array((168, 162, 150), float) * (1 - stain) + np.array((128, 120, 108), float) * stain) * (1 + 0.05 * noise(9) + 0.035 * noise(1) - 0.6 * pits - 0.5 * np.exp(-big / 1.6))[..., None]
    save(grey, 'concrete_b')

    # 1024 x 512: a board ROAD CLOSED above, red and white stripes below
    img = Image.new('RGB', (1024, 512), (244, 243, 238))
    d = ImageDraw.Draw(img)
    for k in range(-3, 18):
        d.polygon([(k * 128, 512), (k * 128 + 64, 512), (k * 128 + 64 + 128, 384), (k * 128 + 128, 384)], fill=(206, 26, 20))
    d.rectangle((0, 0, 1024, 384), fill=(206, 26, 20))
    d.rectangle((18, 18, 1006, 366), fill=(246, 245, 240))
    for text, top in (('ROAD', 44), ('CLOSED', 206)):
        wide = words(Image.new('RGB', (1, 1)), text, 0, 0, 134, 0, 1.12 if text == 'CLOSED' else 1.3)
        words(img, text, 512 - wide / 2, top, 134, (18, 18, 20), 1.12 if text == 'CLOSED' else 1.3)
    a = np.asarray(img)
    Image.fromarray(np.concatenate((a, a[::-1])), 'RGB').quantize(64, dither=Image.Dither.NONE).convert('RGB').save(JUMP / 'es_jump_closed_b.color.png', optimize=True)


def jump():
    global rng
    rng = np.random.default_rng(51)
    cream = (236, 230, 214)
    jump_picture([
        loco((176, 30, 26), (232, 226, 210), '48 217'), loco((28, 66, 128), (240, 196, 52), '218 06'),
        loco((40, 92, 60), (232, 226, 210), '232 11'), ends(),
        box_car((122, 58, 40), 'SUMMER', cream), box_car((104, 112, 116), 'CARGO', cream),
        container((26, 84, 148), 'ENDLESS', cream), container((178, 42, 32), 'SUMMER', cream),
        container((222, 158, 30), 'JUNGLE', (40, 40, 42)), container((44, 120, 78), 'LAGOON', cream),
        tank((198, 200, 200), (196, 40, 30), 'FLAMMABLE'), hopper((108, 84, 66)),
        coach((228, 216, 186), (122, 26, 34)), coach((222, 222, 214), (30, 78, 110)),
        container((214, 214, 208), 'BIG JUMP', (196, 34, 28)), lorry(),
    ], 'trains', 2, 6)
    jump_signs()
    jump_lava()
    jump_ground()
    jump_ruins()  # es_jump_comic_b and _o are drawn pictures, put together once and not made here


def road_details():
    """The close-up grain of old asphalt: cracks, some of them sealed with tar. 5 m wide"""
    global rng
    rng = np.random.default_rng(131)
    big, plate = cracks(N, 7, 60)
    fine, chip = cracks(N, 60, 14)
    fine = np.where(noise(80) > 0.35, fine, 99)  # not everywhere
    grain = noise(1.1) * 9 + noise(3) * 5
    tar = np.clip((9 - big) / 3, 0, 1) * (noise(110) > -0.2)
    grey = 132 + grain + 5 * plate - 62 * np.exp(-fine / 1.6)
    grey = grey * (1 - tar) + (62 + grain * 0.3) * tar
    grey = np.where((tar < 0.5) & (big < 2.2), 48, grey)
    save_sizes(np.repeat(np.clip(grey, 0, 255)[..., None], 3, 2), 'es_crack_b', 'color', (512, 1024, 2048))
    height = 1.5 * tar - 2.5 * np.exp(-fine / 1.6) + 0.25 * noise(1.1)
    save_sizes(normals(gaussian_filter(height, 0.7, mode='wrap') * 1.3), 'es_crack_nm', 'normal', (512, 1024, 2048))


def small_roads():
    """What the panel shows of each road"""
    detail = {'worn': 'es_crack'}
    for i, name in enumerate(ROAD_LOOKS):
        base_ = np.asarray(Image.open(TERRAIN / f'es_{name}_b_512.color.png').convert('RGB').crop((0, 0, 208, 124)), float)
        fine = np.asarray(Image.open(TERRAIN / f"{detail.get(name, 'es_stone')}_b_512.color.png").convert('L').resize((300, 300)).crop((0, 0, 208, 124)), float)
        img = Image.fromarray(np.clip(base_ * 1.12 + (fine - fine.mean())[..., None] * (0.55 if name != 'black' else 0.25), 0, 255).astype(np.uint8), 'RGB').resize((416, 248), Image.LANCZOS)
        d = ImageDraw.Draw(img)
        if name not in ('gravel', 'soil'):
            for x in range(-20, 416, 110):
                d.polygon([(x, 130), (x + 62, 130), (x + 66, 118), (x + 4, 118)], fill=(236, 232, 218))
        img.resize((208, 124), Image.LANCZOS).save(APP / f'road_{i + 1}.jpg', quality=84)


def photo(name, even=0.8):
    """A photograph of the ground, N x N, made tileable: its light is evened out, and its edges are hidden below its own middle"""
    a = np.asarray(Image.open(PHOTOS / f'{name}.jpg').convert('RGB').resize((N, N), Image.LANCZOS), float)
    light = gaussian_filter(a.mean(2), 150, mode='reflect')
    a = a * (1 + even * (light.mean() / light - 1))[..., None]
    y, x = (np.mgrid[0:N, 0:N] + 0.5) / N
    edge = np.minimum(np.minimum(x, 1 - x), np.minimum(y, 1 - y))
    show = np.clip((edge - 0.03 + 0.02 * noise(12)) / 0.09, 0, 1)
    show = (show * show * (3 - 2 * show))[..., None]
    return a * show + np.roll(a, (N // 2, N // 2), (0, 1)) * (1 - show)


def relief_of(picture, strength):
    """Its normal map: what is dark lies deep"""
    grey = picture.mean(2) if picture.ndim == 3 else picture
    high = gaussian_filter(grey, 1, mode='wrap') - gaussian_filter(grey, 24, mode='wrap')
    return normals(high / max(1e-6, high.std()) * strength)


def put(folder, name, colour, step=3, normal=None):
    """Writes a picture, in steps of a few shades so the file stays small. normal: its normal map"""
    save = lambda arr, file, by: Image.fromarray(np.clip(np.round(arr / by) * by, 0, 255).astype(np.uint8), 'RGB').save(folder / file, optimize=True)
    if colour is not None:
        save(colour, f'{name}_b.color.png', step)
    if normal is not None:
        save(normal, f'{name}_nm.normal.png', 3)


def jump_course():
    """The road after the jump: old cracked asphalt and worn paint, 8 m wide, and the barriers beside it, a red and a white one of 2 m"""
    global rng
    rng = np.random.default_rng(211)
    old = photo('asphalt_old')
    grey = old.mean(2, keepdims=True)
    road = (old * 0.35 + grey * 0.65) * 0.62 * (1 + 0.025 * noise(70) + 0.03 * noise(18))[..., None]
    deep = np.clip((gaussian_filter(grey[..., 0], 14, mode='wrap') - grey[..., 0]) / 46, 0, 1)  # the cracks
    road *= (1 - 0.55 * deep)[..., None]
    put(JUMP, 'es_jump_road', road, 3, relief_of(road, 0.62))
    left = np.clip(1.25 + 0.5 * noise(3) + 0.45 * noise(16) - 2.4 * deep, 0, 1)[..., None]  # of the paint
    put(JUMP, 'es_jump_line', road * (1 - left) + (np.array((214, 211, 200), float) * (0.9 + 0.1 * grey / grey.mean())) * left)

    high, wide = 512, 1024
    y, x = (np.mgrid[0:high, 0:wide] + 0.5) / high  # metres, y from the top
    grain = np.asarray(Image.fromarray(noise(1.2)).resize((wide, high)))
    blot = np.asarray(Image.fromarray(noise(20)).resize((wide, high)))
    u = x % 1
    def box(x0, y0, x1, y1, r):  # distance to a rounded box, below 0 inside
        dx, dy = np.abs(u - (x0 + x1) / 2) - (x1 - x0) / 2 + r, np.abs(y - (y0 + y1) / 2) - (y1 - y0) / 2 + r
        return np.hypot(np.maximum(dx, 0), np.maximum(dy, 0)) + np.minimum(np.maximum(dx, dy), 0) - r
    shade = np.ones_like(u)
    for x0 in (0.09, 0.39, 0.69):  # three panels pressed into the plastic
        d = box(x0, 0.22, x0 + 0.22, 0.68, 0.05)
        shade *= 1 - 0.13 * np.clip(0.5 - d / 0.02, 0, 1) - 0.22 * np.exp(-((d + 0.004) / 0.01) ** 2) * np.clip(0.95 - 2.2 * (y - 0.22), 0, 1) + 0.13 * np.exp(-((d + 0.004) / 0.01) ** 2) * np.clip(2.2 * (y - 0.22) - 0.05, 0, 1)
    foot = np.minimum(box(0.16, 0.88, 0.36, 1.05, 0.03), box(0.64, 0.88, 0.84, 1.05, 0.03))
    shade *= 1 - 0.85 * np.clip(0.5 - foot / 0.01, 0, 1)
    shade *= 1 - 0.3 * np.exp(-((y - 0.815) / 0.008) ** 2) - 0.25 * np.exp(-(np.minimum(u, 1 - u) / 0.012) ** 2)
    plastic = np.where((x < 1)[..., None], np.array((206, 32, 24), float), np.array((232, 230, 222), float))
    dirt = np.clip(0.16 + 0.75 * np.clip((y - 0.62) / 0.4, 0, 1) ** 2 + 0.12 * blot + 0.07 * grain, 0, 0.75)[..., None]
    scratch = np.clip(np.asarray(Image.fromarray(gaussian_filter(rng.standard_normal((N, N)), (0.7, 26), mode='wrap')).resize((wide, high))) * 30 - 2.1, 0, 1)[..., None]
    plastic = plastic * (1 - dirt * 0.62) + np.array((96, 84, 70), float) * dirt * 0.62
    plastic = plastic * (1 - 0.45 * scratch) + 60 * 0.45 * scratch
    put(JUMP, 'es_jump_barrier', plastic * (shade * (1 + 0.02 * grain))[..., None], 2)


def jump_tracks():
    """The two run-ups. A race track: fresh asphalt with white lines, 10.4 m wide, 12 m long, and its kerbs, 0.8 m by 4 m. And plates of steel, 12 m wide and long.
    And stripes, 3 m wide"""
    global rng
    rng = np.random.default_rng(141)
    y, x = (np.mgrid[0:N, 0:N] + 0.5) / N * 12  # metres
    grain, coarse = noise(0.8), noise(1.7)

    across = x / 12 * 10.4
    asphalt = np.array((46, 47, 50), float) * (1 + 0.10 * grain + 0.07 * coarse + 0.035 * noise(30))[..., None]
    asphalt += (np.clip(coarse - 1.7, 0, 1) * 34)[..., None]  # bright stones in it
    for wheel, much in ((3.35, 0.2), (4.85, 0.26), (5.55, 0.26), (7.05, 0.2)):  # rubber where they all drive
        asphalt *= (1 - much * np.exp(-((across - wheel - 0.05 * noise(120)) / 0.34) ** 2) * (1 + 0.12 * noise(40)))[..., None]
    white = np.array((236, 236, 231), float) * (1 + 0.02 * grain + 0.012 * coarse)[..., None]
    edge = np.clip((0.09 - np.minimum(np.abs(across - 0.28), np.abs(across - 10.12))) / 0.012 + 0.5, 0, 1)
    dash = np.clip((0.075 - np.abs(across - 5.2)) / 0.012 + 0.5, 0, 1) * np.clip((1.5 - np.abs(y % 6 - 3)) / 0.012 + 0.5, 0, 1)
    paint_ = np.maximum(edge, dash)[..., None]
    put(JUMP, 'es_jump_strip', asphalt * (1 - paint_) + white * paint_, 2, normals((0.32 * grain + 0.3 * coarse) * (1 - 0.6 * paint_[..., 0])))

    S = 512
    v, u = (np.mgrid[0:S, 0:S] + 0.5) / S  # u across, v along
    red = (np.clip((0.25 - np.abs(v - 0.25)) * 400 + 0.5, 0, 1))[..., None]
    wear = np.asarray(Image.fromarray(noise(9)).resize((S, S)))
    ridge = 1 - 0.16 * np.exp(-(((v * 40) % 1 - 0.5) / 0.12) ** 2)
    tyre = 1 - 0.32 * np.exp(-((u - 0.2 - 0.03 * wear) / 0.2) ** 2)
    kerb = (np.array((204, 24, 22), float) * red + np.array((238, 238, 234), float) * (1 - red)) * (ridge * tyre * (1 + 0.025 * wear))[..., None]
    put(JUMP, 'es_jump_kerb', kerb, 2)

    # steel plates of 3 m by 2 m with a pattern to hold the tyres, joined by welds and bolts, bright where the wheels go
    row = np.floor(y / 2)
    px, py = (x + 1.5 * (row % 2)) % 3, y % 2
    joint = np.minimum(np.minimum(px, 3 - px), np.minimum(py, 2 - py))
    plate = rng.normal(0, 1, (6, 4))[(row % 6).astype(int), (np.floor((x + 1.5 * (row % 2)) / 3) % 4).astype(int)]
    cell = 0.125
    gx, gy = np.floor(x / cell), np.floor(y / cell)
    turn = np.where((gx + gy) % 2 == 0, 1, -1)
    lx, ly = (x / cell) % 1 - 0.5, (y / cell) % 1 - 0.5
    a_, b_ = (lx + ly * turn) / 1.414, (ly - lx * turn) / 1.414
    lug = np.clip(1 - np.hypot(a_ / 0.44, b_ / 0.13), 0, 1) ** 0.5 * (joint > 0.09)
    bolt = np.hypot(np.minimum(px, 3 - px) - 0.17, np.minimum(np.abs(py - 0.2), np.minimum(np.abs(py - 1), np.abs(py - 1.8))))
    head = np.clip((0.045 - bolt) / 0.012, 0, 1)
    weld = np.exp(-(joint / 0.018) ** 2)
    rust = np.clip(noise(26) * 0.5 + noise(6) * 0.25 - 0.62, 0, 1) + 0.45 * np.exp(-(joint / 0.07) ** 2) * np.clip(0.5 + 0.6 * noise(12), 0, 1)
    shine = sum(np.exp(-((x - w) / 0.5) ** 2) for w in (2.2, 3.8, 5.25, 6.75, 8.2, 9.8))
    steel = np.array((112, 117, 122), float) * (1 + 0.05 * plate + 0.03 * grain + 0.05 * noise(40) + 0.16 * lug + 0.13 * shine + 0.2 * head)[..., None]
    rust = np.clip(rust * (1 - 0.6 * shine), 0, 0.8)[..., None]
    steel = steel * (1 - rust) + np.array((112, 66, 38), float) * (1 + 0.1 * coarse)[..., None] * rust
    steel *= (1 - 0.55 * weld - 0.35 * np.exp(-((bolt - 0.052) / 0.01) ** 2))[..., None]
    yellow = np.clip((0.12 - np.minimum(np.abs(x - 0.42), np.abs(x - 11.58))) / 0.015 + 0.5, 0, 1) * np.clip(1.2 + 0.7 * noise(4) - 0.5 * weld, 0, 1)
    steel = steel * (1 - yellow[..., None]) + np.array((236, 178, 30), float) * (1 + 0.1 * lug + 0.03 * grain)[..., None] * yellow[..., None]
    put(JUMP, 'es_jump_deck', steel, 3, normals(2.6 * lug + 3.5 * head - 2.2 * weld + 0.2 * grain))

    t = ((x + y) / 12 * 4) % 1
    edge = np.clip((0.25 - np.abs(t - 0.5)) * 90 + 0.5, 0, 1)[..., None]
    put(JUMP, 'es_jump_hazard', (np.array((244, 186, 24), float) * edge + np.array((30, 30, 32), float) * (1 - edge)) * (1 + 0.02 * noise(1.2) + 0.03 * noise(40))[..., None], 2)


def city():
    """Fronts of houses, 12 m wide and high, a row of shops of 16 m by 4 m, the street and its pavement"""
    global rng
    rng = np.random.default_rng(151)
    CITY.mkdir(parents=True, exist_ok=True)

    def save(img, name, colours=96):
        img.quantize(colours, dither=Image.Dither.NONE).convert('RGB').save(CITY / f'es_city_{name}_b.color.png', optimize=True)

    def rough(img, much):
        a = np.asarray(img, float)
        size = a.shape[0]
        n = np.asarray(Image.fromarray(noise(1.5)).resize((a.shape[1], size)))
        return Image.fromarray(np.clip(a * (1 + much * n)[..., None], 0, 255).astype(np.uint8), 'RGB')

    def panes(d, x, y, w, h, frame, tone, cols=2):
        d.rectangle((x, y, x + w, y + h), fill=frame)
        gap = 7
        cw = (w - gap * (cols + 1)) / cols
        for i in range(cols):
            k = rng.uniform(0.75, 1.3)
            d.rectangle((x + gap + i * (cw + gap), y + gap, x + gap + i * (cw + gap) + cw, y + h - gap), fill=tuple(int(min(255, c * k)) for c in tone))

    S = 1024
    img = Image.new('RGB', (S, S), (52, 62, 72))
    d = ImageDraw.Draw(img)
    for row in range(8):  # an office of glass: 6 panes across, half a floor each
        for col in range(6):
            k = rng.uniform(0.8, 1.2)
            dark = 0.5 if row % 2 else 1
            d.rectangle((col * S / 6 + 5, row * S / 8 + 4, (col + 1) * S / 6 - 5, (row + 1) * S / 8 - 4), fill=tuple(int(c * k * dark) for c in (92, 134, 160)))
    save(rough(img, 0.015), 'glass')

    img = Image.new('RGB', (S, S), (142, 72, 54))
    a = np.asarray(img, float).copy()
    y, x = np.mgrid[0:S, 0:S]
    brick = (y // 8 % 2 * 11 + x) // 22 * 31 + y // 8 * 17
    a *= (0.86 + 0.28 * rng.random(100000)[brick % 100000])[..., None]
    a[(y % 8 == 0) | ((y // 8 % 2 * 11 + x) % 22 == 0)] = (150, 128, 112)
    img = Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), 'RGB')
    d = ImageDraw.Draw(img)
    for row in range(4):
        for col in range(4):
            x0, y0 = (col + 0.5) * S / 4 - 62, (row + 0.5) * S / 4 - 78
            d.rectangle((x0 - 12, y0 - 16, x0 + 136, y0 + 172), fill=(214, 204, 184))
            panes(d, x0, y0, 124, 156, (238, 236, 228), (60, 74, 84))
    save(img, 'brick', 128)

    img = rough(Image.new('RGB', (S, S), (206, 192, 164)), 0.03)
    d = ImageDraw.Draw(img)
    for k in range(17):
        d.line((0, k * S / 16, S, k * S / 16), fill=(178, 164, 138), width=2)
    for row in range(4):
        d.rectangle((0, row * S / 4 - 9, S, row * S / 4 + 9), fill=(226, 214, 190))
        for col in range(3):
            x0, y0 = (col + 0.5) * S / 3 - 74, (row + 0.5) * S / 4 - 90
            d.rectangle((x0 - 16, y0 - 14, x0 + 164, y0 + 194), fill=(230, 220, 198))
            panes(d, x0, y0, 148, 180, (70, 62, 54), (72, 88, 98))
    d.rectangle((0, S - 9, S, S), fill=(226, 214, 190))
    save(img, 'stone')

    img = rough(Image.new('RGB', (S, S), (222, 224, 222)), 0.02)
    d = ImageDraw.Draw(img)
    for row in range(4):  # white floors with one long band of windows, some panels in a colour
        y0 = (row + 0.5) * S / 4 - 66
        d.rectangle((0, y0 - 8, S, y0 + 140), fill=(66, 70, 74))
        for col in range(8):
            k = rng.uniform(0.75, 1.25)
            d.rectangle((col * S / 8 + 5, y0, (col + 1) * S / 8 - 5, y0 + 132), fill=(232, 150, 52) if (row * 5 + col * 3) % 11 == 0 else tuple(int(c * k) for c in (84, 112, 128)))
    save(rough(img, 0.01), 'panel')

    img = Image.new('RGB', (2048, 512), (74, 70, 68))
    d = ImageDraw.Draw(img)
    for i, (text, colour, pale) in enumerate((('CAFE', (150, 34, 40), (248, 238, 214)), ('BOOKS', (28, 84, 82), (248, 238, 214)), ('PIZZA', (222, 160, 40), (52, 30, 22)), ('RECORDS', (52, 50, 96), (240, 232, 246)))):
        x0 = i * 512
        d.rectangle((x0 + 8, 0, x0 + 504, 116), fill=colour)
        wide = words(Image.new('RGB', (1, 1)), text, 0, 0, 66, 0, 1.15)
        words(img, text, x0 + 256 - wide / 2, 24, 66, pale, 1.15)
        d.rectangle((x0 + 20, 170, x0 + 330, 446), fill=(40, 40, 42))
        d.rectangle((x0 + 30, 180, x0 + 320, 436), fill=(214, 178, 116))  # what one sees of the shop inside
        for g in range(9):
            d.rectangle((x0 + 42 + g * 31, 330 - rng.integers(0, 60), x0 + 62 + g * 31, 436), fill=tuple(int(v) for v in rng.integers(60, 200, 3)))
        d.rectangle((x0 + 360, 160, x0 + 484, 512), fill=(40, 40, 42))
        d.rectangle((x0 + 372, 172, x0 + 472, 500), fill=(120, 146, 150))
        d.rectangle((x0 + 456, 320, x0 + 464, 370), fill=(230, 226, 210))
        for s in range(12):  # an awning
            d.rectangle((x0 + 8 + s * 41.33, 116, x0 + 8 + (s + 1) * 41.33, 160), fill=colour if s % 2 else (244, 240, 230))
        d.rectangle((x0 + 20, 446, x0 + 330, 512), fill=tuple(int(c * 0.7) for c in colour))
    save(img, 'shops', 128)

    y, x = (np.mgrid[0:N, 0:N] + 0.5) / N * 12
    grain = noise(1.1)
    street = np.array((62, 63, 66), float) * (1 + 0.09 * grain + 0.05 * noise(20))[..., None]
    street *= (1 - 0.12 * np.exp(-((np.abs(np.abs(x - 6) - 3) - 0.85) / 0.35) ** 2))[..., None]
    white = (np.abs(x - 0.3) < 0.07) | (np.abs(x - 11.7) < 0.07)
    yellow = (np.abs(np.abs(x - 6) - 0.14) < 0.06)
    street = np.where(white[..., None], np.array((222, 222, 216), float), street)
    street = np.where(yellow[..., None], np.array((226, 174, 44), float), street)
    save(Image.fromarray(np.clip(street, 0, 255).astype(np.uint8), 'RGB'), 'road')

    tile = np.array((176, 172, 164), float) * (1 + 0.03 * grain)[..., None]
    k = N // 8
    iy, ix = np.mgrid[0:N, 0:N]
    tile *= (0.93 + 0.14 * rng.random((8, 8))[iy // k, ix // k])[..., None]
    tile[(iy % k < 4) | (ix % k < 4)] = (128, 124, 118)
    save(Image.fromarray(np.clip(tile, 0, 255).astype(np.uint8), 'RGB').resize((512, 512), Image.LANCZOS), 'walk')


def icon():
    img = Image.new('RGB', (500, 240), (112, 178, 222))
    d = ImageDraw.Draw(img)
    for i, (x, w, h) in enumerate(((0, 60, 120), (66, 48, 160), (120, 70, 96), (380, 56, 150), (442, 58, 110))):
        d.rectangle((x, 200 - h, x + w, 200), fill=((86, 104, 124), (104, 120, 140), (74, 92, 112))[i % 3])
    d.rectangle((0, 196, 500, 240), fill=(58, 60, 66))
    d.polygon([(40, 240), (250, 240), (330, 150), (300, 142), (190, 196)], fill=(238, 104, 22))
    d.rectangle((346, 96, 430, 122), fill=(206, 30, 26))
    d.rectangle((364, 76, 414, 98), fill=(206, 30, 26))
    img.resize((250, 120), Image.LANCZOS).save(APP / 'app.png')


if __name__ == '__main__':
    for folder in (TERRAIN, ROADS, BRIDGE, JUMP, CITY):
        folder.mkdir(parents=True, exist_ok=True)
    roads()
    road_details()
    small_roads()
    bridge()
    jump()
    jump_tracks()
    jump_course()
    city()
    icon()
    for path in (SUMMER / 'terrain').glob('es_macro_*'):
        shutil.copy(path, TERRAIN)
    shutil.copy(SUMMER / 'terrain/es_lush_b_1024.color.png', JUMP / 'es_jump_grass_b.color.png')
    shutil.copy(SUMMER / 'terrain/es_detail_nm_1024.normal.png', JUMP / 'es_jump_grass_nm.normal.png')
