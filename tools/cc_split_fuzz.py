#!/usr/bin/env python3
"""Random programs around small aggregates, mlx-cc against a reference compiler.

compiler/cc/split.mlx keeps a small struct whose address nothing takes in
slots, one per member, and puts it together again where it meets memory or
a call. This script writes small C++ (or, with --c, C) programs of exactly
those shapes: structs of every scalar type, nested structs, arrays in
structs, bit-fields, unions read as another type, optional-like pairs whose
value is not initialized, structs copied to and from memory, passed and
returned by value through calls that are and are not inlined, by reference
and by pointer, changed in loops and branches, kept across setjmp and longjmp, floats
holding signalling NaNs and negative zeros that are only moved. Each
program prints checksums of everything it computes.

A program counts when the reference compiler's -O0 and -O2 programs agree
(what they disagree on is not defined); then mlx-cc's program must print
the same, and so must mlx-cc's with MLX_CC_SPLIT=0 (which tells a fault of
the splitting from another).

    tools/cc_split_fuzz.py [--cc mlx-out/bin/mlx-cc] [--ref clang++-18]
        [--count 1000] [--seed 1] [--jobs 4] [--c] [--keep DIR]

The reference compiler is only compared with; nothing it makes is kept.
"""
import argparse
import os
import random
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

INTS = [("signed char", 8, True), ("unsigned char", 8, False), ("short", 16, True), ("unsigned short", 16, False),
        ("int", 32, True), ("unsigned", 32, False), ("long", 64, True), ("unsigned long", 64, False), ("bool", 1, False)]


