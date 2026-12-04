"""ART-003 generator: SVG sources for the Xi cockpit console + panorama art.

Run:  python assets/ui/simulation/_src/art003_gen.py
Then: assets/ui/simulation/_src/rasterize.sh  (SVG -> PNG 1x/2x via ImageMagick/librsvg)

All geometry lives here so SVG, PNG and the Blender mockups stay in sync.
Console coordinates: 1920x1080 px (touch screen). Panorama glyphs: 1 unit = 0.02 deg,
so a point (x, y) maps to cockpit_panorama.gd `_glyph` offsets as Vector2(x/50, -y/50).
"""
import math, os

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


def svg(w, h, body, bg=None):
    b = f'<rect width="{w}" height="{h}" fill="{bg}"/>' if bg else ""
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" '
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
    c = (x + w / 2, y + h / 2)
    for fr in (0.33, 0.66):
        for q in range(4):
            a0 = q * math.pi / 2 + 0.22
            p = [(c[0] + 230 * fr * math.cos(a0 + t * 0.55 / 8), c[1] + 230 * fr * math.sin(a0 + t * 0.55 / 8)) for t in range(9)]
            b += line(p, P["con_line_dim"], 1.2)
    b += line([(c[0], c[1] - 10), (c[0] + 8, c[1] + 8), (c[0] - 8, c[1] + 8)], P["con_line"], 1.6, close=True)
    for (dx, dy) in ((-120, -90), (60, -150), (150, 40)):
        q = (c[0] + dx, c[1] + dy)
        b += line([(q[0] - 12, q[1] - 8), (q[0] + 12, q[1] - 8), (q[0], q[1] + 12)], P["con_line"], 1.6, close=True)
    b += text(c[0], y + h - 14, "RADAR 6.5 km", 15, P["con_line_mid"])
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


def missile_marker(state):
    """Original UI marker. The film shows only the missile itself (white roundel, dark core,
    導弹来袭.jpg) - that look is VFX reference, not UI. Our marker: three inward claws at 120 deg
    echoing the film's triangle grammar, red accent so missiles never read as aircraft (triangles)."""
    red, ink = P["pan_red"], P["pan_ink"]
    r = 60 if state == "detected" else 48          # claws contract when tracked
    b = ""
    for k in range(3):
        a = -math.pi / 2 + k * math.tau / 3
        tip = (r * math.cos(a), r * math.sin(a))
        o = (r + 34) * math.cos(a), (r + 34) * math.sin(a)
        n = (math.cos(a + math.pi / 2) * 16, math.sin(a + math.pi / 2) * 16)
        b += line([(o[0] + n[0], o[1] + n[1]), tip, (o[0] - n[0], o[1] - n[1])], red, 4, 0.9)
    if state == "tracked":
        b += f'<circle cx="0" cy="0" r="{r + 52}" fill="none" stroke="{red}" stroke-width="2.5" stroke-opacity="0.6" stroke-dasharray="40 26"/>'
        b += text(r + 60, -r - 20, "MSL", 28, red, anchor="start", weight=500)
        b += text(r + 60, -r + 14, "1.8", 24, ink, anchor="start", op=0.8, weight=500)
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


GEARS = ["3", "2", "1", "H", "R"]          # top to bottom; flight_input_adapter.gd gear 3..-1
GEAR_CELL = (112, 60, 74)                  # cell w, h, pitch (px @4K)


def gear_ladder(current):
    """Original. Vertical stack of clipped cells beside the speed readout; current gear lit."""
    ink, red, amber = P["pan_ink"], P["pan_red"], P["amber"]
    w, h, pitch = GEAR_CELL
    b = ""
    for i, g in enumerate(GEARS):
        cy = (i - 2) * pitch
        o = [(-w / 2 + 12, cy - h / 2), (w / 2, cy - h / 2), (w / 2, cy + h / 2 - 12), (w / 2 - 12, cy + h / 2), (-w / 2, cy + h / 2), (-w / 2, cy - h / 2 + 12)]
        accent = red if g == "R" else (amber if g == "H" else ink)
        if g == current:
            b += line(o, accent, 4, 0.95, close=True, fill=P["pan_shell"], fop=0.55)
            b += line([(-w / 2 - 22, cy - 14), (-w / 2 - 8, cy), (-w / 2 - 22, cy + 14)], accent, 4, 0.95)
            b += text(0, cy + 15, g, 42, accent, weight=700, spacing=0)
        else:
            b += line(o, ink, 2.5, 0.35, close=True)
            b += text(0, cy + 13, g, 34, ink, op=0.45, weight=500, spacing=0)
    b += line([(w / 2 + 14, -2 * pitch - h / 2), (w / 2 + 14, 2 * pitch + h / 2)], ink, 2.5, 0.4)
    return b


