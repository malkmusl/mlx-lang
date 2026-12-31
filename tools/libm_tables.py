#!/usr/bin/env python3
"""Writes compiler/libc/libm_tables.mlx: the tables and polynomials of
compiler/libc/elementary.mlx, computed here with 80 digits.

    python3 tools/libm_tables.py [--check]     (--check: is it current?)
"""
import struct
import sys
from decimal import Decimal as D, getcontext, ROUND_HALF_EVEN
from pathlib import Path

getcontext().prec = 80
OUT = Path(__file__).resolve().parent.parent / "compiler/libc/libm_tables.mlx"
ONE = D(1)
LN2 = D(2).ln()
LN10 = D(10).ln()


def arctan(x):
    """Decimal's arc tangent of |x| <= 1 (halved until the series is short)."""
    halved = 0
    while abs(x) > D("0.05"):
        x = x / (1 + (1 + x * x).sqrt())
        halved += 1
    total, power, n = D(0), x, 1
    while abs(power) > D(10) ** -90:
        total += power / n if n % 4 == 1 else -power / n
        power *= x * x
        n += 2
    return total * 2 ** halved


PI = 4 * (4 * arctan(ONE / 5) - arctan(ONE / 239))


def sine(x):
    total, term, n = D(0), x, 1
    while abs(term) > D(10) ** -85:
        total += term
        term = -term * x * x / ((n + 1) * (n + 2))
        n += 2
    return total


def near(x):
    """The nearest double."""
    return float(x)


def short(x, bits):
    """x to `bits` significant bits."""
    if x == 0:
        return 0.0
    f, e = abs(x), 0
    while f >= 2:
        f, e = f / 2, e + 1
    while f < 1:
        f, e = f * 2, e - 1
    whole = (f * 2 ** (bits - 1)).to_integral_value(ROUND_HALF_EVEN)
    value = float(whole * D(2) ** (e - bits + 1))
    return -value if x < 0 else value


def grid(x, lowest):
    """x to a multiple of 2^lowest."""
    return float((x / D(2) ** lowest).to_integral_value(ROUND_HALF_EVEN) * D(2) ** lowest)


def word(f):
    return struct.unpack("<Q", struct.pack("<d", f))[0]


def solve(rows, right):
    n = len(rows)
    m = [r[:] + [b] for r, b in zip(rows, right)]
    for i in range(n):
        pivot = max(range(i, n), key=lambda k: abs(m[k][i]))
        m[i], m[pivot] = m[pivot], m[i]
        for k in range(i + 1, n):
            f = m[k][i] / m[i][i]
            for j in range(i, n + 1):
                m[k][j] -= f * m[i][j]
    out = [D(0)] * n
    for i in reversed(range(n)):
        out[i] = (m[i][n] - sum(m[i][j] * out[j] for j in range(i + 1, n))) / m[i][i]
    return out


def cosine_of(x):
    return sine(PI / 2 - x)


def fit(function, low, high, count):
    """The polynomial of `count` coefficients through the Chebyshev points
    of [low, high]: within a small factor of the best one."""
    points = [(low + high) / 2 + (high - low) / 2 * cosine_of(PI * (2 * i + 1) / (2 * count)) for i in range(count)]
    return solve([[p ** j if j else ONE for j in range(count)] for p in points], [function(p) for p in points])


tables = []


def table(name, comment, values):
    lines = ["// " + c for c in comment]
    lines.append(f"pub const {name}: [{len(values)}]u64 = [{len(values)}]u64{{")
    words = [str(word(v) if isinstance(v, float) else v) for v in values]
    for i in range(0, len(words), 4):
        lines.append("    " + ", ".join(words[i:i + 4]) + ",")
    lines.append("}")
    tables.append("\n".join(lines))


# --- e^x and 2^x: 2^(k/128) times a polynomial.
N = 128
high = short(LN2 / N, 34)
exp = [near(N / LN2), 6755399441055744.0, high, near(LN2 / N - D(high)),
       0.5, near(ONE / 6), near(ONE / 24), near(ONE / 120),
       6755399441055744.0 / N, near(LN2), near(LN2 ** 2 / 2), near(LN2 ** 3 / 6), near(LN2 ** 4 / 24), near(LN2 ** 5 / 120),
       near(LN2 / N), 0.0]
for i in range(N):
    exact = (LN2 * i / N).exp()
    rounded = near(exact)
    exp += [near(exact / D(rounded) - 1), (word(rounded) - (i << 45)) % 2 ** 64]
