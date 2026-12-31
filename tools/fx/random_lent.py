#!/usr/bin/env python3
"""random_lent.py SEED [FUNCTIONS]: a C program of functions whose local
objects go to calls by their address, for the pass that keeps such an object
in registers between the calls that give it back (borrow): callees that read
and write it (at other widths than the caller too), pass it on, compare it,
give it back, keep it in a variable others write through, or index it; callers
with loops that use it all the time and lend it seldom, often, twice at once,
from its middle, or whose copy of it something else changes. Each function's
result and what the callees saw go into one hash, printed (compile the
reference with -fno-strict-aliasing)."""
import random, sys

INTS = [("signed char", 1), ("unsigned char", 1), ("short", 2), ("unsigned short", 2), ("int", 4), ("unsigned", 4),
        ("long", 8), ("unsigned long", 8)]
KINDS = INTS + [("float", 4), ("double", 8)]


class Shape:
    """A struct: fields with their types, offsets and sizes."""

    def __init__(self, r, number):
        self.name = f"S{number}"
        self.fields = []
        at = 0
        for k in range(r.choice([1, 2, 2, 3, 3, 4, 5, 6])):
            t, size = r.choice(KINDS)
            at = (at + size - 1) // size * size
            self.fields.append((f"f{k}", t, size, at))
            at += size
        big = max(f[2] for f in self.fields)
        self.size = (at + big - 1) // big * big

    def text(self):
        return f"struct {self.name} {{ " + " ".join(f"{t} {n};" for n, t, _, _ in self.fields) + " };"


