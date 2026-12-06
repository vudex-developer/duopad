#!/usr/bin/env python3
"""Finds the top face of every keycap sprite, so a key's symbol and name sit
in the middle of the cap the user sees.

Every cap sprite is cut from a different grid cell of the render, so the cap
is not always in the middle of its sprite: across the four themes its
centre moves by up to about 4% of the cap. The legend used to be placed at
a fixed point of the sprite, which put it a little off on some keys.

For every theme folder given, this writes cap_faces.json:

    {"desk_cap_plain": [x0, y0, x1, y1], ...}   fractions of the sprite

The edges are where the brightness changes most, going out from the
middle of the cap along its middle rows and columns. Where the bottom edge
runs into the shadow under the cap (more than 0.95 down), the theme's usual
face height is used from the top edge instead.

Left and right edges are found reliably on every cap. Top and bottom are
not: on a coloured cap the edge found is sometimes the inner bevel, which
moved the legends of accent and go keys a little up or down against the
plain keys beside them. The caps of one screen sit at the same height in
their sprites (checked by eye on Retro and by aligning the sprites on the
other themes), so every cap of a screen gets the median of their middles.

    python3 tools/themes/find_cap_faces.py Apps/iOS/Resources/Themes/*/
"""
import glob, json, os, sys
import cv2
import numpy as np

def outward(profile, start, frac=0.35):
    m = np.abs(profile)
    thr = m.max() * frac
    lo = start
    while lo > 0 and m[lo] < thr:
        lo -= 1
    hi = start
    while hi < len(m) - 1 and m[hi] < thr:
        hi += 1
    return lo, hi

def face(path):
    im = cv2.imread(path, cv2.IMREAD_UNCHANGED)
    L = cv2.cvtColor(im[:, :, :3], cv2.COLOR_BGR2LAB)[:, :, 0].astype(np.float32)
    if im.shape[2] == 4:
        L *= im[:, :, 3].astype(np.float32) / 255   # transparent margin reads as an edge
    L = cv2.GaussianBlur(L, (0, 0), 1.2)
    h, w = L.shape
    gx = cv2.Sobel(L, cv2.CV_32F, 1, 0, ksize=3)
    gy = cv2.Sobel(L, cv2.CV_32F, 0, 1, ksize=3)
    x0, x1 = outward(gx[int(h * .35):int(h * .6)].mean(0), w // 2)
    y0, y1 = outward(gy[:, int(w * .35):int(w * .65)].mean(1), int(h * .45))
    return [x0 / w, y0 / h, x1 / w, y1 / h]

def main(folders):
    for folder in folders:
        found = {}
        for path in sorted(glob.glob(os.path.join(folder, "*_cap_*.png"))):
            found[os.path.basename(path)[:-4]] = face(path)
        if not found:
            continue
        heights = [f[3] - f[1] for f in found.values() if f[3] <= 0.95]
        usual = float(np.median(heights)) if heights else 0.8
        middles = {}
        for name, (x0, y0, x1, y1) in found.items():
            if y1 <= 0.95:
                middles.setdefault(name.split("_")[0], []).append((y0 + y1) / 2)
        out = {}
        for name, (x0, y0, x1, y1) in found.items():
            if y1 > 0.95:
                y1 = y0 + usual
            screen = name.split("_")[0]
            if middles.get(screen):
                mid, half = float(np.median(middles[screen])), (y1 - y0) / 2
                y0, y1 = mid - half, mid + half
            out[name] = [round(x0, 4), round(y0, 4), round(x1, 4), round(y1, 4)]
            print(os.path.basename(os.path.normpath(folder)), name, out[name])
        with open(os.path.join(folder, "cap_faces.json"), "w") as f:
            json.dump(out, f, indent=1)
            f.write("\n")

if __name__ == "__main__":
    main(sys.argv[1:])