table("EXP", ["e^x and 2^x: 128 / ln 2, the rounding constant 1.5 2^52, ln 2 / 128 in",
              "two parts, 1/2!, 1/3!, 1/4!, 1/5!; for 2^x: the constant / 128 and",
              "ln^n 2 / n!; ln 2 / 128. From 16 on, for i of 128: what 2^(i/128) is above its",
              "double, relative, and the double's bits less i 2^45."], exp)

# --- the logarithms: x = 2^k z, z in 128 intervals; 1/c to 12 bits.
OFF = 0x3FE60AAAAAAA0000
inverse2, inverse10 = 1 / LN2, 1 / LN10
b2, b10 = short(inverse2, 26), short(inverse10, 26)
lg2 = LN2 / LN10
ln2_high, lg2_high = grid(LN2, -42), grid(lg2, -42)
log = [ln2_high, near(LN2 - D(ln2_high)), lg2_high, near(lg2 - D(lg2_high)),
       b2, near(inverse2 - D(b2)), b10, near(inverse10 - D(b10))]
for n in range(2, 10):
    log.append(near((ONE if n % 2 else -ONE) / n))
for n in range(2, 9):
    log.append(near((ONE if n % 2 else -ONE) / n * inverse2))
log.append(1.0)
for n in range(2, 9):
    log.append(near((ONE if n % 2 else -ONE) / n * inverse10))
log.append(near(inverse2))
assert len(log) == 32
for i in range(N):
    # The interval's ends, as the function finds it.
    low = OFF + (i << 45)
    ends = []
    for at in (low, low + (1 << 45) - 1):
        ends.append(D(struct.unpack("<d", struct.pack("<Q", at))[0]))
    if ends[0] <= 1 <= ends[1]:
        inverse = 1.0
    else:
        inverse = short(2 / (ends[0] + ends[1]), 12)
    worst = max(abs(e * D(inverse) - 1) for e in ends)
    assert worst < D("0.0052"), (i, worst)
    c = -D(inverse).ln() if inverse != 1.0 else D(0)
    row = [inverse]
    for value in (c, c * inverse2, c * inverse10):
        part = grid(value, -42)
        row += [part, near(value - D(part))]
    log += row + [0.0]
table("LOG", ["The logarithms: ln 2 and log10 2 in two parts each, 1 / ln 2 and 1 / ln 10",
              "in two parts each (the first of 26 bits); from 8 on the series of",
              "ln(1 + r) from r^2 to r^9, from 16 on that of log2 to r^8 and 1, from 24 on",
              "that of log10, 1 / ln 2. From 32 on, eight words for each of 128 intervals: 1/c to",
              "12 bits, and ln c, log2 c and log10 c in two parts each."], log)

