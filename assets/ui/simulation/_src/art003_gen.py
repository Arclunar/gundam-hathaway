"""ART-003 generator: SVG sources for the Xi cockpit console + panorama art.

Run:  python assets/ui/simulation/_src/art003_gen.py
Then: assets/ui/simulation/_src/rasterize.sh  (SVG -> PNG 1x/2x via ImageMagick/librsvg)

All geometry lives here so SVG, PNG and the Blender mockups stay in sync.
Console coordinates: 1920x1080 px (touch screen). Panorama glyphs: 1 unit = 0.02 deg,
so a point (x, y) maps to cockpit_panorama.gd `_glyph` offsets as Vector2(x/50, -y/50).
"""
import math
import re, os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CON = os.path.join(ROOT, "console")
PAN = os.path.join(ROOT, "panorama")

# Palette sampled from film-2 frames (see spec.md §1). Approximation unless noted.
P = {
    "con_bg": "#161A34",        # screen field, hubui/中央平全周天 dominant
    "con_bg_lit": "#243759",    # lit field, 中央屏正面
    "con_panel": "#25294D",     # recessed panel
    "con_plate": "#3D426D",     # raised rail plate
    "con_plate_hi": "#4A5B8E",  # plate highlight / press flash fill
    "con_line": "#DADBDE",      # bright line ink (measured mean of L>90 pixels)
    "con_line_mid": "#A3A3A6",  # key outline / grey-white keys
    "con_line_dim": "#6E7396",  # secondary hairlines (estimated, mix of line+field)
    "con_key_dark": "#454873",
    "dial_rose": "#9C7C8C",     # dial annulus (estimated; frames are motion-blurred)
    "dial_rose_dark": "#433D4E",
    "amber": "#D6B055",         # dial digits
    "amber_hi": "#F6F3A0",
    "red": "#D10D04",           # bezel indicator bar (measured)
    "pan_ink": "#C8CCDC",       # panorama line ink, used at alpha 0.55
    "pan_shell": "#2A2E44",     # side-wall shell plates, alpha 0.35
    "pan_red": "#C2453C",       # side shield chevrons / centre tag (estimated)
    "msl_core": "#FFFFFF",      # missile roundel (导弹来袭.jpg)
    "mk_label": "#C8906C",      # warm type label MS / SFS (飞行物标志/全周天2, estimated)
    "mk_band": "#8FA4D8",       # broad translucent selection bars (飞行物标志, alpha 0.35)
    "mk_vbar": "#A8A6D0",       # near-target V bars (全周天2, alpha 0.6)
}
FONT = "Bahnschrift, 'Bahnschrift SemiCondensed', 'Segoe UI', sans-serif"


# ART-005 console v2 palette (启动时中控台视角 / 中控台视角, sampled 2026-12-05).
P2 = {
    "bezel": "#17171D", "bezel_edge": "#292931", "field": "#0B0C1D", "base": "#202657", "base_lit": "#2B3370",
    "plate": "#343A89", "plate_hi": "#505AA1", "line": "#91A1EF", "line_mid": "#708DE3", "line_dim": "#4B579E",
    "text": "#D6DCFA", "side_base": "#111127", "side_plate": "#2D2B51", "mech": "#5E5899", "mech_hi": "#8C8AD4",
    "rose": "#8A7096", "rose_dark": "#473962", "red": "#E03A1E",
}


def svg(w, h, body, bg=None):
    b = f'<rect width="{w}" height="{h}" fill="{bg}"/>' if bg else ""
    return (f'<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="{w}" height="{h}" '
            f'viewBox="0 0 {w} {h}">{b}{body}</svg>')


def pts(points):
    return " ".join(f"{x:.1f},{y:.1f}" for x, y in points)


CASING = {"on": False}   # panorama only: dark under-stroke so pale ink survives bright skies (Original)
CASING_COL, CASING_OP, CASING_EXTRA = "#0B0E1A", 0.40, 3.0


def line(points, col, w=1.5, op=1.0, close=False, fill="none", fop=1.0, dash=None, join="miter"):
    tag = "polygon" if close else "polyline"
    d = f' stroke-dasharray="{dash}"' if dash else ""
    casing = ""
    if CASING["on"]:
        casing = (f'<{tag} points="{pts(points)}" fill="none" stroke="{CASING_COL}" stroke-width="{w + CASING_EXTRA}" '
                  f'stroke-opacity="{CASING_OP * min(1.0, op * 1.6):.2f}" stroke-linejoin="{join}"{d}/>')
    return casing + (f'<{tag} points="{pts(points)}" fill="{fill}" fill-opacity="{fop}" stroke="{col}" '
            f'stroke-width="{w}" stroke-opacity="{op}" stroke-linejoin="{join}"{d}/>')


def text(x, y, s, size, col, anchor="middle", op=1.0, weight=600, spacing=1.5):
    if CASING["on"]:  # same casing for panorama labels, via SVG paint-order
        return (f'<text x="{x:.1f}" y="{y:.1f}" font-family="{FONT}" font-size="{size}" font-weight="{weight}" '
                f'letter-spacing="{spacing}" fill="{col}" fill-opacity="{op}" stroke="{CASING_COL}" stroke-opacity="{CASING_OP}" '
                f'stroke-width="{CASING_EXTRA}" paint-order="stroke" text-anchor="{anchor}">{s}</text>')
    return (f'<text x="{x:.1f}" y="{y:.1f}" font-family="{FONT}" font-size="{size}" font-weight="{weight}" '
            f'letter-spacing="{spacing}" fill="{col}" fill-opacity="{op}" text-anchor="{anchor}">{s}</text>')


def offset(points, dx, dy):
    return [(x + dx, y + dy) for x, y in points]


def scale_about(points, c, k):
    return [(c[0] + (x - c[0]) * k, c[1] + (y - c[1]) * k) for x, y in points]


def rail(points, width=12):
    """Raised plate rail as seen in film: dark under-stroke, plate, bright lip, dim echo."""
    return (line(points, "#0B0E20", width + 4) + line(points, P["con_plate"], width)
            + line(offset(points, 0, -width / 2 + 1), P["con_line"], 1.6, 0.9)
            + line(offset(points, 0, width / 2 + 7), P["con_line_dim"], 1.0, 0.6))


# ---------------------------------------------------------------- console keys
HEX_W, HEX_H = 136, 92          # drawn size; hit box is 140x104 (spec §3)


def hex_pts(cx, cy, w=HEX_W, h=HEX_H):
    a, b = w / 2, h / 2
    return [(cx - a * 0.70, cy - b), (cx + a * 0.70, cy - b), (cx + a, cy), (cx + a * 0.70, cy + b),
            (cx - a * 0.70, cy + b), (cx - a, cy)]


STATES = ["normal", "pressed", "active", "disabled", "rejected", "armed"]


def hex_key(cx, cy, state, label="", sub=""):
    o = hex_pts(cx, cy)
    i = scale_about(o, (cx, cy), 0.80)
    fill, edge, ew, inner, lab = P["con_panel"], P["con_line_mid"], 1.6, P["con_plate"], P["con_line_mid"]
    extra = ""
    if state == "pressed":       # finger down: thicker, brighter stroke and lifted fill
        fill, edge, ew, inner, lab = P["con_plate_hi"], P["con_line"], 3.2, P["con_line"], "#F7F7F8"
    elif state == "active":      # selected page / engaged mode
        fill, edge, ew, inner, lab = P["con_bg_lit"], P["con_line"], 2.2, P["con_line_mid"], P["con_line"]
        extra += line([(cx - 34, cy + HEX_H / 2 - 7), (cx + 34, cy + HEX_H / 2 - 7)], P["con_line"], 3.0)
        for s in (-1, 1):
            extra += line([(cx + s * (HEX_W / 2 + 8), cy - 14), (cx + s * (HEX_W / 2 + 14), cy),
                           (cx + s * (HEX_W / 2 + 8), cy + 14)], P["con_line"], 1.6)
    elif state == "disabled":
        fill, edge, ew, inner, lab = P["con_bg"], P["con_key_dark"], 1.2, P["con_key_dark"], "#6A6D8A"
        for k in range(3):
            x = cx - 30 + k * 22
            extra += line([(x, cy + 30), (x + 16, cy + 14)], P["con_key_dark"], 1.2, 0.8)
    elif state == "rejected":    # command refused: red stroke (blinks twice at runtime)
        fill, edge, ew, inner, lab = P["con_panel"], P["red"], 2.6, "#6B1A20", P["con_line_mid"]
    elif state == "armed":       # dangerous action waiting for 2nd tap
        fill, edge, ew, inner, lab = "#2A1A2C", P["red"], 2.2, P["red"], "#F7F7F8"
        for sx in (-1, 1):
            for sy in (-1, 1):
                x0, y0 = cx + sx * (HEX_W / 2 + 6), cy + sy * (HEX_H / 2 + 6)
                extra += line([(x0 - sx * 18, y0), (x0, y0), (x0, y0 - sy * 14)], P["red"], 2.0)
        label, sub = "CONFIRM", label
    body = line(o, edge, ew, close=True, fill=fill) + line(i, inner, 1.0, 0.8, close=True)
    body += line([(cx - 4, cy - HEX_H / 2 + 8), (cx + 4, cy - HEX_H / 2 + 8)], inner, 1.2)  # top notch
    body += extra
    if label:
        body += text(cx, cy + (2 if not sub else -4), label, 19, lab)
    if sub:
        body += text(cx, cy + 20, sub, 12, lab, op=0.8)
    return body


def speaker(cx, cy, k, col, muted):
    """Speaker glyph; muted adds a diagonal slash instead of sound waves (not alarm red)."""
    body = [(cx - 14 * k, cy - 7 * k), (cx - 6 * k, cy - 7 * k), (cx + 4 * k, cy - 15 * k), (cx + 4 * k, cy + 15 * k),
            (cx - 6 * k, cy + 7 * k), (cx - 14 * k, cy + 7 * k)]
    b = line(body, col, 1.8 * k, close=True)
    if muted:
        b += line([(cx - 18 * k, cy + 16 * k), (cx + 22 * k, cy - 16 * k)], col, 2.6 * k)
    else:
        for r in (9, 16):
            p = [(cx + 6 * k + r * k * math.cos(t), cy + r * k * math.sin(t)) for t in [x * 0.1 - 0.7 for x in range(15)]]
            b += line(p, col, 1.6 * k)
    return b


def mute_key(cx, cy, state):
    """Original: ALARM key. 'sound' = normal look; 'muted' = amber outline + slashed speaker."""
    if state == "muted":
        o = hex_pts(cx, cy)
        b = line(o, P["amber"], 2.4, close=True, fill="#2A2618") + line(scale_about(o, (cx, cy), 0.80), P["amber"], 1.0, 0.6, close=True)
        b += speaker(cx - 42, cy - 2, 0.9, P["amber"], True)
        b += text(cx + 24, cy - 2, "MUTED", 16, P["amber"]) + text(cx + 24, cy + 18, "ALARM", 12, P["amber"], op=0.8)
        return b
    b = hex_key(cx, cy, state if state != "sound" else "normal")
    col = {"pressed": P["con_line"], "disabled": "#6A6D8A"}.get(state, P["con_line_mid"])
    b += speaker(cx - 46, cy - 2, 0.9, col, False)
    b += text(cx + 26, cy - 2, "ALARM", 16, col) + text(cx + 26, cy + 18, "SOUND", 12, col, op=0.8)
    return b


def alarm_muted_tag():
    """Original: persistent main-screen tag (screen space, 4K px). Ink text, amber slash."""
    b = line([(0, 0), (250, 0), (262, 14), (262, 56), (12, 56), (0, 42)], P["pan_ink"], 2.5, 0.6, close=True,
             fill=P["pan_shell"], fop=0.45)
    b += speaker(34, 28, 1.0, P["pan_ink"], False).split("<polyline")[0]  # body only
    b += line([(16, 44), (54, 12)], P["amber"], 3.0)
    b += text(66, 38, "ALARM MUTED", 24, P["pan_ink"], anchor="start", op=0.85, weight=600)
    return b


ROW_W, ROW_H = 236, 72   # contact row, hit box = full row (1920x1080 console px)


