#!/usr/bin/env python3
"""Reads finished .usda files again, as text, and checks them against docs/MODEL.md. Needs numpy only.

    python3 check_watch.py watch.usda watch-detail.usda
"""
import re
import sys
import numpy as np

GROUPS = {"Hands": "Watch", "HourHand": "Hands", "MinuteHand": "Hands", "SecondHand": "Hands", "GmtHand": "Hands", "Bezel": "Watch", "Date": "Watch",
          "DateWheel": "Date", "Dial": "Watch", "Crystal": "Watch", "Case": "Watch", "Bracelet": "Watch", "Clasp": "Watch"}
MESHES = {"HourHand": "HourHand_Mesh HourHand_Lume_Mesh", "MinuteHand": "MinuteHand_Mesh MinuteHand_Lume_Mesh", "SecondHand": "SecondHand_Mesh SecondHand_Lume_Mesh",
          "GmtHand": "GmtHand_Mesh GmtHand_Lume_Mesh", "Hands": "HandPosts_Mesh", "Bezel": "Bezel_Mesh Bezel_Numerals_Mesh Bezel_Ring_Mesh", "DateWheel": "DateWheel_Mesh",
          "Dial": "Dial_Base_Mesh Dial_HourTicks_Mesh Dial_Print_Mesh Marker_Frames_Mesh Marker_Lumes_Mesh Rehaut_Mesh",
          "Crystal": "Crystal_Glass_Mesh Crystal_Cyclops_Mesh Crystal_Gaskets_Mesh", "Case": "Case_Middle_Mesh Case_Back_Mesh Case_SpringBars_Mesh Crown_Mesh",
          "Bracelet": "Bracelet_Links_Polished_Mesh Bracelet_Links_Brushed_Mesh", "Clasp": "Clasp_Polished_Mesh Clasp_Brushed_Mesh"}
MATERIALS = "Steel_Polished Steel_Brushed Platinum Ceramic_Black Dial_Black Rehaut_Steel Print_White Lume Lacquer_Green DateWheel_White DateWheel_Ink Sapphire".split()
LIMIT = {"watch": 250000, "watch-detail": 500000}
GAP = 0.02
LOOSE = {"Bracelet", "Clasp"}                                # their parts have hairlines of air between them, as in a real one
HELD = [{"HandPosts_Mesh", h + "_Mesh"} for h in ("HourHand", "MinuteHand", "SecondHand", "GmtHand")]      # what fits onto something in another group. In one group anything may
TWO_HALVES = [("Case_Middle_Mesh", "Case_Tops_Mesh")]      # one skin in two finishes: they meet at an edge, and close together

failed = 0


def say(ok, what):
    global failed; failed += not ok; print(("  ok    " if ok else "  FAIL  ") + what)


def read(path):
    """Prims as (name, parent, kind, body), by following the braces."""
    text = open(path).read(); prims, stack = [], []
    for m in re.finditer(r'def (\w+) "([^"]+)"[^\n]*|^\s*\{\s*$|^\s*\}\s*$', text, re.M):
        if m[1]: prims.append([m[2], stack[-1] if stack else None, m[1], m.end(), None]); wait = len(prims) - 1
        elif "{" in m[0]: stack.append(wait)
        else: prims[stack.pop()][4] = m.start()
    return text, [(n, prims[p][0] if p is not None else None, k, text[a:b]) for n, p, k, a, b in prims]


def mesh(body):
    def nums(key, t):
        m = re.search(re.escape(key) + r" = \[(.*?)\]", body, re.S); return np.array(re.sub(r"[()]", "", m[1]).split(","), t)
    return dict(P=nums("point3f[] points", float).reshape(-1, 3) * 1000, N=nums("normal3f[] normals", float).reshape(-1, 3), F=nums("faceVertexIndices", int).reshape(-1, 3),
                counts=nums("faceVertexCounts", int), mat=re.search(r"material:binding = </root/Materials/(\w+)>", body)[1], vertex='interpolation = "vertex"' in body,
                plain='subdivisionScheme = "none"' in body)


