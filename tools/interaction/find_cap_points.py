#!/usr/bin/env python3
"""Finds the status point printed on keycap sprites.

Some rendered caps carry a small round point in their top right corner.
The app draws its live status point exactly over it, so a cap never shows
two. For every theme folder given, this writes cap_points.json:

    {"desk_cap_go": [x, y, diameter], ...}   fractions of the sprite's
                                              width, height and width

A point that is found on one screen is assumed on the other screens for
the same cap colour. Cap colours with no printed point are left out, and the app then puts its point
at a default place inside the cap face.

    python3 tools/interaction/find_cap_points.py Apps/iOS/Resources/Themes/*/
"""
import glob
import json
import os
import sys

import cv2
import numpy as np


def find_point(path):
    img = cv2.imread(path, cv2.IMREAD_UNCHANGED)
    if img is None:
        return None
    h, w = img.shape[:2]
    rgb = img[..., :3].astype(np.float32)
    # The corner of the top face, clear of the cap's rounded edge.
    x0, x1, y0, y1 = int(w * 0.58), int(w * 0.93), int(h * 0.05), int(h * 0.36)
    patch = rgb[y0:y1, x0:x1]
    # A printed point differs from the colour of the face. The face colour
    # is taken from the upper middle of the cap, away from every edge.
    middle = rgb[int(h * 0.2):int(h * 0.45), int(w * 0.3):int(w * 0.6)].reshape(-1, 3)
    diff = np.linalg.norm(patch - np.median(middle, axis=0), axis=2)
    mask = (diff > 45).astype(np.uint8)
    mask = cv2.morphologyEx(mask, cv2.MORPH_OPEN, np.ones((3, 3), np.uint8))
    count, _, stats, centres = cv2.connectedComponentsWithStats(mask, 8)
    best = None
    for i in range(1, count):
        bx, by, bw, bh, area = stats[i]
        size = max(bw, bh)
        # Round, 4% to 20% of the cap wide, and not touching the patch
        # edge (that would be the cap's own rim).
        if not (w * 0.04 <= size <= w * 0.2):
            continue
        if min(bw, bh) / size < 0.6 or area < 0.5 * bw * bh:
            continue
        if bx <= 1 or by <= 1 or bx + bw >= (x1 - x0) - 1 or by + bh >= (y1 - y0) - 1:
            continue
        if best is None or area > best[0]:
            best = (area, centres[i], size)
    if best is None:
        return None
    _, (cx, cy), size = best
    return [round((x0 + float(cx)) / w, 4), round((y0 + float(cy)) / h, 4), round(size / w, 4)]


def main(folders):
    for folder in folders:
        points = {}
        names = [os.path.splitext(os.path.basename(p))[0] for p in sorted(glob.glob(os.path.join(folder, "*_cap_*.png")))]
        for name in names:
            point = find_point(os.path.join(folder, name + ".png"))
            if point:
                points[name] = point
        # The same cap colour carries its point in the same place on every
        # screen. Where a point runs into the cap's highlight it is not
        # found, so take the place from the screens where it was.
        found = dict(points)
        for name in names:
            tone = name.split("_cap_")[1]
            same = [v for k, v in found.items() if k.split("_cap_")[1] == tone]
            if name not in points and same:
                points[name] = [round(sum(v[i] for v in same) / len(same), 4) for i in range(3)]
        with open(os.path.join(folder, "cap_points.json"), "w") as f:
            json.dump(points, f, indent=1, sort_keys=True)
            f.write("\n")
        print(folder, len(found), "printed points found,", len(points) - len(found), "placed from other screens")


if __name__ == "__main__":
    main(sys.argv[1:])