def contact_row(x, y, state, typ="MS", name="GERBERA", dist="6.2", bearing=-35):
    """v2 enemy list row (Original layout, glyphs reuse the panorama marker language).
    states: normal / pressed / selected (lock.target) / locked (lock.locked) / lost / rejected"""
    W_, H_ = ROW_W, ROW_H
    fill, edge, ew, txt = P["con_panel"], P["con_line_mid"], 1.4, P["con_line_mid"]
    if state == "pressed": fill, edge, ew, txt = P["con_plate_hi"], P["con_line"], 3.2, "#F7F7F8"
    if state == "selected": fill, edge, ew, txt = P["con_bg_lit"], P["con_line"], 2.2, P["con_line"]
    if state == "locked": fill, edge, ew, txt = "#2A2618", P["amber"], 2.4, P["con_line"]
    if state == "lost": fill, edge, ew, txt = P["con_bg"], P["con_key_dark"], 1.2, "#6A6D8A"
    if state == "rejected": edge, ew = P["red"], 2.6
    body = [(x + 12, y), (x + W_, y), (x + W_, y + H_), (x, y + H_), (x, y + 12)]
    b = line(body, edge, ew, close=True, fill=fill, dash="8 6" if state == "lost" else None)
    gx, gy = x + 30, y + H_ / 2
    g_col = P["amber"] if state == "locked" else (P["con_line"] if state in ("selected", "pressed") else txt)
    tri = [(gx - 14, gy - 9), (gx + 14, gy - 9), (gx, gy + 13)]
    b += line(tri, g_col, 2, close=True, fill=g_col if state == "locked" else "none", fop=0.35)
    for d in (-1, 1):
        b += line([(gx + d * 18, gy - 4), (gx + d * 8, gy - 4)], g_col, 2)
    if state in ("selected", "locked"):   # mini H brackets from target_selected
        for d in (-1, 1):
            b += line([(gx + d * 22, gy - 14), (gx + d * 25, gy + 12)], g_col, 2)
    if state == "locked":
        for sx, sy in ((x - 6, y - 6), (x + W_ + 6, y - 6), (x - 6, y + H_ + 6), (x + W_ + 6, y + H_ + 6)):
            dx = 14 if sx < x else -14; dy = 12 if sy < y else -12
            b += line([(sx + dx, sy), (sx, sy), (sx, sy + dy)], P["amber"], 2.4)
    b += text(x + 58, y + 30, typ, 14, P["mk_label"], anchor="start", op=0.9 if state != "lost" else 0.4, weight=500)
    b += text(x + 58, y + 54, name, 17, txt, anchor="start", weight=600, spacing=0.5)
    b += text(x + W_ - 12, y + 30, dist, 18, P["amber"] if state != "lost" else "#6A6D8A", anchor="end", weight=500)
    b += text(x + W_ - 12, y + 44, "km", 11, txt, anchor="end", op=0.7)
    if bearing is None:   # runtime blank: game draws bearing (if known) and text itself
        return b
    a_ = math.radians(bearing - 90); bx, by = x + W_ - 26, y + 58   # relative bearing arrow
    tip = (bx + 9 * math.cos(a_), by + 9 * math.sin(a_))
    l_ = (bx + 7 * math.cos(a_ + 2.5), by + 7 * math.sin(a_ + 2.5)); r_ = (bx + 7 * math.cos(a_ - 2.5), by + 7 * math.sin(a_ - 2.5))
    b += line([l_, tip, r_], txt, 1.8)
    return b


def lamp_hex(cx, cy, state, label="", value=""):
    """Small side-column hexagon (status lamp). Non-interactive except EXIT."""
    w, h = 104, 84
    o = hex_pts(cx, cy, w, h)
    col = {"normal": P["con_line_mid"], "active": P["con_line"], "disabled": P["con_key_dark"]}.get(state, P["con_line_mid"])
    fill = P["con_bg_lit"] if state == "active" else P["con_panel"]
    b = line(o, col, 1.4, close=True, fill=fill) + line(scale_about(o, (cx, cy), 0.78), P["con_plate"], 1.0, close=True)
    if label:
        b += text(cx, cy - 6, label, 14, col)
    if value:
        b += text(cx, cy + 16, value, 15, P["amber"] if state != "disabled" else "#6A6D8A", weight=500)
    return b


def tri_key(cx, cy, ang, r=26, col=None, fill=None):
    """Grey-white triangular dial key (中央屏正面: keys around each dial)."""
    col = col or P["con_line"]
    fill = fill or P["con_line_mid"]
    p = [(cx + r * math.cos(ang + k * 2 * math.pi / 3), cy + r * math.sin(ang + k * 2 * math.pi / 3)) for k in range(3)]
    return line(p, col, 1.6, close=True, fill=fill, fop=0.85) + line(scale_about(p, (cx, cy), 0.55), P["con_key_dark"], 1.2, close=True)


def dial(cx, cy, r, needle_deg=None, digits=None, mirrored=False):
    b = ""
    b += f'<circle cx="{cx}" cy="{cy}" r="{r + 14}" fill="#1A1D36"/>'
    for k in range(5):  # rose annulus: stacked bands with recessed joints
        rr = r - k * 7
        col = P["dial_rose"] if k % 2 == 0 else P["dial_rose_dark"]
        b += f'<circle cx="{cx}" cy="{cy}" r="{rr}" fill="none" stroke="{col}" stroke-width="{5 if k % 2 == 0 else 2}" stroke-opacity="0.85"/>'
    for s in range(6):
        a = s * math.pi / 3 + (0.3 if mirrored else 0.0)
        b += line([(cx + (r - 30) * math.cos(a), cy + (r - 30) * math.sin(a)), (cx + (r + 4) * math.cos(a), cy + (r + 4) * math.sin(a))], "#141729", 4)
    for n in range(48):
        a = n * math.tau / 48
        l = 14 if n % 4 == 0 else 7
        rr = r - 40
        b += line([(cx + rr * math.cos(a), cy + rr * math.sin(a)), (cx + (rr - l) * math.cos(a), cy + (rr - l) * math.sin(a))], P["con_line_dim"], 1.2)
    b += f'<circle cx="{cx}" cy="{cy}" r="{r - 62}" fill="none" stroke="{P["con_line_dim"]}" stroke-width="1"/>'
    if needle_deg is not None:
        a = math.radians(needle_deg - 90)
        tip = (cx + (r - 48) * math.cos(a), cy + (r - 48) * math.sin(a))
        n = (math.cos(a + math.pi / 2) * 6, math.sin(a + math.pi / 2) * 6)
        b += line([tip, (cx + n[0], cy + n[1]), (cx - n[0], cy - n[1])], P["amber"], 1.6, close=True, fill=P["amber"], fop=0.5)
    if digits:
        b += text(cx, cy + 50, digits, 30, P["amber"], weight=500, spacing=3)
    return b


def cheek(cx, cy, r, side):
    shape = [(-0.8, -0.72), (-0.35, -1.18), (0.38, -1.05), (1.05, 0.38), (0.5, 0.92), (-0.72, 0.82), (-1.04, 0.22)]
    p = [(cx + x * side * r, cy + y * r) for x, y in shape]
    b = line(p, P["con_line_mid"], 1.4, close=True, fill="#1C2040")
    b += line(scale_about(p, (cx, cy), 0.93), P["con_plate"], 6, close=True)
    b += line(scale_about(p, (cx, cy), 0.93), P["con_line"], 1.0, 0.7, close=True)
    return b


# ---------------------------------------------------------------- console layout
W, H = 1920, 1080
DIAL_L, DIAL_R, DIAL_RAD = (470, 690), (1450, 690), 150
BOTTOM_Y = 1000
BOTTOM_X = [148 + i * 147 for i in range(6)] + [1772 - (5 - i) * 147 for i in range(6)]
SIDE_X = (66, 1854)
SIDE_Y = [230 + i * 112 for i in range(6)]
TOP_KEYS = [(840, 268), (960, 282), (1080, 268)]
CENTER_AREA = (690, 300, 540, 520)   # x, y, w, h reserved for live page (radar/suit/terrain)

# Real-function binding (spec §4). state is only for the mockup.
BOTTOM_KEYS = [
    ("RADAR", "PAGE", "active"), ("SUIT", "PAGE", "normal"), ("TERRAIN", "PAGE", "normal"),
    ("BRIGHT", "100%", "normal"), ("TEXT", "S", "normal"), ("VIEW", "CENTER", "pressed"),
    ("RELOAD", "RFL", "normal"), ("WEAPON", "", "disabled"), ("TARGET", "CYCLE", "normal"),
    ("FLARE", "", "rejected"), ("FORM", "", "normal"), ("REPAIR", "N/A", "disabled"),
]
LEFT_LAMPS = [("AP", "347"), ("I-F", "574"), ("RFL", "6/6"), ("MSL", "150"), ("LOCK", "ON"), ("LIVE", "")]
RIGHT_LAMPS = [("PWR", "N/A"), ("SNS", "N/A"), ("DMG", "N/A"), ("ALARM", ""), ("", ""), ("EXIT", "")]


def console_static():
    """Static plate artwork: draw once as the background texture (no live data, no keys)."""
    b = ('<defs><radialGradient id="g" cx="50%" cy="48%" r="70%">'
         f'<stop offset="0" stop-color="{P["con_bg_lit"]}"/><stop offset="1" stop-color="{P["con_bg"]}"/>'
         '</radialGradient></defs>')
    b += f'<rect width="{W}" height="{H}" fill="url(#g)"/>'
    b += line([(18, 18), (W - 18, 18), (W - 18, H - 18), (18, H - 18)], P["con_line_dim"], 1.0, 0.6, close=True)
    # Upper V-wing rail and lower funnel rail (中央屏正面 / 中央平全周天).
    wing = [(150, 170), (250, 96), (760, 96), (900, 214), (1020, 214), (1160, 96), (1670, 96), (1770, 170)]
    b += rail(wing, 14)
    funnel = [(150, 196), (250, 470), (330, 470), (640, 880), (1280, 880), (1590, 470), (1670, 470), (1770, 196)]
    b += rail(funnel, 12)
    for k in (1, 2):
        b += line(offset(wing, 0, 22 + k * 10), P["con_line_dim"], 1.0, 0.45)
    # Wave marks either side of the V notch ("\/\/\/ | /\/\/\" in film; meaning unverified).
    for s in (-1, 1):
        zz = [(960 + s * (40 + k * 16), 56 + (0 if k % 2 else 14)) for k in range(9)]
        b += line(zz, P["con_line_dim"], 1.2, 0.8)
        b += line([(960 + s * 26, 46), (960 + s * 26, 80)], P["con_line_mid"], 1.4)
        # Double chevrons in the shoulder panels.
        x0 = 960 + s * 640
        for k in range(2):
            x = x0 + s * k * 22
            b += line([(x - s * 12, 150), (x, 164), (x - s * 12, 178)], P["con_line_mid"], 1.8)
        b += line([(x0 - s * 210, 164), (x0 - s * 40, 164)], P["con_line_dim"], 1.0)
    # Diagonal panel hatching (dark stripes visible across the film's main field).
    for k in range(9):
        x = 420 + k * 120
        b += line([(x, 230), (x + 120, 860)], "#1E2547", 26, 0.35)
    # Dial cheeks and dials (needles drawn live; see dial() for geometry).
    b += cheek(*DIAL_L, 200, 1) + cheek(*DIAL_R, 200, -1)
    b += dial(*DIAL_L, DIAL_RAD) + dial(*DIAL_R, DIAL_RAD, mirrored=True)
    for (cx, cy), s in ((DIAL_L, 1), (DIAL_R, -1)):
        for k in range(4):
            a = math.radians(-60 + k * 30) if s > 0 else math.radians(240 - k * 30)
            b += tri_key(cx + (DIAL_RAD + 34) * math.cos(a), cy + (DIAL_RAD + 34) * math.sin(a), a + math.pi, 22)
    # Live page frame: four clipped corner brackets only (page content is drawn by code).
    x, y, w, h = CENTER_AREA
    for sx, sy in ((0, 0), (1, 0), (0, 1), (1, 1)):
        px, py = x + sx * w, y + sy * h
        dx, dy = (1 if sx == 0 else -1), (1 if sy == 0 else -1)
        b += line([(px + dx * 36, py), (px, py), (px, py + dy * 36)], P["con_line_mid"], 1.6)
    # Lower centre: three trapezoid keys under the page (film: 3 small keys) - decorative sockets.
    for k in range(3):
        cx = 900 + k * 60
        b += line([(cx - 20, 900), (cx + 20, 900), (cx + 12, 924), (cx - 12, 924)], P["con_line_mid"], 1.4, close=True, fill=P["con_plate"])
    # Side lamp sockets and bottom key bed.
    for sx in SIDE_X:
        b += line([(sx, SIDE_Y[0] - 64), (sx, SIDE_Y[-1] + 64)], P["con_plate"], 3, 0.8)
    bed = [(96, BOTTOM_Y - 60), (W - 96, BOTTOM_Y - 60), (W - 60, BOTTOM_Y), (W - 96, BOTTOM_Y + 60), (96, BOTTOM_Y + 60), (60, BOTTOM_Y)]
    b += line(bed, P["con_line_dim"], 1.2, close=True, fill="#11142A")
    b += line([(960, BOTTOM_Y - 46), (960, BOTTOM_Y + 46)], P["con_line_mid"], 1.4)
    for s in (-1, 1):
        for k in range(2):
            x = 960 + s * (20 + k * 16)
            b += line([(x - s * 8, BOTTOM_Y - 12), (x, BOTTOM_Y), (x - s * 8, BOTTOM_Y + 12)], P["con_line_mid"], 1.6)
    # Edge tick ladders.
    for s in (-1, 1):
        x = 960 + s * 838
        for n in range(26):
            yy = 140 + n * 30
            if 160 < yy < 900:
                b += line([(x, yy), (x - s * (12 if n % 3 == 0 else 6), yy)], P["con_line_dim"], 1.0)
    return b


