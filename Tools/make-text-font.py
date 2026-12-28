#!/usr/bin/env python3
"""Makes "Zulu Slab.ttf", the font of the date and the places beside the watch.

Usage: make-text-font.py "Zulu Slab.ttf"

R, O, L, E and X have the proportions of the lettering on the watch, and the others are drawn here to go with them: wide
and round, with flat serifs and square corners. All are lighter than on the watch, to go with the numbers on its date.
"""
import math, sys

from shapes import bend, box, cubic, disc, hole, oval, poly, quarter, solid
from truetype import write_font

FAMILY, POSTSCRIPT = "Zulu Slab", "ZuluSlab-Regular"
CAP, X, ASC, DESC = 700, 500, 735, -215
V, H = 106, 50             # Capitals: stems and horizontals.
v, h = 86, 46              # The same for small letters.
T, P, p = 53, 100, 58      # Serifs: thickness, and how far they stick out of capitals and small letters.
TIP, CORNER = 53, 118      # The upright ends of E, L and T, and the round corner before them.
OVER = 12                  # How far small round letters go past the lines, so that they look as tall as the others.
SCALE = 0.93               # From the numbers here to the font's.


def lean(width):
    """A thick stroke, given as it is next to a capital's stem of 164, as thick as the letters on the watch."""
    return width * V / 164


# MARK: Shapes

def ball(x, y, r, side=0, up=0):
    """The round end of a stroke. As it gets smaller it stays at the edge towards `side` and `up`."""
    small = r * 0.74
    return disc(x + side * (r - small), y + up * (r - small), small)

def ring(x0, y0, x1, y1, wide, thin, right=None):
    return solid(oval(x0, y0, x1, y1)) + hole(oval(x0 + wide, y0 + thin, x1 - (right or wide), y1 - thin))

def bowl(x, y0, x1, y1, wide, thin):
    """Half of a round letter, flat towards the stem at x."""
    def half(x1, y0, y1):
        cy, m = (y0 + y1) / 2, max(x, x1 - (y1 - y0) * 0.5)
        return [(x, y0), (x, y1), (m, y1)] + quarter((m, y1), (x1, y1), (x1, cy)) + quarter((x1, cy), (x1, y0), (m, y0))
    return solid(half(x1, y0, y1)) + hole(half(x1 - wide, y0 + thin, y1 - thin))

def stroke(path, wide, thin, taper=None, tail=False, power=1.7):
    """A line of the pen. It is wide going up or down and thin going across.

    path: the first point, then for each piece the two handles and the end of a cubic, or just the end of a straight one.
    taper: widths to use instead at the start and the end.
    power: how quickly it thins as it turns away from upright.
    tail: the last piece is thin throughout, for a stem that ends in a little upturned hook.
    """
    pieces, at = [], path[0]
    for piece in path[1:]:
        if len(piece) == 2 and not isinstance(piece[0], tuple):
            piece = (tuple(at[i] + (piece[i] - at[i]) / 3 for i in (0, 1)), tuple(at[i] + (piece[i] - at[i]) * 2 / 3 for i in (0, 1)), piece)
        pieces.append((at, *piece))
        at = piece[2]
    samples, count = [], len(pieces)
    for n, (p0, p1, p2, p3) in enumerate(pieces):
        for step in range(0 if n == 0 else 1, 13):
            t = step / 12
            a, b, c, d = (1 - t) ** 3, 3 * t * (1 - t) ** 2, 3 * t * t * (1 - t), t ** 3
            p = [a * p0[i] + b * p1[i] + c * p2[i] + d * p3[i] for i in (0, 1)]
            a, b, c = (1 - t) ** 2, 2 * t * (1 - t), t * t
            s = [a * (p1[i] - p0[i]) + b * (p2[i] - p1[i]) + c * (p3[i] - p2[i]) for i in (0, 1)]
            length = math.hypot(*s) or 1
            s = [s[0] / length, s[1] / length]
            width = thin + (wide - thin) * abs(s[1]) ** power
            u, reach = (n + t) / count, min(0.3, 1 / count)
            if taper:
                first, last = taper
                if first is not None and u < reach: width = first + (width - first) * smooth(u / reach)
                if tail and n == count - 1: width = thin + (last - thin) * t
                elif not tail and last is not None and u > 1 - reach: width = last + (width - last) * smooth((1 - u) / reach)
            samples.append((p, s, width / 2))
    left = [(p[0] - s[1] * w, p[1] + s[0] * w) for p, s, w in samples]
    right = [(p[0] + s[1] * w, p[1] - s[0] * w) for p, s, w in samples]
    def side(points):
        out = [points[0]]
        slopes = [tuple(b[i] - a[i] for i in (0, 1)) for a, b in
                  zip([points[0]] + points[:-1], points[1:] + [points[-1]])]
        for n in range(1, len(points)): out += bend(points[n - 1], slopes[n - 1], points[n], slopes[n])
        return out
    return solid(side(left) + side(right)[::-1])

def smooth(t): return t * t * (3 - 2 * t)

