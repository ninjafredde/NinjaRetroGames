"""Convert a picture to an Amiga OCS picture (IFF ILBM), the way a demo artist would set up the palette.

    python tools/img2amiga.py picture.png [-o art/title] [--mode ramps|cluster|ham6] [--colours 32]
                                          [--ramps 5] [--steps 5] [--greys 6] [--dither bayer|fs|none]
                                          [--strength 22] [--smooth 0] [--ntsc] [--frame 0]
                                          [--vibrance 0.5] [--contrast 0.2] [--grade 1] [--outline 1]

Any size: cropped to the screen's shape (4:3), scaled to 320x256 (PAL lowres; --ntsc: 320x200) and mapped to a
palette of the Amiga's 4096 colours (4 bits a channel). Exactly that size with at most 32 colours: taken as
finished pixel art, its own colours kept (snapped to 4096), no dither.

Modes:
    ramps    (default) a grey ramp from black, plus a few hue ramps found in the picture, each dark to light with its
             hue shifting along the ramp (cooler in the shadows, warmer in the light): how a pixel artist builds a
             palette by hand. Ordered dither then only steps between neighbours on a ramp.
    cluster  the colours the picture uses most (k-means, colourful pixels weighted up so small bright lights keep
             a colour): what a converter does. Best with --dither fs.
    ham6     Hold-And-Modify, 6 bitplanes: 16 palette colours, or the pixel to the left with one channel changed:
             up to 4096 colours on screen, with colour fringes along hard edges.

Writes, next to the -o name:
    .iff          IFF ILBM picture (BMHD, CMAP, CAMG for HAM, BODY packed with ByteRun1)
    _edit.png     the result at full size (palette PNG for ramps/cluster): edit it and convert it again
    _preview.png  how it looks, 2x
"""
import argparse
import os
import struct

import numpy as np
from PIL import Image

W = 320
BAYER4 = np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]) / 16.0 - 0.47


# ---------------------------------------------------------------- colour (OKLab), as in c64/tools/img2c64.py

def _oklab(rgb):
    c = rgb / 255.0
    lin = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
    lms = np.cbrt(np.maximum(lin @ np.array([[0.4122214708, 0.5363325363, 0.0514459929],
                                             [0.2119034982, 0.6806995451, 0.1073969566],
                                             [0.0883024619, 0.2817188376, 0.6299787005]]).T, 0))
    return lms @ np.array([[0.2104542553, 0.7936177850, -0.0040720468],
                           [1.9779984951, -2.4285922050, 0.4505937099],
                           [0.0259040371, 0.7827717662, -0.8086757660]]).T


def _rgb(lab):
    lms = lab @ np.array([[1.0, 0.3963377774, 0.2158037573],
                          [1.0, -0.1055613458, -0.0638541728],
                          [1.0, -0.0894841775, -1.2914855480]]).T
    lin = (lms ** 3) @ np.array([[4.0767416621, -3.3077115913, 0.2309699292],
                                 [-1.2684380046, 2.6097574011, -0.3413193965],
                                 [-0.0041960863, -0.7034186147, 1.7076147010]]).T
    lin = np.clip(lin, 0, 1)
    return 255 * np.where(lin <= 0.0031308, lin * 12.92, 1.055 * lin ** (1 / 2.4) - 0.055)


def dist2(pixels, colours):
    """Weighted squared distance, pixels (..., 3) against colours (k, 3) -> (..., k)."""
    d = pixels[..., None, :] - colours
    rmean = (pixels[..., None, 0] + colours[:, 0]) / 2
    return (2 + rmean / 256) * d[..., 0] ** 2 + 4 * d[..., 1] ** 2 + (2 + (255 - rmean) / 256) * d[..., 2] ** 2


def vibrance(rgb, amount, contrast=0.0, grade=0.0):
    """Muted colours pushed up (strong ones hardly), near-greys kept grey; contrast around the middle; grade tints a
    grey picture (cool shadows, warm lights). As img2c64.py."""
    lab = _oklab(rgb)
    if grade:
        dark = np.clip(1 - lab[..., 0] / 0.6, 0, 1)
        light = np.clip((lab[..., 0] - 0.45) / 0.45, 0, 1)
        lab[..., 1] += grade * (0.015 * dark + 0.012 * light)
        lab[..., 2] += grade * (-0.045 * dark + 0.035 * light)
    chroma = np.hypot(lab[..., 1], lab[..., 2])
    gain = 1 + amount * np.clip(1 - chroma / 0.25, 0, 1)
    gain = 1 + (gain - 1) * np.clip((chroma - 0.01) / 0.03, 0, 1)
    lab[..., 1:] *= gain[..., None]
    if contrast:
        mid = np.median(lab[..., 0])
        lab[..., 0] = np.clip(mid + (lab[..., 0] - mid) * (1 + contrast), 0, 1)
    return _rgb(lab)