def weld(P):
    """The same number for points in the same place, within a hundred-thousandth of a millimetre or so."""
    order = np.lexsort(P.T); keep = np.arange(len(P)); label = np.unique(np.round(P, 5), axis=0, return_inverse=True)[1].ravel()
    # neighbours across a rounding border: a second, shifted grid, joined with the first
    other = np.unique(np.floor(P * 1e5 + .25), axis=0, return_inverse=True)[1].ravel()
    return components(np.column_stack([label, label.max() + 1 + other]), label.max() + other.max() + 2)[label]


def components(E, n):
    L = np.arange(n)
    while True:
        m = np.minimum(L[E[:, 0]], L[E[:, 1]]); K = L.copy(); np.minimum.at(K, E[:, 0], m); np.minimum.at(K, E[:, 1], m); K = K[K]
        if (K == L).all(): return L
        L = K


def open_edges(ids, F):
    a, b = ids[F].ravel(), ids[np.roll(F, -1, 1)].ravel(); use = a != b; a, b = a[use], b[use]; n = ids.max() + 1
    u, c = np.unique(a * n + b, return_counts=True); v = (u % n) * n + u // n
    i = np.searchsorted(u, v); i[i == len(u)] = 0; back = np.where(u[i] == v, c[i], 0)
    return int(np.abs(c - back).sum() / 1)


# ---------------------------------------------- distances between triangles
dot = lambda a, b: (a * b).sum(-1)


def crosses(p, q, A, B, C):
    """Whether segments go through triangles."""
    d = q - p; e, f = B - A, C - A; h = np.cross(d, f); a = dot(e, h); ok = np.abs(a) > 1e-14; a = np.where(ok, a, 1)
    s = p - A; u = dot(s, h) / a; w = np.cross(s, e); v = dot(d, w) / a; t = dot(f, w) / a; z = 1e-7
    return ok & (u > z) & (v > z) & (u + v < 1 - z) & (t > z) & (t < 1 - z)


def point_triangle(p, A, B, C):
    n = np.cross(B - A, C - A); n2 = np.maximum(dot(n, n), 1e-30); h = dot(p - A, n); inside = np.ones(len(p), bool)
    for a, b in ((A, B), (B, C), (C, A)): inside &= dot(np.cross(b - a, p - a), n) >= 0
    return np.where(inside, np.abs(h) / np.sqrt(n2), 9.0)


def segment_segment(p, q, r, s):
    d, e, w = q - p, s - r, p - r; a, b, c, D, E = dot(d, d) + 1e-30, dot(d, e), dot(e, e) + 1e-30, dot(d, w), dot(e, w)
    den = a * c - b * b; t = np.clip(np.where(den > 1e-12 * a * c, (b * E - c * D) / np.maximum(den, 1e-30), 0), 0, 1)
    u = np.clip((b * t + E) / c, 0, 1); t = np.clip((b * u - D) / a, 0, 1)
    return np.linalg.norm(w + d * t[:, None] - e * u[:, None], axis=1)


def closest(X, Y):
    """The least distance of paired triangles, and whether any of them cross."""
    d = np.full(len(X), 9.0); hit = np.zeros(len(X), bool)
    for i in range(3):
        for A, B in ((X, Y), (Y, X)):
            d = np.minimum(d, point_triangle(A[:, i], B[:, 0], B[:, 1], B[:, 2])); hit |= crosses(A[:, i], A[:, i - 1], B[:, 0], B[:, 1], B[:, 2])
        for j in range(3): d = np.minimum(d, segment_segment(X[:, i], X[:, i - 1], Y[:, j], Y[:, j - 1]))
    return d, hit


