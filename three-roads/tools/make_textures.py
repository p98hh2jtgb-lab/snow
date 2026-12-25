"""Makes the pictures that are drawn, not photographed: the beach ball, the tiles of the panel
and its icon. Needs pillow: python3 tools/make_textures.py"""
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
ART = ROOT / 'mod/art/threeRoads'
UI = ROOT / 'mod/ui/modules/apps/ThreeRoads'

# The beach ball: coloured panels round it, white between them
w, h = 256, 128
img = Image.new('RGB', (w, h), (245, 245, 245))
d = ImageDraw.Draw(img)
colours = [(214, 40, 40), (240, 240, 240), (36, 90, 200), (240, 240, 240),
           (240, 190, 30), (240, 240, 240), (40, 160, 90), (240, 240, 240)]
for i, c in enumerate(colours):
    d.rectangle([i * w // len(colours), 0, (i + 1) * w // len(colours), h], fill=c)
img.save(ART / 'threeRoads_ball_b.color.png')

def tile(name, ball, colour, gap):
    img = Image.new('RGB', (180, 120), (30, 34, 40))
    d = ImageDraw.Draw(img)
    # a road that grows narrower towards the top, and a ball on it
    d.polygon([(20, 120), (160, 120), (110, 20), (70, 20)], fill=(64, 66, 70))
    d.line([(90, 120), (90, 110)], fill=(230, 230, 230), width=4)
    d.line([(90, 95), (90, 86)], fill=(230, 230, 230), width=4)
    d.line([(90, 72), (90, 64)], fill=(230, 230, 230), width=3)
    d.line([(90, 53), (90, 46)], fill=(230, 230, 230), width=3)
    d.line([(90, 37), (90, 32)], fill=(230, 230, 230), width=2)
    cx, cy, r = 90, 120 - ball - 4, ball
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=colour, outline=(245, 245, 245), width=3)
    for k in (-0.5, 0, 0.5):
        d.arc([cx - r, cy - r, cx + r, cy + r], 90 + k * 60, 90 + k * 60 + 60, fill=(245, 245, 245), width=2)
    d.rectangle([0, 0, 179, 119], outline=colour, width=4)
    img.save(UI / name, quality=88)

tile('level_1.jpg', 14, (86, 180, 90), 0)
tile('level_2.jpg', 22, (235, 180, 50), 0)
tile('level_3.jpg', 32, (225, 70, 60), 0)

# The icon of the app: a road and a ball rolling after it
img = Image.new('RGBA', (64, 64), (0, 0, 0, 0))
d = ImageDraw.Draw(img)
d.polygon([(6, 62), (58, 62), (42, 8), (22, 8)], fill=(70, 72, 78, 255))
for y, half in ((56, 3), (46, 2.5), (37, 2), (29, 1.6), (22, 1.2), (16, 1)):
    d.rectangle([32 - half, y - 4, 32 + half, y], fill=(240, 240, 240, 255))
d.ellipse([20, 30, 44, 54], fill=(214, 40, 40, 255), outline=(245, 245, 245, 255), width=3)
d.arc([20, 30, 44, 54], 100, 160, fill=(245, 245, 245, 255), width=2)
d.arc([20, 30, 44, 54], 280, 340, fill=(245, 245, 245, 255), width=2)
img.save(UI / 'app.png')
print('textures made')
