"""Build triangle streams and independently check XSim readback and counters."""

import argparse
import math
import random
import struct
import zlib
from dataclasses import dataclass
from pathlib import Path

WIDTH, HEIGHT, LANES = 320, 180, 4
PIXELS = WIDTH * HEIGHT
GROUPS = WIDTH // LANES


def rgb565(color):
    red, green, blue = bytes.fromhex(color)
    return ((red >> 3) << 11) | ((green >> 2) << 5) | (blue >> 3)


@dataclass(frozen=True)
class Triangle:
    a: tuple[int, int]
    b: tuple[int, int]
    c: tuple[int, int]
    z: int
    color: int


def orient(a, b, c):
    return (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])


def inclusive(a, b):
    return b[1] < a[1] or (b[1] == a[1] and b[0] > a[0])


def reference(clear, triangles):
    frame = [0xFFFF0000 | clear] * PIXELS
    counts = []
    groups = covered = passed = 0
    for triangle in triangles:
        a, b, c = triangle.a, triangle.b, triangle.c
        area = orient(a, b, c)
        if area < 0:
            b, c = c, b
        left = max(0, min(a[0], b[0], c[0]))
        right = min(WIDTH, max(a[0], b[0], c[0]))
        top = max(0, min(a[1], b[1], c[1]))
        bottom = min(HEIGHT, max(a[1], b[1], c[1]))
        if area and left < right and top < bottom:
            groups += ((right + LANES - 1) // LANES - left // LANES) * (bottom - top)
            edges = [(p, q, inclusive(p, q)) for p, q in ((a, b), (b, c), (c, a))]
            for y in range(top, bottom):
                for x in range(left, right):
                    # Evaluate each edge directly at (x+0.5, y+0.5) with exact integers.
                    for p, q, include in edges:
                        edge = ((q[0] - p[0]) * (2 * y + 1 - 2 * p[1])
                                - (q[1] - p[1]) * (2 * x + 1 - 2 * p[0]))
                        if edge < 0 or (edge == 0 and not include):
                            break
                    else:
                        covered += 1
                        address = y * WIDTH + x
                        if triangle.z < frame[address] >> 16:
                            passed += 1
                            frame[address] = triangle.z << 16 | triangle.color
        counts.append((groups, covered, passed))
    return frame, counts


def regression():
    rng = random.Random(0x0B17)
    # Shared diagonals, both windings, crossing each viewport edge, vertex extremes,
    # degenerates, equal depth, clear-depth sentinel, and each possible quad lane.
    directed = [
        ((5, 8), (13, 8), (5, 16), 400),
        ((13, 16), (13, 8), (5, 16), 200),
        ((5, 8), (5, 16), (13, 8), 400),
        ((5, 8), (13, 8), (5, 16), 100),
        ((5, 8), (13, 8), (5, 16), 500),
        ((0, 0), (4, 0), (0, 4), 0xFFFF),
        ((-1024, -1024), (1023, -1024), (0, 1023), 60000),
        ((1023, 1023), (1023, -1024), (-1024, 1023), 59000),
        ((-1024, 0), (1023, 0), (0, 0), 5),
        ((2, 3), (2, 3), (8, 10), 10),
        ((-4, 0), (-10, 9), (-1, 12), 0),
        ((320, 0), (324, 8), (321, 36), 0),
        ((20, -5), (24, -12), (15, 0), 0),
        ((20, 180), (26, 188), (10, 187), 0),
        ((310, 178), (323, 165), (330, 186), 0),
        ((0, 0), (320, 180), (0, 180), 0xFFFF),
        ((159, 120), (160, 120), (160, 121), 0),
        ((160, 120), (161, 120), (161, 121), 0),
        ((161, 120), (162, 120), (162, 121), 0),
        ((162, 120), (163, 120), (163, 121), 0),
        ((319, 179), (320, 179), (320, 180), 0),
    ]
    for _ in range(128):
        center_x, center_y = rng.randrange(-40, 360), rng.randrange(-40, 220)
        points = [(center_x + rng.randrange(-55, 56), center_y + rng.randrange(-55, 56))
                  for _ in range(3)]
        directed.append((*points, rng.choice((0, 42, 3000, 59999, 60000, 65534, 65535))))
    return rgb565("66224c"), [Triangle(a, b, c, z, rng.randrange(65536))
                              for a, b, c, z in directed]


def demo():
    triangles = []
    rng = random.Random(2112)

    def face(points, z, color):
        # Convex faces are split into triangles. All shading comes from their RGB565 inputs.
        for index in range(1, len(points) - 1):
            triangles.append(Triangle(points[0], points[index], points[index + 1], z, rgb565(color)))

    def circle(cx, cy, radius, segments, squash=1):
        return [(round(cx + radius * math.cos(i * math.tau / segments)),
                 round(cy + radius * squash * math.sin(i * math.tau / segments)))
                for i in range(segments)]

    for index, color in enumerate(("0a1130", "0e1436", "14183b", "1c1e42", "222247", "29264b")):
        y = index * 30
        face([(0, y), (320, y), (320, y + 30), (0, y + 30)], 62000, color)

    for _ in range(112):
        x, y = rng.randrange(4, 317), rng.randrange(4, 177)
        size = rng.choice((1, 1, 1, 2))
        face([(x, y - size), (x + size, y), (x, y + size), (x - size, y)],
             58000, rng.choice(("4c4e77", "5b6790", "7e8db3", "a9adc4")))

    # Large clipped planet and tessellated bands of its atmosphere.
    planet_x, planet_y = 56, 185
    face(circle(planet_x, planet_y, 107, 48, 1.04), 46000, "31375c")
    face(circle(planet_x, planet_y, 104, 48, 1.04), 45500, "4d5380")
    rings = [circle(planet_x, planet_y, radius, 48, 1.04) for radius in (102, 97, 84, 65, 42, 22)]
    palettes = [
        ("d8b091", "e9b99b", "c09694"),
        ("965b71", "a56578", "ae6c78", "b77880"),
        ("74475f", "804c65", "92596d", "a3606e"),
        ("543954", "61415d", "704260", "7f5168"),
        ("452e4b", "55374f", "60405a", "6b415b"),
    ]
    for level, (outer, inner) in enumerate(zip(rings, rings[1:])):
        palette = palettes[level]
        for index in range(48):
            nxt = (index + 1) % 48
            face([outer[index], outer[nxt], inner[index]], 45000, rng.choice(palette))
            face([outer[nxt], inner[nxt], inner[index]], 45000, rng.choice(palette))
    face(rings[-1], 45000, "412b49")

    # A curved orbital track is a series of narrow quad segments.
    track = [(x, round(140 - 0.41 * x + 0.0011 * (x - 132) ** 2))
             for x in range(-5, 326, 5)]
    for index, ((x0, y0), (x1, y1)) in enumerate(zip(track, track[1:])):
        if index % 3 != 1:
            face([(x0, y0), (x1, y1), (x1, y1 + 1), (x0, y0 + 1)], 32000, "816683")

    # Survey satellite. The authoring coordinates are local to the spacecraft.
    # Rotate the finished mesh once; the RTL receives signed integer vertices.
    angle = -0.33

    def satellite(points, z, color):
        transformed = [(round(190 + x * math.cos(angle) - y * math.sin(angle)),
                        round(82 + x * math.sin(angle) + y * math.cos(angle))) for x, y in points]
        face(transformed, z, color)

    satellite([(-122, -1), (124, -1), (124, 3), (-122, 3)], 20000, "aea9b4")
    for sign in (-1, 1):
        def panel(points, z, color):
            satellite([(sign * x, y) for x, y in points], z, color)

        panel([(30, -15), (113, -15), (123, 12), (40, 12)], 19000, "c7d7d2")
        panel([(33, -13), (111, -13), (119, 10), (42, 10)], 18000, "19354c")
        for column in range(7):
            x = 35 + column * 11
            for row in range(3):
                y = -12 + row * 7
                offset = row * 3
                panel([(x + offset, y), (x + offset + 9, y),
                       (x + offset + 12, y + 6), (x + offset + 3, y + 6)],
                      17500, rng.choice(("315776", "406e8e", "52859e", "3e6688", "345d83")))
        panel([(43, 12), (123, 12), (120, 15), (46, 15)], 18500, "647387")

    satellite([(-25, -25), (12, -25), (32, -13), (32, 14), (-8, 23), (-25, 10)], 15000, "b8b9bc")
    satellite([(-25, -25), (12, -25), (32, -13), (0, -8)], 14000, "f7e7d0")
    satellite([(-25, -25), (0, -8), (0, 15), (-8, 23), (-25, 10)], 14000, "b4c3bf")
    satellite([(0, -8), (32, -13), (32, 14), (0, 15)], 14000, "6b8189")
    satellite([(3, -5), (29, -9), (29, 6), (3, 9)], 13000, "283f53")
    satellite([(6, -4), (25, -7), (25, -4), (6, 0)], 12000, "f3a66b")
    satellite([(6, 3), (14, 2), (14, 4), (6, 6)], 12000, "6ad0c7")
    satellite([(-25, -4), (-10, 6), (-10, 18), (-25, 9)], 13000, "74878c")
    satellite([(-5, 22), (24, 17), (16, 27), (2, 30)], 13500, "455d6a")
    satellite([(-9, -24), (0, -44), (4, -43), (0, -24)], 10800, "f0d0a7")
    satellite([(-25, -43), (-18, -53), (-6, -57), (9, -53), (18, -45), (4, -39), (-14, -39)],
              10600, "b0a8ad")
    satellite([(-25, -43), (-18, -53), (-6, -57), (9, -53), (18, -45), (-6, -45)],
              10200, "f7e7cd")
    satellite([(-9, -47), (-10, -62), (-7, -61), (-5, -47)], 10000, "657c8c")
    satellite([(-8, -63), (-5, -61), (-8, -59), (-11, -61)], 9800, "faac77")

    for x, y, r in ((277, 32, 7), (154, 35, 5), (286, 139, 5), (112, 54, 3)):
        face([(x, y - r), (x + 1, y - 1), (x + r, y), (x + 1, y + 1),
              (x, y + r), (x - 1, y + 1), (x - r, y), (x - 1, y - 1)], 30000, "e9d5b5")

    rng.shuffle(triangles)
    return rgb565("0a1130"), triangles


def write_scene(path, clear, triangles):
    with path.open("w") as output:
        print(f"{clear:04x} {len(triangles)}", file=output)
        for t in triangles:
            print(*t.a, *t.b, *t.c, f"{t.z:04x}", f"{t.color:04x}", file=output)


def read_frame(path):
    words = path.read_text().splitlines()
    if len(words) != GROUPS * HEIGHT:
        raise ValueError(f"{path.name}: got {len(words)} quad words, expected {GROUPS * HEIGHT}")
    frame = []
    for word in words:
        if len(word) != LANES * 8:
            raise ValueError(f"{path.name}: invalid packed word {word!r}")
        packed = int(word, 16)
        frame.extend((packed >> (32 * lane)) & 0xFFFFFFFF for lane in range(LANES))
    return frame


def image_bytes(frame, depth=False):
    for pixel in frame:
        if depth:
            gray = 14 if pixel >> 16 == 0xFFFF else 255 - ((pixel >> 16) * 210 // 65535)
            yield bytes((gray, gray, gray))
        else:
            rgb = pixel & 0xFFFF
            yield bytes(((rgb >> 11) * 255 // 31, ((rgb >> 5) & 63) * 255 // 63, (rgb & 31) * 255 // 31))


def write_png(path, frame, scale=3, depth=False):
    def chunk(name, content):
        return (struct.pack(">I", len(content)) + name + content
                + struct.pack(">I", zlib.crc32(name + content)))

    pixels = list(image_bytes(frame, depth))
    data = bytearray()
    for y in range(HEIGHT):
        row = b"".join(pixel * scale for pixel in pixels[y * WIDTH:(y + 1) * WIDTH])
        data.extend((b"\x00" + row) * scale)
    header = struct.pack(">2I5B", WIDTH * scale, HEIGHT * scale, 8, 2, 0, 0, 0)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header)
                     + chunk(b"IDAT", zlib.compress(data, 9)) + chunk(b"IEND", b""))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("generate", "verify"))
    parser.add_argument("work_dir", type=Path)
    args = parser.parse_args()
    for scene in (regression, demo):
        name = scene.__name__
        clear, triangles = scene()
        if args.mode == "generate":
            write_scene(args.work_dir / f"{name}.tri", clear, triangles)
            continue
        actual = read_frame(args.work_dir / f"{name}.frame.hex")
        expected, counts = reference(clear, triangles)
        actual_counts = [tuple(map(int, line.split()))
                         for line in (args.work_dir / f"{name}.counts").read_text().splitlines()]
        if len(actual_counts) != len(counts):
            raise SystemExit(f"{name}: expected {len(counts)} counter records, got {len(actual_counts)}")
        for index, (measured, predicted) in enumerate(zip(actual_counts, counts), 1):
            if measured != predicted:
                raise SystemExit(f"{name}: draw {index} counters {measured}, expected {predicted}")
        for index, (measured, predicted) in enumerate(zip(actual, expected)):
            if measured != predicted:
                raise SystemExit(f"{name}: pixel ({index % WIDTH}, {index // WIDTH}) "
                                 f"got {measured:08x}, expected {predicted:08x}")
        print(f"PASS {name}: {PIXELS:,} packed depth/color pixels and "
              f"{len(counts):,} per-draw counter records match")
        if name == "demo":
            write_png(args.work_dir / "orbit_frame.png", actual)
            write_png(args.work_dir / "orbit_depth.png", actual, depth=True)


if __name__ == "__main__":
    main()
