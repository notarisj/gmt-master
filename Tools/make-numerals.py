#!/usr/bin/env python3
"""Makes "Watch Numerals.ttf" from the date wheel of the watch model, so the clock uses the watch's own digits.

Usage: usdcat rolex_new.usdz -o rolex_new.usda && make-numerals.py rolex_new.usda "Watch Numerals.ttf"

Digits and spacing come from the numbers 20 to 29 on the wheel. The watch has no colon or full stop; those are drawn
here, with dots as wide as a digit's stem.
"""
import math, re, struct, sys
from collections import defaultdict

UNITS, HEIGHT = 1000, 700
FAMILY, POSTSCRIPT = "Watch Numerals", "WatchNumerals-Regular"


def numbers(text, kind=float):
    return [kind(n) for n in re.findall(r"-?\d+(?:\.\d+)?(?:e-?\d+)?", text.split("=", 1)[1])]


def read_wheel(path):
    points = counts = indices = ink = None
    inside = subset = None
    for line in open(path):
        prim = re.match(r'\s*def (\w+) "([^"]+)"', line)
        if prim:
            if prim[1] == "GeomSubset":
                subset = prim[2]
            else:
                inside, subset = prim[1] == "Mesh" and prim[2] == "DateWheel_Mesh", None
            continue
        if not inside:
            continue
        text = line.strip()
        if text.startswith("point3f[] points"): points = numbers(text)
        elif text.startswith("int[] faceVertexCounts"): counts = numbers(text, int)
        elif text.startswith("int[] faceVertexIndices"): indices = numbers(text, int)
        elif text.startswith("int[] indices") and subset == "DateWheel_Ink": ink = set(numbers(text, int))
    faces, at = [], 0
    for n, count in enumerate(counts):
        if n in ink:
            faces.append(indices[at:at + count])
        at += count
    # The digits are solid; keep only their front faces, the ones nearest the crystal.
    depth = lambda i: points[i * 3 + 1]
    front = min(depth(i) for face in faces for i in face)
    faces = [face for face in faces if all(abs(depth(i) - front) < 1e-6 for i in face)]
    return [(points[i], points[i + 2]) for i in range(0, len(points), 3)], faces


def number_outlines(points, faces, number):
    """The digits of one number, left to right, each a list of closed loops, turned upright as in the date window."""
    a = -(number - 1) / 31 * 2 * math.pi
    def vertex(i):
        x, y = points[i]
        p = (round(x * math.cos(a) - y * math.sin(a), 8), round(x * math.sin(a) + y * math.cos(a), 8))
        return p
    edges, parent = {}, {}
    def find(p):
        parent.setdefault(p, p)
        while parent[p] != p:
            parent[p] = parent[parent[p]]
            p = parent[p]
        return p
    for face in faces:
        loop = [vertex(i) for i in face]
        if not all(x > 0.007 and abs(y) < 0.00095 for x, y in loop):
            continue
        for p, q in zip(loop, loop[1:] + loop[:1]):
            if p == q: continue
            parent[find(p)] = find(q)
            if (q, p) in edges: del edges[(q, p)]
            else: edges[(p, q)] = True
    following = defaultdict(list)
    for p, q in edges: following[p].append(q)
    digits = defaultdict(list)
    while following:
        start = p = next(iter(following))
        loop = []
        while True:
            loop.append(p)
            q = following[p].pop()
            if not following[p]: del following[p]
            p = q
            if p == start: break
            if p not in following: raise SystemExit(f"open outline in {number}")
        digits[find(start)].append(loop)
    # Neighbouring numbers leave slivers at the edge; digits are the two tall shapes.
    def box(loops):
        xs, ys = [p[0] for l in loops for p in l], [p[1] for l in loops for p in l]
        return min(xs), min(ys), max(xs), max(ys)
    tall = [d for d in digits.values() if box(d)[3] - box(d)[1] > 0.0008]
    return sorted(tall, key=lambda d: box(d)[0]), box