class Gen:
    def __init__(self, seed, c_mode):
        self.r = random.Random(seed)
        self.c = c_mode
        self.out = []
        self.structs = []  # (name, fields); a field: (kind, name, type, extra)
        self.tmp = 0

    def w(self, line=""):
        self.out.append(line)

    def fresh(self, prefix="t"):
        self.tmp += 1
        return "%s%d" % (prefix, self.tmp)

    # --- types ---------------------------------------------------------
    def make_struct(self, index):
        r = self.r
        name = "S%d" % index
        fields = []
        n = r.randint(1, 6)
        bit_room = 0
        for k in range(n):
            f = "f%d" % k
            roll = r.random()
            if roll < 0.50:
                t = r.choice(INTS)
                fields.append(("int", f, t[0], t))
            elif roll < 0.62:
                fields.append(("float", f, "float", None))
            elif roll < 0.72:
                fields.append(("double", f, "double", None))
            elif roll < 0.78:
                fields.append(("ptr", f, "int *", None))
            elif roll < 0.86 and self.structs:
                other = r.choice(self.structs)
                if self.size_hint(other) <= 24:
                    fields.append(("struct", f, other[0], other))
                else:
                    fields.append(("int", f, "int", INTS[4]))
            elif roll < 0.93:
                t = r.choice(INTS[:6])
                fields.append(("array", f, t[0], (t, r.randint(2, 4))))
            else:
                width = r.randint(1, 13)
                signed = r.random() < 0.4
                fields.append(("bits", f, "int" if signed else "unsigned", (width, signed)))
        self.structs.append((name, fields))
        self.w("%sstruct %s {" % ("typedef " if self.c else "", name))
        for kind, f, t, extra in fields:
            if kind == "array":
                self.w("    %s %s[%d];" % (t, f, extra[1]))
            elif kind == "bits":
                self.w("    %s %s : %d;" % (t, f, extra[0]))
            else:
                self.w("    %s %s;" % (t, f))
        self.w("}%s;" % (" " + name if self.c else ""))
        return self.structs[-1]

    def size_hint(self, s):
        total = 0
        for kind, f, t, extra in s[1]:
            if kind == "int":
                total += max(1, extra[1] // 8)
            elif kind in ("float", "bits"):
                total += 4
            elif kind in ("double", "ptr"):
                total += 8
            elif kind == "struct":
                total += self.size_hint(extra)
            elif kind == "array":
                total += max(1, extra[0][1] // 8) * extra[1]
        return total

    # The scalar leaves of a struct: (path, kind, extra).
    def leaves(self, s, prefix=""):
        result = []
        for kind, f, t, extra in s[1]:
            if kind == "struct":
                result += self.leaves(extra, prefix + f + ".")
            elif kind == "array":
                for i in range(extra[1]):
                    result.append((prefix + "%s[%d]" % (f, i), "int", extra[0]))
            else:
                result.append((prefix + f, kind, extra))
        return result

    # An expression of a leaf's type from the integer expression `e`.
    def leaf_value(self, kind, extra, e):
        r = self.r
        if kind == "int":
            if extra[0] == "bool":
                return "(((%s) & 1) != 0)" % e
            return "(%s)(%s)" % (extra[0], e)
        if kind == "bits":
            return "(%s)((%s) & %d)" % ("int" if extra[1] else "unsigned", e, (1 << (extra[0] - (1 if extra[1] else 0))) - 1)
        if kind == "float":
            roll = r.random()
            if roll < 0.08:
                return "fbits(%s)" % r.choice(["0x7fa00001u", "0xffc12345u", "0x80000000u", "0x7f800000u", "0x00000001u"])
            return "(float)(int)((%s) %% 4096) * 0.25f" % e
        if kind == "double":
            roll = r.random()
            if roll < 0.08:
                return "dbits(%s)" % r.choice(["0x7ff4000000000001ull", "0x8000000000000000ull", "0xfff8000000abcdefull", "0x0000000000000001ull"])
            return "(double)(long)((%s) %% 100000) * 0.125" % e
        if kind == "ptr":
            return "&cells[(%s) & 15]" % e
        raise ValueError(kind)

    def leaf_hash(self, kind, extra, e):
        if kind in ("int", "bits"):
            return "mix((uint64_t)(%s));" % e
        if kind == "float":
            return "mix(bitsf(%s));" % e
        if kind == "double":
            return "mix(bitsd(%s));" % e
        if kind == "ptr":
            return "mix((uint64_t)((%s) - cells));" % e
        raise ValueError(kind)

    def helpers(self, s):
        name = s[0]
        leaves = self.leaves(s)
        ref = "const %s *" % name if self.c else "const %s &" % name
        dot = "s->" if self.c else "s."
        self.w("static inline void h_%s(%ss) {" % (name, ref))
        for path, kind, extra in leaves:
            self.w("    " + self.leaf_hash(kind, extra, dot + path))
        self.w("}")
        self.w("static inline %s mk_%s(uint64_t x) {" % (name, name))
        self.w("    %s s;" % name)
        for i, (path, kind, extra) in enumerate(leaves):
            self.w("    s.%s = %s;" % (path, self.leaf_value(kind, extra, "x * %du + %du" % (2 * i + 3, self.r.randint(0, 99)))))
        self.w("    return s;")
        self.w("}")
        self.w("NOINLINE %s id_%s(%s s) { calls++; return s; }" % (name, name, name))
        self.w("NOINLINE void sink_%s(%s *p) { calls++; h_%s(%sp); }" % (name, name, name, "" if self.c else "*"))
        self.w("NOINLINE %s far_%s(uint64_t x) { return mk_%s(x + calls); }" % (name, name, name))
        self.w("static %s g_%s[8];" % (name, name))
        if not self.c:
            # A member-function shape through an inlined wrapper chain.
            self.w("static inline %s twice_%s(const %s &a, uint64_t x) { %s b = a; %s c = mk_%s(x); h_%s(b); return x & 1 ? b : c; }" % (name, name, name, name, name, name, name))
            self.w("static inline %s wrap_%s(%s a, uint64_t x) { return twice_%s(a, x + 1); }" % (name, name, name, name))

    # --- statements ----------------------------------------------------
    def int_expr(self, scalars, structs, depth=0):
        r = self.r
        roll = r.random()
        if roll < 0.25 or depth > 2:
            return "%du" % r.randint(0, 1000)
        if roll < 0.5 and scalars:
            return r.choice(scalars)
        if roll < 0.75 and structs:
            v, s = r.choice(structs)
            leaves = [l for l in self.leaves(s) if l[1] in ("int", "bits")]
            if leaves:
                return "(uint64_t)%s.%s" % (v, r.choice(leaves)[0])
            return "%du" % r.randint(0, 9)
        op = r.choice(["+", "*", "^", "-", "|", "&"])
        return "((uint64_t)(%s) %s (uint64_t)(%s))" % (self.int_expr(scalars, structs, depth + 1), op, self.int_expr(scalars, structs, depth + 1))

    def h(self, v, s):
        return "h_%s(%s%s);" % (s[0], "&" if self.c else "", v)

    def block(self, indent, scalars, structs, depth):
        r = self.r
        pad = "    " * indent
        scalars = list(scalars)
        structs = list(structs)
        for _ in range(r.randint(3, 9)):
            roll = r.random()
            ie = lambda: self.int_expr(scalars, structs)
            if roll < 0.14 or not structs:
                s = r.choice(self.structs)
                v = self.fresh("v")
                init = r.choice(["mk_%s(%s)" % (s[0], ie()), "g_%s[(%s) & 7]" % (s[0], ie()), "far_%s(%s)" % (s[0], ie())])
                same = [o for o in structs if o[1] is s]
                if same and r.random() < 0.4:
                    init = r.choice(same)[0]
                self.w("%s%s %s = %s;" % (pad, s[0], v, init))
                structs.append((v, s))
                continue
            v, s = r.choice(structs)
            same = [o for o in structs if o[1] is s and o[0] != v]
            leaves = self.leaves(s)
            if roll < 0.30:
                path, kind, extra = r.choice(leaves)
                self.w("%s%s.%s = %s;" % (pad, v, path, self.leaf_value(kind, extra, ie())))
            elif roll < 0.38 and same:
                self.w("%s%s = %s;" % (pad, v, r.choice(same)[0]))
            elif roll < 0.44:
                self.w("%sg_%s[(%s) & 7] = %s;" % (pad, s[0], ie(), v))
            elif roll < 0.50:
                self.w("%s%s = g_%s[(%s) & 7];" % (pad, v, s[0], ie()))
            elif roll < 0.56:
                self.w("%s%s = id_%s(%s);" % (pad, v, s[0], v))
            elif roll < 0.60:
                self.w("%ssink_%s(&%s);" % (pad, s[0], v))
            elif roll < 0.66 and not self.c:
                self.w("%s%s = wrap_%s(%s, %s);" % (pad, v, s[0], v, ie()))
            elif roll < 0.70 and same:
                o = r.choice(same)[0]
                t = self.fresh("w")
                self.w("%s{ %s %s = %s; %s = %s; %s = %s; }" % (pad, s[0], t, v, v, o, o, t))
            elif roll < 0.74:
                # A nested struct member copied out and in.
                nested = [(f, e) for k, f, t, e in s[1] if k == "struct"]
                if nested:
                    f, e = r.choice(nested)
                    t = self.fresh("n")
                    self.w("%s%s %s = %s.%s;" % (pad, e[0], t, v, f))
                    structs.append((t, e))
                    self.w("%s%s.%s = mk_%s(%s);" % (pad, v, f, e[0], ie()))
                else:
                    self.w("%s%s" % (pad, self.h(v, s)))
            elif roll < 0.79:
                # A member read as another type, through memcpy.
                fl = [l for l in leaves if l[1] == "float"]
                if fl:
                    path = r.choice(fl)[0]
                    self.w("%s{ uint32_t u; memcpy(&u, &%s.%s, 4); mix(u); u ^= 1u << %d; memcpy(&%s.%s, &u, 4); }" % (pad, v, path, r.randint(0, 31), v, path))
                else:
                    self.w("%s{ unsigned char b[sizeof(%s)]; memcpy(b, &%s, sizeof b); %s w2; memcpy(&w2, b, sizeof b); %s }" % (pad, s[0], v, s[0], self.h("w2", s)))
            elif roll < 0.83:
                arrays = [(f, e) for k, f, t, e in s[1] if k == "array"]
                if arrays:
                    f, e = r.choice(arrays)
                    self.w("%s%s.%s[(%s) %% %d] = %s;" % (pad, v, f, ie(), e[1], self.leaf_value("int", e[0], ie())))
                else:
                    self.w("%s%s" % (pad, self.h(v, s)))
            elif roll < 0.89 and depth < 2:
                self.w("%sif ((%s) & %d) {" % (pad, ie(), r.choice([1, 2, 4])))
                self.block(indent + 1, scalars, structs, depth + 1)
                if r.random() < 0.5:
                    self.w("%s} else {" % pad)
                    self.block(indent + 1, scalars, structs, depth + 1)
                self.w("%s}" % pad)
            elif roll < 0.94 and depth < 2:
                i = self.fresh("i")
                self.w("%sfor (unsigned %s = 0; %s < %d; %s++) {" % (pad, i, i, r.randint(1, 5), i))
                self.block(indent + 1, scalars + [i], structs, depth + 1)
                self.w("%s}" % pad)
            else:
                x = self.fresh("x")
                self.w("%suint64_t %s = %s;" % (pad, x, ie()))
                scalars.append(x)
                self.w("%smix(%s);" % (pad, x))
            if r.random() < 0.35:
                self.w("%s%s" % (pad, self.h(v, s)))
        for v, s in structs:
            if r.random() < 0.5:
                self.w("%s%s" % (pad, self.h(v, s)))

    def optional_family(self, index):
        # An optional-like pair: the value is written only when the flag
        # is set, the whole is copied and returned by value all the same.
        r = self.r
        t = r.choice(["unsigned", "int", "short", "unsigned char", "float", "double", "long", "S0"])
        name = "Opt%d" % index
        is_struct = t == "S0"
        self.w("%sstruct %s { %s value; bool has; }%s;" % ("typedef " if self.c else "", name, t, " " + name if self.c else ""))
        value = "mk_S0(x)" if is_struct else self.leaf_value({"float": "float", "double": "double"}.get(t, "int"), next((i for i in INTS if i[0] == t), None), "x")
        self.w("static inline %s some_%s(uint64_t x) { %s o; o.value = %s; o.has = true; return o; }" % (name, name, name, value))
        self.w("static inline %s none_%s(void) { %s o; o.has = false; return o; }" % (name, name, name))
        self.w("static inline %s pick_%s(uint64_t x) { if (x %% 3 == 0) return none_%s(); return some_%s(x); }" % (name, name, name, name))
        self.w("NOINLINE %s farpick_%s(uint64_t x) { calls++; return pick_%s(x); }" % (name, name, name))
        self.w("NOINLINE void take_%s(%s o) { calls++; mix(o.has); if (o.has) { %s } }" % (name, name, self.opt_hash(t, "o.value")))
        self.w("static void use_%s(uint64_t n) {" % name)
        self.w("    %s keep = none_%s();" % (name, name))
        self.w("    for (uint64_t i = 0; i < n; i++) {")
        self.w("        %s a = pick_%s(i + %d);" % (name, name, r.randint(0, 5)))
        self.w("        %s b = farpick_%s(i);" % (name, name))
        self.w("        %s c = a.has ? a : b;" % name)
        self.w("        if (i & 1) keep = c;")
        self.w("        take_%s(c); take_%s(keep);" % (name, name))
        self.w("        mix(c.has); if (c.has) { %s }" % self.opt_hash(t, "c.value"))
        self.w("        g_%s[i & 3] = c; keep = g_%s[(i + 1) & 3];" % (name, name))
        self.w("    }")
        self.w("}")
        return name

    def opt_hash(self, t, e):
        if t == "S0":
            return self.h(e, self.structs[0])
        if t == "float":
            return "mix(bitsf(%s));" % e
        if t == "double":
            return "mix(bitsd(%s));" % e
        return "mix((uint64_t)(%s));" % e

    def union_family(self, index):
        r = self.r
        name = "U%d" % index
        shape = r.choice([("float f; uint32_t u; unsigned char b[4];", "f", "u", 4), ("double d; uint64_t u; struct { uint32_t lo, hi; } s;", "d", "u", 8),
                          ("int i; unsigned short h[2]; unsigned char b[4];", "i", "h[1]", 4), ("uint64_t u; struct { int a; float f; } s; unsigned char b[8];", "u", "s.a", 8)])
        self.w("%sunion %s { %s }%s;" % ("typedef " if self.c else "", name, shape[0], " " + name if self.c else ""))
        self.w("static inline uint64_t pun_%s(uint64_t x) {" % name)
        self.w("    %s a; memset(&a, 0, sizeof a);" % name)
        if shape[1] in ("f", "d"):
            self.w("    a.u = (%s)(x * 0x9e3779b97f4a7c15ull);" % ("uint32_t" if shape[3] == 4 else "uint64_t"))
            self.w("    %s b = a; uint64_t y = b.u;" % name)
            if shape[3] == 8:
                self.w("    y ^= b.s.lo; b.s.hi ^= 0x80000000u; y += b.u;")
            else:
                self.w("    y ^= b.b[%d]; b.b[%d] ^= 0x40; y += b.u;" % (r.randint(0, 3), r.randint(0, 3)))
            self.w("    %s c = b; mix(c.u); return y;" % name)
        else:
            self.w("    a.%s = (%s)(x * 2654435761u);" % (shape[1], "int" if shape[1] == "i" else "uint64_t"))
            self.w("    %s b = a; b.b[%d] ^= (unsigned char)x; uint64_t y = (uint64_t)b.%s;" % (name, r.randint(0, shape[3] - 1), shape[2]))
            self.w("    %s c = b; y += (uint64_t)c.%s; return y;" % (name, shape[1]))
        self.w("}")
        return name

    def program(self):
        r = self.r
        self.w("#include <stdio.h>")
        self.w("#include <string.h>")
        self.w("#include <stdint.h>")
        self.w("#include <setjmp.h>")
        if self.c:
            self.w("#include <stdbool.h>")
        self.w("#define NOINLINE __attribute__((noinline))")
        self.w("static uint64_t H = 1469598103934665603ull;")
        self.w("static uint64_t calls;")
        self.w("static int cells[16];")
        self.w("static inline void mix(uint64_t v) { H = (H ^ v) * 1099511628211ull; }")
        # (The stack below main filled with a pattern before each call:
        # what a function does not initialize is not zero by luck.)
        self.w("NOINLINE void dirty(unsigned char fill) { volatile unsigned char b[4096]; for (int i = 0; i < 4096; i++) b[i] = (unsigned char)(fill + i * 7); }")
        self.w("static inline float fbits(uint32_t u) { float f; memcpy(&f, &u, 4); return f; }")
        self.w("static inline double dbits(uint64_t u) { double d; memcpy(&d, &u, 8); return d; }")
        self.w("static inline uint64_t bitsf(float f) { uint32_t u; memcpy(&u, &f, 4); return u; }")
        self.w("static inline uint64_t bitsd(double d) { uint64_t u; memcpy(&u, &d, 8); return u; }")
        for i in range(r.randint(2, 5)):
            s = self.make_struct(i)
            self.helpers(s)
        opts = []
        for i in range(r.randint(1, 3)):
            name = "Opt%d" % i
            opts.append(name)
            # (The global array before the family's functions.)
            mark = len(self.out)
            self.optional_family(i)
            self.out.insert(mark + 1, "static %s g_%s[4];" % (name, name))
        unions = [self.union_family(i) for i in range(r.randint(1, 2))]
        functions = []
        for i in range(r.randint(2, 4)):
            name = "work%d" % i
            functions.append(name)
            self.w("%s void %s(uint64_t p, uint64_t q) {" % (r.choice(["static", "NOINLINE", "static inline"]), name))
            self.block(1, ["p", "q"], [], 0)
            if functions[:-1] and r.random() < 0.5:
                self.w("    %s(p + 1, q ^ H);" % r.choice(functions[:-1]))
            self.w("}")
        # A struct made before setjmp and read after the longjmp (the
        # stack machine's function: nothing of it may be in a slot).
        sj = r.choice(self.structs)
        self.w("static jmp_buf jb;")
        self.w("NOINLINE void jump(uint64_t x) { calls++; if (x & 1) longjmp(jb, 1); }")
        self.w("NOINLINE void sj(uint64_t x) {")
        self.w("    %s a = mk_%s(x); %s b = a;" % (sj[0], sj[0], sj[0]))
        self.w("    if (setjmp(jb) == 0) { %s jump(x); mix(1); } else { %s mix(2); }" % (self.h("a", sj), self.h("b", sj)))
        self.w("}")
        self.w("int main(void) {")
        self.w("    for (uint64_t k = 0; k < 4; k++) sj(k);")
        self.w("    for (uint64_t k = 0; k < 8; k++) {")
        for s in self.structs:
            self.w("        g_%s[k] = mk_%s(k * 7 + 1);" % (s[0], s[0]))
        self.w("    }")
        self.w("    for (uint64_t k = 0; k < 4; k++) {")
        for name in functions:
            self.w("        dirty(0xa5);")
            self.w("        %s(k * %d + 1, k ^ %d);" % (name, r.randint(1, 50), r.randint(0, 255)))
            self.w('        printf("%s %%d %%016llx\\n", (int)k, (unsigned long long)H);' % name)
        self.w("    }")
        for name in opts:
            self.w("    dirty(0xff);")
            self.w("    use_%s(%d);" % (name, r.randint(3, 12)))
            self.w('    printf("%s %%016llx\\n", (unsigned long long)H);' % name)
        for name in unions:
            self.w("    dirty(0x5a);")
            self.w("    for (uint64_t k = 0; k < 5; k++) mix(pun_%s(k + %d));" % (name, r.randint(0, 9)))
            self.w('    printf("%s %%016llx\\n", (unsigned long long)H);' % name)
        for s in self.structs:
            self.w("    for (int k = 0; k < 8; k++) %s" % self.h("g_%s[k]" % s[0], s))
        self.w('    printf("end %016llx %llu\\n", (unsigned long long)H, (unsigned long long)calls);')
        self.w("    return 0;")
        self.w("}")
        return "\n".join(self.out) + "\n"


def run(cmd, env=None, timeout=20):
    try:
        p = subprocess.run(cmd, capture_output=True, timeout=timeout, env=env)
        return p.returncode, p.stdout.decode("latin-1") + p.stderr.decode("latin-1")
    except subprocess.TimeoutExpired:
        return 124, "timeout"


def one(args, seed, work):
    c_mode = args.c or (args.mixed and seed % 3 == 0)
    source = Gen(seed, c_mode).program()
    ext = "c" if c_mode else "cpp"
    base = os.path.join(work, "p%d" % seed)
    path = base + "." + ext
    with open(path, "w") as f:
        f.write(source)
    ref = args.ref if not c_mode else args.ref_c
    std = [] if c_mode else ["-std=c++20"]
    outs = []
    for level in ("-O0", "-O2"):
        code, text = run([ref, level, "-w", "-fno-strict-aliasing", "-ffp-contract=off"] + std + [path, "-o", base + ".ref" + level])
        if code != 0:
            return seed, "skip", "the reference does not compile it: " + text[:300]
        outs.append(run([base + ".ref" + level]))
    if outs[0] != outs[1] or outs[0][0] != 0:
        return seed, "skip", "the reference's -O0 and -O2 differ"
    results = {}
    for label, extra in (("split", {}), ("plain", {"MLX_CC_SPLIT": "0"})):
        env = dict(os.environ)
        env.update(extra)
        code, text = run([args.cc] + std + [path, "-o", base + "." + label], env=env, timeout=60)
        if code != 0:
            return seed, "fail", "mlx-cc (%s) does not compile it: %s" % (label, text[:400])
        results[label] = run([base + "." + label])
    for name in os.listdir(work):
        if name.startswith("p%d." % seed) and not name.endswith("." + ext):
            os.unlink(os.path.join(work, name))
    if results["split"] == outs[0]:
        if results["plain"] != outs[0]:
            return seed, "fail", "MLX_CC_SPLIT=0 prints otherwise (the splitting hides a fault?)"
        os.unlink(path)
        return seed, "ok", ""
    which = "the splitting" if results["plain"] == outs[0] else "not the splitting (MLX_CC_SPLIT=0 differs too)"
    return seed, "fail", "prints otherwise: %s; %s" % (which, path)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cc", default="mlx-out/bin/mlx-cc")
    ap.add_argument("--ref", default="clang++-18")
    ap.add_argument("--ref-c", default="clang-18")
    ap.add_argument("--count", type=int, default=200)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--jobs", type=int, default=2)
    ap.add_argument("--c", action="store_true")
    ap.add_argument("--mixed", action="store_true", help="every third program in C")
    ap.add_argument("--keep", default="")
    ap.add_argument("--print", type=int, default=-1, help="print the program of this seed and stop")
    args = ap.parse_args()
    if args.print >= 0:
        sys.stdout.write(Gen(args.print, args.c).program())
        return 0
    args.cc = os.path.abspath(args.cc)
    work = args.keep or tempfile.mkdtemp(prefix="cc-split-fuzz.")
    os.makedirs(work, exist_ok=True)
    counts = {"ok": 0, "skip": 0, "fail": 0}
    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        for seed, status, note in pool.map(lambda s: one(args, s, work), range(args.seed, args.seed + args.count)):
            counts[status] += 1
            if status == "fail":
                print("FAIL seed %d: %s" % (seed, note), flush=True)
            elif status == "skip" and "compile" in note:
                print("skip seed %d: %s" % (seed, note), flush=True)
    print("cc_split_fuzz: %d programs agree, %d not counted, %d FAIL (seeds %d..%d, sources of failures in %s)" % (counts["ok"], counts["skip"], counts["fail"], args.seed, args.seed + args.count - 1, work))
    return 1 if counts["fail"] else 0


if __name__ == "__main__":
    sys.exit(main())