def curve(cx, cy, rx, ry, start, end):
    """Handles and ends of an arc, in quarter turns anticlockwise from the right. The start isn't included."""
    out, step = [], 1 if end > start else -1
    pieces = max(1, math.ceil(abs(end - start)))
    d = (end - start) / pieces
    k = 4 / 3 * math.tan(d * math.pi / 8) * 1.03
    for n in range(pieces):
        a, b = (start + d * n) * math.pi / 2, (start + d * (n + 1)) * math.pi / 2
        out.append(((cx + rx * (math.cos(a) - k * math.sin(a)), cy + ry * (math.sin(a) + k * math.cos(a))),
                    (cx + rx * (math.cos(b) + k * math.sin(b)), cy + ry * (math.sin(b) - k * math.cos(b))),
                    (cx + rx * math.cos(b), cy + ry * math.sin(b))))
    return out

def sweep(cx, cy, rx, ry, start, end, outer, last):
    """An arc for C and e, whose thin end stays on the round outline, `outer` from the middle, as it comes up at the right."""
    return curve(cx, cy, rx, ry, start, 3) + curve(cx, cy, outer - last / 2, ry, 3, end)

def point(cx, cy, rx, ry, turn): return (cx + rx * math.cos(turn * math.pi / 2), cy + ry * math.sin(turn * math.pi / 2))
def arc(*a): return [point(*a[:5])] + curve(*a)


def serif(y, up, x0, x1, left=P, right=P, thick=T):
    """The foot (up = 1) or head (up = -1) of a stem from x0 to x1."""
    return box(x0 - left, min(y, y + up * thick), x1 + right, max(y, y + up * thick))

def stem(x, y0=0, y1=CAP, wide=V, foot=(P, P), head=(P, P), thick=T):
    out = box(x, y0, x + wide, y1)
    if foot: out += serif(y0, 1, x, x + wide, *foot, thick)
    if head: out += serif(y1, -1, x, x + wide, *head, thick)
    return out

def arm(x, y, up, length, side=1, thin=H, tip=TIP, corner=CORNER):
    """The upright end of a horizontal, at its right (side = 1) or left (-1), whose outer edge is at y."""
    inner, far = y + up * thin, x - side * tip
    return solid([(x, y), (x, y + up * length), (far, y + up * length), (far, inner + up * corner)]
                 + quarter((far, inner + up * corner), (far, inner), (far - side * corner, inner)) + [(far - side * corner, y)])

def slant(x0, y0, x1, y1, wide):
    """A straight diagonal, `wide` measured across; x is the left edge."""
    return poly((x0, y0), (x1, y1), (x1 + wide, y1), (x0 + wide, y0))

def tread(y, up, x0, x1, slope, left=70, right=70, thick=T):
    """The foot or head of a slanted stroke, whose edges are at x0 and x1 there and move by `slope` for each unit up.

    As on the X, it sweeps into the stroke on the open side, and is scooped out on the tight one.
    """
    def edge(x, d): return (x + slope * up * d, y + up * d)
    size = thick / T
    open_left = slope * up > 0
    def corner(x, side, is_open):
        reach, along = ((50, 78) if is_open else (34, 40))
        at = edge(x, thick)
        return (at[0] + side * reach * size, at[1]), (*at, False), edge(x, thick + along * size)
    l, r = corner(x0, -1, open_left), corner(x1, 1, not open_left)
    left, right = max(left, x0 - l[0][0]), max(right, r[0][0] - x1)
    return solid([(x0 - left, y), (x0 - left, y + up * thick), *l, *r[::-1], (x1 + right, y + up * thick), (x1 + right, y)])

def diagonal(x0, x1, top, wide, foot=None, head=None, thick=T):
    """A slanted stroke from the baseline to `top`, with the reach of its serifs to the left and right."""
    slope = (x1 - x0) / top
    out = slant(x0, 0, x1, top, wide)
    if foot: out += tread(0, 1, x0, x0 + wide, slope, *foot, thick)
    if head: out += tread(top, -1, x1, x1 + wide, slope, *head, thick)
    return out

def through(*points):
    """A smooth curve through the points, without the first."""
    points = list(points)
    slopes = [tuple(b[i] - a[i] for i in (0, 1)) for a, b in zip([points[0]] + points[:-1], points[1:] + [points[-1]])]
    out = []
    for n in range(1, len(points)): out += bend(points[n - 1], slopes[n - 1], points[n], slopes[n])
    return out

def around(points):
    """The same, closed."""
    return through(*points[-2:], *points, *points[:2])[-2 * len(points) - 2:-2]


# MARK: Letters: name → (advance, loops)

G = {}
SIDE = 55   # Beside a serif.
BELLY = 40  # Beside a round.

