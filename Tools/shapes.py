"""Shapes for the scripts that make the app's fonts.

All return lists of loops; solid ones run clockwise, holes the other way.
"""
import math

ROUND = 0.5523             # A circle.


def area(loop):
    return sum(p[0] * q[1] - q[0] * p[1] for p, q in zip(loop, loop[1:] + loop[:1])) / 2

def solid(loop): return [loop if area(loop) < 0 else loop[::-1]]
def hole(loop): return [loop if area(loop) > 0 else loop[::-1]]
def poly(*points): return solid(list(points))
def box(x0, y0, x1, y1): return poly((x0, y0), (x0, y1), (x1, y1), (x1, y0))

def cubic(p0, p1, p2, p3, steps=4):
    """Points of a cubic as quadratics, without its first point."""
    def at(t):
        a, b, c, d = (1 - t) ** 3, 3 * t * (1 - t) ** 2, 3 * t * t * (1 - t), t ** 3
        return tuple(a * p0[i] + b * p1[i] + c * p2[i] + d * p3[i] for i in (0, 1))
    def slope(t):
        a, b, c = 3 * (1 - t) ** 2, 6 * t * (1 - t), 3 * t * t
        return tuple(a * (p1[i] - p0[i]) + b * (p2[i] - p1[i]) + c * (p3[i] - p2[i]) for i in (0, 1))
    out = []
    for n in range(steps):
        a, b = n / steps, (n + 1) / steps
        out += bend(at(a), slope(a), at(b), slope(b))
    return out

def bend(p, d, q, e):
    """From p, heading d, to q, heading e, as one quadratic; or a straight line if they don't meet between."""
    cross = d[0] * e[1] - d[1] * e[0]
    if abs(cross) > 1e-3 * math.hypot(*d) * math.hypot(*e):
        t = ((q[0] - p[0]) * e[1] - (q[1] - p[1]) * e[0]) / cross
        s = ((q[0] - p[0]) * d[1] - (q[1] - p[1]) * d[0]) / cross
        if t > 0 and s < 0:
            return [(p[0] + d[0] * t, p[1] + d[1] * t, False), q]
    return [q]

def quarter(p, corner, q, steps=3):
    """A rounded corner from p to q."""
    k = ROUND
    return cubic(p, tuple(p[i] + (corner[i] - p[i]) * k for i in (0, 1)), tuple(q[i] + (corner[i] - q[i]) * k for i in (0, 1)), q, steps)

def oval(x0, y0, x1, y1):
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    return (quarter((cx, y0), (x0, y0), (x0, cy)) + quarter((x0, cy), (x0, y1), (cx, y1))
            + quarter((cx, y1), (x1, y1), (x1, cy)) + quarter((x1, cy), (x1, y0), (cx, y0)))

def disc(x, y, r): return solid(oval(x - r, y - r, x + r, y + r))
