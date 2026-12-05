#!/usr/bin/env python3
"""Makes desk_top.png for each theme: the Desk plate's top, made taller.

The folded cover held upright (466x678 pt) is taller than the Desk render
(about 0.74 wide to 1 tall), and the app moves the render down below the
camera. Instead of a black band above it, the app draws this image over
the top of the screen: the plate's first TOP_ROWS of rows with a strip of
empty panel (SPACER of the plate width) let in below the rim. Each column
is split at its own row, under the rim in the middle and under the rounded
corner at the sides, so the corners keep their shape and the sides run
straight down.

Usage: python3 tools/themes/make_desk_spacer.py Apps/iOS/Resources/Themes
Keep TOP_ROWS and SPACER in step with RetroDeckView.deskTop.
"""
import os, sys
import cv2
import numpy as np

TOP_ROWS = 0.075    # of plate height: covers the rim, the corners and the header
SPACER = 0.1043     # of plate width: 48.6 pt on the 466 pt wide cover
RIM = 0.0185        # of plate height: where the spacer goes in the middle columns
GRAIN_ROWS = (0.0555, 0.064)  # clean panel between the header text and the LCDs

def desk_top(im):
    h, w = im.shape[:2]
    f = im.astype(np.float32)
    R, S, e = int(round(TOP_ROWS * h)), int(round(SPACER * w)), int(round(RIM * h))
    # Where the panel starts in each column (the corners curve down).
    bg = f[0, 0]
    diff = np.abs(f[:R] - bg).sum(axis=2) > 60
    top = np.where(diff.any(axis=0), diff.argmax(axis=0), R)
    mid = int(np.median(top[w // 4: 3 * w // 4]))
    split = np.clip(np.maximum(e, top + (e - mid)), e, R - 8).astype(np.float32)
    # Smooth: a jump of a pixel between neighbouring columns shows as a
    # step in the rim's highlight.
    split = cv2.GaussianBlur(cv2.medianBlur(split.astype(np.uint8)[None, :], 9).astype(np.float32), (0, 0), sigmaX=3, sigmaY=0.1)[0]
    split = np.maximum(e, np.round(split)).astype(int)
    # The panel colour just below each column's split.
    prof = np.stack([f[split[x]:split[x] + 6, x].mean(axis=0) for x in range(w)])
    wide = np.stack([cv2.medianBlur(np.clip(prof[:, c], 0, 255).astype(np.uint8)[None, :], 81)[0]
                     for c in range(3)], 1).astype(np.float32)
    x = np.arange(w)
    a = np.clip((np.minimum(x, w - 1 - x) - 0.08 * w) / (0.03 * w), 0, 1)[:, None]
    p = prof * (1 - a) + wide * a
    # Grain: noise as strong as the clean panel's own fine grain. Copies of
    # a real patch, tiled, showed as faint stripes.
    g0, g1 = int(GRAIN_ROWS[0] * h), int(GRAIN_ROWS[1] * h)
    hp = f[g0:g1, int(0.12 * w):int(0.45 * w)]
    hp = hp - cv2.GaussianBlur(hp, (0, 0), 3)
    sd = hp.reshape(-1, 3).std(axis=0)
    rng = np.random.default_rng(7)
    noise = rng.standard_normal((S, w, 1)).astype(np.float32)
    noise = cv2.GaussianBlur(noise, (0, 0), 0.6)[..., None]
    noise /= max(1e-3, float(noise.std()))
    grain = noise * sd[None, None, :] * a[None]
    spacer = p[None] + grain
    out = np.zeros((R + S, w, 3), np.float32)
    for c in range(w):
        s = split[c]
        out[:s, c] = f[:s, c]
        out[s:s + S, c] = spacer[:, c]
        out[s + S:, c] = f[s:R, c]
    return np.clip(out, 0, 255).astype(np.uint8)

def main(root):
    for theme in sorted(os.listdir(root)):
        src = os.path.join(root, theme, "desk_plate.png")
        if os.path.exists(src):
            out = os.path.join(root, theme, "desk_top.png")
            cv2.imwrite(out, desk_top(cv2.imread(src)))
            print(out)

if __name__ == "__main__":
    main(sys.argv[1])
