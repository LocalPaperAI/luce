#!/usr/bin/env python3
"""Generate a crisp 99x99 transparent RGBA PNG icon for luce matching Hyundai
Gen5W eco3.0 OOTB Home Grid icons (dual-zone sweeping ambient light bars +
luminous center aura, designed to sit cleanly inside Hyundai's native
home_bg_icon_n tile in both Day & Night modes).
Zero external dependencies (stdlib zlib + struct only).
"""
import math
import os
import struct
import sys
import zlib


def make_png(width, height, rgba_bytes):
    def chunk(tag, data):
        return (
            struct.pack("!I", len(data))
            + tag
            + data
            + struct.pack("!I", zlib.crc32(tag + data) & 0xFFFFFFFF)
        )

    raw = bytearray()
    stride = width * 4
    for y in range(height):
        raw.append(0)
        raw.extend(rgba_bytes[y * stride : (y + 1) * stride])

    ihdr = struct.pack("!IIBBBBB", width, height, 8, 6, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", zlib.compress(bytes(raw), 9))
        + chunk(b"IEND", b"")
    )


def blend(buf, w, h, x, y, r, g, b, a):
    if x < 0 or y < 0 or x >= w or y >= h or a <= 0:
        return
    idx = (y * w + x) * 4
    da = buf[idx + 3] / 255.0
    sa = a / 255.0
    oa = sa + da * (1.0 - sa)
    if oa <= 0:
        return
    buf[idx] = int((r * sa + buf[idx] * da * (1.0 - sa)) / oa)
    buf[idx + 1] = int((g * sa + buf[idx + 1] * da * (1.0 - sa)) / oa)
    buf[idx + 2] = int((b * sa + buf[idx + 2] * da * (1.0 - sa)) / oa)
    buf[idx + 3] = int(oa * 255)


def upper_grad(x, w=99):
    """Electric cyan (#00D8F5) -> Sky blue (#008CFF) -> Vivid violet (#8F00FF)."""
    t = max(0.0, min(1.0, (x - 14.0) / 70.0))
    if t < 0.5:
        u = t * 2.0
        return int(0), int(216 + (140 - 216) * u), int(245 + (255 - 245) * u)
    u = (t - 0.5) * 2.0
    return int(143 * u), int(140 * (1.0 - u)), 255


def lower_grad(x, w=99):
    """Hyundai eco3.0 teal (#00CFA2) -> Cyan (#00B4FF) -> Neon Magenta (#E800FE)."""
    t = max(0.0, min(1.0, (x - 18.0) / 62.0))
    if t < 0.5:
        u = t * 2.0
        return int(0), int(207 + (180 - 207) * u), int(162 + (255 - 162) * u)
    u = (t - 0.5) * 2.0
    return int(232 * u), int(180 * (1.0 - u)), 254


def dist_to_segment(px, py, x1, y1, x2, y2):
    vx, vy = x2 - x1, y2 - y1
    wx, wy = px - x1, py - y1
    l2 = vx * vx + vy * vy
    t = 0.0 if l2 == 0 else max(0.0, min(1.0, (wx * vx + wy * vy) / l2))
    return math.hypot(px - (x1 + t * vx), py - (y1 + t * vy))


def draw_curve(buf, w, h, pts, radius, color_fn, glow=True):
    for y in range(h):
        for x in range(w):
            px, py = x + 0.5, y + 0.5
            best = 1e9
            for i in range(len(pts) - 1):
                d = dist_to_segment(px, py, pts[i][0], pts[i][1], pts[i + 1][0], pts[i + 1][1])
                if d < best:
                    best = d
            r, g, b = color_fn(px, w)
            if glow and best < radius + 8.0:
                g_alpha = max(0.0, 1.0 - max(0.0, best - radius) / 8.0)
                blend(buf, w, h, x, y, r, g, b, int(75 * g_alpha * g_alpha))
            if best < radius + 0.8:
                cov = max(0.0, min(1.0, radius + 0.8 - best))
                blend(buf, w, h, x, y, r, g, b, int(255 * cov))
            if best < radius * 0.42:
                cov = max(0.0, min(1.0, radius * 0.42 - best))
                blend(buf, w, h, x, y, 255, 255, 255, int(155 * cov))


def generate_icon(out_path):
    w = h = 99
    buf = bytearray(w * h * 4)

    # Luminous radiant rays at top center (subtle pulse/light rays)
    cx, cy = 49.5, 34.0
    for deg in (-52, -26, 0, 26, 52):
        rad = math.radians(deg - 90)
        x1, y1 = cx + math.cos(rad) * 11.0, cy + math.sin(rad) * 11.0
        x2, y2 = cx + math.cos(rad) * 20.0, cy + math.sin(rad) * 20.0
        draw_curve(buf, w, h, [(x1, y1), (x2, y2)], 2.1, upper_grad, glow=True)

    # Central crisp light core orb
    for y in range(20, 48):
        for x in range(36, 64):
            d = math.hypot(x + 0.5 - cx, y + 0.5 - cy)
            if d < 12.0:
                ga = max(0.0, 1.0 - d / 12.0)
                blend(buf, w, h, x, y, 0, 210, 255, int(90 * ga * ga))
            if d < 6.4:
                cov = max(0.0, min(1.0, 6.4 - d))
                blend(buf, w, h, x, y, 0, 224, 245, int(255 * cov))
            if d < 3.0:
                cov = max(0.0, min(1.0, 3.0 - d))
                blend(buf, w, h, x, y, 255, 255, 255, int(210 * cov))

    # Sweeping IONIQ 6 Upper Ambient Strip (curved dash arc)
    upper_pts = []
    for i in range(25):
        t = i / 24.0
        x = 14.0 + t * 71.0
        y = 56.0 - 9.0 * math.sin(t * math.pi)
        upper_pts.append((x, y))
    draw_curve(buf, w, h, upper_pts, 4.0, upper_grad, glow=True)

    # Sweeping IONIQ 6 Lower Ambient Strip (dual-zone lower console arc)
    lower_pts = []
    for i in range(25):
        t = i / 24.0
        x = 20.0 + t * 59.0
        y = 75.0 - 6.5 * math.sin(t * math.pi)
        lower_pts.append((x, y))
    draw_curve(buf, w, h, lower_pts, 3.6, lower_grad, glow=True)

    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    with open(out_path, "wb") as f:
        f.write(make_png(w, h, buf))


if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else "ui/icon_luce.png"
    generate_icon(out)
    print("Generated", out)
