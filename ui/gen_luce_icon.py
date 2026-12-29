#!/usr/bin/env python3
"""Render the two ambient light strips and the five-ray lamp for Home."""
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


def clamp01(v):
    return 0.0 if v < 0.0 else (1.0 if v > 1.0 else v)


def sd_segment(px, py, ax, ay, bx, by):
    vx, vy = bx - ax, by - ay
    wx, wy = px - ax, py - ay
    len2 = vx * vx + vy * vy
    t = clamp01((wx * vx + wy * vy) / len2) if len2 > 1e-9 else 0.0
    return math.hypot(px - (ax + t * vx), py - (ay + t * vy))


# The two Eco brands use the same cutout. Kia dims the whole fill at night.
ECO = {
    "hyundai": ((18, 215, 170), (30, 220, 181), (32, 205, 217), (6, 175, 232), (5, 165, 233)),
    "kia_day": ((42, 245, 217), (89, 187, 221), (136, 129, 224)),
    "kia_night": ((46, 185, 175), (64, 133, 179), (81, 80, 182)),
}
NEON = ((10, 36, 169), (102, 0, 170), (168, 0, 160))
SILVER = ((123, 123, 123), (199, 199, 199), (221, 221, 221), (229, 229, 229))
COPPER = ((144, 96, 87), (219, 170, 155), (240, 194, 188), (224, 180, 169))
WHITE = (255, 255, 255)
BLACK = (0, 0, 0)


def mix(a, b, t):
    t = clamp01(t)
    return tuple(lo + (hi - lo) * t for lo, hi in zip(a, b))


def gradient(stops, t):
    pos = clamp01(t) * (len(stops) - 1)
    i = min(int(pos), len(stops) - 2)
    return mix(stops[i], stops[i + 1], pos - i)


def shade(theme, shape, x, y):
    # The outline is described in 99px coordinates. Eco leaves a wider margin.
    scale = 0.83 if theme in ECO else 1.04
    u = (x - 49.5) / scale
    v = (y - 49.5) / scale
    if theme == "new2":
        return glass(u, v)
    body, accent = shape(u, v, theme)
    if theme == "kia":
        # Narrow white filament inside a dark coloured tube, with a soft falloff.
        d = min(body, accent) * scale
        base = gradient(NEON, (x - 0.32 * y + 5) / 75)
        rgb = mix(base, WHITE, 0.32 * clamp01(2.2 - d) + clamp01(1.16 - d))
        return rgb, max(clamp01(3.6 - d), 0.22 * math.exp(-0.12 * (d - 2) ** 2))

    d = min(body, accent) * scale
    if d >= 0.5:
        return BLACK, 0
    # Sample the same shape towards the light. Only exposed edges cast a shadow.
    edge = min(shape(u - 0.85, v - 1.55, theme)) * scale
    rim = min(shape(u + 0.55, v + 0.8, theme)) * scale
    if theme == "genesis":
        metal = COPPER if accent < body else SILVER
        rgb = gradient(metal, (x + 0.16 * y - 15) / 79)
        grain = 3 * math.sin(2.43 * int(y)) + 1.6 * math.sin(5.6 * y + 0.14 * x)
        rgb = tuple(c + grain for c in rgb)
        rgb = mix(rgb, WHITE, 0.8 * clamp01(edge + 0.15))
        rgb = mix(rgb, BLACK, 0.56 * clamp01(rim + 0.65))
    else:
        rgb = gradient(ECO[theme], (y - 0.48 * x + 11) / 74)
        rgb = mix(rgb, BLACK, 0.40 * clamp01((edge + 1.9) / 3.4))
        rgb = mix(rgb, WHITE, 0.18 * clamp01(rim + 0.25))
    return rgb, clamp01(0.5 - d)


def render(shape, theme):
    buf = bytearray()
    for y in range(99):
        for x in range(99):
            rgb, alpha = shade(theme, shape, x + 0.5, y + 0.5)
            buf.extend(round(c) for c in rgb)
            buf.append(round(255 * alpha))
    return buf


def strip(x, y, width, level, rise):
    # Round the end caps where each curved light strip meets the door.
    edge = min(abs(x), width)
    height = level - rise * math.cos(edge * math.pi / (2 * width))
    return math.hypot(abs(x) - edge, y - height)


RAYS = [(math.sin(math.radians(a)), -math.cos(math.radians(a)))
        for a in (-56, -28, 0, 28, 56)]


def lamp(x, y, theme):
    bands = min(strip(x, y, 37, 13, 9), strip(x, y, 30, 34, 6.5))
    orb = math.hypot(x, y + 12)
    rays = min(sd_segment(x, y + 12, 15 * dx, 15 * dy, 26 * dx, 26 * dy)
               for dx, dy in RAYS)
    if theme == "kia":
        return bands, min(abs(orb - 5), rays)
    return bands - 5.2, min(orb - 7, rays - 2.8)


def glass(x, y):
    # Tilt the two strips together and show their extruded right edges.
    y -= x * 0.18
    bands, lamp_face = lamp(x + 2, y, "new2")
    depth = min(lamp(x - 3, y - 2, "new2"))
    if min(bands, lamp_face) > 0.5:
        return (8, 59, 141), clamp01(0.5 - depth)
    if lamp_face < bands:
        copper = gradient(((255, 220, 169), (251, 162, 107), (166, 85, 54)), (y + 40) / 35)
        return mix(copper, WHITE, clamp01(lamp_face + 1.5) * 0.55), clamp01(0.5 - lamp_face)
    blue = gradient(((84, 198, 255), (17, 127, 241), (5, 57, 182)), (x + 39) / 72)
    bevel = min(lamp(x + 2, y - 1.6, "new2"))
    return mix(blue, WHITE, 0.88 * clamp01(bevel + 0.45)), clamp01(0.5 - bands)


def generate_icon(out_path, theme="hyundai"):
    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    with open(out_path, "wb") as f:
        f.write(make_png(99, 99, render(lamp, theme)))


if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else "ui/icon_luce.png"
    generate_icon(out)
    stem, ext = os.path.splitext(out)
    for variant in ("kia_day", "kia_night", "kia", "genesis", "new2"):
        generate_icon(stem + "_" + variant + ext, variant)
