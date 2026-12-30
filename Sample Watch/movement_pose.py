"""How every part of the movement stands, from movement.json alone: a worked example to copy into an app. Needs numpy only for the springs.

    J = json.load(open("movement.json")); s = start(); s = wind_by_rotor(J, s, 40); turns = pose(J, s)

pose() gives, for each group, what to do to its points in this order:
    ("y", x, z, a)   turn by a degrees about an axis through x, z that runs along y, clockwise as seen from the front (from -Y)
    ("x", y, z, a)   turn by a degrees about the stem: y goes to y cos a + z sin a, z to z cos a - y sin a
    ("slide", d)     move by d mm towards 3 o'clock
"""
import bisect, math

frac = lambda s: (lambda a, b=1: float(a) / float(b))(*str(s).split("/"))


def start():
    """The state in the file: midnight, nothing wound or set since. t: seconds that the watch has run. hand: degrees that the minute hand was
    set by. rotor, crown: their turns so far. wound: the ratchet wheel's turn, anticlockwise. ran: the barrel's. setting: the setting wheel's
    turn. pull: the crown's position, 0 in, 1 date, 2 time. days: how often the date was set on by the crown."""
    return dict(t=0.0, hand=0.0, rotor=0.0, wound=0.0, crown=0.0, setting=0.0, pull=0.0, days=0)


def table(rows, x):
    if x <= rows[0][0]: return rows[0][1]
    if x >= rows[-1][0]: return rows[-1][1]
    i = bisect.bisect_right([r[0] for r in rows], x); (a, p), (b, q) = rows[i - 1], rows[i]; return p + (q - p) * (x - a) / ((b - a) or 1)


def escapement(J, t):
    """The balance's own angle, the lever's, and how far the escape wheel has turned."""
    B, E = J["balance"], J["escape"]; b = B["swing"] * math.cos(2 * math.pi * B["hertz"] * t); r = math.radians(b)
    q = math.degrees(math.atan2(B["pin"] * math.sin(r), B["arm"] - B["pin"] * math.cos(r))) if abs(b) < B["lift"] else math.copysign(J["lever"]["rest"], b)
    n = t * B["hertz"]; k = math.floor(n + 1e-12); return b, q, k * 360 / E["teeth"] + table(sorted(E["there"] if n - k < .5 else E["back"]), q)


def ring(J, driver):
    """The date ring's turn from the date driver's."""
    D = J["date"]; day = driver / 360; n = math.floor(day + 1e-9); past = (day - n) * 360; early = [p for p in D["push"] if p[0] < -1e-9]; at0 = next(p[1] for p in D["push"] if abs(p[0]) < 1e-9)
    creep = table(early + [[0.0, at0]], past - 360) if past > 180 else 0.0; return n * D["pitch"] + creep, creep


