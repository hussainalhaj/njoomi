"""Generates binary assets in CI so the repository stays text-only.

* Tajawal font (SIL OFL) from the npm package @fontsource/tajawal: Arabic and
  Latin WOFF2 subsets are merged and converted to TTF (Flutter needs TTF/OTF).
* App icon, adaptive-icon foreground and splash image (emerald + gold star).

Run from the project root:  python tool/gen_assets.py
Requires: npm, pip install fonttools brotli pillow
"""
import glob
import math
import os
import subprocess
import tarfile
import tempfile

from fontTools import merge
from fontTools.ttLib import TTFont
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FONTS = os.path.join(ROOT, 'assets', 'fonts')
ICONS = os.path.join(ROOT, 'assets', 'icon')


def fonts():
    os.makedirs(FONTS, exist_ok=True)
    tmp = tempfile.mkdtemp()
    subprocess.run(['npm', 'pack', '@fontsource/tajawal@5', '--silent'], cwd=tmp, check=True)
    tgz = glob.glob(os.path.join(tmp, '*.tgz'))[0]
    with tarfile.open(tgz) as t:
        t.extractall(tmp, filter='data')
    files = os.path.join(tmp, 'package', 'files')
    for weight, name in [(400, 'Regular'), (500, 'Medium'), (700, 'Bold'), (800, 'ExtraBold')]:
        parts = []
        for subset, w in [('arabic', weight), ('latin', 700 if weight >= 700 else 400)]:
            f = TTFont(os.path.join(files, f'tajawal-{subset}-{w}-normal.woff2'))
            f.flavor = None
            p = os.path.join(tmp, f'{subset}-{weight}.ttf')
            f.save(p)
            parts.append(p)
        merge.Merger().merge(parts).save(os.path.join(FONTS, f'Tajawal-{name}.ttf'))
    lic = os.path.join(tmp, 'package', 'LICENSE')
    if os.path.exists(lic):
        with open(lic, encoding='utf-8') as s, open(os.path.join(FONTS, 'OFL.txt'), 'w', encoding='utf-8') as d:
            d.write(s.read())
    print('fonts ok:', sorted(os.listdir(FONTS)))


def star(cx, cy, outer, inner):
    pts = []
    for i in range(10):
        a = -math.pi / 2 + i * math.pi / 5
        r = outer if i % 2 == 0 else inner
        pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


def icons():
    os.makedirs(ICONS, exist_ok=True)
    emerald, gold = (18, 107, 89, 255), (255, 211, 106, 255)
    s = 1024
    im = Image.new('RGBA', (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.rounded_rectangle([0, 0, s, s], radius=230, fill=emerald)
    d.polygon(star(s / 2, s / 2 + 20, 380, 165), fill=gold)
    d.ellipse([s / 2 + 150, 220, s / 2 + 230, 300], fill=(255, 255, 255, 230))
    im.save(os.path.join(ICONS, 'icon.png'))
    fg = Image.new('RGBA', (s, s), (0, 0, 0, 0))
    ImageDraw.Draw(fg).polygon(star(s / 2, s / 2 + 15, 270, 118), fill=gold)
    fg.save(os.path.join(ICONS, 'icon_foreground.png'))
    sp = Image.new('RGBA', (512, 512), (0, 0, 0, 0))
    d = ImageDraw.Draw(sp)
    d.rounded_rectangle([56, 56, 456, 456], radius=110, fill=emerald)
    d.polygon(star(256, 266, 160, 70), fill=gold)
    sp.save(os.path.join(ICONS, 'splash.png'))
    print('icons ok')


if __name__ == '__main__':
    fonts()
    icons()
