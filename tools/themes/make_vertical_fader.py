#!/usr/bin/env python3
"""Dark Soft Touch: puts the vertical volume fader of the final render
(VUDECK_Dark_SoftTouch_VerticalFader_3Modes_4K_3840x1598.png) in place of
the rotary dial on the Desk and Full Deck plates.

The render only changed the right column. On Desk the new column is copied
as is. On Full Deck the render also moved BRT and the page chips down and
grew a tab under the device; the user asked to keep the device's outline,
so only the VOLUME label, the fader panel and the VOL LCD are taken,
scaled to fit where the dial and the VOL slider were. BRT and the chips
stay as they are.

The moving and wrong parts are taken out of the panel: the handle, the
cyan level, the ticks and the numbers (the render prints 70 and 30 twice
and leaves out 50), and the "VOL 65%" text. The app draws those
(RetroVerticalFaderLayer). The handle comes out of the Desk render as
dark_vfader_knob (saved as desk_ and full_vfader_knob.png).

The new render is a little darker than the one the plates came from, so
the copied pixels are brightened to match.

It also writes the "vfader" entries and the VOL LCD rects into layout.json,
removes "dial" from desk and full, and removes the Full Deck "volume" fader.
Running it again gives the same result.

    python3 tools/themes/make_vertical_fader.py <render.png> Apps/iOS/Resources/Themes/dark-soft-touch
"""
import json, os, sys
import cv2
import numpy as np

# Where each screen sits in the render (pixels; the new render is one
# pixel lower than the first one).
ORIGIN = {"desk": (45, 135), "full": (2350, 142)}

# Measured in each screen crop of the new render (x0, y0, x1, y1).
DESK = dict(
    region=(744, 698, 1032, 1264),       # copied 1:1 into the plate
    slot=(834, 780, 864, 1150),          # the black groove
    handle=(782, 878, 918, 1004),        # handle and its shadow
    panel=(776, 758, 1000, 1163),
    scale=(893, 766, 997, 1160),         # ticks and numbers
    lcd=(775, 1174, 1002, 1254),         # VOL LCD glass
    ticks=(786, 1144),                   # y of 100 and of 0
    main=(910, 944), minor=(910, 928), label_x=976, label_h=22,
    level_w=26,
)
FULL = dict(
    source=(1040, 148, 1445, 794),       # what is scaled into the plate
    objects=[(1165, 148, 1320, 196), (1084, 186, 1413, 794)],  # label; panel + LCD
    slot=(1182, 228, 1212, 667),
    handle=(1132, 364, 1268, 505),
    panel=(1099, 200, 1397, 688),
    scale=(1268, 212, 1394, 684),
    lcd=(1100, 695, 1398, 778),
    ticks=(231, 661),
    main=(1281, 1326), minor=(1281, 1303), label_x=1355, label_h=22,
    level_w=26,
    dest=(1048, 146, 1438, 686),         # plate area rebuilt (dial, VOL slider)
    top=150, bottom=682, centre_x=1243,
)
SLOT_PAD = 8      # cyan glow round the groove
KNOB = (790, 886, 902, 965)   # the handle sprite, from the Desk render
# The bright cap of the handle (rows 898 to 918) is what the eye reads
# against the scale, so the value sits there, not at the sprite's middle.
KNOB_ANCHOR = (908 - KNOB[1]) / (KNOB[3] - KNOB[1])


def gain(plate, crop):
    """Brightness of the plate over the new render on shared background."""
    Lp, Lc = plate.mean(2), crop.mean(2)
    sel = (Lp > 18) & (Lp < 60) & (Lc > 15) & (Lc < 60) & (np.abs(Lp - Lc) < 15)
    return np.array([np.median(plate[..., c][sel]) / max(1, np.median(crop[..., c][sel])) for c in range(3)])