def _blur(a, sigma):
    """Gaussian blur of a 2D array (square pixels)."""
    r = max(1, int(3 * sigma + 0.5))
    x = np.arange(-r, r + 1)
    g = np.exp(-x ** 2 / (2 * sigma * sigma))
    g /= g.sum()
    for axis in (0, 1):
        pad = [(r, r) if i == axis else (0, 0) for i in range(2)]
        p = np.pad(a, pad, mode="edge")
        a = sum(g[i] * np.take(p, np.arange(i, i + a.shape[axis]), axis=axis) for i in range(len(g)))
    return a


def outline(rgb, amount):
    """Ink on the dark side of edges (a difference of Gaussians on brightness), keeping a trace of the colour."""
    lum = _oklab(rgb)[..., 0]
    dog = _blur(lum, 0.7) - _blur(lum, 2.0)
    t = 0.05 / amount
    ink = np.clip((-dog - t) / t, 0, 1)
    return rgb * (1 - 0.85 * ink[..., None])


# ---------------------------------------------------------------- the picture

def crop(img, h, frame=0.0):
    """The screen's shape (4:3, the whole of the picture's short side; frame -1..1 slides it along the long side),
    scaled to 320 x h."""
    w0, h0 = img.size
    t = (min(1.0, max(-1.0, frame)) + 1) / 2
    if w0 / h0 > 4 / 3:
        nw = round(h0 * 4 / 3)
        x = int((w0 - nw) * t)
        img = img.crop((x, 0, x + nw, h0))
    else:
        nh = round(w0 * 3 / 4)
        y = int((h0 - nh) * t)
        img = img.crop((0, y, w0, y + nh))
    return img.resize((W, h), Image.LANCZOS)


def q12(rgb):
    """To the Amiga's 4096 colours: 4 bits a channel (0, 17, 34 ... 255)."""
    return np.clip(np.round(np.asarray(rgb, dtype=np.float64) / 17), 0, 15) * 17


def _sample(rgb, n=24000, seed=1):
    px = rgb.reshape(-1, 3)
    rng = np.random.default_rng(seed)
    return px[rng.choice(len(px), min(n, len(px)), replace=False)]


def _kmeans(x, k, w, iters=14, seed=1):
    """Weighted k-means (k-means++ start), the same answer for the same picture."""
    rng = np.random.default_rng(seed)
    k = min(k, len(x))
    cent = [x[rng.choice(len(x), p=w / w.sum())]]
    for _ in range(k - 1):
        d = np.min(((x[:, None] - np.array(cent)[None]) ** 2).sum(-1), 1) * w
        if d.sum() <= 0:
            break
        cent.append(x[rng.choice(len(x), p=d / d.sum())])
    cent = np.array(cent)
    for _ in range(iters):
        idx = ((x[:, None] - cent[None]) ** 2).sum(-1).argmin(1)
        for j in range(len(cent)):
            m = idx == j
            if m.any():
                cent[j] = (x[m] * w[m, None]).sum(0) / w[m].sum()
    idx = ((x[:, None] - cent[None]) ** 2).sum(-1).argmin(1)
    return cent, idx


def _unique(pal):
    """Distinct colours, in first-seen order (the ramps stay together)."""
    _, first = np.unique(pal, axis=0, return_index=True)
    return pal[np.sort(first)]


def palette_cluster(rgb, n=32):
    lab = _oklab(_sample(rgb))
    chroma = np.hypot(lab[:, 1], lab[:, 2])
    cent, _ = _kmeans(lab, n, 1 + 6 * np.clip(chroma / 0.12, 0, 1))
    pal = _unique(q12(_rgb(cent)))
    return pal[np.argsort(_oklab(pal)[:, 0])]  # dark to light


BLUE, YELLOW = np.arctan2(-0.31, -0.03), np.arctan2(0.2, 0.0)  # OKLab hue angles the ramps lean towards


def _toward(h, target, amount):
    d = (target - h + np.pi) % (2 * np.pi) - np.pi
    return h + np.clip(d, -1, 1) * amount


