#!/usr/bin/env python3
"""A random C++ program of small functions on structs of bit-fields: fields
of every width and type at every place, some across the bytes, words and
double words they are read through, between ordinary members; set to
constants and values, changed in place, compared, asked about together,
copied from a struct to the same or another field of another, which may be
the same object, several of them one after the other. (What is one flag to
the program is a load, a mask and a store of a byte or a word to the
compiler, which puts them together again where they meet.)

    random_fields.py SEED [FUNCTIONS]      the program

Every operation is defined for g++ -fwrapv -fno-strict-aliasing (a value
that does not fit a field is cut), so a compiler's output is right when it
is another's. (tools/check_fx_random.sh builds them and compares.)"""
import random
import sys

TYPES = [("bool", 1), ("unsigned char", 8), ("signed char", 8), ("unsigned short", 16), ("short", 16),
         ("unsigned", 32), ("unsigned", 32), ("int", 32), ("unsigned long", 64), ("long", 64), ("Colour", 8)]
RESULTS = ["int", "unsigned", "long", "unsigned long", "bool", "unsigned char", "short"]


class Struct:
    def __init__(self, r, number):
        self.name = "S%d" % number
        self.fields = []        # (name, type, bits, plain)
        lines = []
        for k in range(r.randrange(3, 11)):
            ty, most = r.choice(TYPES)
            if r.random() < 0.14:
                self.fields.append(("m%d" % k, ty, most, True))
                lines.append("%s m%d;" % (ty, k))
                continue
            bits = 1 if most == 1 else r.choice([1, 1, 1, 2, 3, 4, 5, 7, 8, 9, 12, 15, 16, 17, 24, 29, 31, 32, 33, 40, 48, 63, 64])
            if bits > most: bits = r.randrange(1, most + 1)
            if ty == "Colour" and bits < 3: bits = 3
            if ty in ("signed char", "short", "int", "long") and bits == 1: bits = 2
            self.fields.append(("b%d" % k, ty, bits, False))
            lines.append("%s b%d : %d;" % (ty, k, bits))
            if r.random() < 0.05: lines.append("unsigned : 0;")
        self.text = "struct %s { %s };" % (self.name, " ".join(lines))