def console_mockup():
    b = console_static()
    # Live page placeholder (RADAR): real game draws this via cockpit_surface._draw_radar().
    x, y, w, h = CENTER_AREA
    c = (x + 150, y + h / 2)   # RADAR page: radar on the left half, contact list on the right
    for fr in (0.33, 0.66):
        for q in range(4):
            a0 = q * math.pi / 2 + 0.22
            p = [(c[0] + 200 * fr * math.cos(a0 + t * 0.55 / 8), c[1] + 200 * fr * math.sin(a0 + t * 0.55 / 8)) for t in range(9)]
            b += line(p, P["con_line_dim"], 1.2)
    b += line([(c[0], c[1] - 10), (c[0] + 8, c[1] + 8), (c[0] - 8, c[1] + 8)], P["con_line"], 1.6, close=True)
    for (dx, dy) in ((-70, -60), (40, -110), (95, 30)):
        q = (c[0] + dx, c[1] + dy)
        b += line([(q[0] - 12, q[1] - 8), (q[0] + 12, q[1] - 8), (q[0], q[1] + 12)], P["con_line"], 1.6, close=True)
    b += text(c[0], y + h - 14, "RADAR 6.5 km", 15, P["con_line_mid"])
    rows = [("locked", "MS", "GERBERA", "6.2", -35), ("selected", "SFS", "SFS-02", "8.9", 20),
            ("normal", "MS", "MESSER A", "11.4", 70), ("pressed", "MS", "MESSER B", "12.0", 95),
            ("normal", "UNKNOWN", "CONTACT 5", "17.3", -140), ("lost", "MS", "MESSER C", "--", 0)]
    for i, (st, ty, nm, ds, br) in enumerate(rows):
        b += contact_row(x + 300, y + 22 + i * 80, st, ty, nm, ds, br)
    b += line([(x + 400, y + h + 4), (x + 418, y + h + 14), (x + 436, y + h + 4)], P["con_line_mid"], 1.6)  # more below
    b += text(x + 8, y + 30, "SPD 0836   ALT 00269", 20, P["con_line"], anchor="start", weight=500)
    # Live dial needles + digits (THRUST left, ROLL right).
    b += dial(*DIAL_L, DIAL_RAD, needle_deg=-40, digits="078") + dial(*DIAL_R, DIAL_RAD, needle_deg=6, digits="+0.0")
    b += text(DIAL_L[0], DIAL_L[1] + 84, "THRUST", 12, P["con_line_mid"])
    b += text(DIAL_R[0], DIAL_R[1] + 84, "ROLL", 12, P["con_line_mid"])
    for i, (lab, sub, st) in enumerate(BOTTOM_KEYS):
        b += hex_key(BOTTOM_X[i], BOTTOM_Y, st, lab, sub)
    for i, (lab, val) in enumerate(LEFT_LAMPS):
        b += lamp_hex(SIDE_X[0], SIDE_Y[i], "active" if lab == "LOCK" else "normal", lab, val)
    for i, (lab, val) in enumerate(RIGHT_LAMPS):
        if lab == "ALARM":
            b += mute_key(SIDE_X[1] - 34, SIDE_Y[i], "muted")
        elif lab == "EXIT":
            b += hex_key(SIDE_X[1] - 34, SIDE_Y[i], "armed", "EXIT").replace(f'font-size="19"', 'font-size="15"')
        else:
            b += lamp_hex(SIDE_X[1], SIDE_Y[i], "disabled" if lab else "disabled", lab, val)
    # Page indicator: the top three trapezoids mirror the selected page (non-interactive).
    for k, (cx, cy) in enumerate(TOP_KEYS):
        lit = k == 0
        p = [(cx - 36, cy - 22), (cx + 36, cy - 22), (cx + 24, cy + 22), (cx - 24, cy + 22)]
        b += line(p, P["con_line"] if lit else P["con_line_mid"], 2.0 if lit else 1.2, close=True,
                  fill=P["con_line_mid"] if lit else P["con_plate"], fop=0.9 if lit else 1)
    b += text(960, 862, "FLARE: REFUSED — NONE LEFT", 16, P["red"], weight=500)
    return b


# ---------------------------------------------------------------- panorama glyphs (units: 0.02 deg)
def _label(x, y, label):
    return text(x, y, label, 30, P["mk_label"], anchor="start", op=0.9, weight=500, spacing=2)


def target_far(label="MS"):
    """Far/normal contact (enemy.jpg): thin inverted triangle, short ticks through both
    sides at 1/3 height. 3.2 deg wide. Approximation."""
    ink, s_ = P["pan_ink"], 80
    o = [(-s_, -s_ * 0.6), (s_, -s_ * 0.6), (0, s_ * 0.8)]
    b = line(o, ink, 3, 0.85, close=True)
    for d in (-1, 1):
        x_in = d * s_ * 0.80
        b += line([(d * (s_ + 4), -s_ * 0.33), (x_in - d * 22, -s_ * 0.33)], ink, 3, 0.85)
    return b + _label(s_ * 0.55, s_ * 0.95, label)


def target_near(label="MS"):
    """Close contact (全周天2, 'MS' next to the Gerbera tank): big V of two broad translucent bars,
    a thin inner V and horizontal scan lines; dot matrix under the label. 5.6 deg wide. Approximation."""
    ink, vb = P["pan_ink"], P["mk_vbar"]
    w, h = 140, 150
    b = ""
    for d in (-1, 1):
        bar = [(d * w, -h), (d * (w - 26), -h), (d * 8, h * 0.95), (d * 30, h * 0.95)]
        b += line(bar, vb, 2, 0.75, close=True, fill=vb, fop=0.38)
    b += line([(-62, -48), (0, 50), (62, -48)], ink, 3, 0.85)
    b += line([(-88, -52), (88, -52)], ink, 2.5, 0.6)
    for y in (-100, 12, 72):
        b += line([(-w * 0.75 + abs(y) * 0.1, y), (w * 0.75 - abs(y) * 0.1, y)], ink, 2, 0.35)
    b += _label(52, 168, label)
    for r in range(2):
        for c in range(4 if r == 0 else 2):
            b += f'<rect x="{10 + c * 26 + (26 if r else 0)}" y="{196 + r * 26}" width="16" height="16" fill="{ink}" fill-opacity="0.35"/>'
    return b


def target_selected(label="SFS", locked=False, phase=0.0):
    """Fire-control selection (飞行物标志.jpg, SFS): triangle + inner offset triangle, H brackets
    left/right, and a rosette of broad translucent bars. phase = rosette rotation (deg).
    locked=True: Original - brackets close in, inner triangle gets a faint fill, rosette stops."""
    ink, band = P["pan_ink"], P["mk_band"]
    s_ = 80
    b = ""
    for k in range(3):  # three crossing groups of broad bars, 120 deg apart (triangular weave)
        a = math.radians(phase + k * 120 - 90)
        nx, ny = math.cos(a), math.sin(a)          # group normal
        tx, ty = -ny, nx                           # bar direction
        for off, L in ((96, 170), (122, 150), (150, 110)):
            cx, cy = nx * off, ny * off
            W = 13
            q = [(cx - tx * L - nx * W / 2, cy - ty * L - ny * W / 2), (cx + tx * L - nx * W / 2, cy + ty * L - ny * W / 2),
                 (cx + tx * L + nx * W / 2, cy + ty * L + ny * W / 2), (cx - tx * L + nx * W / 2, cy - ty * L + ny * W / 2)]
            b += line(q, band, 1, 0.0, close=True, fill=band, fop=0.30)
    o = [(-s_, -s_ * 0.55), (s_, -s_ * 0.55), (0, s_ * 0.85)]
    i = [(-s_ * 0.45, -s_ * 0.2), (s_ * 0.55, -s_ * 0.5), (0, s_ * 0.45)]
    b += line(o, ink, 3, 0.9, close=True)
    b += line(i, ink, 2.5, 0.8, close=True, fill=ink if locked else "none", fop=0.22)
    gap = 120 if not locked else 96
    for d in (-1, 1):
        b += line([(d * gap, -40), (d * (gap + 18), 30)], ink, 3, 0.85)
        b += line([(d * (gap + 6), -6), (d * (s_ * 0.55), -6)], ink, 2.5, 0.75)
    return b + _label(s_ * 0.2, s_ * 1.85, label)


def ally_chain(n=5):
    """Friendly contact (友军.jpg): chain of overlapping right-pointing triangles, each with short
    parallel tabs at its rear corners, laid along the ally's velocity. Approximation."""
    ink = P["pan_ink"]
    b = ""
    for k in range(n):
        x = k * 58
        y = (k % 2) * 10 - 5
        op = 0.35 + 0.55 * (k + 1) / n
        t = [(x - 50, y - 60), (x + 50, y), (x - 50, y + 60)]
        b += line(t, ink, 3, op, close=True)
        b += line([(x - 20, y - 66), (x - 20, y - 40)], ink, 3, op)
        b += line([(x - 20, y + 40), (x - 20, y + 66)], ink, 3, op)
    return b


MSL_INK = "#FEE3D6"   # warm white, sampled from the missile triangle reference (docs/issue/img_v3_02183_*.png)


def missile_marker(state):
    """ART-005 item 3 (Approximation, from docs/issue/img_v3_02183_*.png): thin warm-white triangle,
    apex = direction of flight (drawn pointing +x; code rotates it to the missile's screen velocity),
    missile glow sits on the middle of the rear edge, small inward hook where the lower edge meets the apex.
    Film size ~83x92 px @4K -> 150x165 units. 'tracked' adds Original cues: red dashed ring, MSL + range."""
    ink, red = MSL_INK, P["pan_red"]
    L, Hh = 150, 82                     # length along flight, half height
    rear, apex = -L * 0.4, L * 0.6      # origin = triangle centroid-ish, glow at rear-edge middle is (rear, 0)
    w = 5 if state == "tracked" else 4
    bx, by = apex + (rear - apex) * 0.22, Hh * 0.22                                   # lower edge breaks 22% back from the apex (film)
    # 12-10 user (film frame docs/issue/img_v3_02183_*.png, crop work/art/msl_marker/): the apex is CLOSED — the lower
    # edge leaves the apex and runs back ~62% of the way to the break, then a small gap, then the forward tick from the
    # rear part sticks out just below the edge. Earlier version left the whole apex-to-break span open (read as a cut corner).
    bx, by = apex + (rear - apex) * 0.35, Hh * 0.35        # film crop: the notch sits ~35% back from the apex
    sx, sy = apex + (bx - apex) * 0.88, by * 0.88           # apex stub almost reaches the notch (small gap)
    b = line([(sx, sy), (apex, 0), (rear, -Hh), (rear, Hh), (bx, by), (bx + 22, by)], ink, w, 0.95)
    if state == "tracked":
        b += f'<circle cx="0" cy="0" r="128" fill="none" stroke="{red}" stroke-width="3" stroke-opacity="0.6" stroke-dasharray="40 26"/>'
        b += text(140, -96, "MSL", 28, red, anchor="start", weight=500)
        b += text(140, -62, "1.8", 24, P["pan_ink"], anchor="start", op=0.8, weight=500)
    return b


def threat_icon(kind):
    """Original threat cues in film grammar: stacked chevrons + short label, red accent."""
    ink, red = P["pan_ink"], P["pan_red"]
    b = ""
    if kind == "aim":       # enemy muzzle pointing at us: open chevron pair, ink + red tip
        for k in range(2):
            y = -30 + k * 26
            b += line([(-46, y), (0, y + 26), (46, y)], red if k == 0 else ink, 4, 0.9)
        b += text(0, 66, "AIMED", 24, red, weight=500)
    elif kind == "lock":    # fire-control lock perceived: closed red triangle + double ring
        b += line([(-48, -36), (48, -36), (0, 44)], red, 4, close=True)
        b += line([(-30, -22), (30, -22), (0, 24)], red, 2.5, 0.7, close=True)
        b += text(0, 80, "LOCK", 24, red, weight=500)
    elif kind == "missile":  # inbound missile direction: stacked arrows like 友军.jpg trail
        for k in range(4):
            x = -60 + k * 22
            b += line([(x, -34), (x + 34, 0), (x, 34)], red if k == 3 else ink, 4, 0.9 - k * 0.1 if k < 3 else 1)
        b += text(-4, 72, "MSL", 24, red, weight=500)
    elif kind == "offscreen":  # edge arrow, any threat outside the view
        b += line([(-30, -40), (30, 0), (-30, 40), (-12, 0)], red, 3.5, close=True, fill=red, fop=0.35)
    return b


