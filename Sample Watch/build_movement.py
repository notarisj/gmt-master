#!/usr/bin/env python3
"""Builds the sample GMT watch with an automatic movement inside, behind a clear case back.

    python3 build_movement.py            writes watch-movement.usda, watch-movement-detail.usda, a .zip of each, and movement.json
    python3 build_movement.py --out DIR  writes them there
    python3 build_movement.py --app-materials   uses only the twelve materials of docs/MODEL.md

Needs Python 3.9+, numpy, and build_watch.py, escapement.py and keyless.py beside it. The outside of the watch is build_watch.py's.
movement.json says what each moving group turns about, and how far at any time. An original design. MIT License, as in build_watch.py.
"""
import json
import math
import os
import sys
import zipfile
from fractions import Fraction
import numpy as np
import build_watch as w
import escapement as esc
import keyless as ky
from build_watch import (circle, deform, edge, flip, finish, hole, join, lathe, rounded, split, surface, unit, banded)

# ---------------------------------------------------------------- measurements, all in millimetres
# Everything here is drawn in (x, z, y): x to 3 o'clock, z to 12 o'clock, y away from the dial, all as seen from the front.

BORE = 12.6                         # the case's inside
PLATE_R, RIM_R = 12.30, 11.85
GAP = 0.03                          # around what turns
SEAT = 0.02                         # what is fixed to something reaches this far into it: no air shows between them
SLACK = 0.018                       # each tooth is this much thinner at either side

polar = lambda r, a: (r * math.cos(math.radians(a)), r * math.sin(math.radians(a)))
CENTRE = (0.0, 0.0)
CROWN_WHEEL = (8.0, 0.0)
BARREL = polar(5.6, 50.6)
THIRD = polar(4.5, 280)
ESCAPE = polar(4.4, 165)
_d, _e = 7.95, esc.PIVOT + esc.ARM
BALANCE = polar(_d, 165 + math.degrees(math.acos((4.4 ** 2 + _d ** 2 - _e ** 2) / (2 * 4.4 * _d))))
AXIS = math.degrees(math.atan2(BALANCE[1] - ESCAPE[1], BALANCE[0] - ESCAPE[0]))            # from the escape wheel to the balance
along = lambda s, side=0: tuple(np.array(ESCAPE) + np.array(polar(s, AXIS)) + np.array(polar(side, AXIS + 90)))
LEVER = along(esc.PIVOT)
HAIR_END = AXIS + 220               # where the hairspring's outer end is held, as seen from the balance
MINUTE = polar(3.0, ky.MINUTE_AT)
DATE = polar(6.0, ky.MINUTE_AT)
REDUCTION = tuple(np.array(BARREL) + polar(4.7, 176))


def meet(a, ra, b, rb, side):
    """Where circles about a and b cross."""
    a, b = np.array(a), np.array(b); d = b - a; L = np.linalg.norm(d); u = d / L; x = (L * L + ra * ra - rb * rb) / (2 * L); y = math.sqrt(ra * ra - x * x)
    return tuple(a + u * x + side * y * np.array([-u[1], u[0]]))


REVERSER_1 = meet(CENTRE, 3.2, REDUCTION, 2.5, 1)
REVERSER_2 = meet(REVERSER_1, 2 * 3.2 * 44 / 66, REDUCTION, 2.5, 1)

# Teeth
BARREL_T, CENTRE_P = 72, 12
CENTRE_T, THIRD_P = 80, 10
THIRD_T, SECONDS_P = 75, 10
SECONDS_T, ESCAPE_P = 96, 8
CANNON, MINUTE_T, MINUTE_P, HOUR_T = 12, 36, 12, 48
GMT_P, GMT_T, DATE_T, DATE_DAYS = 10, 80, 80, 31
ROTOR_T, REVERSER_T, REVERSER_P, REDUCTION_T, REDUCTION_P, RATCHET_T, CROWN_T, WINDING_T = 22, 44, 8, 56, 8, 84, 40, 14
ROTOR_RATIO = Fraction(REVERSER_T, ROTOR_T) * Fraction(REDUCTION_T, REVERSER_P) * Fraction(RATCHET_T, REDUCTION_P)      # turns of the rotor for one of the ratchet wheel
GUARD, SAFE_R = 2.66, .46             # the lever's guard point, and the safety roller that it keeps to
HERTZ = 4                           # the balance: 28,800 half-swings an hour
SWING = 270                         # how far the balance swings to either side, in degrees

# The date's ring
RING = (7.46, 8.30, 8.90)           # tips, roots, outside
RING_Y = (0.68, 0.90)
FINGER_R, FINGER_W, SNAP_AT = 1.74, 0.30, 0.36

LIGHT = dict(circle=240, small=24, arc=2, edge=2, tooth=12, flute=10, crowntop=3, strip=2.4, lens=(6, 6), glyph=0.003)
LEVEL = {"watch-movement": (LIGHT, dict(flank=2, round=20, big=120, top=1, tol=.006, band=3, spiral=26)),
         "watch-movement-detail": (dict(w.STANDARD, small=48), dict(flank=3, round=32, big=240, top=2, tol=.0025, band=5, spiral=52))}
G = None
PHASE, DATE_SHIFT, STILL_EXTRA = {}, [0.0], {}
pair = lambda a, b, d: (d * a / (a + b), d * b / (a + b))
MATERIALS = w.MATERIALS + ["Brass", "Ruby", "Steel_Blued"]
KNOWN = {"Brass": "Steel_Brushed", "Ruby": "Platinum", "Steel_Blued": "Steel_Polished"}


# ---------------------------------------------------------------- shapes

def extrude(loops, h0, h1, top=None, bottom=None, fill=w.ears):
    """As in build_watch.py, but bevels meet at hard corners: there both sides move in by the same, mitred way."""
    top, bottom = top or edge(), bottom or edge(); rows = [(i, h1 - d, a, b) for i, d, a, b in top] + [(i, h0 + d, a, -b) for i, d, a, b in bottom[::-1]]; side, ways = [], []
    for A, M in loops:
        O = M.copy(); same = lambda k: np.linalg.norm(A - np.roll(A, k, 0), axis=1) < 1e-7
        for k in (1, -1): m = same(k); N = np.roll(M, k, 0); O[m] = ((M + N) / np.maximum(1 + (M * N).sum(1), .35)[:, None])[m]
        ways.append(O)
        side.append(surface(np.stack([np.column_stack([w.snap(A - O * i), np.full(len(A), h)]) for i, h, _, _ in rows]), np.stack([np.column_stack([M * a, np.full(len(A), b)]) for _, _, a, b in rows])))
    caps = []
    for inset, h, s in ((top[0][0], h1, 1), (bottom[0][0], h0, -1)):
        flat = []
        for (A, M), O in zip(loops, ways): a = w.snap(A - O * inset); flat.append(a[np.linalg.norm(a - np.roll(a, 1, 0), axis=1) > 1e-9])
        V, F = fill(flat); caps.append(finish(np.column_stack([V, np.full(len(V), h)]), np.tile([0, 0, float(s)], (len(V), 1)), F))
    return w.heal(join(*side, *caps))[:3]


def put(m, at=(0, 0), turn=0.0):
    """Turns a mesh anticlockwise as seen from the front, then moves it."""
    a = math.radians(turn); c, s = math.cos(a), math.sin(a); R = np.array([[c, s, 0], [-s, c, 0], [0, 0, 1]])
    return m[0] @ R + [at[0], at[1], 0], m[1] @ R, m[2]


def put_outline(l, turn): a = math.radians(turn); R = np.array([[math.cos(a), math.sin(a)], [-math.sin(a), math.cos(a)]]); return l[0] @ R, l[1] @ R


def rod(r, y0, y1, at=(0, 0), n=None, c=0.02):
    c = min(c, r * .3, (y1 - y0) * .3); return put(lathe([(0, y0), (r - c, y0), (r, y0 + c), (r, y1 - c), (r - c, y1), (0, y1)], 0, n or G["round"], closed=False), at)


def ring(r0, r1, y0, y1, at=(0, 0), n=None, c=0.02):
    c = min(c, (r1 - r0) * .3, (y1 - y0) * .3)
    return put(lathe([(r0, y0), (r1 - c, y0), (r1, y0 + c), (r1, y1 - c), (r1 - c, y1), (r0 + c, y1), (r0, y1 - c)], 0, n or G["round"]), at)


def collar(r0, r1, y0, y1, n=None): return extrude([circle(r1, n or G["round"]), hole(circle(r0, n or G["round"]))], y0, y1)      # a ring with plain edges, for between two others