def on_watch():
    """The five letters on the watch, measured in its lettering, where they are 323.4 high and y goes down."""
    size = CAP / 323.4
    def put(name, left, right, base, sides, *loops):
        before, after = sides
        def place(q): return ((q[0] - left) * size + before, (base - q[1]) * size, *q[2:])
        G[name] = ((right - left) * size + before + after, [l for n, loop in enumerate(loops)
                                                            for l in (hole if n else solid)([place(q) for q in loop])])
    put("R", 8.5, 396, 1057.3, (SIDE, SIDE),
        [(9, 733.9), (257, 733.9)] + quarter((257, 733.9), (340, 733.9), (340, 817.4)) + quarter((340, 817.4), (340, 885), (270, 899.7))
        + through((270, 899.7), (292.2, 907), (304.3, 915), (319.1, 931), (328.3, 947), (335.2, 963), (341, 979), (346.3, 995))
        + [(359, 1034), (396, 1034), (396, 1057.3), (315.5, 1057.1)]
        + through((315.5, 1057.1), (308, 1027), (301, 1003), (293, 979), (282, 955), (272, 939), (258, 923), (241, 911.5), (215, 905), (180, 901))
        + [(103.6, 900.9), (103.6, 1034), (150, 1034), (150, 1057.3), (8.5, 1057.3), (8.5, 1034), (54.6, 1034), (54.6, 757), (9, 757)],
        [(103.6, 757), (222, 757)] + quarter((222, 757), (292, 757), (292, 817.4)) + quarter((292, 817.4), (292, 878), (222, 878)) + [(103.6, 878)])
    half = [(0, 757), (32.4, 763), (48.3, 771), (66.4, 787), (77.4, 803), (86.4, 819), (95.2, 843), (100.3, 867), (102.3, 895), (100.3, 923),
            (95.1, 947), (90, 963), (84.4, 975), (78, 987), (66.4, 1003), (48.4, 1019), (33.9, 1027), (18, 1032), (0, 1033.9)]
    inner = [(589.5 + x * 1.235, 895.5 + (y - 895.5) * 1.01) for x, y in half]
    put("O", 414.4, 764.6, 1057.3, (BELLY, BELLY), oval(414.4, 722.4, 764.6, 1068.5),
        around(inner + [(1179 - x, y) for x, y in inner[-2:0:-1]]))
    put("L", 808.4, 1111.9, 1057.5, (SIDE, SIDE),
        [(808.4, 734.5), (951, 734.5), (951, 759.1), (904.4, 759.1), (904.4, 1032.9), (1032, 1032.9)]
        + quarter((1032, 1032.9), (1087, 1032.9), (1087, 979)) + [(1087, 931.5), (1111.9, 931.5), (1111.9, 1057.5), (808.4, 1057.5),
         (808.4, 1032.9), (855.4, 1032.9), (855.4, 759.1), (808.4, 759.1)])
    put("E", 1162.7, 1483.4, 1058, (SIDE, SIDE),
        [(1162.7, 734.6), (1483.4, 734.6), (1483.4, 846), (1458.8, 846), (1458.8, 814)] + quarter((1458.8, 814), (1458.8, 759.2), (1404, 759.2))
        + [(1257.7, 759.2), (1257.7, 874.8), (1322, 874.8)] + quarter((1322, 874.8), (1362, 874.8), (1362, 837)) + [(1362, 820.6), (1384.5, 820.6),
         (1384.5, 956.1), (1362, 956.1), (1362, 936)] + quarter((1362, 936), (1362, 897.3), (1322, 897.3)) + [(1257.7, 897.3), (1257.7, 1033.2), (1404, 1033.2)]
        + quarter((1404, 1033.2), (1458.8, 1033.2), (1458.8, 978.5)) + [(1458.8, 941.5), (1483.4, 941.5), (1483.4, 1058), (1162.7, 1058),
         (1162.7, 1033.2), (1208.7, 1033.2), (1208.7, 759.2), (1162.7, 759.2)])
    G["X"] = (SIDE * 2 + 824, [[(q[0] + SIDE, *q[1:]) for q in l] for l in
                              diagonal(640, 75, CAP, 120, foot=(66, 64), head=(57, 62)) + diagonal(110, 610, CAP, 60, foot=(84, 84), head=(84, 86))])

