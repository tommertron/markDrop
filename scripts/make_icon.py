"""Draws the markDrop icon: coefficiencies orange squircle, white bookmark ribbon with a Markdown '#'."""
import sys
from PIL import Image, ImageDraw, ImageFont
S = 1024
img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
d = ImageDraw.Draw(img)
m = 100
d.rounded_rectangle([m, m, S - m, S - m], radius=185, fill=(255, 100, 16, 255))
# ribbon
l, r, t, b = 340, 684, 230, 800
d.polygon([(l, t), (r, t), (r, b), ((l + r) // 2, b - 150), (l, b)], fill=(255, 255, 255, 255))
try:
    f = ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial Bold.ttf", 230)
except OSError:
    f = ImageFont.load_default()
d.text(((l + r) // 2, 430), "#", font=f, fill=(255, 100, 16, 255), anchor="mm")
img.save(sys.argv[1])
