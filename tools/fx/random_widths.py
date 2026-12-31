#!/usr/bin/env python3
"""A random C program of small functions that read a place in memory and
use it as something else than it is: narrower, wider, of the other sign,
through one cast or several, in a sum, a compare, a test of bits, a
conversion to a float, a division, an address, or changed and written
back where it was. The fast back end reads such a load in place where its
reader lets it, and changes it there; whether it may is a question of the
widths and signs between the two, which a program of ints never asks.
Between the load and its reader there is now and then a store, a call or
a fence, the place is now and then volatile or atomic.

    random_widths.py SEED [FUNCTIONS]      the program

Every operation is defined for gcc -fwrapv -fno-strict-aliasing (counts
below the width, no conversion of a float that does not fit, no division
by 0), so a compiler's output is right when it is another's.
(tools/check_fx_random.sh builds them and compares.)"""
import random
import sys

INTS = ["signed char", "unsigned char", "short", "unsigned short", "int", "unsigned", "long", "unsigned long"]
BITS = {"signed char": 8, "unsigned char": 8, "short": 16, "unsigned short": 16, "int": 32, "unsigned": 32, "long": 64, "unsigned long": 64}
CONSTANTS = [0, 1, 2, 3, 5, 7, 8, 15, 16, 31, 100, 127, 128, 129, 200, 255, 256, 257, 32767, 32768, 65535, 65536, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFF, 0x100000000, 0x7FFFFFFFFFFFFFFF, 0x8000000000000000, 0xFFFFFFFFFFFFFF80, 0xFFFFFFFFFFFF8000, 0xFFFFFFFF80000000, 0xFFFFFFFFFFFFFFFF]