def clean_panel(img, g):
    """img: float BGR crop. Takes out handle, level, scale and LCD text."""
    out = img.copy()
    u8 = np.clip(out, 0, 255).astype(np.uint8)
    # Ticks and numbers: anything off the smooth panel, then inpaint.
    x0, y0, x1, y1 = g["scale"]
    L = cv2.cvtColor(u8, cv2.COLOR_BGR2GRAY)
    smooth = cv2.medianBlur(L, 41).astype(np.int16)
    m = np.zeros(L.shape, np.uint8)
    m[y0:y1, x0:x1] = (np.abs(L[y0:y1, x0:x1].astype(np.int16) - smooth[y0:y1, x0:x1]) > 4).astype(np.uint8) * 255
    m = cv2.dilate(m, np.ones((5, 5), np.uint8))
    # The LCD text and its glow.
    lx0, ly0, lx1, ly1 = g["lcd"]
    glass = L[ly0 + 4:ly1 - 4, lx0 + 4:lx1 - 4]
    lm = (glass.astype(np.int16) > np.median(glass) + 5).astype(np.uint8) * 255
    m[ly0 + 4:ly1 - 4, lx0 + 4:lx1 - 4] |= cv2.dilate(lm, np.ones((9, 9), np.uint8))
    u8 = cv2.inpaint(u8, m, 5, cv2.INPAINT_TELEA)
    out = u8.astype(np.float64)
    # The handle and the shadow round it: each column takes the panel's
    # own value in that column, from rows well clear of the handle.
    hx0, hy0, hx1, hy1 = g["handle"]
    px0, py0, px1, py1 = g["panel"]
    rows = list(range(py0 + 30, hy0 - 12)) + list(range(hy1 + 40, py1 - 20))
    col = np.median(out[rows], axis=0)
    fill = np.zeros(L.shape, np.float32)
    fill[hy0:hy1, hx0:hx1] = 1
    fill = cv2.GaussianBlur(fill, (0, 0), 3)[..., None]
    out = out * (1 - fill) + col[None] * fill
    # The groove, empty all the way down: rows from its clean upper part,
    # and the lower end as the upper end turned over.
    sx0, sy0, sx1, sy1 = g["slot"]
    cx0, cx1 = sx0 - SLOT_PAD, sx1 + SLOT_PAD
    clean_rows = out[sy0 + 12:hy0 - 6, cx0:cx1]
    profile = clean_rows.mean(0)
    for y in range(sy0 + 12, sy1 - 10):
        out[y, cx0:cx1] = profile
    for y in range(sy1 - 10, sy1 + SLOT_PAD + 4):
        src = sy0 + (sy1 - y)
        out[y, cx0:cx1] = out[src, cx0:cx1]
    return out


def knob_sprite(orig, clean, box):
    x0, y0, x1, y1 = box
    o, c = orig[y0:y1, x0:x1], clean[y0:y1, x0:x1]
    d = np.abs(o - c).max(2)
    a = np.clip((d - 3) / 18.0, 0, 1)
    b_, g_, r_ = o[..., 0], o[..., 1], o[..., 2]
    a[(b_ > 70) & (g_ > 55) & (r_ < 0.6 * b_)] = 0   # the cyan level showing under it
    a = cv2.GaussianBlur(a, (0, 0), 0.6)
    a[a < 0.02] = 0
    col = np.where(a[..., None] > 0.02, c + (o - c) / np.maximum(a[..., None], 0.02), 0)
    return np.dstack([np.clip(col, 0, 255), a * 255]).astype(np.uint8)


def norm_rect(r, W, H):
    x0, y0, x1, y1 = r
    return [round(x0 / W, 5), round(y0 / H, 5), round((x1 - x0) / W, 5), round((y1 - y0) / H, 5)]