def profile(teeth, pitch_r, mate_r, inside=False):
    """Half a tooth, from its foot to its tip, as radius and half angle: a radial flank, then the curve that a circle of half
    the other wheel's radius draws as it rolls on this one. Such teeth pass their turning on evenly."""
    m = 2 * pitch_r / teeth; half = math.pi / (2 * teeth) - SLACK / pitch_r; q = mate_r / 2; tip = pitch_r + .92 * m; foot = pitch_r - 1.22 * m; pts = [(foot, half), (pitch_r, half)]
    prev = (pitch_r, half)
    for t in np.linspace(0, 1.2, 4001)[1:] * q / pitch_r:
        x = (pitch_r + q) * math.cos(t) - q * math.cos((pitch_r + q) / q * t); y = (pitch_r + q) * math.sin(t) - q * math.sin((pitch_r + q) / q * t)
        r, a = math.hypot(x, y), half - math.atan2(y, x)
        if r >= tip or a <= half * .16: break
        prev = (r, a); pts.append(prev)
    curve = pts[1:]; k = np.linspace(0, len(curve) - 1, G["flank"] + 1).round().astype(int)
    return [pts[0]] + [curve[i] for i in k]


def gear_outline(teeth, pitch_r, mate_r):
    """The outline of all teeth, one of them at angle 0, with hard corners at foot and tip."""
    h = profile(teeth, pitch_r, mate_r); step = 2 * math.pi / teeth; A, M = [], []
    side = [(r, a) for r, a in h]; P = np.array([(r * math.cos(a), r * math.sin(a)) for r, a in side])       # the tooth's anticlockwise side, foot to tip
    T = np.gradient(P, axis=0); T[0] = P[1] - P[0]; N = unit(np.column_stack([-T[:, 1], T[:, 0]])); N *= np.sign((N * [0, 1]).sum(1))[:, None]
    lo, ln = P * [1, -1], N * [1, -1]
    for k in range(teeth):
        c, s = math.cos(k * step), math.sin(k * step); R = np.array([[c, s], [-s, c]]); x = np.array([1.0, 0])
        a = np.vstack([P[:1] * [1, -1], lo, lo[-1:], P[-1:], P[::-1], P[:1]]); foot = lambda t: np.array([math.cos(t), math.sin(t)])
        n = np.vstack([foot(-side[0][1])[None], ln, x[None], x[None], N[::-1], foot(side[0][1])[None]])
        A.append(a @ R); M.append(n @ R)
    return np.vstack(A), np.vstack(M)


def windows(r0, r1, spokes, width, corner=.16, turn=0.0):
    """The openings between a wheel's spokes."""
    out = []; n = max(4, G["big"] // (4 * spokes))
    for k in range(spokes):
        mid = (k + .5) * 2 * math.pi / spokes + math.radians(turn); h = math.pi / spokes
        a1, a0 = h - math.asin(width / 2 / r1), h - math.asin(width / 2 / r0)
        pts = [(r1 * math.cos(mid + a), r1 * math.sin(mid + a)) for a in np.linspace(-a1, a1, n * 2)] + [(r0 * math.cos(mid + a), r0 * math.sin(mid + a)) for a in np.linspace(a0, -a0, n)]
        rr = [corner if i in (0, 2 * n - 1, 2 * n, 3 * n - 1) else 9 for i in range(3 * n)]
        out.append(hole(rounded(pts, rr, 3, least=1)))
    return out


def bevel(c=.02): return edge(0, c) if G["top"] else None
def fine(c=.02): return edge(0, c) if G["top"] > 1 else None


def gear(teeth, pitch_r, mate_r, y0, y1, bore, spokes=0, hub=None, turn=0.0, both=False):
    loops = [gear_outline(teeth, pitch_r, mate_r), hole(circle(bore, G["round"]))]; rim = pitch_r - 1.22 * 2 * pitch_r / teeth
    if spokes: loops += windows(hub or bore * 2, rim - max(.22, .09 * rim), spokes, max(.22, .075 * rim))
    return put(extrude(loops, y0, y1, bevel(.018), fine(.018)), turn=turn)


def simple(f, *a, **k):
    """In the standard model: a wheel that no view from outside shows, with fewer facets and without bevels."""
    global G; keep = G
    if G["top"] < 2: G = dict(G, flank=1, top=0)
    try: return f(*a, **k)
    finally: G = keep


def mate(turn1, n1, n2, direction):
    """How a second wheel must stand so that its gaps meet the first one's teeth. direction: from the first to the second, in degrees."""
    u = ((turn1 - direction) / (360 / n1)) % 1; return direction + 180 + (360 / n2) * (.5 - u)


def toward(a, b): return math.degrees(math.atan2(b[1] - a[1], b[0] - a[0]))


# outlines from distances: circles, bars and boxes, joined with soft corners or cut out of each other
def disc(c, r): return lambda p: np.hypot(p[..., 0] - c[0], p[..., 1] - c[1]) - r
def bar(a, b, r, r2=None):
    a, b = np.array(a, float), np.array(b, float); d = b - a; L2 = d @ d
    def f(p):
        t = np.clip(((p - a) @ d) / L2, 0, 1); return np.hypot(*np.moveaxis(p - a - t[..., None] * d, -1, 0)) - (r + ((r2 or r) - r) * t)
    return f
def box(x0, x1, z0, z1): return lambda p: np.maximum(np.maximum(x0 - p[..., 0], p[..., 0] - x1), np.maximum(z0 - p[..., 1], p[..., 1] - z1))
def both(*fs):
    def f(p):
        d = fs[0](p)
        for g in fs[1:]: d = np.maximum(d, g(p))
        return d
    return f
def without(a, *bs):
    def f(p):
        d = a(p)
        for g in bs: d = np.maximum(d, -g(p))
        return d
    return f
def soft(k, *fs):
    def f(p):
        d = fs[0](p)
        for g in fs[1:]:
            e = g(p); h = np.maximum(k - np.abs(d - e), 0) / k; d = np.minimum(d, e) - h * h * k / 4
        return d
    return f
def moved(f, at, turn=0.0):
    a = math.radians(turn); c, s = math.cos(a), math.sin(a); R = np.array([[c, -s], [s, c]]); return lambda p: f((p - np.array(at)) @ R)


def contour(f, extent, g=.06, tol=None):
    """The outlines of where f is below 0, the outside first, with normals that are smooth except at corners."""
    tol = tol or G["tol"]; x0, x1, z0, z1 = extent; xs, zs = np.arange(x0 - 2.13 * g, x1 + 3 * g, g), np.arange(z0 - 2.31 * g, z1 + 3 * g, g)
    D = f(np.stack(np.meshgrid(xs, zs, indexing="ij"), -1)); D = np.where(np.abs(D) < 1e-9, 1e-9, D); nxt = {}
    neg = D < 0; s = neg[:-1, :-1].astype(int) + neg[1:, :-1] + neg[1:, 1:] + neg[:-1, 1:]
    for i, j in zip(*np.nonzero((s > 0) & (s < 4))):
        c = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]; n = [neg[a] for a in c]
        out = [k for k in range(4) if n[k] and not n[(k + 1) % 4]]; into = [k for k in range(4) if not n[k] and n[(k + 1) % 4]]
        e = lambda q: ((min(c[q], c[(q + 1) % 4])), (max(c[q], c[(q + 1) % 4])))
        for k in out: nxt[e(k)] = e(next((k - d) % 4 for d in range(1, 5) if (k - d) % 4 in into))
    loops = []
    while nxt:
        a = first = next(iter(nxt)); l = []
        while True:
            (i, j), (k, m) = a; t = D[i, j] / (D[i, j] - D[k, m]); l.append((xs[0] + g * (i + (k - i) * t), zs[0] + g * (j + (m - j) * t))); a = nxt.pop(a)
            if a == first: break
        p = np.array(l)
        def grad(p, h=1e-4): return np.stack([(f(p + d) - f(p - d)) / (2 * h) for d in np.eye(2) * h], -1)
        for _ in range(3): q = grad(p); p = p - np.clip(f(p), -g, g)[:, None] * q / np.maximum((q * q).sum(1), .3)[:, None]
        p = p[np.linalg.norm(p - np.roll(p, 1, 0), axis=1) > g * .12]
        def thin(a, b):
            if b - a < 2: return [a]
            d = p[b % len(p)] - p[a]; q = p[a + 1:b] - p[a]; L = np.linalg.norm(d)
            e = np.abs(q[:, 0] * d[1] - q[:, 1] * d[0]) / L if L > 1e-9 else np.linalg.norm(q, axis=1); m = int(np.argmax(e))
            return [a] if e[m] < tol else thin(a, a + 1 + m) + thin(a + 1 + m, b)
        half = int(np.argmax(np.linalg.norm(p - p[0], axis=1))); p = p[thin(0, half) + thin(half, len(p))]
        t = unit(np.roll(p, -1, 0) - p); r = np.column_stack([t[:, 1], -t[:, 0]]); A, M = [], []
        for i in range(len(p)):
            a, b = r[i - 1], r[i]
            if a @ b < .80: A += [p[i], p[i]]; M += [a, b]
            else: A.append(p[i]); M.append(unit(a + b))
        loops.append((np.array(A), np.array(M)))
    size = lambda l: (l[0][:, 0] * np.roll(l[0][:, 1], -1) - l[0][:, 1] * np.roll(l[0][:, 0], -1)).sum()
    big = max(loops, key=lambda l: abs(size(l)))
    if size(big) < 0: loops = [(a[::-1], -m[::-1]) for a, m in loops]
    loops.sort(key=size, reverse=True); return loops


