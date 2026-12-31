#!/usr/bin/env python3
"""random_memory.py SEED [FUNCTIONS]: a C program of many small functions on
memory, for the passes that forward, join, drop and move loads and stores
and that take objects apart: pointers that may meet at any offset, accesses
of 1 to 8 bytes over each other, copies and clearings of a few bytes, whole
structs beside their fields and bytes, rows of members read in one width
and written in another, locals whose address leaves in one
branch, volatile accesses, loops that read and write what others hold.
Each function's result and the memory it leaves go into one hash, printed
(compile the reference with -fno-strict-aliasing)."""
import random, sys

T = [("signed char", 1), ("unsigned char", 1), ("short", 2), ("unsigned short", 2), ("int", 4), ("unsigned", 4),
     ("long", 8), ("unsigned long", 8), ("float", 4), ("double", 8)]
INTS = T[:8]


class Gen:
    def __init__(self, seed, functions):
        self.r = random.Random(seed)
        self.functions = functions

    def place(self, size):
        """An address expression with `size` bytes behind it, as an unsigned char pointer."""
        r = self.r
        name, room = r.choice([area for area in self.areas if area[1] >= size])
        at = r.choice([0, 0, 1, 2, 4, 8, 12, 16, r.randrange(room - size + 1)])
        at = min(at, room - size)
        at -= at % r.choice([1, size, size])
        if room - size >= 8 and r.random() < 0.15:
            span = min(8, room - size + 1)
            return f"((unsigned char *){name} + ({r.choice(self.values)} & {({8: 7, 7: 3, 6: 3, 5: 3, 4: 3, 3: 1, 2: 1, 1: 0}[span])}))"
        return f"((unsigned char *){name} + {at})"

    def load(self):
        t, size = self.r.choice(T if self.r.random() < 0.25 else INTS)
        v = "volatile " if self.r.random() < 0.06 else ""
        if t in ("float", "double"): return f"bits_{t}(*({v}{t} *){self.place(size)})"
        return f"*({v}{t} *){self.place(size)}"

    def value(self):
        r = self.r
        k = r.random()
        if k < 0.35: return self.load()
        if k < 0.7: return r.choice(self.values)
        if k < 0.8: return str(r.choice([0, 0, 1, -1, 255, 0x1234, 0x7FFFFFFF, 0x0102030405060708]))
        return f"({self.value()} {r.choice(['+', '-', '^', '&', '|'])} {self.value()})"

    def statement(self, depth, loop):
        r = self.r
        k = r.random()
        pad = "    " * (3 - depth)
        if k < 0.34:
            t, size = r.choice(T if r.random() < 0.25 else INTS)
            v = "volatile " if r.random() < 0.06 else ""
            if t in ("float", "double"):
                other = self.place(size)
                return [f"{pad}*({v}{t} *){self.place(size)} = *({t} *){other};"]
            op = r.choice(["=", "=", "=", "=", "+=", "^=", "|="])
            return [f"{pad}*({v}{t} *){self.place(size)} {op} ({t}){self.value()};"]
        if k < 0.52:
            name = f"v{len(self.fresh)}"
            t = r.choice(INTS)[0]
            self.fresh.append((name, t))
            line = f"{pad}{name} = ({t}){self.value()};"
            self.values.append(name)
            return [line]
        if k < 0.60:
            size = r.choice([1, 2, 3, 4, 5, 7, 8, 9, 12, 15, 16, 17, 24, 31, 32])
            kind = r.random()
            if kind < 0.35: return [f"{pad}memset({self.place(size)}, {r.choice(['0', '0', '0', '255', self.values[0] + ' & 255'])}, {size});"]
            return [f"{pad}memmove({self.place(size)}, {self.place(size)}, {size});"]
        if k < 0.70:
            s = r.choice(["struct A", "struct B", "struct C"])
            size = {"struct A": 8, "struct B": 16, "struct C": 24}[s]
            kind = r.random()
            if kind < 0.5: return [f"{pad}{{ {s} x = *({s} *){self.place(size)}; {self.poke(s)}*({s} *){self.place(size)} = x; }}"]
            if kind < 0.75: return [f"{pad}*({s} *){self.place(size)} = make_{s[-1]}({self.value()}, {self.value()});"]
            return [f"{pad}sum += take_{s[-1]}(*({s} *){self.place(size)}, {self.value()});"]
        if k < 0.76:
            name = r.choice(self.areas)[0]
            return [f"{pad}if ({self.value()} & {r.choice([1, 2, 4])}) sum += leave((unsigned char *){name});"]
        if k < 0.78: return [f"{pad}sum = mix(sum, (unsigned long){self.value()});"]
        if k < 0.83:
            # Members decoded: a row read in one width and written in another.
            n = r.choice([2, 2, 3, 4, 8])
            (t, size), (u, wide) = r.choice(INTS), r.choice([x for x in INTS if x[1] * n <= 40])
            if size * n > 40: t, size = "unsigned char", 1
            name = f"r{self.rows}"
            self.rows += 1
            order = list(range(n))
            if r.random() < 0.3: r.shuffle(order)
            return [f"{pad}{{ {t} *{name} = ({t} *){self.place(size * n)}; {u} *{name}w = ({u} *){self.place(wide * n)};"] + \
                   [f"{pad}  {u} {', '.join(f'{name}_{i} = ({u}){name}[{i}]' for i in order)};"] + \
                   [f"{pad}  {' '.join(f'{name}w[{i}] = {name}_{i};' for i in (order if r.random() < 0.5 else range(n)))} }}"]
        if depth == 0: return [f"{pad}sum += (unsigned long){self.value()};"]
        if k < 0.91:
            keep = len(self.values)
            out = [f"{pad}if ({self.value()} & {r.choice([1, 3, 7, 128])}) {{"]
            for _ in range(r.randrange(1, 4)): out += self.statement(depth - 1, loop)
            if loop and r.random() < 0.2: out.append(f"{pad}    {r.choice(['break;', 'continue;'])}")
            if r.random() < 0.5:
                out.append(f"{pad}}} else {{")
                for _ in range(r.randrange(1, 3)): out += self.statement(depth - 1, loop)
            out.append(f"{pad}}}")
            return out
        self.loops += 1
        i = f"i{self.loops}"
        n = r.choice([1, 2, 3, 4, 5, 7, 8])
        out = [f"{pad}for (int {i} = 0; {i} < {n}; {i}++) {{"]
        self.values.append(i)
        mark = len(self.values)
        for _ in range(r.randrange(1, 4)): out += self.statement(depth - 1, True)
        if r.random() < 0.5:
            t, size = r.choice(INTS)
            area = r.choice([a for a in self.areas if a[1] >= 16])
            wide = min(area[1] // size, 8)
            out.append(f"{pad}    (({t} *){area[0]})[{i} & {wide - 1}] {r.choice(['=', '+=', '^='])} ({t}){self.value()};")
        out.append(f"{pad}}}")
        self.values.remove(i)
        return out

    def poke(self, s):
        r = self.r
        if r.random() < 0.3: return ""
        if s == "struct A": return r.choice([f"x.a = (int){self.value()}; ", f"x.b[{r.randrange(4)}] = (unsigned char){self.value()}; "])
        if s == "struct B": return r.choice([f"x.a = (long){self.value()}; ", f"x.b = (short){self.value()}; ", f"sum += x.c; ", f"x.d = x.d + 1.0f == x.d ? 0.0f : 2.0f; "])
        return r.choice([f"x.p[{r.randrange(3)}] = (long){self.value()}; ", f"x.p[{r.choice(self.values)} & 1] = 7; ", f"sum ^= x.p[2]; "])

    def function(self, number):
        r = self.r
        self.areas = [("p", 40), ("q", 40), ("area", 64), ("p", 40)]
        self.values = ["a", "b"]
        self.fresh = []
        self.loops = 0
        self.rows = 0
        locals_ = []
        for i in range(r.randrange(4)):
            kind = r.choice(["struct A", "struct B", "struct C", "long", "bytes", "bytes"])
            if kind == "bytes":
                n = r.choice([8, 16, 24, 32, 100])
                locals_.append(f"    unsigned char l{i}[{n}] __attribute__((aligned(8))) = {{{', '.join(str(r.randrange(256)) for _ in range(r.randrange(1, 5)))}}};")
                self.areas.append((f"l{i}", n))
            elif kind == "long":
                locals_.append(f"    long l{i} = {r.choice(['a', 'b', '0', '-1'])};")
                self.areas.append((f"&l{i}", 8))
                self.values.append(f"l{i}")
            else:
                n = {"struct A": 8, "struct B": 16, "struct C": 24}[kind]
                locals_.append(f"    {kind} l{i} = {{0}};")
                self.areas.append((f"&l{i}", n))
        body = []
        for _ in range(r.randrange(3, 10)): body += self.statement(2, False)
        out = [f"static unsigned long f{number}(unsigned char *p, unsigned char *q, long a, int b) {{", "    unsigned long sum = 0;"]
        out += locals_
        out += [f"    {t} {name} = 0;" for name, t in self.fresh]
        out += body
        for name, room in dict(self.areas).items():
            if name[0] == "l" or name[0] == "&": out.append(f"    sum = hash(sum, (unsigned char *){name}, {room});")
        out.append(f"    return sum{''.join(' * 3 + (unsigned long)' + name for name, _ in self.fresh[:3])};")
        out.append("}")
        return "\n".join(out)

    def program(self):
        lines = ["""int printf(const char *, ...);
void *memmove(void *, const void *, unsigned long);
void *memset(void *, int, unsigned long);
struct A { int a; unsigned char b[4]; };
struct B { long a; short b; unsigned char c, e; float d; };
struct C { long p[3]; };
static unsigned char area[128] __attribute__((aligned(16)));
static unsigned long mix(unsigned long h, unsigned long v) { h ^= v + 0x9E3779B97F4A7C15ul + (h << 6) + (h >> 2); return h * 0xFF51AFD7ED558CCDul; }
static unsigned long hash(unsigned long h, const unsigned char *p, int n) { for (int i = 0; i < n; i++) h = mix(h, p[i]); return h; }
static unsigned long bits_float(float v) { unsigned u; memmove(&u, &v, 4); return v != v ? 1 : u; }
static unsigned long bits_double(double v) { unsigned long u; memmove(&u, &v, 8); return v != v ? 1 : u; }
__attribute__((noinline)) static unsigned long leave(unsigned char *p) { unsigned long s = p[0] * 3 + p[7]; p[1] ^= 0x55; p[6]++; return s; }
static struct A make_A(long a, long b) { struct A x = {(int)a, {(unsigned char)b, (unsigned char)(b >> 8), 1, 2}}; return x; }
__attribute__((noinline)) static struct B make_B(long a, long b) { struct B x; memset(&x, 0, sizeof x); x.a = a; x.b = (short)b; x.c = 9; x.d = 1.5f; return x; }
static struct C make_C(long a, long b) { struct C x = {{a, b, a ^ b}}; return x; }
__attribute__((noinline)) static unsigned long take_A(struct A x, long b) { x.b[1] += (unsigned char)b; return (unsigned)x.a + x.b[1] * 7ul; }
static unsigned long take_B(struct B x, long b) { x.a += b; return (unsigned long)x.a * 5 + (unsigned short)x.b + x.c; }
static unsigned long take_C(struct C x, long b) { x.p[b & 1] = b; return (unsigned long)(x.p[0] + x.p[1] * 3 + x.p[2] * 5); }"""]
        for number in range(self.functions): lines.append(self.function(number))
        lines.append("static void start(int k) { for (int i = 0; i < 128; i++) area[i] = (unsigned char)(i * 37 + k * 11); }")
        for number in range(self.functions):
            lines.append(f"static void t{number}(void) {{ unsigned long h = {number}; for (int k = 0; k < 12; k++) {{ start(k); int at = k * 5 % 17; h = mix(h, f{number}(area + 16, area + (k < 4 ? 64 : 8 + at), k * 0x10001l - 3, k * 77 - 200)); h = hash(h, area, 128); }} printf(\"f{number} %lx\\n\", h); }}")
        lines.append("int main(void) {")
        lines += [f"    t{n}();" for n in range(self.functions)]
        lines += ["    return 0;", "}"]
        return "\n".join(lines) + "\n"


if __name__ == "__main__":
    sys.stdout.write(Gen(int(sys.argv[1]), int(sys.argv[2]) if len(sys.argv) > 2 else 40).program())