def capitals():
    s, thin = SIDE + P, 60      # Where a first stem starts; a thin diagonal.
    w = V + 18                  # A thick diagonal, measured across.
    G["I"] = (s * 2 + V, stem(s))
    G["H"] = (s * 2 + 450 + V, stem(s) + stem(s + 450) + box(s + V, 326, s + 450, 326 + H))
    e, top = G["E"][0] - SIDE, 241
    def mid(): return box(s + V, 348, e - 300, 397) + arm(e - 214, 348, 1, 166, 1, 49, 49, 84) + arm(e - 214, 397, -1, 166, 1, 49, 49, 84)
    G["F"] = (e + 24, stem(s, head=(P, 0)) + box(s, CAP - H, e - 160, CAP) + arm(e, CAP, -1, top) + mid())
    c = 392
    G["T"] = (c * 2, stem(c - V / 2, head=None) + box(200, CAP - H, c * 2 - 200, CAP) + arm(c * 2 - 38, CAP, -1, top + 20) + arm(38, CAP, -1, top + 20, -1))
    G["Z"] = (700, slant(48, 0, 624 - lean(184), CAP, lean(184)) + box(48, 0, 500, H) + box(200, CAP - H, 624, CAP) + arm(652, 0, 1, 252) + arm(70, CAP, -1, top, -1))
    G["D"] = (s + 640 + BELLY, stem(s, head=(P, 0), foot=(P, 0)) + bowl(s, 0, s + 640, CAP, V, H))
    G["P"] = (s + 610 + 30, stem(s, head=(P, 0)) + bowl(s, 314, s + 610, CAP, lean(153), H))
    G["B"] = (s + 640 + BELLY, stem(s, head=(P, 0), foot=(P, 0)) + bowl(s, 345, s + 584, CAP, lean(150), H) + bowl(s, 0, s + 640, 345 + H, lean(160), H))
    o = G["O"]
    G["Q"] = (o[0], o[1] + stroke([(300, 130), ((410, 220), (500, 130), (560, 30)), ((600, -60), (690, -110), (800, -30))], lean(130), 48, (30, 30)))
    wide, light = lean(158), 56
    cx, cy, rx, ry, edge = BELLY + 378, CAP / 2, 378 - wide / 2, 374 - light / 2, BELLY + 700
    beak = poly((edge - 50, CAP), (edge, CAP), (edge, CAP - 252), (edge - TIP, CAP - 252), (edge - 90, CAP - 150, False), (edge - 200, CAP - 60), (edge - 130, CAP - 40))
    G["C"] = (edge + 58, stroke([point(cx, cy, rx, ry, 0.5)] + sweep(cx, cy, rx, ry, 0.5, 3.74, 374, 50), wide, light, (44, 50), tail=True) + beak)
    G["G"] = (edge + 78, stroke(arc(cx, cy, rx, ry, 0.5, 3.56), wide, light, (44, 60)) + beak + box(edge - V + 14, 0, edge + 14, 330) + serif(330, -1, edge - V + 14, edge + 14, 100, 60))
    G["S"] = (680, letter_s(50, 630, CAP, lean(162), 54, 236, TIP))
    a, b, c = s, s + 454, s + 257
    G["U"] = (b + thin + 74 + SIDE, serif(CAP, -1, a, a + V, P, 90) + serif(CAP, -1, b, b + thin, 78, 74) + box(a, 270, a + V, CAP) + box(b, 270, b + thin, CAP)
              + solid([(a, 280)] + quarter((a, 280), (a, -OVER), (c, -OVER)) + quarter((c, -OVER), (b + thin, -OVER), (b + thin, 290)) + [(b, 290)]
                      + quarter((b, 290), (b, 44), (c + 23, 44)) + quarter((c + 23, 44), (a + V, 44), (a + V, 280))))
    j = 370
    G["J"] = (j + V + P + 40, box(j, 200, j + V, CAP) + serif(CAP, -1, j, j + V) + solid([(j + V, 220)] + quarter((j + V, 220), (j + V, -OVER), (225, -OVER))
              + [(225, 40)] + quarter((225, 40), (j, 40), (j, 220))) + stroke([(228, 14), ((130, 14), (70, 70), (70, 170))], 52, 52) + ball(134, 178, 90, -1))
    G["A"] = (858, box(210, 196, 600, 196 + H) + diagonal(128, 350, CAP, thin, foot=(84, 84)) + diagonal(606, 350, CAP, w, foot=(76, 84)))
    G["V"] = (820, diagonal(350, 116, CAP, w, head=(84, 76)) + diagonal(414, 644, CAP, thin, head=(80, 84)))
    G["W"] = (1186, diagonal(294, 116, CAP, w - 6, head=(84, 70)) + diagonal(352, 556, CAP, thin) + diagonal(734, 556, CAP, w - 6, head=(74, 66)) + diagonal(792, 1006, CAP, thin, head=(74, 84)))
    c = 400
    G["Y"] = (800, stem(c - V / 2, 0, 330, head=None) + poly((92, CAP), (92 + w, CAP), (c + V / 2, 330), (c + V / 2, 250), (c - V / 2, 250), (c - V / 2, 330))
              + poly((608, CAP), (608 + thin, CAP), (c + V / 2, 320), (c, 320)) + tread(CAP, -1, 92, 92 + w, -0.66, 78, 72) + tread(CAP, -1, 608, 608 + thin, 0.54, 74, 78))
    G["K"] = (s + 710, stem(s) + slant(s + V - thin, 200, s + 440, CAP, thin) + poly((s + 262, 385), (s + 335, 500), (s + 594, 0), (s + 594 - w, 0))
              + tread(CAP, -1, s + 440, s + 440 + thin, 0.716, 74, 78) + tread(0, 1, s + 594 - w, s + 594, -0.53, 60, 74))
    n = 60
    G["N"] = (s + 470 + n + s, box(s, 0, s + n, CAP) + serif(0, 1, s, s + n, P, 86) + slant(s + 470 + n - lean(190), 0, s, CAP, lean(190)) + serif(CAP, -1, s, s + n, P, 0)
              + box(s + 470, 0, s + 470 + n, CAP) + serif(CAP, -1, s + 470, s + 470 + n, 90, P))
    m = s + 630
    G["M"] = (m + V + s, box(s, 0, s + n, CAP) + serif(0, 1, s, s + n, P, 86) + serif(CAP, -1, s, s + n, P, 0) + stem(m, foot=(74, P), head=(0, P)) + slant(s + 320, 0, s, CAP, lean(200))
              + slant(s + 320 + lean(200) - 66, 0, m, CAP, 66))