def cut(f, extent, y0, y1, holes=(), g=.06, top=None, bottom=None, tol=None):
    """A flat part from a distance, with round holes given as (at, radius)."""
    loops = contour(f, extent, g, tol); outer = [l for l in loops if (l[0][:, 0] * np.roll(l[0][:, 1], -1) - l[0][:, 1] * np.roll(l[0][:, 0], -1)).sum() > 0]
    if len(outer) > 1: raise SystemExit(f"a part came out in {len(outer)} pieces near {outer[1][0][0]}")
    return extrude(loops + [hole(circle(r, G["round"], at)) for at, r in holes], y0, y1, top or bevel(.03), bottom)


STRIPE, STRIPE_DEEP, STRIPE_TURN = 1.5, .014, 24.0


def open_edges(m):
    ids = np.unique(np.round(m[0], 4), axis=0, return_inverse=True)[1].ravel()[m[2]]; a, b = ids.ravel(), np.roll(ids, -1, 1).ravel(); n = ids.max() + 1
    return int((~np.isin(a * n + b, b * n + a) & (a != b)).sum())


def bridge(f, extent, y0, y1, holes=()):
    """A bridge, its back in shallow stripes. They are real hollows, so they catch the light."""
    spin = lambda p: p @ np.array([[math.cos(math.radians(STRIPE_TURN)), -math.sin(math.radians(STRIPE_TURN))], [math.sin(math.radians(STRIPE_TURN)), math.cos(math.radians(STRIPE_TURN))]])
    outline = contour(f, extent) + [hole(circle(r, G["round"], at)) for at, r in holes]
    for shift in (0, .011, .023, .037, .049, .061, .073, .087, .097, .111, .131, .151):                 # a line that grazes a corner can leave a hairline: then the lines move a little
        lv = np.arange(-14, 14, STRIPE / (2 * G["band"])) + shift; m = extrude([split((spin(a), spin(n)), lv) for a, n in outline], y0, y1, edge(0, .05), None, banded())
        if not open_edges(m): break
    else: raise SystemExit(f"a bridge doesn't close: {open_edges(m)}")
    m = deform(m, lambda p: np.column_stack([p[:, :2], p[:, 2] - STRIPE_DEEP * (1 - np.cos(2 * math.pi * p[:, 1] / STRIPE)) * np.clip((p[:, 2] - y1 + .2) / .2, 0, 1)]))
    return put(m, turn=STRIPE_TURN)


def ribbon(P, wide, y0, y1):
    """A thin strip on edge along a curve: for springs."""
    t = unit(np.gradient(P, axis=0)); n = np.column_stack([t[:, 1], -t[:, 0]]); h = wide / 2; k = len(P); one = np.ones(k); z = 0 * one
    rows = [(1, y0, 0, -1), (1, y0, 1, 0), (1, y1, 1, 0), (1, y1, 0, 1), (-1, y1, 0, 1), (-1, y1, -1, 0), (-1, y0, -1, 0), (-1, y0, 0, -1)]
    S = np.stack([np.column_stack([P + n * h * s, one * y]) for s, y, _, _ in rows]); N = np.stack([np.column_stack([n * a, one * b]) for _, _, a, b in rows])
    ends = []
    for i, s in ((0, -1), (k - 1, 1)):
        q = np.array([S[0, i], S[2, i], S[4, i], S[6, i]]); ends.append(finish(q, np.tile([*(t[i] * s), 0], (4, 1)), [(0, 1, 2), (0, 2, 3)]))
    return join(surface(S, N, around=False, closed=True), *ends)


def screw(at, y, r=.42, turn=0.0, tall=.20, sink=.05):
    """A screw's head with a slot, on a face at y. It starts that much below, as the face may be a striped one."""
    foot, y = y - sink, y + GAP; e = edge(0, .04); n = G["round"]; slot = rounded([(-r * .78, -r * .13), (r * .78, -r * .13), (r * .78, r * .13), (-r * .78, r * .13)], 0)
    A, M = circle(r, n); c = .04; deep = y + tall * .5
    side = lathe([(0, foot), (r, foot), (r, y + tall - c), (r - c, y + tall)], 0, n, closed=False)
    once = lambda q: q[np.linalg.norm(q - np.roll(q, 1, 0), axis=1) > 1e-9]; V, F = w.ears([A * (r - c) / r, once(hole(slot)[0])]); top = finish(np.column_stack([V, np.full(len(V), y + tall)]), np.tile([0, 0, 1.], (len(V), 1)), F)
    B, K = hole(slot); wall = surface(np.stack([np.column_stack([B, np.full(len(B), h)]) for h in (deep, y + tall)]), np.tile(np.column_stack([K, 0 * K[:, 0]]), (2, 1, 1)))
    V, F = w.ears([slot[0][np.linalg.norm(slot[0] - np.roll(slot[0], 1, 0), axis=1) > 1e-9]]); floor = finish(np.column_stack([V, np.full(len(V), deep)]), np.tile([0, 0, 1.], (len(V), 1)), F)
    return put(join(side, top, wall, floor), at, turn)


def jewel(at, y1, r=.50, pin=.11):
    """A ruby bearing, a little below the face of the bridge at y1, with an oil sink."""
    y1 -= .02; return put(lathe([(pin + GAP, y1 - .32), (r, y1 - .32), (r, y1 - .03), (r - .03, y1), (.27, y1), (pin + GAP, y1 - .12)], 0, G["round"]), at)


# ---------------------------------------------------------------- the parts. Each moving group: its name, axis, and meshes

