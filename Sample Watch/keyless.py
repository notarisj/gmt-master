"""What the crown and the rotor work: the click, the pawls in the two reversers, the stem with its sliding pinion, the setting
lever, yoke, detent, rocker, date corrector and stop lever, and how both springs wind.

Seen from the front: x to 3 o'clock, z to 12 o'clock. Angles in degrees, clockwise unless said otherwise. Lengths in mm.
Where one part steers another, the steered edge is cut by the path of the pin that runs along it, so both always fit."""
import math
import numpy as np
import escapement as esc

S = (6.85, 0.0)                                  # the setting wheel, which the rocker turns about too
LOW_T, SIDE_T, MINUTE_T = 14, 28, 36             # its lower pinion, the corrector wheel, the minute wheel
M_LOW = 0.125
ROCK = (LOW_T + SIDE_T) / 2 * M_LOW              # from the setting wheel to the corrector wheel
K_AT = (6.30, 6.62, 5.95)                        # the corrector wheel's distance from the middle, with the crown in, half out, out
STEP = 0.30                                      # the stem comes out this far at each stop
CASTLE_T, SETTING_T = 8, 28                      # face teeth of the sliding pinion, and the setting wheel's teeth
SLIDE = 0.35                                     # how far the sliding pinion moves in
BREGUET, BREGUET_H, BREGUET_PLAY = 10, 0.14, 4.6
STEM_Y = 5.95
LEVER_P, YOKE_P, JUMPER_P, STOP_P = (11.05, -2.0), (9.60, -4.30), (7.20, -5.20), (10.60, -2.90)
PIN_Q, PIN_R = (8.20, -0.90), 0.09               # the pin on the setting lever that works everything else
GROOVE_X, YOKE_X = 10.75, 9.5075                 # the stem's groove, the sliding pinion's groove
LUG, LUG_R = (10.20, -2.75), 0.10
PAWL_T, PAWL_ROOT, PAWL_TIP = 24, 1.72, 1.50     # ratchet teeth inside each reverser
C = 0.027                                        # what touches in a real watch keeps this gap here

polar = lambda r, a: np.array([r * math.cos(math.radians(a)), r * math.sin(math.radians(a))])
cw = lambda p, a, c: esc.rot(np.asarray(p, float), -a, np.asarray(c, float))
smooth = lambda x: (lambda t: t * t * (3 - 2 * t))(min(max(x, 0.0), 1.0))
STAGES = np.linspace(0, 2, 121)


def k_place(r):
    """The corrector wheel's axis at a distance r from the middle."""
    a = math.acos((S[0] ** 2 + ROCK ** 2 - r * r) / (2 * S[0] * ROCK)); return np.array([S[0] - ROCK * math.cos(a), ROCK * math.sin(a)])


K = [k_place(r) for r in K_AT]
_r = np.linalg.norm(K[2]); _d = (SIDE_T + MINUTE_T) / 2 * M_LOW
MINUTE_AT = math.degrees(math.atan2(K[2][1], K[2][0]) + math.acos((_r ** 2 + 9 - _d ** 2) / (6 * _r)))         # where the minute wheel must stand
_way = [math.degrees(math.atan2(k[1] - S[1], k[0] - S[0])) for k in K]


def lever(p): L = math.hypot(GROOVE_X - LEVER_P[0], LEVER_P[1]); return math.degrees(math.asin((GROOVE_X + STEP * p - LEVER_P[0]) / L) - math.asin((GROOVE_X - LEVER_P[0]) / L))
def slide(p): return -SLIDE * smooth(p / .8)
def yoke(dx): L = -YOKE_P[1]; x0 = YOKE_X - YOKE_P[0]; return math.degrees(math.atan2(x0 + dx, L) - math.atan2(x0, L))
def rocker(p): a, b = _way[0] - _way[1], _way[0] - _way[2]; return a * smooth(p) if p <= 1 else a + (b - a) * smooth(p - 1)
def jumper(p): return -1.15 * (1 - math.cos(2 * math.pi * p)) / 2
STOP_TURN = 0.90
def stop(p): return STOP_TURN * smooth((p - 1.25) / .65)
LAWS = dict(SettingLever=lever, Yoke=lambda p: yoke(slide(p)), SettingRocker=rocker, LeverJumper=jumper, StopLever=stop)