def letter_s(x0, x1, top, wide, thin, gap, tip):
    """The S: a spine between two hooks, each with an upright serif."""
    z, m = top / CAP, (x0 + x1) / 2
    a, b, up, down = x0 + wide * 0.5, x1 - wide * 0.5, top + OVER - thin / 2, -OVER + thin / 2
    q = top * 0.262
    spine = [(x1 - 70, top - gap * 0.5), ((x1 - 110, up - 10 * z), (m + 60, up), (m - 6, up)), ((a + 84, up), (a, top - 86 * z), (a, top - q + 14 * z)),
             ((a, top / 2 + 60 * z), (m - 70, top / 2 + 26 * z), (m, top / 2 + 2)), ((m + 90, top / 2 - 28 * z), (b, top / 2 - 60 * z), (b, q - 10 * z)),
             ((b, 82 * z), (b - 84, down), (m + 4, down)), ((m - 70, down), (x0 + 110, 34 * z), (x0 + 70, gap * 0.5))]
    def beak(place):
        return solid([place(*q) for q in [(26 + tip * 0.8, 0), (24, 0), (24, gap), (24 + tip, gap), (44 + tip, gap * 0.56, False), (130 * z + tip, gap * 0.26), (90 * z + tip, gap * 0.14)]])
    return (stroke(spine, wide, thin, (thin * 0.8, thin * 0.8), power=1.2) + beak(lambda x, y, *c: (x1 - x, top - y, *c)) + beak(lambda x, y, *c: (x0 + x - 10, y, *c)))