def area(loop):
    return sum(p[0] * q[1] - q[0] * p[1] for p, q in zip(loop, loop[1:] + loop[:1])) / 2


def main(source, target):
    points, faces = read_wheel(source)
    pairs = {}
    for d in range(10):
        found, box = number_outlines(points, faces, 20 + d)
        assert len(found) == 2, f"{20 + d}: {len(found)} digits"
        pairs[d] = found
    one = box(pairs[1][1])
    scale = HEIGHT / (one[3] - one[1])
    advance = box(pairs[2][1])[0] - box(pairs[2][0])[0]
    # Centre the widest digit in its cell; the rest keep their place relative to it, as on the wheel.
    offset = {d: box(pairs[d][1])[0] - box(pairs[d][0])[0] - advance for d in pairs}
    right = max(offset[d] + box(pairs[d][1])[2] - box(pairs[d][1])[0] for d in pairs)
    bearing = (advance - (right - min(offset.values()))) / 2 - min(offset.values())

    glyphs = [(500, []), (260, [])]
    for d in range(10):
        left = box(pairs[d][1])[0]
        loops = []
        for loop in pairs[d][1]:
            loops.append([(round((x - left + offset[d] + bearing) * scale), round((y - one[1]) * scale)) for x, y in loop])
        # TrueType fills to the right of the outline: outer loops clockwise, holes the other way.
        if area(max(loops, key=lambda l: abs(area(l)))) > 0:
            loops = [l[::-1] for l in loops]
        glyphs.append((round(advance * scale), loops))

    ones = glyphs[2 + 1][1][0]
    level = HEIGHT * 0.4
    crossings = [p[0] for p, q in zip(ones, ones[1:] + ones[:1]) if (p[1] - level) * (q[1] - level) <= 0]
    dot = max(crossings) - min(crossings)
    def disc(y):
        return [(round(dot * 0.95 - dot / 2 * math.cos(t * math.pi / 32)), round(y + dot / 2 * math.sin(t * math.pi / 32)))
                for t in range(64)]
    glyphs.append((round(dot * 1.9), [disc(HEIGHT * 0.20), disc(HEIGHT * 0.74)]))
    glyphs.append((round(dot * 1.9), [disc(dot / 2)]))
    codes = {32: 1, 58: 12, 46: 13, **{48 + d: 2 + d for d in range(10)}}
    write_font(target, glyphs, codes)
    print(f"advance {round(advance * scale)}, dot {round(dot)}, points {[sum(map(len, l)) for _, l in glyphs]}")