def path(pin, own_law, own_at, law, at):
    """Where a pin on the setting lever runs, as seen from a part that turns by its own law about its own axis."""
    return np.array([cw(cw(pin, own_law(p), own_at), -law(p), at) for p in STAGES])


def swept(pts, r):
    """The distance from a round pin's whole way."""
    a, b = pts[:-1], pts[1:]; keep = np.linalg.norm(b - a, axis=1) > 1e-6; a, b = a[keep], b[keep]
    def f(p):
        d = np.full(p.shape[:-1], 1e9)
        for u, v in zip(a, b): e = v - u; t = np.clip(((p - u) @ e) / (e @ e), 0, 1); d = np.minimum(d, np.hypot(*np.moveaxis(p - u - t[..., None] * e, -1, 0)))
        return d - r
    return f


def ride(N, pivot, sign, edge, phases, top=30.0):
    """How far a sprung nose must turn (degrees, its own way) to clear the teeth in each phase. edge(phase): their outline."""
    out = []; x = 0.0
    for t in phases:
        E = edge(t); x = 0.0
        while esc.gap(E, esc.rot(N, sign * x, pivot)) < C:
            x += .04
            if x > top: raise SystemExit("a pawl can't get out of the way")
        out.append(x)
    return out


def near(P, a, wide):
    """The part of a closed outline around a direction, closed again well away from it. P winds about 0, 0."""
    t = (np.degrees(np.arctan2(P[:, 1], P[:, 0])) - a + 180) % 360 - 180; i = np.argsort(t, kind="stable"); i = i[np.abs(t[i]) < wide]; return P[i]


def settle(x, turns):
    """A ratchet's table, begun again from the phase where the nose lies deepest: that phase, the turn there, and the new rows."""
    x = np.array(x[:-1]); k = int(np.argmin(x)); step = turns[1] - turns[0]; y = np.roll(x, -k) - x[k]; return k * step, x[k], [(float(i * step), float(v)) for i, v in enumerate(y)] + [(float(turns[-1]), 0.0)]


# ---------------------------------------------------------------- springs
class Spring:
    """A flat spring as r(u) for u from its inner end to its outer end, u being the share of the whole angle. All states have the same length."""
    def __init__(s, ra, rw, L): s.ra, s.rw, s.L = ra, rw, L


class Main(Spring):
    THICK, HIGH, FILL = 0.088, 0.97, 1.05
    def __init__(s):
        ra, rw = .52, 4.30 - .16; h = s.FILL * s.THICK; super().__init__(ra, rw, .5 * math.pi * (rw ** 2 - ra ** 2) / h); s.h = h
        s.full = s.turns(lambda N: (ra, ra + h * N)); s.empty = s.turns(lambda N: (rw - h * N, rw)); s.file = (s.full + s.empty) / 2
    def shape(s, u, N, r1, r2):
        w = 1.0 / N; r = r1 + (r2 - r1) * u; e = lambda x: np.clip(x, 0, 1) ** 2 * (3 - 2 * np.clip(x, 0, 1)); return r + (s.ra - r) * e(1 - u / w) * (r1 > s.ra + 1e-9) + (s.rw - r) * e(1 - (1 - u) / w) * (r2 < s.rw - 1e-9)
    def length(s, N, r1, r2): u = np.linspace(0, 1, 4001); return float(np.trapezoid(s.shape(u, N, r1, r2), u) * 2 * math.pi * N)
    def turns(s, ends):
        lo, hi = 1.5, 60.0
        for _ in range(60):
            m = (lo + hi) / 2; a, b = ends(m); lo, hi = (m, hi) if s.length(m, a, b) < s.L and a > 0 else (lo, m)
        return lo
    def r(s, u, N):
        if s.length(N, s.ra, s.rw) > s.L: a, b, f = s.ra, s.rw, lambda x: (s.ra, x)          # wound: it lies towards the arbor
        else: a, b, f = s.ra, s.rw, lambda x: (x, s.rw)                                       # run down: towards the wall
        for _ in range(50): m = (a + b) / 2; a, b = (m, b) if s.length(N, *f(m)) < s.L else (a, m)
        return s.shape(u, N, *f(a))


class Hair:
    R0, R1, TURNS, HIGH = .34, 2.15, 9.0, .14
    def r(s, u, N):
        m = (s.R0 + s.R1) / 2; c = 1.5 * m * (s.TURNS / N - 1); return s.R0 + (s.R1 - s.R0) * u + c * 4 * u * (1 - u)
    def length(s): return math.pi * s.TURNS * (s.R0 + s.R1)


