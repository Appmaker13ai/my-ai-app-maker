#!/usr/bin/env python3
"""Create density-specific Android launcher icons from a customer logo or app idea."""
import os, re, hashlib
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont, ImageOps

ROOT = Path("customer-android/app/src/main/res")
APP_NAME = os.getenv("APP_NAME", "APPORA").strip() or "APPORA"
APP_IDEA = os.getenv("APP_IDEA", "").lower()
SOURCE = Path("customer-android/app/src/main/assets/customer-icon")
SIZES = {"mipmap-mdpi":48,"mipmap-hdpi":72,"mipmap-xhdpi":96,"mipmap-xxhdpi":144,"mipmap-xxxhdpi":192}

def auto_icon(size):
    digest = hashlib.sha256((APP_NAME + APP_IDEA).encode("utf-8")).digest()
    palette = [(18,91,160),(112,62,174),(0,133,119),(195,92,35),(42,94,142),(160,65,91)]
    bg = palette[digest[0] % len(palette)]
    im = Image.new("RGBA", (size,size), bg + (255,))
    d = ImageDraw.Draw(im)
    # Subtle concentric brand rings
    d.rounded_rectangle((size*.08,size*.08,size*.92,size*.92), radius=size*.22, outline=(255,255,255,65), width=max(1,size//32))
    keywords = {
      "shop":("SHOP",["shop","store","dukan","kirana","retail","business"]),
      "booking":("BOOK",["booking","appointment","salon","clinic","schedule"]),
      "food":("FOOD",["food","restaurant","cafe","hotel","recipe","meal"]),
      "game":("PLAY",["game","gaming","puzzle","quiz"]),
      "school":("LEARN",["school","education","student","course","learning"]),
      "finance":("₹",["finance","money","expense","account","billing","payment","udhari","sales"]),
      "fitness":("FIT",["fitness","gym","workout","health"]),
      "travel":("GO",["travel","tour","trip","taxi","transport"]),
    }
    label = next((v[0] for _,v in keywords.items() if any(k in APP_IDEA for k in v[1])), (APP_NAME[:2].upper() or "A"))
    try: font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", int(size*.31))
    except OSError: font = ImageFont.load_default()
    box = d.textbbox((0,0), label, font=font)
    x=(size-(box[2]-box[0]))/2; y=(size-(box[3]-box[1]))/2-box[1]
    d.rounded_rectangle((size*.16,size*.16,size*.84,size*.84), radius=size*.2, fill=(255,255,255,235))
    d.text((x,y), label, font=font, fill=bg+(255,))
    return im

def load_logo():
    if SOURCE.exists():
        try:
            with Image.open(SOURCE) as img:
                img = ImageOps.exif_transpose(img).convert("RGBA")
                return ImageOps.fit(img, (512,512), method=Image.Resampling.LANCZOS, centering=(.5,.5))
        except Exception:
            pass
    return auto_icon(512)

base = load_logo()
for folder, size in SIZES.items():
    target = ROOT / folder
    target.mkdir(parents=True, exist_ok=True)
    base.resize((size,size), Image.Resampling.LANCZOS).save(target / "ic_launcher.png", format="PNG", optimize=True)
print("Generated launcher icons:", ", ".join(SIZES))