def parts():
    """Everything of the movement: {group: (axis, {material: [meshes]})}, meshes already in place."""
    out = {}
    def add(group, axis, material, *ms, turn=0.0, at=None):
        g = out.setdefault(group, (axis, {})); g[1].setdefault(material, []).extend(put(m, axis if at is None else at, turn) for m in ms)
    here = lambda *ms: ms
    # --- how the wheels stand at midnight, so that all teeth sit in the middle of each other's gaps
    P = {}
    centre_p = 0.0; P["barrel"] = mate(centre_p, CENTRE_P, BARREL_T, toward(CENTRE, BARREL)); P["centre"] = 0.0
    P["third_p"] = mate(0, CENTRE_T, THIRD_P, toward(CENTRE, THIRD)); P["third"] = 0.0; P["seconds_p"] = mate(0, THIRD_T, SECONDS_P, toward(THIRD, CENTRE))
    P["seconds"] = 0.0; P["escape_p"] = mate(0, SECONDS_T, ESCAPE_P, toward(CENTRE, ESCAPE))
    P["minute"] = mate(0, CANNON, MINUTE_T, toward(CENTRE, MINUTE)); P["hour"] = mate(0, MINUTE_P, HOUR_T, toward(MINUTE, CENTRE))
    P["gmt"] = mate(0, GMT_P, GMT_T, toward(MINUTE, CENTRE)); P["date"] = mate(0, GMT_P, DATE_T, toward(MINUTE, DATE))
    P["rev1"] = mate(0, ROTOR_T, REVERSER_T, toward(CENTRE, REVERSER_1)); P["rev2"] = mate(P["rev1"], REVERSER_T, REVERSER_T, toward(REVERSER_1, REVERSER_2))
    P["rev1_p"] = mate(0, REDUCTION_T, REVERSER_P, toward(REDUCTION, REVERSER_1)); P["rev2_p"] = mate(0, REDUCTION_T, REVERSER_P, toward(REDUCTION, REVERSER_2))
    P["ratchet"] = mate(0, REDUCTION_P, RATCHET_T, toward(REDUCTION, BARREL)); P["crown"] = mate(P["ratchet"], RATCHET_T, CROWN_T, toward(BARREL, CROWN_WHEEL)); PHASE.update(P)

    main, hair = ky.Main(), ky.Hair()
    # --- the barrel, its spring, and what winds it
    rb, rc = pair(BARREL_T, CENTRE_P, 5.6)
    drum = lathe([(.5, 2.76), (4.45, 2.76), (4.45, 3.30), (4.52, 3.30), (4.52, 4.10), (4.30, 4.10), (4.30, 2.98), (.5, 2.98)], 0, G["big"])
    teeth = extrude([gear_outline(BARREL_T, rb, rc), hole(circle(4.45 - SEAT, G["big"]))], 2.80, 3.22, bevel(.03))
    add("Barrel", BARREL, "Brass", drum, teeth, turn=P["barrel"])
    lid = extrude([circle(4.50, G["big"]), hole(circle(.55, G["round"]))] + windows(1.25, 3.95, 5, .55, .25), 4.07, 4.27, bevel(.03))
    add("Barrel", BARREL, "Steel_Brushed", lid)
    u = np.linspace(0, 1, 18 * G["spiral"]); a = -u * 2 * math.pi * main.file; r = main.r(u, main.file)              # half wound. It tightens as its inner end goes on anticlockwise
    add("Mainspring", BARREL, "Steel_Blued", ribbon(np.column_stack([r * np.cos(a), r * np.sin(a)]), main.THICK, 3.05, 4.02))
    a = np.linspace(-1.3, .35, G["round"] * 2) - 2 * math.pi * main.file; add("Barrel", BARREL, "Steel_Brushed", ribbon(4.24 * np.column_stack([np.cos(a), np.sin(a)]), .14, 3.04, 4.03))       # the bridle: it slips round the wall when the spring is full
    r1, r2 = pair(RATCHET_T, CROWN_T, 6.2)
    add("RatchetWheel", BARREL, "Steel_Polished", rod(.45, 2.68, 6.62), rod(.49, 3.02, 4.05), rod(.30, 1.95, 2.72), gear(RATCHET_T, r1, r2, 6.58, 6.80, .45 - SEAT, 6, 1.15, turn=P["ratchet"]))
    add("RatchetWheel", BARREL, "Steel_Blued", screw((0, 0), 6.80, .85, 35, .18))
    add("CrownWheel", CROWN_WHEEL, "Steel_Polished", gear(CROWN_T, r2, r1, 6.58, 6.80, .45, turn=P["crown"])); add("CrownWheel", CROWN_WHEEL, "Steel_Blued", screw((0, 0), 6.80, .70, -20, .16))
    # --- the train
    ct, tp = pair(CENTRE_T, THIRD_P, 4.5); tt, sp = pair(THIRD_T, SECONDS_P, 4.5); st, ep = pair(SECONDS_T, ESCAPE_P, 4.4)
    tube = lambda r0, r1, y0, y1: ring(r0, r1, y0, y1, c=.01)
    add("CentreWheel", CENTRE, "Steel_Polished", gear(CENTRE_P, rc, rb, 2.76, 3.26, .36 - SEAT), tube(.20, .36, 1.42, 4.72), tube(.20, .27, .60, 1.45))
    add("CentreWheel", CENTRE, "Brass", gear(CENTRE_T, ct, tp, 4.50, 4.66, .36 - SEAT, 5, .75))
    add("ThirdWheel", THIRD, "Steel_Polished", gear(THIRD_P, tp, ct, 4.44, 4.72, .12 - SEAT, turn=P["third_p"]), rod(.12, 2.64, 5.62), rod(.09, 5.58, 6.30), rod(.08, 2.02, 2.68))
    add("ThirdWheel", THIRD, "Brass", gear(THIRD_T, tt, sp, 4.86, 5.02, .12 - SEAT, 5, .62))
    add("SecondsWheel", CENTRE, "Steel_Polished", gear(SECONDS_P, sp, tt, 4.80, 5.08, .13 - SEAT, turn=P["seconds_p"]), rod(.13, .56, 5.62), rod(.09, 5.58, 6.30))
    add("SecondsWheel", CENTRE, "Brass", gear(SECONDS_T, st, ep, 5.16, 5.32, .13 - SEAT, 5, .62))
    # --- the escapement
    start, table = esc.beat(61); frame = AXIS - 90
    A, M = facets(esc.wheel()); add("EscapeWheel", ESCAPE, "Steel_Polished", put(extrude([(A, M), hole(circle(.11 - SEAT, G["round"]))] + windows(.45, 1.40, 4, .20, .10), 3.90, 4.05, bevel(.012)), turn=start + frame),
        put(gear(ESCAPE_P, ep, st, 5.10, 5.37, .11 - SEAT), turn=P["escape_p"]), rod(.11, 2.64, 5.62), rod(.08, 5.58, 6.30), rod(.07, 2.02, 2.68))
    q = esc.SWING; c = np.array([0, esc.PIVOT]); up = lambda x, z: (x, z - esc.PIVOT)
    S = [s - c for s in esc.stones()]; ends = [s[2:].mean(0) for s in S]
    slot = esc.PIN + .03; bal = esc.ARM
    horn = [both(disc(esc.rot((0, bal), sg * q), esc.PIN_R + esc.PIN + .03), box(0, 9, -9, 9) if sg > 0 else box(-9, 0, -9, 9)) for sg in (1, -1)]      # the pin's way out, over the horn that it leaves by
    fork = without(soft(.25, bar((0, 1.7), (0, 2.55), .13, .30), both(disc((0, 2.62), .40), box(-9, 9, 2.3, 9))), box(-slot, slot, bal - esc.PIN_R - esc.PIN - .05, 9), *horn)
    body = lambda p: np.minimum(soft(.30, disc((0, 0), .34), bar((0, 0), (0, 1.9), .16, .13), bar((0, 0), ends[0], .15), bar((0, 0), ends[1], .15))(p), fork(p))
    add("Lever", LEVER, "Steel_Polished", put(cut(body, (-1.9, 1.9, -1.2, 3.2), 4.11, 4.24, [((0, 0), .09 - SEAT)], .03, bevel(.012), tol=.004), turn=frame - q), rod(.09, 2.64, 4.90 - .24), rod(.065, 2.02, 2.68), put(rod(.08, 3.99, 4.14, (0, 1.96), 12), turn=frame - q), put(cut(bar((0, 1.86), (0, GUARD), .10, .045), (-.4, .4, 1.5, 3.0), 3.90, 4.02, (), .03, bevel(.01), tol=.003), turn=frame - q))
    add("Lever", LEVER, "Ruby", *[put(extrude([facets(s[::-1])], 3.86, 4.13, bevel(.015)), turn=frame - q) for s in S])
    # --- the balance: its angle is 0 when the pin points at the lever
    b = SWING; bt = frame + b; n = G["big"]
    wheel = extrude([circle(3.40, n), hole(circle(.13 - SEAT, G["round"]))] + windows(.55, 2.98, 3, .42, .22, 90), 4.92, 5.28, bevel(.05), bevel(.05))
    add("Balance", BALANCE, "Brass", put(wheel, turn=bt), *[put(rod(.15, 5.28 - 2 * SEAT, 5.41, (3.19, 0), 12), turn=bt + 45 * k + 22.5) for k in range(8)])
    pin = [(-.09, -.6 - .02), (-.045, -.6 - .09), (.045, -.6 - .09), (.09, -.6 - .02), (.06, -.6 + .08), (-.06, -.6 + .08)]
    add("Balance", BALANCE, "Steel_Polished", rod(.13, 2.64, 5.90), rod(.085, 5.86, 6.50), rod(.07, 2.02, 2.68), put(extrude([l for l in contour(without(disc((0, 0), SAFE_R), disc((0, -SAFE_R - .10), .235)), (-.6, .6, -.6, .6), .03, .003)] + [hole(circle(.13 - SEAT, G["round"]))], 3.90, 4.02, bevel(.015)), turn=bt), put(extrude([circle(.80, G["round"]), hole(circle(.13 - SEAT, G["round"]))], 4.30, 4.44, bevel(.03), bevel(.03)), turn=bt))
    add("Balance", BALANCE, "Ruby", put(extrude([rounded(pin, .02, 2)], 4.05, 4.33), turn=bt))
    n0 = hair.TURNS + SWING / 360; u = np.linspace(0, 1, int(hair.TURNS * G["spiral"]) * 2); a = np.radians(HAIR_END) - 2 * math.pi * n0 * (1 - u); r = hair.r(u, n0)         # drawn at the end of a swing, wound up by it
    add("Hairspring", BALANCE, "Steel_Blued", ribbon(np.column_stack([r * np.cos(a), r * np.sin(a)]), .035, 5.52, 5.66))
    add("Balance", BALANCE, "Brass", ring(.13 - SEAT, ky.Hair.R0 - .005, 5.48, 5.70))
    # --- behind the dial: hours, 24 hours and the date
    cn, mt = pair(CANNON, MINUTE_T, 3.0); mp, ht = pair(MINUTE_P, HOUR_T, 3.0); gp, gt = pair(GMT_P, GMT_T, 3.0)
    add("CannonPinion", CENTRE, "Steel_Polished", simple(gear, CANNON, cn, mt, 1.18, 1.38, .30), tube(.30, .36, .56, 1.21))
    add("GmtWheel", CENTRE, "Brass", simple(gear, GMT_T, gt, gp, .97, 1.11, .50 - SEAT, 4, .85, turn=P["gmt"])); add("GmtWheel", CENTRE, "Steel_Polished", tube(.36 + GAP, .50, .56, 1.14))
    add("HourWheel", CENTRE, "Brass", simple(gear, HOUR_T, ht, mp, .76, .91, .66 - SEAT, 4, 1.0, turn=P["hour"])); add("HourWheel", CENTRE, "Steel_Polished", tube(.50 + GAP, .66, .56, .94))
    add("MinuteWheel", MINUTE, "Brass", simple(gear, MINUTE_T, mt, cn, 1.18, 1.32, .14 - SEAT, 4, .62, turn=P["minute"]))
    add("MinuteWheel", MINUTE, "Steel_Polished", simple(gear, MINUTE_P, mp, ht, .75, .92, .14 - SEAT), simple(gear, GMT_P, gp, gt, .96, 1.12, .14 - SEAT), rod(.14, .74, 1.42))
    add("DateDriver", DATE, "Brass", simple(gear, DATE_T, gt, gp, .97, 1.11, .16 - SEAT, 4, .55, turn=P["date"])); add("DateDriver", DATE, "Steel_Polished", rod(.16, .73, 1.42))
    tooth, finger, nose, follow = date_works(); DATE_SHIFT[0] = follow["shift"]
    add("DateDriver", DATE, "Steel_Blued", extrude([finger, hole(circle(.16 - SEAT, G["round"]))], .74, .90, bevel(.02)))
    add("DateJumper", follow["pivot"], "Steel_Polished", extrude([nose, hole(circle(.15, G["round"]))], .74, .90, bevel(.02)))
    add("DateWheelTeeth", CENTRE, "Steel_Polished", extrude([circle(RING[2], G["big"]), hole(tooth)], *RING_Y, bevel(.02)))
    # --- winding by the wearer's arm
    rr, r1i = pair(ROTOR_T, REVERSER_T, 3.2); rp, rt = pair(REVERSER_P, REDUCTION_T, 2.5); kp = 4.7 * REDUCTION_P / (REDUCTION_P + RATCHET_T)
    for i, at in ((1, REVERSER_1), (2, REVERSER_2)):
        add(f"Reverser{i}Pinion", at, "Steel_Polished", gear(REVERSER_P, rp, rt, 6.90, 7.19, .10 - SEAT, turn=P[f"rev{i}_p"]), rod(.10, 6.48, 7.93)); add(f"Reverser{i}Pinion", at, "Ruby", ring(.09 - SEAT, .30, 7.56, 7.78))
    add("ReductionWheel", REDUCTION, "Brass", gear(REDUCTION_T, rt, rp, 6.94, 7.10, .12 - SEAT, 4, .60)); add("ReductionWheel", REDUCTION, "Steel_Polished", gear(REDUCTION_P, kp, 4.2, 6.55, 6.84, .12 - SEAT), rod(.12, 6.42, 7.44))
    e = (-12.4, 12.4, -12.4, 12.4); half = lambda p: p[..., 1] - .0
    plate = both(disc((0, 0), 12.12), lambda p: np.minimum(half(p), disc((0, 0), 2.1)(p)))
    opening = lambda a0, a1: both(disc((0, 0), 8.6), lambda p: 3.1 - np.hypot(p[..., 0], p[..., 1]), lambda p: np.maximum(sector(p, a0), -sector(p, a1)))
    rotor = without(plate, *[opening(a, a + 37) for a in (-173.6, -130.2, -86.8, -43.4)])
    add("Rotor", CENTRE, "Steel_Brushed", cut(rotor, e, 7.98, 8.20, [((0, 0), 1.44)], .08))
    rim = both(disc((0, 0), 12.15), lambda p: 9.62 - np.hypot(p[..., 0], p[..., 1]), lambda p: p[..., 1] + .35)
    add("Rotor", CENTRE, "Brass", cut(rim, e, 8.17, 8.88, (), .08, edge(0, .10), None), cut(rim, e, 7.45, 8.01, (), .08, None, edge(0, .05)))
    add("Rotor", CENTRE, "Steel_Polished", gear(ROTOR_T, rr, r1i, 7.62, 7.84, .72), collar(.84, 1.24, 7.815, 7.94), ring(1.107, 1.46, 7.915, 8.34))
    add("Rotor", CENTRE, "Steel_Blued", *[screw(polar(10.9, a), 8.88, .38, a, .10) for a in (-150, -90, -30)])
    ky.build(sys.modules[__name__], add); return out, P, dict(start=start, beat=table, date=follow)