def low_band():
    """Forward lower band (中央平全周天 / 全周天): label + mirrored hex/arrow blocks."""
    ink = P["pan_ink"]
    b = text(0, 10, "MULTI-WALLED", 46, ink, op=0.75, weight=600) + text(0, 62, "PANORAMIC MONITOR", 46, ink, op=0.75, weight=600)
    b += line([(-60, -170), (0, -120), (60, -170)], ink, 6, 0.7)
    for k in range(3):
        y = 150 + k * 70
        col = P["pan_red"] if k == 1 else ink
        b += line([(-70, y + 40), (0, y), (70, y + 40)], col, 6, 0.7)
    for s in (-1, 1):
        # Clipped hex blocks with inner arrows (two per side).
        for n, (cx, w) in enumerate(((520, 200), (840, 230))):
            x = s * cx
            rel = [(-w / 2, -70), (w / 2, -70), (w / 2 + 60, 0), (w / 2, 70), (-w / 2, 70), (-w / 2 - 40, 0)]
            o = [(x + s * rx, ry) for rx, ry in rel]  # mirror the outline, keep winding valid
            b += line(o, ink, 5, 0.7, close=True, fill=P["pan_shell"], fop=0.35)
            b += line(scale_about(o, (x, 0), 0.78), ink, 3, 0.4, close=True)
            b += line([(x - s * 40, -36), (x + s * 20, 0), (x - s * 40, 36)], ink, 4, 0.6)
        # Small bracket glyphs above/below.
        for y in (-150, 150):
            x = s * 330
            b += line([(x - s * 30, y - 26), (x + s * 30, y - 26), (x + s * 44, y), (x + s * 30, y + 26), (x - s * 30, y + 26)], ink, 4, 0.55)
        # Dot matrix (2x4) at the outer ends.
        for r in range(2):
            for c in range(4):
                xx = s * (1120 + c * 44)
                b += f'<rect x="{xx - 13}" y="{-40 + r * 50}" width="26" height="26" fill="{ink}" fill-opacity="0.35"/>'
    return b


def side_shield(side=1):
    """45-degree shield blocks with red outer chevron (全周天/全周天2 lower left/right)."""
    ink, red = P["pan_ink"], P["pan_red"]
    o = [(-90, -150), (90, -60), (90, 60), (-90, 150), (-120, 0)]
    o = [(side * x, y) for x, y in o]
    b = line(o, ink, 6, 0.7, close=True, fill=P["pan_shell"], fop=0.4)
    b += line(scale_about(o, (0, 0), 0.72), ink, 3, 0.45, close=True)
    b += line([(side * -30, -50), (side * 30, 0), (side * -30, 50)], ink, 4, 0.6)
    b += line([(side * 150, -60), (side * 190, 0), (side * 150, 60)], red, 6, 0.8)
    return b


def centre_tag():
    """Centre heading line + small rose tag (text is unreadable in film: shown as bars only)."""
    ink = P["pan_ink"]
    b = line([(0, -900), (0, 400)], ink, 2.5, 0.45)
    for n in range(-12, 13):
        x = n * 22
        b += line([(x, -880), (x, -880 + (34 if n % 4 == 0 else 16))], ink, 2.5, 0.55)
    b += line([(-12, -760), (0, -790), (12, -760)], ink, 3, 0.7)
    b += line([(-90, 0), (-60, 0)], P["pan_red"], 3, 0.6) + line([(60, 0), (90, 0)], P["pan_red"], 3, 0.6)
    b += f'<rect x="-50" y="-12" width="100" height="22" fill="{P["pan_red"]}" fill-opacity="0.25" stroke="{P["pan_red"]}" stroke-opacity="0.6" stroke-width="2"/>'
    b += line([(-18, 40), (18, 40), (0, 72)], P["pan_red"], 3, 0.6, close=True)
    return b


def side_scale():
    ink = P["pan_ink"]
    b = line([(0, -1500), (0, 1500)], ink, 3, 0.5)
    for n in range(-30, 31):
        y = n * 50
        b += line([(0, y), (60 if n % 5 == 0 else 30, y)], ink, 3, 0.55)
    return b


def wall_shell():
    """Irregular shell plates on the side walls (tile 800x1200 units)."""
    b = ""
    rows = [(-600, -300), (-280, 20), (40, 330), (350, 600)]
    for r, (y0, y1) in enumerate(rows):
        for c in range(3):
            x0 = -400 + c * 270 + (40 if r % 2 else 0)
            x1 = x0 + 240
            p = [(x0 + 20, y0), (x1 - 30, y0 + 10), (x1, y0 + 60), (x1 - 10, y1 - 30), (x1 - 50, y1), (x0 + 10, y1 - 10), (x0, y0 + 40)]
            b += line(p, "#141725", 10, 0.5, close=True, fill=P["pan_shell"], fop=0.38, join="round")
    return b


def horizon_hatch(side=1):
    """Rows of short slanted strokes either side of the nose line (全周天/enemy.jpg), ~el +4 deg."""
    ink = P["pan_ink"]
    b = ""
    for n in range(22):
        x = side * (40 + n * 34)
        op = 0.65 if n < 14 else 0.65 - (n - 13) * 0.07
        b += line([(x, 22), (x + side * 30, -22)], ink, 4, op)
    return b


def radial_dashes():
    """Long faint dashed lines radiating from the nose point (飞行物标志2.jpg). Approximation."""
    ink = P["pan_ink"]
    b = ""
    for k in range(12):
        a = k * math.tau / 12 + 0.1
        for d in range(6):
            r0 = 300 + d * 260
            b += line([(r0 * math.cos(a), r0 * math.sin(a)), ((r0 + 120) * math.cos(a), (r0 + 120) * math.sin(a))], ink, 3, 0.2)
    return b


DRIVE_CELL = (96, 72, 86)   # cell w, h, pitch (px @4K)


def drive_icon(kind, col):
    if kind == "cruise":   # Z: folded wings spread (open double V)
        return (line([(0, -22), (0, 20)], col, 3) + line([(-32, 8), (0, -8), (32, 8)], col, 3.5)
                + line([(-11, 20), (0, 14), (11, 20)], col, 2.5))  # top view: spread wings
    if kind == "boost":    # Shift: stacked up chevrons
        return "".join(line([(-20, 14 - k * 14), (0, -2 - k * 14), (20, 14 - k * 14)], col, 3.5, 0.5 + k * 0.25) for k in range(3))
    if kind == "brake":    # X: two bars against an arrow
        return line([(-22, -18), (-22, 18)], col, 4) + line([(-12, -18), (-12, 18)], col, 4) + line([(22, -12), (6, 0), (22, 12)], col, 3)
    return ""


def drive_state(active=("boost",)):
    """Original. Replaces the gear ladder (gears removed, v2). Three icon cells, no text:
    CRUISE (Z), BOOST (Shift), BRAKE (X). Active cell lit in its accent colour."""
    ink = P["pan_ink"]
    w, h, pitch = DRIVE_CELL
    acc = {"cruise": ink, "boost": P["amber"], "brake": P["pan_red"]}
    b = ""
    for i, k in enumerate(("cruise", "boost", "brake")):
        cy = (i - 1) * pitch
        o = [(-w / 2 + 12, cy - h / 2), (w / 2, cy - h / 2), (w / 2, cy + h / 2 - 12), (w / 2 - 12, cy + h / 2), (-w / 2, cy + h / 2), (-w / 2, cy - h / 2 + 12)]
        on = k in active
        col = acc[k] if on else ink
        b += line(o, col, 4 if on else 2.5, 0.95 if on else 0.3, close=True, fill=P["pan_shell"] if on else "none", fop=0.55)
        b += f'<g transform="translate(0,{cy})">' + drive_icon(k, col).replace('stroke-opacity="1.0"', f'stroke-opacity="{0.95 if on else 0.4}"') + '</g>'
    b += line([(w / 2 + 14, -pitch - h / 2), (w / 2 + 14, pitch + h / 2)], ink, 2.5, 0.4)
    return b


def speed_trend(actual=0.55, trend=0.72):
    """Original. Speed tape: solid caret = current speed; amber trend bar = predicted speed in 2 s
    from current acceleration (no target speed: gears were removed). Values 0..1 of the tape range."""
    ink, amber = P["pan_ink"], P["amber"]
    H2 = 170
    b = line([(0, -H2), (0, H2)], ink, 2.5, 0.5)
    for n in range(11):
        y = H2 - n * 2 * H2 / 10
        b += line([(0, y), (18 if n % 5 == 0 else 10, y)], ink, 2.5, 0.5)
    ya, yt = H2 - actual * 2 * H2, H2 - trend * 2 * H2
    b += line([(8, ya), (8, yt)], amber, 6, 0.8)
    b += line([(0, yt), (16, yt)], amber, 3, 0.9)
    b += line([(22, ya), (46, ya - 14), (46, ya + 14)], ink, 2.5, 0.95, close=True, fill=ink, fop=0.9)
    return b


# ---------------------------------------------------------------- ART-002 aim HUD (screen px @4K, Original)
RET_R = 36          # target ring radius px @4K = 1.67% of screen height


def reticle_target(state="normal"):
    """Desired aim (screen centre). Broken ring + top notch triangle; centre left clear."""
    ink = P["pan_ink"]
    w = 3.5 if state == "aligned" else 2.5
    op = 1.0 if state == "aligned" else 0.85
    b = ""
    for q in range(4):
        a0 = q * math.pi / 2 + 0.28
        pts_ = [(RET_R * math.cos(a0 + t * (math.pi / 2 - 0.56) / 10), RET_R * math.sin(a0 + t * (math.pi / 2 - 0.56) / 10)) for t in range(11)]
        b += line(pts_, ink, w, op)
    b += line([(-8, -RET_R - 16), (8, -RET_R - 16), (0, -RET_R - 4)], ink, 2.5, op, close=True)
    for s_ in (-1, 1):
        b += line([(s_ * (RET_R + 8), 0), (s_ * (RET_R + 24), 0)], ink, 2.5, op)
    b += f'<circle cx="0" cy="0" r="2.5" fill="{ink}" fill-opacity="{op}"/>'
    return b


def reticle_muzzle(state="normal"):
    """Actual muzzle direction. Amber split bar + inverted bore triangle; red at mechanical limit."""
    col = P["pan_red"] if state == "limit" else P["amber"]
    b = line([(-34, 0), (-10, 0)], col, 3, 0.95) + line([(10, 0), (34, 0)], col, 3, 0.95)
    b += line([(-9, -20), (9, -20), (0, -6)], col, 2.5, 0.95, close=True, fill=col, fop=0.35)
    b += line([(0, 6), (0, 16)], col, 2.5, 0.95)
    if state == "limit":  # stop bars both sides: the barrel cannot travel further
        for d in (-1, 1):
            b += line([(d * 44, -14), (d * 44, 14)], col, 4, 0.95)
    return b


def reticle_link(dx=260, dy=-90):
    """Separation cue: dashed link + three chevrons (ALIGNING). No text by user request."""
    d = math.hypot(dx, dy); ux, uy = dx / d, dy / d
    a = (ux * (RET_R + 8), uy * (RET_R + 8)); e = (dx - ux * 40, dy - uy * 40)
    b = line([a, e], P["pan_ink"], 2.5, 0.5, dash="12 9")
    mx, my = (a[0] + e[0]) / 2, (a[1] + e[1]) / 2
    # ALIGNING without text: three chevrons on the link, pointing from muzzle toward target.
    px, py = -uy, ux
    for k in range(3):
        cx, cy = mx + ux * (k - 1) * 18, my + uy * (k - 1) * 18
        tip = (cx - ux * 8, cy - uy * 8)
        b += line([(cx + ux * 4 + px * 9, cy + uy * 4 + py * 9), tip, (cx + ux * 4 - px * 9, cy + uy * 4 - py * 9)],
                  P["amber"], 2.5, 0.45 + k * 0.25)
    return b


def status_tag(kind):
    """AIM LIMIT (red) / ALIGNING (amber) cut-corner tag, centred 5% H below the target ring."""
    col = P["pan_red"] if kind == "limit" else P["amber"]
    word = "AIM LIMIT" if kind == "limit" else "ALIGNING"
    w2 = 104
    b = line([(-w2 + 12, -22), (w2, -22), (w2, 10), (w2 - 12, 22), (-w2, 22), (-w2, -10)], col, 2.5, 0.9, close=True,
             fill="#10131F", fop=0.72)
    b += text(0 if kind == "limit" else -14, 9, word, 26, col, weight=600)
    if kind == "aligning":
        for k in range(3):
            x = 70 + k * 11
            b += line([(x, -8), (x + 7, 0), (x, 8)], col, 2.5, 0.4 + k * 0.25)
    return b