# ---------------------------------------------------------------- shapes that only these parts need

def face_teeth(b, r0, r1, base, top, breaks, sign=1):
    """Teeth on a wheel's flat side, about the h axis: top(angle, side) is their height from h = 0, base their foot, breaks the angles where it jumps or bends."""
    P, N, F = [], [], []
    def quad(q, n):
        i = len(P); q = np.array(q)
        if np.linalg.norm(np.cross(q[2] - q[0], q[3] - q[1])) < 1e-9: return
        P.extend(q); N.extend(n if np.ndim(n[0]) else [n] * 4); F.extend([(i, i + 1, i + 2), (i, i + 2, i + 3)])
    at = lambda r, a, h: np.array([r * math.cos(math.radians(a)), r * math.sin(math.radians(a)), h]); up = lambda a, s=1: at(s, a, 0)
    for a0, a1 in zip(breaks, breaks[1:]):
        k = max(1, math.ceil((a1 - a0) / 9)); t = np.linspace(a0, a1, k + 1)
        for x, y in zip(t, t[1:]):
            h0, h1 = top(x, 1), top(y, -1); q = [at(r0, x, h0), at(r1, x, h0), at(r1, y, h1), at(r0, y, h1)]; n = np.cross(q[2] - q[0], q[3] - q[1]); n = n / np.linalg.norm(n); quad(q, n * np.sign(n[2] * sign))
            l0 = top(x, -1) if x == a0 else h0; l1 = top(y, 1) if y == a1 else h1; more = lambda l, h: [] if abs(l - h) < 1e-9 or (l - base) * sign <= (0) or (l - h) * sign > 0 else [l]
            for R, k in ((r1, 1), (r0, -1)):
                hs = [(x, base), (y, base)] + [(y, l) for l in more(l1, h1)] + [(y, h1), (x, h0)] + [(x, l) for l in more(l0, h0)]; hs = hs[1:] + hs[:1] if more(l0, h0) else hs; i = len(P); P.extend(at(R, a, h) for a, h in hs); N.extend(up(a, k) for a, h in hs)
                F.extend([(i, i + 1, i + 2), *[(i, i + m, i + m + 1) for m in range(2, len(hs) - 1)]])
            quad([at(r0, x, base), at(r1, x, base), at(r1, y, base), at(r0, y, base)], np.array([0, 0, -float(sign)]))
        lo, hi = top(a1, -1), top(a1, 1)
        if abs(lo - hi) > 1e-9: d = np.array([-math.sin(math.radians(a1)), math.cos(math.radians(a1)), 0]); quad([at(r0, a1, lo), at(r1, a1, lo), at(r1, a1, hi), at(r0, a1, hi)], d if (lo - hi) * sign > 0 else -d)
    return b.finish(P, N, F)


def breguet(own, play=0.0):
    """The slanted teeth between the sliding pinion and the winding pinion: height over an angle."""
    p = 360 / BREGUET; return lambda a, side: own + BREGUET_H * (((a - play + side * 1e-6) / p) % 1)


def hop_table(n=73):
    """How far the sliding pinion gives way while the winding pinion runs ahead of it."""
    p = 360 / BREGUET; a = np.linspace(0, p, 2881)[:-1]; own = a / p; out = []
    for rel in np.linspace(0, p, n):
        d = max((BREGUET_H * (own - ((a - BREGUET_PLAY - x) / p) % 1)).max() for x in (rel, rel - .4) if x >= 0); out.append([float(rel), round(float(max(0, d - .050 + .030)), 4)])          # .050 lies between the two when they mesh, .030 while they slip
    out[-1][1] = out[0][1]; return out


def about_stem(m, b):
    """From a part drawn about its own axis h to one about the stem, h being x."""
    f = lambda q, d: np.column_stack([q[:, 2], q[:, 0], q[:, 1] + d]); return b.finish(f(m[0], STEM_Y), f(m[1], 0), m[2])


def pawl_ring(shift=0.0):
    """The ratchet inside a reverser: steep on the side that drives. shift: anticlockwise."""
    p = 360 / PAWL_T; return np.array([polar(r, k * p + a + shift) for k in range(PAWL_T) for a, r in ((0, PAWL_ROOT), (p * .88, PAWL_TIP), (p, PAWL_TIP))])


def square(h, c=.03): return [(-h, -h), (h, -h), (h, h), (-h, h)]