def sector(p, a): a = math.radians(a); return p[..., 0] * math.sin(a) - p[..., 1] * math.cos(a)


def facets(pts):
    """A plain polygon as an outline, with hard corners."""
    return rounded(np.asarray(pts), 0)


# ---------------------------------------------------------------- the date's ring, finger and spring
def ring_radius(a):
    """The ring's inner edge at an angle from a tooth's middle, in degrees."""
    p = 360 / DATE_DAYS; x = abs((a + p / 2) % p - p / 2); lo, hi = 1.0, 2.5
    return RING[0] + (RING[1] - RING[0]) * min(max((x - lo) / (hi - lo), 0), 1)


def ring_outline(shift=0.0):
    p = 360 / DATE_DAYS; pts = [polar(ring_radius(x), k * p + x + shift) for k in range(DATE_DAYS) for x in (-2.5, -1.0, 1.0, 2.5)]
    return np.array(pts)


JUMPER_PIVOT_R, NOSE_R = 5.75, 7.96


def date_works():
    """The finger pushes one tooth to the jumper's peak at midnight, and the jumper throws the ring the rest of the way.
    All of it follows from the shapes: this turns the finger in small steps and lets it push."""
    pitch = 360 / DATE_DAYS; out = toward(CENTRE, DATE); side = lambda p, v: float((np.asarray(p) - polar(1, out) * np.dot(p, polar(1, out))) @ polar(1, out - 90))
    fr = FINGER_R; a_snap = math.degrees(math.asin(SNAP_AT / fr))                                   # the finger's turn past its line at midnight, clockwise
    tip = [(1.02, -.22), (fr - .18, -FINGER_W / 2), (fr, -.05), (fr - .02, .06), (fr - .18, FINGER_W / 2), (1.02, .30)]
    hub = [polar(.52, a) for a in np.linspace(38, 322, 22)]; finger = np.array([(.62, -.36)] + tip[0:1] + tip[1:-1] + tip[-1:] + [(.62, .42)] + hub)
    at = lambda past: esc.rot(finger, out - past, (0, 0)) + np.array(DATE)                          # past: degrees clockwise from pointing straight out
    # where the ring stands at rest: the pushed tooth is half a pitch on when the finger is at a_snap
    f = at(a_snap); lo, hi = out - pitch * 1.5, out + pitch * 1.5
    free = lambda s, F: esc.gap(ring_outline(s), F) > .025
    s = next(x for x in np.arange(out, out - pitch * 1.2, -.02) if free(x, f) and not free(x + .02, f)); shift = s + pitch / 2        # a tooth's angle at rest
    rows = []; r = 0.0; done = False
    for past in sorted([*np.arange(-75, 75.01, .5), a_snap]):
        F = at(past)
        while not free(shift - r, F):
            r += .02
            if r > pitch * 1.4: raise SystemExit("the finger jams in the date's ring")
        if past >= a_snap - 1e-9 and not done:
            if abs(r - pitch / 2) > .6: raise SystemExit(f"at midnight the ring is at {r:.2f}, not at half of {pitch:.2f}")
            rows.append((past - a_snap, r)); r = pitch; done = True
        rows.append((past - a_snap, r))
    if abs(r - pitch) > 1e-6: raise SystemExit("the finger touches a second tooth")
    # the jumper: a nose between two teeth, on an arm about a pivot
    k = round((168 - shift) / pitch - .5); seat = shift + (k + .5) * pitch; pv = np.array(polar(JUMPER_PIVOT_R, seat + 52)); nose_at = np.array(polar(NOSE_R, seat))
    u = np.array(polar(1, seat)); v = np.array([-u[1], u[0]]); arm = moved(bar((0, 0), (np.linalg.norm(nose_at - u * .95 - pv), 0), .34, .20), pv, toward(pv, nose_at - u * .95))
    wedge = lambda p: np.maximum(np.abs((p - nose_at) @ v) * .7071 + ((p - nose_at) @ u) * .7071, -((p - nose_at) @ u) - 1.05)
    body = lambda p: soft(.25, arm, both(wedge, lambda q: np.abs((q - nose_at) @ v) - .62))(p + pv)
    loop = contour(body, (-9, 9, -9, 9), .05, .004); nose = loop[0]; N = nose[0] + pv
    jam = []; way = None
    lift = lambda x: esc.rot(N, x * sign, pv)
    sign = 1 if np.dot(esc.rot(nose_at, 1, pv) - nose_at, u) < 0 else -1; x = 0.0
    near = lambda s: (lambda R: R[np.abs((np.degrees(np.arctan2(R[:, 1], R[:, 0])) - seat + 180) % 360 - 180) < 3.2 * pitch])(ring_outline(s))
    for t in np.linspace(0, pitch, 63):
        R = near(shift - t); x = 0.0
        # an open run of the ring's edge: closed behind it, well away from the nose
        c = np.vstack([R, [np.array(polar(9.6, math.degrees(math.atan2(*R[i][::-1])))) for i in (-1, 0)]]) if True else R
        while esc.gap(c, lift(x)) < .025:
            x += .05
            if x > 25: raise SystemExit("the date's jumper can't get out of the way")
        jam.append((float(t), x * sign))
    return facets(ring_outline(shift)), rounded(at(a_snap) - np.array(DATE), .04, 2, least=1), nose, dict(pivot=tuple(pv), push=rows, jumper=jam, shift=shift)


