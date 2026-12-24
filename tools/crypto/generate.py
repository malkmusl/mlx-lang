#!/usr/bin/env python3
"""Writes std.crypto's tables of points.

    python3 tools/crypto/generate.py            writes the file
    python3 tools/crypto/generate.py --check    says whether it is not what
                                                is computed here (exit 1)

std/src/crypto/points.mlx has multiples of the generators of P-256, P-384
and Ed25519, computed from the curves' parameters.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
TARGET = os.path.normpath(os.path.join(HERE, "..", "..", "std", "src", "crypto", "points.mlx"))


def literal(data):
    return '"' + "".join("\\x%02x" % byte for byte in data) + '"'


P256 = 2**256 - 2**224 + 2**192 + 2**96 - 1
P384 = 2**384 - 2**128 - 2**96 + 2**32 - 1
G256 = (0x6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296,
        0x4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5)
G384 = (0xaa87ca22be8b05378eb1c71ef320ad746e1d3b628ba79b9859f741e082542a385502f25dbf55296c3a545e3872760ab7,
        0x3617de4a96262c6f5d9e98bf9292dc29f8f41dbd289a147ce9da3113b5f0b8c00a60b1ce1d7e819d7a431d7c90ea0e5f)
B256 = 0x5ac635d8aa3a93e7b3ebbd55769886bc651d06b0cc53b0f63bce3c3e27d2604b
B384 = 0xb3312fa7e23ee7e4988e056be3f82d19181d9c6efe8141120314088f5013875ac656398d8a2ed19d2a85c8edd3ec2aef
P25519 = 2**255 - 19
D25519 = -121665 * pow(121666, -1, P25519) % P25519
ENTRIES = 64


def add(p, first, second):
    """The sum of two affine points of y^2 = x^3 - 3x + b (never infinity)."""
    (x1, y1), (x2, y2) = first, second
    if first == second:
        slope = (3 * x1 * x1 - 3) * pow(2 * y1, -1, p) % p
    else:
        slope = (y2 - y1) * pow(x2 - x1, -1, p) % p
    x = (slope * slope - x1 - x2) % p
    return x, (slope * (x1 - x) - y1) % p


def odd_multiples(plus, generator):
    twice = plus(generator, generator)
    points = [generator]
    while len(points) < ENTRIES:
        points.append(plus(points[-1], twice))
    return points


def weierstrass(p, b, generator, size):
    x, y = generator
    assert (y * y - x * x * x + 3 * x - b) % p == 0
    data = b""
    for point in odd_multiples(lambda first, second: add(p, first, second), generator):
        for coordinate in point:
            data += (coordinate * 2**(8 * size) % p).to_bytes(size, "little")
    return data


def edwards_add(first, second):
    p, d = P25519, D25519
    (x1, y1), (x2, y2) = first, second
    product = d * x1 * x2 * y1 * y2 % p
    return ((x1 * y2 + x2 * y1) * pow(1 + product, -1, p) % p,
            (y1 * y2 + x1 * x2) * pow(1 - product, -1, p) % p)


def edwards():
    p = P25519
    y = 4 * pow(5, -1, p) % p
    square = (y * y - 1) * pow(D25519 * y * y + 1, -1, p) % p
    x = pow(square, (p + 3) // 8, p)
    if x * x % p != square:
        x = x * pow(2, (p - 1) // 4, p) % p
    assert x * x % p == square
    if x & 1:
        x = p - x
    data = b""
    for x, y in odd_multiples(edwards_add, (x, y)):
        for number in ((y + x) % p, (y - x) % p, 2 * D25519 * x * y % p):
            for limb in range(5):
                data += ((number >> (51 * limb)) % 2**51).to_bytes(8, "little")
    return data


def points_module():
    return "\n".join([
        "// G, 3G, 5G, ... 127G for the generators G of three curves, by",
        "// tools/crypto/generate.py; do not edit by hand. The numbers are 64-bit",
        "// little-endian limbs in a string literal, 8 bytes each.",
        "",
        "pub const ENTRIES: usize = %d" % ENTRIES,
        "",
        "// x and y, in Montgomery's form: 4 limbs each.",
        "pub const P256 = " + literal(weierstrass(P256, B256, G256, 32)),
        "",
        "// The same in 6 limbs each.",
        "pub const P384 = " + literal(weierstrass(P384, B384, G384, 48)),
        "",
        "// y + x, y - x and 2dxy in five limbs of 51 bits each.",
        "pub const ED25519 = " + literal(edwards()),
        "",
    ])


def main():
    check = sys.argv[1:] == ["--check"]
    if sys.argv[1:] and not check:
        sys.exit(__doc__)
    text = points_module()
    if not check:
        with open(TARGET, "w") as file:
            file.write(text)
        return 0
    with open(TARGET) as file:
        if file.read() == text:
            return 0
    print("not what tools/crypto/generate.py computes: " + os.path.relpath(TARGET))
    return 1


if __name__ == "__main__":
    sys.exit(main())
