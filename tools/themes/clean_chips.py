#!/usr/bin/env python3
"""Rebuilds the page chips of Minimal, Dark Soft Touch and Color Pop from the
original renders.

The render splitter's label inpainting smeared the chips' left bevels, and
its chip rects sat to the left of the real chips, so mirroring the sprite
(the old mirror_chips.py) made the chips wider and left steps in their
shadows. Here every chip is taken straight from the render with its own
bevels and shadow. Only the printed label is removed: in the rows the label
covers, the face between the label's left and right ends is redrawn by
interpolating each row between the clean face on either side, with grain
matched to the face. The plate gets the cleaned render around each chip,
and the sprite is the chip with a 5 px margin, as in build_assets.py.

Usage: python3 tools/themes/clean_chips.py <design-dir> Apps/iOS/Resources/Themes
<design-dir> is the project files' duopad/design folder (the
vudeck-<theme>-4k/<screen>.png renders). Retro is left to build_assets.py.
"""
import json, os, sys
import cv2
import numpy as np

SOURCES = {"minimal": "vudeck-minimal-4k",
           "dark-soft-touch": "vudeck-dark-soft-touch-4k",
           "color-pop-pearl-pink": "vudeck-color-pop-pearl-pink-4k"}

# The chips as they are in the renders, shadow included: [x, y, w, h] in
# plate pixels, read from 5x crops. Order: daily (accent), second (plain).
CHIPS = {
    "minimal": {"desk": [[56, 1296, 113, 87], [187, 1296, 143, 87]],
                "full": [[1039, 812, 122, 94], [1234, 811, 153, 95]]},
    "dark-soft-touch": {"desk": [[47, 1271, 125, 83], [196, 1271, 151, 82]],
                        "full": [[1072, 800, 137, 94], [1241, 801, 164, 93]]},
    "color-pop-pearl-pink": {"desk": [[53, 1237, 126, 81], [196, 1237, 159, 81]],
                             "full": [[1088, 816, 139, 88], [1278, 816, 163, 88]]},
}
PAD = 5      # sprite margin round the chip
GROW = 8     # how far past the chip the render replaces the plate

def ink_mask(face):
    """The printed label: pixels far from their row's median, inside the
    chip's middle (bevels and shadow stay out)."""
    h, w = face.shape[:2]
    f = face.astype(np.float32)
    x0, x1 = int(w * 0.12), int(w * 0.88)
    y0, y1 = int(h * 0.18), int(h * 0.82)
    med = np.median(f[:, x0:x1], axis=1, keepdims=True)
    dev = np.abs(f - med).max(axis=2)
    m = np.zeros((h, w), np.uint8)
    m[y0:y1, x0:x1] = (dev[y0:y1, x0:x1] > 28).astype(np.uint8) * 255
    # Drop specks: the label is a few large blobs.
    n, lab, stats, _ = cv2.connectedComponentsWithStats(m)
    keep = np.zeros_like(m)
    for i in range(1, n):
        if stats[i, cv2.CC_STAT_AREA] >= 6:
            keep[lab == i] = 255
    return cv2.dilate(keep, np.ones((7, 7), np.uint8))

def harmonic(block, iterations=6000):
    """Laplace fill inside block with its outer ring fixed (Jacobi, started
    from a row-wise blend of the left and right edges)."""
    u = block.astype(np.float32).copy()
    h, w = u.shape[:2]
    k = np.linspace(0, 1, w)[None, :, None]
    u[1:-1, 1:-1] = (u[1:-1, :1] * (1 - k) + u[1:-1, -1:] * k)[:, 1:-1]
    for _ in range(iterations):
        u[1:-1, 1:-1] = 0.25 * (u[:-2, 1:-1] + u[2:, 1:-1] + u[1:-1, :-2] + u[1:-1, 2:])
    return u