def fof_edge(radius=520, span=50):
    """Weapon field-of-fire boundary segment (drawn toward the clamped side), red hatch outward."""
    red = P["pan_red"]
    a0, a1 = math.radians(-span / 2), math.radians(span / 2)
    arc = [(radius * math.cos(a0 + t * (a1 - a0) / 24), radius * math.sin(a0 + t * (a1 - a0) / 24)) for t in range(25)]
    b = line(arc, red, 3, 0.8)
    for t in range(0, 25, 2):
        a = a0 + t * (a1 - a0) / 24
        p0 = (radius * math.cos(a), radius * math.sin(a))
        b += line([p0, ((radius + 22) * math.cos(a + 0.03), (radius + 22) * math.sin(a + 0.03))], red, 2.5, 0.6)
    return b


# ---------------------------------------------------------------- ART-005 reticle / lock / magnifier (screen px @4K)
# Film measurements: 准星样式和对象三角形标志 / 准星放在敌人上标识符高亮反馈 / 半自动瞄准* / 放大对象特效
# (video 2087 px wide in the stills -> x1.84 to 4K). Colours sampled from the stills and brightened for
# the phone-recording dimming; see spec §2.8b.
AIM_PINK = "#F0B4CC"     # highlighted triangle / MANUAL (sampled #A58692 dimmed, #F5C2E0 on the bright magnifier)
LOCK_RED = "#8E2634"     # semi-auto lock blocks, fill (estimated from 半自动瞄准锁定后)
LOCK_RIM = "#D0505E"     # lock block rim
LOCK_TAG = "#D89AA8"     # nested diamond tag ink
Y_GAP, Y_LEN, Y_BAR, Y_SEP = 110, 360, 16, 22   # arm start radius, length, bar width, bar centre spacing


def reticle_y(state="normal", scale=1.0, w=1.0, op_boost=0.0):
    """Film reticle: three double-bar arms at 30/150/270 deg + three short ticks between them.
    Approximation (geometry measured, bars drawn as flat ink). state 'on_target' = arms brighten."""
    ink = P["pan_ink"]
    op = min(1.0, (0.85 if state == "on_target" else 0.6) + op_boost)
    g, L, sep = Y_GAP * scale, Y_LEN * scale, Y_SEP * scale / 2
    b = ""
    for deg in (30, 150, 270):
        a = math.radians(-deg)
        ux, uy, px, py = math.cos(a), math.sin(a), -math.sin(a), math.cos(a)
        for s_ in (-1, 1):
            p0 = (ux * g + px * sep * s_, uy * g + py * sep * s_)
            p1 = (ux * (g + L) + px * sep * s_, uy * (g + L) + py * sep * s_)
            b += line([p0, p1], ink, Y_BAR * scale * w, op)
            b += line([p0, p1], "#FFFFFF", 2 * scale * w, op * 0.35)        # pale core seen on the film bars
    for deg in (90, 210, 330):
        a = math.radians(-deg)
        b += line([(math.cos(a) * 84 * scale, math.sin(a) * 84 * scale), (math.cos(a) * 120 * scale, math.sin(a) * 120 * scale)],
                  ink, 3 * scale * w, min(1.0, op + 0.1))
    return b + f'<circle cx="0" cy="0" r="{3 * scale * w}" fill="{ink}" fill-opacity="{op}"/>'


def target_hover(label="MS"):
    """Panorama units (0.02 deg). Film 准星放在敌人上: the triangle under the reticle turns pink,
    side bars thicken and run past the edges, three pink radial ticks point at the contact. Approximation."""
    pk, s_ = AIM_PINK, 80
    o = [(-s_, -s_ * 0.6), (s_, -s_ * 0.6), (0, s_ * 0.8)]
    b = line(o, pk, 4.5, 0.95, close=True)
    for d in (-1, 1):
        b += line([(d * (s_ + 4), -s_ * 0.33), (d * (s_ * 0.80 - 30), -s_ * 0.33)], pk, 7, 0.95)
    for deg in (90, 210, 330):
        a = math.radians(-deg)
        b += line([(math.cos(a) * 26, math.sin(a) * 26 - 10), (math.cos(a) * 44, math.sin(a) * 44 - 10)], pk, 3, 0.9)
    return b + _label(s_ * 0.55, s_ * 0.95, label)


def _corner(cx, cy, sx, sy, arm, w, col, op, notch=0):
    """L bracket at corner (cx,cy) opening toward (sx,sy). notch = short outer rail along the vertical arm (film)."""
    b = line([(cx + sx * arm, cy), (cx, cy), (cx, cy + sy * arm)], col, w, op)
    if notch:
        b += line([(cx - sx * notch, cy + sy * arm * 0.25), (cx - sx * notch, cy + sy * arm * 0.9)], col, w * 0.8, op * 0.7)
    return b


def lock_frame(locked=False, k=1.0):
    """Semi-auto box. Outer 860x920 corners (thin white while searching, thick red L blocks when locked),
    inner 490x520 thin brackets. k = outer scale for the lock slam-in (1.25 -> 1.0). Approximation."""
    ink = P["pan_ink"]
    OW, OH, IW, IH = 430 * k, 460 * k, 245, 260
    b = ""
    for sx in (-1, 1):
        for sy in (-1, 1):
            cx, cy = -sx * OW, -sy * OH
            if locked:
                T, Tv, A, Av = 70, 56, 300, 220   # film ~35/28 px thick, 150/110 px long @1080
                blk = [(cx, cy), (cx + sx * A, cy), (cx + sx * A, cy + sy * T), (cx + sx * Tv, cy + sy * T),
                       (cx + sx * Tv, cy + sy * Av), (cx, cy + sy * Av)]
                b += line(blk, LOCK_RIM, 3, 0.9, close=True, fill=LOCK_RED, fop=0.72)
                rail_ = [(cx - sx * 12, cy + sy * (Av + 30)), (cx - sx * 12, cy - sy * 12), (cx + sx * (A - 20), cy - sy * 12)]
                b += line(rail_, ink, 6, 0.5)   # film: pale L rail hugging the block outside
                if sy > 0:  # film: short pale dash inside the lower blocks
                    b += line([(cx + sx * 110, cy + sy * 35), (cx + sx * 180, cy + sy * 35)], "#F0E6EA", 6, 0.8)
            else:
                b += _corner(cx, cy, sx, sy, 300, 4, ink, 0.6, notch=14)
            b += _corner(-sx * IW, -sy * IH, sx, sy, 90, 4, ink, 0.7)
    return b


def lock_tag(label="UNKNOWN"):
    """Target tag inside the box: three nested diamonds, centre bar with end chevrons, small red square,
    label right. 'UNKNOWN' is legible in the film (Verified); geometry Approximation."""
    b = ""
    for i, r in enumerate((92, 70, 50)):
        d = [(0, -r), (r, 0), (0, r), (-r, 0)]
        b += line(d, LOCK_TAG, 4 if i == 0 else 3, 0.55 + 0.15 * i, close=True)
    b += line([(-120, 0), (120, 0)], LOCK_TAG, 3, 0.7)
    for d_ in (-1, 1):
        b += line([(d_ * 128, -10), (d_ * 138, 0), (d_ * 128, 10)], LOCK_TAG, 3, 0.7)
    b += f'<rect x="62" y="-64" width="16" height="16" fill="{LOCK_RIM}" fill-opacity="0.85"/>'
    return b + text(150, 10, label, 26, P["mk_label"], anchor="start", op=0.9, weight=500, spacing=2)


def spread_circle(r=120, hit=False):
    """Debug dispersion ring (Original, hideable). Radius from weapon spread + angular-velocity term
    (spec §2.8c); 'hit' = amber kick frame."""
    col = P["amber"] if hit else P["pan_ink"]
    b = (f'<circle cx="0" cy="0" r="{r}" fill="none" stroke="{col}" stroke-width="2.5" '
         f'stroke-opacity="{0.75 if hit else 0.4}" stroke-dasharray="10 14"/>')
    for q in range(4):
        a = q * math.pi / 2 + math.pi / 4
        b += line([(r * math.cos(a), r * math.sin(a)), ((r + 16) * math.cos(a), (r + 16) * math.sin(a))], col, 3, 0.6)
    return b


MAG_R = 860   # magnifier window: circumradius of the inner inverted triangle (film outer frame ~47% screen width)


def _tri(r):
    return [(r * math.cos(math.radians(a)), -r * math.sin(math.radians(a))) for a in (150, 30, 270)]


def magnifier_frame(label="MANUAL"):
    """Film 放大对象特效: inverted-triangle window (content = zoom camera, drawn by code), outer frame of
    broken bars, three corner V brackets of a smaller triangle, six radial dashes, outrigger lines,
    pink MANUAL label top right. Approximation; label text Verified."""
    ink, R = "#C8CCF0", MAG_R
    b = line(_tri(R), "#B8C3EA", 3, 0.9, close=True, fill="#8CA3BF", fop=0.12)
    outer = _tri(R + 70)
    for i in range(3):
        p, q = outer[i], outer[(i + 1) % 3]
        for t0, t1 in ((0.06, 0.46), (0.54, 0.94)):
            a = (p[0] + (q[0] - p[0]) * t0, p[1] + (q[1] - p[1]) * t0)
            c = (p[0] + (q[0] - p[0]) * t1, p[1] + (q[1] - p[1]) * t1)
            b += line([a, c], ink, 16, 0.75) + line([a, c], "#FFFFFF", 3, 0.5)
    t = _tri(R * 0.52)
    for i in range(3):
        c, n1, n2 = t[i], t[(i + 1) % 3], t[(i + 2) % 3]
        b += line([(c[0] + (n1[0] - c[0]) * 0.32, c[1] + (n1[1] - c[1]) * 0.32), c,
                   (c[0] + (n2[0] - c[0]) * 0.32, c[1] + (n2[1] - c[1]) * 0.32)], ink, 9, 0.85)
    for deg in range(30, 360, 60):  # six radial dashes around the target
        a = math.radians(-deg)
        b += line([(math.cos(a) * 150, math.sin(a) * 150), (math.cos(a) * 230, math.sin(a) * 230)], ink, 5, 0.8)
    for d in (-1, 1):  # outriggers continuing toward the screen sides
        b += line([(d * R * 0.70, -R * 0.05), (d * R * 1.45, R * 0.32)], ink, 5, 0.6)
    tr = outer[1]
    b += text(tr[0] - 150, tr[1] + 56, label, 44, AIM_PINK, anchor="end", weight=500, spacing=8)
    return b


def magnifier_mask():
    """White = zoom-camera content area (inner triangle)."""
    return line(_tri(MAG_R), "#FFFFFF", 0, 1, close=True, fill="#FFFFFF")


# ---------------------------------------------------------------- ART-005 item 4: rifle modes + particle magazine + heat (screen px @4K, Original)
WB_W, WB_H = 760, 240
BEAM_PINK = "#FF9AE8"    # particle cells: beam colour family (xi_beam halo), lighter for UI
MODES = (("SHORT", "短射"), ("CONT", "连射"), ("CHARGE", "蓄力"))


def _mode_tab(x, y, label, active):
    p = [(x + 14, y), (x + 150, y), (x + 164, y + 22), (x + 150, y + 44), (x + 14, y + 44), (x, y + 22)]
    col = P["pan_ink"]
    b = line(p, col if active else P["con_line_dim"], 3 if active else 2, 0.95 if active else 0.6, close=True,
             fill="#2A2E44" if active else "#10131F", fop=0.85)
    if active:
        b += line([(x + 22, y + 38), (x + 142, y + 38)], BEAM_PINK, 4, 0.9)
    return b + text(x + 82, y + 30, label, 22, col, op=1.0 if active else 0.55, weight=600, spacing=2)


def _cell(x, y, state):
    """Particle magazine cell: slanted capsule. full = pink fill + bright dot, empty = outline, refill = half."""
    p = [(x + 10, y), (x + 34, y), (x + 24, y + 50), (x, y + 50)]
    if state == "full":
        return line(p, BEAM_PINK, 2, 0.95, close=True, fill=BEAM_PINK, fop=0.55) + f'<circle cx="{x + 17}" cy="{y + 25}" r="4" fill="#FFF0FC"/>'
    if state == "refill":
        q = [(x + 5, y + 25), (x + 29, y + 25), (x + 24, y + 50), (x, y + 50)]
        return line(p, P["pan_ink"], 2, 0.6, close=True) + line(q, BEAM_PINK, 0, 1, close=True, fill=BEAM_PINK, fop=0.4)
    return line(p, P["pan_ink"], 2, 0.4, close=True)


