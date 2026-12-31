#!/usr/bin/env python3
"""Builds the sample GMT watch: an original design, every surface computed here.

    python3 build_watch.py            writes watch.usda, watch-detail.usda and a .zip of each
    python3 build_watch.py --out DIR  writes them there

Needs Python 3.9+ and numpy. No fonts, textures or outside models: the numerals and letters are drawn below from
straight and round strokes. Names, places and materials follow docs/MODEL.md.

Under the MIT License, as the watch it makes; see LICENSE.
"""
import math
import os
import sys
import zipfile
import numpy as np

# ---------------------------------------------------------------- measurements, all in millimetres
# Everything is drawn in (x, z, h): x to 3 o'clock, z to 12 o'clock, h towards the viewer. In the file, y = -h.

# Heights, from the back to the front
DATE_WHEEL = (-0.70, -0.54)
DATE_INK = (-0.56, -0.485)
DIAL = (-0.45, -0.25)              # the dial's face is 0.25 behind y = 0
PRINT = (-0.27, -0.20)              # what stands on the dial starts a little inside it, so that no air shows between
MARKER = (-0.27, 0.20)
MARKER_LUME = (-0.26, 0.15)
WINDOW_FRAME = (-0.27, -0.04)
HOUR = (0.32, 0.50)
GMT = (0.56, 0.72)
MINUTE = (0.78, 0.94)
SECOND = (1.00, 1.12)
LUME_INSET = 0.02                  # the lume lies this far inside the hand's faces
SEAT = 0.04                        # and reaches this far into the metal around it, as everything does that is fixed to something
POST_TOP = 1.20
GLASS = (1.32, 1.95)
LENS = (1.98, 2.42)
LENS_DOME = 0.26

# Dial
DIAL_R = 14.2
DIAL_BORE = 0.85
REHAUT_R = (13.75, 14.35, 14.80)   # at the dial, at the top, outside
REHAUT_TOP = 1.24
TICK_R = (12.75, 13.5)
TICK_W = (0.10, 0.26)              # minutes, five minutes
MARKER_R = (9.4, 12.2)
MARKER_LONG_R = (8.2, 12.2)
MARKER_RIM = 0.17
WINDOW_X, WINDOW_W, WINDOW_H = 10.0, 2.70, 1.85
WHEEL_R = (7.9, 12.15)
DATE_H = 1.36                      # height of the date's digits
GMT_TEXT = (4.75, 1.45)            # height on the dial, size of the letters
AUTO_TEXT = (-5.6, 0.78)

# Glass and lens
GLASS_R = 14.86
GASKET_R = (14.84, 15.32)
LENS_W, LENS_H, LENS_CORNER = 6.2, 5.1, 0.95

# Bezel
BEZEL_BOTTOM = -2.30
BEZEL_R = 20.35
BEZEL_BORE = 15.35
LIP_IN = (15.85, 1.56)             # outer radius and height of the inner lip
LIP_OUT = (19.10, 1.10)            # inner radius and height of the outer lip
INSERT_R = (15.82, 19.13)
INSERT_TOP = (1.51, 1.01)          # at the inner and at the outer edge
INSERT_BOTTOM = 0.29
SCALLOPS, SCALLOP_DEPTH, SCALLOP_R = 48, 0.42, 1.15
NUMERAL_R, NUMERAL_H = 17.50, 1.80

# Case
CASE_R = 20.5
CASE_TOP, CASE_BOTTOM = -2.36, -9.0
LUG_Z, LUG_X = 24.3, 13.6
LUG_GAP = 10.05                    # half the width between the lugs
LUG_DROP, LUG_SAG = 3.8, 1.2       # how far the top and the bottom curve down at the lug's end
CASE_CHAMFER = 0.42
CASE_CORNER = 0.45                 # where the lugs meet the round case
BACK_R, BACK = 17.6, (-10.35, -8.95)
BAR_Z, BAR_H, BAR_R = 22.4, -7.65, 0.70

# Crown
CROWN_H = -5.95
CROWN_X = (20.72, 23.70)
CROWN_R, CROWN_TUBE = 2.95, 1.75
FLUTES, FLUTE_DEPTH, FLUTE_R = 30, 0.24, 0.30

# Bracelet: its middle line as (z, y), then mirrored for the lower half
LOOP = [(25.10, 7.90), (28.3, 13.0), (29.6, 21.0), (28.6, 31.0), (24.6, 41.5), (17.0, 50.3), (8.5, 55.0), (0, 56.5)]
LOOP_START = 38.0                  # degrees that it starts downward
LINK_PITCH = 6.2                   # about; made to fit
LINK_T = 2.5
LINK_EDGE = 0.10                   # the round edges of the links and the clasp
LINK_GAP, COLUMN_GAP = 0.12, 0.09
WIDTH = (19.9, 16.2)               # at the lugs, at the clasp
CENTRE = 0.40                      # the middle link's share of the width
CLASP_HALF = 15.5
CLASP_N = (-0.10, 1.45)            # inside and outside faces, from the middle line

MATERIALS = ["Steel_Polished", "Steel_Brushed", "Platinum", "Ceramic_Black", "Dial_Black", "Rehaut_Steel", "Print_White",
             "Lume", "Lacquer_Green", "DateWheel_White", "DateWheel_Ink", "Sapphire"]

# ---------------------------------------------------------------- the two levels of detail
STANDARD = dict(circle=480, small=40, arc=3, edge=3, tooth=20, flute=14, crowntop=4, strip=1.5, lens=(8, 10), glyph=0.002)
DETAIL = dict(circle=576, small=72, arc=4, edge=4, tooth=24, flute=20, crowntop=6, strip=0.9, lens=(12, 16), glyph=0.001)
Q = STANDARD

# ---------------------------------------------------------------- meshes: points, a normal each, triangles
unit = lambda v: v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-30)


def finish(P, N, F):
    """Drops empty triangles and unused points, and turns each triangle anticlockwise as seen from outside."""
    P, N, F = np.asarray(P, float), unit(np.asarray(N, float)), np.asarray(F, int).reshape(-1, 3)
    c = np.cross(P[F[:, 1]] - P[F[:, 0]], P[F[:, 2]] - P[F[:, 0]])
    longest = np.max([np.linalg.norm(P[F[:, i]] - P[F[:, i - 1]], axis=1) for i in range(3)], axis=0)
    keep = np.linalg.norm(c, axis=1) > 1e-7 * np.maximum(longest, 1e-9)
    F, c = F[keep], c[keep]
    back = (c * N[F].sum(1)).sum(1) < 0
    F[back] = F[back][:, ::-1]
    used, F = np.unique(F, return_inverse=True)
    return P[used], N[used], F.reshape(-1, 3)


def join(*ms):
    P, N, F, k = [], [], [], 0
    for p, n, f in ms:
        P.append(p); N.append(n); F.append(f + k); k += len(p)
    return np.vstack(P), np.vstack(N), np.vstack(F)


def deform(m, fn, e=1e-3):
    """Moves the points by a smooth function, and the normals exactly with them, by its derivative."""
    P, N, F = m
    J = [(fn(P + d) - fn(P - d)) / (2 * e) for d in np.eye(3) * e]
    c = [np.cross(J[1], J[2]), np.cross(J[2], J[0]), np.cross(J[0], J[1])]
    s = np.sign((J[0] * c[0]).sum(1))[:, None]
    return finish(fn(P), s * (N[:, :1] * c[0] + N[:, 1:2] * c[1] + N[:, 2:] * c[2]), F)


def turned(m, clockwise, move=(0, 0)):
    """Moves a mesh in the dial's plane, then turns it about the middle, clockwise as seen from the front."""
    a = -math.radians(clockwise); c, s = math.cos(a), math.sin(a)
    R = np.array([[c, s, 0], [-s, c, 0], [0, 0, 1]])
    return (m[0] + [move[0], move[1], 0]) @ R, m[1] @ R, m[2]


def surface(P, N, around=True, closed=False):
    """A grid of points (rows, columns, 3) as triangles."""
    r, c = P.shape[:2]
    i, j = np.meshgrid(np.arange(r if closed else r - 1), np.arange(c if around else c - 1), indexing="ij")
    a, b = i * c + j, i * c + (j + 1) % c
    d, e = (i + 1) % r * c + j, (i + 1) % r * c + (j + 1) % c
    return finish(P.reshape(-1, 3), N.reshape(-1, 3), np.stack([a, b, e, a, e, d], -1).reshape(-1, 3))


# ---------------------------------------------------------------- outlines: points and outward normals, anticlockwise

