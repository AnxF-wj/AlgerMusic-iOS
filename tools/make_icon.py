import zlib, struct, math, os

W = H = 1024
out = os.path.join("AlgerMusic", "Resources", "Assets.xcassets", "AppIcon.appiconset", "icon-1024.png")

def mix(a, b, t):
    t = max(0.0, min(1.0, t))
    return (a[0] + (b[0]-a[0])*t, a[1] + (b[1]-a[1])*t, a[2] + (b[2]-a[2])*t)

def circle(x, y, cx, cy, r):
    return (x-cx)**2 + (y-cy)**2 <= r*r

def rect(x, y, x0, y0, x1, y1):
    return x0 <= x <= x1 and y0 <= y <= y1

def poly(x, y, pts):
    inside = False
    n = len(pts)
    j = n - 1
    for i in range(n):
        xi, yi = pts[i]
        xj, yj = pts[j]
        if ((yi > y) != (yj > y)) and (x < (xj-xi) * (y-yi) / (yj-yi+1e-9) + xi):
            inside = not inside
        j = i
    return inside

beam = [(450, 400), (735, 352), (735, 452), (450, 500)]

rows = []
for py in range(H):
    row = bytearray()
    row.append(0)
    for px in range(W):
        acc = [0.0, 0.0, 0.0]
        for sy in (0.25, 0.75):
            for sx in (0.25, 0.75):
                x = px + sx
                y = py + sy
                nx = x / W
                ny = y / H
                d = math.hypot(nx - 0.28, ny - 0.18)
                t = min(1.0, d / 1.15)
                col = mix((0x8B, 0x5C, 0xF6), (0xEC, 0x48, 0x99), t * 0.9 + ny * 0.25)
                col = mix(col, (0x0E, 0x06, 0x1C), min(1.0, max(0.0, (d - 0.55) * 1.5)))
                note = (circle(x, y, 392, 700, 92) or circle(x, y, 648, 648, 92)
                        or rect(x, y, 460, 408, 486, 700) or rect(x, y, 716, 360, 742, 648)
                        or poly(x, y, beam))
                if note:
                    col = mix(col, (255, 255, 255), 0.96)
                acc[0] += col[0]; acc[1] += col[1]; acc[2] += col[2]
        row += bytes((int(acc[0]/4), int(acc[1]/4), int(acc[2]/4)))
    rows.append(bytes(row))

raw = b"".join(rows)

def chunk(tag, data):
    c = struct.pack(">I", len(data)) + tag + data
    return c + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff)

png = b"\x89PNG\r\n\x1a\n"
png += chunk(b"IHDR", struct.pack(">IIBBBBB", W, H, 8, 2, 0, 0, 0))
png += chunk(b"IDAT", zlib.compress(raw, 9))
png += chunk(b"IEND", b"")
os.makedirs(os.path.dirname(out), exist_ok=True)
open(out, "wb").write(png)
print("written", out, len(png))
