#!/usr/bin/env python3
"""Generate every app icon from one master PNG. Stdlib only (+ pngquant).

    python3 tool/gen_icons.py ~/Downloads/remote-control.png

Writes Android (legacy + adaptive), iOS, macOS, Web and Windows icons.
Requires: brew install pngquant  (falls back to unquantized PNG if absent)
"""
import json
import os
import shutil
import struct
import subprocess
import sys
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BG = (218, 239, 251)  # #DAEFFB, sampled from the artwork
FILL = 1.0            # standard icons: artwork already fills the canvas
SAFE_FILL = 0.72      # adaptive / maskable: keep art inside the 66-80% safe zone


# ---------------------------------------------------------------- PNG codec
def read_png(path):
    d = Path(path).read_bytes()
    assert d[:8] == b"\x89PNG\r\n\x1a\n", "not a PNG"
    i, idat = 8, b""
    while i < len(d):
        ln, typ = struct.unpack(">I4s", d[i:i + 8])
        chunk, i = d[i + 8:i + 8 + ln], i + 12 + ln
        if typ == b"IHDR":
            w, h, bd, ct = struct.unpack(">IIBB", chunk[:10])
        elif typ == b"IDAT":
            idat += chunk
        elif typ == b"IEND":
            break
    ch = {0: 1, 2: 3, 4: 2, 6: 4}[ct]
    assert bd == 8 and ct in (2, 6), "need 8-bit RGB/RGBA master"
    raw, stride, out, prev, p = zlib.decompress(idat), w * ch, bytearray(w * h * ch), bytearray(w * ch), 0
    for y in range(h):
        f, line = raw[p], bytearray(raw[p + 1:p + 1 + stride])
        p += 1 + stride
        if f == 1:
            for x in range(ch, stride):
                line[x] = (line[x] + line[x - ch]) & 255
        elif f == 2:
            for x in range(stride):
                line[x] = (line[x] + prev[x]) & 255
        elif f == 3:
            for x in range(stride):
                a = line[x - ch] if x >= ch else 0
                line[x] = (line[x] + ((a + prev[x]) >> 1)) & 255
        elif f == 4:
            for x in range(stride):
                a = line[x - ch] if x >= ch else 0
                b = prev[x]
                c = prev[x - ch] if x >= ch else 0
                pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                line[x] = (line[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        out[y * stride:(y + 1) * stride] = line
        prev = line
    # normalize to premultiplied RGBA floats (avoids dark fringes when resampling)
    px = out
    rgba = [0.0] * (w * h * 4)
    for i in range(w * h):
        s = i * ch
        r, g, b = px[s], px[s + 1], px[s + 2]
        a = px[s + 3] / 255 if ch == 4 else 1.0
        o = i * 4
        rgba[o], rgba[o + 1], rgba[o + 2], rgba[o + 3] = r * a, g * a, b * a, a
    return w, h, rgba


def write_png(path, w, h, rgba):
    rows = bytearray()
    for y in range(h):
        rows.append(0)
        base = y * w * 4
        for x in range(w):
            o = base + x * 4
            a = rgba[o + 3]
            if a <= 0.0:
                rows += b"\0\0\0\0"
                continue
            inv = 1.0 / a if a < 1.0 else 1.0
            rows += bytes((
                min(255, max(0, round(rgba[o] * inv))),
                min(255, max(0, round(rgba[o + 1] * inv))),
                min(255, max(0, round(rgba[o + 2] * inv))),
                min(255, max(0, round(a * 255))),
            ))
    raw = zlib.compress(bytes(rows), 9)

    def chunk(typ, data):
        return struct.pack(">I", len(data)) + typ + data + struct.pack(">I", zlib.crc32(typ + data) & 0xFFFFFFFF)

    Path(path).write_bytes(
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
        + chunk(b"IDAT", raw)
        + chunk(b"IEND", b"")
    )


# --------------------------------------------------------------- resampling
def _weights(size, new):
    """Output pixel -> [(source index, weight)] using box overlap."""
    scale = size / new
    out = []
    for i in range(new):
        lo, hi = i * scale, (i + 1) * scale
        acc, s = [], int(lo)
        while s < min(size, hi):
            w = min(hi, s + 1) - max(lo, s)
            if w > 0:
                acc.append((s, w))
            s += 1
        total = sum(w for _, w in acc)
        out.append([(s, w / total) for s, w in acc])
    return out


def resize(w, h, rgba, nw, nh):
    if (w, h) == (nw, nh):
        return rgba
    wx, wy = _weights(w, nw), _weights(h, nh)
    tmp = [0.0] * (h * nw * 4)
    for y in range(h):
        sb, db = y * w * 4, y * nw * 4
        for x, ws in enumerate(wx):
            r = g = b = a = 0.0
            for sx, sw in ws:
                o = sb + sx * 4
                r += rgba[o] * sw
                g += rgba[o + 1] * sw
                b += rgba[o + 2] * sw
                a += rgba[o + 3] * sw
            o = db + x * 4
            tmp[o], tmp[o + 1], tmp[o + 2], tmp[o + 3] = r, g, b, a
    out = [0.0] * (nh * nw * 4)
    for y, ws in enumerate(wy):
        db = y * nw * 4
        for sy, sw in ws:
            sb = sy * nw * 4
            for i in range(nw * 4):
                out[db + i] += tmp[sb + i] * sw
    return out


def compose(src, size, fill, opaque):
    """Scale artwork to `fill` of the canvas and center it on BG (or keep alpha)."""
    w, h, rgba = src
    inner = max(1, round(size * fill))
    glyph = rgba if inner == w else resize(w, h, rgba, inner, inner)
    canvas = [0.0] * (size * size * 4)
    if opaque:
        for i in range(size * size):
            o = i * 4
            canvas[o], canvas[o + 1], canvas[o + 2], canvas[o + 3] = BG[0], BG[1], BG[2], 1.0
    off = (size - inner) // 2
    for y in range(inner):
        sb, db = y * inner * 4, ((y + off) * size + off) * 4
        for x in range(inner):
            s, d = sb + x * 4, db + x * 4
            a = glyph[s + 3]
            if opaque:
                inv = 1.0 - a
                canvas[d], canvas[d + 1], canvas[d + 2] = glyph[s] + BG[0] * inv, glyph[s + 1] + BG[1] * inv, glyph[s + 2] + BG[2] * inv
                canvas[d + 3] = 1.0
            else:
                canvas[d], canvas[d + 1], canvas[d + 2], canvas[d + 3] = glyph[s], glyph[s + 1], glyph[s + 2], a
    return canvas


def quantize(path):
    """pngquant when available; keep whichever file is smaller."""
    if not shutil.which("pngquant"):
        return
    tmp = path.with_suffix(".q.png")
    subprocess.run(
        ["pngquant", "--force", "--quality=70-95", "--speed", "1", "--strip", "--output", str(tmp), str(path)],
        check=False, capture_output=True,
    )
    if tmp.exists() and tmp.stat().st_size < path.stat().st_size:
        tmp.replace(path)
    elif tmp.exists():
        tmp.unlink()


def ico(path, pngs):
    """Pack existing PNGs into a Windows .ico container."""
    imgs = [(s, Path(p).read_bytes()) for s, p in pngs]
    head = struct.pack("<HHH", 0, 1, len(imgs))
    offset, entries, body = 6 + 16 * len(imgs), b"", b""
    for size, data in imgs:
        entries += struct.pack("<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32, len(data), offset + len(body))
        body += data
    Path(path).write_bytes(head + entries + body)


# ------------------------------------------------------------------ targets
def appicon_pngs(set_dir):
    """(filename, px) pairs from an Xcode/Asset Catalog Contents.json."""
    meta = json.loads((set_dir / "Contents.json").read_text())
    pairs = []
    for img in meta["images"]:
        px = round(float(img["size"].split("x")[0]) * int(img["scale"].rstrip("x")))
        pairs.append((img["filename"], px))
    return pairs


def main():
    master = Path(sys.argv[1] if len(sys.argv) > 1 else "~/Downloads/remote-control.png").expanduser()
    src = read_png(master)
    res = ROOT / "android/app/src/main/res"
    tmpdir = ROOT / ".icon-tmp"
    tmpdir.mkdir(exist_ok=True)
    written = []
    cache = {}

    def emit(dest, size, fill=FILL, opaque=True):
        key = (size, fill, opaque)
        if key not in cache:
            p = tmpdir / f"i{size}-{int(fill * 100)}-{int(opaque)}.png"
            write_png(p, size, size, compose(src, size, fill, opaque))
            quantize(p)
            cache[key] = p
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(cache[key], dest)
        written.append(dest)

    # Android: legacy full-bleed + adaptive foreground (safe zone) + background color
    for dpi, px in (("mdpi", 48), ("hdpi", 72), ("xhdpi", 96), ("xxhdpi", 144), ("xxxhdpi", 192)):
        emit(res / f"mipmap-{dpi}/ic_launcher.png", px)
    for dpi, px in (("mdpi", 108), ("hdpi", 162), ("xhdpi", 216), ("xxhdpi", 324), ("xxxhdpi", 432)):
        emit(res / f"mipmap-{dpi}/ic_launcher_foreground.png", px, SAFE_FILL, opaque=False)
    (res / "mipmap-anydpi-v26").mkdir(parents=True, exist_ok=True)
    (res / "mipmap-anydpi-v26/ic_launcher.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@color/ic_launcher_background"/>\n'
        '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
        '</adaptive-icon>\n'
    )
    (res / "values/colors.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
        f'    <color name="ic_launcher_background">#{BG[0]:02X}{BG[1]:02X}{BG[2]:02X}</color>\n'
        "</resources>\n"
    )

    # iOS + macOS
    for set_path in ("ios/Runner/Assets.xcassets/AppIcon.appiconset",
                     "macos/Runner/Assets.xcassets/AppIcon.appiconset"):
        d = ROOT / set_path
        for name, px in appicon_pngs(d):
            emit(d / name, px)

    # Web
    emit(ROOT / "web/favicon.png", 32)
    emit(ROOT / "web/icons/Icon-192.png", 192)
    emit(ROOT / "web/icons/Icon-512.png", 512)
    emit(ROOT / "web/icons/Icon-maskable-192.png", 192, SAFE_FILL)
    emit(ROOT / "web/icons/Icon-maskable-512.png", 512, SAFE_FILL)

    # Windows .ico
    ico_sizes = [16, 32, 48, 64, 128, 256]
    ico_pngs = []
    for s in ico_sizes:
        p = tmpdir / f"ico{s}.png"
        write_png(p, s, s, compose(src, s, FILL, True))
        quantize(p)
        ico_pngs.append((s, p))
    ico(ROOT / "windows/runner/resources/app_icon.ico", ico_pngs)

    shutil.rmtree(tmpdir)
    total = sum(p.stat().st_size for p in written)
    print(f"{len(written)} PNGs, {total / 1024:.1f} KB total")
    # self-check: compositing must keep the artwork (no double-background blowout)
    probe = compose(src, 256, FILL, True)
    cols = {tuple(round(probe[i + j]) for j in range(3)) for i in range(0, len(probe), 4) if probe[i + 3] == 1.0}
    for brand in (BG, (0, 70, 95)):
        assert brand in cols, f"brand color {brand} lost in compositing"
    print("ok: artwork preserved (bg + #00465F present)")

    # self-check: iOS marketing icon must be a 1024x1024 file with no alpha channel
    big = ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png"
    info = subprocess.run(["sips", "-g", "pixelWidth", "-g", "pixelHeight", "-g", "hasAlpha", str(big)],
                          capture_output=True, text=True).stdout
    assert "pixelWidth: 1024" in info and "pixelHeight: 1024" in info, info
    assert "hasAlpha: no" in info, info
    print("ok: 1024 marketing icon is opaque")


if __name__ == "__main__":
    main()