# ---------------------------------------------------------------- what doesn't move
TOP = 6.32                          # the back of the bridges


def fixed():
    """The plate, bridges, cocks and the stem: {group: {material: [meshes]}}."""
    out = {}; add = lambda m, *x: out.setdefault(now, {}).setdefault(m, []).extend(x); now = "MainPlate"; e = (-12.4, 12.4, -12.4, 12.4); rimmed = disc((0, 0), 12.25)
    # two layers: the lower one is open where the rocker swings, the upper one holds the lower jewels
    f = ky.shapes(sys.modules[__name__]); feet = [(THIRD, .08), (ESCAPE, .07), (LEVER, .065), (BALANCE, .07)]
    add("Steel_Brushed", cut(without(disc((0, 0), PLATE_R), f["pocket"]), e, 1.46, 1.88, [((0, 0), .62)], .10), cut(without(disc((0, 0), PLATE_R), ky.swept(np.array([ky.cw(ky.PIN_Q, ky.lever(p), ky.LEVER_P) for p in ky.STAGES]), ky.PIN_R + .08)), e, 1.86, 2.58, [((0, 0), .62), (BARREL, .33), (ky.S, .19)] + [(a, .48) for a, _ in feet], .10))
    for a, r in feet: add("Ruby", put(lathe([(r + GAP, 2.24), (.50, 2.24), (.50, 2.53), (.47, 2.56), (.27, 2.56), (r + GAP, 2.45)], 0, G["round"]), a))
    for g, l in STILL_EXTRA.items():
        now = g
        for mat, m in l: add(mat, m)
    now = "MainPlate"
    add("Steel_Brushed", ring(RIM_R, PLATE_R, 2.55, 5.44, n=G["big"]))
    stem = lambda p: np.minimum(bar((10.1, 0), (13, 0), 1.12)(p), box(8.52, 13, -2.2, 2.2)(p)); click = tuple(f["click"]["pivot"]); reach = disc(BALANCE, 3.75); names = {}
    feet = lambda f, *at: [cut(both(f, lambda p: RIM_R + .03 - np.hypot(p[..., 0], p[..., 1]), disc(polar(12.1, a), 2.4)), e, 5.42, 5.56, (), .06, edge(), edge()) for a in at]      # what a bridge stands on, along the plate's rim
    # the barrel's bridge
    now = "BarrelBridge"
    f = both(without(soft(1.2, disc(BARREL, 3.4), bar(BARREL, polar(11.6, 30), 1.9), bar(BARREL, polar(11.6, 78), 1.9), bar(BARREL, CROWN_WHEEL, 1.2), bar(BARREL, click, 1.7, .9), bar(click, f["click"]["root"], .7, .4), bar(CROWN_WHEEL, ky.S, 1.0, .9)), stem, disc((0, 0), 2.62), bar(polar(2, 135), polar(13, 110), 2.4)), rimmed)
    add("Steel_Brushed", bridge(f, e, 5.52, TOP, [(BARREL, .45 + GAP), (ky.S, .33)]), *feet(f, 30, 78))
    add("Ruby", put(lathe([(.09 + GAP, TOP - .34), (.35, TOP - .34), (.35, TOP - .05), (.32, TOP - .02), (.20, TOP - .02), (.09 + GAP, TOP - .12)], 0, G["round"]), ky.S)); add("Steel_Polished", rod(.42, TOP - .05, 6.72, CROWN_WHEEL))
    add("Steel_Polished", rod(.12, TOP - .05, 6.88, click)); add("Steel_Blued", screw(click, 6.82, .30, 15, .10, -GAP))
    # the train's bridge: the middle, the third wheel and the escape wheel
    now = "TrainBridge"
    f = both(without(soft(1.0, disc((0, 0), 1.55), bar((0, 0), THIRD, 1.25), bar(THIRD, polar(11.6, 292), 1.3, 1.7), bar((0, 0), ESCAPE, 1.25), bar(ESCAPE, polar(11.6, 150), 1.2, 1.7)), reach, stem), rimmed)
    add("Steel_Brushed", bridge(f, e, 5.52, TOP, [((0, 0), .48), (THIRD, .48), (ESCAPE, .48)]), *feet(f, 292, 150))
    for at in ((0, 0), THIRD, ESCAPE): add("Ruby", jewel(at, TOP, pin=.09 if at != ESCAPE else .08))
    # the balance's cock, on a pillar at the rim
    now = "BalanceCock"
    foot = polar(11.35, toward(CENTRE, BALANCE) + 13); f = both(soft(.9, disc(BALANCE, .95), bar(BALANCE, foot, .75, 1.15)), rimmed)
    add("Steel_Brushed", bridge(f, e, 5.98, 6.55, [(BALANCE, .48)])); add("Ruby", jewel(BALANCE, 6.55, pin=.085))
    add("Steel_Brushed", cut(both(disc(foot, 1.0), rimmed), e, 5.47, 6.02), cut(both(disc(foot, 1.0), rimmed, lambda p: RIM_R + .03 - np.hypot(p[..., 0], p[..., 1])), e, 5.42, 5.51, (), .06, edge(), edge()))
    # the stud that holds the hairspring's outer end, the regulator with its two pins round the last coil, and the shock setting
    s, i, z = (tuple(np.array(BALANCE) + polar(r, a)) for r, a in ((ky.Hair.R1 + .11, HAIR_END + 1.5), (2.13, HAIR_END - 38), (2.95, HAIR_END - 42))); ring_ = lambda r0, r1: both(disc(BALANCE, r1), lambda p: r0 - np.hypot(p[..., 0] - BALANCE[0], p[..., 1] - BALANCE[1]))
    add("Steel_Polished", cut(soft(.12, ring_(.98, 1.20), both(bar(BALANCE, s, .16), lambda p: 1.0 - np.hypot(p[..., 0] - BALANCE[0], p[..., 1] - BALANCE[1]))), e, 6.50, 6.70, (), .04, bevel(.02)), rod(.11, 5.50, 6.62, s))
    add("Steel_Polished", cut(soft(.12, ring_(.68, .94), both(bar(BALANCE, z, .20, .07), lambda p: .8 - np.hypot(p[..., 0] - BALANCE[0], p[..., 1] - BALANCE[1]))), e, 6.67, 6.84, (), .04, bevel(.02)))
    for k in (-1, 1): add("Steel_Polished", rod(.025, 5.48, 6.76, tuple(np.array(BALANCE) + polar(2.13 + k * .078, HAIR_END - 41)), 8))
    add("Brass", ring(.50, .70, 6.50, 6.76, BALANCE)); add("Ruby", rod(.52, 6.525, 6.66, BALANCE, c=.03)); a = np.radians(np.linspace(35, 325, G["round"] * 2)); q = np.column_stack([.52 * np.cos(a), .52 * np.sin(a)])
    lyre = np.vstack([[(.12, .10)], q * [1, 1], [(.12, -.10)]]); add("Steel_Blued", put(cut(lambda p: np.minimum(ky.swept(lyre[::2], .045)(p), 9), (-.7, .7, -.7, .7), 6.735, 6.79, (), .03, None, None, .004), BALANCE, HAIR_END))
    # the lever's cock on two pillars, and the pins it rests against
    now = "LeverCock"
    ends = [along(esc.PIVOT + .55, 1.55), along(esc.PIVOT + .55, -1.55)]
    add("Steel_Brushed", cut(soft(.4, disc(LEVER, .45), bar(LEVER, ends[0], .30), bar(LEVER, ends[1], .30)), e, 4.40, 4.66, [(LEVER, .33)], .05), *[rod(.30, 2.55, 4.43, p) for p in ends]); add("Ruby", put(lathe([(.12, 4.42), (.35, 4.42), (.35, 4.62), (.27, 4.64), (.12, 4.56)], 0, G["round"]), LEVER))
    for s in (1, -1): out["MainPlate"]["Steel_Polished"].append(rod(.09, 2.55, 4.30, along(esc.PIVOT + 1.55, s * (1.55 * math.sin(math.radians(esc.SWING)) + .148 + .09 + .035))))
    # the winding's bridge, on three pillars, with the rotor's post
    now = "WindingBridge"
    legs = [polar(8.95, 153), polar(2.9, 280), (1.40, 8.85)]
    f = without(soft(.8, disc((0, 0), 1.25), bar((0, 0), REVERSER_1, .62), bar(REVERSER_1, REDUCTION, .55), bar(REDUCTION, REVERSER_2, .55), bar(REVERSER_2, legs[2], .55), bar((0, 0), legs[1], .55), bar(REVERSER_1, legs[0], .58)), disc((40, 40), 1))
    add("Steel_Brushed", cut(f, e, 7.24, 7.50, [(REVERSER_1, .10 + GAP), (REVERSER_2, .10 + GAP), (REDUCTION, .33)], .06, edge(0, .05))); add("Ruby", put(lathe([(.15, 7.28), (.35, 7.28), (.35, 7.46), (.15, 7.46)], 0, G["round"]), REDUCTION))
    add("Steel_Brushed", *[rod(.38, TOP - .05, 7.28, p) for p in legs]); add("Steel_Blued", *[screw(p, 7.50, .36, 30 + 50 * i, .10) for i, p in enumerate(legs)])
    add("Steel_Polished", rod(.60, 7.46, 8.40), ring(.58, .955, 7.96, 8.34)); add("Steel_Blued", screw((0, 0), 8.42, .80, 12, .20, .06))
    add("Steel_Polished", *[ball(.075, polar(1.0, k * 360 / 9), 8.15) for k in range(9)])
    # screws
    for a, r, t in ((30, 10.9, 10), (78, 10.9, 70), (292, 10.8, 40), (150, 10.8, -35)):
        now = "BarrelBridge" if a < 90 else "TrainBridge"; add("Steel_Blued", screw(polar(r, a), TOP, .55, t))
    now = "BalanceCock"; add("Steel_Blued", screw(foot, 6.55, .48, 60))
    return out


