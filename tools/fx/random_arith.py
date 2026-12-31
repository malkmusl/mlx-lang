#!/usr/bin/env python3
"""random_arith.py SEED [FUNCTIONS]: a C program of many small functions on
edge values, for the folding passes and the selection of instructions:
constants at the edges, narrow types, shifts by constants, divisions by
constants, comparisons of comparisons, selects, bit tests, small loops with
constant steps, loads through scaled indices, floats beside integers.
Each function's results on a table of edge values go into one hash, printed."""
import random, sys

INT = [("signed char", 8, 1), ("unsigned char", 8, 0), ("short", 16, 1), ("unsigned short", 16, 0),
       ("int", 32, 1), ("unsigned", 32, 0), ("long", 64, 1), ("unsigned long", 64, 0)]
WIDE = INT[4:]
EDGE = [0, 1, 2, 3, 4, 5, 7, 8, 9, 10, 12, 15, 16, 24, 31, 32, 63, 64, 100, 127, 128, 129, 255, 256, 257, 511, 1000, 4095, 4096,
        32767, 32768, 65535, 65536, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFF, 0x100000000, 0x7FFFFFFFFFFFFFFF, 0x8000000000000000, 0xFFFFFFFFFFFFFFFF]


class Gen:
    def __init__(self, seed, functions):
        self.r = random.Random(seed)
        self.functions = functions

    def number(self, t):
        name, bits, signed = t
        r = self.r
        value = r.choice(EDGE) if r.random() < 0.7 else r.getrandbits(bits)
        if r.random() < 0.35: value = -value
        value &= (1 << bits) - 1
        if signed and value >> (bits - 1): value -= 1 << bits
        if signed and value == -(1 << (bits - 1)): return f"(({name})({value + 1}{'l' if bits == 64 else ''} - 1))"
        suffix = ("" if signed else "u") + ("l" if bits == 64 else "")
        return f"(({name}){value}{suffix})"

    def leaf(self):
        r = self.r
        if r.random() < 0.3: return self.number(r.choice(INT))
        return r.choice(self.names)

    def expression(self, depth):
        r = self.r
        if depth <= 0 or r.random() < 0.1: return self.leaf()
        t = r.choice(WIDE)
        name, bits, signed = t
        a = lambda: self.expression(depth - 1)
        k = r.random()
        if k < 0.16: return f"(({r.choice(INT)[0]}){a()})"
        if k < 0.40: return f"(({name}){a()} {r.choice(['+', '-', '*', '&', '|', '^'])} ({name}){a()})"
        if k < 0.46: return f"(({name}){a()} {r.choice(['+', '-', '*', '&', '|', '^'])} {self.number(t)})"
        if k < 0.60:
            amount = str(r.randrange(bits)) if r.random() < 0.75 else f"((unsigned){a()} & {bits - 1})"
            return f"(({name}){a()} {r.choice(['<<', '>>'])} {amount})"
        if k < 0.66:
            by = r.choice([2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 16, 24, 25, 60, 64, 100, 125, 127, 128, 255, 256, 641, 1000, 1024, 3600, 65535, 65536, 1000000, 0x7FFFFFFF])
            if signed and r.random() < 0.3: by = -by
            return f"(({name}){a()} {r.choice(['/', '%'])} ({name}){by})"
        if k < 0.69: return f"(({name}){a()} {r.choice(['/', '%'])} ({name})(({name}){a()} & 1023 | 1))"
        if k < 0.82:
            left, right = a(), (self.number(t) if r.random() < 0.6 else a())
            return f"(({name}){left} {r.choice(['<', '<=', '>', '>=', '==', '!='])} ({name}){right})"
        if k < 0.90:
            # (Both arms of one type.)
            return f"({a()} ? ({name}){a()} : ({name}){a()})"
        if k < 0.93: return f"({r.choice(['!', '!!', '~', '-'])}{'(' + name + ')'}{a()})"
        if k < 0.95: return f"({a()} {r.choice(['&&', '||'])} {a()})"
        if k < 0.97: return f"table[(unsigned){a()} & 15]"
        if k < 0.985: return f"(({name})(int)((double)(int){a()} * {r.choice(['0.5', '-0.5', '0.25', '1e-3'])}))"
        return f"((float)(int){a()} {r.choice(['<', '<=', '>', '==', '!='])} (float)(int){a()})"

    def function(self, number):
        r = self.r
        types = [r.choice(INT) for _ in range(3)]
        self.names = ["a", "b", "c"]
        out = [f"static unsigned long f{number}({types[0][0]} a, {types[1][0]} b, {types[2][0]} c) {{"]
        for i in range(r.randrange(4)):
            t = r.choice(INT)
            out.append(f"    {t[0]} v{i} = ({t[0]}){self.expression(r.randrange(1, 4))};")
            self.names.append(f"v{i}")
        shape = r.random()
        if shape < 0.35:
            t = r.choice(INT)
            step = r.choice([1, 1, 1, 2, 3, 4, 7, 8])
            count = r.choice([1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 17, 33])
            begin = r.choice([0, 0, 0, 1, -1, 5, 120, 250])
            it = r.choice(WIDE + [INT[2], INT[3]])
            out.append(f"    {t[0]} s = 0;")
            down = it[2] and r.random() < 0.3
            if down: head = f"for ({it[0]} i = {begin} + {count * step}; i > {begin}; i -= {step})"
            else: head = f"for ({it[0]} i = {max(begin, 0) if not it[2] else begin}; i < {(max(begin, 0) if not it[2] else begin) + count * step}; i += {step})"
            if r.random() < 0.3: head = f"for (int n = 0; n < ((int)c & 15); n++) for ({it[0]} i = (({it[0]})b & 31); i < 40; i += {step})"
            self.names += ["i", "s", "i", "s"]
            out.append(f"    {head} {{")
            if r.random() < 0.3: out.append(f"        if ({self.expression(2)}) {r.choice(['continue', 'break'])};")
            if r.random() < 0.3: out.append(f"        table[(unsigned)(i * {r.choice([1, 2, 3, 5])} + {r.randrange(20)}) & 15] {r.choice(['=', '+=', '^=', '|='])} {self.expression(1)};")
            out.append(f"        s = ({t[0]})(s {r.choice(['+', '-', '^', '*', '|'])} {self.expression(2)});")
            out.append("    }")
            self.names = self.names[:-4] + ["s"]
        elif shape < 0.5:
            t = r.choice(WIDE)
            out.append(f"    {t[0]} s = 1;")
            out.append(f"    switch (({r.choice(INT)[0]}){self.expression(1)}{r.choice(['', ' & 7', ' & 15', ' % 5'])}) {{")
            base = r.choice([0, 0, -3, 100, 126, 250])
            for i in range(r.randrange(2, 9)):
                value = base + (i if r.random() < 0.8 else i * 37 + 1000)
                out.append(f"    case {value}: s {r.choice(['=', '+=', '^='])} {self.expression(1)}; {r.choice(['break;', 'break;', ''])}")
            if r.random() < 0.6: out.append(f"    default: s = {self.expression(1)};")
            out.append("    }")
            self.names.append("s")
            seen = set()
            keep = []
            for line in out:
                if line.startswith("    case "):
                    label = line.split(":")[0]
                    if label in seen: continue
                    seen.add(label)
                keep.append(line)
            out = keep
        elif shape < 0.6:
            out.append(f"    if ({self.expression(2)}) {{ if ({self.expression(1)}) return {self.expression(1)}; }} else if ({self.expression(1)}) return (unsigned long){self.expression(2)};")
        out.append(f"    return (unsigned long){self.expression(3)};")
        out.append("}")
        return "\n".join(out), types

    def program(self):
        lines = ["int printf(const char *, ...);",
                 "static unsigned table[16] = {1, 2, 3, 0x80000000u, 0xFFFFFFFFu, 77, 0, 9, 1000, 12, 5, 0x7FFFFFFF, 255, 256, 65535, 65536};",
                 "static const long edge[24] = {0, 1, -1, 2, 7, -8, 31, 64, 127, 128, -128, 255, 256, 32767, -32768, 65535, 0x7FFFFFFF, -0x80000000l, 0xFFFFFFFFl, 0x100000000l, 0x7FFFFFFFFFFFFFFFl, -0x7FFFFFFFFFFFFFFFl - 1, 0x123456789ABCDEFl, -1000};",
                 "static unsigned long mix(unsigned long h, unsigned long v) { h ^= v + 0x9E3779B97F4A7C15ul + (h << 6) + (h >> 2); return h * 0xFF51AFD7ED558CCDul; }"]
        calls = []
        for number in range(self.functions):
            text, types = self.function(number)
            lines.append(text)
            calls.append(f"static void t{number}(void) {{ unsigned long h = {number}; for (int i = 0; i < 24; i++) for (int j = i & 1; j < 24; j += 3) h = mix(h, f{number}(({types[0][0]})edge[i], ({types[1][0]})edge[j], ({types[2][0]})edge[(i * 7 + j * 5) % 24])); for (int i = 0; i < 16; i++) h = mix(h, table[i]); printf(\"f{number} %lx\\n\", h); }}")
        lines += calls
        lines.append("int main(void) {")
        lines += [f"    t{n}();" for n in range(self.functions)]
        lines += ["    return 0;", "}"]
        return "\n".join(lines) + "\n"


if __name__ == "__main__":
    sys.stdout.write(Gen(int(sys.argv[1]), int(sys.argv[2]) if len(sys.argv) > 2 else 60).program())
