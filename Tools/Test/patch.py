"""Writes the full duration into moov, as YouTube's files have it (that is why AVPlayer shows double)."""
import struct, sys
p, sec = sys.argv[1], int(sys.argv[2]); d = bytearray(open(p, "rb").read())
def walk(a, b, depth=0):
    while a + 8 <= b:
        n, k = struct.unpack(">I4s", d[a:a + 8])
        if depth < 1 or k in (b"trak", b"mdia", b"mvhd", b"mdhd", b"tkhd"): print("  " * depth + k.decode(), n) if k not in (b"moof", b"mdat") else None
        if k in (b"moov", b"trak", b"mdia"): walk(a + 8, a + n, depth + 1)
        if k in (b"mvhd", b"mdhd"):
            assert d[a + 8] == 0; ts = struct.unpack(">I", d[a + 20:a + 24])[0]
            if k == b"mvhd": walk.ts = ts
            d[a + 24:a + 28] = struct.pack(">I", sec * ts)
        if k == b"tkhd": assert d[a + 8] == 0; d[a + 28:a + 32] = struct.pack(">I", sec * walk.ts)
        a += n
walk(0, len(d)); open(p, "wb").write(d)