def smalls():
    s, b = SIDE - 14 + p, 36
    both = (p, p)
    def st(x, y0=0, y1=X, foot=both, head=(p, 0)): return stem(x, y0, y1, v, foot, head, h)
    def head(x, y=X): return serif(y, -1, x, x + v, p, 0, h)
    def feet(x, y=0, l=p, r=p): return serif(y, 1, x, x + v, l, r, h)
    def arch(x, x1):
        """From the stem at x over to one at x1."""
        e, r = x + v - 6, x1 + v
        return (solid([(e, 280), (e, 372)] + cubic((e, 372), (e + 40, 460), (e + 90, X + OVER), (r - 156, X + OVER)) + quarter((r - 156, X + OVER), (r, X + OVER), (r, 336))
                      + [(x1, 336)] + quarter((x1, 336), (x1, X - 48), (x1 - 74, X - 48)) + cubic((x1 - 74, X - 48), (e + 60, X - 48), (e + 6, 390), (e, 280))) + box(x1, 0, r, 340) + feet(x1))
    n = 340
    G["n"] = (s * 2 + n + v, st(s) + arch(s, s + n))
    G["h"] = (s * 2 + n + v, st(s, 0, ASC) + arch(s, s + n))
    G["m"] = (s * 2 + 2 * n - 16 + v, st(s) + arch(s, s + n - 8) + arch(s + n - 8, s + 2 * n - 16))
    r = s + v
    G["r"] = (r + 290, st(s) + stroke([(r - 50, 230), ((r - 6, 390), (r + 60, X - 14), (r + 150, X - 14)), ((r + 220, X - 14), (r + 246, X - 50), (r + 246, X - 90))], 50, 46, (50, 40)) + ball(r + 190, X - 86, 76, 1))
    dot = ball(s + v / 2 - 2, 690, 82)
    G["i"] = (s * 2 + v, st(s) + dot)
    G["ı"] = (s * 2 + v, st(s))
    G["l"] = (s * 2 + v, st(s, 0, ASC))
    def hook(x): return (box(x, -40, x + v, X) + head(x) + solid([(x + v, -30)] + quarter((x + v, -30), (x + v, DESC), (x - 50, DESC)) + [(x - 50, DESC + 48)]
                         + quarter((x - 50, DESC + 48), (x, DESC + 48), (x, -30))) + ball(x - 50, DESC + 74, 74, 0, -1))
    G["j"] = (s + v + 44, hook(s) + dot)
    u = s + n - 10
    G["u"] = (u + v + p + 40, box(s, 170, s + v, X) + head(s) + box(u, 0, u + v, X) + head(u) + feet(u, 0, 0)
              + solid([(s, 180)] + quarter((s, 180), (s, -OVER), (s + 170, -OVER)) + cubic((s + 170, -OVER), (s + 250, -OVER), (u - 40, 30), (u + 6, 120)) + [(u + 6, 220)]
                      + cubic((u + 6, 220), (u - 10, 110), (u - 60, 48), (u - 110, 48)) + quarter((u - 110, 48), (s + v, 48), (s + v, 180))))
    w = 556
    lo, hi, wide, thin = -OVER, X + OVER, v - 2, 52
    G["o"] = (w + 2 * b, ring(b, lo, b + w, hi, wide, thin))
    def right(x, y0, y1): return box(x, y0, x + v, y1) + ring(x + 4, lo, x + 536, hi, v, thin, wide)     # The bowl of b and p.
    def left(x, y0, y1): return box(x, y0, x + v, y1) + ring(x + v - 536, lo, x + v - 4, hi, wide, thin, v)  # The bowl of d and q.
    G["b"] = (s + 536 + b, right(s, 20, ASC) + head(s, ASC))
    G["p"] = (s + 536 + b, right(s, DESC, X) + head(s) + feet(s, DESC))
    d = b + 536 - v
    G["d"] = (d + v + p + 34, left(d, 0, ASC) + head(d, ASC) + feet(d, 0, 0))
    G["q"] = (d + v + p + 34, left(d, DESC, X) + feet(d, DESC))
    cx, rx, cy, ry = b + 270, 270 - wide / 2, X / 2, X / 2 + OVER - thin / 2
    G["c"] = (b + 546, stroke([point(cx, cy, rx, ry, 0.34)] + sweep(cx, cy, rx, ry, 0.34, 3.72, 264, 48), wide, thin, (56, 48), tail=True) + ball(b + 434, 366, 78))
    G["e"] = (b + 548, stroke([(b + 478, 250), ((b + 478, 400), (b + 400, hi - thin / 2), (cx, hi - thin / 2))] + sweep(cx, cy, rx, ry, 1, 3.7, 268, 48), wide, thin, (lean(116), 48), tail=True) + box(b + 60, 240, b + 516, 240 + h))
    a = 370
    G["a"] = (a + v + 114, box(a, 128, a + v, 350) + solid([(a + v, 336)] + quarter((a + v, 336), (a + v, hi), (262, hi)) + [(262, X - 42)] + quarter((262, X - 42), (a, X - 42), (a, 336)))
              + stroke([(266, X - 15), ((150, X - 15), (72, 470), (72, 380))], 50, 50) + ball(121, 374, 76, -1)
              + ring(32, lo, a + 70, 300, v - 4, h, 84) + stroke([(a + v / 2, 130), ((a + v / 2, 66), (a + 100, 12), (a + 156, 12)), ((a + 192, 12), (a + 214, 40), (a + 214, 104))], v, 48, (v, 34), tail=True))
    top = ASC + 10
    G["f"] = (s + v + 186, box(s, 0, s + v, 560) + feet(s) + box(s - p, X - h, s + v + 104, X) + solid([(s, 540)] + quarter((s, 540), (s, top), (s + 190, top)) + [(s + 210, top), (s + 210, top - 48), (s + 190, top - 48)]
              + quarter((s + 190, top - 48), (s + v, top - 48), (s + v, 540))) + ball(s + 210, top - 76, 74, 1, 1))
    t = 96
    G["t"] = (460, box(t, 168, t + v, X) + poly((t, X - h), (22, X - h), (22, X - 8), (88, X + 20, False), (150, X + 150), (t + v, X + 150), (t + v, X - h)) + box(t, X - h, 390, X)
              + stroke([(t + v / 2, 170), ((t + v / 2, 84), (t + 116, 14), (t + 200, 14)), ((t + 264, 14), (t + 306, 60), (t + 306, 150))], v, 52, (v, 34), tail=True))
    G["s"] = (520, letter_s(36, 484, X, v, 48, 172, 44))
    k, thin = v + 14, 50
    G["v"] = (626, diagonal(262, 92, X, k, head=(60, 58), thick=h) + diagonal(312, 480, X, thin, head=(62, 64), thick=h))
    G["w"] = (902, diagonal(230, 92, X, k - 4, head=(60, 54), thick=h) + diagonal(276, 418, X, thin) + diagonal(556, 418, X, k - 4, head=(56, 50), thick=h) + diagonal(602, 756, X, thin, head=(56, 64), thick=h))
    G["x"] = (650, diagonal(440, 100, X, k + 4, foot=(56, 62), head=(62, 56), thick=h) + diagonal(108, 480, X, thin, foot=(64, 60), head=(58, 66), thick=h))
    G["y"] = (640, G["v"][1] + stroke([(354, 50), (337, 0), ((294, -120), (240, DESC + 24), (150, DESC + 24))], 50, 48) + ball(150, DESC + 74, 74, 0, -1))
    G["z"] = (550, slant(40, 0, 470 - lean(158), X, lean(158)) + box(40, 0, 420, h) + box(140, X - h, 470, X) + arm(510, 0, 1, 184, 1, h, 44, 84) + arm(56, X, -1, 176, -1, h, 44, 84))
    G["k"] = (s + 574, st(s, 0, ASC, (p, 50)) + slant(s + v - thin, 140, s + 372, X, thin) + poly((s + 215, 290), (s + 292, 372), (s + 474, 0), (s + 474 - k, 0))
              + tread(X, -1, s + 372, s + 372 + thin, 0.85, 62, 62, h) + tread(0, 1, s + 474 - k, s + 474, -0.52, 44, 60, h))
    G["g"] = (600, ring(52, 158, 476, hi, v - 14, 50) + stroke([(170, 186), ((60, 160), (40, 70), (150, 56)), ((270, 40), (440, 70), (490, 4)), ((560, -100), (450, DESC + 20), (270, DESC + 20)), ((90, DESC + 20), (20, -140), (66, -50)), ((84, 0), (120, 36), (190, 50))], lean(84), 48, (40, 44))
              + stroke([(420, 430), ((446, 484), (490, 500), (540, 490))], 44, 44) + ball(530, 448, 58, 0, 1))

