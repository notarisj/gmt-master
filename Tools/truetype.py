"""Writes TrueType fonts, for the scripts that make the app's own."""
import math, struct

UNITS = 1000


def write_font(path, glyphs, codes, family, postscript, height, kerning=None):
    """Writes a TrueType font.

    glyphs: (advance, loops) for each, the first being the one for missing characters. A loop is a list of (x, y), or of
            (x, y, False) for the control point of a curve. It fills to its right.
    codes: which glyph each character code has.
    kerning: how much closer or further apart two glyphs are, by their numbers.
    """
    glyf, loca, metrics, boxes = b"", [0], b"", []
    for width, loops in glyphs:
        loops = [[p for p, q in zip(l, l[1:] + l[:1]) if p[:2] != q[:2]] for l in loops]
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
            data += bytes(0 if len(p) > 2 and not p[2] else 1 for p in flat) + struct.pack(f">{total}h", *dx) + struct.pack(f">{total}h", *dy)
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

    names = [(1, family), (2, "Regular"), (3, postscript), (4, family), (5, "Version 1.0"), (6, postscript)]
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
    os2 += struct.pack(">LL", 1, 0) + struct.pack(">hhHHH", 500, height, 0, 32, 1)

    tables = {
        b"OS/2": os2, b"cmap": cmap, b"glyf": glyf,
        b"head": struct.pack(">LLLLHHqqhhhhHHhhh", 0x10000, 0x10000, 0, 0x5F0F3CF5, 3, UNITS, 3_880_000_000,
                             3_880_000_000, x0, y0, x1, y1, 0, 8, 2, 1, 0),
        b"hhea": struct.pack(">LhhhHhhhhhhhhhhhH", 0x10000, ascent, descent, 0, widest, x0, 0, x1, 1, 0, 0, 0, 0, 0, 0, 0, count),
        b"hmtx": metrics, b"loca": struct.pack(f">{count + 1}L", *loca),
        b"maxp": struct.pack(">LHHHHHHHHHHHHHH", 0x10000, count, most, max(len(l) for _, l in glyphs), 0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0),
        b"name": name, b"post": struct.pack(">LlhhLLLLL", 0x30000, 0, -100, 50, 0, 0, 0, 0, 0),
    }
    if kerning:
        pairs = sorted(kerning.items())
        n = len(pairs)
        power = 2 ** int(math.log2(n))
        sub = struct.pack(">HHHH", n, power * 6, int(math.log2(power)), (n - power) * 6)
        sub += b"".join(struct.pack(">HHh", left, right, value) for (left, right), value in pairs)
        tables[b"kern"] = struct.pack(">HHHHH", 0, 1, 0, len(sub) + 6, 1) + sub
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