def near(A, B, reach):
    """Pairs of triangles whose boxes come within reach."""
    la, ha, lb, hb = A.min(1) - reach, A.max(1) + reach, B.min(1), B.max(1); out = []
    def go(i, j):
        for _ in range(2):
            if not len(i) or not len(j): return
            i = i[((ha[i] >= lb[j].min(0)) & (la[i] <= hb[j].max(0))).all(1)]
            if not len(i): return
            j = j[((hb[j] >= la[i].min(0)) & (lb[j] <= ha[i].max(0))).all(1)]
        if not len(j): return
        if len(i) * len(j) <= 40000 or (len(i) < 24 and len(j) < 24):
            m = ((ha[i][:, None] >= lb[j][None]) & (la[i][:, None] <= hb[j][None])).all(2); x, y = np.nonzero(m); out.append(np.column_stack([i[x], j[y]])); return
        first = len(i) >= len(j); k = i if first else j; c = (la[k] + ha[k]) if first else (lb[k] + hb[k]); ax = int(np.argmax(np.ptp(c, axis=0)))
        o = k[np.argsort(c[:, ax])]; half = len(o) // 2
        for part in (o[:half], o[half:]): go(part, j) if first else go(i, part)
    go(np.arange(len(A)), np.arange(len(B)))
    return np.vstack(out) if out else np.zeros((0, 2), int)


def fits(a, b, up): return (up[a] == up[b] != "Bracelet") or {a, b} in HELD


def seated(pieces, up):
    """The groups that don't hang together: their pieces have to reach into each other, or air shows between them. With how many lots there are."""
    out = {}
    for g in sorted({up[n] for n, _ in pieces} - LOOSE - {"Hands", "Crystal"}):
        P = [(n, T) for n, T in pieces if up[n] == g or (n == "Crystal_Gaskets_Mesh" and g == "Crystal")]; E = [(i, i) for i in range(len(P))]
        for i in range(len(P)):
            for j in range(i):
                q = near(P[i][1], P[j][1], 1e-6)
                if (P[i][0], P[j][0]) in TWO_HALVES or (P[j][0], P[i][0]) in TWO_HALVES or (len(q) and any(closest(P[i][1][q[k:k + 200000, 0]], P[j][1][q[k:k + 200000, 1]])[1].any() for k in range(0, len(q), 200000))): E.append((i, j))
        L = components(np.array(E), len(P))
        if len(set(L)) > 1: big = np.bincount(L).argmax(); out[g] = sorted({(P[i][0], *np.round(P[i][1].mean((0, 1)), 1).tolist()) for i in range(len(P)) if L[i] != big})
    return out


def flicker(pieces, mats):
    """Pairs of pieces with a face in the same plane, looking the same way, in different finishes."""
    out = {}; lo = np.array([t.min((0, 1)) for _, t in pieces]); hi = np.array([t.max((0, 1)) for _, t in pieces]); e = .004
    for i in range(len(pieces)):
        for j in np.nonzero(((hi[i] + e >= lo) & (lo[i] - e <= hi)).all(1))[0]:
            if j <= i or mats[pieces[i][0]] == mats[pieces[j][0]]: continue
            A, B = pieces[i][1], pieces[j][1]; q = near(A, B, e)
            if not len(q): continue
            a, b = A[q[:, 0]], B[q[:, 1]]; n, m = (np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0]) for t in (a, b)); s, r = np.linalg.norm(n, axis=1), np.linalg.norm(m, axis=1)
            k = (s > 1e-6) & (r > 1e-6); k[k] = dot(n[k] / s[k][:, None], m[k] / r[k][:, None]) > .9995; a, b, n = a[k], b[k], n[k] / s[k][:, None]
            hit = np.zeros(len(a), bool)
            for x, y in ((a, b), (b, a)):
                for w in ((1 / 3, 1 / 3, 1 / 3), (.8, .1, .1), (.1, .8, .1), (.1, .1, .8), (.45, .45, .1), (.45, .1, .45), (.1, .45, .45)): hit |= point_triangle(np.tensordot(x, np.array(w), (1, 0)), y[:, 0], y[:, 1], y[:, 2]) < e
            if hit.any(): out.setdefault((pieces[i][0], pieces[j][0]), []).append(np.round(a[hit][0].mean(0), 2).tolist())
    return out