def main():
    seed = int(sys.argv[1])
    functions = int(sys.argv[2]) if len(sys.argv) > 2 else 110
    r = random.Random(seed)
    structs = [Struct(r, k) for k in range(12)]
    out = ["// random_fields.py %d" % seed, "#include <stdio.h>", "#include <string.h>",
           "enum Colour : unsigned char { RED, GREEN, BLUE, WHITE, BLACK };",
           "static unsigned long seen; static volatile int far_away;",
           "__attribute__((noinline)) static long other(long a) { seen = seen * 3 + (unsigned long)a; return a ^ far_away; }"]
    out += [s.text for s in structs]
    # What is written into fields one after the other in a body that is copied.
    calls = []

    for number in range(functions):
        s = r.choice(structs)
        t = s if r.random() < 0.6 else r.choice(structs)
        volatile = r.random() < 0.06
        rounds = [0]

        def pick(of): return r.choice(of.fields)

        def number_for(field):
            _, ty, bits, _ = field
            k = r.random()
            v = r.choice([0, 1, (1 << bits) - 1, 1 << (bits - 1), r.getrandbits(bits)]) if k < 0.9 else r.getrandbits(64)
            return "(%s)%dul" % (ty, v) if ty != "Colour" else "(Colour)%d" % (v % 5)

        def into(field, value):
            _, ty, _, _ = field
            if ty == "bool": return "(%s) & 1" % value
            if ty == "Colour": return "(Colour)((unsigned)(%s) %% 5)" % value
            return "(%s)(%s)" % (ty, value)

        def of(who, field): return "%s->%s" % (who, field[0]) if not who.endswith("]") else "%s.%s" % (who, field[0])

        def who_p(): return "p" if r.random() < 0.8 else "p[%s]" % r.choice(["1", "x & 1", "y & 1"])
        def who_q(): return "q" if r.random() < 0.8 else "q[%s]" % r.choice(["1", "x & 1"])

        def value(depth=0):
            k = r.random()
            if k < 0.34: return of(who_p(), pick(s))
            if k < 0.6: return of(who_q(), pick(t))
            if k < 0.75: return r.choice(["x", "y", "(int)x", "(unsigned char)y"])
            if k < 0.84 or depth > 1: return str(r.choice([0, 1, 2, 3, 7, 8, 100, 255, 65536]))
            return "(%s %s %s)" % (value(depth + 1), r.choice("+-*&|^"), value(depth + 1))

        def test():
            k = r.random()
            f = pick(s)
            if k < 0.35: return "%s%s" % (r.choice(["", "!"]), of(who_p(), f))
            if k < 0.7: return "%s %s %s" % (of(who_p(), f), r.choice(["==", "!=", "<", ">=", ">"]), number_for(f))
            if k < 0.85: return "%s %s %s" % (of(who_p(), f), r.choice(["==", "!=", "<"]), of(who_q(), f if t is s else pick(t)))
            return "(%s & %d)" % (value(), 1 << r.randrange(8))

        def tests():
            some = [test() for _ in range(r.choice([1, 1, 2, 2, 3]))]
            return r.choice([" && ", " || "]).join(some)

        def statement(depth=0):
            k = r.random()
            f = pick(s)
            place = of(who_p(), f)
            if k < 0.22: return "%s = %s;" % (place, number_for(f))
            if k < 0.40: return "%s = %s;" % (place, into(f, value()))
            if k < 0.56:
                g = f if t is s and r.random() < 0.7 else pick(t)
                return "%s = %s;" % (place, into(f, of(who_q(), g)))
            if k < 0.68:
                if f[1] in ("bool", "Colour"): return "%s = %s;" % (place, "%s ^ %s" % (place, "(x & 1)") if f[1] == "bool" else "(%s == RED ? BLUE : GREEN)" % place)
                return "%s %s= %s;" % (place, r.choice(["+", "-", "&", "|", "^", "*"]), r.choice([value(), "1", number_for(f)]))
            if k < 0.72 and f[1] not in ("bool", "Colour"): return "%s%s;" % (place, r.choice(["++", "--"]))
            if k < 0.78: return "%s = %s;" % (place, "(%s)" % tests() if f[1] == "bool" else into(f, "(%s) ? 3 : %s" % (tests(), value())))
            if k < 0.83 and not volatile: return "*%s = *%s;" % (("p", "q") if t is s else ("p", "(p + 1)"))
            if k < 0.86: return "other(%s);" % value()
            if k < 0.95 and depth < 2: return "if (%s) { %s }%s" % (tests(), " ".join(statement(depth + 1) for _ in range(r.randrange(1, 4))), " else { %s }" % statement(depth + 1) if r.random() < 0.4 else "")
            if depth < 1:
                rounds[0] += 1
                return "for (int i = 0; i < 3; i++) { %s }" % " ".join(statement(depth + 1) for _ in range(r.randrange(1, 3)))
            return "seen += (unsigned long)%s;" % value()

        body = " ".join(statement() for _ in range(r.choice([1, 1, 2, 2, 3, 4, 6])))
        result = r.choice(RESULTS)
        way = r.random()
        if way < 0.4: last = "return (%s)%s;" % (result, value())
        elif way < 0.6: last = "return %s;" % tests()
        elif way < 0.8: last = "if (%s) return %s; return %s;" % (tests(), r.choice(["1", "x", "other(3)"]), r.choice(["2", "y", "other(y)"]))
        else: last = "%s w = %s%s; w.%s = %s; return (%s)(w.%s + w.%s);" % ((s.name, "*p" if not volatile else s.name + "{}", "") + (lambda f: (f[0], number_for(f)))(pick(s)) + (result, pick(s)[0], pick(s)[0]))
        head = "noinline" if r.random() < 0.8 else "always_inline"
        out.append("__attribute__((%s)) static %s%s f%d(%s%s *p, %s *q, %s x, long y) { %s %s }" % (head, "inline " if head[0] == "a" else "", result, number, "volatile " if volatile else "", s.name, t.name, r.choice(["int", "unsigned", "long", "bool"]), body, last))
        calls.append("RUN(%d, %s, %s)" % (number, s.name, t.name))
    out.append("""static unsigned long next_random = %dul;
static unsigned long draw(void) { next_random = next_random * 6364136223846793005ul + 1442695040888963407ul; unsigned long a = next_random >> 13 ^ next_random >> 41; return (a & 7) == 0 ? 0 : (a & 7) == 1 ? ~0ul : a * 0x9E3779B97F4A7C15ul; }
// Each field gets a value it can have (a bool is 0 or 1, an enumerator one of five).
""" % (seed * 2 + 1))
    for s in structs:
        sets = " ".join("p->%s = %s;" % (n, "draw() & 1" if ty == "bool" else "(Colour)(draw() % 5)" if ty == "Colour" else "(%s)draw()" % ty) for n, ty, _, _ in s.fields)
        sums = " ".join("h = h * 1000003 + (unsigned long)p->%s;" % n for n, _, _, _ in s.fields)
        out.append("static void fill(%s *p) { memset(p, (int)draw() & 255, sizeof *p); %s }" % (s.name, sets))
        out.append("static unsigned long hash(const %s *p, unsigned long h) { %s return h; }" % (s.name, sums))
    out.append("""template<class A, class B> static A *same(A *a, B *) { return a; }
template<class A> static A *same(A *, A *b) { return b; }
template<class A, class B> static void alike(A *, B *) {}
template<class A> static void alike(A *a, A *b) { memcpy(b, a, 2 * sizeof *a); }
#define RUN(N, S, T) { unsigned long sum = 0; for (int i = 0; i < 60; i++) { S a[2]; T b[2]; fill(a); fill(a + 1); fill(b); fill(b + 1); \\
    if (i % 6 == 0) alike(a, b); S *p = i % 5 ? a : same(a, b); unsigned long x = draw(); \\
    sum = sum * 1000003 + (unsigned long)f##N(p, b, i & 1 ? x & 1 : x, (long)draw()); sum = hash(a, sum); sum = hash(a + 1, sum); sum = hash(b, sum); sum = hash(b + 1, sum) + seen; } printf("f" #N " %lx\\n", sum); }
int main() {""")
    out += ["    " + c for c in calls]
    out += ["    return 0;", "}"]
    print("\n".join(out))


if __name__ == "__main__":
    main()