def figures():
    w, b, k = 620, 34, lean(152)
    G["0"] = (w, ring(b, -OVER, w - b, CAP + OVER, k, 54))
    G["1"] = (w, stem(262, wide=V, foot=(116, 116), head=None) + poly((262, CAP), (262, CAP - 130), (130, CAP - 172), (130, CAP - 122), (224, CAP - 90, False)))
    G["2"] = (w, stroke([(76, 520), ((76, 640), (170, CAP - 16), (292, CAP - 16)), ((430, CAP - 16), (498, 620), (498, 514)), ((498, 370), (240, 270), (104, 60))], k, 54, (54, 62)) + ball(133, 508, 86, -1)
              + box(44, 0, 500, 70) + arm(576, 0, 1, 210, 1, 70, TIP, 90))
    low = [((140, 18), (68, 70), (68, 170))]
    G["3"] = (w, stroke([(80, 550), ((80, 650), (180, CAP - 16), (286, CAP - 16)), ((410, CAP - 16), (476, 630), (476, 538)), ((476, 430), (390, 386), (230, 382))], k, 54, (56, 54)) + ball(136, 548, 84, -1)
              + stroke([(230, 382), ((430, 382), (506, 310), (506, 200)), ((506, 74), (400, 18), (280, 18)), *low], k + 6, 58, (54, 58)) + ball(126, 172, 86, -1))
    G["4"] = (w, box(370, 0, 370 + k, CAP) + serif(0, 1, 370, 370 + k, 90, 74) + box(20, 170, 590, 170 + H) + slant(20, 170, 385, CAP, 60))
    G["5"] = (w, box(94, CAP - 74, 520, CAP) + box(94, 340, 148, CAP)
              + stroke([(121, 352), ((160, 430), (230, 446), (300, 446)), ((430, 446), (506, 350), (506, 234)), ((506, 84), (400, 18), (280, 18)), *low], k, 58, (40, 58)) + ball(126, 172, 86, -1))
    left = b + k / 2
    six = ring(b, -OVER, w - b, 440, k, 58) + stroke([(left, 210), (left, 330), ((left, 570), (220, CAP - 16), (366, CAP - 16)), ((460, CAP - 16), (526, 660), (526, 580))], k, 56, (k, 56)) + ball(472, 574, 82, 1)
    G["6"] = (w, six)
    G["9"] = (w, [[(w - q[0], CAP - q[1], *q[2:]) for q in loop] for loop in six])
    G["7"] = (w, box(100, CAP - 72, 580, CAP) + arm(44, CAP, -1, 220, -1, 72, TIP, 90) + stroke([(545, CAP - 52), ((420, 420), (290, 260), (270, 60)), (270, 0)], k + 10, 66, (66, k + 10)))
    G["8"] = (w, ring(b + 30, 338, w - b - 30, CAP + OVER, lean(134), 50) + ring(b, -OVER, w - b, 388, k, 50))

def signs():
    r = 60
    G["."] = (250, disc(125, r - 8, r))
    G[":"] = (270, disc(135, r - 8, r) + disc(135, X - r + 8, r))
    comma = disc(125, r - 8, r) + stroke([(157, 50), ((184, -40), (146, -112), (78, -146))], 54, 36, (54, 24))
    G[","] = (260, comma)
    G["’"] = (260, [[(q[0], q[1] + 572, *q[2:]) for q in l] for l in comma])
    G["'"] = (230, poly((68, CAP + 10), (162, CAP + 10), (138, CAP - 240), (92, CAP - 240)))
    G["-"] = (370, box(46, 210, 324, 270))
    G["–"] = (580, box(20, 210, 560, 268))
    G["("] = (360, stroke([(320, ASC + 40), ((126, 560), (126, 0), (320, -180))], 74, 36, (30, 30)))
    G[")"] = (360, stroke([(40, ASC + 40), ((234, 560), (234, 0), (40, -180))], 74, 36, (30, 30)))
    G["/"] = (460, slant(45, -100, 355, ASC, 60))
    G["&"] = (900, stroke([(800, 30), ((640, 30), (500, 260), (390, 400)), ((290, 520), (226, 550), (232, 610)), ((246, 716), (500, 716), (504, 590)), ((504, 470), (360, 430), (240, 350)),
                           ((70, 230), (90, 18), (330, 18)), ((530, 18), (660, 160), (700, 370))], lean(122), 50, (50, 50), power=1.2) + box(590, 340, 850, 390) + box(720, 0, 860, 54))