class Gen:
    def __init__(self, seed, functions):
        self.r = random.Random(seed)
        self.functions = functions
        self.shapes = [Shape(self.r, k) for k in range(4)]
        self.callees = {s.name: [] for s in self.shapes}  # (name, what it gives back)

    def read(self, s, o):
        n, t, _, _ = self.r.choice(s.fields)
        return f"bits_{t}({o}{n})" if t in ("float", "double") else f"{o}{n}"

    def write(self, s, o, value):
        n, t, _, _ = self.r.choice(s.fields)
        if t in ("float", "double"): return f"{o}{n} = ({t})(({value}) & 1023);"
        return f"{o}{n} {self.r.choice(['=', '=', '+=', '^='])} ({t})({value});"

    def raw(self, s, p, value=None):
        """An access of the object's bytes, whatever its fields are."""
        t, size = self.r.choice([x for x in INTS if x[1] <= s.size])
        at = self.r.randrange((s.size - size) // size + 1) * size
        place = f"*({t} *)((unsigned char *){p} + {at})"
        return place if value is None else f"{place} ^= ({t})({value});"

    def callee(self, s, k):
        r = self.r
        name = f"c{k}_{s.name}"
        kind = r.choice(["plain", "plain", "plain", "back", "part", "on", "keep", "through", "index", "null"])
        mark = r.choice(["__attribute__((noinline)) ", "__attribute__((noinline, cold)) ", "static __attribute__((noinline)) ", "static ", ""])
        back = kind == "back"
        out = [f"{mark}{'struct ' + s.name + ' *' if back else 'long '}{name}(struct {s.name} *p, long a) {{", "    seen = seen * 31 + (unsigned long)a;"]
        for _ in range(r.randrange(1, 5)):
            j = r.random()
            if j < 0.35: out.append(f"    seen = seen * 33 ^ (unsigned long)({self.read(s, 'p->')});")
            elif j < 0.75: out.append(f"    {self.write(s, 'p->', r.choice(['a', 'a * 3', 'seen & 255', self.read(s, 'p->')]))}")
            elif j < 0.9: out.append(f"    {self.raw(s, 'p', 'a + 5')}")
            else: out.append(f"    for (long i = 0; i < (a & 3); i++) {{ {self.write(s, 'p->', self.read(s, 'p->') + ' + i')} seen += i; }}")
        if kind == "on" and self.callees[s.name]:
            other, _ = r.choice(self.callees[s.name])
            out.append(f"    if (a & 1) (void){other}(p, a >> 1);")
        if kind == "keep": out.append("    kept = p;")
        if kind == "through": out.append(f"    if (kept_{s.name}) {{ {self.write(s, f'kept_{s.name}->', 'a')} }} kept_{s.name} = p;")
        if kind == "index": out.append(f"    ((unsigned char *)p)[(unsigned long)a % {s.size}] ^= 7;")
        if kind == "null": out.append(f"    if (!p) return 1;")
        if kind == "part":
            n, t, _, _ = r.choice(s.fields)
            out.append(f"    {{ {t} *q = &p->{n}; *q = ({t})(*q + 1); seen += (unsigned long)(*q > 3); }}")
        out.append("    return p;" if back else f"    return {r.choice(['a', 'p != 0', self.read(s, 'p->'), 'seen & 15'])};")
        out.append("}")
        self.callees[s.name].append((name, back))
        return out

    def lend(self, s, o, value):
        r = self.r
        name, back = r.choice(self.callees[s.name])
        call = f"{name}(&{o}, {value})"
        if back:
            j = r.random()
            if j < 0.4: return f"(void){call};"
            if j < 0.7: return f"h += (unsigned long)({self.read(s, call + '->')});"
            other, _ = r.choice(self.callees[s.name])
            return f"(void){other}({call}, {value} + 1);"
        return f"(void){call};" if r.random() < 0.6 else f"h = h * 5 + (unsigned long){call};"

    def caller(self, k):
        r = self.r
        s = r.choice(self.shapes)
        two = r.random() < 0.3
        objects = ["o", "q"] if two else ["o"]
        out = [f"__attribute__((noinline)) unsigned long f{k}(const long *v, unsigned n) {{", "    unsigned long h = 7;"]
        for o in objects:
            how = r.random()
            if how < 0.5: out.append(f"    struct {s.name} {o} = {{0}};")
            else: out += [f"    struct {s.name} {o};", f"    __builtin_memset(&{o}, {r.choice([0, 0, 1])}, sizeof {o});"]
        if r.random() < 0.25: out.append(f"    {self.lend(s, 'o', 'n')}")
        out.append("    for (unsigned i = 0; i < n; i++) {")
        for _ in range(r.randrange(2, 7)):
            o = r.choice(objects)
            j = r.random()
            if j < 0.35: out.append(f"        h = h * 31 + (unsigned long)({self.read(s, o + '.')});")
            elif j < 0.8: out.append(f"        {self.write(s, o + '.', r.choice(['v[i & 15]', 'i', self.read(s, o + '.') + ' + v[i & 15]']))}")
            elif j < 0.87: out.append(f"        {self.raw(s, '&' + o, 'v[i & 15]')}")
            elif j < 0.93 and two: out.append("        q = o;" if r.random() < 0.5 else "        { struct %s t = o; o = q; q = t; }" % s.name)
            else: out.append(f"        h ^= (unsigned long)({self.raw(s, '&' + o)});")
        for _ in range(r.choice([1, 1, 1, 2])):
            when = r.choice([f"__builtin_expect(i % {r.choice([7, 13, 31])} == {r.randrange(7)}, 0)", f"i % {r.choice([5, 17])} == 3", "v[i & 15] & 1", "1"])
            out.append(f"        if ({when}) {{ {self.lend(s, r.choice(objects), 'v[i & 15]')} }}")
        if two and r.random() < 0.3: out.append(f"        if (__builtin_expect(h % 11 == 3, 0)) (void){self.pair[s.name]}(&o, &q, i);")
        out.append("    }")
        if r.random() < 0.3: out.append(f"    {self.lend(s, 'o', 'n + 1')}")
        for o in objects:
            for n, t, _, _ in s.fields: out.append(f"    h = h * 31 + (unsigned long)({f'bits_{t}({o}.{n})' if t in ('float', 'double') else f'{o}.{n}'});")
        out += ["    kept = 0;"] + [f"    kept_{x.name} = 0;" for x in self.shapes] + ["    return h;", "}"]
        return out

    def program(self):
        out = ["int printf(const char *, ...);", "static unsigned long seen;", "void *volatile kept;"]
        out += ["static unsigned long bits_float(float x) { unsigned b; __builtin_memcpy(&b, &x, 4); return b; }",
                "static unsigned long bits_double(double x) { unsigned long b; __builtin_memcpy(&b, &x, 8); return b; }"]
        for s in self.shapes: out += [s.text(), f"static struct {s.name} *kept_{s.name};"]
        self.pair = {}
        for s in self.shapes:
            for k in range(self.r.randrange(3, 7)): out += self.callee(s, k)
            self.pair[s.name] = f"both_{s.name}"
            out += [f"__attribute__((noinline)) long both_{s.name}(struct {s.name} *p, struct {s.name} *q, long a) {{",
                    f"    {self.write(s, 'p->', self.read(s, 'q->'))}", f"    {self.write(s, 'q->', 'a')}", f"    seen += (unsigned long)({self.read(s, 'p->')});", "    return p == q;", "}"]
        for k in range(self.functions): out += self.caller(k)
        out += ["int main(void) {", "    long v[16];", "    unsigned long h = 1;",
                "    for (int i = 0; i < 16; i++) v[i] = (i * 0x9E3779B97F4A7C15ul >> (i & 31)) - (i & 1 ? 1ul << 40 : 0);"]
        for k in range(self.functions): out.append(f"    for (unsigned n = 0; n < 200; n = n * 3 + 1) h = h * 31 + f{k}(v, n); printf(\"{k} %lx %lx\\n\", h, seen);")
        out += ["    return 0;", "}"]
        return "\n".join(out) + "\n"


if __name__ == "__main__":
    sys.stdout.write(Gen(int(sys.argv[1]), int(sys.argv[2]) if len(sys.argv) > 2 else 30).program())