def clearances(pieces, moving=None, up=None):
    """Each piece: (mesh name, triangles). Yields pairs that come within twice the gap, but for those that belong together."""
    lo = np.array([t.min((0, 1)) for _, t in pieces]); hi = np.array([t.max((0, 1)) for _, t in pieces]); reach = 2 * GAP
    for i in range(len(pieces)):
        for j in np.nonzero(((hi[i] + reach >= lo) & (lo[i] - reach <= hi)).all(1))[0]:
            if j <= i or (moving is not None and (pieces[i][0] in moving) == (pieces[j][0] in moving)): continue
            if (pieces[i][0], pieces[j][0]) in TWO_HALVES or (up and fits(pieces[i][0], pieces[j][0], up)): continue
            A, B = pieces[i][1], pieces[j][1]; q = near(A, B, reach)
            if len(q):
                best, crossed, spot = 9.0, 0, None
                for k in range(0, len(q), 200000):
                    d, h = closest(A[q[k:k + 200000, 0]], B[q[k:k + 200000, 1]]); w = int(np.argmin(np.where(h, -1, d)))
                    if h.any() or d.min() < best: spot = A[q[k + w, 0]].mean(0)
                    best = min(best, d.min()); crossed += int(h.sum())
                if best < reach or crossed: yield pieces[i][0], pieces[j][0], best, crossed, spot


def swallowed(pieces):
    """Pieces that lie wholly inside another: a ray from one of their corners, counted against the other's skin."""
    out = []; lo = np.array([t.min((0, 1)) for _, t in pieces]); hi = np.array([t.max((0, 1)) for _, t in pieces]); ray = np.array([.0123, -400., .0077])
    for i in range(len(pieces)):
        for j in np.nonzero(((lo[i] >= lo) & (hi[i] <= hi)).all(1))[0]:
            if i == j or "Case_Middle" in pieces[j][0] or "Case_Tops" in pieces[j][0]: continue
            T = pieces[j][1]; p = np.repeat(pieces[i][1][:1, 0], len(T), 0)
            if crosses(p, p + ray, T[:, 0], T[:, 1], T[:, 2]).sum() % 2: out.append((pieces[i][0], pieces[j][0]))
    return out


