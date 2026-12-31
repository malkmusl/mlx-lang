# random_divisions.py MLX-FX COUNT SEED WORK-DIRECTORY: COUNT (at most 250)
# functions that divide by a constant (sdiv, srem, udiv, urem; the
# divisors small, at the edges of 2^k and random; the dividend 8, 16, 32,
# 33, 51, 63 or 64 bits wide; the remainder also only compared with 0) through the
# pass divide, each run on 300 dividends (edges, random ones, multiples
# of the divisors and their neighbours) and compared with the exact
# quotient. No division may be left.
import random, subprocess, sys
fx = sys.argv[1]; count = int(sys.argv[2]); R = random.Random(int(sys.argv[3]))
M = (1 << 64) - 1
def s64(x): x &= M; return x - (1 << 64) if x >> 63 else x
WIDE = {"zext8": 8, "zext16": 16, "zext32": 32, "sext8": -8, "sext16": -16, "sext32": -32, "": 0, "shr 1": 63, "shr 13": 51, "shr 31": 33, "shr 32": 32}
fns = []; text = []
def divisor():
    k = R.random()
    if k < 0.3: return R.randint(3, 200)
    if k < 0.5: return R.choice([3, 5, 6, 7, 9, 10, 11, 12, 13, 14, 25, 28, 60, 100, 125, 641, 1000, 1000000007, 2147483647, 2147483649, 4294967295, 4294967297, 0xAAAAAAAB, 0x7fffffffffffffff, 0x8000000000000001, 0xfffffffffffffffe, 0x5555555555555555])
    if k < 0.8: return (1 << R.randint(2, 63)) + R.randint(-3, 3)
    return R.getrandbits(R.randint(2, 64)) | 1
for i in range(count):
    d = divisor() & M; op = R.choice(["sdiv", "srem", "udiv", "urem"]); e = R.choice(list(WIDE)); neg = R.random() < 0.3
    if neg: d = -d & M
    if d in (0, 1, M): d = 7
    q = R.choice(["", "", "eq", "ne", "brif"])
    b = ["func @f%d sysv (int) -> (int) {" % i, "b0: ; entry", "  v0: i64 = param int 0"]
    x = "v0"
    if e.startswith("shr"): b += ["  v6: i64 = const " + e[4:], "  v1: i64 = shr v0, v6"]; x = "v1"
    elif e: b.append("  v1: i64 = %s v0" % e); x = "v1"
    b += ["  v2: i64 = const %d" % s64(d), "  v3: i64 = %s %s, v2" % (op, x)]
    if q in ("eq", "ne"): b += ["  v4: i64 = const 0", "  v5: i64 = icmp.%s v3, v4" % q, "  ret v5"]
    elif q == "brif": b += ["  v4: i64 = const 11", "  brif v3, b1, b2", "b1:", "  ret v4", "b2:", "  v5: i64 = const 22", "  ret v5"]
    else: b += ["  ret v3"]
    text += b + ["}"]; fns.append((op, d, e, q))
work = sys.argv[4]
open(work + "/div.fx", "w").write("\n".join(text) + "\n")
out = subprocess.run([fx, "pass", "divide,simplify,narrow,simplify,dce,clean", work + "/div.fx"], capture_output=True, text=True)
if out.returncode: print(out.stdout[-300:], out.stderr[-300:]); sys.exit("the pass fails")
open(work + "/div.out", "w").write(out.stdout)
left = sum(1 for l in out.stdout.split("\n") if any(" = %s " % o in l for o in ("sdiv", "srem", "udiv", "urem")))
def ext(x, e):
    w = WIDE[e]
    if w == 0: return x
    if e.startswith("shr"): return x >> int(e[4:])
    x &= (1 << abs(w)) - 1
    if w < 0 and x >> (-w - 1): x |= M ^ ((1 << -w) - 1)
    return x
def want(f, x):
    op, d, e, q = f; x = ext(x, e)
    if op[0] == "u": r = x // d if op == "udiv" else x % d
    else:
        a, b = s64(x), s64(d); k = abs(a) // abs(b); k = -k if (a < 0) != (b < 0) else k
        r = k if op == "sdiv" else a - k * b
    r &= M
    if q == "eq": return int(r == 0)
    if q == "ne": return int(r != 0)
    if q == "brif": return 11 if r else 22
    return r
inputs = [0, 1, 2, 127, 128, 255, 32767, 32768, 65535, 0x7fffffff, 0x80000000, 0xffffffff, 1 << 32, M >> 1, 1 << 63, M, M - 1]
while len(inputs) < 60: inputs.append(R.getrandbits(R.choice([8, 16, 31, 32, 33, 63, 64])))
ds = [f[1] for f in fns]
for k in range(60): x = R.choice(ds) * R.randint(1, 1 << R.randint(1, 40)); inputs += [x & M, (x - 1) & M, (x + 1) & M, -x & M]
bad = 0; tried = 0
for x in inputs:
    lines = subprocess.run([fx, "run", work + "/div.out", str(s64(x))], capture_output=True, text=True).stdout.strip().split("\n")
    assert len(lines) == len(fns), (len(lines), lines[:2])
    for i, l in enumerate(lines):
        a = l.split(); assert a[1] == "done", l
        tried += 1
        if int(a[3], 16) != want(fns[i], x):
            bad += 1
            if bad < 8: print("wrong", fns[i], "of", hex(x), ":", a[3], "not", hex(want(fns[i], x)))
print("%d divisions by constants, %d values, %d wrong, %d divisions left" % (count, tried, bad, left))
sys.exit(1 if bad or left else 0)
