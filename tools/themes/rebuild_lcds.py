#!/usr/bin/env python3
"""Puts the LCD windows of Minimal, Dark Soft Touch and Color Pop back
from the render.

The render splitter painted each LCD of the Minimal plates as one flat
rectangle that also covered the bezel round the glass: the windows lost
their rounded corners and the shadow under the bezel's top edge, and the
top right corner showed a step. Here each window is taken from the
original render again, bezel and all, and only the glass inside is redrawn
without the sample text (tools/retro/build_assets.py rebuild_lcd: a smooth
shading surface fitted to the clean glass plus the LCD's pixel grid).

Dark Soft Touch and Color Pop kept their bezels but showed faint ghosts of
the sample clock and labels; their light lettering is found as pixels far
brighter than the glass.

The glass rects are the hand-measured ones in the theme's lcd_glass.json.
Dark Soft Touch has none; its glass is the near-black window found inside
the splitter's LCD rect.
After this, run make_desk_spacer.py again (desk_top.png copies the top of
the Desk plate).

    python3 tools/themes/rebuild_lcds.py <design-dir> Apps/iOS/Resources/Themes
"""
import json, os, sys
import cv2
import numpy as np

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "retro"))
import build_assets as B   # noqa: E402

THEMES = {"minimal": "vudeck-minimal-4k",
          "dark-soft-touch": "vudeck-dark-soft-touch-4k",
          "color-pop-pearl-pink": "vudeck-color-pop-pearl-pink-4k"}
LIGHT_INK = {"dark-soft-touch", "color-pop-pearl-pink"}

def light_text_mask(img, rect, inset, top):
    """Light lettering (and its glow) on dark glass."""
    x, y, w, h = rect
    x0, y0, x1, y1 = x + inset, y + top, x + w - inset, y + h - inset
    L = B.lab_l(img[y0:y1, x0:x1]).astype(np.float32)
    m = (L > np.median(L) + 14).astype(np.uint8) * 255
    m = cv2.dilate(m, np.ones((11, 11), np.uint8))
    full = np.zeros(img.shape[:2], np.uint8)
    full[y0:y1, x0:x1] = m
    return full

def dark_glass(src, rect):
    """The near-black glass window inside an LCD rect of Dark Soft Touch."""
    x, y, w, h = rect
    pad = 25
    x0, y0 = max(0, x - pad), max(0, y - pad)
    L = B.lab_l(src[y0:y + h + pad, x0:x + w + pad])
    m = (L < 22).astype(np.uint8)
    m = cv2.morphologyEx(m, cv2.MORPH_OPEN, np.ones((5, 5), np.uint8))
    n, lab, st, _ = cv2.connectedComponentsWithStats(m)
    i = lab[y - y0 + h // 2, x - x0 + w // 2]
    gx, gy, gw, gh = st[i][:4]
    return [x0 + gx, y0 + gy, gw, gh]

def glass_rects(root, theme, design, srcdir):
    path = os.path.join(root, theme, "lcd_glass.json")
    if os.path.exists(path):
        return json.load(open(path)), None
    man = json.load(open(os.path.join(design, srcdir, "manifest.json")))
    found = {}
    for mode, sc in man["screens"].items():
        src = cv2.imread(os.path.join(design, srcdir, f"{mode}.png"))
        found[mode] = {n: dark_glass(src, r) for n, r in sc["parts"].items() if n.startswith("lcd")}
    return None, found
BEZEL = 16    # how far past the glass the render replaces the plate
EDGE = (12, 6)  # glass rows (top) and columns (other sides) kept from the render

def main(design, root):
    for theme, srcdir in THEMES.items():
        glass, pixels = glass_rects(root, theme, design, srcdir)
        for mode in (glass or pixels):
            src = cv2.imread(os.path.join(design, srcdir, f"{mode}.png"))
            path = os.path.join(root, theme, f"{mode}_plate.png")
            plate = cv2.imread(path)
            H, W = plate.shape[:2]
            rebuilt = src.copy()
            if glass:
                rects = {k: [int(round(v[0] * W)), int(round(v[1] * H)), int(round(v[2] * W)), int(round(v[3] * H))]
                         for k, v in glass[mode].items()}
            else:
                rects = pixels[mode]
            donor = None
            if "lcd_main" in rects:
                mx, my, mw, mh = rects["lcd_main"]
                donor = src[my + 120:my + 220, mx + 40:mx + 140]
            for name, rect in rects.items():
                if theme in LIGHT_INK:
                    mask = light_text_mask(src, rect, EDGE[1], EDGE[0])
                else:
                    mask = B.dark_text_mask(src, rect, inset=EDGE[1], top=EDGE[0])
                rebuilt = B.rebuild_lcd(rebuilt, rect, mask, edge=EDGE,
                                        donor=None if name == "lcd_main" else donor)
            for name, (x, y, w, h) in rects.items():
                gx, gy = max(0, x - BEZEL), max(0, y - BEZEL)
                gx1, gy1 = min(W, x + w + BEZEL), min(H, y + h + BEZEL)
                a = np.zeros((gy1 - gy, gx1 - gx), np.float32)
                a[3:-3, 3:-3] = 1
                a = cv2.GaussianBlur(a, (0, 0), 1.5)[:, :, None]
                base = plate[gy:gy1, gx:gx1].astype(np.float32)
                plate[gy:gy1, gx:gx1] = np.clip(base * (1 - a) + rebuilt[gy:gy1, gx:gx1] * a, 0, 255).astype(np.uint8)
                print(theme, mode, name, [x, y, w, h])
            cv2.imwrite(path, plate)

if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