def rounded(h, w, box, radius, feather):
    m = np.zeros((h, w), np.float32)
    x0, y0, x1, y1 = [int(round(v)) for v in box]
    cv2.rectangle(m, (x0 + radius, y0), (x1 - radius, y1), 1, -1)
    cv2.rectangle(m, (x0, y0 + radius), (x1, y1 - radius), 1, -1)
    for cx, cy in ((x0 + radius, y0 + radius), (x1 - radius, y0 + radius), (x0 + radius, y1 - radius), (x1 - radius, y1 - radius)):
        cv2.circle(m, (cx, cy), radius, 1, -1)
    return cv2.GaussianBlur(m, (0, 0), feather)


def surface(plate, box, ring=12):
    """A smooth quadratic fitted to the plate round box, per channel."""
    H, W = plate.shape[:2]
    x0, y0, x1, y1 = box
    X0, Y0, X1, Y1 = max(0, x0 - ring), max(0, y0 - ring), min(W, x1 + ring), min(H, y1 + ring)
    ys, xs = np.mgrid[Y0:Y1, X0:X1]
    inside = (xs >= x0) & (xs < x1) & (ys >= y0) & (ys < y1)
    pts = ~inside
    def basis(x, y):
        x = (x - x0) / 100.0; y = (y - y0) / 100.0
        return np.stack([np.ones_like(x), x, y, x * x, x * y, y * y], -1)
    A = basis(xs[pts].astype(float), ys[pts].astype(float))
    gy, gx = np.mgrid[y0:y1, x0:x1]
    B = basis(gx.astype(float), gy.astype(float))
    out = np.zeros((y1 - y0, x1 - x0, 3))
    for c in range(3):
        k = np.linalg.lstsq(A, plate[Y0:Y1, X0:X1, c][pts], rcond=None)[0]
        out[..., c] = B @ k
    return out


def layout_entry(g, W, H, mapx, mapy, scale, knob_px):
    sx0, sy0, sx1, sy1 = g["slot"]
    # The handle stays inside the panel at both ends, so the scale (drawn
    # on the travel) is a little shorter than the render's.
    kh = knob_px[1] * scale
    px0, py0, px1, py1 = g["panel"]
    hi = max(mapy(g["ticks"][0]), mapy(py0) + KNOB_ANCHOR * kh + 6)
    lo = min(mapy(g["ticks"][1]), mapy(py1) - (1 - KNOB_ANCHOR) * kh - 6)
    return {
        "slot": norm_rect((mapx(sx0), mapy(sy0), mapx(sx1), mapy(sy1)), W, H),
        "x": round(mapx((sx0 + sx1) / 2) / W, 5),
        "travel": [round(lo / H, 5), round(hi / H, 5)],
        "knob": [round(knob_px[0] * scale / W, 5), round(knob_px[1] * scale / H, 5)],
        "knob_anchor": round(KNOB_ANCHOR, 4),
        "level_width": round(g["level_w"] * scale / W, 5),
        "main_ticks": [round(mapx(g["main"][0]) / W, 5), round(mapx(g["main"][1]) / W, 5)],
        "minor_ticks": [round(mapx(g["minor"][0]) / W, 5), round(mapx(g["minor"][1]) / W, 5)],
        "label_x": round(mapx(g["label_x"]) / W, 5),
        "label_height": round(g["label_h"] * scale / H, 5),
    }


