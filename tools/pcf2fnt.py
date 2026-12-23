"""Converts X11 bitmap fonts (.pcf.gz) to Windows 2.0 .FNT files, the fonts
the port uses when there are no Windows 3.1 font files.

usage: pcf2fnt.py in.pcf.gz out.fnt "Face name" points weight pitch_family height ascent
"""
import gzip, struct, sys


def read_pcf(path):
    d = gzip.open(path).read()
    n = struct.unpack_from("<I", d, 4)[0]
    t = {}
    for i in range(n):
        ty, fmt, size, off = struct.unpack_from("<4I", d, 8 + 16 * i)
        t[ty] = (fmt, off)

    def en(fmt):
        return ">" if fmt & 4 else "<"

    fmt, off = t[4]                       # metrics
    e = en(struct.unpack_from("<I", d, off)[0])
    f = struct.unpack_from("<I", d, off)[0]
    met = []
    if f & 0x100:
        c = struct.unpack_from(e + "H", d, off + 4)[0]
        for i in range(c):
            met.append([b - 0x80 for b in d[off + 6 + 5 * i:off + 11 + 5 * i]])
    else:
        c = struct.unpack_from(e + "I", d, off + 4)[0]
        for i in range(c):
            met.append(list(struct.unpack_from(e + "5h", d, off + 8 + 12 * i)))
    fmt, off = t[8]                       # bitmaps
    f = struct.unpack_from("<I", d, off)[0]
    e = en(f)
    pad = 1 << (f & 3)
    c = struct.unpack_from(e + "I", d, off + 4)[0]
    offs = struct.unpack_from(e + "%dI" % c, d, off + 8)
    data = off + 8 + 4 * c + 16
    msb = bool(f & 8)
    scan = 1 << ((f >> 4) & 3)
    glyphs = []
    for i, m in enumerate(met):
        l, r, w, asc, desc = m
        gw, gh = r - l, asc + desc
        stride = ((gw + 7) // 8 + pad - 1) // pad * pad
        rows = []
        for y in range(gh):
            raw = d[data + offs[i] + y * stride:data + offs[i] + (y + 1) * stride]
            if (not (f & 4)) == msb and scan > 1:   # byte order differs from bit order
                raw = b"".join(raw[k:k + scan][::-1] for k in range(0, len(raw), scan))
            rows.append([(raw[x >> 3] >> ((7 - (x & 7)) if msb else (x & 7))) & 1 for x in range(gw)])
        glyphs.append((l, w, asc, rows))
    fmt, off = t[32]                      # encodings
    e = en(struct.unpack_from("<I", d, off)[0])
    c0, c1, r0, r1, dflt = struct.unpack_from(e + "5H", d, off + 4)
    enc = {}
    for r in range(r0, r1 + 1):
        for c in range(c0, c1 + 1):
            g = struct.unpack_from(e + "H", d, off + 14 + 2 * ((r - r0) * (c1 - c0 + 1) + c - c0))[0]
            if g != 0xFFFF:
                enc[r * 256 + c] = g
    return glyphs, enc


def main():
    src, dst, face, points, weight, pf, height, ascent = sys.argv[1:9]
    points, weight, pf, height, ascent = int(points), int(weight), int(pf, 0), int(height), int(ascent)
    glyphs, enc = read_pcf(src)
    first, last = 32, 255
    table, bits = b"", b""
    base = 118 + 4 * (last - first + 2)
    widths = []
    for ch in range(first, last + 1):
        # the typographic quotes and dashes of Windows' code page
        sub = {0x91: 0x27, 0x92: 0x27, 0x93: 0x22, 0x94: 0x22, 0x96: 0x2D, 0x97: 0x2D}.get(ch, ch)
        l, w, asc, rows = glyphs[enc.get(sub, enc[0x2E])]
        w = max(w, 1)
        widths.append(w)
        px = [[0] * w for _ in range(height)]
        for y, row in enumerate(rows):
            for x, v in enumerate(row):
                yy, xx = ascent - asc + y, l + x
                if v and 0 <= yy < height and 0 <= xx < w:
                    px[yy][xx] = 1
        table += struct.pack("<HH", w, base + len(bits))
        for c in range((w + 7) // 8):
            for y in range(height):
                b = 0
                for k in range(8):
                    if c * 8 + k < w and px[y][c * 8 + k]:
                        b |= 0x80 >> k
                bits += bytes([b])
    table += struct.pack("<HH", 8, base)
    name = base + len(bits)
    fixed = min(widths) == max(widths)
    avg = widths[ord("x") - first]
    size = name + len(face) + 1
    h = struct.pack("<HI60sH", 0x200, size, b"Free X11 bitmap font; see NOTICE", 0)
    h += struct.pack("<HHHHHH", points, 96, 96, ascent, max(height - points * 96 // 72, 0), 0)
    h += struct.pack("<BBBHB", 0, 0, 0, weight, 0)
    h += struct.pack("<HHBHH", widths[0] if fixed else 0, height, pf, avg, max(widths))
    h += struct.pack("<BBBB", first, last, 0x2E - first, 0)
    h += struct.pack("<HIIII", 0, 0, name, 0, base)
    h += b"\0"
    assert len(h) == 118, len(h)
    open(dst, "wb").write(h + table + bits + face.encode() + b"\0")
    print(dst, "avg", avg, "max", max(widths))


main()
