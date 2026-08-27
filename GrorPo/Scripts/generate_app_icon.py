#!/usr/bin/env python3
"""Generate GrorPo's 1024px icon master and macOS asset-catalog variants."""

from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
BRAND = ROOT / "Resources" / "Brand"
APPICON = ROOT / "Resources" / "Assets.xcassets" / "AppIcon.appiconset"
SOURCE = BRAND / "GrorPoIcon-source.png"
MASTER = BRAND / "GrorPoIcon.png"

VARIANTS = {
    "icon_16x16.png": 16,
    "icon_16x16@2x.png": 32,
    "icon_32x32.png": 32,
    "icon_32x32@2x.png": 64,
    "icon_128x128.png": 128,
    "icon_128x128@2x.png": 256,
    "icon_256x256.png": 256,
    "icon_256x256@2x.png": 512,
    "icon_512x512.png": 512,
    "icon_512x512@2x.png": 1024,
}


def main() -> None:
    if not SOURCE.exists():
        raise SystemExit(f"Missing source artwork: {SOURCE}")

    APPICON.mkdir(parents=True, exist_ok=True)
    source = Image.open(SOURCE).convert("RGBA")
    master = source.resize((1024, 1024), Image.Resampling.LANCZOS)
    master.save(MASTER, optimize=True)

    for filename, size in VARIANTS.items():
        image = master if size == 1024 else master.resize((size, size), Image.Resampling.LANCZOS)
        image.save(APPICON / filename, optimize=True)

    print(f"Generated {MASTER}")
    print(f"Generated {len(VARIANTS)} AppIcon variants in {APPICON}")


if __name__ == "__main__":
    main()