def palette_ramps(rgb, ramps=5, steps=5, greys=6, n=32):
    """A grey ramp from black to the picture's brightest neutral, and `ramps` hue ramps of `steps` colours each,
    dark to light. Along a ramp the hue leans to blue in the shadows and to yellow in the light, and the colour is
    strongest in the middle: the hand-built ramps of 1980s/90s pixel art."""
    ramps = max(0, min(ramps, (n - greys) // max(1, steps)))
    lab = _oklab(_sample(rgb))
    chroma = np.hypot(lab[:, 1], lab[:, 2])
    pal = []
    top = min(0.99, np.quantile(lab[:, 0], 0.995) + 0.03)
    grey = lab[chroma < 0.03]  # the picture's own neutral tint (a warm or a cool grey), never stronger than it
    tint = np.median(grey[:, 1:], 0) if len(grey) > 50 else np.zeros(2)
    for t in np.linspace(0, 1, greys):
        pal.append([top * t, *(tint * (t > 0))])  # the first one is black
    col = lab[chroma > 0.045]
    if len(col) < 50:
        col = lab[np.argsort(-chroma)[:500]]
    if ramps:
        c = np.hypot(col[:, 1], col[:, 2])
        unit = np.c_[col[:, 1:] / np.maximum(c, 1e-6)[:, None], np.zeros(len(col))]
        _, idx = _kmeans(unit, ramps, c)
        for j in range(ramps):
            mem = col[idx == j]
            if not len(mem):
                continue
            hue = np.arctan2(np.median(mem[:, 2]), np.median(mem[:, 1]))
            cmax = np.quantile(np.hypot(mem[:, 1], mem[:, 2]), 0.85)
            lo, hi = np.quantile(mem[:, 0], [0.03, 0.99])
            lo, hi = lo * 0.7, min(0.97, hi + 0.05)
            for t in np.linspace(0, 1, steps):
                h = _toward(hue, BLUE, 0.18 * (1 - 2 * t)) if t < 0.5 else _toward(hue, YELLOW, 0.15 * (2 * t - 1))
                cc = cmax * (0.5 + 0.5 * np.sin(np.pi * (0.1 + 0.8 * t)))  # strongest mid-ramp, never above the picture
                pal.append([lo + t * (hi - lo), cc * np.cos(h), cc * np.sin(h)])
    return _unique(q12(_rgb(np.array(pal))))[:n]


def nearest(rgb, pal):
    return dist2(rgb, pal).argmin(-1)


def map_palette(rgb, pal, dither, strength):
    """Indices into pal: ordered (Bayer), Floyd-Steinberg or none."""
    h = rgb.shape[0]
    if dither == "bayer":
        ys, xs = np.mgrid[0:h, 0:W]
        return nearest(rgb + (BAYER4[ys % 4, xs % 4] * strength)[..., None], pal)
    if dither == "fs":
        pimg = Image.new("P", (1, 1))
        flat = pal.astype(np.uint8).ravel().tolist()
        pimg.putpalette(flat + flat[:3] * (256 - len(pal)))
        q = Image.fromarray(rgb.clip(0, 255).astype(np.uint8)).quantize(palette=pimg, dither=Image.Dither.FLOYDSTEINBERG)
        return np.minimum(np.asarray(q, dtype=np.int64), len(pal) - 1)
    return nearest(rgb, pal)


def ham16(pal):
    """A HAM base palette: exactly 16 colours (padded with the last one)."""
    return np.vstack([pal, np.repeat(pal[-1:], 16 - len(pal), 0)])[:16]


def ham6(rgb, pal16):
    """(codes, colours): per pixel a 6-bit HAM code (00 iiii palette, 01 bbbb blue, 10 rrrr red, 11 gggg green) and
    the colour the screen shows. Greedy along each line, all lines at once; a line starts from colour 0."""
    h = rgb.shape[0]
    pal16 = ham16(pal16)
    codes = np.zeros((h, W), dtype=np.uint8)
    out = np.zeros((h, W, 3))
    prev = np.repeat(pal16[:1], h, 0)
    weight = np.array([3.0, 4.0, 2.0])
    for x in range(W):
        t = rgb[:, x]
        cands = [np.repeat(pal16[None], h, 0)]
        for ch in range(3):
            m = prev.copy()
            m[:, ch] = q12(t[:, ch])
            cands.append(m[:, None])
        cands = np.concatenate(cands, 1)                                    # (h, 19, 3): 16 palette, R, G, B
        best = (((cands - t[:, None]) ** 2) * weight).sum(-1).argmin(1)
        prev = cands[np.arange(h), best]
        out[:, x] = prev
        nib = (prev / 17).round().astype(np.uint8)
        codes[:, x] = np.where(best < 16, best,
                               np.select([best == 16, best == 17, best == 18],
                                         [0x20 | nib[:, 0], 0x30 | nib[:, 1], 0x10 | nib[:, 2]]))
    return codes, out


# ---------------------------------------------------------------- IFF ILBM

def _byterun1(row: bytes) -> bytes:
    """ByteRun1 (PackBits): runs of 3 or more as a repeat, the rest as literals."""
    out, i, n = bytearray(), 0, len(row)
    while i < n:
        j = i
        while j + 1 < n and row[j + 1] == row[i] and j - i < 127:
            j += 1
        if j - i >= 2:
            out += bytes([(257 - (j - i + 1)) & 0xFF, row[i]])
            i = j + 1
            continue
        k = i
        while k < n and k - i < 128 and not (k + 2 < n and row[k] == row[k + 1] == row[k + 2]):
            k += 1
        out += bytes([k - i - 1]) + row[i:k]
        i = k
    return bytes(out)


def _chunk(cid: bytes, data: bytes) -> bytes:
    return cid + struct.pack(">I", len(data)) + data + (b"\0" if len(data) % 2 else b"")


def ilbm(codes: np.ndarray, cmap: np.ndarray, planes: int, ham: bool = False) -> bytes:
    """An IFF ILBM file: codes (h, 320) of `planes` bits, cmap (n, 3) of 0..255 multiples of 17."""
    h, w = codes.shape
    aspect = (16, 15) if h == 256 else (5, 6)  # PAL / NTSC lowres pixel shape on a 4:3 screen
    bmhd = struct.pack(">HHhhBBBBHBBhh", w, h, 0, 0, planes, 0, 1, 0, 0, *aspect, w, h)
    cm = q12(cmap).astype(np.uint8)
    cm = np.vstack([cm, np.zeros((max(0, (1 << planes if not ham else 16) - len(cm)), 3), np.uint8)])
    body = bytearray()
    bits = np.unpackbits(codes[..., None].astype(np.uint8), axis=-1)[..., ::-1]   # bit p of each pixel
    for y in range(h):
        for p in range(planes):
            body += _byterun1(np.packbits(bits[y, :, p]).tobytes())
    form = b"ILBM" + _chunk(b"BMHD", bmhd) + _chunk(b"CMAP", cm.tobytes())
    form += _chunk(b"CAMG", struct.pack(">I", 0x800 if ham else 0)) + _chunk(b"BODY", bytes(body))
    return b"FORM" + struct.pack(">I", len(form)) + form


def read_ilbm(data: bytes):
    """(codes, cmap, ham) back from an ILBM this tool wrote (for checking it)."""
    assert data[:4] == b"FORM" and data[8:12] == b"ILBM"
    i, ch = 12, {}
    while i < len(data):
        cid, n = data[i:i + 4], struct.unpack(">I", data[i + 4:i + 8])[0]
        ch[cid] = data[i + 8:i + 8 + n]
        i += 8 + n + n % 2
    w, h, _, _, planes, _, comp = struct.unpack(">HHhhBBB", ch[b"BMHD"][:11])
    body, pos, rows = ch[b"BODY"], 0, []
    rb = (w + 15) // 16 * 2
    for _ in range(h * planes):
        row = bytearray()
        while len(row) < rb:
            c = body[pos]; pos += 1
            if not comp:
                row += body[pos - 1:pos - 1 + rb]; pos += rb - 1; break
            if c < 128:
                row += body[pos:pos + c + 1]; pos += c + 1
            elif c > 128:
                row += bytes([body[pos]]) * (257 - c); pos += 1
        rows.append(np.unpackbits(np.frombuffer(bytes(row), np.uint8))[:w])
    bits = np.array(rows).reshape(h, planes, w)
    codes = sum(bits[:, p].astype(np.int64) << p for p in range(planes))
    ham = struct.unpack(">I", ch.get(b"CAMG", b"\0\0\0\0"))[0] & 0x800
    return codes, np.frombuffer(ch[b"CMAP"], np.uint8).reshape(-1, 3), bool(ham)


# ---------------------------------------------------------------- all of it

def convert(img, mode="ramps", colours=32, ramps=5, steps=5, greys=6, dither="bayer", strength=22.0, smooth=0.0,
            h=256, frame=0.0, vibrance_=0.0, contrast=0.0, grade=0.0, outline_=0.0):
    """{iff: bytes, shown: (h, 320, 3) the screen's colours, edit: PIL image, palette: (n, 3), mode, pixel_art}."""
    own = img.mode == "P" and img.size == (W, h) and len(img.getpalette() or []) // 3 <= 32
    img = img.convert("RGB") if not own else img
    pixel_art = own or (img.size == (W, h) and len(img.getcolors(1 << 16) or [0] * 99) <= 32)
    if own and mode != "ham6":  # a palette picture (an _edit.png): its palette as it is, entries and order
        pal = q12(np.array(img.getpalette()).reshape(-1, 3))
        idx = np.asarray(img, dtype=np.int64)
    elif pixel_art and mode != "ham6":
        rgb = q12(np.asarray(img, dtype=np.float64))
        pal = _unique(rgb.reshape(-1, 3))
        idx = nearest(rgb, pal)
    else:
        img = img.convert("RGB")
        rgb = np.asarray(img if img.size == (W, h) else crop(img, h, frame), dtype=np.float64)
        if vibrance_ or contrast or grade:
            rgb = vibrance(rgb, vibrance_, contrast, grade)
        if outline_:
            rgb = outline(rgb, outline_)
        if smooth:
            rgb = np.stack([_blur(rgb[..., c], smooth) for c in range(3)], -1)
        if mode == "ham6":
            pal16 = ham16(palette_cluster(rgb, 16))
            codes, shown = ham6(rgb, pal16)
            return {"iff": ilbm(codes, pal16, 6, ham=True), "shown": shown, "palette": pal16, "mode": mode,
                    "edit": Image.fromarray(shown.astype(np.uint8)), "pixel_art": False}
        pal = palette_cluster(rgb, colours) if mode == "cluster" else palette_ramps(rgb, ramps, steps, greys, colours)
        idx = map_palette(rgb, pal, dither, strength)
    planes = max(1, int(np.ceil(np.log2(max(2, len(pal))))))
    edit = Image.fromarray(idx.astype(np.uint8), "P")
    flat = pal.astype(np.uint8).ravel().tolist()
    edit.putpalette(flat)  # exactly the picture's colours: converting the edit again keeps them, in order
    return {"iff": ilbm(idx, pal, planes), "shown": pal[idx], "palette": pal, "mode": mode, "edit": edit,
            "pixel_art": pixel_art}


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("image")
    ap.add_argument("-o", "--out", help="output name without extension (default: next to the image)")
    ap.add_argument("--mode", choices=["ramps", "cluster", "ham6"], default="ramps")
    ap.add_argument("--colours", type=int, default=32, help="palette size, 2-32 (ramps, cluster)")
    ap.add_argument("--ramps", type=int, default=5, help="hue ramps beside the grey one (ramps mode)")
    ap.add_argument("--steps", type=int, default=5, help="colours in each hue ramp (ramps mode)")
    ap.add_argument("--greys", type=int, default=6, help="colours in the grey ramp, black first (ramps mode)")
    ap.add_argument("--dither", choices=["bayer", "fs", "none"], default="bayer")
    ap.add_argument("--strength", type=float, default=22, help="bayer dither strength (default 22)")
    ap.add_argument("--smooth", type=float, default=0, help="blur before mapping, for clean flat areas with --dither none (e.g. 0.8)")
    ap.add_argument("--ntsc", action="store_true", help="320x200 instead of PAL's 320x256")
    ap.add_argument("--frame", type=float, default=0, help="where the 4:3 screen sits on a picture of another shape, -1..1")
    ap.add_argument("--vibrance", type=float, default=0, help="push muted colours first (e.g. 0.5; 0 = off)")
    ap.add_argument("--contrast", type=float, default=0, help="steepen brightness around the middle (0 = off)")
    ap.add_argument("--grade", type=float, default=0, help="tint a grey picture: cool shadows, warm lights (0 = off)")
    ap.add_argument("--outline", type=float, default=0, help="ink lines on the dark side of edges (1, 2; 0 = off)")
    a = ap.parse_args()

    out = a.out or os.path.splitext(a.image)[0]
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    h = 200 if a.ntsc else 256
    r = convert(Image.open(a.image), a.mode, max(2, min(32, a.colours)), a.ramps, a.steps, a.greys, a.dither,
                a.strength, a.smooth, h, a.frame, a.vibrance, a.contrast, a.grade, a.outline)
    with open(out + ".iff", "wb") as f:
        f.write(r["iff"])
    r["edit"].save(out + "_edit.png")
    Image.fromarray(r["shown"].astype(np.uint8)).resize((W * 2, h * 2), Image.NEAREST).save(out + "_preview.png")
    kind = "pixel art, its own colours" if r["pixel_art"] else f"{r['mode']}, {len(r['palette'])} colours"
    print(f"{a.image}: {kind} -> {out}.iff ({len(r['iff'])} bytes)")


if __name__ == "__main__":
    main()
