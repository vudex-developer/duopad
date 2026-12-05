#!/usr/bin/env python3
"""Makes desk_meter_face.png per theme: the Desk meter's face, blank.

The renders print the meter scale soft and uneven at the app's size, so
the app draws the scale (arc, ticks, red zone, label, hub) itself and
needs the face without them. Here the face inside the bezel is rebuilt
as a smooth surface (a quadratic fitted to its clean pixels) with fine
grain, and its rect goes into layout.json as screens.desk.vu.face_rect.

The rects were read by eye off 3x crops of each desk plate (pixels).
Usage: python3 tools/themes/make_meter_face.py Apps/iOS/Resources/Themes
Run again after a desk plate is replaced.
"""
import json, os, sys
import cv2
import numpy as np

FACE_PX = {  # x0, y0, x1, y1 inside the bezel, on the desk plate
    "retro-original": (751, 106, 990, 264),
    "minimal": (766, 112, 990, 262),
    "dark-soft-touch": (758, 116, 989, 270),
    "color-pop-pearl-pink": (743, 113, 969, 257),
}

# The red zone's colour, from each render's own meter.
ZONE = {
    "retro-original": "#E8641E",
    "minimal": "#F0902A",
    "dark-soft-touch": "#13D6F0",
    "color-pop-pearl-pink": "#F0479E",
}

def blank_face(im, rect, seed=5):
    x0, y0, x1, y1 = rect
    f = im[y0:y1, x0:x1].astype(np.float32)
    h, w = f.shape[:2]
    lab = cv2.cvtColor(im[y0:y1, x0:x1], cv2.COLOR_BGR2LAB).astype(np.float32)
    med = np.median(lab.reshape(-1, 3), axis=0)
    ink = (np.abs(lab - med).sum(axis=2) > 14).astype(np.uint8)
    ink = cv2.dilate(ink, np.ones((9, 9), np.uint8)).astype(bool)
    # The bezel's inner shadow along the edges stays out of the fit.
    edge = np.zeros((h, w), bool)
    edge[6:-6, 6:-6] = True
    clean = ~ink & edge
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    u, v = xx / w - 0.5, yy / h - 0.5
    A = np.stack([np.ones_like(u), u, v, u * u, u * v, v * v], -1).reshape(-1, 6)
    sel = clean.ravel()
    out = np.empty_like(f)
    for c in range(3):
        coef, *_ = np.linalg.lstsq(A[sel], f[..., c].ravel()[sel], rcond=None)
        out[..., c] = (A @ coef).reshape(h, w)
    hp = f - cv2.GaussianBlur(f, (0, 0), 2)
    sd = hp[clean].std(axis=0)
    noise = np.random.default_rng(seed).standard_normal((h, w, 1)).astype(np.float32)
    noise = cv2.GaussianBlur(noise, (0, 0), 0.6)[..., None]
    noise /= max(1e-3, float(noise.std()))
    out += noise * sd * 0.8
    # Rounded corners, feathered, so the bezel's own corners and inner
    # shadow stay from the plate.
    alpha = np.zeros((h, w), np.uint8)
    r = 14
    cv2.rectangle(alpha, (r, 0), (w - 1 - r, h - 1), 255, -1)
    cv2.rectangle(alpha, (0, r), (w - 1, h - 1 - r), 255, -1)
    for cx, cy in ((r, r), (w - 1 - r, r), (r, h - 1 - r), (w - 1 - r, h - 1 - r)):
        cv2.circle(alpha, (cx, cy), r, 255, -1)
    alpha = cv2.GaussianBlur(cv2.erode(alpha, np.ones((3, 3), np.uint8)), (0, 0), 1.5)
    # Where the plate is already clean face, keep it: blend toward the
    # rebuilt surface only where the scale was (and a margin round it).
    keep = cv2.GaussianBlur(ink.astype(np.float32), (0, 0), 3)[..., None]
    out = f * (1 - np.clip(keep * 1.5, 0, 1)) + out * np.clip(keep * 1.5, 0, 1)
    return np.dstack([np.clip(out, 0, 255).astype(np.uint8), alpha])

def main(root):
    for theme, rect in FACE_PX.items():
        folder = os.path.join(root, theme)
        plate = os.path.join(folder, "desk_plate.png")
        if not os.path.exists(plate):
            continue
        im = cv2.imread(plate)
        H, W = im.shape[:2]
        cv2.imwrite(os.path.join(folder, "desk_meter_face.png"), blank_face(im, rect))
        path = os.path.join(folder, "layout.json")
        text = open(path).read()
        layout = json.loads(text)
        x0, y0, x1, y1 = rect
        layout["screens"]["desk"]["vu"]["face_rect"] = [round(x0 / W, 5), round(y0 / H, 5),
                                                       round((x1 - x0) / W, 5), round((y1 - y0) / H, 5)]
        layout["screens"]["desk"]["vu"]["zone"] = ZONE[theme]
        with open(path, "w") as f:
            json.dump(layout, f, indent=1)
            f.write("\n")
        print(theme, layout["screens"]["desk"]["vu"]["face_rect"])

if __name__ == "__main__":
    main(sys.argv[1])