def rounded(pts, radii, seg=None, closed=True, least=2):
    """A polygon with round corners. A radius of 0 leaves a hard corner, with a point for each side of it."""
    seg = seg or Q["arc"]
    pts = np.asarray(pts, float); n = len(pts)
    radii = np.broadcast_to(radii, n)
    A, M = [], []
    right = lambda d: np.array([d[1], -d[0]])
    for i, v in enumerate(pts):
        if not closed and i in (0, n - 1):
            d = unit(pts[1] - v if i == 0 else v - pts[-2]); A.append(v); M.append(right(d)); continue
        a, b = v - pts[i - 1], pts[(i + 1) % n] - v
        la, lb = np.linalg.norm(a), np.linalg.norm(b); a, b = a / la, b / lb
        phi = math.atan2(a[0] * b[1] - a[1] * b[0], a @ b)
        if abs(phi) < 1e-9: A.append(v); M.append(right(a)); continue
        r = min(radii[i], 0.499 * min(la, lb) / math.tan(abs(phi) / 2))
        if r <= 0: A += [v, v]; M += [right(a), right(b)]; continue
        s = math.copysign(1, phi)
        c = v - a * r * math.tan(abs(phi) / 2) - s * r * right(a)
        k = max(least, math.ceil(seg * abs(phi) / (math.pi / 2))) if seg > 1 else 1
        for t in np.linspace(0, phi, k + 1):
            m = right(a); m = np.array([m[0] * math.cos(t) - m[1] * math.sin(t), m[0] * math.sin(t) + m[1] * math.cos(t)])
            A.append(c + s * r * m); M.append(m)
    return np.array(A), np.array(M)


def rect(x0, x1, z0, z1, r=0, seg=None): return rounded([(x0, z0), (x1, z0), (x1, z1), (x0, z1)], r, seg)
def circle(r, n, at=(0, 0)):
    t = np.arange(n) * 2 * math.pi / n; m = np.stack([np.cos(t), np.sin(t)], 1); return m * r + at, m
def hole(loop): return loop[0][::-1], -loop[1][::-1]
def mirrored(right): return list(right) + [(-x, z) for x, z in right[::-1] if x > 1e-9]


def split(loop, levels):
    """Adds a point wherever an outline crosses one of the heights."""
    A, M = loop; a, m = [], []; levels = np.round(np.asarray(list(levels), float), 5).tolist()
    for i in range(len(A)):
        p, q, u, v = A[i], A[(i + 1) % len(A)], M[i], M[(i + 1) % len(A)]
        a.append(p); m.append(u)
        lo, hi = sorted((p[1], q[1]))
        for z in sorted((z for z in levels if lo + 2e-5 < z < hi - 2e-5), reverse=bool(q[1] < p[1])):
            t = (z - p[1]) / (q[1] - p[1]); a.append(p + (q - p) * t); m.append(unit(u + (v - u) * t))
    return np.array(a), np.array(m)


def strips(loops):
    """Fills outlines with even bands, for faces that will be curved. The outlines must be split at all their heights."""
    V = np.vstack(loops); z = np.round(V[:, 1], 5); lv, at = np.unique(z, return_inverse=True)
    rows = [[] for _ in range(len(lv) - 1)]; k = 0
    for l in loops:
        for i in range(len(l)):
            a, b = k + i, k + (i + 1) % len(l)
            if at[a] != at[b]:
                a, b = (a, b) if at[a] < at[b] else (b, a)
                rows[at[a]].append((a, b))
        k += len(l)
    on = [[] for _ in lv]
    for i, l in enumerate(at): on[l].append(i)
    F = []
    for l, es in enumerate(rows):
        es.sort(key=lambda e: V[e[0], 0] + V[e[1], 0])
        for (a, b), (c, d) in zip(es[::2], es[1::2]):
            def chain(p, q, level):
                mid = sorted((i for i in on[level] if V[p, 0] + 1e-7 < V[i, 0] < V[q, 0] - 1e-7), key=lambda i: V[i, 0])
                return [p] + mid + [q]
            lo, hi = chain(a, c, l), chain(b, d, l + 1); i = j = 0
            while i < len(lo) - 1 or j < len(hi) - 1:
                if j == len(hi) - 1 or (i < len(lo) - 1 and V[lo[i + 1], 0] - V[lo[0], 0] <= V[hi[j + 1], 0] - V[hi[0], 0]):
                    F.append((lo[i], lo[i + 1], hi[j])); i += 1
                else: F.append((lo[i], hi[j + 1], hi[j])); j += 1
    return V, F


def ears(loops):
    """Fills flat outlines, holes included, using only their own points."""
    V = np.vstack(loops); start = np.cumsum([0] + [len(l) for l in loops])
    ids = [list(range(start[i], start[i + 1])) for i in range(len(loops))]
    cr = lambda a, b, c: (b[..., 0] - a[..., 0]) * (c[..., 1] - a[..., 1]) - (b[..., 1] - a[..., 1]) * (c[..., 0] - a[..., 0])
    ring = ids[0]
    todo = sorted(ids[1:], key=lambda h: -V[h][:, 0].max())
    while todo:
        h = todo.pop(0); every = [ring, h] + todo
        E = np.array([(r[i], r[(i + 1) % len(r)]) for r in every for i in range(len(r))])
        A, B = V[E[:, 0]], V[E[:, 1]]
        d = np.linalg.norm(V[ring][:, None] - V[h][None], axis=2)
        for f in np.argsort(d, axis=None):
            i, j = divmod(int(f), len(h)); p, q = V[ring[i]], V[h[j]]
            o = ~((E == ring[i]).any(1) | (E == h[j]).any(1))
            o &= (cr(p, q, A) * cr(p, q, B) <= 0) & (cr(A, B, p) * cr(A, B, q) <= 0)
            # the bridge has to leave through the inside of the outline's corner
            u, w = V[ring[i - 1]], V[ring[(i + 1) % len(ring)]]
            inside = (cr(p, w, q) > 0 and cr(u, p, q) > 0) if cr(u, p, w) > 0 else not (cr(p, w, q) <= 0 and cr(u, p, q) <= 0)
            if not o.any() and inside: break
        ring = ring[:i + 1] + h[j:] + h[:j + 1] + ring[i:]
    F = []
    while len(ring) > 3:
        r = np.array(ring); p, q, s = V[np.roll(r, 1)], V[r], V[np.roll(r, -1)]
        area = cr(p, q, s); size = np.linalg.norm(p - s, axis=1)
        size = np.where(area > 1e-12, size, 1e9)
        for k in np.argsort(size):
            if size[k] >= 1e9: break
            a, b, c = p[k], q[k], s[k]
            t = (cr(a, b, q) >= -1e-12) & (cr(b, c, q) >= -1e-12) & (cr(c, a, q) >= -1e-12)
            t &= ~((np.abs(q - a).sum(1) < 1e-9) | (np.abs(q - b).sum(1) < 1e-9) | (np.abs(q - c).sum(1) < 1e-9))
            if not t.any(): break
        else: k = 0
        if size[k] >= 1e9: k = int(np.argmin(np.abs(area)))        # only a straight run is left
        F.append((ring[k - 1], ring[k], ring[(k + 1) % len(ring)])); ring.pop(int(k))
    return V, F + [tuple(ring)]


# ---------------------------------------------------------------- solids

def edge(r=0.0, chamfer=0.0, seg=None):
    """The way an edge falls from a flat face to a side: rows of inset, drop, and the normal's two shares."""
    if not r and not chamfer: return [(0, 0, 0, 1), (0, 0, 1, 0)]
    if not chamfer:
        return [(r * (1 - math.sin(t)), r * (1 - math.cos(t)), math.sin(t), math.cos(t))
                for t in np.linspace(0, math.pi / 2, (seg or Q["edge"]) + 1)]
    c = chamfer; A, M = rounded([(c + 1, 0), (c, 0), (0, c), (0, c + 1)], r, max(3, seg or Q["edge"]), closed=False)
    return [(a[0], a[1], -m[0] * s, -m[1] * s) for a, m in list(zip(A, M))[1:-1] for s in [1 if -m[1] + -m[0] > 0 else -1]]


def crosscut(V, F, xs):
    """Cuts flat triangles along lines of constant x, so that they can be domed."""
    V, F, new = [tuple(v) for v in V], list(F), {}
    def cut(a, b, x):
        key = (min(a, b), max(a, b), round(x, 6))
        if key not in new:
            p, q = V[key[0]], V[key[1]]; t = (x - p[0]) / (q[0] - p[0]); V.append((x, p[1] + (q[1] - p[1]) * t)); new[key] = len(V) - 1
        return new[key]
    for x in np.round(xs, 5):
        out = []
        for f in F:
            s = [np.sign(round(V[i][0] - x, 5)) for i in f]
            if min(s) >= 0 or max(s) <= 0: out.append(f); continue
            poly = []
            for i in range(3):
                poly.append((f[i], s[i])); j = (i + 1) % 3
                if s[i] * s[j] < 0: poly.append((cut(f[i], f[j], x), 0))
            for g in ([i for i, v in poly if v >= 0], [i for i, v in poly if v <= 0]): out += [(g[0], g[i], g[i + 1]) for i in range(1, len(g) - 1)]
        F = out
    return np.array(V), F