def ball(r, at, y): n = 6; a = np.linspace(-math.pi / 2, math.pi / 2, n); return put(surface(*w.around(np.column_stack([r * np.cos(a), y + r * np.sin(a)]), np.column_stack([np.cos(a), np.sin(a)]), 10)), at)


# ---------------------------------------------------------------- the outside: build_watch.py's, with a clear back and a way in for the stem
def outside():
    hands, bezel, date, dial, crystal, case, *rest = [t for t in w.watch(w.Q)[1]]
    back = lathe([(12.52, w.BACK[0] + .14), (12.60, w.BACK[0]), (w.BACK_R - 2.6, w.BACK[0]), (w.BACK_R - 2.6, w.BACK[0] + .2), (w.BACK_R - .5, w.BACK[0] + .2), (w.BACK_R, w.BACK[0] + .7), (w.BACK_R, w.BACK[1]), (12.52, w.BACK[1])],
                 [0, 0, .1, .05, .1, .1, 0, 0], max(120, w.Q["circle"] // 2))
    glass = lathe([(0, -10.22), (12.45, -10.22), (12.55, -10.12), (12.55, -9.30), (0, -9.30)], 0, max(120, w.Q["circle"] // 2), closed=False)
    meshes = []
    for name, mat, m in case[1]:
        if name == "Case_Middle_Mesh": m = drill(m)
        if name == "Case_Back_Mesh": m = back
        meshes.append((name, mat, m))
    meshes.append(("Case_BackGlass_Mesh", "Sapphire", glass)); return [hands, bezel, date, dial, crystal, ("Case", meshes), *rest]


HOLE_R = 0.75


def drill(m):
    """Opens the case for the stem: a hole in its outer and its inner wall, and the tunnel between."""
    P, N, F = m; h0 = w.CROWN_H; n = 32; t = np.arange(n) * 2 * math.pi / n; keep = np.ones(len(F), bool); rings = []; new = []
    for R, s in ((w.CASE_R, 1), (BORE, -1)):
        T = P[F]; flat = (np.abs(N[F] @ [0, 0, 1.]).max(1) < 1e-3) & (np.abs(np.hypot(T[..., 0], T[..., 1]) - R) < 2e-3).all(1) & (T[..., 0] > 0).all(1)
        A = np.arctan2(T[..., 1], T[..., 0]) * R; hit = flat & (A.max(1) > -HOLE_R * 1.15) & (A.min(1) < HOLE_R * 1.15); keep &= ~hit
        edges = {}
        for f in F[hit]:
            for i in range(3): edges[tuple(np.round(P[f[i]], 6)), tuple(np.round(P[f[(i + 1) % 3]], 6))] = 1
        nxt = {a: b for a, b in edges if (b, a) not in edges}; a = first = next(iter(nxt)); loop = []
        while True:
            loop.append(a); a = nxt.pop(a)
            if a == first: break
        L = np.array(loop); f2 = np.column_stack([np.arctan2(L[:, 1], L[:, 0]) * R * s, L[:, 2]])          # unrolled, seen from the side that shows
        c = np.column_stack([np.sin(t) * HOLE_R, h0 + np.cos(t) * HOLE_R]); V, E = w.ears([f2, c]) if s else None
        three = lambda q: np.column_stack([R * np.cos(q[:, 0] * s / R), R * np.sin(q[:, 0] * s / R), q[:, 1]])
        Q3 = np.vstack([L, three(c)]); nn = np.column_stack([Q3[:, 0], Q3[:, 1], 0 * Q3[:, 0]]) / R * s; new.append(finish(Q3, nn, E)); rings.append(three(c * [s, 1]))
    out, inn = rings; nn = np.column_stack([0 * t, -np.sin(t), -np.cos(t)])
    return join(finish(P, N, F[keep]), *new, surface(np.stack([out, inn]), np.stack([nn, nn])))


# ---------------------------------------------------------------- all together
def motion(P, axes, extra):
    """What movement.json says. Every ratio is a product of tooth counts, relative to the escape wheel."""
    F = Fraction; seconds = F(ESCAPE_P, SECONDS_T); third = seconds * F(SECONDS_P, THIRD_T); centre = third * F(THIRD_P, CENTRE_T); barrel = centre * F(CENTRE_P, BARREL_T)
    minute = centre * F(CANNON, MINUTE_T); hour = minute * F(MINUTE_P, HOUR_T); gmt = minute * F(GMT_P, GMT_T); date = minute * F(GMT_P, DATE_T)
    train = dict(EscapeWheel=-F(1), SecondsWheel=seconds, SecondHand=seconds, ThirdWheel=-third, CentreWheel=centre, MinuteHand=centre, Barrel=-barrel,
                 MinuteWheel=-minute, HourWheel=hour, HourHand=hour, GmtWheel=gmt, GmtHand=gmt, DateDriver=date)
    turns = {k: str(v) for k, v in train.items()}; per_hour = F(HERTZ * 3600, esc.TEETH)
    checks = dict(SecondHand=seconds * per_hour == 60, MinuteHand=centre * per_hour == 1, HourHand=hour * per_hour * 12 == 1, GmtHand=gmt * per_hour * 24 == 1, DateDriver=date * per_hour * 24 == 1)
    if not all(checks.values()): raise SystemExit(f"wrong ratios: {checks}")
    a1 = F(ROTOR_T, REVERSER_T); ratchet = F(REDUCTION_P, RATCHET_T); red = F(1) / ratchet; pin = red * F(REDUCTION_T, REVERSER_P); to_pinion = F(RATCHET_T, WINDING_T); f = ky.FOUND; corr = F(ky.LOW_T, ky.SIDE_T); set_ = -F(ky.CASTLE_T, ky.SETTING_T)
    if pin / a1 != ROTOR_RATIO: raise SystemExit("wrong winding ratio")
    law = lambda g: [[round(float(p), 4), round(g(p), 4)] for p in np.linspace(0, 2, 81)]; hair, main = ky.Hair(), ky.Main(); u = np.linspace(0, 1, 121); r4 = lambda x: [round(float(v), 4) for v in x]
    minute_cw = lambda turn: -turn                                                                         # a wheel's place in the file, clockwise
    k2 = ky.K[2]; d = toward(MINUTE, k2); fit = -mate(P["minute"], MINUTE_T, ky.SIDE_T, d) + P["corrector"]      # how far the corrector wheel turns from the file to sit in the minute wheel's gaps
    way = lambda p: (lambda q: math.degrees(math.atan2(q[1] - MINUTE[1], q[0] - MINUTE[0])))(ky.cw(ky.K[0], ky.rocker(p), ky.S)); follow = (1 + MINUTE_T / ky.SIDE_T) * -(way(1.7) - way(2)) / (ky.rocker(1.7) - ky.rocker(2))      # it rolls a little on the minute wheel as it swings in
    return dict(about="Angles in degrees, clockwise as seen from the front (from -Y) unless said otherwise. t: seconds that the watch has run since midnight. Axes: x, z in mm; every axis runs along y. movement_pose.py is a worked example of all of it.",
                axes={k: [round(float(v[0]), 6), round(float(v[1]), 6)] for k, v in axes.items()},
                balance=dict(hertz=HERTZ, swing=SWING, note="Its own angle b = swing*cos(2 pi hertz t), 0 with the pin at the lever. The group turns by swing - b", lift=esc.LIFT, pin=esc.PIN_R, arm=esc.ARM),
                lever=dict(rest=esc.SWING, note="q = atan2(pin sin b, arm - pin cos b) while |b| < lift, else rest*sign(b). Lever turns rest - q, anticlockwise"),
                escape=dict(teeth=esc.TEETH, there=[[round(a, 4), round(float(b), 4)] for a, b in extra["beat"][0]], back=[[round(a, 4), round(float(b), 4)] for a, b in extra["beat"][1]],
                            note="How far the wheel has turned, anticlockwise, for each q: there while q falls, back while it rises. One whole swing is 360/teeth"),
                turns_per_escape_turn={k: str(train[k]) for k in ("EscapeWheel", "SecondsWheel", "SecondHand", "ThirdWheel", "CentreWheel", "Barrel")},
                turns_per_minute_hand_turn={k: str(train[k] / centre) for k in ("MinuteHand", "MinuteWheel", "HourWheel", "HourHand", "GmtWheel", "GmtHand", "DateDriver")} | {"CannonPinion": "1"},
                date=dict(pitch=360 / DATE_DAYS, push=[[round(float(a), 3), round(float(b), 3)] for a, b in extra["date"]["push"]], jumper=[[round(a, 4), round(b, 3)] for a, b in extra["date"]["jumper"]],
                          note="push: DateDriver's degrees from midnight, and the ring's from its last rest. jumper: the ring's degrees from rest, and the jumper's, anticlockwise"),
                winding=dict(turns_per_rotor_turn=dict(Reverser1=str(-a1), Reverser2=str(a1)),
                             turns_per_ratchet_turn=dict(RatchetWheel="-1", ReductionWheel=str(red), Reverser1Pinion=str(-pin), Reverser2Pinion=str(-pin), CrownWheel=str(F(RATCHET_T, CROWN_T))), pinion_per_ratchet_turn=str(to_pinion),
                             rotor_turns_per_ratchet_turn=str(ROTOR_RATIO), click=f["click"]["table"], click_spring_per_click=round(f["click_spring"], 5), pawl=f["pawl"]["table"],
                             note="wound: the ratchet wheel's turn, anticlockwise. click: over one tooth of it. pawl: over one tooth that a reverser's wheel slips by, clockwise from its pinion. Both turn about their own axis; a pawl then goes round with its pinion"),
                setting=dict(step=ky.STEP, stem=[ky.STEM_Y, 0.0], laws={k: law(g) for k, g in ky.LAWS.items() if k != "Yoke"}, slide=law(ky.slide), hop=f["hop"], yoke_arm=[round(ky.YOKE_X - ky.YOKE_P[0], 4), round(-ky.YOKE_P[1], 4)],
                             setting_per_crown_turn=str(set_), corrector_per_setting_turn=str(corr), corrector_teeth=ky.SIDE_T, minute_hand_per_crown_turn=str(set_ * -corr * F(ky.SIDE_T, MINUTE_T) * F(MINUTE_T, CANNON) * -1 * -1), fit=round(float(fit), 5), roll_in=round(follow, 5),
                             star=dict(start=f["date"]["start"], free=next(a for a, r in f["date"]["table"] if r > 0) / 2, table=[[round(a, 3), round(r, 3)] for a, r in f["date"]["table"]]),
                             note="laws and slide: over the crown's position, 0 in, 1 date, 2 time. slide: the sliding pinion's way, mm. hop: what it gives way when the winding pinion runs ahead of the stem, over one tooth. star: the corrector wheel's degrees from start, over a quarter turn, and the date ring's"),
                springs=dict(Hairspring=dict(turns=hair.TURNS + SWING / 360, turns_per_unit=-1 / 360, way=1, outer_angle=round(HAIR_END, 5), outer_turns_with=0, states=[dict(at=a, r=r4(hair.r(u, hair.TURNS + (SWING - a) / 360))) for a in range(0, 2 * SWING + 1, 54)]),
                             Mainspring=dict(turns=main.file, turns_per_unit=1, way=-1, outer_angle=round(-360 * main.file, 5), outer_turns_with=1, empty=main.empty - main.file, full=main.full - main.file, states=[dict(at=round(float(a), 5), r=r4(main.r(u, main.file + a))) for a in np.linspace(main.empty - main.file, main.full - main.file, 15)]),
                             note="r: the distance from the axis at 121 even shares of the angle, inner end to outer. Each keeps its length in every state. movement_pose.py has the bending in full. The mainspring then turns with the barrel"),
                estimates=ky.estimates(sys.modules[__name__]),
                drawn_only=["the rotor's swing", "the balance's swing: a plain cosine, always as wide"])


def tree():
    STILL_EXTRA.clear(); STILL_EXTRA.update(MainPlate=[], BarrelBridge=[]); P, _, extra = parts(); axes = {k: v[0] for k, v in P.items()}
    P.update({k: ((0, 0), v) for k, v in fixed().items()}); ring_ = P.pop("DateWheelTeeth"); [axes.pop(k) for k in ("DateWheelTeeth", "WindingPinion", "Stem", "SlidingPinion")]
    for k in ("HourHand", "MinuteHand", "SecondHand", "GmtHand", "DateWheel", "Rotor"): axes[k] = (0, 0)
    f = lambda m: flip(m, 2); mats = lambda name, g: (name, [(f"{name}_{mat}_Mesh", mat, f(join(*ms))) for mat, ms in g.items()])
    shell = outside(); shell[2] = ("Date", [("DateWheel", shell[2][1][0][1] + [("DateWheel_Teeth_Mesh", "Steel_Polished", f(join(*ring_[1]["Steel_Polished"])))])])
    return ("Watch", shell + [("Movement", [mats(k, v[1]) for k, v in P.items()])]), motion(PHASE, axes, extra)


def recolour(node):
    return (node[0], [recolour(k) for k in node[1]]) if len(node) == 2 else (node[0], KNOWN.get(node[1], node[1]), node[2])


if __name__ == "__main__":
    folder = sys.argv[sys.argv.index("--out") + 1] if "--out" in sys.argv else "."; os.makedirs(folder, exist_ok=True); plain = "--app-materials" in sys.argv
    w.MATERIALS[:] = w.MATERIALS if plain else MATERIALS; only = sys.argv[sys.argv.index("--only") + 1] if "--only" in sys.argv else None
    for name, (outer, inner) in LEVEL.items():
        if only and name != only: continue
        w.Q = outer; w._glyphs.clear(); G = inner; T, info = tree()
        if plain: T = recolour(T)
        path = os.path.join(folder, name + ".usda"); count = w.write(path, T)
        with zipfile.ZipFile(os.path.join(folder, name + ".zip"), "w", zipfile.ZIP_DEFLATED) as z: z.write(path, name + ".usda")
        inside = sum(v for k, v in count.items() if any(k.startswith(g + "_") for g in [x[0] for x in T[1][-1][1]]))
        print(f"{name}.usda: {sum(count.values()):,} triangles, {inside:,} of them in the movement"); [print(f"    {k:36}{v:>9,}") for k, v in count.items() if "-v" in sys.argv]
        if name == "watch-movement" or only: json.dump(info, open(os.path.join(folder, "movement.json"), "w"), indent=1)
