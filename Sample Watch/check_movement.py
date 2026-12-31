#!/usr/bin/env python3
"""Reads the finished watch-movement files and movement.json again, and checks them. Needs numpy, and check_watch.py and movement_pose.py beside it.

    python3 check_movement.py watch-movement.usda [watch-movement-detail.usda]

First everything that check_watch.py checks. Then the movement: it counts the teeth in the meshes themselves, works out every hand's
speed from them, and turns all parts as movement.json says, to see that nothing touches at any of the moments tried."""
import json, math, os, sys
from fractions import Fraction as F
import numpy as np
import check_watch as cw
import movement_pose as mp

cw.LIMIT.update({"watch-movement": 250000, "watch-movement-detail": 500000}); cw.GROUPS["Movement"] = "Watch"
if not any("--app-materials" in a for a in sys.argv): cw.MATERIALS += ["Brass", "Ruby", "Steel_Blued"]
cw.HELD += [{"HandPosts_Mesh", x + "_Steel_Polished_Mesh"} for x in ("CannonPinion", "GmtWheel", "HourWheel", "SecondsWheel")]                       # the tubes that carry the hands
cw.HELD += [{"Mainspring_Steel_Blued_Mesh", "RatchetWheel_Steel_Polished_Mesh"}, {"Mainspring_Steel_Blued_Mesh", "Barrel_Steel_Brushed_Mesh"}]                  # a spring's two ends
cw.HELD += [{"Hairspring_Steel_Blued_Mesh", "Balance_Brass_Mesh"}, {"Hairspring_Steel_Blued_Mesh", "BalanceCock_Steel_Polished_Mesh"}, {"ClickSpring_Steel_Blued_Mesh", "BarrelBridge_Steel_Polished_Mesh"}]
cw.HELD += [{"Crown_Mesh", "Stem_Steel_Polished_Mesh"}, {"Crown_Mesh", "Case_Middle_Mesh"}]
say = cw.say
STILL = "MainPlate BarrelBridge TrainBridge BalanceCock LeverCock WindingBridge".split()
fits = cw.fits; cw.fits = lambda a, b, up: fits(a, b, up) or (up[a] in STILL and up[b] in STILL)       # the bridges stand on the plate


def moved(T, ops):
    """Triangles (n x 3 x 3) after what pose() says."""
    for op in ops:
        if op[0] == "slide": T = T + [op[1], 0, 0]; continue
        a = math.radians(op[3]); c, s = math.cos(a), math.sin(a)
        if op[0] == "y": x, z = T[..., 0] - op[1], T[..., 2] - op[2]; T = np.stack([x * c + z * s + op[1], T[..., 1], -x * s + z * c + op[2]], -1)
        else: y, z = T[..., 1] - op[1], T[..., 2] - op[2]; T = np.stack([T[..., 0], y * c + z * s + op[1], z * c - y * s + op[2]], -1)
    return T


def teeth(P, axis, y0, y1, r0=None):
    """How many teeth a wheel has, counted from the points of its rim between two heights."""
    q = P[(P[:, 1] > y0) & (P[:, 1] < y1)]; x, z = q[:, 0] - axis[0], q[:, 2] - axis[1]; r = np.hypot(x, z)
    if r0: m = r < r0; x, z, r = x[m], z[m], r[m]
    a = np.sort(np.degrees(np.arctan2(z, x))[r > r.max() - 2e-3]); gaps = np.diff(np.r_[a, a[0] + 360]); g = np.sort(gaps)[::-1]
    return int((g > g[0] * .7).sum())


