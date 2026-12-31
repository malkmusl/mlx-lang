#!/usr/bin/env python3
"""Writes compiler/libc/decimal_tables.mlx: the powers of ten that
compiler/libc/decimal.mlx multiplies by, exactly computed, cut to 128 bits.

    python3 tools/decimal_tables.py [--check]     (--check: is it current?)
"""
import sys
from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / "compiler/libc/decimal_tables.mlx"
LEAST, MOST = -348, 348


def power(k):
    """10^k as (the first 128 bits, never rounded up; floor(log2 10^k))."""
    if k >= 0:
        whole = 10 ** k
        length = whole.bit_length()
        bits = whole << 128 - length if length <= 128 else whole >> length - 128
        return bits, length - 1
    below = 10 ** -k
    # 2^s / 10^-k in [2^127, 2^128)
    s = 127 + below.bit_length()
    bits = (1 << s) // below
    if bits >> 128:
        s -= 1
        bits = (1 << s) // below
    assert bits >> 127 == 1
    return bits, 127 - s


def text():
    words = []
    for k in range(LEAST, MOST + 1):
        bits, log = power(k)
        # What decimal.mlx reckons instead of reading it.
        assert log == (k * 1741647) >> 19, k
        assert (k >= 0 and bits * 2 ** log == 10 ** k * 2 ** 127) == (0 <= k <= 55), k
        words += [bits >> 64, bits & (1 << 64) - 1]
    for b in range(-1140, 1100):
        # floor(log10 2^b)
        t = (b * 315653) >> 20
        assert (10 ** t <= 2 ** b < 10 ** (t + 1)) if b >= 0 else (2 ** -b <= 10 ** -t and 10 ** (-t - 1) < 2 ** -b), b
    lines = ["// Written by tools/decimal_tables.py: 10^k for k from %d to %d, the first" % (LEAST, MOST),
             "// 128 bits of each (the high word, the low one), cut and never rounded up;",
             "// exact for k from 0 to 55.", "",
             "pub const POWERS: [%d]u64 = [%d]u64{" % (len(words), len(words))]
    lines += ["    " + ", ".join(str(w) for w in words[i:i + 4]) + "," for i in range(0, len(words), 4)]
    return "\n".join(lines) + "\n}\n"


if __name__ == "__main__":
    made = text()
    if "--check" in sys.argv[1:]:
        if not OUT.exists() or OUT.read_text() != made:
            sys.exit("%s is not what tools/decimal_tables.py writes" % OUT)
        print("ok   %s is current" % OUT.name)
    else:
        OUT.write_text(made)
