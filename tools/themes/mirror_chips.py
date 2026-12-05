#!/usr/bin/env python3
"""Mends the page chips' left side by mirroring their clean right side.

The label inpainting in the render splitter smeared the chips' left
bevels (Minimal, Dark Soft Touch, Color Pop). A chip is the same on both
sides, so its left part is taken from its right part, mirrored about the
chip's own centre, and blended in across the middle. The sprites are
fixed, and the plates under them get the same pixels.

Usage: python3 tools/themes/mirror_chips.py Apps/iOS/Resources/Themes
Retro's chips come from tools/retro/build_assets.py and are left alone.
"""
import json, os, sys
import cv2
import numpy as np

THEMES = ("minimal", "dark-soft-touch", "color-pop-pearl-pink")

def chip_span(img):
    """Left and right x of the chip in a sprite: chip_sprite() in
    build_assets.py crops the chip's rect with 5 px all round."""
    w = img.shape[1]
    return 5, w - 6

def mirror(img):
    out = img.astype(np.float32)
    h, w = img.shape[:2]
    x0, x1 = chip_span(img)
    c = (x0 + x1) / 2
    xs = np.arange(w)
    src = np.clip(np.round(2 * c - xs).astype(int), 0, w - 1)
    mirrored = out[:, src]
    width = x1 - x0
    # Left 35% of the chip (and the margin left of it) from the right; the
    # blend runs out by 45%.
    a = np.clip((x0 + 0.45 * width - xs) / (0.10 * width), 0, 1)
    a[xs < x0 - 4] = 0          # the panel left of the chip stays
    a = cv2.GaussianBlur(a.astype(np.float32)[None, :], (0, 0), 1.0)[0][None, :, None]
    res = out.copy()
    res[..., :3] = out[..., :3] * (1 - a) + mirrored[..., :3] * a
    return np.clip(res, 0, 255).astype(np.uint8)

def main(root):
    for theme in THEMES:
        folder = os.path.join(root, theme)
        layout = json.load(open(os.path.join(folder, "layout.json")))
        for mode, screen in layout["screens"].items():
            chips = screen.get("chips")
            if not chips:
                continue
            plate_path = os.path.join(folder, f"{mode}_plate.png")
            plate = cv2.imread(plate_path)
            H, W = plate.shape[:2]
            for index, kind in enumerate(("accent", "plain")):
                path = os.path.join(folder, f"{mode}_chip_{kind}.png")
                if not os.path.exists(path) or index >= len(chips):
                    continue
                sprite = cv2.imread(path, cv2.IMREAD_UNCHANGED)
                fixed = mirror(sprite)
                cv2.imwrite(path, fixed)
                x, y, w, h = chips[index]
                px, py = int(round(x * W)), int(round(y * H))
                sh, sw = fixed.shape[:2]
                region = plate[py:py + sh, px:px + sw].astype(np.float32)
                al = fixed[:region.shape[0], :region.shape[1], 3:].astype(np.float32) / 255
                plate[py:py + sh, px:px + sw] = (region * (1 - al) + fixed[:region.shape[0], :region.shape[1], :3] * al).astype(np.uint8)
                print(theme, mode, kind)
            cv2.imwrite(plate_path, plate)

if __name__ == "__main__":
    main(sys.argv[1])