def accents():
    """Marks around x = 0 for small letters, resting at their usual height."""
    def up(loops, dy): return [[(q[0], q[1] + dy, *q[2:]) for q in l] for l in loops]
    def flip(loops): return [[(-q[0], *q[1:]) for q in l][::-1] for l in loops]
    acute = poly((126, 760), (24, 760), (-66, 574), (-20, 574))
    hat = poly((-44, 750), (44, 750), (146, 574), (92, 574), (0, 684), (-92, 574), (-146, 574))
    marks = {
        "`": flip(acute), "´": acute, "^": hat, "ˇ": [[(q[0], 1324 - q[1]) for q in l][::-1] for l in hat],
        "~": stroke([(-150, 600), ((-110, 740), (-40, 710), (0, 664)), ((40, 618), (110, 590), (150, 730))], 46, 56, (30, 30)),
        "¨": ball(-104, 660, 72) + ball(104, 660, 72), "˚": ring(-98, 562, 98, 758, 46, 46),
        "˘": stroke([(-130, 750), ((-110, 560), (110, 560), (130, 750))], 46, 60, (40, 40)),
        "˝": up(acute, 0) + [[(q[0] + 150, *q[1:]) for q in l] for l in acute],
        "˙": ball(0, 670, 82), "¯": box(-140, 620, 140, 684),
        "¸": stroke([(6, 10), ((-6, -30), (-10, -50), (-14, -58)), ((90, -50), (130, -100), (106, -150)), ((70, -214), (-50, -210), (-110, -180))], 58, 42, (46, 32)),
        "˛": stroke([(40, 14), ((-60, -50), (-80, -194), (40, -190)), ((80, -188), (106, -170), (126, -146))], 50, 42, (42, 32)),
        ",": [[((q[0] - 125) * 0.8, q[1] * 0.8 - 130, *q[2:]) for q in l] for l in G[","][1]],
    }
    table = {"`": "àèìòùÀÈÌÒÙ", "´": "áéíóúýćńśźÁÉÍÓÚÝĆŃŚŹ", "^": "âêîôûÂÊÎÔÛ", "ˇ": "čěňřšžČĚŇŘŠŽ", "~": "ãñõÃÑÕ", "¨": "äëïöüÿÄËÏÖÜ",
             "˚": "åůÅŮ", "˘": "ăğĂĞ", "˝": "őűŐŰ", "˙": "żİŻ", "¯": "āēīōūĀĒĪŌŪ", "¸": "çşÇŞ", "˛": "ąęĄĘ", ",": "țșȚȘ"}
    import unicodedata
    centre = {"a": 270, "A": 413, "c": 316, "g": 270, "r": 290, "t": 290, "C": 450, "G": 450, "R": 370, "L": 400, "e": 300}
    for mark, letters in table.items():
        for letter in letters:
            base = unicodedata.normalize("NFD", letter)[0]
            glyph = "ı" if base == "i" else base
            width, loops = G[glyph]
            x = centre.get(glyph, width / 2)
            if mark == "˛": x = {"a": 490, "e": 370, "A": 720, "E": 620}[base]
            shape = up(marks[mark], 206 if base.isupper() and mark not in "¸˛," else 0)
            G[letter] = (width, loops + [[(q[0] + x, *q[1:]) for q in l] for l in shape])
    G["ø"] = (G["o"][0], G["o"][1] + slant(84, -56, 480, X + 56, 48))
    G["Ø"] = (G["O"][0], G["O"][1] + slant(130, -56, 640, CAP + 56, 56))
    G["ł"] = (G["l"][0] + 10, G["l"][1] + poly((24, 280), (24, 346), (306, 480), (306, 414)))
    G["Ł"] = (G["L"][0], G["L"][1] + poly((40, 270), (40, 340), (440, 520), (440, 450)))
    d = G["d"]
    G["đ"] = (d[0], d[1] + box(330, 580, 660, 628))
    G["Đ"] = G["Ð"] = (G["D"][0], G["D"][1] + box(44, 324, 440, 324 + H))
    s = SIDE - 14 + p
    G["ß"] = (690, box(s, 0, s + v, 520) + serif(0, 1, s, s + v, p, 6, h) + stroke([(s + v / 2, 500), ((s + v / 2, 660), (230, ASC - 16), (340, ASC - 16)), ((450, ASC - 16), (510, 670), (510, 590)), ((510, 480), (410, 470), (410, 400)),
                     ((410, 330), (580, 320), (580, 180)), ((580, 70), (490, 16), (390, 16)), ((330, 16), (300, 40), (290, 80))], v, 54, (v, 40)))
    e, o = G["e"], G["o"]
    G["æ"] = (370 + e[0], G["a"][1][:6] + [[(q[0] + 370, *q[1:]) for q in l] for l in e[1]])
    G["œ"] = (440 + e[0], o[1] + [[(q[0] + 440, *q[1:]) for q in l] for l in e[1]])

def kerning(numbers):
    """Pairs that would otherwise look too far apart."""
    out = {}
    def pair(lefts, rights, value):
        for a in lefts:
            for b in rights:
                if a in numbers and b in numbers: out[(numbers[a], numbers[b])] = round(value * SCALE)
    pair("RK", "OCGQÖÓÔ", -55)      # As on the watch.
    pair("TVWY", "aáàâäãåceéèêoóòôöõøsuq", -80)
    pair("TVWYPF", ".,", -130)
    pair("A", "TVWY", -90); pair("TVWY", "AÁÀÂÄÅ", -90)
    pair("A", "vwyt", -40); pair("LR", "TVWY", -70); pair("P", "A", -80); pair("F", "aeor", -40)
    pair("vwyr", ".,", -80); pair("K", "aeoy", -30)
    return out


def main(target):
    on_watch(), capitals(), smalls(), figures(), signs(), accents()
    glyphs, numbers = [(500, []), (270, [])], {}
    for character, (width, loops) in G.items():
        numbers[character] = len(glyphs)
        glyphs.append((round(width * SCALE), [[(round(q[0] * SCALE), round(q[1] * SCALE), *q[2:]) for q in l] for l in loops]))
    codes = {32: 1, 0xA0: 1, 0x202F: 1, **{ord(c): n for c, n in numbers.items()}}
    write_font(target, glyphs, codes, FAMILY, POSTSCRIPT, round(CAP * SCALE), kerning(numbers))
    print(f"{len(numbers)} characters")


main(*sys.argv[1:2])
