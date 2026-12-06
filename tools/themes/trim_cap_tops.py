#!/usr/bin/env python3
"""Measures the strip above the cap in keycap sprites (cap_tops.json).

A cap sprite is a whole grid cell cut from the render. When that cell is
not in the top row, its top holds the skirt and shadow of the cap above,
and on the top row of keys that strip showed as a dark bar over each key.
Changing the sprite does not work: cleared, it lets the plate's own caps
show above a pressed key; filled, the filling does not match every row.
So the sprites stay as cut and the app hides the strip while the key is
up (the plate, which is right on every row, shows there) and shows it
while the key is pressed (the rim of the housing above the sunk cap).

Where the cap starts is found by comparing the plain sprite, row by row,
with the plate's own top-row cells: above the cap they differ, from the
cap's top edge down they agree. Per theme folder this writes

    cap_tops.json   {"desk": 0.055, ...}   the strip's height as a fraction
                                             of the sprite, per screen

A screen whose plain sprite already matches the top row is left out.
Run after build_assets.py (Retro) or a new cut from the design thread.
Color Pop's sprites are already cap-shaped.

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

# Screens where the plate under the strip does not match the sprites: Retro
# Pocket and Full keep the render's own caps in the plate at other offsets
# (and a green go cap where Capture now is), so showing the plate there
# looked worse than the strip.
SKIP = {("retro-original", "pocket"), ("retro-original", "full")}

def main(root):
    for theme in THEMES:
        layout = json.load(open(os.path.join(root, theme, "layout.json")))
        tops = {}
        for mode, screen in layout["screens"].items():
            plate = cv2.imread(os.path.join(root, theme, f"{mode}_plate.png"))
            plain = cv2.imread(os.path.join(root, theme, f"{mode}_cap_plain.png"), cv2.IMREAD_UNCHANGED)
            found = None if (theme, mode) in SKIP else cap_top(plate, plain, screen["keys"])
            if found is None:
                print(theme, mode, "no strip")
                continue
            row = found[0]
            tops[mode] = round(max(0.0, (row - 1) / plain.shape[0]), 4)
            print(theme, mode, "cap starts at row", row, "of", plain.shape[0])
        with open(os.path.join(root, theme, "cap_tops.json"), "w") as f:
            json.dump(tops, f, indent=1)
            f.write("\n")

if __name__ == "__main__":
    main(sys.argv[1])