def main():
    seed = int(sys.argv[1])
    functions = int(sys.argv[2]) if len(sys.argv) > 2 else 120
    r = random.Random(seed)
    out = ["// random_widths.py %d" % seed, "#include <stdio.h>", "#include <string.h>",
           "typedef union { unsigned long all[4]; double d[4]; float f[8]; unsigned char bytes[32]; } Place;",
           "static volatile int far_away; static long table[256]; static unsigned long seen;",
           "__attribute__((noinline)) static long other(long a) { seen = seen * 3 + (unsigned long)a; return a ^ far_away; }"]

    p_type = [None]

    def constant(ty=None):
        k = r.random()
        value = r.choice(CONSTANTS) if k < 0.6 else r.getrandbits(r.choice([8, 16, 32, 64])) if k < 0.72 else mask()
        return "((%s)%dul)" % (ty or r.choice(INTS), value)

    def mask():
        # One bit, a few in a row, all but these: what a flag is set, cleared and asked about with.
        low = r.randrange(64)
        few = ((1 << r.choice([1, 1, 1, 2, 3, 8, 16])) - 1) << low
        return (few if r.random() < 0.4 else ~few) & 0xFFFFFFFFFFFFFFFF

    def near():
        # A type as wide as the place, of either sign, as often as any other.
        return r.choice([t for t in INTS if BITS[t] == BITS[p_type[0]]]) if r.random() < 0.5 else r.choice(INTS)

    def casts(what, most=2):
        for _ in range(r.randrange(most + 1)):
            what = "(%s)%s" % (near(), what)
        return what

    def narrowed(what):
        # The value of the place, with something done to it that keeps it its reader's.
        k = r.random()
        if k < 0.7:
            return casts(what)
        if k < 0.78:
            return "(%s & %s)" % (casts(what), constant())
        if k < 0.86:
            t = r.choice(INTS)
            return "((%s)%s >> %d)" % (t, casts(what, 1), r.randrange(BITS[t]))
        if k < 0.92:
            t = r.choice(["unsigned", "unsigned long"])
            return "((%s)%s << %d)" % (t, casts(what, 1), r.randrange(BITS[t]))
        return "(%s + %s)" % (casts(what), constant())

    def between():
        k = r.random()
        if k < 0.75:
            return ""
        if k < 0.80:
            return " *s = (%s)y;" % s_type[0]
        if k < 0.85:
            return " other(y);"
        if k < 0.88:
            return " __atomic_thread_fence(__ATOMIC_SEQ_CST);"
        if k < 0.92:
            return " asm volatile(\"\" : : : \"memory\");"
        if k < 0.96:
            return " p[1] = (%s)x;" % p_type[0]
        return " far_away = (int)x;"

    q_type = [None]
    s_type = [None]
    calls = []
    for number in range(functions):
        p_type[0] = r.choice(INTS)
        q_type[0] = r.choice(INTS)
        s_type[0] = r.choice(INTS)
        qualified = r.choice(["", "", "", "", "", "", "volatile "])
        at = r.choice(["*p", "*p", "p[1]", "p[y & 3]", "*(p + (unsigned char)y % 3)"])
        atomic = r.random() < 0.06
        load = "__atomic_load_n(&%s, __ATOMIC_%s)" % (at, r.choice(["RELAXED", "ACQUIRE", "SEQ_CST"])) if atomic else at
        x_type = r.choice(INTS)
        result = r.choice(INTS)
        x = r.choice(["x", "x", casts("x", 1), constant()])
        kind = r.randrange(26)
        first = "" if r.random() < 0.55 else "%s v = %s;%s" % (p_type[0], load, between())
        value = load if first == "" else "v"
        e = narrowed(value)
        compare = r.choice(["==", "!=", "<", "<=", ">", ">="])
        if kind == 0:
            body = "return (%s)(%s %s %s);" % (result, e, r.choice("+-*&|^"), x)
        elif kind == 1:
            body = "return (%s)(%s %s %s);" % (result, x, r.choice("+-*&|^"), e)
        elif kind == 2:
            body = "return %s %s %s;" % (e, compare, x)
        elif kind == 3:
            body = "if (%s %s %s) return %s; return %s;" % (e, compare, x, r.choice(["1", "y", "other(y)"]), r.choice(["2", "x", "other(x)"]))
        elif kind in (4, 5, 6):
            op = r.choice(["+", "-", "&", "|", "^", ">>", "<<", "*"])
            c = near()
            if r.random() < 0.6:
                e, first = casts(load, 1), ""
            with_ = str(r.randrange(BITS["int" if BITS[c] < 32 else c])) if op in (">>", "<<") else x
            left = "(%s)%s" % (c, e) if op != "<<" else "(%s)%s" % ("unsigned" if BITS[c] < 64 else "unsigned long", e)
            body = "%s = (%s)%s(%s %s %s); return (%s)y;" % (at, p_type[0], r.choice(["", "(%s)" % r.choice(INTS)]), left, op, with_, result)
        elif kind == 7:
            body = "%s %s= %s; return (%s)y;" % (at, r.choice("+-&|^*"), x, result)
        elif kind == 8:
            body = "return (%s >> %d) & 1;" % (e, r.randrange(BITS["int"])) if r.random() < 0.5 else "return (%s & (1ul << %d)) %s 0 ? (%s)x : (%s)y;" % (e, r.randrange(64), r.choice(["!=", "=="]), result, result)
        elif kind == 9:
            body = "if ((unsigned long)%s >> (x & 63) & 1) return %s; return 5;" % (e, r.choice(["9", "other(y)", "y"]))
        elif kind == 10:
            body = "return (long)((double)%s %s 0.5 * 4);" % (casts(value, 2) if BITS[p_type[0]] < 64 else "(int)" + value, r.choice("+-*"))
        elif kind == 11:
            body = "%s f = (%s)%s; return (f %s (%s)%s) * 2 + (f %s 3);" % (("double", "double", e, compare, "double", x, r.choice(["<", ">"])) if r.random() < 0.6 else ("float", "float", e, compare, "float", x, r.choice(["<", ">"])))
        elif kind == 12:
            body = "s[1] = (%s)%s; return s[1];" % (s_type[0], e)
        elif kind == 13:
            body = "return table[(unsigned char)%s] + table[%s & 255];" % (e, x)
        elif kind == 14:
            body = "return %s %s %s ? (%s)%s : (%s)y;" % (e, compare, x, result, casts(value) if first else casts(at), result)
        elif kind == 15:
            t = r.choice(INTS[4:])
            body = "%s d = (%s)%s; if (d == 0 || d == (%s)-1) d = 3; return (long)((%s)x %s d);" % (t, t, e, t, t, r.choice("/%"))
        elif kind == 16:
            body = "return (long)((%s)%s %s %d);" % (r.choice(INTS), e, r.choice("/%"), r.choice([2, 3, 7, 8, 10, 100, 1000, 4096]))
        elif kind == 17:
            body = "return (%s)%s %s (%s)%s;" % (r.choice(INTS), value, compare, r.choice(INTS), r.choice(["*q", "q[1]", "q[y & 3]"]))
        elif kind == 18:
            body = "return %s;" % r.choice(["__builtin_popcountl(%s)", "__builtin_ctzl((unsigned long)%s | 1ul << 63)", "__builtin_clz((unsigned)%s | 1)", "__builtin_bswap32(%s)", "__builtin_bswap64(%s)", "__builtin_bswap16(%s)", "(unsigned)%s << 24 | (unsigned)x >> 8"]).replace("%s", e)
        elif kind == 19:
            body = "long sum = 0; for (int i = 0; i < 4; i++) { sum += (%s)p[i]; if (%s %s %s) sum ^= i; } return sum;" % (r.choice(INTS), casts("p[i]"), compare, x)
        elif kind == 20:
            body = "if (%s) return %s; return (%s)x;" % (r.choice(["%s", "!%s"]) % e, r.choice(["other(y)", "7", "%s" % casts(value if first else at)]), result)
        elif kind == 21:
            one, low = r.choice([("1u", 31), ("1ul", 63)])
            count = r.choice(["(x & %d)" % low, "(y & %d)" % low, "((unsigned)y >> 3 & %d)" % low, str(r.randrange(low + 1))])
            body = "%s; return %s;" % (r.choice(["%s |= %s << %s", "%s &= ~(%s << %s)", "%s ^= %s << %s"]) % (at, one, count), r.choice(["(%s)y" % result, "(%s)%s" % (result, at), "%s & 1" % x]))
        elif kind == 22:
            body = "%s = %s %s %s; return %s;" % (r.choice([at, "s[1]", "*q"]), e, compare, x, r.choice(["(%s)y" % result, "s[1]", "%s %s %s" % (x, compare, value)]))
        elif kind == 23:
            t = r.choice(["int", "long"])
            body = "double *d = (double *)p; %s return d[y & 3] > -1e9 && d[y & 3] < 1e9 ? (long)(%s)d[y & 3] : %s;" % (r.choice(["", "d[1] += 1.5;", "d[y & 3] = d[y & 3] * 0.5;"]), t, r.choice(["7", "(long)x", "other(y)"]))
        elif kind == 24:
            wide, low = r.choice([("unsigned", 31), ("unsigned long", 63)])
            body = "if (%s((%s)%s >> (%s & %d) & 1)) return %s; return (%s)x;" % (r.choice(["", "!"]), wide, e, r.choice(["x", "y"]), low, r.choice(["9", "other(y)", "y"]), result)
        else:
            body = "return (%s)(%s + (%s)%s * %s);" % (result, x, r.choice(["unsigned", "unsigned long", "unsigned char"]), e, r.choice(["2", "4", "8", "3", "5"]))
        out.append("__attribute__((noinline)) static %s f%d(%s%s *p, %s *q, %s *s, %s x, long y) { %s%s }"
                   % (r.choice([result, "long"]), number, qualified, p_type[0], q_type[0], s_type[0], x_type, first + " " if first else "", body))
        calls.append("RUN(%d, %s, %s, %s, %s)" % (number, p_type[0], q_type[0], s_type[0], x_type))
    out.append("""static const unsigned long edge[] = {0, 1, 0x7F, 0x80, 0xFF, 0x7FFF, 0x8000, 0xFFFF, 0x7FFFFFFF, 0x80000000ul, 0xFFFFFFFFul, 0x100000000ul, 0x7FFFFFFFFFFFFFFFul, 0x8000000000000000ul, 0xFFFFFFFFFFFFFFFFul, 0xFEDCBA9876543210ul, 0x0123456789ABCDEFul, 0x8080808080808080ul, 0xFFFFFFFFFFFFFF80ul, 0x00000080FFFF8000ul};
static unsigned long next_random = %dul;
static unsigned long draw(void) { next_random = next_random * 6364136223846793005ul + 1442695040888963407ul; unsigned long a = next_random >> 13 ^ next_random >> 41; return (a & 7) < 5 ? edge[(a >> 3) %% 20] : a * 0x9E3779B97F4A7C15ul; }
#define RUN(N, P, Q, S, X) { unsigned long sum = 0; for (int i = 0; i < 160; i++) { Place a, b, c; for (int k = 0; k < 4; k++) { a.all[k] = draw(); b.all[k] = (i & 3) == 0 ? a.all[k] : draw(); c.all[k] = draw(); } unsigned long x = i %% 5 == 0 ? a.all[0] : draw(); \\
    sum = sum * 1000003 + (unsigned long)f##N((P *)&a, (Q *)&b, (S *)(i %% 7 == 0 ? &a : &c), (X)x, (long)draw()); for (int k = 0; k < 4; k++) sum = sum * 31 + (a.all[k] ^ b.all[k] * 3 ^ c.all[k] * 5); sum += seen; } printf("f" #N " %%lx\\n", sum); }
int main(void) {
    for (int i = 0; i < 256; i++) table[i] = i * 0x0101010101010101l ^ i << 9;""" % (seed * 2 + 1))
    out += ["    " + c for c in calls]
    out += ["    return 0;", "}"]
    print("\n".join(out))


if __name__ == "__main__":
    main()