# ---------------------------------------------- one file
def check(path):
    print(path); text, prims = read(path); name = re.sub(r".*/|\.usda$", "", path)
    say(text.startswith("#usda 1.0") and "metersPerUnit = 1\n" in text and 'upAxis = "Z"' in text and 'defaultPrim = "root"' in text, "header: metres, Z up, root")
    say(not re.search(r"xformOp|timeSamples|\.jpg|\.png|def \w*(Light|Camera|Skel)", text), "no transforms, animation, textures, lights or cameras")
    scene = [p for p in prims if p[2] in ("Xform", "Mesh") and p[0] != "root"]; names = [p[0] for p in scene]; up = {p[0]: p[1] for p in scene}
    say(len(names) == len(set(names)), f"no name is used twice ({len(names)} groups and meshes)")
    bad = [n for n, g in GROUPS.items() if up.get(n) != g] + [n for g, l in MESHES.items() for n in l.split() if up.get(n) != g] + ([] if up.get("Watch") == "root" else ["Watch"])
    say(not bad, "every group and mesh of MODEL.md, each in its place" + (f": {bad}" if bad else ""))
    print("        more meshes, where MODEL.md allows other names:", ", ".join(n for n in names if n.endswith("_Mesh") and n not in " ".join(MESHES.values()).split()))
    M = {n: mesh(b) for n, _, k, b in scene if k == "Mesh"}; defined = [p[0] for p in prims if p[2] == "Material"]
    say(sorted(defined) == sorted(MATERIALS) and all(m["mat"] in MATERIALS for m in M.values()), "materials: only the twelve names, one to a mesh")
    lume = {n for n, m in M.items() if m["mat"] == "Lume"}; say(lume == {n for n in M if "Lume" in n}, "everything that glows has Lume, and nothing else has")
    say(all(m["mat"] == "Sapphire" for n, m in M.items() if n in ("Crystal_Glass_Mesh", "Crystal_Cyclops_Mesh")), "glass and lens are Sapphire")

    def every(what, f):
        b = [n for n, m in M.items() if not f(m)]; say(not b, what + (f": {b}" if b else ""))
    every("a normal for every point, of length 1", lambda m: m["vertex"] and m["plain"] and len(m["N"]) == len(m["P"]) and np.abs(np.linalg.norm(m["N"], axis=1) - 1).max() < 1e-3)
    every("triangles only, with corners that exist, and no unused points", lambda m: (m["counts"] == 3).all() and len(m["counts"]) == len(m["F"]) and m["F"].min() == 0 and len(np.unique(m["F"])) == len(m["P"]))
    worst = 1.0; wrong = 0; thin = 0
    for n, m in M.items():
        T = m["P"][m["F"]]; c = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]); a = np.linalg.norm(c, axis=1); L = np.max([np.linalg.norm(T[:, i] - T[:, i - 1], axis=1) for i in range(3)], 0)
        m["T"] = T; sound = a / L > 2e-5; thin += int((~sound).sum()); d = dot(c[:, None], m["N"][m["F"]]) / np.maximum(a, 1e-30)[:, None]
        wrong += int((d[sound].min(1) <= 0).sum()); worst = min(worst, d[sound].min())
    say(wrong == 0, f"corners anticlockwise from outside: {wrong} triangles disagree with a normal; the widest angle between them is {np.degrees(np.arccos(worst)):.0f} degrees")
    print(f"        {thin} slivers under 0.00002 mm high, too thin to have a direction")

    bounds = lambda *l: (np.min([M[n]["P"].min(0) for n in l], 0), np.max([M[n]["P"].max(0) for n in l], 0))
    pieces = []; leaks = {}; inside_out = []
    for n, m in M.items():
        ids = weld(m["P"]); leaks[n] = open_edges(ids, m["F"]); e = np.vstack([ids[m["F"][:, :2]], ids[m["F"][:, 1:]]]); L = components(e, ids.max() + 1)[ids[m["F"][:, 0]]]
        for l in np.unique(L):
            T = m["T"][L == l]; pieces.append((n, T))
            if leaks[n] == 0 and dot(T[:, 0], np.cross(T[:, 1], T[:, 2])).sum() <= 0: inside_out.append(n)
    say(leaks["Crystal_Cyclops_Mesh"] == 0 and sum(n == "Crystal_Cyclops_Mesh" for n, _ in pieces) == 1, "the lens is one closed skin")
    a, b = (M[n] for n in TWO_HALVES[0]); P = np.vstack([a["P"], b["P"]]); both = open_edges(weld(P), np.vstack([a["F"], b["F"] + len(a["P"])]))
    left = {n: k for n, k in leaks.items() if k and n not in TWO_HALVES[0]}
    say(not left, "every other mesh is closed too" + (f": open edges {left}" if left else "")); say(both == 0, f"the case's two finishes close together ({both} open edges)")
    say(not inside_out, "and each of its pieces has its outside outside" + (f": {sorted(set(inside_out))}" if inside_out else ""))

    size = lambda l, i: l[1][i] - l[0][i]; case = bounds("Case_Middle_Mesh"); full = bounds(*M)
    say(abs(size(case, 0) - 41) < .05, f"the case is {size(case, 0):.2f} mm across"); say(43 < full[1][0] - case[0][0] < 45, f"{full[1][0] - case[0][0]:.2f} mm with its crown")
    say(abs(full[1][1] - 58) < 1, f"the bracelet closes {full[1][1]:.2f} mm behind the dial's plane; the whole is {size(full, 2):.1f} mm tall and {size(full, 1):.1f} deep")
    mid = lambda n: sum(bounds(n)) / 2
    say(all(np.abs(mid(n)[[0, 2]]).max() < .002 for n in ("Dial_Base_Mesh", "Crystal_Glass_Mesh", "Bezel_Mesh", "Bezel_Ring_Mesh", "DateWheel_Mesh", "Rehaut_Mesh")), "dial, glass, bezel and date wheel are centred on 0, 0")
    face = bounds("Dial_Base_Mesh")[0][1]; say(abs(face) < 1 and full[0][1] < face, f"the dial's face is at y = {face:.2f} and looks towards -Y")
    say(all(abs(mid(n)[0]) < .002 and bounds(n)[1][2] > 7 and bounds(n)[1][2] > -bounds(n)[0][2] for n in ("HourHand_Mesh", "MinuteHand_Mesh", "SecondHand_Mesh", "GmtHand_Mesh")), "all hands point to 12")
    say(bounds("Crown_Mesh")[0][0] > 20 and mid("Crystal_Cyclops_Mesh")[0] > 5 and abs(mid("Crystal_Cyclops_Mesh")[2]) < .002, "crown and lens are at 3 o'clock")
    tri = max((t for n, t in pieces if n == "Bezel_Numerals_Mesh" and np.ptp(t[..., 0]) > 1.9), key=lambda t: t[..., 2].min())
    say(abs(tri[..., 0].mean()) < .05 and tri[..., 2].min() > 16, "the bezel's triangle is at 12")

    # the date: turn the wheel as the app does, and look through the hole
    ink = [t.reshape(-1, 3) for n, t in pieces if n == "DateWheel_Numbers_Mesh"]; step = 2 * np.pi / 31; D = M["Dial_Base_Mesh"]["P"]; r = np.hypot(D[:, 0], D[:, 2]); H = D[(r > 5) & (r < 14)]
    lo, hi = H.min(0), H.max(0); days = [[] for _ in range(31)]
    for t in ink: c = t.mean(0); days[int(round(np.arctan2(c[2], c[0]) / step)) % 31].append(t)
    fit, others, digits = [], [], [len(d) for d in days]
    for k in range(31):
        c, s = np.cos(k * step), np.sin(k * step); seen = [np.column_stack([t[:, 0] * c + t[:, 2] * s, -t[:, 0] * s + t[:, 2] * c]) for t in days[k]]
        a = np.vstack(seen); fit.append(min(a[:, 0].min() - lo[0], hi[0] - a[:, 0].max(), a[:, 1].min() - lo[2], hi[2] - a[:, 1].max()))
        for o in (k - 1, (k + 1) % 31):
            b = np.vstack(days[o]); z = -b[:, 0] * s + b[:, 2] * c; others.append(np.abs(z).min() - hi[2])
    say(digits == [1] * 9 + [2] * 22, "date: one digit in places 1 to 9 and two in 10 to 31, going anticlockwise from the window")
    say(min(fit) > .05, f"each number fits the window, with {min(fit):.2f} mm to spare or more"); say(min(others) > 0, f"its neighbours stay {min(others):.2f} mm outside the window")

    # the stack at the middle, front to back: what turns must clear at any angle
    order = ["DateWheel_Numbers_Mesh", "Dial_Base_Mesh", "HourHand_Mesh", "GmtHand_Mesh", "MinuteHand_Mesh", "SecondHand_Mesh", "Crystal_Glass_Mesh", "Crystal_Cyclops_Mesh"]
    gaps = [(a, b, bounds(a)[0][1] - bounds(b)[1][1]) for a, b in zip(order, order[1:])]
    say(min(g for *_, g in gaps) >= GAP - 1e-4, "back to front: " + ", ".join(f"{b.replace('_Mesh', '')} +{g:.3f}" for _, b, g in gaps) + " mm")
    front = min(bounds(n)[0][1] for n in ("Marker_Frames_Mesh", "Marker_Lumes_Mesh", "Dial_HourTicks_Mesh")); say(front - bounds("HourHand_Mesh")[1][1] >= GAP, f"the hour hand passes {front - bounds('HourHand_Mesh')[1][1]:.2f} mm above the markers")
    say(all(bounds(h + "_Lume_Mesh")[0][1] >= bounds(h + "_Mesh")[0][1] and bounds(h + "_Lume_Mesh")[1][1] <= bounds(h + "_Mesh")[1][1] for h in ("HourHand", "MinuteHand", "SecondHand", "GmtHand")), "the hands' lume stays within their thickness")
    reach = max(np.hypot(M[n]["P"][:, 0], M[n]["P"][:, 2]).max() for n in M if "Hand_" in n); wall = np.hypot(*M["Rehaut_Mesh"]["P"][:, [0, 2]].T).min()
    face = lambda n: bounds(n)[0][1]; say(face("DateWheel_Mesh") - face("DateWheel_Numbers_Mesh") >= GAP and face("Dial_Base_Mesh") - face("Dial_Print_Mesh") >= GAP, "the date's ink and the dial's print stand clear of what they are on")
    say(wall - reach > .1, f"the longest hand ends {wall - reach:.2f} mm inside the inner ring"); say(bounds("HandPosts_Mesh")[0][1] - bounds("Crystal_Glass_Mesh")[1][1] > GAP, "the post stays under the glass")

    def report(what, found):
        bad = [f for f in found for a, b, d, c, _ in [f] if c or d < GAP - 1e-3]
        tight = min((f for f in found), key=lambda f: f[2], default=None)
        say(not bad, what + (f"; the closest are {tight[0]} and {tight[1]}, {tight[2]:.3f} mm apart" if tight else ""))
        worst = {}
        for a, b, d, c, p in bad: k = (a, b); w = worst.get(k, (9, 0, 0, p)); worst[k] = (min(w[0], d), w[1] + c, w[2] + 1, p)
        for (a, b), (d, c, k, p) in worst.items(): print(f"          {a} / {b}: {k} pairs of pieces, least {d:.4f} mm, {c} crossings, as at {np.round(p, 2).tolist()}")
    report(f"no crossings and no gap under {GAP} mm among all {len(pieces)} separate pieces, but where one is fixed to another, tested triangle by triangle", list(clearances(pieces, up=up)))
    s = {x for x in swallowed(pieces) if not fits(*x, up)}; say(not s, "no piece lies inside another" + (f": {s}" if s else ""))
    s = seated(pieces, up); say(not s, "every group hangs together, with no air between its parts" + "".join(f"\n          {g}: {v}" for g, v in s.items()))
    s = flicker(pieces, {n: m["mat"] for n, m in M.items()}); say(not s, "no two finishes share a surface" + "".join(f"\n          {a} / {b}: {len(v)}, as at {v[0]}" for (a, b), v in s.items()))
    ring = {"Bezel_Mesh", "Bezel_Numerals_Mesh", "Bezel_Ring_Mesh"}; found = []
    for deg in (1.9, 3.75, 47.0):
        t = np.radians(deg); R = np.array([[np.cos(t), 0, np.sin(t)], [0, 1, 0], [-np.sin(t), 0, np.cos(t)]]); found += clearances([(n, T @ R if n in ring else T) for n, T in pieces], ring, up)
    report("the same with the bezel turned by 1.9, 3.75 and 47 degrees", found)
    total = sum(len(m["F"]) for m in M.values()); say(total <= LIMIT.get(name, 500000), f"{total:,} triangles, of {LIMIT.get(name, 500000):,} allowed")
    return {n: (len(m["F"]), m["mat"], *bounds(n)) for n, m in M.items()}


if __name__ == "__main__":
    seen = [check(p) for p in sys.argv[1:] or ["watch.usda", "watch-detail.usda"]]
    if len(seen) == 2:
        a, b = seen; print("both files"); say(set(a) == set(b) and all(a[n][1] == b[n][1] for n in a), "same names and materials")
        d = {n: max(np.abs(a[n][2] - b[n][2]).max(), np.abs(a[n][3] - b[n][3]).max()) for n in a}; w = max(d, key=d.get); say(d[w] < .3, f"same places and sizes: within {d[w]:.3f} mm ({w})")
        say(all(b[n][0] >= a[n][0] for n in a), "no mesh is coarser in the second")
    print("\nTriangles"); [print(f"  {n:32}" + "".join(f"{s[n][0]:>10,}" for s in seen)) for n in seen[0]]
    print(f"\n{failed} checks failed" if failed else "\nEvery check passed"); sys.exit(failed > 0)