def speed_compare(actual=0.62, target=0.80):
    """Original. Vertical tape right of the ladder: solid caret = actual speed, hollow amber
    bracket = commanded speed of the current gear. Values are 0..1 of the gear's range."""
    ink, amber = P["pan_ink"], P["amber"]
    H2 = 170
    b = line([(0, -H2), (0, H2)], ink, 2.5, 0.5)
    for n in range(11):
        y = H2 - n * 2 * H2 / 10
        b += line([(0, y), (18 if n % 5 == 0 else 10, y)], ink, 2.5, 0.5)
    ya, yt = H2 - actual * 2 * H2, H2 - target * 2 * H2
    b += line([(6, ya), (6, yt)], amber, 6, 0.35)                     # gap bar
    b += line([(22, ya), (46, ya - 14), (46, ya + 14)], ink, 2.5, 0.95, close=True, fill=ink, fop=0.9)
    b += line([(40, yt - 16), (26, yt - 16), (26, yt + 16), (40, yt + 16)], amber, 4, 0.95)
    b += text(56, yt + 10, "TGT", 24, amber, anchor="start", weight=500)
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


def reticle_link(dx=260, dy=-90, err="4.2"):
    """Separation cue: dashed link from target ring edge to muzzle pipper + error angle."""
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
    b += text(mx + 14, my - 14, f"Δ {err}°", 24, P["amber"], anchor="start", weight=500)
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
    for st in ("normal", "active", "disabled"):
        write(os.path.join(CON, "keys", f"lamp_{st}.svg"), wrap(lamp_hex(0, 0, st, "AP", "347"), 140, 112))
    CASING["on"] = True
    write(os.path.join(PAN, "markers", "target_far.svg"), wrap(target_far("MS"), 260, 220, 120, 90))
    write(os.path.join(PAN, "markers", "target_near.svg"), wrap(target_near("MS"), 340, 450, 160, 170))
    write(os.path.join(PAN, "markers", "target_selected.svg"), wrap(target_selected("SFS"), 620, 620, 310, 290))
    write(os.path.join(PAN, "markers", "target_locked.svg"), wrap(target_selected("SFS", locked=True), 620, 620, 310, 290))
    write(os.path.join(PAN, "markers", "target_selected_rosette_only.svg"),
          wrap(target_selected("", phase=0).split('<polygon points="-80.0')[0], 620, 620, 310, 290))
    write(os.path.join(PAN, "markers", "ally_chain.svg"), wrap(ally_chain(), 420, 180, 70, 90))
    for st in ("detected", "tracked"):
        write(os.path.join(PAN, "markers", f"missile_{st}.svg"), wrap(missile_marker(st), 360, 300, 150, 160))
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
    HUD = os.path.join(ROOT, "hud")
    for g in GEARS:
        write(os.path.join(HUD, f"gear_ladder_{g}.svg"), wrap(gear_ladder(g), 200, 420, 110, 210))
    CASING["on"] = True
    write(os.path.join(HUD, "alarm_muted_tag.svg"), wrap(alarm_muted_tag(), 290, 76, 14, 10))
    global CASING_OP, CASING_EXTRA
    CASING_OP, CASING_EXTRA = 0.60, 4.0   # aim cues are critical: heavier casing than panorama art
    for st in ("normal", "aligned"):
        write(os.path.join(HUD, "aim", f"reticle_target_{st}.svg"), wrap(reticle_target(st), 140, 140))
    for st in ("normal", "limit"):
        write(os.path.join(HUD, "aim", f"reticle_muzzle_{st}.svg"), wrap(reticle_muzzle(st), 110, 70, 55, 34))

    write(os.path.join(HUD, "aim", "fof_edge.svg"), wrap(fof_edge(), 140, 520, 0, 260).replace('translate(0,260)', 'translate(-440,260)'))
    # Reference composite: separated state (target centre, muzzle offset up-right, link, ALIGNING).
    comp = ('<g transform="translate(300,260)">' + reticle_target() + reticle_link() +
            '<g transform="translate(260,-90)">' + reticle_muzzle() + '</g></g>')
    write(os.path.join(HUD, "aim", "aim_separated_example.svg"), svg(700, 420, comp))
    CASING_OP, CASING_EXTRA = 0.40, 3.0
    write(os.path.join(HUD, "speed_compare.svg"), wrap(speed_compare(), 160, 400, 20, 200))
    group = ('<g transform="translate(110,210)">' + gear_ladder("2") + '</g><g transform="translate(220,210)">'
             + speed_compare() + '</g>')
    write(os.path.join(HUD, "gear_speed_group.svg"), svg(340, 420, group))
    print("ok")


if __name__ == "__main__":
    main()