def movement(path, J):
    print(path + ": the movement"); _, prims = cw.read(path); up = {p[0]: p[1] for p in prims}; M = {n: (up[n], cw.mesh(b)) for n, _, k, b in prims if k == "Mesh"}
    axes = J["axes"]; at = lambda t: mp.pose(J, dict(mp.start(), t=float(t))); deg = lambda A, g: A[g][0][-1]; turning = set(at(0)) - {"Crown_Mesh"}; inside = [n for n, p, k, _ in prims if p == "Movement"]
    say(turning <= set(up) and all(k in up for k in axes) and set(inside) <= turning | set(STILL) | {"Mainspring", "Hairspring"}, f"movement.json moves {len(turning)} groups and two springs, all of them in the file, and no group of the movement is left out")
    still = max((np.abs(moved(m["P"][m["F"]], at(0)[p]) - m["P"][m["F"]]).max(), n) for n, (p, m) in M.items() if p in turning); say(still[0] < .012, f"at midnight, unwound and unset, every part stands as in the file: within {still[0]:.4f} mm ({still[1]})")
    pts = lambda g: np.vstack([m["P"] for n, (p, m) in M.items() if p == g]); T = lambda g, a, b, r=None: teeth(pts(g), axes[g], a, b, r)
    n = dict(barrel=T("Barrel", 2.79, 3.23), centre_p=T("CentreWheel", 2.75, 3.27), centre=T("CentreWheel", 4.49, 4.67), third_p=T("ThirdWheel", 4.43, 4.73), third=T("ThirdWheel", 4.85, 5.03), seconds_p=T("SecondsWheel", 4.79, 5.09),
             seconds=T("SecondsWheel", 5.15, 5.33), escape_p=T("EscapeWheel", 5.09, 5.38), escape=T("EscapeWheel", 3.89, 4.06), cannon=T("CannonPinion", 1.17, 1.39), minute=T("MinuteWheel", 1.17, 1.33), minute_p=T("MinuteWheel", .745, .925),
             hour=T("HourWheel", .755, .915), gmt_p=T("MinuteWheel", .955, 1.125), gmt=T("GmtWheel", .965, 1.115), date=T("DateDriver", .965, 1.115), rotor=T("Rotor", 7.61, 7.81, 2.0), rev1=T("Reverser1", 7.6, 7.8), rev2=T("Reverser2", 7.6, 7.8),
             rev1_p=T("Reverser1Pinion", 6.89, 7.2), rev2_p=T("Reverser2Pinion", 6.89, 7.2), red=T("ReductionWheel", 6.93, 7.11), red_p=T("ReductionWheel", 6.54, 6.85), ratchet=T("RatchetWheel", 6.57, 6.80), crown=T("CrownWheel", 6.57, 6.80), setting=T("SettingWheel", 5.32, 5.49), setting_p=T("SettingWheel", 1.18, 1.36), corrector=T("CorrectorWheel", 1.19, 1.35), star=T("CorrectorWheel", .73, .91))
    print("        teeth counted in the meshes: " + ", ".join(f"{k} {v}" for k, v in n.items()))
    q = M["DateWheel_Teeth_Mesh"][1]["P"]; r = np.hypot(q[:, 0], q[:, 2]); a = np.sort(np.degrees(np.arctan2(q[:, 2], q[:, 0]))[r < r.min() + 2e-3]); g = np.diff(np.r_[a, a[0] + 360]); days = int((g > g.max() * .7).sum())
    say(days == 31, f"the date's ring has {days} teeth")
    s = F(n["escape_p"], n["seconds"]); c = s * F(n["seconds_p"], n["third"]) * F(n["third_p"], n["centre"]); h = c * F(n["cannon"], n["minute"]) * F(n["minute_p"], n["hour"]); d = c * F(n["cannon"], n["minute"]) * F(n["gmt_p"], n["gmt"]); k = c * F(n["cannon"], n["minute"]) * F(n["gmt_p"], n["date"])
    per_hour = F(J["balance"]["hertz"] * 3600, n["escape"]); E, H = J["turns_per_escape_turn"], J["turns_per_minute_hand_turn"]
    for name, v, want, said in (("SecondHand", s, 60, F(E["SecondHand"])), ("MinuteHand", c, 1, F(E["CentreWheel"])), ("HourHand", h, F(1, 12), F(E["CentreWheel"]) * F(H["HourHand"])), ("GmtHand", d, F(1, 24), F(E["CentreWheel"]) * F(H["GmtHand"])), ("DateDriver", k, F(1, 24), F(E["CentreWheel"]) * F(H["DateDriver"]))):
        say(v * per_hour == want and said == v, f"{name}: {v * per_hour} turns an hour from the counted teeth, exactly {want}, and movement.json agrees")
    say(F(E["Barrel"]) == -c * F(n["centre_p"], n["barrel"]), f"the barrel turns once in {1 / float(c * F(n['centre_p'], n['barrel']) * per_hour):.0f} hours")
    W, Z = J["winding"], J["setting"]; a = F(n["rev1"], n["rotor"]) * F(n["red"], n["rev1_p"]) * F(n["ratchet"], n["red_p"])
    say(a == F(W["rotor_turns_per_ratchet_turn"]) == F(W["turns_per_ratchet_turn"]["Reverser1Pinion"]) / F(W["turns_per_rotor_turn"]["Reverser1"]) and n["rev1"] == n["rev2"] and n["rev1_p"] == n["rev2_p"], f"{a} turns of the rotor, either way, wind the spring by one")
    q = lambda name, x0, x1, g=None: M[name][1]["P"]; w = M["WindingPinion_Steel_Polished_Mesh"][1]["P"]; w = w[(w[:, 0] > 9.97)]; r = np.hypot(w[:, 1] - Z["stem"][0], w[:, 2]); a = np.sort(np.degrees(np.arctan2(w[:, 2], w[:, 1] - Z["stem"][0]))[r > r.max() - 2e-3]); g = np.diff(np.r_[a, a[0] + 360]); pinion = int((g > g.max() * .7).sum())
    say(F(W["pinion_per_ratchet_turn"]) == F(n["ratchet"], pinion), f"{F(n['ratchet'], pinion)} turns of the crown wind the spring by one")
    say(F(Z["corrector_per_setting_turn"]) == F(n["setting_p"], n["corrector"]) and n["star"] == 4 and abs(F(Z["minute_hand_per_crown_turn"])) == abs(F(Z["setting_per_crown_turn"])) * F(n["setting_p"], n["cannon"]), f"one turn of the crown sets the hands by {float(F(Z['minute_hand_per_crown_turn'])) * 60:.0f} minutes")
    e = .2; pitch = J["date"]["pitch"]; before, after = deg(at(86400 - e), "DateWheel"), deg(at(86400 + e), "DateWheel"); noon = deg(at(43200), "DateWheel")
    say(abs(noon) < 1e-6 and before < pitch * .56 and abs(after - pitch) < 1e-6, f"the date rests at noon, has crept to {before / pitch * 100:.0f}% of a step 0.2 s before midnight, and is a whole step on just after")
    began = next(t for t in range(72000, 86400, 60) if deg(at(t), "DateWheel") > .05); print(f"        it starts to creep at {began // 3600}:{began % 3600 // 60:02d}")
    s1, s2 = at(86400), at(0); say(all(abs(((deg(s1, k) - deg(s2, k)) % 360 + 180) % 360 - 180) < 1e-6 for k in ("HourHand", "MinuteHand", "SecondHand", "GmtHand", "DateDriver")), "after 24 hours every hand is back at 12")
    # one way only
    s0 = mp.start(); a = mp.wind_by_rotor(J, s0, 720); b = mp.wind_by_rotor(J, s0, -720); c1 = mp.wind_by_rotor(J, a, -720); full = 720 / float(F(W["rotor_turns_per_ratchet_turn"])); say(abs(a["wound"] - full) < 1e-6 and full - .5 < b["wound"] <= full + 1e-6 and full - .5 < c1["wound"] - a["wound"] <= full + 1e-6, f"two turns of the rotor wind the ratchet wheel by {a['wound']:.2f} degrees one way and {b['wound']:.2f} the other")
    a = mp.turn_crown(J, s0, 360); b = mp.turn_crown(J, a, -200); say(abs(a["wound"] - 360 / float(F(W["pinion_per_ratchet_turn"]))) < 1e-6 and b["wound"] == a["wound"], "the crown winds one way and slips the other")
    d1 = mp.ready(J, dict(s0, t=43200.0), 1); d2 = mp.ready(J, mp.turn_crown(J, d1, 720), 0); steps = d2["days"]; say(steps >= 1 and mp.pose(J, d1)["DateWheel"][0][-1] == 0 and abs(mp.pose(J, d2)["DateWheel"][0][-1] - steps * pitch) < 1e-6, f"half out, two turns of the crown set the date on by {steps}")
    # the springs keep their length, and stay between arbor and wall
    for name, ends in (("Mainspring", (J["springs"]["Mainspring"]["empty"], 0, J["springs"]["Mainspring"]["full"])), ("Hairspring", (0, 270, 540))):
        P = M[name + "_Steel_Blued_Mesh"][1]["P"]; S = J["springs"][name]; same = np.abs(mp.spring(J, name, P, 0.0) - P).max(); L = []; R = []
        for a in ends:
            Q = mp.spring(J, name, P, a); rr = np.hypot(Q[:, 0] - axes[name][0], Q[:, 2] - axes[name][1]); R += [rr.min(), rr.max()]; N = S["turns"] + a * S["turns_per_unit"]; T = np.array([np.interp(a, [q["at"] for q in S["states"]], [q["r"][i] for q in S["states"]]) for i in range(121)]); L.append(float(np.trapezoid(T, np.linspace(0, 1, 121)) * 2 * math.pi * N))
        lim = (.45, 4.26) if name == "Mainspring" else (.285, 2.21); say(same < 2e-3 and max(L) / min(L) < 1.02 and min(R) > lim[0] and max(R) < lim[1], f"{name}: bends from the file's shape without a jump ({same:.4f} mm), keeps its {np.mean(L):.0f} mm within {(max(L) / min(L) - 1) * 100:.1f}%, and stays within {min(R):.2f} to {max(R):.2f} mm")

    # nothing touches as it turns
    P = []
    for name, (p, m) in M.items():
        if p in ("Bracelet", "Clasp", "Bezel", "Crystal"): continue
        ids = cw.weld(m["P"]); L = cw.components(np.vstack([ids[m["F"][:, :2]], ids[m["F"][:, 1:]]]), ids.max() + 1)[ids[m["F"][:, 0]]]
        P += [(p, name, m["P"][m["F"]][L == l]) for l in np.unique(L)]
    lively = turning | {"Mainspring", "Hairspring"}
    def look(what, states, only=None):
        worst = (9, "", "", 0); bad = {}
        for s in states:
            A = mp.pose(J, s); at = []
            for g, n, T in P:
                if only is not None and g not in only and n not in only: continue
                if g == "Hairspring": T = mp.spring(J, g, T.reshape(-1, 3), A["Balance"][0][-1]).reshape(T.shape)
                elif g == "Mainspring": T = moved(mp.spring(J, g, T.reshape(-1, 3), (s["wound"] + A["Barrel"][0][-1]) / 360).reshape(T.shape), A["Barrel"])
                else: T = moved(T, A.get(g, A.get(n, []) if n == "Crown_Mesh" else []))
                at.append((g, n, T, g in lively or n == "Crown_Mesh"))
            lo = [T.min((0, 1)) for _, _, T, _ in at]; hi = [T.max((0, 1)) for _, _, T, _ in at]
            for i in range(len(at)):
                for j in range(i):
                    a, b = at[i], at[j]
                    if (a[0] == b[0] and a[1] != "Crown_Mesh" and b[1] != "Crown_Mesh") or a[1] == b[1] or {a[1], b[1]} in cw.HELD or not (a[3] or b[3]) or not ((hi[i] + .04 >= lo[j]) & (lo[i] - .04 <= hi[j])).all(): continue
                    X = cw.near(a[2], b[2], .04)
                    if not len(X): continue
                    d, h = cw.closest(a[2][X[:, 0]], b[2][X[:, 1]]); m = -1 if h.any() else float(d.min()); key = str(np.round(a[2][X[:, 0]].reshape(-1, 3).mean(0), 2)) + " t {t:.4g} rotor {rotor:.4g} crown {crown:.4g} pull {pull:.3g}".format(**s)
                    if m < worst[0]: worst = (m, a[1], b[1])
                    if m < .0175: k = (a[1], b[1]); bad[k] = min(bad.get(k, (9, "")), (m, key))
        say(not bad, f"{what}, {len(states)} positions: nothing nearer than {worst[0]:.3f} mm ({worst[1]} and {worst[2]})" if worst[0] < 9 else f"{what}, {len(states)} positions: nothing comes near")
        for k, v in sorted(bad.items(), key=lambda x: x[1])[:14]: print(f"          {k[0]} / {k[1]}: {v[0]:.4f} at {v[1]}")
    few = "--quick" in sys.argv
    at_t = lambda t, **k: dict(mp.start(), t=float(t), **k)
    look("the escapement over one whole swing", [at_t(t / 4) for t in np.linspace(0, 1, 9 if few else 81)[:-1]], {"EscapeWheel", "Lever", "Balance", "Hairspring", *STILL})
    # the pin has to reach into the fork: at the middle of a swing the fork must have metal on both sides of it, at the pin's own distance
    A = mp.pose(J, at_t(.0625)); f = M["Lever_Steel_Polished_Mesh"][1]["P"]; f = moved(f[f[:, 1] > -9][f[:, 1] > 4.05], A["Lever"]); p = moved(M["Balance_Ruby_Mesh"][1]["P"], A["Balance"])
    o, u = np.array(axes["Lever"]), np.array(axes["Balance"]) - np.array(axes["Lever"]); u = u / np.linalg.norm(u); v = np.array([-u[1], u[0]]); f, p = f[:, [0, 2]] - o, p[:, [0, 2]] - o
    deep = [f[(f @ v) * s > 0] @ u for s in (1, -1)]; deep = min(x.max() for x in deep) - (p @ u).min(); near = [((f @ v) * s)[(f @ u > (p @ u).min() + .03) & ((f @ v) * s > 0)] for s in (1, -1)]
    side = [n.min() - (p @ v * s).max() if len(n) else 9 for n, s in zip(near, (1, -1))]
    say(deep > .08 and max(side) < .08, f"the balance's pin reaches {deep:.2f} mm into the lever's fork, with {side[0]:.3f} and {side[1]:.3f} mm beside it")
    # the guard point: with the lever at rest and the pin away, a knock can turn the lever back only until the point meets the safety roller
    g = M["Lever_Steel_Polished_Mesh"][1]; r = M["Balance_Steel_Polished_Mesh"][1]["P"]; rest = mp.pose(J, at_t(.02)); gp = moved(g["P"][(g["P"][:, 1] < 4.03) & (g["P"][:, 1] > 3.89)], rest["Lever"]); u = np.array(axes["Balance"]); rim = np.hypot(*(r[(r[:, 1] > 3.89) & (r[:, 1] < 4.03)][:, [0, 2]] - u).T).max(); away = np.hypot(*(gp[:, [0, 2]] - u).T).min()
    say(0 < away - rim < .09, f"the guard point stands {away - rim:.3f} mm off the safety roller while the lever rests")
    look("the whole movement over a minute and an hour", [mp.wind_by_rotor(J, at_t(t), r) for t, r in zip([0, .031, .4, 1.7, 5.13, 13.3, 27.77, 41.1, 300.3, 1111.1, 2500.9][:4 if few else 11], [0, 7, 33, 95, -20, 180, -140, 260, 71, -333, 412])])
    look("the date from ten in the evening to two", [at_t(86400 - 7200 + k * 14400 / (8 if few else 48) + .01) for k in range(9 if few else 49)] + [at_t(86399.99), at_t(86400.01)], {"DateWheel", "DateDriver", "DateJumper", "MinuteWheel", "GmtWheel", "HourWheel", "CentreWheel", "CannonPinion", "CorrectorWheel", "SettingRocker", *STILL})
    wind = {"Rotor", *[f"Reverser{i}{x}" for i in "12" for x in ("", "Pinion", "PawlA", "PawlB")], "ReductionWheel", "RatchetWheel", "Click", "ClickSpring", "CrownWheel", "WindingPinion", "SlidingPinion", "Yoke", "SettingLever", "SettingWheel", "Stem", *STILL, "Case"}
    s = at_t(0); l = [s]
    for d in [24] * 15 + [-7, -11, -13] + [-24] * 6 + [5, 9]: s = mp.wind_by_rotor(J, s, d); l.append(s)
    look("the rotor all the way round, and back", l[::6] if few else l, wind)
    s = at_t(0); l = [s]
    for d in [3.1] * 14 + [37] * 4 + [-4.3] * 10: s = mp.turn_crown(J, s, d); l.append(s)
    look("the crown winding, and slipping back", l[::6] if few else l, wind)
    keys = {"Stem", "SlidingPinion", "WindingPinion", "Crown_Mesh", "Case_Middle_Mesh", "Case_Tops_Mesh", "SettingLever", "Yoke", "LeverJumper", "StopLever", "SettingWheel", "SettingRocker", "CorrectorWheel", "MinuteWheel", "CannonPinion", "HourWheel", "GmtWheel", "DateDriver", "DateWheel", "DateJumper", "Balance", "CrownWheel", "ThirdWheel", "SecondsWheel", "Barrel", *STILL}
    z = at_t(43200.03); a = mp.ready(J, z, 1); look("the crown pulled half out", [mp.between(J, z, a, p) for p in np.linspace(0, 1, 5 if few else 21)], keys)
    l = [a]
    for _ in range(4 if few else 44): l.append(mp.turn_crown(J, l[-1], 80 if few else 15.7))
    look("the date set on by the crown", l, keys); z = l[-1]; a = mp.ready(J, z, 2); look("the crown pulled all the way out", [mp.between(J, z, a, p) for p in np.linspace(1, 2, 5 if few else 21)], keys)
    l = [a]
    for d in [3.7] * (4 if few else 24) + [61.3] * 4 + [-11.1] * 6: l.append(mp.turn_crown(J, l[-1], d))
    look("the hands set by the crown", l, keys | {"HourHand", "MinuteHand", "GmtHand"})
    post = moved(M["StopLever_Steel_Polished_Mesh"][1]["P"], mp.pose(J, a)["StopLever"]); rim = np.hypot(*(post[:, [0, 2]] - axes["Balance"]).T).min() - 3.40; free = np.hypot(*(M["StopLever_Steel_Polished_Mesh"][1]["P"][:, [0, 2]] - axes["Balance"]).T).min() - 3.40
    say(rim < .04 and free > .2, f"with the crown out the stop lever comes to {rim:.3f} mm from the balance's rim; otherwise it keeps {free:.2f} mm off")


if __name__ == "__main__":
    paths = [a for a in sys.argv[1:] if not a.startswith("--")] or ["watch-movement.usda", "watch-movement-detail.usda"]; J = json.load(open(os.path.join(os.path.dirname(paths[0]), "movement.json")))
    seen = []
    for p in paths: seen.append(cw.check(p)); movement(p, J)
    if len(seen) == 2:
        a, b = seen; print("both files"); say(set(a) == set(b) and all(a[n][1] == b[n][1] for n in a), "same names and materials")
        d = {n: max(np.abs(a[n][2] - b[n][2]).max(), np.abs(a[n][3] - b[n][3]).max()) for n in a}; w = max(d, key=d.get); say(d[w] < .3, f"same places and sizes: within {d[w]:.3f} mm ({w})"); say(all(b[n][0] >= a[n][0] for n in a), "no mesh is coarser in the second")
    print("\nTriangles"); [print(f"  {n:36}" + "".join(f"{s[n][0]:>10,}" for s in seen)) for n in seen[0]]
    print(f"\n{cw.failed} checks failed" if cw.failed else "\nEvery check passed"); sys.exit(cw.failed > 0)