def pose(J, s):
    p = s["pull"]; L = J["setting"]; A = {}; b, q, wheel = escapement(J, s["t"])
    train = {k: frac(v) * wheel for k, v in J["turns_per_escape_turn"].items()}
    for k, v in J["turns_per_minute_hand_turn"].items(): train[k] = frac(v) * (train["CentreWheel"] + s["hand"])
    A.update(train); A["Balance"] = J["balance"]["swing"] - b; A["Lever"] = q - J["lever"]["rest"]
    turn, creep = ring(J, A["DateDriver"]); law = {k: table(v, p) for k, v in L["laws"].items()}; A.update({k: law[k] for k in ("SettingLever", "SettingRocker", "LeverJumper", "StopLever")})
    # winding
    for k, v in J["winding"]["turns_per_rotor_turn"].items(): A[k] = frac(v) * s["rotor"]
    for k, v in J["winding"]["turns_per_ratchet_turn"].items(): A[k] = frac(v) * s["wound"]
    A["Rotor"] = s["rotor"]; c = J["winding"]["click"]; A["Click"] = table(c, s["wound"] % c[-1][0]); A["ClickSpring"] = J["winding"]["click_spring_per_click"] * A["Click"]; w = J["winding"]["pawl"]; pawl = {}
    for i in ("1", "2"): pawl[i] = table(w, slip(J, s, i) % w[-1][0])
    # setting
    A["SettingWheel"] = s["setting"]; roll = -frac(L["corrector_per_setting_turn"]) * (s["setting"] - law["SettingRocker"]); star = law["SettingRocker"] + roll
    if abs(p - 1) < 1e-6: push = table(L["star"]["table"], (star - L["star"]["start"]) % 90); creep = push if push < J["date"]["pitch"] * .9 else 0.0; turn += push
    A["DateWheel"] = turn + s["days"] * J["date"]["pitch"]; A["DateJumper"] = -table(J["date"]["jumper"], creep)
    out = {k: [("y", *J["axes"][k], v)] for k, v in A.items()}
    out["CorrectorWheel"] = [("y", *J["axes"]["CorrectorWheel"], roll), ("y", *J["axes"]["SettingRocker"], law["SettingRocker"])]
    for i in ("1", "2"):
        for x in "AB": g = f"Reverser{i}Pawl{x}"; out[g] = [("y", *J["axes"][g], pawl[i]), *out[f"Reverser{i}Pinion"]]
    # the stem's line: the winding pinion is geared to the crown wheel, the sliding pinion sits on the stem's square
    y, z = L["stem"]; pinion = frac(J["winding"]["pinion_per_ratchet_turn"]) * s["wound"]; tooth = L["hop"][-1][0]; hop = table(L["hop"], (pinion - s["crown"]) % tooth) if p < .05 else 0.0; x = table(L["slide"], p) - hop
    out["WindingPinion"] = [("x", y, z, pinion)]; out["Stem"] = [("x", y, z, s["crown"]), ("slide", L["step"] * p)]; out["SlidingPinion"] = [("x", y, z, s["crown"]), ("slide", x)]
    out["Crown_Mesh"] = out["Stem"]; r = L["yoke_arm"]; out["Yoke"] = [("y", *J["axes"]["Yoke"], math.degrees(math.atan2(r[0] + x, r[1]) - math.atan2(r[0], r[1])))]
    return out


# ---------------------------------------------------------------- what turning things does. Each gives the new state

def slip(J, s, i):
    """How far a reverser's wheel has slipped by its pawls, clockwise from the pinion below it."""
    W = J["winding"]; return frac(W["turns_per_rotor_turn"]["Reverser" + i]) * s["rotor"] - frac(W["turns_per_ratchet_turn"][f"Reverser{i}Pinion"]) * s["wound"]


def wind_by_rotor(J, s, turn):
    """Turns the rotor by so many degrees, either way. A pawl holds only once it has reached the next tooth, so a little is lost at each change of way."""
    W = J["winding"]; p = W["pawl"][-1][0]; s = dict(s); left = turn
    while abs(left) > 1e-12:
        d = math.copysign(min(abs(left), 5.0), left); left -= d; floor = {i: p * math.floor(slip(J, s, i) / p + 1e-6) for i in "12"}; s["rotor"] += d
        for i in "12":
            short = floor[i] - slip(J, s, i)
            if short > 0: s["wound"] += short / -frac(W["turns_per_ratchet_turn"][f"Reverser{i}Pinion"])
    return s


def turn_crown(J, s, turn):
    """Turns the crown by so many degrees, + being clockwise as seen from outside, from 3 o'clock. What it does depends on how far it is pulled out."""
    s = dict(s); L = J["setting"]; W = J["winding"]; p = s["pull"]
    if p < .05:                      # winding: the slanted teeth hold one way and slip the other
        k = frac(W["pinion_per_ratchet_turn"]); tooth = L["hop"][-1][0]; floor = tooth * math.floor((k * s["wound"] - s["crown"]) / tooth + 1e-6); s["crown"] += turn; short = floor - (k * s["wound"] - s["crown"]); s["wound"] += max(0.0, short) / k
        return s
    s["crown"] += turn; s["setting"] += frac(L["setting_per_crown_turn"]) * turn
    if p > 1.95: s["hand"] += frac(L["minute_hand_per_crown_turn"]) * turn
    return s