# ---------------------------------------------------------------- the parts themselves
STEEL, BRUSHED, BLUE, BRASS, RUBY = "Steel_Polished", "Steel_Brushed", "Steel_Blued", "Brass", "Ruby"
LEVER_Y, YOKE_Y, STOP_Y, ROCK_Y = (4.90, 5.08), (4.64, 4.82), (2.63, 2.75), (1.50, 1.74)
CLICK_AT, CLICK_NOSE = 42.0, 61.0                # directions from the barrel's axis
PAWL_AT, PAWL_REACH = .92, 38.0
FOUND = {}


def shapes(b):
    """Outlines that depend on nothing but the laws above. Kept, so that both levels of detail share them."""
    if FOUND: return FOUND
    big = (-13, 13, -13, 13); q0 = np.array(PIN_Q)
    # click: a nose in the ratchet wheel's teeth. The wheel may only turn anticlockwise
    r1, r2 = b.pair(b.RATCHET_T, b.CROWN_T, 6.2); keep = b.G; b.G = dict(b.G, flank=4); teeth = b.gear_outline(b.RATCHET_T, r1, r2)[0]; b.G = keep; B = np.array(b.BARREL); pitch = 360 / b.RATCHET_T
    pv = B + polar(5.25, CLICK_AT); turn = b.PHASE["ratchet"]; j = round((CLICK_NOSE - turn) / pitch - .5) + .5; seat = turn + j * pitch; u = polar(1, seat); v = np.array([-u[1], u[0]]); tip = B + u * (r1 - .10)
    wedge = lambda p: np.maximum(np.abs((p - tip) @ v) * .90 - ((p - tip) @ u) * .436, ((p - tip) @ u) - .62) - .0
    body = b.soft(.18, b.bar(pv, tip + u * .55, .36, .17), b.both(wedge, lambda p: np.abs((p - tip) @ v) - .24)); loop = b.contour(lambda p: body(p + pv), (-4, 4, -4, 4), .03, .003)[0]; N = loop[0] + pv
    edge = lambda t: np.vstack([near(esc.rot(teeth, turn + t, (0, 0)), seat, 14)[:, :], polar(3.2, seat - 14), polar(3.2, seat + 14)][:1] + [np.array([polar(3.2, seat + 14), polar(3.2, seat - 14)])]) + B
    side = 1 if np.dot(esc.rot(tip, 1, pv) - tip, u) > 0 else -1; ph = np.linspace(0, pitch, 97); late, x0, rows = settle(ride(N, pv, side, edge, ph), ph); back = lambda q: esc.rot(q, -late, B); M_ = lambda m: esc.rot(m, side * x0 - late, (0, 0))
    pivot = back(pv); loop = (back(esc.rot(N, side * x0, pv)), M_(loop[1])); FOUND["click"] = dict(pivot=pivot, loop=loop, table=[[round(t, 4), round(-side * a, 3)] for t, a in rows], spring=(seat - late, side), tip=back(esc.rot(tip, side * x0, pv)))
    # the pawls: the wheel drives them while it goes anticlockwise, and slips by the other way
    ring = pawl_ring(); a0 = 0.0; pz = polar(PAWL_AT, a0 + PAWL_REACH); nose = polar(PAWL_ROOT - .045, a0 + 2.2); w = nose - pz; w = w / np.linalg.norm(w)
    arm = b.soft(.10, b.disc(pz, .20), b.bar(pz, nose - w * .10, .13, .055)); loop = b.contour(lambda p: arm(p), (-2, 2, -2, 2), .03, .003)[0]
    slip = np.linspace(0, 360 / PAWL_T, 91); side = 1 if np.linalg.norm(esc.rot(nose, 1, pz)) < np.linalg.norm(nose) else -1
    late, x0, rows = settle(ride(loop[0], pz, side, lambda t: pawl_ring(-t), slip), slip); loop = (esc.rot(loop[0], side * x0, pz), esc.rot(loop[1], side * x0, (0, 0)))
    FOUND["pawl"] = dict(loop=loop, pivot=pz, shift=-late, table=[[round(t, 4), round(-side * a, 3)] for t, a in rows])
    # the setting lever and all that its pins work
    lug = np.array([cw(LUG, yoke(-d), YOKE_P) for d in np.linspace(BREGUET_H, 0, 8)] + [cw(cw(LUG, yoke(slide(p)), YOKE_P), -lever(p), LEVER_P) for p in STAGES]); inside = b.disc((0, 0), 11.68)
    FOUND["lever"] = b.both(b.without(b.soft(.35, b.disc(LEVER_P, .55), b.bar(LEVER_P, (10.9, .05), .34, .20), b.bar(LEVER_P, PIN_Q, .34, .22), b.both(b.disc((LEVER_P[0] - .25, LEVER_P[1] - .10), 1.05), lambda p: p[..., 0] - LEVER_P[0])), swept(lug, LUG_R + C)), inside)
    FOUND["yoke"] = b.soft(.3, b.disc(YOKE_P, .38), b.bar(YOKE_P, (YOKE_X, 0), .26, .13), b.bar((9.58, -3.1), LUG, .16, .15))
    way = path(PIN_Q, lever, LEVER_P, rocker, S); k0 = K[0]; slot = swept(way, PIN_R + C)
    solid = b.soft(.5, b.disc(S, .55), b.bar(S, k0, .42, .34), swept(way, PIN_R + .30), b.bar(S, way[60], .40, .36)); FOUND["rocker"] = b.without(solid, slot)
    FOUND["pocket"] = lambda p: np.min([solid(esc.rot(p, rocker(t), S)) for t in (0, .5, 1, 1.25, 1.5, 1.75, 2)], axis=0) - .10
    way = path(PIN_Q, lever, LEVER_P, jumper, JUMPER_P); head = way[60] + np.array([-.36, .12])
    FOUND["jumper"] = b.without(b.soft(.25, b.disc(JUMPER_P, .36), b.bar(JUMPER_P, head, .17, .11), b.bar(way[0] + [-.22, .02], way[-1] + [-.22, .10], .20)), swept(way, PIN_R + C))
    way = path(PIN_Q, lever, LEVER_P, stop, STOP_P); bal = np.array(b.BALANCE); post = bal + polar(3.40 + .07 + C, -88); rest = cw(post, -STOP_TURN, STOP_P); FOUND["stop_post"] = rest
    push = way[-1] + (way[-1] - way[60]) / np.linalg.norm(way[-1] - way[60]) * .27
    FOUND["stop"] = b.without(b.soft(.4, b.disc(STOP_P, .42), b.bar(STOP_P, rest, .24, .13), b.bar(STOP_P, push + [.12, 0], .20, .17), b.bar(push + [.25, -.09], push + [-.20, .08], .17)), swept(way, PIN_R + C))
    # the star that moves the date: free at rest, then each finger takes the ring's next tooth half a step on, where the spring takes over
    star = np.array([polar(r, a) for k in range(4) for r, a in ((.40, 90 * k - 26), (1.02, 90 * k - 6), (1.10, 90 * k), (1.02, 90 * k + 6), (.40, 90 * k + 26))]); FOUND["star"] = star; k1 = K[1]; shift = b.DATE_SHIFT[0]; p31 = 360 / b.DATE_DAYS
    out = math.degrees(math.atan2(k1[1], k1[0])); ringpart = lambda r: np.vstack([near(b.ring_outline(shift - r), out, 16), [polar(9.5, out + 16), polar(9.5, out - 16)]]); free = lambda a, r: esc.gap(ringpart(r), esc.rot(star, -a, (0, 0)) + k1) > C
    start = [a for a in np.arange(0, 90, 1.0) if free(a, 0)]
    if not start: raise SystemExit("the date's star doesn't fit in between the ring's teeth")
    gaps = [a for a in start if not free((a + 1) % 90, 0) or not free(a + 1, 0)]; a = gaps[0]; rows = []; r = 0.0; jumped = False; first = a
    for t in np.arange(0, 90.01, .5):
        while not free(a + t, r):
            r += .02
            if r > p31 * 1.3: raise SystemExit(f"the star jams at {t}")
        if r > p31 * .52 and not jumped: rows.append([float(t), float(r)]); r = max(r, p31); jumped = True
        rows.append([float(t), float(r)])
    if not jumped or abs(r - p31) > 1e-6: raise SystemExit(f"the star takes the date {r / p31:.2f} of a step")
    free_way = next(x for x in np.arange(0, 91, 1.0) if not free(first - x, 0)); FOUND["date"] = dict(start=float(first), table=rows, play=float(free_way)); FOUND["hop"] = hop_table(); return FOUND