def write_font(path, glyphs, codes):
    glyf, loca, metrics, boxes = b"", [0], b"", []
    for width, loops in glyphs:
        loops = [[p for p, q in zip(l, l[1:] + l[:1]) if p != q] for l in loops]
        data, lsb = b"", 0
        if loops:
            flat = [p for l in loops for p in l]
            xs, ys = [p[0] for p in flat], [p[1] for p in flat]
            bounds = (min(xs), min(ys), max(xs), max(ys))
            boxes.append(bounds)
            lsb = bounds[0]
            ends, total = [], 0
            for l in loops:
                total += len(l)
                ends.append(total - 1)
            dx = [b - a for a, b in zip([0] + xs, xs)]
            dy = [b - a for a, b in zip([0] + ys, ys)]
            data = struct.pack(">h4h", len(loops), *bounds) + struct.pack(f">{len(ends)}HH", *ends, 0)
            data += b"\x01" * total + struct.pack(f">{total}h", *dx) + struct.pack(f">{total}h", *dy)
            data += b"\0" * (-len(data) % 4)
        glyf += data
        loca.append(len(glyf))
        metrics += struct.pack(">Hh", width, lsb)
    x0, y0 = min(b[0] for b in boxes), min(b[1] for b in boxes)
    x1, y1 = max(b[2] for b in boxes), max(b[3] for b in boxes)
    count, widest = len(glyphs), max(w for w, _ in glyphs)
    most = max(sum(map(len, l)) for _, l in glyphs)
    ascent, descent = 950, -250

    ordered = sorted(codes)
    segments = [(c, c, codes[c] - c) for c in ordered] + [(0xFFFF, 0xFFFF, 1)]
    n = len(segments)
    power = 2 ** int(math.log2(n))
    sub = struct.pack(">HHHH", n * 2, power * 2, int(math.log2(power)), n * 2 - power * 2)
    sub += b"".join(struct.pack(">H", s[1]) for s in segments) + b"\0\0"
    sub += b"".join(struct.pack(">H", s[0]) for s in segments)
    sub += b"".join(struct.pack(">H", s[2] & 0xFFFF) for s in segments) + b"\0\0" * n
    cmap = struct.pack(">HHHHL", 0, 1, 3, 1, 12) + struct.pack(">HHH", 4, len(sub) + 6, 0) + sub

    names = [(1, FAMILY), (2, "Regular"), (3, POSTSCRIPT), (4, FAMILY), (5, "Version 1.0"), (6, POSTSCRIPT)]
    records, strings = b"", b""
    for key, value in names:
        text = value.encode("utf-16-be")
        records += struct.pack(">6H", 3, 1, 0x409, key, len(text), len(strings))
        strings += text
    name = struct.pack(">HHH", 0, len(names), 6 + len(records)) + records + strings

    average = sum(w for w, _ in glyphs) // count
    os2 = struct.pack(">HhHHH", 4, average, 700, 5, 0) + struct.pack(">10h", 650, 600, 0, 75, 650, 600, 0, 350, 50, 300)
    os2 += struct.pack(">h", 0) + b"\0" * 10 + struct.pack(">4L", 1, 0, 0, 0) + b"NONE"
    os2 += struct.pack(">HHH", 0x40, ordered[0], ordered[-1]) + struct.pack(">hhhHH", ascent, descent, 0, ascent, -descent)
    os2 += struct.pack(">LL", 1, 0) + struct.pack(">hhHHH", 500, HEIGHT, 0, 32, 1)

    tables = {
        b"OS/2": os2, b"cmap": cmap, b"glyf": glyf,
        b"head": struct.pack(">LLLLHHqqhhhhHHhhh", 0x10000, 0x10000, 0, 0x5F0F3CF5, 3, UNITS, 3_880_000_000,
                             3_880_000_000, x0, y0, x1, y1, 0, 8, 2, 1, 0),
        b"hhea": struct.pack(">LhhhHhhhhhhhhhhhH", 0x10000, ascent, descent, 0, widest, x0, 0, x1, 1, 0, 0, 0, 0, 0, 0, 0, count),
        b"hmtx": metrics, b"loca": struct.pack(f">{count + 1}L", *loca),
        b"maxp": struct.pack(">LHHHHHHHHHHHHHH", 0x10000, count, most, max(len(l) for _, l in glyphs), 0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0),
        b"name": name, b"post": struct.pack(">LlhhLLLLL", 0x30000, 0, -100, 50, 0, 0, 0, 0, 0),
    }
    def checksum(data):
        data += b"\0" * (-len(data) % 4)
        return sum(struct.unpack(f">{len(data) // 4}L", data)) & 0xFFFFFFFF
    power = 2 ** int(math.log2(len(tables)))
    header = struct.pack(">LHHHH", 0x10000, len(tables), power * 16, int(math.log2(power)), (len(tables) - power) * 16)
    body, at, head_at = b"", 12 + 16 * len(tables), 0
    for tag in sorted(tables):
        data = tables[tag]
        if tag == b"head": head_at = at + len(body)
        header += tag + struct.pack(">LLL", checksum(data), at + len(body), len(data))
        body += data + b"\0" * (-len(data) % 4)
    font = bytearray(header + body)
    font[head_at + 8:head_at + 12] = struct.pack(">L", (0xB1B0AFBA - checksum(bytes(font))) & 0xFFFFFFFF)
    open(path, "wb").write(font)


main(*sys.argv[1:3])