def banded(xs=()):
    """A way to fill outlines with bands at all their heights, and with cuts at the given x."""
    def fill(loops):
        lv = np.unique(np.concatenate([np.round(l[:, 1], 5) for l in loops])).tolist()
        return crosscut(*strips([split((l, np.zeros_like(l)), lv)[0] for l in loops]), xs)
    return fill


def split_x(loop, xs):
    A, M = split((loop[0][:, ::-1], loop[1][:, ::-1]), xs); return A[:, ::-1], M[:, ::-1]


def heal(m):
    """Splits triangles where another's corner lies on their edge, so that no hairline gaps show. Also says from which."""
    P, N, F = m; P, N, src = list(P), list(N), np.arange(len(F))
    for _ in range(4):
        A = np.array(P); ids = np.unique(np.round(A, 6) + 0.0, axis=0, return_inverse=True)[1].ravel(); n = ids.max() + 1
        a, b = ids[F].ravel(), ids[np.roll(F, -1, 1)].ravel(); open_ = np.nonzero(~np.isin(a * n + b, b * n + a))[0]
        if not len(open_): break
        corners = np.unique(F.ravel()[open_]); C = A[corners]; done = {}
        for e in open_:
            t, k = divmod(int(e), 3)
            if t in done: continue
            i, j = F[t, k], F[t, (k + 1) % 3]; d = A[j] - A[i]; L = np.linalg.norm(d); u = (C - A[i]) @ d / L
            near = np.nonzero((u > 2e-5) & (u < L - 2e-5) & (np.linalg.norm(C - A[i] - u[:, None] * d / L, axis=1) < 2e-5))[0]
            if len(near):
                near = near[np.argsort(u[near])]; near = near[np.r_[True, np.diff(u[near]) > 2e-6]]; chain = [i]
                for q in near:
                    P.append(C[q]); w = u[q] / L; N.append(N[i] * (1 - w) + N[j] * w); chain.append(len(P) - 1)
                chain.append(j); o = F[t, (k + 2) % 3]; done[t] = [(x, y, o) for x, y in zip(chain, chain[1:])]
        if not done: break
        keep = np.array([t not in done for t in range(len(F))])
        F, src = np.vstack([F[keep]] + [np.array(v) for v in done.values()]), np.r_[src[keep], np.repeat([src[t] for t in done], [len(v) for v in done.values()])]
    return np.array(P), unit(np.array(N)), F, src


def snap(A):
    """Rounds an outline to 0.00001 mm, and gives points at all but the same height or side exactly the same one."""
    A = np.round(A, 5) + 0.0
    for k in (0, 1):
        v, at = np.unique(A[:, k], return_inverse=True); g = np.r_[0, np.cumsum(np.diff(v) > 4e-5)]
        A[:, k] = v[np.r_[0, np.nonzero(np.diff(g))[0] + 1]][g][at.ravel()]
    return A


def extrude(loops, h0, h1, top=None, bottom=None, fill=ears, parts=False):
    """A solid between two heights. Its first outline is the outside, the others are holes."""
    top, bottom = top or edge(), bottom or edge()
    rows = [(i, h1 - d, a, b) for i, d, a, b in top] + [(i, h0 + d, a, -b) for i, d, a, b in bottom[::-1]]
    side = []
    for A, M in loops:
        P = np.stack([np.column_stack([snap(A - M * i), np.full(len(A), h)]) for i, h, _, _ in rows])
        N = np.stack([np.column_stack([M * a, np.full(len(A), b)]) for _, _, a, b in rows])
        side.append(surface(P, N))
    caps = []
    for inset, h, s in ((top[0][0], h1, 1), (bottom[0][0], h0, -1)):
        flat = []
        for A, M in loops:
            a = snap(A - M * inset)
            flat.append(a[np.linalg.norm(a - np.roll(a, 1, 0), axis=1) > 1e-9])
        V, F = fill(flat)
        caps.append(finish(np.column_stack([V, np.full(len(V), h)]), np.tile([0, 0, float(s)], (len(V), 1)), F))
    if fill is ears: return join(*side, *caps)
    pieces = [join(*side), *caps]; P, N, F, src = heal(join(*pieces))
    if not parts: return P, N, F
    ends = np.cumsum([len(x[2]) for x in pieces]); which = np.searchsorted(ends, src, side="right")
    return [finish(P, N, F[which == i]) for i in range(3)]


def around(A, M, n, axis="h"):
    """Turns a profile of (radius, height) about the middle."""
    t = np.arange(n) * 2 * math.pi / n; c, s = np.cos(t), np.sin(t)
    P = np.stack([np.column_stack([a * c, a * s, np.full(n, h)]) for a, h in A])
    N = np.stack([np.column_stack([a * c, a * s, np.full(n, h)]) for a, h in M])
    return P, N


def lathe(pts, radii, n=None, closed=True, seg=None):
    A, M = rounded(pts, radii, seg, closed)
    return surface(*around(A, M, n or Q["circle"]), closed=closed)


