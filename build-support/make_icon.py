from PIL import Image, ImageDraw, ImageFilter, ImageFont
import math, os

S = 1024
canvas = Image.new("RGBA", (S, S), (0, 0, 0, 0))
# macOS-style inset artwork with transparent margin.
margin = 88
art_size = S - margin * 2
art = Image.new("RGBA", (S, S), (0, 0, 0, 0))
layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
d = ImageDraw.Draw(layer)
radius = 190

# Soft ambient shadow behind the squircle.
shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
sd = ImageDraw.Draw(shadow)
sd.rounded_rectangle((margin, margin + 18, margin + art_size, margin + art_size + 18),
                     radius=radius, fill=(14, 23, 48, 110))
shadow = shadow.filter(ImageFilter.GaussianBlur(32))
canvas.alpha_composite(shadow)

# Vertical luminous cobalt-to-violet gradient, with a soft apricot glow.
mask = Image.new("L", (S, S), 0)
md = ImageDraw.Draw(mask)
md.rounded_rectangle((margin, margin, margin + art_size, margin + art_size),
                     radius=radius, fill=255)

grad = Image.new("RGB", (S, S))
pix = grad.load()
for y in range(S):
    t = (y - margin) / art_size
    t = max(0.0, min(1.0, t))
    # top-left deep cobalt -> bottom lavender
    r = int(47 + (139 - 47) * t)
    g = int(87 + (111 - 87) * t)
    b = int(196 + (224 - 196) * t)
    for x in range(S):
        u = max(0.0, min(1.0, (x - margin) / art_size))
        rr = int(r + 18 * u)
        gg = int(g + 8 * u)
        bb = int(b + 8 * u)
        pix[x, y] = (rr, gg, bb)
grad.putalpha(mask)
canvas.alpha_composite(grad)

# Aurora glow overlays.
glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
gd = ImageDraw.Draw(glow)
gd.ellipse((-120, -230, 740, 520), fill=(124, 205, 255, 106))
gd.ellipse((520, 430, 1180, 1040), fill=(255, 182, 208, 76))
gd.ellipse((250, 60, 740, 500), fill=(255, 255, 255, 54))
glow = glow.filter(ImageFilter.GaussianBlur(110))
glow.putalpha(Image.composite(glow.getchannel("A"), Image.new("L", (S, S), 0), mask))
canvas.alpha_composite(glow)

# Inner glass rim and top highlight.
d = ImageDraw.Draw(canvas)
d.rounded_rectangle((margin + 5, margin + 5, margin + art_size - 5, margin + art_size - 5),
                    radius=radius - 5, outline=(255, 255, 255, 82), width=3)
d.rounded_rectangle((margin + 22, margin + 22, margin + art_size - 22, margin + art_size - 22),
                    radius=radius - 22, outline=(255, 255, 255, 34), width=2)

# Subtle listening bars, kept low-contrast beneath the glyph.
bar_y = 742
bar_widths = [86, 160, 254, 160, 86]
bar_heights = [18, 30, 42, 30, 18]
total = sum(bar_widths) + 26 * 4
x = (S - total) / 2
for w, h in zip(bar_widths, bar_heights):
    d.rounded_rectangle((x, bar_y - h / 2, x + w, bar_y + h / 2),
                        radius=h / 2, fill=(255, 255, 255, 104))
    x += w + 26

# Glyph.
font_candidates = [
    "/System/Library/Fonts/PingFang.ttc",
    "/System/Library/Fonts/STHeiti Medium.ttc",
    "/System/Library/Fonts/Hiragino Sans GB.ttc",
]
font = None
for path in font_candidates:
    if os.path.exists(path):
        try:
            font = ImageFont.truetype(path, 430)
            break
        except Exception:
            continue
if font is None:
    font = ImageFont.load_default()

text = "句"
bbox = d.textbbox((0, 0), text, font=font)
tw, th = bbox[2] - bbox[0], bbox[3] - bbox[1]
tx = (S - tw) / 2 - bbox[0]
ty = 250 - bbox[1]
# Glyph shadow.
d.text((tx + 4, ty + 14), text, font=font, fill=(20, 28, 64, 90))
d.text((tx, ty), text, font=font, fill=(255, 255, 255, 246))

# Small quotation accent dots.
for cx, cy, r, a in [(340, 346, 12, 140), (370, 346, 12, 104)]:
    d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=(255, 255, 255, a))

canvas.save("build-support/AppIcon-1024.png")

iconset = "build-support/AppIcon.iconset"
os.makedirs(iconset, exist_ok=True)
sizes = [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2),
         (256, 1), (256, 2), (512, 1), (512, 2)]
for base, scale in sizes:
    px = base * scale
    img = canvas.resize((px, px), Image.LANCZOS)
    name = f"icon_{base}x{base}{'@2x' if scale == 2 else ''}.png"
    img.save(os.path.join(iconset, name))
print("icon rendered")