def main(render_path, theme_dir):
    render = cv2.imread(render_path).astype(np.float64)
    lay_path = os.path.join(theme_dir, "layout.json")
    lay = json.load(open(lay_path))

    # --- Desk: 1:1.
    plate_path = os.path.join(theme_dir, "desk_plate.png")
    plate = cv2.imread(plate_path).astype(np.float64)
    H, W = plate.shape[:2]
    ox, oy = ORIGIN["desk"]
    crop = render[oy:oy + H, ox:ox + W] * gain(plate, render[oy:oy + H, ox:ox + W])
    clean = clean_panel(crop, DESK)
    knob = knob_sprite(crop, clean, KNOB)
    x0, y0, x1, y1 = DESK["region"]
    a = rounded(H, W, (x0 + 6, y0 + 6, x1 - 6, y1 - 6), 4, 3)[..., None]
    plate = plate * (1 - a) + clean * a
    cv2.imwrite(plate_path, np.clip(plate, 0, 255).astype(np.uint8))
    cv2.imwrite(os.path.join(theme_dir, "desk_vfader_knob.png"), knob)
    cv2.imwrite(os.path.join(theme_dir, "full_vfader_knob.png"), knob)
    kx0, ky0, kx1, ky1 = KNOB
    knob_px = (kx1 - kx0, ky1 - ky0)
    desk = lay["screens"]["desk"]
    desk.pop("dial", None)
    ident = lambda v: v
    desk["vfader"] = layout_entry(DESK, W, H, ident, ident, 1.0, knob_px)
    desk["lcds"]["lcd_volume"] = norm_rect(DESK["lcd"], W, H)
    print("desk", desk["vfader"], desk["lcds"]["lcd_volume"])

    # --- Full Deck: label, panel and LCD scaled into the old column.
    plate_path = os.path.join(theme_dir, "full_plate.png")
    plate = cv2.imread(plate_path).astype(np.float64)
    H, W = plate.shape[:2]
    ox, oy = ORIGIN["full"]
    crop = render[oy:oy + H, ox:ox + W] * gain(plate, render[oy:oy + H, ox:ox + W])
    clean = clean_panel(crop, FULL)
    F = FULL
    sx0, sy0, sx1, sy1 = F["source"]
    s = (F["bottom"] - F["top"]) / (sy1 - sy0)
    panel_cx = (F["objects"][1][0] + F["objects"][1][2]) / 2
    mapx = lambda x: F["centre_x"] + (x - panel_cx) * s
    mapy = lambda y: F["top"] + (y - sy0) * s
    dx0, dy0, dx1, dy1 = F["dest"]
    canvas = surface(plate, F["dest"])
    canvas += np.random.default_rng(7).normal(0, 1.2, canvas.shape[:2])[..., None]
    # The scaled source, placed on a full-size layer.
    dw, dh = int(round((sx1 - sx0) * s)), int(round((sy1 - sy0) * s))
    part = cv2.resize(clean[sy0:sy1, sx0:sx1], (dw, dh), interpolation=cv2.INTER_AREA)
    px, py = int(round(mapx(sx0))), int(round(mapy(sy0)))
    layer = np.zeros_like(plate); alpha = np.zeros(plate.shape[:2], np.float32)
    layer[py:py + dh, px:px + dw] = part
    for ob in F["objects"]:
        box = (mapx(ob[0]), mapy(ob[1]), mapx(ob[2]), mapy(ob[3]))
        alpha = np.maximum(alpha, rounded(H, W, box, 10, 5))
    region = plate[dy0:dy1, dx0:dx1].copy()
    la = alpha[dy0:dy1, dx0:dx1, None]
    region = canvas * (1 - la) + layer[dy0:dy1, dx0:dx1] * la
    edge = rounded(H, W, (dx0 + 5, dy0 + 5, dx1 - 5, dy1 - 5), 4, 3)[dy0:dy1, dx0:dx1, None]
    plate[dy0:dy1, dx0:dx1] = plate[dy0:dy1, dx0:dx1] * (1 - edge) + region * edge
    cv2.imwrite(plate_path, np.clip(plate, 0, 255).astype(np.uint8))
    full = lay["screens"]["full"]
    full.pop("dial", None)
    full["faders"] = [f for f in full["faders"] if f["id"] != "volume"]
    full["vfader"] = layout_entry(F, W, H, mapx, mapy, s, knob_px)
    lx0, ly0, lx1, ly1 = F["lcd"]
    full["lcds"]["lcd_volume"] = norm_rect((mapx(lx0), mapy(ly0), mapx(lx1), mapy(ly1)), W, H)
    print("full", round(s, 4), full["vfader"], full["lcds"]["lcd_volume"])

    with open(lay_path, "w") as f:
        json.dump(lay, f, indent=1)
        f.write("\n")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