def bridge(P, N, R, S):
    """Joins a ring of points to one with a multiple of as many."""
    n, k = len(P), len(R) // len(P); F = []
    for i in range(n):
        a, b = i, (i + 1) % n; o = lambda j: n + (i * k + j) % (n * k)
        F += [(a, o(j), o(j + 1)) for j in range(k // 2)] + [(a, o(k // 2), b)] + [(b, o(j), o(j + 1)) for j in range(k // 2, k)]
    return finish(np.vstack([P, R]), np.vstack([N, S]), F)


def scooped(R, teeth, depth, cutter, soft):
    """The radius of a round edge with hollows of a round cutter in it, their borders softened."""
    c = R - depth + cutter
    def radius(t):
        p = (t + math.pi / teeth) % (2 * math.pi / teeth) - math.pi / teeth
        q = cutter ** 2 - (c * math.sin(p)) ** 2
        cut = c * math.cos(p) - math.sqrt(q) if q > 0 else R + 9
        e = max(soft - abs(R - cut), 0) / soft
        return min(R, cut) - e * e * soft / 4
    return radius


def toothed(profile, radius, teeth, per):
    """Turns a profile that depends on the radius at each angle, with exact normals along and across the teeth."""
    span = 2 * math.pi / teeth; e = 1e-5; Ps, Ns = [], []
    for t in np.arange(per) * span / per:
        A, M = profile(radius(t)); B = profile(radius(t + e))[0]; C = profile(radius(t - e))[0]
        dr, dh = (B[:, 0] - C[:, 0]) / (2 * e), (B[:, 1] - C[:, 1]) / (2 * e)
        # tangents (radial, round, up): along the profile and along the angle
        along = np.column_stack([-M[:, 1], 0 * M[:, 0], M[:, 0]]); across = np.column_stack([dr, A[:, 0], dh])
        n = np.cross(along, across); s = np.sign(n[:, 0] * M[:, 0] + n[:, 2] * M[:, 1])[:, None]
        Ps.append(A); Ns.append(unit(n * np.where(s == 0, 1, s)))
    P, N = [], []
    for k in range(teeth):
        for i in range(per):
            t = (k + i / per) * span; c, s = math.cos(t), math.sin(t); A, n = Ps[i], Ns[i]
            P.append(np.column_stack([A[:, 0] * c, A[:, 0] * s, A[:, 1]]))
            N.append(np.column_stack([n[:, 0] * c - n[:, 1] * s, n[:, 0] * s + n[:, 1] * c, n[:, 2]]))
    return np.stack(P, 1), np.stack(N, 1)


# ---------------------------------------------------------------- the lettering: strokes, made into one outline each
STROKE = 0.080                     # half a stroke, for letters 1 high
_line = lambda *a: ("line",) + a
_arc = lambda *a: ("arc",) + a


def _edge(p, q, side, *within):
    """A straight stroke, one edge of which runs through p and q: its left one, going from p to q, if side is 1, or its right one if -1.
    It ends at the box around the letter, or at the heights in within."""
    p, q = np.array(p), np.array(q); u = unit(q - p); n = np.array([u[1], -u[0]]) * STROKE * side
    return ("line", *(p + n - u * 2), *(p + n + u * 2)) + within


def _tangent(p, c, r):
    """Where a line from p touches the circle about c, on its right, and the angle there in degrees."""
    d = np.array(c) - p; a = math.atan2(d[1], d[0]) - math.asin(r / math.hypot(*d)); return np.array(c) + r * np.array([math.sin(a), -math.cos(a)]), math.degrees(a) - 90


def _half(x, h):
    """Half the width at its end of a slanted stroke with an outer edge from 0 to half a width before x, over a height of h: two of them then meet as one."""
    e = STROKE
    for _ in range(20): e = STROKE * math.hypot(x - e, h) / h
    return e


def strokes(ch):
    """Every stroke is as wide as the others. Slanted ones end flush with the letter's box, and with the bars that they meet."""
    t = STROKE; w = {"M": .86, "A": .76, "O": .70, "U": .66, "G": .68, "C": .66, "T": .62, "I": 2 * t, "1": .40, "4": .64}.get(ch, .60)
    r = (w - 2 * t) / 2; c = w / 2; lo, hi = t + r, 1 - t - r; L, R = t, w - t
    top, foot = 1 - t, t; S = []
    if ch in "0O": S = [_arc(c, hi, r, 0, 180), _arc(c, lo, r, 180, 360), _line(L, lo, L, hi), _line(R, lo, R, hi)]
    elif ch == "1": S = [_line(R, 0, R, 1), _edge((0, .80), (R - t, 1), 1)]
    elif ch == "2":                                       # from the base's own corner, and into the bowl without a bend
        q, a = _tangent((0, 2 * t), (c, hi), r - t); S = [_arc(c, hi, r, a, 172), ("line", *(q - (q - (0, 2 * t)) * 1.5 + t * unit(q - (c, hi))), *(q + t * unit(q - (c, hi)))), _line(0, foot, w, foot)]
    elif ch == "3": S = [_arc(c, lo, r, 188, 450), _arc(c, .72, .20, -90, 172), _line(c - .10, .52, c, .52)]
    elif ch == "4": S = [_line(w - .20, 0, w - .20, 1), _edge((0, .27 + t), (w - .305, 1), 1, .27 - t, 1), _line(0, .27, w, .27)]
    elif ch == "5": S = [_line(L, top, w - .04, top), _line(L, .36 + r, L, 1), _arc(c, lo, r, 188, 360), _arc(c, .36, r, 0, 90), _line(R, lo, R, .36), _line(L, .36 + r, c, .36 + r)]
    elif ch == "6": S = [_arc(c, lo, r, 180, 360), _arc(c, .38, r, 0, 180), _line(R, lo, R, .38), _line(L, lo, L, hi), _arc(c, hi, r, 8, 180)]
    elif ch == "7": S = [_line(0, top, w, top), _edge((.27, 0), (w, 1 - 2 * t), -1)]
    elif ch == "8": S = [_arc(c, lo, r, 0, 360), _arc(c, .72, .20, 0, 360)]
    elif ch == "G": S = [_arc(c, hi, r, 8, 180), _arc(c, lo, r, 180, 360), _line(L, lo, L, hi), _line(R, lo, R, .46), _line(c, .46, w, .46)]
    elif ch == "C": S = [_arc(c, hi, r, 8, 180), _arc(c, lo, r, 180, 352), _line(L, lo, L, hi)]
    elif ch == "M": e = _half(c - .01, .72); S = [_line(L, 0, L, 1), _line(R, 0, R, 1), _edge((.01, 1), (c - e, .28), -1, .28, 1), _edge((c + e, .28), (w - .01, 1), -1, .28, 1)]
    elif ch == "T": S = [_line(0, top, w, top), _line(c, 0, c, top)]
    elif ch == "A": e = _half(c, 1); S = [_edge((0, 0), (c - e, 1), 1), _edge((c + e, 1), (w, 0), 1), _line(.16, .29, w - .16, .29)]
    elif ch == "U": S = [_arc(c, lo, r, 180, 360), _line(L, lo, L, 1), _line(R, lo, R, 1)]
    elif ch == "I": S = [_line(c, 0, c, 1)]
    return S, w


def distance(ch):
    S, w = strokes(ch)
    def f(p):
        d = np.full(p.shape[:-1], 9.0)
        for s in S:
            if s[0] == "line":
                a, b = np.array(s[1:3]), np.array(s[3:5]); l = np.linalg.norm(b - a); u = (b - a) / l; q = p - a
                e = np.maximum(np.abs(q[..., 0] * u[1] - q[..., 1] * u[0]) - STROKE, np.abs(q @ u - l / 2) - l / 2 - .004)          # a hair longer, so that no seam is left where it runs into a curve
                if len(s) > 5: e = np.maximum(e, np.maximum(s[5] - p[..., 1], p[..., 1] - s[6]))
            else:
                q = p - np.array(s[1:3]); e = np.abs(np.hypot(q[..., 0], q[..., 1]) - s[3]) - STROKE
                if s[5] - s[4] < 360:
                    a, b = math.radians(s[4]), math.radians(s[5])
                    g = -(math.cos(a) * q[..., 1] - math.sin(a) * q[..., 0]); h = math.cos(b) * q[..., 1] - math.sin(b) * q[..., 0]
                    e = np.maximum(e, np.maximum(g, h) if s[5] - s[4] <= 180 else np.minimum(g, h))
            d = np.minimum(d, e)
        return np.maximum(d, np.maximum(np.abs(p[..., 0] - w / 2) - w / 2, np.abs(p[..., 1] - .5) - .5))
    return f, w


_glyphs = {}


def glyph(ch):
    """The outlines of a character 1 high, and its width."""
    key = (ch, Q["glyph"])
    if key in _glyphs: return _glyphs[key]
    if ch == "9": L, w = glyph("6"); _glyphs[key] = [([w, 1.0] - A, -M) for A, M in L], w; return _glyphs[key]
    f, w = distance(ch); g = 0.0091
    xs, zs = np.arange(-.1237, w + .12, g), np.arange(-.0531, 1.06, g)
    D = f(np.stack(np.meshgrid(xs, zs, indexing="ij"), -1)); nxt = {}
    def cut(i, j, k, l):
        a, b = D[i, j], D[k, l]; t = a / (a - b); return (i + (k - i) * t, j + (l - j) * t)
    neg = D < 0; s = neg[:-1, :-1].astype(int) + neg[1:, :-1] + neg[1:, 1:] + neg[:-1, 1:]
    for i, j in zip(*np.nonzero((s > 0) & (s < 4))):
        c = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]; n = [neg[a] for a in c]
        out = [k for k in range(4) if n[k] and not n[(k + 1) % 4]]; into = [k for k in range(4) if not n[k] and n[(k + 1) % 4]]
        for k in out:                                     # each piece runs with the ink on its left
            m = next((k - d) % 4 for d in range(1, 5) if (k - d) % 4 in into)
            e = lambda q: ((min(c[q], c[(q + 1) % 4])), (max(c[q], c[(q + 1) % 4])))
            nxt[e(k)] = e(m)
    loops = []; G_ = lambda p, h=1e-6: np.stack([(f(p + d) - f(p - d)) / (2 * h) for d in np.eye(2) * h], -1)
    while nxt:
        a = first = next(iter(nxt)); l = []
        while True:
            l.append(cut(*a[0], *a[1])); a = nxt.pop(a)
            if a == first: break
        p = np.array(l) * g + [xs[0], zs[0]]
        for _ in range(3):                                # onto the exact outline
            G = G_(p); p = p - f(p)[:, None] * G / np.maximum((G * G).sum(1), .3)[:, None]
        # the grid cuts every corner off a little: where the outline turns between two points, the corner is where their edges meet
        n = unit(G_(p)); q, sharp = [], []
        for i in range(len(p)):
            q.append(p[i]); a, b = n[i], n[(i + 1) % len(p)]; x = a[0] * b[1] - a[1] * b[0]
            if a @ b < .94 and abs(x) > .05:
                m = np.linalg.solve(np.array([a, b]), [a @ p[i], b @ p[(i + 1) % len(p)]])
                if np.linalg.norm(m - p[i]) < 4 * g: sharp.append(len(q)); q.append(m)
        # and where a straight edge runs into a curve, a point stays too, so that the edge is quite straight
        ends = [np.array(c[1:3]) + (c[3] + k * STROKE) * np.array([math.cos(math.radians(a)), math.sin(math.radians(a))]) for c in strokes(ch)[0] if c[0] == "arc" and c[5] - c[4] < 360 for a in c[4:6] for k in (-1, 1)]
        for x in ends:
            if abs(f(x[None])[0]) > 1e-7: continue
            A = np.array(q); B = np.roll(A, -1, 0); L = np.maximum(((B - A) ** 2).sum(1), 1e-18); u = np.clip(((x - A) * (B - A)).sum(1) / L, 0, 1); d = np.linalg.norm(A + u[:, None] * (B - A) - x, axis=1); i = int(np.argmin(d))
            if d[i] > g / 4: continue
            near = {k for k in range(len(q)) if np.linalg.norm(q[k] - x) < g / 9}; new = i + 1; kept = [k for k in range(len(q)) if k not in near]; place = sum(k < new for k in kept)      # it takes the place of what lies almost on it
            sharp = sorted({(n := kept.index(k)) + (n >= place) for k in sharp if k not in near} | {place}); q = [q[k] for k in kept]; q.insert(place, x)
        p = np.array(q)
        if sharp: p = np.roll(p, -sharp[0], 0); sharp = [i - sharp[0] for i in sharp]
        else: sharp = [0, int(np.argmax(np.linalg.norm(p - p[0], axis=1)))]
        def run(a, b):
            """Between two kept points the outline is straight, or a part of a circle: then in even steps."""
            A, B = p[a], p[b % len(p)]; m = p[a + 1:b]; d = B - A; L = np.linalg.norm(d)
            if not len(m) or np.abs((m - A) @ [d[1], -d[0]]).max() < 2e-5 * L: return [A]
            M = m[len(m) // 2]; q = np.array([M - A, B - A]); o = A + np.linalg.solve(2 * q, (q * q).sum(1)); r = np.linalg.norm(A - o)
            if np.abs(np.linalg.norm(m - o, axis=1) - r).max() > 2e-4: raise SystemExit(f"the outline of {ch} is neither straight nor round near {M}")
            t = np.unwrap(np.arctan2(*(np.vstack([A, m, B]) - o).T[::-1])); t = np.linspace(t[0], t[-1], math.ceil(abs(t[-1] - t[0]) / (2 * math.acos(1 - Q["glyph"] / r)) - 1e-6) + 1)[1:-1]
            return [A, *(o + r * np.column_stack([np.cos(t), np.sin(t)]))]
        loops.append(np.array([x for a, b in zip(sharp, sharp[1:] + [len(p)]) for x in run(a, b)]))
    size = lambda l: (l[:, 0] * np.roll(l[:, 1], -1) - l[:, 1] * np.roll(l[:, 0], -1)).sum()
    if max(loops, key=lambda l: abs(size(l))) is not None and size(max(loops, key=lambda l: abs(size(l)))) < 0: loops = [l[::-1] for l in loops]
    loops.sort(key=size, reverse=True)
    _glyphs[key] = [rounded(l, 0) for l in loops], w
    return _glyphs[key]


def text(s, size, h0, h1, gap=0.17):
    """A word, its middle at 0, 0."""
    ms, x = [], 0
    for ch in s:
        loops, w = glyph(ch)
        ms.append(extrude([((A + [x, -.5]) * size, M) for A, M in loops], h0, h1)); x += w + gap
    m = join(*ms); return m[0] - [(x - gap) * size / 2, 0, 0], m[1], m[2]


# ---------------------------------------------------------------- hands

def tapered(z0, z1, w0, w1, r=0.12): return rounded([(-w0, z0), (w0, z0), (w1, z1), (-w1, z1)], r)


def hand(name, metal, right, radii, windows, bore, level):
    """right: the outline's right half, from the tail to the tip."""
    h0, h1 = level; pts = mirrored(right); rr = list(radii) + [r for r, (x, _) in zip(radii, right) if x > 1e-9][::-1]
    e = edge(0.055)
    body = extrude([rounded(pts, rr, 4 * Q["arc"], least=5), hole(circle(bore, Q["small"]))] + [hole(rounded(w, .13)) for w in windows], h0, h1, e, e)
    lume = []
    for w in windows:                                     # it fills the window, and its sides lie inside the metal
        A, M = rounded(w, .13); lume.append(extrude([(A + M * SEAT, M)], h0 + LUME_INSET, h1 - LUME_INSET))
    return (name, [(name + "_Mesh", metal, body), (name + "_Lume_Mesh", "Lume", join(*lume))])


def hands():
    trap = lambda z0, z1, a, b: [(-a, z0), (a, z0), (b, z1), (-b, z1)]
    hour = hand("HourHand", "Steel_Polished", [(1.15, -1.15), (1.15, .75), (.72, 2.1), (.98, 7.25), (0, 8.75)], [1.12, .9, 2.5, .25, .12],
                [trap(2.7, 5.1, .42, .54), [(-.56, 5.5), (.56, 5.5), (.66, 7.12), (0, 8.13), (-.66, 7.12)]], .685, HOUR)
    gmt = hand("GmtHand", "Lacquer_Green", [(.92, -.92), (.92, .6), (.24, 1.7), (.20, 8.6), (.98, 10.35), (0, 12.45)], [.9, .7, 1.2, .8, .22, .10],
               [[(0, 9.0), (.64, 10.38), (0, 11.75), (-.64, 10.38)]], .545, GMT)
    minute = hand("MinuteHand", "Steel_Polished", [(.95, -.95), (.95, .7), (.52, 2.0), (.74, 11.3), (0, 12.7)], [.93, .8, 2.5, .22, .10],
                  [trap(2.8, 7.6, .28, .39), [(-.40, 8.0), (.40, 8.0), (.47, 11.2), (0, 12.05), (-.47, 11.2)]], .405, MINUTE)
    second = hand("SecondHand", "Steel_Polished",
                  [(.16, -4.7), (.40, -4.2), (.34, -2.9), (.13, -2.3), (.14, -.86), (.273, -.66), (.66, -.273), (.66, .273), (.273, .66), (.14, .86), (.11, 8.5), (.42, 8.95), (.42, 10.85), (.10, 11.3), (.07, 13.1)],
                  [.15, .3, .3, .3, .15, .66, .66, .66, .66, .15, .3, .25, .25, .3, .068], [rounded_box(-.24, .24, 9.1, 10.7)], .205, SECOND)
    r = [.70, .56, .42, .22]; s = [(HOUR[1] + GMT[0]) / 2, (GMT[1] + MINUTE[0]) / 2, (MINUTE[1] + SECOND[0]) / 2]
    post = lathe([(0, -.58), (r[0], -.58), (r[0], s[0]), (r[1], s[0]), (r[1], s[1]), (r[2], s[1]), (r[2], s[2]), (r[3], s[2]), (r[3], POST_TOP), (0, POST_TOP)],
                 [0, 0, .03, 0, .03, 0, .03, 0, .09, 0], Q["small"], closed=False)
    return ("Hands", [hour, minute, second, gmt, ("HandPosts_Mesh", "Steel_Polished", post)])


def rounded_box(x0, x1, z0, z1): return [(x0, z0), (x1, z0), (x1, z1), (x0, z1)]


# ---------------------------------------------------------------- bezel

def bezel():
    def outer(R):
        x = LIP_OUT[0] + .55; slope = 1.05; h = LIP_OUT[1] - .03 - (R - x) * slope
        return rounded([(LIP_OUT[0] + .27, BEZEL_BOTTOM), (R - .45, BEZEL_BOTTOM), (R, BEZEL_BOTTOM + .45), (R, h), (x, LIP_OUT[1]), (LIP_OUT[0] + .27, LIP_OUT[1])],
                       [0, .1, .12, .10, .10, 0], Q["edge"] * 2, closed=False)
    P, N = toothed(outer, scooped(BEZEL_R, SCALLOPS, SCALLOP_DEPTH, SCALLOP_R, .16), SCALLOPS, Q["tooth"])
    n = P.shape[1]; few = n // max(1, round(n / Q["circle"])) if n % Q["circle"] else Q["circle"]
    few = max(k for k in range(1, Q["circle"] + 1) if n % k == 0 and (n // k) % 2 == 0)
    a = LIP_OUT[0] + .14
    A, M = rounded([(a, LIP_OUT[1]), (LIP_OUT[0], LIP_OUT[1]), (LIP_OUT[0], INSERT_BOTTOM + .02), (LIP_IN[0], INSERT_BOTTOM + .02), LIP_IN,
                    (BEZEL_BORE, LIP_IN[1]), (BEZEL_BORE, BEZEL_BOTTOM), (a, BEZEL_BOTTOM)], [0, .06, 0, 0, .1, .1, .1, 0], closed=False)
    p, m = around(A, M, few)
    ring = join(surface(P, N), surface(p, m), bridge(p[0], m[0], P[-1], N[-1]), bridge(p[-1], m[-1], P[0], N[0]))
    slope = (INSERT_TOP[1] - INSERT_TOP[0]) / (INSERT_R[1] - INSERT_R[0]); top = lambda r: INSERT_TOP[0] + (r - INSERT_R[0]) * slope
    insert = lathe([(INSERT_R[0], INSERT_BOTTOM), (INSERT_R[1], INSERT_BOTTOM), (INSERT_R[1], INSERT_TOP[1]), (INSERT_R[0], INSERT_TOP[0])], [0, 0, .08, .08])
    marks = []; flat = (-.02, .06)
    for h in range(24):
        a = h * 15
        if h == 0:
            marks.append(turned(extrude([rounded([(0, -1.0), (1.12, .95), (-1.12, .95)], .07)], *flat), 0, (0, NUMERAL_R)))
        elif h % 3 == 0: marks.append(turned(text(str(h), NUMERAL_H, *flat, gap=.15), a, (0, NUMERAL_R)))
        else: marks.append(turned(extrude([rect(-.17, .17, -.62, .62, .08)], *flat), a, (0, NUMERAL_R)))
        marks.append(turned(extrude([circle(.15, Q["small"] // 2)], *flat), a + 7.5, (0, NUMERAL_R)))
    def onto(p): return np.column_stack([p[:, :2], p[:, 2] + top(np.hypot(p[:, 0], p[:, 1]))])
    return ("Bezel", [("Bezel_Mesh", "Ceramic_Black", insert), ("Bezel_Numerals_Mesh", "Platinum", deform(join(*marks), onto)),
                      ("Bezel_Ring_Mesh", "Steel_Polished", ring)])


# ---------------------------------------------------------------- date and dial

def date():
    wheel = lathe([(WHEEL_R[0], DATE_WHEEL[0]), (WHEEL_R[1], DATE_WHEEL[0]), (WHEEL_R[1], DATE_WHEEL[1]), (WHEEL_R[0], DATE_WHEEL[1])], 0, Q["circle"] // 2)
    # 1 is at 3 o'clock; the numbers go up anticlockwise
    ink = join(*[turned(text(str(d), DATE_H, *DATE_INK), -(d - 1) * 360 / 31, (WINDOW_X, 0)) for d in range(1, 32)])
    return ("Date", [("DateWheel", [("DateWheel_Mesh", "DateWheel_White", wheel), ("DateWheel_Numbers_Mesh", "DateWheel_Ink", ink)])])


def dial():
    x0, x1, z = WINDOW_X - WINDOW_W / 2, WINDOW_X + WINDOW_W / 2, WINDOW_H / 2
    base = extrude([circle(DIAL_R, Q["circle"]), hole(circle(DIAL_BORE, Q["small"])), hole(rect(x0, x1, -z, z, .16))], *DIAL)
    ticks = [turned(extrude([rect(-w / 2, w / 2, TICK_R[0] if m % 5 else TICK_R[0] - .02, TICK_R[1])], *PRINT), m * 6)
             for m in range(60) for w in [TICK_W[m % 5 == 0]]]
    words = join(turned(text("GMT", GMT_TEXT[1], *PRINT, gap=.24), 0, (0, GMT_TEXT[0])), turned(text("AUTOMATIC", AUTO_TEXT[1], *PRINT, gap=.26), 0, (0, AUTO_TEXT[0])))
    frames, lumes = [], []
    def marker(angle, r0, r1, w0, w1, dx=0):
        A, M = rounded([(-w0, r0), (w0, r0), (w1, r1), (-w1, r1)], .22, Q["arc"] + 1)
        inner = rounded([(-w0 + MARKER_RIM, r0 + MARKER_RIM), (w0 - MARKER_RIM, r0 + MARKER_RIM), (w1 - MARKER_RIM, r1 - MARKER_RIM), (-w1 + MARKER_RIM, r1 - MARKER_RIM)], .10, Q["arc"] + 1)
        frames.append(turned(extrude([(A, M), hole(inner)], *MARKER, edge(.06, seg=Q["edge"] + 1)), angle, (dx, 0)))
        lumes.append(turned(extrude([(inner[0] + inner[1] * SEAT, inner[1])], *MARKER_LUME), angle, (dx, 0)))
    for h in range(12):
        if h == 0: [marker(0, *MARKER_LONG_R, .50, .62, s * .78) for s in (-1, 1)]
        elif h in (6, 9): marker(h * 30, *MARKER_LONG_R, .55, .80)
        elif h != 3: marker(h * 30, *MARKER_R, .48, .82)
    frames.append(extrude([rect(x0 - .22, x1 + .22, -z - .22, z + .22, .30, Q["arc"] + 1), hole(rect(x0 + .015, x1 - .015, -z + .015, z - .015, .16, Q["arc"] + 1))], *WINDOW_FRAME, edge(.06)))
    rehaut = lathe([(REHAUT_R[0], PRINT[0]), (REHAUT_R[2], PRINT[0]), (REHAUT_R[2], REHAUT_TOP), (REHAUT_R[1], REHAUT_TOP)], [.05, 0, 0, .08])
    return ("Dial", [("Dial_Base_Mesh", "Dial_Black", base), ("Dial_HourTicks_Mesh", "Print_White", join(*ticks)), ("Dial_Print_Mesh", "Print_White", words),
                     ("Marker_Frames_Mesh", "Steel_Polished", join(*frames)), ("Marker_Lumes_Mesh", "Lume", join(*lumes)), ("Rehaut_Mesh", "Rehaut_Steel", rehaut)])


def crystal():
    R, (h0, h1) = GLASS_R, GLASS
    glass = lathe([(0, h0), (R, h0), (R, h1 - .30), (R - .30, h1), (0, h1)], [0, 0, .12, .12, 0], closed=False, seg=Q["edge"] * 2)
    # The lens: rings from its rim to its middle, one closed skin
    A, M = rounded(rounded_box(-LENS_W / 2, LENS_W / 2, -LENS_H / 2, LENS_H / 2), LENS_CORNER, Q["lens"][0])
    t = [0] + [i for i in range(1, len(A) + 1)]
    a, m = [], []
    for i in range(len(A)):                               # even points on the straight sides too
        q, o = A[(i + 1) % len(A)], M[(i + 1) % len(A)]; k = max(1, round(np.linalg.norm(q - A[i]) / (LENS_W / (2.5 * Q["lens"][1]))))
        a += [A[i] + (q - A[i]) * s / k for s in range(k)]; m += [M[i] + (o - M[i]) * s / k for s in range(k)]
    A, M = np.array(a), unit(np.array(m)); e, k = .16, Q["edge"] + 1; P, N = [], []
    row = lambda pts, h, n: (P.append(np.column_stack([pts, np.full(len(pts), h)])), N.append(n))
    flat = lambda s: np.tile([0., 0, s], (len(A), 1))
    for s in np.linspace(0, 1, 3): row(A * s * (1 - .05 * 2 / LENS_H) if s < 1 else A - M * .05, LENS[0], flat(-1))
    for r, c, up in ((.05, LENS[0] + .05, 0), (e, LENS[1] - e, 1)):
        for u in np.linspace(0, math.pi / 2, k + 1):
            u = u if up else u - math.pi / 2
            row(A - M * r * (1 - math.cos(u)), c + r * math.sin(u), np.column_stack([M * math.cos(u), np.full(len(A), math.sin(u))]))
    for s in np.linspace(1, 0, Q["lens"][1] + 1)[1:]: row((A - M * e) * s, LENS[1], flat(1))
    lens = surface(np.stack(P), np.stack(N))
    def dome(p):
        u = np.clip((p[:, 2] - LENS[0]) / (LENS[1] - LENS[0]), 0, 1); u = u * u * (3 - 2 * u)
        f = (1 - (2 * p[:, 0] / LENS_W) ** 2) * (1 - (2 * p[:, 1] / LENS_H) ** 2)
        return np.column_stack([p[:, 0] + WINDOW_X, p[:, 1], p[:, 2] + LENS_DOME * u * f])
    # one point in the middle and one normal, so that the skin is closed
    lens = deform(lens, dome)
    gasket = lathe([(GASKET_R[0], .2), (GASKET_R[1], .2), (GASKET_R[1], 1.50), (GASKET_R[0], 1.50)], [0, 0, 0, .08])
    return ("Crystal", [("Crystal_Glass_Mesh", "Sapphire", glass), ("Crystal_Cyclops_Mesh", "Sapphire", lens), ("Crystal_Gaskets_Mesh", "Dial_Black", gasket)])


# ---------------------------------------------------------------- case and crown
def lug(z, over=13.0): t = np.maximum(np.abs(z) - over, 0) / (LUG_Z - over); return t * t
def lug_top(z): return CASE_TOP - LUG_DROP * lug(z)


def inside_corner(R, x, r):
    """The round corner between a side at x and a circle about the middle: points and the case's normals."""
    z = math.sqrt((R + r) ** 2 - (x - r) ** 2); c = np.array([x - r, z]); a = math.atan2(-z, -(x - r))
    return [(c + r * np.array([math.cos(t), math.sin(t)]), -np.array([math.cos(t), math.sin(t)])) for t in np.linspace(0, a, 2 * Q["arc"] + 1)]


def case():
    # a quarter of the outline seen from the front, from 3 o'clock to between the upper lugs
    tip = math.atan2(LUG_Z, LUG_X); a0 = tip - math.acos(CASE_R / math.hypot(LUG_X, LUG_Z))
    n = Q["circle"]; q = []
    ang = np.linspace(0, a0, max(4, round(n * a0 / (2 * math.pi)) + 1))
    q += [((CASE_R * math.cos(t), CASE_R * math.sin(t)), (math.cos(t), math.sin(t))) for t in ang]
    p = rounded([q[-1][0], (LUG_X, LUG_Z), (LUG_GAP, LUG_Z), (LUG_GAP, CASE_R)], [0, 1.1, .6, 0], Q["arc"] * 3, closed=False)
    q += [(a, m) for a, m in zip(p[0][1:-1], p[1][1:-1])]
    q += inside_corner(CASE_R, LUG_GAP, CASE_CORNER)
    a1 = math.atan2(q[-1][0][1], q[-1][0][0])
    q += [((CASE_R * math.cos(t), CASE_R * math.sin(t)), (math.cos(t), math.sin(t))) for t in np.linspace(a1, math.pi / 2, max(4, round(n * (math.pi / 2 - a1) / (2 * math.pi)) + 1))[1:]]
    A, M = np.array([a for a, _ in q]), np.array([m for _, m in q])
    A = np.vstack([A, A[-2::-1] * [-1, 1]]); M = np.vstack([M, M[-2::-1] * [-1, 1]])
    A = np.vstack([A, A[-2:0:-1] * [1, -1]]); M = np.vstack([M, M[-2:0:-1] * [1, -1]])
    bore = hole(circle(12.6, max(88, Q["small"] * 2)))                      # it shows through a clear dial
    lv = [s * z for z in np.arange(13.2, LUG_Z, Q["strip"] / 5) for s in (1, -1)]
    e = edge(.07, CASE_CHAMFER)
    outline = split((A, M), lv)
    side, top, bottom = extrude([outline, bore], CASE_BOTTOM, CASE_TOP, e, e, banded(), parts=True)
    H = CASE_TOP - CASE_BOTTOM
    def curve(p):
        u = (p[:, 2] - CASE_BOTTOM) / H
        return np.column_stack([p[:, :2], p[:, 2] - lug(p[:, 1]) * LUG_DROP * u - lug(p[:, 1], BACK_R + .1) * LUG_SAG * (1 - u)])
    back = lathe([(0, BACK[0]), (BACK_R - 2.6, BACK[0]), (BACK_R - 2.6, BACK[0] + .2), (BACK_R - .5, BACK[0] + .2), (BACK_R, BACK[0] + .7), (BACK_R, BACK[1]), (0, BACK[1])],
                 [0, .1, .05, .1, .1, 0, 0], Q["circle"] // 2, closed=False)
    bars = []
    for s in (1, -1):
        P, N = around(*rounded([(0, -LUG_GAP - .05), (BAR_R, -LUG_GAP - .05), (BAR_R, LUG_GAP + .05), (0, LUG_GAP + .05)], [0, .08, .08, 0], closed=False), Q["small"] // 2)
        m = surface(P, N); bars.append(deform(m, lambda p: np.column_stack([p[:, 2], p[:, 0] + s * BAR_Z, p[:, 1] + BAR_H])))
    return ("Case", [("Case_Middle_Mesh", "Steel_Polished", deform(join(side, bottom), curve)), ("Case_Tops_Mesh", "Steel_Brushed", deform(top, curve)),
                     ("Case_Back_Mesh", "Steel_Brushed", back), ("Case_SpringBars_Mesh", "Steel_Brushed", join(*bars)), ("Crown_Mesh", "Steel_Polished", crown())])


def crown():
    x0, x1 = CROWN_X; inner = CROWN_R - .62
    def outer(R):
        d = R - inner; return rounded([(inner - .12, x0), (inner, x0), (R, x0 + d * .75), (R, x1 - d * .75), (inner, x1), (inner - .12, x1)], [0, .07, .08, .08, .07, 0], Q["edge"] * 2, closed=False)
    P, N = toothed(outer, scooped(CROWN_R, FLUTES, FLUTE_DEPTH, FLUTE_R, .14), FLUTES, Q["flute"])
    n = P.shape[1] // 2; r = inner - .26
    end = around(*rounded([(r, x1), (1.55, x1), (1.32, x1 - .22), (0, x1 - .10)], [0, .1, .15, 0], Q["crowntop"], closed=False), n)
    foot = around(*rounded([(0, 20.38), (CROWN_TUBE, 20.38), (CROWN_TUBE, x0), (r, x0)], 0, closed=False), n)
    m = join(surface(P, N), surface(*end), surface(*foot), bridge(end[0][0], end[1][0], P[-1], N[-1]), bridge(foot[0][-1], foot[1][-1], P[0], N[0]))
    return deform(m, lambda p: np.column_stack([p[:, 2], p[:, 0], p[:, 1] + CROWN_H]))


# ---------------------------------------------------------------- bracelet and clasp

def loop_line():
    """The bracelet's middle line, by its length from the clasp's middle: z, y and the way out."""
    K = np.array(LOOP); d = np.r_[0, np.cumsum(np.linalg.norm(np.diff(K, axis=0), axis=1))]; n = len(K); h = np.diff(d)
    a = math.radians(LOOP_START); A, B = np.eye(n), np.zeros((n, 2)); B[0] = math.cos(a), math.sin(a); B[-1] = -1, 0
    for i in range(1, n - 1):
        A[i, i - 1:i + 2] = 1 / h[i - 1], 2 / h[i - 1] + 2 / h[i], 1 / h[i]
        B[i] = 3 * ((K[i] - K[i - 1]) / h[i - 1] ** 2 + (K[i + 1] - K[i]) / h[i] ** 2)
    D = np.linalg.solve(A, B); C = []
    for i in range(n - 1):
        t = np.linspace(0, 1, 6001)[:-1, None]; H = h[i]
        C.append((2 * t**3 - 3 * t**2 + 1) * K[i] + (t**3 - 2 * t**2 + t) * H * D[i] + (-2 * t**3 + 3 * t**2) * K[i + 1] + (t**3 - t**2) * H * D[i + 1])
    C = np.vstack(C + [K[-1:]])[::-1]; C = np.vstack([(C * [-1, 1])[:0:-1], C])
    s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(C, axis=0), axis=1))]; s -= s[-1] / 2
    T = unit(np.gradient(C, s, axis=0)); return s, C, np.column_stack([-T[:, 1] * -1, -T[:, 0]]) * -1


def block(L, w0, w1, T0, T1, r=LINK_EDGE, step=None):
    """A block along (across, along, up), split along its length so that it can be bent."""
    L, w0, w1 = 2 * round(L / 2, 5), round(w0, 5), round(w1, 5)
    lv = np.linspace(-L / 2 + r, L / 2 - r, max(2, round(L / (step or Q["strip"]))) + 1)[1:-1]
    xs = np.linspace(w0 + r, w1 - r, max(2, Q["edge"]) + 1)
    side = split_x(split(rounded(rounded_box(w0, w1, -L / 2, L / 2), r), lv), xs)
    return extrude([side], T0, T1, edge(r), edge(r, seg=2), banded(xs))


def left_corner(R, x, r):
    """The round back corner of an end piece on a side at x that faces the middle."""
    z = math.sqrt((R + r) ** 2 - (x + r) ** 2); c = np.array([x + r, z]); a = math.atan2(-z, -(x + r)) % (2 * math.pi)
    return [(c + r * np.array([math.cos(t), math.sin(t)]), np.array([math.cos(t), math.sin(t)])) for t in np.linspace(math.pi, a, 2 * Q["arc"] + 1)]


def bracelet():
    S, C, O = loop_line(); start = S[-1]
    at = lambda s: (np.column_stack([np.interp(s, S, C[:, 0]), np.interp(s, S, C[:, 1])]), np.column_stack([np.interp(s, S, O[:, 0]), np.interp(s, S, O[:, 1])]))
    clasp_end = CLASP_HALF + .1; run = start - clasp_end; n = round(run / LINK_PITCH); pitch = run / n
    width = lambda d: WIDTH[0] + (WIDTH[1] - WIDTH[0]) * np.clip(d / run, 0, 1)       # d: distance from the lug
    tilt = math.radians(LOOP_START) / 2; polished, brushed = [], []
    def column(cuts, x0, x1, dome):
        """Links between the given distances, from x0 to x1 as shares of half the width."""
        p = at(start - np.array(cuts))[0]; ang = [math.atan2(b[1] - a[1], b[0] - a[0]) % (2 * math.pi) for a, b in zip(p, p[1:])]
        turn = [ang[0] - tilt] + [(b - a) / 2 for a, b in zip(ang, ang[1:])]
        o = at(np.array([clasp_end]))[1][0]; turn.append(math.atan2(o[0], -o[1]) % (2 * math.pi) - ang[-1])
        out = []
        for i, a in enumerate(ang):
            L = np.linalg.norm(p[i + 1] - p[i]); W0, W1 = width(cuts[i]) / 2, width(cuts[i + 1]) / 2; W = (W0 + W1) / 2
            g = COLUMN_GAP / 2; lo = x0 * W + (g if x0 > -1 else 0); hi = x1 * W - (g if x1 < 1 else 0)
            m = block(L - LINK_GAP, lo, hi, -LINK_T / 2, LINK_T / 2)
            t, u = np.array([math.cos(a), math.sin(a)]), np.array([math.sin(a), -math.cos(a)]); mid = (p[i] + p[i + 1]) / 2
            b0, b1 = math.tan(turn[i]), math.tan(turn[i + 1])
            def put(q, L=L, W=W, W0=W0, W1=W1, t=t, u=u, mid=mid, b0=b0, b1=b1):
                k = q[:, 1] / L + .5; x = q[:, 0] * (W0 + (W1 - W0) * k) / W; e = q[:, 0] / W
                up = q[:, 2] - (.9 * np.maximum(np.abs(e) - CENTRE, 0) ** 2 if dome else 1.0 * e * e - .12) - .10 * (2 * k - 1) ** 2 * (q[:, 2] > -9)
                s = q[:, 1] + up * (b1 * k - b0 * (1 - k)); z = mid + s[:, None] * t + up[:, None] * u
                return np.column_stack([x, z[:, 0], -z[:, 1]])
            out.append(deform(m, put))
        return out
    whole = [i * pitch for i in range(n + 1)]; half = [0] + [(i + .5) * pitch for i in range(n)] + [n * pitch]
    brushed += column(whole, CENTRE, 1, True); brushed += [flip(m, 0) for m in brushed[:]]
    polished += column(half, -CENTRE, CENTRE, False)
    # the end pieces, between the lugs: hollow at the back to go round the case, and over the spring bar
    R = CASE_R + .10; W = WIDTH[0] / 2; end = LOOP[0][0] - LINK_GAP / 2
    for x0, x1, to in ((CENTRE * W + COLUMN_GAP / 2, W, brushed), (-CENTRE * W + COLUMN_GAP / 2, CENTRE * W - COLUMN_GAP / 2, polished)):
        x0, x1, end = round(x0, 5), round(x1, 5), round(end, 5)
        c = LINK_EDGE; co = [(math.cos(t), math.sin(t)) for t in np.linspace(0, math.pi / 2, Q["arc"] + 1)]
        pts = [((x1 - c + c * a, end - c + c * b), (a, b)) for a, b in co] + [((x0 + c - c * a, end - c + c * b), (-a, b)) for a, b in co[::-1]]
        # its back is hollow, and its two back corners are round
        left = [((-a[0], a[1]), (m[0], -m[1])) for a, m in inside_corner(R, -x0, .3)] if x0 < 0 else left_corner(R, x0, .3)
        right = [(a, -m) for a, m in inside_corner(R, x1, CASE_CORNER + .06 if x0 > 0 else .3)][::-1]
        t0, t1 = math.atan2(left[-1][0][1], left[-1][0][0]), math.atan2(right[0][0][1], right[0][0][0])
        back = [((R * math.cos(t), R * math.sin(t)), (-math.cos(t), -math.sin(t))) for t in np.linspace(t0, t1, max(8, 6 * Q["edge"]))[1:-1]]
        pts += left + back + right
        xs = np.linspace(x0 + c, x1 - c, 2 * Q["edge"] + 1)[1:-1]
        loop = split_x(split((np.array([a for a, _ in pts], float), np.array([m for _, m in pts], float)), np.arange(18, end - c, Q["strip"] / 5)), xs)
        m = extrude([loop], -LINK_T, 0, edge(c), edge(c, seg=2), banded(xs))
        def shape(p, centre=x0 < 0):
            z = p[:, 1]; low = np.clip((z - 23.25) / 1.6, 0, 1); low = low * low * (3 - 2 * low)
            e = p[:, 0] / W; dip = (1.0 * e * e - .12) if centre else .9 * np.maximum(np.abs(e) - CENTRE, 0) ** 2
            foot = -LOOP[0][1] - LINK_T / 2 / math.cos(tilt); head = -LOOP[0][1] + LINK_T / 2 / math.cos(tilt)
            tp = head + (lug_top(z) - lug_top(LOOP[0][0])) * .93 - dip; bt = -6.72 + (foot + 6.72) * low
            u = (p[:, 2] + LINK_T) / LINK_T; h = bt + (tp - bt) * u
            k = np.clip((z - 21.5) / 3.5, 0, 1); k = k * k * (3 - 2 * k)
            return np.column_stack([p[:, 0], z + (h + LOOP[0][1]) * math.tan(tilt) * k, h])
        m = deform(m, shape); to.append(m)
        if x0 > 0: to.append(flip(m, 0))
    polished += [flip(m, 1) for m in polished]; brushed += [flip(m, 1) for m in brushed]
    # the clasp, bent along the same line
    def bent(L, w0, w1, n0, n1, mid, **k):
        def put(p):
            c, o = at(p[:, 1] + mid); z = c + p[:, 2:] * o; return np.column_stack([p[:, 0], z[:, 0], -z[:, 1]])
        return deform(block(L, w0, w1, n0, n1, **k), put, 5e-3)
    w = WIDTH[1] / 2 + .15; c = CENTRE * w; g = COLUMN_GAP / 2; lo, hi = -CLASP_HALF, 9.0; mid, L = (lo + hi) / 2, hi - lo
    side = bent(L, c + g, w, *CLASP_N, mid)
    shell = [bent(L, -c + g, c - g, CLASP_N[0], CLASP_N[1] + .08, mid)]
    r = (CLASP_HALF - hi) / 5
    shell += [bent(r - .10, -w, w, CLASP_N[0], CLASP_N[1] - .12, hi + r * (i + .5) + .05, step=.6) for i in range(5)]
    shell += [flip(m, 0) for m in [bent(3.6, w - .05, w + .55, .25, 1.05, -6.5)]] + [bent(3.6, w - .05, w + .55, .25, 1.05, -6.5)]
    shell += [bent(29, -4.6, 4.6, -.80, -.06, 0), bent(22, -3.6, 3.6, -1.50, -.76, -1.5)]
    return ("Bracelet", [("Bracelet_Links_Polished_Mesh", "Steel_Polished", join(*polished)), ("Bracelet_Links_Brushed_Mesh", "Steel_Brushed", join(*brushed))]), \
           ("Clasp", [("Clasp_Polished_Mesh", "Steel_Polished", join(*shell)), ("Clasp_Brushed_Mesh", "Steel_Brushed", join(side, flip(side, 0)))])


def flip(m, axis):
    s = np.ones(3); s[axis] = -1; return m[0] * s, m[1] * s, m[2][:, ::-1]


def watch(level):
    global Q; Q = level
    return ("Watch", [hands(), bezel(), date(), dial(), crystal(), case(), *bracelet()])


# ---------------------------------------------------------------- writing USD as text

def write(path, tree):
    out = []; count = {}
    def rows(a, d): return ", ".join(("(" + ", ".join([d] * 3) + ")") % tuple(r) for r in a.tolist())
    def item(k, ind):
        t = "    " * ind
        if len(k) == 2:
            out.append(f'{t}def Xform "{k[0]}"\n{t}{{')
            for c in k[1]: item(c, ind + 1)
            out.append(t + "}"); return
        name, mat, (P, N, F) = k; count[name] = len(F)
        P = np.column_stack([P[:, 0], -P[:, 2], P[:, 1]]) / 1000; N = np.column_stack([N[:, 0], -N[:, 2], N[:, 1]])
        N = np.where(np.abs(N) < 1e-9, 0, N); P = np.where(np.abs(P) < 1e-12, 0, P)
        lo, hi = P.min(0), P.max(0)
        out.append(f'''{t}def Mesh "{name}" (prepend apiSchemas = ["MaterialBindingAPI"])
{t}{{
{t}    uniform token subdivisionScheme = "none"
{t}    float3[] extent = [{rows(np.array([lo, hi]), "%.7g")}]
{t}    int[] faceVertexCounts = [{", ".join(["3"] * len(F))}]
{t}    int[] faceVertexIndices = [{", ".join(map(str, F.ravel().tolist()))}]
{t}    point3f[] points = [{rows(P, "%.7g")}]
{t}    normal3f[] normals = [{rows(N, "%.5g")}] (interpolation = "vertex")
{t}    rel material:binding = </root/Materials/{mat}>
{t}}}''')
    item(tree, 1)
    look = {"Ceramic_Black": (.01, .01, .012), "Dial_Black": (.01, .01, .011), "Print_White": (.85, .85, .85), "Lume": (.86, .88, .80),
            "Lacquer_Green": (.01, .30, .10), "DateWheel_White": (.85, .85, .83), "DateWheel_Ink": (.02, .02, .02), "Sapphire": (.9, .95, 1)}
    mats = "\n".join(f'''        def Material "{m}"
        {{
            token outputs:surface.connect = </root/Materials/{m}/Surface.outputs:surface>
            def Shader "Surface"
            {{
                uniform token info:id = "UsdPreviewSurface"
                color3f inputs:diffuseColor = {look.get(m, (.6, .6, .61))}
                token outputs:surface
            }}
        }}''' for m in MATERIALS)
    with open(path, "w") as f:
        f.write('#usda 1.0\n(\n    defaultPrim = "root"\n    metersPerUnit = 1\n    upAxis = "Z"\n)\ndef Xform "root"\n{\n')
        f.write("\n".join(out)); f.write(f'\n    def Scope "Materials"\n    {{\n{mats}\n    }}\n}}\n')
    return count


if __name__ == "__main__":
    folder = sys.argv[sys.argv.index("--out") + 1] if "--out" in sys.argv else "."
    os.makedirs(folder, exist_ok=True)
    for name, level in (("watch", STANDARD), ("watch-detail", DETAIL)):
        path = os.path.join(folder, name + ".usda"); count = write(path, watch(level))
        with zipfile.ZipFile(os.path.join(folder, name + ".zip"), "w", zipfile.ZIP_DEFLATED) as z: z.write(path, name + ".usda")
        print(f"{name}.usda: {sum(count.values()):,} triangles")
        for k, v in count.items(): print(f"    {k:32}{v:>9,}")
