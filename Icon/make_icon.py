#!/usr/bin/env python3
"""Draws the Tomster Commander icon as 64x64 pixel art and writes Icon/icon_1024.png (no dependencies).
Style: black tile, two angry swooping eyes (white strokes, red pupils). Personal use."""
import math, struct, zlib, os

N = 64
def hexc(h): h = h.lstrip('#'); return (int(h[0:2],16), int(h[2:4],16), int(h[4:6],16), 255)
BLACK = hexc('000000'); BEZEL = hexc('4a4a4a'); BEZEL2 = hexc('1c1c1c'); SHADOW = hexc('2a2a2a')
WHITE = hexc('f7f7f2'); RED = hexc('e8242a'); RED_D = hexc('a8141a')

# design coordinates (reference-image space) -> 64 grid
K = 0.088
def G(p): return (10.2 + (p[0] - 45) * K, 18.6 + (p[1] - 350) * K)

def spline(pts, per=30):
    P = [pts[0]] + pts + [pts[-1]]
    out = []
    for i in range(1, len(P) - 2):
        p0, p1, p2, p3 = P[i-1], P[i], P[i+1], P[i+2]
        for k in range(per):
            t = k / per; t2, t3 = t * t, t * t * t
            out.append(tuple(0.5 * ((2 * p1[j]) + (-p0[j] + p2[j]) * t + (2*p0[j] - 5*p1[j] + 4*p2[j] - p3[j]) * t2
                                    + (-p0[j] + 3*p1[j] - 3*p2[j] + p3[j]) * t3) for j in (0, 1)))
    out.append(pts[-1])
    return out

def stroke(pts, wmax, w0=0.45, taper_end=True, power=0.7):
    """Disc-sweep along a spline; width tapers from w0 up to wmax and back."""
    wmax *= 0.82; w0 *= 0.9
    S = spline([G(p) for p in pts])
    cells = {}
    n = len(S)
    for i, (sx, sy) in enumerate(S):
        t = i / (n - 1)
        shape = math.sin(math.pi * t) ** power if taper_end else math.sin(math.pi * min(1, t * 0.5 + 0.0)) ** power
        r = (w0 + (wmax - w0) * shape) / 2
        for y in range(int(sy - r - 1), int(sy + r + 2)):
            for x in range(int(sx - r - 1), int(sx + r + 2)):
                if math.hypot(x + 0.5 - sx, y + 0.5 - sy) <= r: cells[(x, y)] = True
    return cells

white = {}
def add(c): white.update(c)

# big left eye: sweeping upper lid / diagonal, and the lower lid
add(stroke([(47, 456), (64, 410), (92, 368), (125, 352), (170, 392), (235, 466), (292, 540), (348, 602)], 6.5, 1.2))
add(stroke([(120, 404), (98, 462), (108, 530), (152, 576), (230, 600), (345, 608)], 4.6, 1.6))
# small right eye
add(stroke([(405, 590), (440, 548), (490, 508), (538, 490)], 4.2, 0.9))
add(stroke([(418, 600), (470, 592), (512, 558), (538, 512)], 3.8, 0.9))
# thorns between the eyes
add(stroke([(332, 612), (318, 632), (304, 652)], 4.0, 0.7))
add(stroke([(356, 604), (384, 568), (410, 536)], 3.2, 0.7))
add(stroke([(378, 594), (410, 604), (436, 622)], 3.0, 0.7))

# pupils
red = {}
def disc(cx, cy, r, store, shade=False):
    gx, gy = G((cx, cy)); rr = r * K
    for y in range(N):
        for x in range(N):
            if math.hypot(x + 0.5 - gx, y + 0.5 - gy) <= rr: store[(x, y)] = True
disc(224, 512, 40, red); disc(462, 553, 16, red)
glint = {}
disc(212, 497, 8, glint)

# ---- tile
M, R = 3, 12
tile = set()
for y in range(N):
    for x in range(N):
        lo, hi = M, N - 1 - M
        if not (lo <= x <= hi and lo <= y <= hi): continue
        cx = min(max(x, lo + R), hi - R); cy = min(max(y, lo + R), hi - R)
        if (x - cx) ** 2 + (y - cy) ** 2 <= R * R: tile.add((x, y))
px = [[None] * N for _ in range(N)]
for (x, y) in tile:
    edge = any((x+dx, y+dy) not in tile for dx, dy in ((1,0),(-1,0),(0,1),(0,-1)))
    px[y][x] = (BEZEL if y < N // 2 else BEZEL2) if edge else BLACK
shape = set(white) | set(red)
for (x, y) in tile:                                  # thin inner frame line
    if not any((x+dx, y+dy) in tile for dx in (-4, 4) for dy in (0,)) or not any((x+dx, y+dy) in tile for dy in (-4, 4) for dx in (0,)):
        pass
    inner = all((x+dx, y+dy) in tile for dx, dy in ((4,0),(-4,0),(0,4),(0,-4),(3,3),(-3,-3),(3,-3),(-3,3)))
    edge = not all((x+dx, y+dy) in tile for dx, dy in ((5,0),(-5,0),(0,5),(0,-5),(4,4),(-4,-4),(4,-4),(-4,4)))
    if inner and edge: px[y][x] = hexc('171717')
for (x, y) in shape:                                   # shadow
    sx, sy = x + 2, y + 2
    if (sx, sy) in tile and px[sy][sx] == BLACK: px[sy][sx] = SHADOW
TONES = [hexc('f4f4f4'), hexc('d2d2d2'), hexc('aaaaaa'), hexc('808080')]
def tone(x, y):
    t = ((x - 8) + (y - 14)) / 62.0               # light from the top-left
    return TONES[0 if t < .36 else 1 if t < .58 else 2 if t < .80 else 3]
for (x, y) in white:
    if (x, y) in tile: px[y][x] = tone(x, y)
for (x, y) in red:
    if (x, y) in tile: px[y][x] = RED_D if (x - 24) + (y - 34) > 6 and x < 40 else RED
for (x, y) in glint:
    if (x, y) in tile: px[y][x] = WHITE

S = 16
rows = []
for y in range(N):
    row = bytearray()
    for x in range(N):
        c = px[y][x] or (0, 0, 0, 0)
        row += bytes(c) * S
    for _ in range(S): rows.append(b'\x00' + bytes(row))
raw = b''.join(rows)
def chunk(t, d): return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)
png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', N*S, N*S, 8, 6, 0, 0, 0)) \
      + chunk(b'IDAT', zlib.compress(raw, 9)) + chunk(b'IEND', b'')
out = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'icon_1024.png')
open(out, 'wb').write(png)
print('wrote', out)