def build(b, add, bridge_holes=None):
    """Adds every part of this file. add(group, axis, material, *meshes), the meshes about that axis."""
    f = shapes(b); G = b.G; e = (-13, 13, -13, 13); O = (0, 0); fine = .06; here = lambda l, at: [(a - np.asarray(at), m) for a, m in l]
    def flat(group, axis, mat, body, y, holes=(), g=fine):
        for k in (1, .93, 1.07, .87, 1.13, .81):           # a corner that a line of the grid grazes can leave a hairline: then the grid moves a little
            m = b.cut(body, e, *y, holes, g * k, None, None)
            if not b.open_edges(m): break
        else: raise SystemExit(f"{group} doesn't close")
        add(group, axis, mat, b.put(m, (-axis[0], -axis[1])))
    # --- click
    c = f["click"]; flat_ = lambda l, y, *h: b.extrude([l] + [b.hole(b.circle(r, G["round"])) for r in h], *y, b.bevel(.02))
    add("Click", tuple(c["pivot"]), STEEL, flat_(here([c["loop"]], c["pivot"])[0], (6.58, 6.78), .16))
    seat, side = c["spring"]; pv, tip = c["pivot"], c["tip"]; w = tip - pv; L = np.linalg.norm(w); w = w / L; n = np.array([-w[1], w[0]]); n = n * np.sign(n @ polar(1, seat)); t = np.linspace(0, 1, 6 * G["spiral"] // 4 + 8)[:, None]
    far = pv + n * 1.45 - w * .10; E_ = c["loop"][0]
    for k in np.arange(.2, 1.4, .01):           # as near as it may come to the click
        tp = pv + w * L * .55 + n * k; mid = pv + n * (k + 1.10) + w * L * .30; line = (1 - t) ** 2 * far + 2 * t * (1 - t) * mid + t ** 2 * tp
        if np.min(np.linalg.norm(line[:, None] - np.vstack([E_ * q + np.roll(E_, 1, 0) * (1 - q) for q in np.linspace(0, .97, 30)])[None], axis=-1)) > .035 + C + .004: break
    root = f["click"]["root"] = tuple(far - w * .19)
    add("ClickSpring", root, BLUE, b.put(b.ribbon(line, .07, 6.60, 6.74), (-root[0], -root[1]))); b.STILL_EXTRA["BarrelBridge"].append((STEEL, b.rod(.20, 6.27, 6.78, root)))
    go = lambda c: (cw(tp, 1, c) - tp) @ n; f["click_spring"] = float(go(pv) / go(root))
    # --- the reversers' clutches
    p = f["pawl"]; ring = pawl_ring(p["shift"])
    for i, at in ((1, b.REVERSER_1), (2, b.REVERSER_2)):
        r1i, rr = b.pair(b.REVERSER_T, b.ROTOR_T, 3.2); add(f"Reverser{i}", at, BRASS, b.extrude([b.put_outline(b.gear_outline(b.REVERSER_T, r1i, rr if i == 1 else r1i), b.PHASE[f"rev{i}"]), b.hole(b.facets(ring))], 7.62, 7.78, b.bevel(.018)))
        add(f"Reverser{i}", at, STEEL, b.extrude([b.circle(1.80, G["round"] * 2), b.hole(b.circle(.13, G["round"]))] + b.windows(.34, 1.48, 3, .22, .10, 20), 7.81, 7.89, b.bevel(.02)), b.collar(PAWL_ROOT + .02, 1.90, 7.75, 7.84, G["round"] * 2))
        bars = b.soft(.25, b.disc(O, .42), b.bar(-p["pivot"], p["pivot"], .17)); add(f"Reverser{i}Pinion", at, STEEL, b.cut(bars, (-2, 2, -2, 2), 7.53, 7.595, [(O, .10 - b.SEAT)], .05, b.bevel(.012)), *[b.rod(.07, 7.57, 7.79, tuple(s * p["pivot"]), 12) for s in (1, -1)])
        for s, x in ((1, "A"), (-1, "B")): add(f"Reverser{i}Pawl{x}", tuple(np.array(at) + s * p["pivot"]), BLUE, b.put(b.extrude([here([p["loop"]], p["pivot"])[0], b.hole(b.circle(.10, max(12, G["round"] // 2)))], 7.625, 7.775, b.bevel(.012)), turn=0 if s > 0 else 180))
    # --- the stem, the sliding pinion on its square, and the winding pinion
    X = lambda m: about_stem(m, b); n = G["round"] * 2; line = lambda pts: X(b.lathe(pts, 0, n, closed=False)); p10 = 360 / BREGUET
    sq = lambda h: b.rounded(square(h), .04, 1, least=1); long_box = b.extrude([sq(.20)], 8.60, 9.87)
    add("Stem", O, STEEL, X(long_box), line([(0, 9.84), (.33, 9.84), (.33, 10.64), (.26, 10.64), (.26, 10.86), (.40, 10.86), (.42, 10.88), (.42, 20.48), (.40, 20.50), (0, 20.50)]))
    disc = lambda r, x0, x1, c=.01: X(b.extrude([b.circle(r, n), b.hole(sq(.23))], x0, x1, b.edge(0, c), b.edge(0, c)))
    low = 9.70; saw = breguet(low); a = [k * p10 for k in range(BREGUET + 1)]
    teeth = face_teeth(b, .43, .56, 9.625, lambda t, s: 9.745 + saw(t, s) - low, a); castle = []
    for k in range(CASTLE_T): m = -90 + (k + .5) * 45; castle += [(m - 7.5), (m + 7.5)]
    up = lambda t, s: 9.02 if any(m <= t + s * 1e-6 <= n_ for m, n_ in zip(castle[::2], castle[1::2])) or any(m <= t + s * 1e-6 - 360 <= n_ for m, n_ in zip(castle[::2], castle[1::2])) else 9.20
    brk = sorted({x % 360 for x in castle}); brk = brk + [brk[0] + 360]; crown = face_teeth(b, .43, .575, 9.255, up, brk, -1)
    add("SlidingPinion", O, STEEL, X(teeth), X(crown), disc(.45, 9.03, 9.30), disc(.575, 9.24, 9.375), disc(.34, 9.35, 9.63), disc(.45, 9.60, 9.72))
    u = (b.PHASE["crown"] / (360 / b.CROWN_T)) % 1; saw2 = breguet(9.93 - BREGUET_H + .0, BREGUET_PLAY); a2 = [BREGUET_PLAY + k * p10 for k in range(BREGUET + 1)]
    add("WindingPinion", O, STEEL, X(b.gear(b.WINDING_T, .70, 2.0, 9.98, 10.60, .36, turn=90 - (.5 + u) * 360 / b.WINDING_T)), X(face_teeth(b, .43, .565, 10.00, lambda t, s: saw2(t, s) + .005, a2, -1)))
    # --- setting lever, yoke, detent, stop lever
    flat("SettingLever", LEVER_P, STEEL, f["lever"], LEVER_Y, [(LEVER_P, .19)], .05); at = lambda q, c: (q[0] - c[0], q[1] - c[1])
    add("SettingLever", LEVER_P, STEEL, b.rod(.08, 5.05, 5.65, at((GROOVE_X, 0), LEVER_P)), b.rod(PIN_R, 1.50, 4.93, at(PIN_Q, LEVER_P)))
    flat("Yoke", YOKE_P, BRUSHED, f["yoke"], YOKE_Y, [(YOKE_P, .17)], .05); add("Yoke", YOKE_P, STEEL, b.rod(.07, 4.79, 5.55, at((YOKE_X, 0), YOKE_P)), b.rod(LUG_R, 4.79, 5.08, at(LUG, YOKE_P)))
    flat("LeverJumper", JUMPER_P, BLUE, f["jumper"], YOKE_Y, [(JUMPER_P, .15)], .05)
    flat("StopLever", STOP_P, BRUSHED, f["stop"], STOP_Y, [(STOP_P, .15)], .05); add("StopLever", STOP_P, STEEL, b.rod(.07, 2.72, 5.24, at(f["stop_post"], STOP_P)))
    for (q, r, y) in ((LEVER_P, .16, 5.16), (YOKE_P, .14, 4.86), (JUMPER_P, .12, 4.86), (STOP_P, .12, 2.80)): b.STILL_EXTRA["MainPlate"].append((STEEL, b.rod(r, 2.55, y, q)))
    # --- the setting wheel, the rocker with the corrector wheel, and its star
    r_up = SETTING_T * (.523 * 2 * math.pi / CASTLE_T) / (2 * math.pi); r_lo = LOW_T * M_LOW / 2; r_k = SIDE_T * M_LOW / 2
    add("SettingWheel", S, BRASS, b.simple(b.gear, SETTING_T, r_up, .52, 5.33, 5.48, .14 - b.SEAT, 5, .42)); add("SettingWheel", S, STEEL, b.rod(.14, 1.16, 5.60), b.rod(.09, 5.56, 6.10), b.simple(b.gear, LOW_T, r_lo, r_k, 1.19, 1.35, .14 - b.SEAT))
    k0 = tuple(K[0]); d = math.degrees(math.atan2(k0[1] - S[1], k0[0] - S[0])); spin = b.mate(0, LOW_T, SIDE_T, d); b.PHASE["corrector"] = spin
    flat("SettingRocker", S, BRUSHED, f["rocker"], ROCK_Y, [(S, .17)], .05); add("SettingRocker", S, STEEL, b.rod(.12, .74, 1.53, at(k0, S)))
    add("CorrectorWheel", k0, BRASS, b.simple(b.gear, SIDE_T, r_k, r_lo, 1.20, 1.34, .15, 4, .40, turn=spin)); add("CorrectorWheel", k0, STEEL, b.extrude([b.rounded(f["star"], .05, 2, least=1), b.hole(b.circle(.15, G["round"]))], .74, .90, b.bevel(.02)), b.ring(.15, .30, .88, 1.22))


# ---------------------------------------------------------------- what a watchmaker would work out. All of it estimates
def estimates(b):
    """Torques, power and swing from the sizes in this model and usual figures for the metals. Not measured, and no friction is modelled."""
    m = Main(); h = Hair(); E = 2.05e11; g = 9.81; brass = 8500.0; rad = math.pi / 180
    rim = math.pi * (3.40 ** 2 - 2.98 ** 2) * .36; I = brass * rim * 1e-9 * (3.19e-3) ** 2 * 1.12
    k = I * (2 * math.pi * b.HERTZ) ** 2; Lh = h.length() * 1e-3; thick = (12 * k * Lh / (E * h.HIGH * 1e-3)) ** (1 / 3)
    t = m.THICK * 1e-3; B = E * m.HIGH * 1e-3 * t ** 3 / 12 / (m.L * 1e-3); bent = lambda N: B * 2 * math.pi * (N - m.empty + 6)       # the spring was coiled backwards before: about 6 turns of tension are left when it has run down
    full, half, low = bent(m.full), bent(m.file), bent(m.empty + 1)
    per = lambda T: T * 2 * math.pi / (6 * 3600); train, escape, Q = .95 ** 4, .35, 230.0
    def swing(T): return math.sqrt(per(T) * train * escape * Q / (math.pi * b.HERTZ * k)) / rad       # power in = pi f k A^2 / Q
    a0, a1 = 9.62e-3, 12.15e-3; dens = brass; weight = dens * math.pi / 2 * (a1 ** 2 - a0 ** 2) * (.65 + .50) * 1e-3; arm = 4 / (3 * math.pi) * (a1 ** 3 - a0 ** 3) / (a1 ** 2 - a0 ** 2); ratio = float(b.ROTOR_RATIO); pull = weight * g * arm
    r3 = lambda x: float(f"{x:.3g}")
    return dict(note="Estimates from this model's sizes and usual figures for steel and brass (train 95% at each of 4 meshes, escapement 35%, balance quality 230). Nothing here was measured or simulated.",
                balance_inertia_mg_cm2=r3(I * 1e6 * 1e4), hairspring_stiffness_nNm_per_degree=r3(k * rad * 1e9), hairspring_length_mm=r3(Lh * 1e3), hairspring_thickness_needed_mm=r3(thick * 1e3), hairspring_thickness_drawn_mm=.035,
                mainspring_length_mm=r3(m.L), mainspring_thickness_mm=m.THICK, mainspring_height_mm=m.HIGH, mainspring_turns=r3(m.full - m.empty), hours_from_full=round((m.full - m.empty) * 6 * .85),
                torque_full_mNm=r3(full * 1e3), torque_half_mNm=r3(half * 1e3), torque_low_mNm=r3(low * 1e3), power_half_uW=r3(per(half) * 1e6), balance_swing_full_degrees=round(swing(full)), balance_swing_half_degrees=round(swing(half)), balance_swing_low_degrees=round(swing(low)),
                rotor_weight_g=r3(weight * 1e3), rotor_pull_uNm=r3(pull * 1e6), rotor_can_wind_mNm=r3(pull * ratio * .75 * 1e3), rotor_turns_for_a_full_wind=round((m.full - m.empty) * ratio), crown_turns_for_a_full_wind=r3((m.full - m.empty) * 6))
