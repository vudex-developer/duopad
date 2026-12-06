#!/usr/bin/env python3
"""Replaces the strip above the cap in keycap sprites with the panel.

A cap sprite is a whole grid cell cut from the render. When that cell is
not in the top row, its top holds the skirt and shadow of the cap above,
and on the top row of keys that strip showed as a dark bar over each key.

Where the cap starts is found by comparing the plain sprite, row by row,
with the plate's own top-row cells: above the cap they differ (strip versus
the panel above the keypad), from the cap's top edge down they agree. Above that row (less a small
margin) every cap sprite of that screen gets the housing colour found just above
the cap in the best matching top-row cell, blended in over a few rows. The sprite stays opaque:
a transparent strip let the plate's own caps show above a pressed key (a
bright band, and on Retro Pocket the edge of the green cap baked into the
plate). A screen whose plain sprite already matches the top row (it was
cut from it) is left alone.

Run after build_assets.py (Retro) or after putting in a new cut from the
design thread. Color Pop's sprites are already cap-shaped.

    python3 tools/themes/trim_cap_tops.py Apps/iOS/Resources/Themes
"""
import glob, json, os, sys
import cv2
import numpy as np

# Dark Soft Touch is left out: its strip is black on a black housing, and
# the comparison there lands inside the cap top.
THEMES = ("retro-original", "minimal")

def cap_top(plate, sprite, keys):
    """Row of the plain sprite (in its own pixels) where the cap starts and
    the top-row cell [x, y, w, h] in plate pixels that matches the sprite
    best, or None when its top already matches the top row."""
    H, W = plate.shape[:2]
    y_first = keys[0]["cell"][1]
    diffs, cells = [], []
    for k in keys:
        x, y, w, h = k["cell"]
        if abs(y - y_first) > 1e-3:
            continue
        x, y, w, h = int(round(x * W)), int(round(y * H)), int(round(w * W)), int(round(h * H))
        cell = plate[y:y + h, x:x + w].astype(np.float32)
        s = cv2.resize(sprite[:, :, :3], (w, h), interpolation=cv2.INTER_AREA).astype(np.float32)
        d = np.abs(cell - s).mean(2)[:, int(w * .3):int(w * .7)].mean(1)
        diffs.append(cv2.resize(d[:, None], (1, sprite.shape[0])).ravel())
        cells.append((x, y, w, h))
    if not diffs:
        return None
    lower = [float(np.mean(dd[len(dd) // 4:len(dd) // 2])) for dd in diffs]
    best = int(np.argmin(lower))
    d = diffs[best]
    lim = int(len(d) * 0.25)
    peak = int(np.argmax(d[:lim]))
    if d[peak] < 30:
        return None
    level = max(12.0, 0.25 * float(d[peak]))
    for row in range(peak, lim):
        if d[row] < level:
            return row, cells[best]
    return None

def main(root):
    for theme in THEMES:
        layout = json.load(open(os.path.join(root, theme, "layout.json")))
        for mode, screen in layout["screens"].items():
            plate = cv2.imread(os.path.join(root, theme, f"{mode}_plate.png"))
            plain_path = os.path.join(root, theme, f"{mode}_cap_plain.png")
            plain = cv2.imread(plain_path, cv2.IMREAD_UNCHANGED)
            found = cap_top(plate, plain, screen["keys"])
            if found is None:
                print(theme, mode, "no strip")
                continue
            row, (cx, cy, cw, ch) = found
            frac = max(0.0, (row - 2) / plain.shape[0])
            panel = plate[cy:cy + ch, cx:cx + cw]
            for path in sorted(glob.glob(os.path.join(root, theme, f"{mode}_cap_*.png"))):
                im = cv2.imread(path, cv2.IMREAD_UNCHANGED)
                h, w = im.shape[:2]
                top = cv2.resize(panel, (w, h), interpolation=cv2.INTER_AREA).astype(np.float32)
                cut = frac * h
                # The housing just above the cap, carried up the strip: the
                # top-row cell's own first rows hold the keypad's rim, which
                # would show between the rows lower down.
                edge = max(0, int(cut) - 1)
                top[:edge + 1] = top[edge:edge + 1]
                # 1 above the cut (panel), 0 from three rows below it (sprite).
                a = np.clip(1 - (np.arange(h, dtype=np.float32) - cut) / 3, 0, 1)[:, None, None]
                im[:, :, :3] = np.clip(im[:, :, :3] * (1 - a) + top * a, 0, 255).astype(np.uint8)
                cv2.imwrite(path, im)
            print(theme, mode, "cap starts at row", row, "of", plain.shape[0], "panel from", (cx, cy))

if __name__ == "__main__":
    main(sys.argv[1])