def weapon_block(mode="SHORT", ammo=4, cap=6, heat=None, charge=None, reloading=None, overheat=False):
    """heat/charge: 0..1 or None (None = data not available -> bar shows N/A, never faked).
    reloading: 0..1 progress or None."""
    ink, red = P["pan_ink"], P["pan_red"]
    b = line([(0, 0), (WB_W - 20, 0), (WB_W, 20), (WB_W, WB_H), (20, WB_H), (0, WB_H - 20)], ink, 2, 0.5, close=True,
             fill="#10131F", fop=0.7)
    b += text(24, 40, "BEAM RIFLE", 22, ink, anchor="start", op=0.8, weight=600, spacing=3)
    for i, (m, _) in enumerate(MODES):
        b += _mode_tab(230 + i * 172, 14, m, m == mode)
    # magazine row
    b += text(24, 112, "MAG", 20, ink, anchor="start", op=0.7, weight=600, spacing=2)
    for k in range(cap):
        if reloading is not None:
            st = "full" if k < int(reloading * cap) else ("refill" if k == int(reloading * cap) else "empty")
        else:
            st = "full" if k < ammo else "empty"
        b += _cell(96 + k * 42, 76, st)
    num = f"{ammo}/{cap}" if reloading is None else "RELOAD"
    b += text(WB_W - 24, 116, num, 40 if reloading is None else 28, red if (ammo == 0 and reloading is None) else P["amber"],
              anchor="end", weight=500, spacing=1)
    # heat bar (continuous mode) or charge bar (charge mode)
    y = 168
    if mode == "CHARGE":
        b += text(24, y + 20, "CHG", 20, ink, anchor="start", op=0.7, weight=600, spacing=2)
        b += line([(96, y), (WB_W - 24, y), (WB_W - 24, y + 26), (96, y + 26)], ink, 2, 0.6, close=True)
        for t in (1 / 3, 2 / 3):  # stage notches: 1/3 = minimum release, 2/3 = boosted, full = max output
            x = 96 + (WB_W - 120) * t
            b += line([(x, y - 8), (x, y + 34)], ink, 2.5, 0.8)
        if charge is None:
            b += f'<rect x="{WB_W / 2}" y="{y - 2}" width="80" height="30" fill="#10131F"/>' + text(WB_W / 2 + 40, y + 21, "N/A", 20, ink, op=0.6)
        else:
            col = "#FFFFFF" if charge >= 1.0 else BEAM_PINK
            b += f'<rect x="99" y="{y + 3}" width="{(WB_W - 126) * min(charge, 1.0):.1f}" height="20" fill="{col}" fill-opacity="0.85"/>'
    else:
        b += text(24, y + 20, "HEAT", 20, ink, anchor="start", op=0.7 if mode == "CONT" else 0.35, weight=600, spacing=2)
        n = 20
        for k in range(n):
            x = 110 + k * 30
            if heat is None:
                fill, fop = "#2A2E44", 0.6
            else:
                lit = k < round(heat * n)
                hot = k >= n * 0.75
                fill = (red if hot else P["amber"]) if lit else "#2A2E44"
                fop = 0.95 if lit else 0.6
            if overheat:
                fill, fop = red, 0.95
            b += f'<rect x="{x}" y="{y}" width="22" height="26" fill="{fill}" fill-opacity="{fop}"/>'
        if heat is None and not overheat:
            b += f'<rect x="{WB_W / 2}" y="{y - 2}" width="80" height="30" fill="#10131F"/>' + text(WB_W / 2 + 40, y + 21, "N/A", 20, ink, op=0.6)
        if overheat:  # locked: hatch over the bar + label
            for k in range(0, 640, 26):
                b += line([(110 + k, y + 26), (130 + k, y)], "#10131F", 4, 0.8)
            b += text(WB_W / 2 + 40, y + 62, "OVERHEAT — VENTING", 22, red, weight=600, spacing=2)
    return b


# ---------------------------------------------------------------- v2 notifications (screen px @4K, Original)
NOTE_W, NOTE_H = 780, 128
NOTE_FONT = "'Microsoft YaHei UI', 'Microsoft YaHei', Bahnschrift, sans-serif"


def note_icon(kind, col):
    if kind == "hit":      # struck: triangle with a break and impact ticks
        b = line([(-22, -18), (22, -18), (0, 22)], col, 3, close=True)
        b += line([(-4, -18), (4, -4), (-2, 6)], "#10131F", 5) + line([(-4, -18), (4, -4), (-2, 6)], col, 2.5)
        for a in (-40, 0, 40):
            r = math.radians(a - 90)
            b += line([(30 * math.cos(r), 30 * math.sin(r) - 6), (38 * math.cos(r), 38 * math.sin(r) - 6)], col, 2.5)
        return b
    if kind == "saber":    # blade with a stop bar
        return line([(-20, 20), (18, -18)], col, 4) + line([(-26, 8), (-8, 26)], col, 3) + line([(10, -28), (28, -10)], P["pan_red"], 4)
    if kind == "slow":     # stacked down chevrons, fading
        return "".join(line([(-20, -18 + k * 14), (0, -4 + k * 14), (20, -18 + k * 14)], col, 3, 0.45 + k * 0.27) for k in range(3))
    return line([(-16, -16), (16, -16), (16, 16), (-16, 16)], col, 3, close=True)


def note_card(kind, title, detail, remain=0.6):
    acc = {"hit": P["pan_red"], "saber": P["amber"], "slow": P["amber"]}.get(kind, P["pan_ink"])
    W_, H_ = NOTE_W, NOTE_H
    body = [(16, 0), (W_, 0), (W_, H_ - 16), (W_ - 16, H_), (0, H_), (0, 16)]
    b = line(body, P["pan_ink"], 2, 0.55, close=True, fill="#10131F", fop=0.78)
    b += f'<rect x="0" y="16" width="7" height="{H_ - 16}" fill="{acc}" fill-opacity="0.95"/>'
    b += f'<g transform="translate(62,{H_ / 2})">' + note_icon(kind, acc) + '</g>'
    b += (f'<text x="118" y="56" font-family="{NOTE_FONT}" font-size="34" font-weight="700" fill="#E6E8F0" '
          f'fill-opacity="0.95">{title}</text>')
    b += (f'<text x="118" y="96" font-family="{NOTE_FONT}" font-size="24" font-weight="400" fill="{P["pan_ink"]}" '
          f'fill-opacity="0.75">{detail}</text>')
    b += line([(118, H_ - 14), (W_ - 30, H_ - 14)], P["pan_ink"], 3, 0.18)                       # countdown track
    b += line([(118, H_ - 14), (118 + (W_ - 148) * remain, H_ - 14)], acc, 3, 0.9)              # remaining time
    return b


# ---------------------------------------------------------------- v2 heading tape / pitch ladder (units 0.02 deg)
DEG = 50  # units per degree


def heading_tape(heading=47.0, span=12):
    """Body-fixed window, world-referenced ticks (compass). Film: fine tick ruler + centre line + caret
    (全周天/飞行物标志2). Numerals/cardinals are Original (film shows none)."""
    ink = P["pan_ink"]
    b = line([(0, -150), (0, 40)], ink, 2.5, 0.7)                       # fixed nose index line
    b += line([(-12, 62), (0, 44), (12, 62)], ink, 3, 0.9)                # fixed caret ^
    b += line([(0, 66), (0, 96)], ink, 2.5, 0.7)
    for k in range(int(heading) - span - 1, int(heading) + span + 2):
        x = (k - heading) * DEG
        if abs(x) > span * DEG: continue
        edge = max(0.0, (abs(x) - (span - 3) * DEG) / (3 * DEG))          # fade the last 3 deg
        op = 0.75 * (1 - edge)
        hd = k % 360
        tall = 34 if hd % 5 == 0 else 18
        b += line([(x, 0), (x, -tall)], ink, 2.5, op)
        if hd % 10 == 0:
            lab = {0: "N", 90: "E", 180: "S", 270: "W"}.get(hd, f"{hd:03d}")
            b += text(x, -52, lab, 26, ink, op=op * 0.8, weight=500, spacing=1)
    return b


def pitch_ladder(pitch=6.0, span=20, side_az=8.0):
    """Two body-fixed columns at +/- side_az; dashes at world pitch P drawn at el = P - pitch.
    Film: twin columns of short horizontal dashes either side of the nose (全周天, image.png)."""
    ink = P["pan_ink"]
    b = ""
    for d in (-1, 1):
        cx = d * side_az * DEG
        for k in range(int(pitch) - span - 3, int(pitch) + span + 4):
            if k % 2: continue                                              # every 2.5 deg -> use 2 deg grid
            y = -(k - pitch) * DEG
            if abs(y) > span * DEG: continue
            edge = max(0.0, (abs(y) - (span - 4) * DEG) / (4 * DEG))
            op = 0.7 * (1 - edge)
            ln = 90 if k % 10 == 0 else 56
            if k == 0:  # horizon: long double dash
                b += line([(cx - d * 20, y), (cx + d * 150, y)], ink, 3.5, op + 0.15)
                continue
            seg = [(cx, y), (cx + d * ln, y)]
            if k < 0:   # below horizon: broken dashes
                b += line([(cx, y), (cx + d * ln * 0.42, y)], ink, 2.5, op) + line([(cx + d * ln * 0.6, y), (cx + d * ln, y)], ink, 2.5, op)
            else:
                b += line(seg, ink, 2.5, op)
            if k % 10 == 0:
                b += text(cx + d * (ln + 30), y + 9, f"{abs(k)}", 24, ink, op=op * 0.8, weight=500, spacing=0)
    # fixed flight index on each column (where 'level with nose' reads)
    for d in (-1, 1):
        cx = d * side_az * DEG
        b += line([(cx - d * 18, -12), (cx - d * 4, 0), (cx - d * 18, 12)], ink, 3, 0.9)
    return b


def wrap(body, w, h, cx=None, cy=None):
    cx = w / 2 if cx is None else cx
    cy = h / 2 if cy is None else cy
    return svg(w, h, f'<g transform="translate({cx},{cy})">{body}</g>')