def clean(face, rng):
    m = ink_mask(face)
    ys, xs = np.nonzero(m)
    if len(xs) == 0:
        return face
    l, r = xs.min() - 2, xs.max() + 2
    t, b = ys.min() - 2, ys.max() + 2
    f = face.astype(np.float32)
    # Grain of the clean face (rows below the label).
    ref = f[b + 3:min(b + 12, f.shape[0] - 4), l:r]
    grain = float(np.std(ref - cv2.GaussianBlur(ref, (0, 0), 2))) if ref.size else 1.0
    # Harmonic fill of the box: it meets the clean face on all four sides,
    # so the patch has no edges of its own.
    out = f.copy()
    out[t - 1:b + 2, l - 1:r + 2] = harmonic(f[t - 1:b + 2, l - 1:r + 2])
    out[t:b + 1, l:r + 1] += rng.normal(0, grain * 0.8, (b - t + 1, r - l + 1))[:, :, None]
    a = np.zeros(m.shape, np.float32)
    a[t:b + 1, l:r + 1] = 1
    a = cv2.GaussianBlur(a, (0, 0), 0.8)
    a = np.maximum(a, m.astype(np.float32) / 255)[:, :, None]
    return np.clip(f * (1 - a) + out * a, 0, 255).astype(np.uint8)

def rounded_alpha(w, h, radius, feather):
    a = np.zeros((h, w), np.uint8)
    r = int(radius)
    cv2.rectangle(a, (r, 0), (w - 1 - r, h - 1), 255, -1)
    cv2.rectangle(a, (0, r), (w - 1, h - 1 - r), 255, -1)
    for cx, cy in ((r, r), (w - 1 - r, r), (r, h - 1 - r), (w - 1 - r, h - 1 - r)):
        cv2.circle(a, (cx, cy), r, 255, -1)
    return cv2.GaussianBlur(a, (0, 0), feather)

def main(design, root):
    rng = np.random.default_rng(7)
    for theme, srcdir in SOURCES.items():
        folder = os.path.join(root, theme)
        lpath = os.path.join(folder, "layout.json")
        layout = json.load(open(lpath))
        for mode, chips in CHIPS[theme].items():
            src = cv2.imread(os.path.join(design, srcdir, f"{mode}.png"))
            design_plate = cv2.imread(os.path.join(design, "themes", theme, f"{mode}_plate.png"))
            plate_path = os.path.join(folder, f"{mode}_plate.png")
            plate = cv2.imread(plate_path)
            H, W = plate.shape[:2]
            assert src.shape == plate.shape == design_plate.shape
            # Undo earlier chip patches: start from the splitter's plate
            # wherever it and the app plate differ round the chips.
            old = layout["screens"][mode].get("chips", [])
            for x, y, w, h in old:
                px, py = int(round(x * W)), int(round(y * H))
                pw, ph = int(round(w * W)), int(round(h * H))
                plate[py - 2:py + ph + 2, px - 2:px + pw + 2] = design_plate[py - 2:py + ph + 2, px - 2:px + pw + 2]
            rects = []
            for index, (kind, (x, y, w, h)) in enumerate(zip(("accent", "plain"), chips)):
                gx, gy, gw, gh = x - GROW, y - GROW, w + 2 * GROW, h + 2 * GROW
                region = src[gy:gy + gh, gx:gx + gw].copy()
                region[GROW:GROW + h, GROW:GROW + w] = clean(region[GROW:GROW + h, GROW:GROW + w], rng)
                a = np.zeros((gh, gw), np.float32)
                a[3:-3, 3:-3] = 1
                a = cv2.GaussianBlur(a, (0, 0), 1.5)[:, :, None]
                base = plate[gy:gy + gh, gx:gx + gw].astype(np.float32)
                plate[gy:gy + gh, gx:gx + gw] = np.clip(base * (1 - a) + region * a, 0, 255).astype(np.uint8)
                sx, sy, sw, sh = x - PAD, y - PAD, w + 2 * PAD, h + 2 * PAD
                crop = plate[sy:sy + sh, sx:sx + sw]
                alpha = rounded_alpha(sw, sh, min(sh * 0.34, 26), 2.5)
                cv2.imwrite(os.path.join(folder, f"{mode}_chip_{kind}.png"), np.dstack([crop, alpha]))
                rects.append([round(sx / W, 5), round(sy / H, 5), round(sw / W, 5), round(sh / H, 5)])
                print(theme, mode, kind, [sx, sy, sw, sh])
            cv2.imwrite(plate_path, plate)
            layout["screens"][mode]["chips"] = rects
        with open(lpath, "w") as fh:
            json.dump(layout, fh, indent=1)
            fh.write("\n")

if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