# --- sine and cosine: x = k pi / 64 + r, 128 rows a turn.
step = PI / 64
first = short(step, 28)
second = short(step - D(first), 28)
half = step / 2
sin3 = fit(lambda z: (sine(z.sqrt()) - z.sqrt()) / (z * z.sqrt()), D(0), half * half, 3)
cos2 = fit(lambda z: (cosine_of(z.sqrt()) - 1) / z, D(0), half * half, 3)
turn = [near(1 / step), 6755399441055744.0, first, second, near(step - D(first) - D(second))]
turn += [near(c) for c in sin3] + [near(c) for c in cos2]
turn += [near(step - D(first)), -0.5, near(-ONE / 6), near(ONE / 24), near(step - D(first) - D(near(step - D(first))))]
turn += [0.0] * (16 - len(turn))
quarter = {0: ONE, 1: D(0), 2: -ONE, 3: D(0)}
for i in range(128):
    if i % 32 == 0:
        s, c = quarter[(i // 32 + 3) % 4], quarter[i // 32]
    else:
        s, c = sine(step * i), cosine_of(step * i)
    c0 = short(c, 26)
    turn += [near(s), near(s - D(near(s))), c0, near(c - D(c0))]
table("TURN", ["Sine and cosine: 64 / pi, the rounding constant, pi / 64 in three parts",
               "(28 bits, 28 bits, a double), three coefficients of (sin r - r) / r^3 and",
               "three of (cos r - 1) / r^2 in r^2; for the float functions pi / 64 less its",
               "first part, -1/2, -1/6 and 1/24; what that first difference leaves out. From 16 on, for each of the 128 steps",
               "of a turn: its sine and what the double leaves out, its cosine's first",
               "26 bits and the rest."], turn)

# --- the arc tangent: atan(k / 32) on each of the four quadrants' bases.
arc = [32.0, 1 / 32, near(-ONE / 3), near(ONE / 5), near(-ONE / 7), near(ONE / 9), 1.0, 0x42000000]
for base, sign in ((D(0), 1), (PI / 2, -1), (PI, -1), (PI / 2, 1)):
    for k in range(33):
        value = base + sign * arctan(D(k) / 32)
        arc += [near(value), near(value - D(near(value)))]
table("ARC", ["The arc tangent: 32, 1/32, its series from t^3 to t^9, 1, 32 as a float. From 8 on, for",
              "k = 0..32, atan(k/32), then pi/2 less it, pi less it, pi/2 and it: each a",
              "double and what that leaves out."], arc)


# --- the arc sine: (asin s - s) / s^3 in z = s^2 <= 1/4.
def arc_sine_rest(z):
    total, factor, n = D(0), ONE, 1
    while factor > D(10) ** -70:
        factor = factor * (2 * n - 1) / (2 * n) * (z if n > 1 else ONE)
        total += factor / (2 * n + 1)
        n += 1
    return total


getcontext().prec = 110
table("ARCSINE", ["The arc sine: (asin s - s) / s^3 as a polynomial in s^2 for s <= 1/2."],
      [near(c) for c in fit(arc_sine_rest, D(0), ONE / 4, 14)] + [0.0, 0.0])
getcontext().prec = 80

# --- the error function.
TWO_OVER_ROOT = 2 / PI.sqrt()


def erf_series(x):
    """erf(x) by its series (110 digits absorb what cancels up to x = 9)."""
    total, term, n = D(0), x, 0
    while abs(term) > D(10) ** -100:
        total += term / (2 * n + 1)
        n += 1
        term = -term * x * x / n
    return total * TWO_OVER_ROOT


def scaled_erfc(x):
    """e^(x^2) erfc(x)."""
    if x < 8:
        return (1 - erf_series(x)) * (x * x).exp()
    f = ONE
    for k in range(400, 0, -1):
        f = 1 + D(k) / (2 * x * x) / f
    return 1 / (x * PI.sqrt() * f)


getcontext().prec = 110
small = fit(lambda z: (erf_series(z.sqrt()) / z.sqrt() - TWO_OVER_ROOT) / z, D(0), ONE / 4, 8)
erf = [near(TWO_OVER_ROOT - 1), 0.0] + [near(c) for c in small] + [0.0] * 6
for k in range(8, 97):
    c = D(k) / 16
    value = erf_series(c)
    # Taylor's coefficients: erf' = 2/sqrt(pi) e^(-x^2), and y' = -2 x y.
    taylor = [value, TWO_OVER_ROOT * (-c * c).exp()]
    derivative = [taylor[1], -2 * c * taylor[1]]
    for n in range(2, 12):
        derivative.append(-2 * (c * derivative[n - 1] + derivative[n - 2]) / n)
    for n in range(1, 11):
        if n > 1:
            taylor.append(derivative[n - 1] / n)
    erf += [near(value), near(value - D(near(value)))] + [near(t) for t in taylor[1:]]
table("ERF", ["erf: 2 / sqrt(pi) - 1, from 2 on eight coefficients in x^2 for x <= 1/2; from",
              "16 on, for k = 8..96, erf(k/16) in two parts and ten coefficients in x - k/16."], erf)
erfc = []
for k in range(64):
    middle = (D(k) + ONE / 2) / 64
    width = ONE / 128
    if k < 4:
        # (x beyond 28.)
        erfc += [0.0] * 12
        continue
    erfc += [near(c) for c in fit(lambda h: scaled_erfc(2 / (middle + h) - 2), -width, width, 12)]
table("ERFC", ["e^(x^2) erfc(x) by t = 2/(2 + x), for each of 64 parts of [0, 1] twelve",
               "coefficients in t less the part's middle."], erfc)
getcontext().prec = 80

text = """// Written by tools/libm_tables.py: the tables of elementary.mlx, doubles as
// their bits.

""" + "\n\n".join(tables) + "\n"
if "--check" in sys.argv[1:]:
    if OUT.read_text() != text:
        sys.exit("libm_tables.py: compiler/libc/libm_tables.mlx is not what this script writes")
    print("ok   libm's tables are what tools/libm_tables.py writes")
else:
    OUT.write_text(text)