def palette():
    keys = list(P.keys())
    b = ""
    for i, k in enumerate(keys):
        x, y = 20 + (i % 4) * 300, 20 + (i // 4) * 110
        b += f'<rect x="{x}" y="{y}" width="80" height="80" fill="{P[k]}" stroke="#888" stroke-width="1"/>'
        b += text(x + 92, y + 34, k, 18, "#E0E0E8", anchor="start", weight=500)
        b += text(x + 92, y + 62, P[k], 18, "#B0B0C0", anchor="start", weight=400)
    return svg(1220, 40 + ((len(keys) + 3) // 4) * 110, b, bg="#0A0B14")


def _rrect(x, y, w, h, r, fill, stroke="none", sw=0, op=1.0):
    return (f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{fill}" fill-opacity="{op}" '
            f'stroke="{stroke}" stroke-width="{sw}"/>')


def pill_key(cx, cy, label, sub, state="normal", w=118, h=62):
    """Film bottom-row key (启动时中控台视角): elongated hex pill with small text."""
    q = P2
    o = [(cx - w / 2 + 16, cy - h / 2), (cx + w / 2 - 16, cy - h / 2), (cx + w / 2, cy), (cx + w / 2 - 16, cy + h / 2),
         (cx - w / 2 + 16, cy + h / 2), (cx - w / 2, cy)]
    fill, edge, ew, tc = q["base"], q["line_mid"], 1.6, q["text"]
    extra = ""
    if state == "active":
        fill, edge, ew = q["plate_hi"], q["line"], 2.4
        extra = line([(cx - w / 2 + 20, cy + h / 2 - 6), (cx + w / 2 - 20, cy + h / 2 - 6)], "#DCE2FF", 3)
    if state == "pressed":
        fill, edge, ew, tc = "#6878C8", "#DCE2FF", 3.2, "#FFFFFF"
    if state == "disabled":
        fill, edge, ew, tc = q["field"], q["line_dim"], 1.2, "#5A64A0"
    if state == "rejected":
        edge, ew = q["red"], 2.6
    if state == "armed":
        fill, edge, ew = "#3A1E3A", q["red"], 2.4
    b = line(o, edge, ew, close=True, fill=fill) + line(scale_about(o, (cx, cy), 0.82), q["plate"], 1.2, close=True)
    b += extra + text(cx, cy + (0 if sub else 6), label, 15, tc, weight=600, spacing=0.5)
    if sub:
        b += text(cx, cy + 18, sub, 11, tc, op=0.75, weight=500)
    return b


def side_hex(cx, cy, label, value, state="normal"):
    """Film side-column hexagon; used as status lamps / system keys."""
    q = P2
    o = [(cx - 30, cy - 34), (cx + 30, cy - 34), (cx + 46, cy), (cx + 30, cy + 34), (cx - 30, cy + 34), (cx - 46, cy)]
    col = {"normal": q["line_mid"], "active": q["line"], "disabled": q["line_dim"]}.get(state, q["line_mid"])
    b = line(o, col, 1.6, close=True, fill=q["base_lit"] if state == "active" else q["base"])
    b += line(scale_about(o, (cx, cy), 0.75), q["plate"], 1.2, close=True)
    b += text(cx, cy - 4, label, 13, col, weight=600)
    b += text(cx, cy + 16, value, 15, P["amber"] if state != "disabled" else "#5A64A0", weight=500)
    return b


def side_screen(x, y, w, h, mirrored, digits, label, needle):
    """Film side screen: mechanical plates around a large ringed disc, three white triangle keys."""
    q = P2
    b = _rrect(x - 14, y - 14, w + 28, h + 28, 14, q["bezel"], q["bezel_edge"], 3)
    b += _rrect(x, y, w, h, 6, q["side_base"])
    sgn = -1 if mirrored else 1
    cx, cy, r = x + w / 2 + sgn * 30, y + h / 2, h * 0.40
    ox = x + (w - 30 if mirrored else 30)
    clamp = [(ox, y + 26), (ox + sgn * 90, y + 26), (ox + sgn * 120, y + 60), (ox + sgn * 120, y + h - 60), (ox + sgn * 90, y + h - 26),
             (ox, y + h - 26), (ox, y + h - 60), (ox + sgn * 60, y + h - 76), (ox + sgn * 60, y + 76), (ox, y + 60)]
    b += line(clamp, q["mech_hi"], 2, close=True, fill=q["side_plate"])
    b += line(scale_about(clamp, (ox + sgn * 60, y + h / 2), 0.86), q["mech"], 1.2, close=True)
    for k in range(5):
        rr = r - k * 12
        colr = q["rose"] if k % 2 == 0 else q["rose_dark"]
        b += f'<circle cx="{cx}" cy="{cy}" r="{rr}" fill="none" stroke="{colr}" stroke-width="{9 if k % 2 == 0 else 3}" stroke-opacity="0.9"/>'
    b += f'<circle cx="{cx}" cy="{cy}" r="{r * 0.42}" fill="{q["side_base"]}" stroke="{q["mech_hi"]}" stroke-width="2"/>'
    b += f'<circle cx="{cx}" cy="{cy}" r="{r * 0.30}" fill="none" stroke="{P["amber"]}" stroke-width="1.6" stroke-opacity="0.8"/>'
    emb = [(cx - 16, cy + 10), (cx + 16, cy + 10), (cx, cy - 18)]
    b += line(emb, q["line"], 2, close=True) + line(scale_about(emb, (cx, cy), 0.45), q["line"], 1.6, close=True)
    for ang in (-60, 0, 60):
        a = math.radians(ang + (0 if mirrored else 180))
        tx, ty = cx + (r * 0.62) * math.cos(a), cy + (r * 0.62) * math.sin(a)
        b += tri_key(tx, ty, a + math.pi, 20, col="#E8EAF8", fill="#C9CCE0")
    a = math.radians(needle - 90)
    b += line([(cx + (r - 40) * math.cos(a), cy + (r - 40) * math.sin(a)), (cx + (r + 4) * math.cos(a), cy + (r + 4) * math.sin(a))], P["amber"], 4)
    tx = x + (24 if mirrored else w - 24)
    anc = "start" if mirrored else "end"
    b += text(tx, y + 36, label, 15, q["text"], anchor=anc, op=0.8)
    b += text(tx, y + h - 22, digits, 34, P["amber"], anchor=anc, weight=500, spacing=2)
    return b


X2, Y2, W2, H2 = 430, 22, 1060, 1036
CON2 = {
    "X": X2, "Y": Y2, "W": W2, "H": H2,
    # content window: ~13% larger than the first direction mockup, thin stepped frame
    "WIN": [(X2 + 120, Y2 + 104), (X2 + W2 - 120, Y2 + 104), (X2 + W2 - 92, Y2 + 140), (X2 + W2 - 92, Y2 + 600), (X2 + W2 - 160, Y2 + 640),
            (X2 + W2 - 160, Y2 + 820), (X2 + W2 - 240, Y2 + 890), (X2 + 240, Y2 + 890), (X2 + 160, Y2 + 820), (X2 + 160, Y2 + 640),
            (X2 + 92, Y2 + 600), (X2 + 92, Y2 + 140)],
    "KEY_X": [X2 + 78 + i * 79 for i in range(6)] + [X2 + W2 - 78 - (5 - i) * 79 for i in range(6)],
}


def console_v2(mock=True, page="radar"):
    """ART-005 console v2. mock=False -> static plate only (no keys, no live content)."""
    q = P2
    b = '<rect width="1920" height="1080" fill="#07070C"/>'
    b += side_screen(26, 520, 360, 300, False, "078" if mock else "", "THRUST", 220 if mock else -400)
    b += side_screen(1534, 520, 360, 300, True, "+0.0" if mock else "", "ROLL", 0 if mock else -400)
    X, Y, Wc, Hc = CON2["X"], CON2["Y"], CON2["W"], CON2["H"]
    b += _rrect(X - 16, Y - 10, Wc + 32, Hc + 20, 18, q["bezel"], q["bezel_edge"], 3)
    b += f'<rect x="{960 - 90}" y="{Y + Hc + 4}" width="180" height="6" fill="{q["red"]}"/>'
    b += ('<defs><linearGradient id="cg" x1="0" y1="0" x2="0" y2="1">'
          f'<stop offset="0" stop-color="{q["base"]}"/><stop offset="1" stop-color="#181C46"/></linearGradient></defs>')
    b += _rrect(X, Y, Wc, Hc, 8, "url(#cg)")
    win = CON2["WIN"]
    # thin stepped frame (film): 14 px plate + bright lip + outer hairline; content fills the screen
    b += line(win, "#0A0B1A", 20, close=True) + line(win, q["plate"], 14, close=True, fill=q["field"])
    b += line(offset(win, 0, -6), q["line"], 1.6, 0.9, close=True)
    b += line(scale_about(win, (960, Y + 470), 1.035), q["line_dim"], 1.2, 0.8, close=True)
    wing = [(X + 70, Y + 64), (X + 130, Y + 30), (X + 420, Y + 30), (X + 460, Y + 62), (X + Wc - 460, Y + 62),
            (X + Wc - 420, Y + 30), (X + Wc - 130, Y + 30), (X + Wc - 70, Y + 64)]
    b += line(wing, q["plate"], 8) + line(offset(wing, 0, -4), q["line"], 1.4)
    for d in (-1, 1):
        zz = [(960 + d * (24 + k * 12), Y + 44 + (0 if k % 2 else 10)) for k in range(8)]
        b += line(zz, q["line_mid"], 1.3)
        for n in range(14):  # dense hairline ticks along the wing (film density)
            x = 960 + d * (200 + n * 18)
            b += line([(x, Y + 74), (x, Y + 74 + (10 if n % 4 == 0 else 5))], q["line_dim"], 1.2)
    # side columns are SECONDARY: flat lamps, thinner, no fills (bottom row is the primary control row)
    for i, (lab, val) in enumerate([("AP", "347"), ("I-F", "574"), ("RFL", "26/30"), ("MSL", "150"), ("LOCK", "ON"), ("LIVE", "")]):
        if mock:
            b += side_hex(X + 50, Y + 170 + i * 104, lab, val, "active" if lab == "LOCK" else "normal")
        else:
            b += side_hex(X + 50, Y + 170 + i * 104, "", "", "normal")
    for i, (lab, val) in enumerate([("PWR", "N/A"), ("SNS", "N/A"), ("DMG", "N/A")]):
        b += side_hex(X + Wc - 50, Y + 170 + i * 104, lab if mock else "", val if mock else "", "disabled")
    if mock:
        b += f'<g transform="translate({X + Wc - 50},{Y + 170 + 3 * 104}) scale(0.7)">' + mute_key(0, 0, "muted") + '</g>'
        b += f'<g transform="translate({X + Wc - 50},{Y + 170 + 5 * 104}) scale(0.7)">' + hex_key(0, 0, "armed", "EXIT") + '</g>'
    keys = [("RADAR", "PAGE"), ("SUIT", "PAGE"), ("TERRAIN", "PAGE"), ("BRIGHT", "100%"), ("TEXT", "S"), ("VIEW", "CENTER"),
            ("RELOAD", "RFL"), ("WEAPON", ""), ("TARGET", "CYCLE"), ("FLARE", "30"), ("FORM", ""), ("REPAIR", "N/A")]
    states = {"radar": ["active" if i == 0 else "normal" for i in range(12)], "suit": ["active" if i == 1 else "normal" for i in range(12)]}[page]
    if page == "radar":
        states[5], states[7], states[9], states[11] = "pressed", "disabled", "rejected", "disabled"
    else:
        states[7], states[11] = "disabled", "disabled"
    b += _rrect(X + 20, Y + 930, Wc - 40, 92, 30, "#12143A", q["line_dim"], 1.4)
    for i, (lab, sub) in enumerate(keys):
        cx = CON2["KEY_X"][i]
        if mock:
            b += pill_key(cx, Y + 976, lab, sub, states[i], w=76, h=64)
        else:
            b += pill_key(cx, Y + 976, "", "", "normal", w=76, h=64)
    b += line([(938, Y + 956), (960, Y + 976), (938, Y + 996)], q["line_mid"], 1.6)
    b += line([(982, Y + 956), (960, Y + 976), (982, Y + 996)], q["line_mid"], 1.6)
    if mock:
        b += page_radar() if page == "radar" else page_suit()
    return b


def page_radar():
    q = P2
    Y = CON2["Y"]
    cx, cy, R = 790, Y + 430, 200
    b = f'<circle cx="{cx}" cy="{cy}" r="{R}" fill="#16123A" fill-opacity="0.65"/>'
    # azimuth ring: tick every 5 deg, long every 30, labels every 30 (dense, film-like)
    for n in range(72):
        a = math.radians(n * 5 - 90)
        L = 14 if n % 6 == 0 else 6
        b += line([(cx + R * math.cos(a), cy + R * math.sin(a)), (cx + (R + L) * math.cos(a), cy + (R + L) * math.sin(a))], q["line_mid"], 1.2, 0.8)
        if n % 6 == 0:
            b += text(cx + (R + 30) * math.cos(a), cy + (R + 30) * math.sin(a) + 5, f"{n * 5:03d}", 11, q["text"], op=0.6, weight=500, spacing=0)
    for rr, dsh in ((67, "none"), (133, "6 6"), (200, "none")):
        b += f'<circle cx="{cx}" cy="{cy}" r="{rr}" fill="none" stroke="{q["line_mid"]}" stroke-width="1.3" stroke-opacity="0.55" stroke-dasharray="{dsh}"/>'
    for k in range(-4, 5):  # fine grid inside the scope
        o = k * 44
        b += line([(cx + o, cy - R + 10), (cx + o, cy + R - 10)], q["line_dim"], 0.8, 0.35)
        b += line([(cx - R + 10, cy + o), (cx + R - 10, cy + o)], q["line_dim"], 0.8, 0.35)
    b += line([(cx - R - 20, cy), (cx + R + 20, cy)], q["line_mid"], 1.2, 0.7) + line([(cx, cy - R - 20), (cx, cy + R + 20)], q["line_mid"], 1.2, 0.7)
    b += line([(cx - 8, cy + 8), (cx + 8, cy + 8), (cx, cy - 10)], q["line"], 2, close=True)
    for (dx, dy, lk) in ((-80, -100, True), (50, -150, False), (115, 35, False)):
        tx, ty = cx + dx, cy + dy
        b += line([(tx - 12, ty - 8), (tx + 12, ty - 8), (tx, ty + 12)], P["amber"] if lk else "#E8EAF8", 2, close=True)
    for k, lbl in enumerate(("RNG 6.5 km", "HDG 047", "ALT 00269", "SPD 0836")):
        b += text(600, Y + 200 + k * 22, lbl, 13, q["text"], anchor="start", op=0.75, weight=500)
    b += text(cx, cy + R + 52, "RADAR / TACTICAL", 13, q["text"], op=0.7)
    rows = [("locked", "MS", "GERBERA", "6.2", -35), ("selected", "SFS", "SFS-02", "8.9", 20), ("normal", "MS", "MESSER A", "11.4", 70),
            ("normal", "MS", "MESSER B", "12.0", 95), ("normal", "UNKNOWN", "CONTACT 5", "17.3", -140), ("lost", "MS", "MESSER C", "--", 0)]
    for i, (st, ty, nm, ds, br) in enumerate(rows):
        b += contact_row(1040, Y + 170 + i * 80, st, ty, nm, ds, br)
    b += text(1158, Y + 670, "CONTACTS 6", 12, q["text"], op=0.6)
    b += system_strip(Y + 690)
    b += text(960, Y + 904, "FLARE: REFUSED — NONE LEFT", 15, q["red"], weight=500)
    return b


def system_strip(y0):
    """Lower-window telemetry band (real data only): rifle magazine pips, I-field / AP bars, missile count."""
    q = P2
    b = line([(620, y0), (1300, y0)], q["line_dim"], 1.2)
    for n in range(40):
        x = 620 + n * 17
        b += line([(x, y0), (x, y0 + (8 if n % 5 == 0 else 4))], q["line_dim"], 1)
    b += text(624, y0 + 36, "RFL", 13, q["text"], anchor="start", weight=600)
    for k in range(30):  # magazine pips (26/30)
        x = 668 + k * 13
        b += f'<rect x="{x}" y="{y0 + 24}" width="9" height="14" fill="{P["amber"] if k < 26 else q["line_dim"]}" fill-opacity="{0.9 if k < 26 else 0.5}"/>'
    b += text(1070, y0 + 36, "26 / 30", 15, P["amber"], anchor="start", weight=500)
    for i, (lab, frac, val) in enumerate((("I-F", 0.82, "574"), ("AP", 1.0, "347"))):
        yy = y0 + 64 + i * 30
        b += text(624, yy + 6, lab, 13, q["text"], anchor="start", weight=600)
        b += f'<rect x="668" y="{yy - 4}" width="380" height="10" fill="none" stroke="{q["line_dim"]}" stroke-width="1.2"/>'
        b += f'<rect x="670" y="{yy - 2}" width="{376 * frac}" height="6" fill="{q["line"]}" fill-opacity="0.85"/>'
        b += text(1070, yy + 6, val, 15, P["amber"], anchor="start", weight=500)
    b += text(1200, y0 + 36, "MSL", 13, q["text"], anchor="start", weight=600) + text(1200, y0 + 70, "150", 22, P["amber"], anchor="start", weight=500)
    return b


def page_suit():
    """SUIT page: line art (suit_lineart_xi.png, from cockpit_states/xi) with part tags and leader lines."""
    q = P2
    Y = CON2["Y"]
    import base64
    png = os.path.join(CON, "v2", "suit_lineart_xi.png")
    data = base64.b64encode(open(png, "rb").read()).decode()
    b = f'<image xlink:href="data:image/png;base64,{data}" x="710" y="{Y + 120}" width="500" height="646" opacity="0.95"/>'
    b += line([(960, Y + 110), (960, Y + 860)], q["line_dim"], 1, 0.6)
    tags = [(-1, 200, "HEAD", "OK", 950, 230), (-1, 330, "L ARM", "OK", 820, 400), (-1, 480, "SHIELD", "--", 780, 520),
            (-1, 640, "L LEG", "OK", 880, 700), (1, 200, "FRAME", "OK", 990, 330), (1, 330, "R ARM / RFL", "26/30", 1110, 410),
            (1, 480, "DRIVE", "OK", 1000, 560), (1, 640, "FUNNEL MSL", "150", 1150, 240)]
    for side, y, name, val, ax, ay in tags:
        x0 = 960 + side * 290
        pw = 128
        px = x0 - (pw if side < 0 else 0)
        pts_ = [(px + 10, Y + y - 18), (px + pw, Y + y - 18), (px + pw, Y + y + 8), (px + pw - 10, Y + y + 18), (px, Y + y + 18), (px, Y + y - 8)]
        b += line(pts_, q["line_mid"], 1.4, close=True, fill=q["base"], fop=0.9)
        b += text(px + 10, Y + y + 6, name, 13, q["text"], anchor="start", weight=600, spacing=0.5)
        b += text(px + pw - 8, Y + y + 6, val, 13, P["amber"], anchor="end", weight=500)
        ex = px + (pw if side < 0 else 0)
        b += line([(ex, Y + y), (ex + side * -40, Y + y), (ax, Y + ay)], q["line_mid"], 1.2, 0.8)
        b += f'<circle cx="{ax}" cy="{Y + ay}" r="3" fill="{q["line"]}"/>'
    for k in range(24):  # dense ruler ticks at the window sides
        yy = Y + 160 + k * 26
        b += line([(612, yy), (612 + (14 if k % 4 == 0 else 7), yy)], q["line_dim"], 1.2)
        b += line([(1308, yy), (1308 - (14 if k % 4 == 0 else 7), yy)], q["line_dim"], 1.2)
    b += text(960, Y + 800, "RX-105 Ξ GUNDAM  ·  LOCAL DAMAGE: N/A", 13, q["text"], op=0.7)
    return b


def write(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(data)


def main():
    write(os.path.join(ROOT, "palette.svg"), palette())
    write(os.path.join(CON, "console_static.svg"), svg(W, H, console_static()))
    write(os.path.join(CON, "console_mockup_flat.svg"), svg(W, H, console_mockup()))
    for st in STATES:
        write(os.path.join(CON, "keys", f"hex_key_{st}.svg"), wrap(hex_key(0, 0, st, "LABEL", "SUB"), 180, 136))
    for st in ("sound", "pressed", "muted", "disabled"):
        write(os.path.join(CON, "keys", f"mute_key_{st}.svg"), wrap(mute_key(0, 0, st), 180, 136))
    for st in ("normal", "pressed", "selected", "locked", "lost", "rejected"):
        write(os.path.join(CON, "list", f"contact_row_{st}.svg"), svg(ROW_W + 20, ROW_H + 20, '<g transform="translate(10,10)">' + contact_row(0, 0, st) + '</g>'))
    for st in ("normal", "active", "disabled"):
        write(os.path.join(CON, "keys", f"lamp_{st}.svg"), wrap(lamp_hex(0, 0, st, "AP", "347"), 140, 112))
    # Runtime blanks (V2-15): same art with all <text> removed; xi_touch_console draws live labels.
    strip = lambda t: re.sub(r'<text[^>]*>[^<]*</text>', '', t)
    for st in STATES:
        write(os.path.join(CON, "keys", f"hex_key_{st}_blank.svg"), strip(wrap(hex_key(0, 0, st, "X", "X"), 180, 136)))
    for st in ("normal", "active", "disabled"):
        write(os.path.join(CON, "keys", f"lamp_{st}_blank.svg"), strip(wrap(lamp_hex(0, 0, st, "X", "X"), 140, 112)))
    for st in ("normal", "pressed", "selected", "locked", "lost", "rejected"):
        write(os.path.join(CON, "list", f"contact_row_{st}_blank.svg"),
              strip(svg(ROW_W + 20, ROW_H + 20, '<g transform="translate(10,10)">' + contact_row(0, 0, st, bearing=None) + '</g>')))
    # Static plate without dial needles/digits is console_static; dials are drawn live.
    CASING["on"] = True
    write(os.path.join(PAN, "markers", "target_far.svg"), wrap(target_far("MS"), 260, 220, 120, 90))
    write(os.path.join(PAN, "markers", "target_near.svg"), wrap(target_near("MS"), 340, 450, 160, 170))
    write(os.path.join(PAN, "markers", "target_selected.svg"), wrap(target_selected("SFS"), 620, 620, 310, 290))
    write(os.path.join(PAN, "markers", "target_locked.svg"), wrap(target_selected("SFS", locked=True), 620, 620, 310, 290))
    write(os.path.join(PAN, "markers", "target_selected_rosette_only.svg"),
          wrap(target_selected("", phase=0).split('<polygon points="-80.0')[0], 620, 620, 310, 290))
    write(os.path.join(PAN, "markers", "ally_chain.svg"), wrap(ally_chain(), 420, 180, 70, 90))
    for st in ("detected", "tracked"):
        write(os.path.join(PAN, "markers", f"missile_{st}.svg"), wrap(missile_marker(st), 380, 320, 170, 170))
    for k in ("aim", "lock", "missile", "offscreen"):
        write(os.path.join(PAN, "threat", f"threat_{k}.svg"), wrap(threat_icon(k), 200, 200, 100, 90))
    write(os.path.join(PAN, "low_band.svg"), wrap(low_band(), 2600, 760, 1300, 300))
    write(os.path.join(PAN, "side_shield_left.svg"), wrap(side_shield(1), 460, 340))
    write(os.path.join(PAN, "side_shield_right.svg"), wrap(side_shield(-1), 460, 340))
    write(os.path.join(PAN, "centre_tag.svg"), wrap(centre_tag(), 400, 1400, 200, 950))
    write(os.path.join(PAN, "side_scale.svg"), wrap(side_scale(), 120, 3100, 20, 1550))
    write(os.path.join(PAN, "wall_shell_tile.svg"), wrap(wall_shell(), 900, 1300))
    write(os.path.join(PAN, "horizon_hatch_left.svg"), wrap(horizon_hatch(-1), 900, 80, 860, 40))
    write(os.path.join(PAN, "horizon_hatch_right.svg"), wrap(horizon_hatch(1), 900, 80, 40, 40))
    write(os.path.join(PAN, "radial_dashes.svg"), wrap(radial_dashes(), 3400, 3400))
    write(os.path.join(PAN, "attitude", "heading_tape_example.svg"), wrap(heading_tape(), 1300, 280, 650, 180))
    write(os.path.join(PAN, "attitude", "pitch_ladder_example.svg"), wrap(pitch_ladder(), 1300, 2100, 650, 1050))
    HUD = os.path.join(ROOT, "hud")
    for st in (("cruise",), ("boost",), ("brake",), ()):
        nm = st[0] if st else "idle"
        write(os.path.join(HUD, f"drive_state_{nm}.svg"), wrap(drive_state(st), 200, 300, 100, 150))
    group = ('<g transform="translate(100,150)">' + drive_state(("cruise", "boost")) + '</g><g transform="translate(200,150)">'
             + speed_trend() + '</g>')
    write(os.path.join(HUD, "drive_speed_group.svg"), svg(300, 330, group))
    write(os.path.join(HUD, "alarm_muted_tag.svg"), wrap(alarm_muted_tag(), 290, 76, 14, 10))
    global CASING_OP, CASING_EXTRA
    CASING_OP, CASING_EXTRA = 0.60, 4.0   # aim cues are critical: heavier casing than panorama art
    AIM = os.path.join(HUD, "aim")
    for st in ("normal", "on_target"):
        write(os.path.join(AIM, f"reticle_y_{st}.svg"), wrap(reticle_y(st), 1000, 960, 500, 470))
        # E6 third-person 3D billboard (~6% H): bolder strokes so the bars survive the minification (mipmapped import)
        write(os.path.join(AIM, f"reticle_y_3d_{st}.svg"), wrap(reticle_y(st, w=2.2, op_boost=0.25), 1000, 960, 500, 470))
    for st in ("normal", "limit"):
        write(os.path.join(AIM, f"reticle_muzzle_{st}.svg"), wrap(reticle_muzzle(st), 110, 70, 55, 34))
    write(os.path.join(AIM, "fof_edge.svg"), wrap(fof_edge(), 140, 520, 0, 260).replace('translate(0,260)', 'translate(-440,260)'))
    for hit in (False, True):
        write(os.path.join(AIM, "spread_circle_hit.svg" if hit else "spread_circle.svg"), wrap(spread_circle(120, hit), 300, 300))
    LOCK = os.path.join(HUD, "lock")
    write(os.path.join(LOCK, "lock_frame_search.svg"), wrap(lock_frame(False), 940, 1000))
    write(os.path.join(LOCK, "lock_frame_locked.svg"), wrap(lock_frame(True), 940, 1000))
    write(os.path.join(LOCK, "lock_tag_unknown.svg"), wrap(lock_tag(), 480, 220, 150, 110))
    write(os.path.join(AIM, "magnifier_frame.svg"), wrap(magnifier_frame(), 2900, 1560, 1450, 560))
    write(os.path.join(AIM, "magnifier_mask.svg"), wrap(magnifier_mask(), 2900, 1560, 1450, 560))
    CASING_OP, CASING_EXTRA = 0.40, 3.0
    write(os.path.join(PAN, "markers", "target_hover.svg"), wrap(target_hover("MS"), 300, 240, 140, 100))
    # Runtime blanks (V2-12): same art without <text>; xi_aim_markers.gd draws live type / name / range.
    for f in [os.path.join(PAN, "markers", n + ".svg") for n in ("target_far", "target_hover", "target_selected", "target_locked", "missile_tracked")] + [os.path.join(LOCK, "lock_tag_unknown.svg")]:
        with open(f, encoding="utf-8") as fh:
            write(f.replace("_unknown.svg", ".svg")[:-4] + "_blank.svg", re.sub(r'<text[^>]*>[^<]*</text>', '', fh.read()))
    CASING["on"] = False   # weapon block sits on its own dark plate
    WPN = os.path.join(HUD, "weapon")
    states = {
        "short": dict(mode="SHORT", ammo=4),
        "short_empty": dict(mode="SHORT", ammo=0),
        "reload": dict(mode="SHORT", ammo=0, reloading=0.5),
        "cont_heat": dict(mode="CONT", ammo=5, heat=0.85),
        "cont_overheat": dict(mode="CONT", ammo=5, heat=1.0, overheat=True),
        "charge_mid": dict(mode="CHARGE", ammo=3, charge=0.55),
        "charge_full": dict(mode="CHARGE", ammo=3, charge=1.0),
        "na": dict(mode="CONT", ammo=6),
    }
    for nm, kw in states.items():
        write(os.path.join(WPN, f"weapon_block_{nm}.svg"), svg(WB_W + 10, WB_H + 90, '<g transform="translate(5,5)">' + weapon_block(**kw) + '</g>'))
    print("ok")


if __name__ == "__main__":
    main()
