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
import json, os, sys
import cv2
import numpy as np

TOP_ROWS = 0.075    # of plate height: covers the rim, the corners and the header
SPACER = 0.1043     # of plate width: 48.6 pt on the 466 pt wide cover
RIM = 0.0185        # of plate height: where the spacer goes in the middle columns
GRAIN_ROWS = (0.0555, 0.064)  # clean panel between the header text and the LCDs

def clear_rect(f, rect, pad=6):
    """Repaints a rect of panel: each row joined across from its two ends.

    Used for the link words' place, which the plate keeps as a faint
    smudge; on the cover held upright the camera lamp stands for them.
    """
    h, w = f.shape[:2]
    x0 = max(0, int(rect[0] * w) - pad); x1 = min(w - 1, int((rect[0] + rect[2]) * w) + pad)
    y0 = max(0, int(rect[1] * h) - pad); y1 = min(h, int((rect[1] + rect[3]) * h) + pad)
    low = cv2.GaussianBlur(f, (0, 0), 2)
    # Down each column, from the panel just above to the panel just
    # below: the LED's glow runs sideways into the rect's left end.
    above, below = low[y0 - 1:y0, x0:x1 + 1], low[y1:y1 + 1, x0:x1 + 1]
    t = np.linspace(0, 1, y1 - y0)[:, None, None]
    fill = above * (1 - t) + below * t
    g0, g1 = int(GRAIN_ROWS[0] * h), int(GRAIN_ROWS[1] * h)
    ref = f[g0:g1, int(0.12 * w):int(0.45 * w)]
    sd = (ref - cv2.GaussianBlur(ref, (0, 0), 3)).reshape(-1, 3).std(axis=0)
    noise = np.random.default_rng(3).standard_normal(fill.shape[:2] + (1,)).astype(np.float32)
    noise = cv2.GaussianBlur(noise, (0, 0), 0.6)[..., None]
    noise /= max(1e-3, float(noise.std()))
    fill = fill + noise * sd[None, None, :]
    m = np.zeros(fill.shape[:2], np.float32)
    m[2:-2, 2:-2] = 1
    m = cv2.GaussianBlur(m, (0, 0), 1.5)[..., None]
    f[y0:y1, x0:x1 + 1] = f[y0:y1, x0:x1 + 1] * (1 - m) + fill * m

def desk_top(im, link_rect=None):
    h, w = im.shape[:2]
    f = im.astype(np.float32)
    if link_rect:
        clear_rect(f, link_rect)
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
    # In the corners the rim's own grain, held still down the strip, shows
    # as vertical lines: soften it across, but not at the outer edge.
    soft = np.stack([cv2.medianBlur(np.clip(p[:, c], 0, 255).astype(np.uint8)[None, :], 9)[0]
                     for c in range(3)], 1).astype(np.float32)
    edge = np.clip((np.minimum(x, w - 1 - x) - 0.012 * w) / (0.01 * w), 0, 1)[:, None]
    p = p * (1 - edge) + soft * edge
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
            layout = json.load(open(os.path.join(root, theme, "layout.json")))
            screens = layout.get("screens", layout)
            link = screens.get("desk", {}).get("link_text") or screens.get("desk", {}).get("linkText")
            cv2.imwrite(out, desk_top(cv2.imread(src), link))
            print(out)

if __name__ == "__main__":
    main(sys.argv[1])
