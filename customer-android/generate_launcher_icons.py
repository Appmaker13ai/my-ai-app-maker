#!/usr/bin/env python3
"""Create customer-specific Android launcher icons from a logo or app description."""
import hashlib
import os
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont, ImageOps

ROOT = Path("customer-android/app/src/main/res")
APP_NAME = os.getenv("APP_NAME", "APPORA").strip() or "APPORA"
APP_IDEA = (APP_NAME + " " + os.getenv("APP_IDEA", "")).lower()
SOURCE = Path("customer-android/app/src/main/assets/customer-icon")
SIZES = {"mipmap-mdpi":48,"mipmap-hdpi":72,"mipmap-xhdpi":96,"mipmap-xxhdpi":144,"mipmap-xxxhdpi":192}

def auto_icon(size):
    digest = hashlib.sha256((APP_NAME + APP_IDEA).encode("utf-8")).digest()
    palette = [(18,91,160),(112,62,174),(0,133,119),(195,92,35),(42,94,142),(160,65,91)]
    bg = palette[digest[0] % len(palette)]
    im = Image.new("RGBA", (size,size), bg + (255,))
    draw = ImageDraw.Draw(im)
    draw.rounded_rectangle((size*.08,size*.08,size*.92,size*.92), radius=size*.22,
                           outline=(255,255,255,90), width=max(1,size//32))
    groups = [
        ("SHOP",("shop","store","dukan","kirana","retail","business")),
        ("BOOK",("booking","appointment","salon","clinic","schedule")),
        ("FOOD",("food","restaurant","cafe","hotel","recipe","meal")),
        ("PLAY",("game","gaming","puzzle","quiz")),
        ("LEARN",("school","education","student","course","learning")),
        ("₹",("finance","money","expense","account","billing","payment","udhari","sales")),
        ("FIT",("fitness","gym","workout","health")),
        ("GO",("travel","tour","trip","taxi","transport")),
    ]
    label = next((label for label, words in groups if any(word in APP_IDEA for word in words)),
                 APP_NAME[:2].upper() or "A")
    try:
        font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", max(8,int(size*.27)))
    except OSError:
        font = ImageFont.load_default()
    draw.rounded_rectangle((size*.13,size*.13,size*.87,size*.87), radius=size*.18,
                           fill=(255,255,255,245))
    box = draw.textbbox((0,0), label, font=font)
    max_width = size*.68
    if box[2]-box[0] > max_width:
        try:
            font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", max(7,int(size*.20)))
        except OSError:
            pass
        box = draw.textbbox((0,0), label, font=font)
    x=(size-(box[2]-box[0]))/2
    y=(size-(box[3]-box[1]))/2-box[1]
    draw.text((x,y), label, font=font, fill=bg+(255,))
    return im

def load_logo():
    if SOURCE.is_file():
        with Image.open(SOURCE) as image:
            image = ImageOps.exif_transpose(image).convert("RGBA")
            return ImageOps.fit(image, (512,512), method=Image.Resampling.LANCZOS)
    return auto_icon(512)

base = load_logo()
for folder, size in SIZES.items():
    target = ROOT / folder
    target.mkdir(parents=True, exist_ok=True)
    base.resize((size,size), Image.Resampling.LANCZOS).save(target / "ic_launcher.png", "PNG", optimize=True)
print("Generated launcher icons:", ", ".join(SIZES))