def ready(J, s, pull):
    """The crown at another position. Teeth that come together must find each other's gaps, so the crown is turned by what that takes, as one does by feel."""
    s = dict(s); L = J["setting"]; k = frac(L["setting_per_crown_turn"]); half = frac(L["corrector_per_setting_turn"]); rock = lambda p: table(L["laws"]["SettingRocker"], p)
    if abs(s["pull"] - 1) < 1e-6 and pull != 1:       # leaving the date: finish the finger's step first
        st = L["star"]; a = rock(1) - half * (s["setting"] - rock(1)) - st["start"]; n = math.floor(a / 90); s["days"] += n - s.pop("from_star") + (1 if table(st["table"], a % 90) > J["date"]["pitch"] * .9 else 0); more = (90 * math.ceil(a / 90 - 1e-9) + st["free"] - a if a % 90 > st["free"] else 0) / -half; s["setting"] += more; s["crown"] += more / k
    if pull == 1: a = rock(1) - half * (s["setting"] - rock(1)); want = L["star"]["start"] + L["star"]["free"]; m = (want - a + 45) % 90 - 45; d = m / -half; s["from_star"] = round((a + m - want) / 90)
    elif pull == 2: m = table_minute(J, s); a = rock(2) - half * (s["setting"] - rock(2)); u = 360 / L["corrector_teeth"]; d = ((L["fit"] - m * 36 / L["corrector_teeth"] - a + u / 2) % u - u / 2) / -half
    else: d = 0.0
    s["setting"] += d; s["crown"] += d / k; s["pull"] = float(pull); return s


def between(J, a, b, p):
    """On the way from state a to b = ready(J, a, ...), with the crown at p. The corrector wheel swings in without turning, so the crown follows it a little."""
    L = J["setting"]; rock = lambda p: table(L["laws"]["SettingRocker"], p); e = b["pull"]; d = (rock(p) - rock(e)) * (1 + 1 / frac(L["corrector_per_setting_turn"]))
    if e == 2: d -= L["roll_in"] * (rock(max(p, 1.6)) - rock(2)) / frac(L["corrector_per_setting_turn"])
    return dict(b, setting=b["setting"] + d, crown=b["crown"] + d / frac(L["setting_per_crown_turn"]), pull=float(p))


def table_minute(J, s): return frac(J["turns_per_minute_hand_turn"]["MinuteWheel"]) * (frac(J["turns_per_escape_turn"]["CentreWheel"]) * escapement(J, s["t"])[2] + s["hand"])


# ---------------------------------------------------------------- the springs bend
def spring(J, name, P, amount):
    """Moves a spring's points (n x 3, mm, as in the file). Hairspring: amount is the Balance group's turn in degrees. Mainspring: its
    turns of winding since the file, (wound + the barrel's turn) / 360 with the barrel's turn as pose() gives it."""
    import numpy as np
    S = J["springs"][name]; ax = J["axes"][name]; x, z = P[:, 0] - ax[0], P[:, 2] - ax[1]; r = np.hypot(x, z); a = np.degrees(np.arctan2(z, x)); st = np.array([q["at"] for q in S["states"]]); T = np.array([q["r"] for q in S["states"]]); u = np.linspace(0, 1, T.shape[1])
    def radii(v): i = int(np.clip(np.searchsorted(st, v) - 1, 0, len(st) - 2)); f = (v - st[i]) / (st[i + 1] - st[i]); return T[i] * (1 - f) + T[i + 1] * f
    r0 = radii(0.0); w = S["way"]; n0 = S["turns"]; end = S["outer_angle"]           # the angle along it: outer end - way * 360 * turns * (1 - u)
    k = np.round((np.interp(r, r0, u) * n0 * 360 * w - (a - end + w * 360 * n0)) / 360); at = np.clip((a - end + w * 360 * n0 + 360 * k) / (w * 360 * n0), -.01, 1.01); side = r - np.interp(at, u, r0)
    n = n0 + amount * S["turns_per_unit"]; new = np.interp(at, u, radii(amount)) + side; b = np.radians(end + S["outer_turns_with"] * 0 - w * 360 * n * (1 - at)); Q = P.copy(); Q[:, 0] = ax[0] + new * np.cos(b); Q[:, 2] = ax[1] + new * np.sin(b); return Q
