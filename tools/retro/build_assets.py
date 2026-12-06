#!/usr/bin/env python3
"""Cuts the VU:DECK Retro 4K render into app assets.

Input:  the design folder with desk.png, pocket.png, full.png and manifest.json.
Output: clean plates (moving parts removed), blank keycap sprites, control
        sprites and layout.json with every rect normalised to 0...1.

    python3 build_assets.py <design-dir> <out-dir> [--debug <dir>]
"""
import json, sys, os
import cv2
import numpy as np

def lab_l(img):
    return cv2.cvtColor(img, cv2.COLOR_BGR2LAB)[:, :, 0].astype(np.int16)

def inpaint(img, mask, radius=6):
    return cv2.inpaint(img, mask, radius, cv2.INPAINT_TELEA)

def cap_bbox(img, rect):
    """The keycap (with its skirt) inside a hit cell.

    Cells meet in the dark gap between caps, so the cap is the span of rows
    and columns that are mostly brighter than the gap.
    """
    x, y, w, h = rect
    L = lab_l(img[y:y + h, x:x + w])
    bright = L > 88
    cols = np.where(bright[h // 4:3 * h // 4].mean(axis=0) > 0.7)[0]
    rows = np.where(bright[:, w // 4:3 * w // 4].mean(axis=1) > 0.7)[0]
    if len(cols) < w // 2 or len(rows) < h // 2:
        return list(rect)
    return [x + int(cols[0]), y + int(rows[0]), int(cols[-1] - cols[0] + 1), int(rows[-1] - rows[0] + 1)]

def grid_cells(img, rects, cols, rows, search=16):
    """Key cells from gap centre to gap centre.

    The manifest rects are close but not exact. The brightness of the whole
    key tray, averaged along each column and each row, dips at every gap;
    each grid line moves to the nearest dip. Using the whole tray keeps one
    odd cap from pulling a line off.
    """
    L = lab_l(img).astype(np.float32)
    xs0 = min(r[0] for r in rects); xs1 = max(r[0] + r[2] for r in rects)
    ys0 = min(r[1] for r in rects); ys1 = max(r[1] + r[3] for r in rects)
    def lines(guesses, profile, origin):
        prof = np.convolve(profile, np.ones(5) / 5, mode="same")
        out = []
        for g in guesses:
            lo, hi = max(0, g - search - origin), min(len(prof) - 1, g + search - origin)
            out.append(origin + lo + int(np.argmin(prof[lo:hi + 1])))
        return out
    pad = search + 4
    col_guess = [rects[c][0] for c in range(cols)] + [rects[cols - 1][0] + rects[cols - 1][2]]
    row_guess = [rects[r * cols][1] for r in range(rows)] + [rects[-1][1] + rects[-1][3]]
    vx = lines(col_guess, L[ys0:ys1, xs0 - pad:xs1 + pad].mean(axis=0), xs0 - pad)
    vy = lines(row_guess, L[ys0 - pad:ys1 + pad, xs0:xs1].mean(axis=1), ys0 - pad)
    return [[vx[i % cols], vy[i // cols], vx[i % cols + 1] - vx[i % cols], vy[i // cols + 1] - vy[i // cols]]
            for i in range(len(rects))]

def legend_mask(img, cap, side=0.08):
    """Icon and label on a cap face: pixels that differ from the face's own colour."""
    x, y, w, h = cap
    x0, x1 = x + int(w * side), x + int(w * (1 - side))
    y0, y1 = y + int(h * 0.20), y + int(h * 0.86)
    face = cv2.cvtColor(img[y0:y1, x0:x1], cv2.COLOR_BGR2LAB).astype(np.int16)
    med = np.median(face.reshape(-1, 3), axis=0)
    diff = np.abs(face - med).sum(axis=2)
    m = (diff > 20).astype(np.uint8) * 255
    m = cv2.dilate(m, np.ones((9, 9), np.uint8))
    full = np.zeros(img.shape[:2], np.uint8)
    full[y0:y1, x0:x1] = m
    return full

def dark_text_mask(img, rect, inset=5, ratio=0.62, grow=13, top=None):
    """Dark ink on a lighter ground (LCD text, panel captions)."""
    x, y, w, h = rect
    x0, y0, x1, y1 = x + inset, y + (inset if top is None else top), x + w - inset, y + h - inset
    L = lab_l(img[y0:y1, x0:x1])
    m = (L < np.median(L) * ratio).astype(np.uint8) * 255
    m = cv2.dilate(m, np.ones((grow, grow), np.uint8))
    full = np.zeros(img.shape[:2], np.uint8)
    full[y0:y1, x0:x1] = m
    return full

def restore_outside_ink(plate, src, rect, pad=14):
    """Keeps the repaint only where a chip's printed letters were.

    The letters are the dark ink in the middle of the face; around them
    (the rest of the face, the bevels, the panel) the render is restored,
    with a soft edge.
    """
    x, y, w, h = rect
    # The left bevel is wider and darker than the right one.
    x0, x1 = x + int(w * 0.12), x + w - int(w * 0.05)
    y0, y1 = y + int(h * 0.22), y + h - int(h * 0.22)
    L = lab_l(src[y0:y1, x0:x1])
    ink = np.zeros(src.shape[:2], np.uint8)
    ink[y0:y1, x0:x1] = (L < np.median(L) * 0.8).astype(np.uint8) * 255
    ink = cv2.dilate(ink, np.ones((17, 17), np.uint8))
    a = cv2.GaussianBlur(ink.astype(np.float32) / 255, (0, 0), 2.5)
    bx0, by0, bx1, by1 = x - pad, y - pad, x + w + pad, y + h + pad
    a = a[by0:by1, bx0:bx1, None]
    out = plate.copy()
    out[by0:by1, bx0:bx1] = np.clip(plate[by0:by1, bx0:bx1] * a + src[by0:by1, bx0:bx1] * (1 - a), 0, 255).astype(np.uint8)
    return out

def grid_period(gray):
    """Pixel-grid pitch of an LCD patch, from its autocorrelation."""
    g = gray.astype(np.float32) - cv2.GaussianBlur(gray.astype(np.float32), (0, 0), 6)
    best = []
    for axis in (0, 1):
        prof = g.mean(axis=axis)
        prof = prof - prof.mean()
        ac = np.correlate(prof, prof, mode="full")[len(prof) - 1:]
        lag = 3 + int(np.argmax(ac[3:40]))
        best.append(lag)
    return best[1], best[0]  # (period along y, period along x)

def clean_lcd(img, rect, mask):
    """Removes LCD text and puts the pixel-grid texture back.

    Inpainting alone leaves smooth smudges. So the fine texture is taken from
    the largest text-free patch of the same LCD, tiled in step with the grid,
    and added on top of the inpainted (smooth) fill.
    """
    x, y, w, h = rect
    out = inpaint(img, mask, 5)
    sub_mask = mask[y:y + h, x:x + w]
    if not sub_mask.any():
        return out
    # Largest clean square: distance transform of the unmasked area.
    free = (sub_mask == 0).astype(np.uint8)
    free[:10, :] = 0; free[-10:, :] = 0; free[:, :10] = 0; free[:, -10:] = 0
    dist = cv2.distanceTransform(free, cv2.DIST_C, 3)
    _, r, _, (cx, cy) = cv2.minMaxLoc(dist)
    r = int(r) - 2
    if r < 12:
        return out
    patch = img[y + cy - r:y + cy + r, x + cx - r:x + cx + r].astype(np.float32)
    hf = patch - cv2.GaussianBlur(patch, (0, 0), 4)
    py, px = grid_period(cv2.cvtColor(patch.astype(np.uint8), cv2.COLOR_BGR2GRAY))
    th, tw = (hf.shape[0] // py) * py, (hf.shape[1] // px) * px
    tile = hf[:th, :tw]
    # Keep the tile in phase with the grid at the patch's own position.
    oy, ox = (cy - r) % py, (cx - r) % px
    reps = np.tile(tile, (h // th + 3, w // tw + 3, 1))
    reps = reps[(th - oy) % th:, (tw - ox) % tw:][:h, :w]
    region = out[y:y + h, x:x + w].astype(np.float32)
    soft = cv2.GaussianBlur(sub_mask, (0, 0), 2).astype(np.float32)[:, :, None] / 255
    smooth = cv2.GaussianBlur(region, (0, 0), 3)
    region = region * (1 - soft) + (smooth + reps) * soft
    # Better still, where a block of ink has clean LCD of the same size a
    # whole number of grid steps away, that clean LCD is copied over as is.
    src_lcd = img[y:y + h, x:x + w].astype(np.float32)
    n, labels, stats, _ = cv2.connectedComponentsWithStats(sub_mask, connectivity=8)
    for i in range(1, n):
        bx, by, bw, bh = stats[i][:4]
        found = None
        for step in range(1, 60):
            for dy, dx in ((step * py, 0), (-step * py, 0)):   # brightness drifts sideways, so only up or down
                ty, tx = by + dy, bx + dx
                if ty < 18 or ty + bh > h - 10:
                    continue
                if not sub_mask[ty:ty + bh, tx:tx + bw].any():
                    found = (ty, tx)
                    break
            if found:
                break
        if found:
            ty, tx = found
            a = cv2.GaussianBlur((labels[by:by + bh, bx:bx + bw] == i).astype(np.float32), (0, 0), 2)[:, :, None]
            region[by:by + bh, bx:bx + bw] = region[by:by + bh, bx:bx + bw] * (1 - a) + \
                src_lcd[ty:ty + bh, tx:tx + bw] * a
    out[y:y + h, x:x + w] = np.clip(region, 0, 255).astype(np.uint8)
    return out

def rebuild_lcd(img, rect, mask, edge=(16, 8), donor=None):
    """Repaints the whole LCD glass instead of patching it.

    Patching around each removed word left lighter, smoother rectangles
    where the text had been. Here the glass inside the bezel shadow is made
    again from two parts: its broad shading, fitted as a smooth surface to
    the clean (text-free) glass, and the pixel-grid texture, tiled across
    the whole glass in step with the grid. The bezel's own shadow along the
    edges (``edge`` = top, other sides, in pixels) is kept from the render.
    """
    x, y, w, h = rect
    top, side = edge
    region = img[y:y + h, x:x + w].astype(np.float32)
    sub_mask = mask[y:y + h, x:x + w]
    free = sub_mask == 0
    # Texture: the largest clean square, as in clean_lcd.
    f8 = free.astype(np.uint8)
    f8[:top + 4, :] = 0; f8[-side - 4:, :] = 0; f8[:, :side + 4] = 0; f8[:, -side - 4:] = 0
    dist = cv2.distanceTransform(f8, cv2.DIST_C, 3)
    _, r, _, (cx, cy) = cv2.minMaxLoc(dist)
    r = int(r) - 2
    if r >= 12:
        patch = region[cy - r:cy + r, cx - r:cx + r]
    elif donor is not None:
        # Too much ink for a clean square of its own (the small volume
        # window): borrow the grid texture from a clean part of a larger
        # LCD on the same screen. Same glass, same pitch.
        patch = donor.astype(np.float32)
        cy = cx = r = 0
    else:
        return clean_lcd(img, rect, mask)
    hf = patch - cv2.GaussianBlur(patch, (0, 0), 4)
    py, px = grid_period(cv2.cvtColor(np.clip(patch, 0, 255).astype(np.uint8), cv2.COLOR_BGR2GRAY))
    th, tw = (hf.shape[0] // py) * py, (hf.shape[1] // px) * px
    tile = hf[:th, :tw]
    oy, ox = (cy - r) % py, (cx - r) % px
    reps = np.tile(tile, (h // th + 3, w // tw + 3, 1))
    reps = reps[(th - oy) % th:, (tw - ox) % tw:][:h, :w]
    if donor is not None and r == 0:
        # The donor's texture is brighter or darker than this window's
        # glass; scale it to the contrast measured here.
        here = region - cv2.GaussianBlur(region, (0, 0), 4)
        ok = free[top:h - side, side:w - side]
        if ok.any():
            reps = reps * float(np.std(here[top:h - side, side:w - side][ok]) / max(1e-3, np.std(hf)))
    # Shading: a cubic surface per colour channel through the clean glass,
    # sampled on a coarse lattice so the grid texture does not count.
    low = cv2.GaussianBlur(region, (0, 0), 6)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    u, v = xx / w - 0.5, yy / h - 0.5
    terms = [np.ones_like(u), u, v, u * u, u * v, v * v, u ** 3, u * u * v, u * v * v, v ** 3]
    A = np.stack([t.ravel() for t in terms], 1)
    inner = np.zeros((h, w), bool)
    inner[top + 6:h - side - 6, side + 6:w - side - 6] = True
    clean = cv2.erode(free.astype(np.uint8), np.ones((9, 9), np.uint8)).astype(bool) & inner
    pick = np.zeros((h, w), bool)
    pick[::6, ::6] = True
    sel = (clean & pick).ravel()
    # A small window has few clean samples; a cubic or even a slope would
    # wander between them, so it gets one even level, with a gentle fall-off
    # to the top edge like the larger windows.
    if sel.sum() < 600:
        A = np.stack([np.ones_like(v).ravel(), (v * v).ravel()], 1)
    shade = np.empty_like(region)
    for c in range(3):
        coef, *_ = np.linalg.lstsq(A[sel], low[:, :, c].ravel()[sel], rcond=None)
        shade[:, :, c] = (A @ coef).reshape(h, w)
    glass = shade + reps
    # Keep the render near the bezel, fading into the new glass.
    keep = np.zeros((h, w), np.float32)
    keep[top + 4:h - side - 2, side + 2:w - side - 2] = 1
    # Ink that reaches into that edge strip is replaced too.
    keep = np.maximum(keep, (sub_mask > 0).astype(np.float32))
    keep = cv2.GaussianBlur(keep, (0, 0), 3)[:, :, None]
    region = region * (1 - keep) + glass * keep
    out = img.copy()
    out[y:y + h, x:x + w] = np.clip(region, 0, 255).astype(np.uint8)
    return out

def rounded_alpha(w, h, radius, feather=2):
    a = np.zeros((h, w), np.uint8)
    cv2.rectangle(a, (radius, 0), (w - radius - 1, h - 1), 255, -1)
    cv2.rectangle(a, (0, radius), (w - 1, h - radius - 1), 255, -1)
    for cx, cy in ((radius, radius), (w - radius - 1, radius), (radius, h - radius - 1), (w - radius - 1, h - radius - 1)):
        cv2.circle(a, (cx, cy), radius, 255, -1)
    return cv2.GaussianBlur(a, (0, 0), feather) if feather else a

def save_rgba(path, bgr, alpha):
    cv2.imwrite(path, np.dstack([bgr, alpha]))

def norm(rect, size):
    W, H = size
    x, y, w, h = rect
    return [round(x / W, 5), round(y / H, 5), round(w / W, 5), round(h / H, 5)]


def orange_mask(img):
    hsv = cv2.cvtColor(img, cv2.COLOR_BGR2HSV)
    return ((hsv[:, :, 0] >= 3) & (hsv[:, :, 0] <= 22) & (hsv[:, :, 1] > 150) & (hsv[:, :, 2] > 150)).astype(np.uint8) * 255

def clean_dial(img, rect):
    """Removes the orange pointer by copying the knob from the far side of its centre."""
    x, y, w, h = rect
    pad = 30
    x0, y0 = max(0, x - pad), max(0, y - pad)
    sub = img[y0:y + h + pad, x0:x + w + pad]
    gray = cv2.medianBlur(cv2.cvtColor(sub, cv2.COLOR_BGR2GRAY), 5)
    circles = cv2.HoughCircles(gray, cv2.HOUGH_GRADIENT, dp=1.2, minDist=w, param1=120, param2=30,
                               minRadius=int(w * 0.28), maxRadius=int(w * 0.5))
    if circles is None:
        cx, cy, r = x + w / 2, y + h / 2, w * 0.38
    else:
        c = circles[0][0]
        cx, cy, r = x0 + float(c[0]), y0 + float(c[1]), float(c[2])
    hsv = cv2.cvtColor(sub, cv2.COLOR_BGR2HSV)
    om = ((hsv[:, :, 0] <= 22) & (hsv[:, :, 1] > 70) & (hsv[:, :, 2] > 120)).astype(np.uint8) * 255
    yy, xx = np.mgrid[0:sub.shape[0], 0:sub.shape[1]]
    inside = (xx + x0 - cx) ** 2 + (yy + y0 - cy) ** 2 < (r * 0.8) ** 2
    om[~inside] = 0
    n, labels, stats, _ = cv2.connectedComponentsWithStats(om, connectivity=8)
    if n > 1:
        keep = 1 + int(np.argmax(stats[1:, cv2.CC_STAT_AREA]))
        om = (labels == keep).astype(np.uint8) * 255
    ys, xs = np.where(om > 0)
    info = {"center": [cx, cy], "radius": r}
    if len(xs):
        d = np.hypot(xs + x0 - cx, ys + y0 - cy)
        ang = np.degrees(np.arctan2(np.mean(xs) + x0 - cx, -(np.mean(ys) + y0 - cy)))  # 0 = up, clockwise
        info.update({"pointer_inner": float(d.min()), "pointer_outer": float(d.max()), "pointer_angle": float(ang)})
        # Brushed metal changes slowly with angle, so each pointer pixel is
        # rebuilt from the metal at the same radius either side of it.
        rad = np.radians(ang)
        tip = (cx + np.sin(rad) * r * 0.9, cy - np.cos(rad) * r * 0.9)
        img = clean_needle(img, (cx, cy), tip, hub=max(8, d.min() - 12), width=36, tick=None)
        # Width of the pointer bar, measured across it.
        info["pointer_width"] = float(len(xs) / max(1.0, d.max() - d.min()))
    return img, info

def clean_fader(img, rect):
    """Splits a fader into an empty track (left in the plate), a full orange track and a knob."""
    x, y, w, h = rect
    sub = img[y:y + h, x:x + w]
    om = orange_mask(sub)
    L = lab_l(sub)
    heights = (om > 0).sum(axis=0)
    hmax = int(heights.max())
    knob_cols = np.where(heights > hmax * 0.8)[0]
    kx0, kx1 = int(knob_cols[0]), int(knob_cols[-1])
    kcx = (kx0 + kx1) / 2
    krows = np.where((om[:, kx0:kx1 + 1] > 0).any(axis=1))[0]
    kcy = (krows[0] + krows[-1]) / 2
    kr = max(kx1 - kx0, krows[-1] - krows[0]) / 2 + 3
    # Track rows: where the empty (dark) part of the track is.
    dark = L < 95
    right = dark[:, int(kcx + kr + 6):]
    trows = np.where(right.mean(axis=1) > 0.5)[0]
    ty0, ty1 = int(trows[0]) - 3, int(trows[-1]) + 4
    track = (dark | (om > 0))[ty0:ty1].mean(axis=0) > 0.3
    tcols = np.where(track)[0]
    tx0, tx1 = int(tcols[0]), int(tcols[-1])
    cap = (ty1 - ty0)  # end-cap length
    out = img.copy()
    o = out[y:y + h, x:x + w]
    # 1. Empty-track profile from the dark stretch right of the knob.
    ex0, ex1 = int(kcx + kr + 8), tx1 - cap
    empty_col = np.median(sub[ty0:ty1, ex0:ex1], axis=1).astype(np.uint8)
    full_col = np.median(sub[ty0:ty1, tx0 + cap:int(kcx - kr - 8)], axis=1).astype(np.uint8)
    right_cap = sub[ty0:ty1, tx1 - cap:tx1 + 3].copy()
    left_cap_orange = sub[ty0:ty1, tx0 - 2:tx0 + cap].copy()
    o[ty0:ty1, tx0 + cap:tx1 - cap] = empty_col[:, None, :]
    o[ty0:ty1, tx0 - 2:tx0 - 2 + right_cap.shape[1]] = right_cap[:, ::-1]
    o[ty0:ty1, tx0 + cap - 2:tx0 + cap + 4] = empty_col[:, None, :]
    # 2. Erase the knob and its shadow where they stick out of the track. A
    #    fader looks the same all along its length, so each row is blended
    #    straight across from the clean pixels either side of the knob.
    span = int(kr + 12)
    a0, a1 = int(kcx) - span, int(kcx) + span
    grow = 18
    for gy in range(max(0, y - grow), min(img.shape[0], y + h + grow)):
        if y + ty0 <= gy < y + ty1:
            continue
        left = out[gy, x + a0 - 3:x + a0].astype(np.float32).mean(axis=0)
        right = out[gy, x + a1:x + a1 + 3].astype(np.float32).mean(axis=0)
        t = np.linspace(0, 1, a1 - a0)[:, None]
        out[gy, x + a0:x + a1] = (left * (1 - t) + right * t).astype(np.uint8)
    # 3. Full orange track sprite, clipped to the value at run time.
    fw = tx1 + 3 - (tx0 - 2)
    full = np.zeros((ty1 - ty0, fw, 3), np.uint8)
    full[:] = full_col[:, None, :]
    full[:, :left_cap_orange.shape[1]] = left_cap_orange
    full[:, -left_cap_orange.shape[1]:] = left_cap_orange[:, ::-1]
    # 4. Knob sprite with a round alpha.
    r = int(kr + 5)
    kx, ky = int(round(kcx)), int(round(kcy))
    knob = sub[max(0, ky - r):ky + r, kx - r:kx + r].copy()
    a = np.zeros(knob.shape[:2], np.uint8)
    cv2.circle(a, (r, ky - max(0, ky - r)), int(kr), 255, -1)
    a = cv2.GaussianBlur(a, (0, 0), 1.2)
    info = {
        "track": [x + tx0 - 2, y + ty0, fw, ty1 - ty0],
        "knob_size": [knob.shape[1], knob.shape[0]],
        "knob_center_y": y + kcy,
        "travel": [x + tx0 + kr * 0.6, x + tx1 - kr * 0.6],
        "source_value": float((kcx - (tx0 + kr * 0.6)) / max(1.0, (tx1 - kr * 0.6) - (tx0 + kr * 0.6))),
    }
    return out, full, (knob, a), info

def clean_needle(img, pivot, tip, hub=14, width=24, tick=(95, 116)):
    """Removes the meter needle. The hub stays in the plate.

    Each needle pixel is rebuilt from the two points at the same distance from
    the hub just either side of the needle, so the scale arc carries through.
    """
    px, py = pivot
    tx, ty = tip
    length = float(np.hypot(tx - px, ty - py))
    theta = np.arctan2(ty - py, tx - px)
    h, w = img.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    rho = np.hypot(xx - px, yy - py)
    ang = np.arctan2(yy - py, xx - px)
    dang = np.angle(np.exp(1j * (ang - theta)))
    across = rho * np.sin(dang)
    half = width / 2
    mask = (np.abs(across) < half) & (np.cos(dang) > 0) & (rho > hub) & (rho < length + 8)
    reach = half + 4
    delta = np.arcsin(np.clip(reach / np.maximum(rho, reach), 0, 1))
    out = img.astype(np.float32)
    src = img.astype(np.float32)
    def sample(a):
        mx = (px + rho * np.cos(a)).astype(np.float32)
        my = (py + rho * np.sin(a)).astype(np.float32)
        return cv2.remap(src, mx, my, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REFLECT)
    a, b = sample(theta - delta), sample(theta + delta)
    t = np.clip((across + reach) / (2 * reach), 0, 1)[:, :, None]
    fill = a * (1 - t) + b * t
    soft = cv2.GaussianBlur(mask.astype(np.float32), (0, 0), 1.2)[:, :, None]
    out = out * (1 - soft) + fill * soft
    out = np.clip(out, 0, 255).astype(np.uint8)
    if tick:
        # The needle sat on a scale tick; put the tick back.
        ux, uy = np.cos(theta), np.sin(theta)
        cv2.line(out, (int(round(px + ux * tick[0])), int(round(py + uy * tick[0]))),
                 (int(round(px + ux * tick[1])), int(round(py + uy * tick[1]))), (30, 30, 30), 3, cv2.LINE_AA)
    return out


# ---------------------------------------------------------------------------
# Hand-placed regions the design manifest does not carry, in screen pixels.

EXTRA = {
    "desk": {
        "link_text": [826, 36, 180, 38], "led": [803.7, 54.6, 13],
        "page_text": [885, 1300, 125, 44], "brand": [40, 28, 170, 52],
        "vu": {"hub": [869.3, 246.7], "tip": [917.7, 140.0], "min_angle": -70.9, "max_angle": 70.1},
        "cap_sources": {"plain": 6, "accent": 0, "go": 5},
    },
    "pocket": {
        "link_text": [836, 104, 160, 36], "led": [817.5, 122.1, 13], "brand": [822, 48, 168, 48],
        "cap_sources": {"plain": 5, "accent": 0, "go": 2},
    },
    "full": {
        "link_text": [1252, 64, 170, 38], "led": [1235.9, 83.0, 13],
        "page_text": [1130, 932, 185, 44], "brand": [28, 56, 165, 52],
        "cap_sources": {"plain": 12, "accent": 0, "go": 6},
    },
}

# Where the page chips really are, shadow included (plate pixels). The design
# manifest's profile rects sit up and to the left of the chips and cut off
# their right side, which put the live chip text off the chip's face. The
# manifest rects still decide where the printed letters are removed.
CHIP_RECTS = {
    "desk": {"profile_daily": [45, 1280, 122, 85], "profile_creator": [180, 1281, 159, 83]},
    "full": {"profile_daily": [1032, 804, 146, 98], "profile_creator": [1230, 805, 180, 97]},
}

def chip_sprite(img, rect):
    x, y, w, h = rect
    pad = 5
    crop = img[y - pad:y + h + pad, x - pad:x + w + pad].copy()
    alpha = rounded_alpha(crop.shape[1], crop.shape[0], 20, 2.5)
    return crop, alpha

def build(design_dir, out_dir, debug_dir=None):
    os.makedirs(out_dir, exist_ok=True)
    man = json.load(open(os.path.join(design_dir, "manifest.json")))
    layout = {"note": "Rects are [x, y, w, h] as fractions of the screen image. Lengths are fractions of its width.",
              "screens": {}}
    for name, sc in man["screens"].items():
        src = cv2.imread(os.path.join(design_dir, sc["image"]))
        H, W = src.shape[:2]
        size = (W, H)
        extra = EXTRA[name]
        parts = sc["parts"]
        entry = {"size": [W, H], "aspect": round(W / H, 5), "grid": sc["grid"], "keys": [], "lcds": {}, "faders": []}

        # Key legends.
        plate = src.copy()
        mask = np.zeros(src.shape[:2], np.uint8)
        caps = []
        cells = grid_cells(src, [k["rect"] for k in sc["keys"]], sc["grid"][0], sc["grid"][1])
        for key in sc["keys"]:
            cap = cap_bbox(src, key["rect"])
            caps.append(cap)
            mask |= legend_mask(src, cap)
            cell = cells[len(caps) - 1]
            entry["keys"].append({"id": key["id"], "label": key["label"], "hit": norm(key["rect"], size),
                                  "cap": norm(cap, size), "cell": norm(cell, size)})
        # Chip texts and panel captions that become live text.
        for pname in ("profile_daily", "profile_creator"):
            if pname in parts:
                mask |= legend_mask(src, parts[pname], side=0.04)
        plate = inpaint(plate, mask)
        # The inpainting also smeared the chips' bevels (most visibly on the
        # left side). Only the letters needed it: everywhere else around the
        # chips the render is put back.
        for pname in ("profile_daily", "profile_creator"):
            if pname in parts:
                plate = restore_outside_ink(plate, src, parts[pname])
        for cname in ("link_text", "page_text"):
            if cname in extra:
                plate = inpaint(plate, dark_text_mask(plate, extra[cname], inset=0, ratio=0.75, grow=9), 5)
                entry[cname] = norm(extra[cname], size)
        if "brand" in extra:
            entry["brand"] = norm(extra["brand"], size)   # stays in the plate; a touch target

        # LCDs.
        for pname, rect in parts.items():
            if pname.startswith("lcd"):
                # The inset keeps the bezel's own shadow out of the ink mask.
                donor = None
                if "lcd_main" in parts and pname != "lcd_main":
                    mx, my, mw, mh = parts["lcd_main"]
                    # A text-free stretch of the main LCD, under its title row.
                    donor = src[my + 120:my + 220, mx + 40:mx + 140]
                plate = rebuild_lcd(plate, rect, dark_text_mask(src, rect, top=16), donor=donor)
                entry["lcds"][pname] = norm(rect, size)

        # Dial.
        if "dial" in parts:
            plate, info = clean_dial(plate, parts["dial"])
            entry["dial"] = {
                "center": [round(info["center"][0] / W, 5), round(info["center"][1] / H, 5)],
                "radius": round(info["radius"] / W, 5),
                "pointer_inner": round(info["pointer_inner"] / W, 5),
                "pointer_outer": round(info["pointer_outer"] / W, 5),
                "pointer_width": round(info["pointer_width"] / W, 5),
                "min_angle": -135, "max_angle": 135,
            }

        # Faders.
        first_fader = True
        for pname, rect in parts.items():
            if not pname.startswith("fader"):
                continue
            plate, fill, (knob, kalpha), info = clean_fader(plate, rect)
            if first_fader:
                cv2.imwrite(os.path.join(out_dir, f"{name}_fader_fill.png"), fill)
                save_rgba(os.path.join(out_dir, f"{name}_fader_knob.png"), knob, kalpha)
                first_fader = False
            entry["faders"].append({
                "id": pname.replace("fader_", ""),
                "track": norm(info["track"], size),
                "travel": [round(float(info["travel"][0]) / W, 5), round(float(info["travel"][1]) / W, 5)],
                "center_y": round(float(info["knob_center_y"]) / H, 5),
                "knob": [round(info["knob_size"][0] / W, 5), round(info["knob_size"][1] / H, 5)],
            })

        # Meter needle.
        if "vu" in extra:
            vu = extra["vu"]
            plate = clean_needle(plate, vu["hub"], vu["tip"])
            length = float(np.hypot(vu["tip"][0] - vu["hub"][0], vu["tip"][1] - vu["hub"][1]))
            entry["vu"] = {"hub": [round(vu["hub"][0] / W, 5), round(vu["hub"][1] / H, 5)],
                           "length": round(length / W, 5), "hub_radius": round(11 / W, 5),
                           "min_angle": vu["min_angle"], "max_angle": vu["max_angle"],
                           "frame": norm(parts["vu_meter"], size)}

        # Link LED: an unlit copy to lay over the lit one.
        lx, ly, lr = extra["led"]
        r = int(lr + 9)
        led = plate[int(ly) - r:int(ly) + r, int(lx) - r:int(lx) + r]
        gray = cv2.cvtColor(led, cv2.COLOR_BGR2GRAY)
        off = cv2.merge([gray, gray, gray]).astype(np.float32) * 0.55 + 55
        a = np.zeros(gray.shape, np.uint8)
        cv2.circle(a, (r, r), int(lr + 5), 255, -1)
        # The glow around a lit LED is replaced by plain panel colour.
        panel = np.median(plate[int(ly) - r - 6:int(ly) - r - 2, int(lx) - r:int(lx) + r].reshape(-1, 3), axis=0)
        core = np.zeros(gray.shape, np.uint8)
        cv2.circle(core, (r, r), int(lr - 1), 255, -1)
        soft_core = cv2.GaussianBlur(core, (0, 0), 1.2).astype(np.float32)[:, :, None] / 255
        off = off * soft_core + panel.astype(np.float32) * (1 - soft_core)
        save_rgba(os.path.join(out_dir, f"{name}_led_off.png"), np.clip(off, 0, 255).astype(np.uint8),
                  cv2.GaussianBlur(a, (0, 0), 1.5))
        entry["led"] = norm([lx - r, ly - r, 2 * r, 2 * r], size)

        # Blank keycap sprites.
        for kind, index in extra["cap_sources"].items():
            # The whole grid cell, so the sprite carries the cap's skirt and
            # shadow and fully covers whatever cap the plate has there.
            cx, cy, cw, ch = cells[index]
            crop = plate[cy:cy + ch, cx:cx + cw].copy()
            alpha = rounded_alpha(cw, ch, int(min(cw, ch) * 0.17), 1.2)
            save_rgba(os.path.join(out_dir, f"{name}_cap_{kind}.png"), crop, alpha)
        # Colour of the gap under a pressed cap.
        k0 = sc["keys"][2]["rect"]
        gap = np.median(src[k0[1] + k0[3] // 2 - 4:k0[1] + k0[3] // 2 + 4, k0[0] - 2:k0[0] + 3].reshape(-1, 3), axis=0)
        entry["gap_color"] = "#%02X%02X%02X" % (int(gap[2]), int(gap[1]), int(gap[0]))

        # Page chips.
        chips = []
        for pname, kind in (("profile_daily", "accent"), ("profile_creator", "plain")):
            if pname in parts:
                rect = CHIP_RECTS.get(name, {}).get(pname, parts[pname])
                crop, alpha = chip_sprite(plate, rect)
                save_rgba(os.path.join(out_dir, f"{name}_chip_{kind}.png"), crop, alpha)
                x, y, w, h = rect
                chips.append(norm([x - 5, y - 5, w + 10, h + 10], size))
        if chips:
            entry["chips"] = chips

        cv2.imwrite(os.path.join(out_dir, f"{name}_plate.png"), plate)
        layout["screens"][name] = entry
        if debug_dir:
            os.makedirs(debug_dir, exist_ok=True)
            dbg = plate.copy()
            for cap in caps:
                cv2.rectangle(dbg, (cap[0], cap[1]), (cap[0] + cap[2], cap[1] + cap[3]), (255, 0, 255), 1)
            cv2.imwrite(os.path.join(debug_dir, f"{name}_debug.png"), dbg)
    json.dump(layout, open(os.path.join(out_dir, "layout.json"), "w"), indent=1)
    return layout

if __name__ == "__main__":
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    debug = sys.argv[sys.argv.index("--debug") + 1] if "--debug" in sys.argv else None
    build(sys.argv[1], sys.argv[2], debug)
