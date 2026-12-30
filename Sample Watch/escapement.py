"""The lever escapement in its own plane: the wheel's centre at 0, 0, the lever's pivot above it, the balance above that.
The wheel turns anticlockwise. All lengths in millimetres, all angles in degrees."""
import math
import numpy as np

TEETH, R, HEEL = 20, 2.10, 0.035
SPAN = 63.0                        # between the two stones: three and a half teeth
SWING = 6.0                        # the lever, to either side
LOCK, RUN = 2.0, 1.4               # how far the lever moves before a tooth is let go, and after
STONE, TOOTH = 4.3, 2.4            # widths, in degrees of the wheel
DRAW = 11.0
PIVOT = R / math.cos(math.radians(SPAN / 2))
PIN_R, PIN, ARM = 0.60, 0.10, 3.10  # the impulse pin's distance from the balance's middle, its radius, and pivot to balance
CLEAR = 0.022                      # nothing comes nearer than this

rad = math.radians
pol = lambda r, a: np.array([r * math.cos(rad(a)), r * math.sin(rad(a))])


def rot(p, a, c=(0, 0)):
    p = np.asarray(p, float) - c; s, k = math.sin(rad(a)), math.cos(rad(a))
    return np.stack([p[..., 0] * k - p[..., 1] * s, p[..., 0] * s + p[..., 1] * k], -1) + c


def tooth():
    """One club tooth, from its foot's back round its tip to its foot's front. Its locking corner is at 0 degrees."""
    return [pol(1.60, -9.8), pol(1.72, -7.6), pol(1.95, -4.6), pol(R + HEEL, -TOOTH), pol(R, 0), pol(1.90, -3.0), pol(1.72, -5.0), pol(1.60, -5.6)]


def wheel(): return np.array([p for k in range(TEETH) for p in rot(tooth(), k * 360 / TEETH)])


def stones():
    """Both stones, in the lever's middle position: locking corner, impulse corner, and the two ends in the lever."""
    c = np.array([0, PIVOT]); out = []
    for mid, s in ((90 - SPAN / 2, 1), (90 + SPAN / 2, -1)):
        k = rot(pol(R + CLEAR, mid - STONE / 2), s * (SWING - LOCK), c); o = rot(pol(R + HEEL + CLEAR, mid + STONE / 2), -s * (SWING - RUN), c)
        d = pol(1, mid + DRAW); out.append(np.array([k, o, o + d * .62, k + d * .62]))
    return out


def gap(P, Q):
    """The least distance of two closed outlines, or below 0 where they cross."""
    def seg(P): return P, np.roll(P, -1, 0)
    a, b = seg(P); c, d = seg(Q)
    def pts(p, a, b):
        u = b - a; t = np.clip(((p[:, None] - a) * u).sum(-1) / np.maximum((u * u).sum(-1), 1e-18), 0, 1); return np.linalg.norm(p[:, None] - a - t[..., None] * u, axis=-1).min()
    cr = lambda o, p, q: (p[..., 0] - o[..., 0]) * (q[..., 1] - o[..., 1]) - (p[..., 1] - o[..., 1]) * (q[..., 0] - o[..., 0])
    A, B, C, D = a[:, None], b[:, None], c[None], d[None]
    if ((cr(A, B, C) * cr(A, B, D) < 0) & (cr(C, D, A) * cr(C, D, B) < 0)).any(): return -1.0
    return min(pts(a, c, d), pts(c, a, b))


def lever_at(q): return -q          # q: + with the entry stone (right) in the wheel. The lever's turn, anticlockwise


def beat(n=61):
    """For the lever's way over and back: how far the wheel can turn before it is held. Returns q and the wheel's angle for each."""
    S = stones(); T = [np.array(tooth())]; c = (0, PIVOT); pitch = 360 / TEETH
    near = [rot(T[0], k * pitch) for k in range(TEETH)]
    def free(a, q):
        L = [rot(s, lever_at(q), c) for s in S]
        for s in L:
            m = math.degrees(math.atan2(*s[:2].mean(0)[::-1]))
            for k in range(TEETH):
                x = (k * pitch + a - 3 - m + 180) % 360 - 180
                if abs(x) < 26 and gap(rot(near[k], a), s) < CLEAR: return False
        return True
    a = next(x for x in np.arange(40, 58, .02) if free(x, SWING) and not free(x + .02, SWING)); start = a; out = []
    for way in (1, -1):
        rows = []
        for q in np.linspace(SWING, -SWING, n) * way:
            back = 0
            while not free(a, q):
                a -= .02; back += 1
                if back > 200: raise SystemExit(f"the wheel jams at lever {q:.2f}")
            went = 0
            while free(a + .02, q) and went < 20: a += .02; went += .02
            if went >= 20: raise SystemExit(f"the wheel runs away at lever {q:.2f}")
            rows.append((q, a - start))
        out.append(rows)
    return start, out


def lever_of(b):
    """The lever for a balance angle, while the pin is in the fork; else it rests."""
    x = math.degrees(math.atan2(PIN_R * math.sin(rad(b)), ARM - PIN_R * math.cos(rad(b))))
    return x if abs(b) < LIFT else math.copysign(SWING, b)


LIFT = next(b for b in np.arange(5, 60, .01) if math.degrees(math.atan2(PIN_R * math.sin(rad(b)), ARM - PIN_R * math.cos(rad(b)))) >= SWING)

if __name__ == "__main__":
    print("pivot", PIVOT, "lift", LIFT); s, t = beat(41)
    for w in t: print([round(a, 2) for _, a in w])
