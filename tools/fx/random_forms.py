#!/usr/bin/env python3
"""random_forms.py SEED [FUNCTIONS]: a C program of many small functions for
the selection of instructions, where one value has several readers that do
not agree: a word read whole here and by its low half, half-word or byte
there, and its narrowed copy used as a word again; a sum of a pointer and a
load that several addresses read, in a loop and out of it; a change in
memory through a cast to another width; stores of constants side by side;
tests and compares of what is in memory, of masks, of bits shifted down, of
what an operation just made; atomic changes, whose old value is read, asked
for one value or left; loops left in the middle. Each function's result and the memory it leaves go into one hash,
printed (compile the reference with -fwrapv -fno-strict-aliasing)."""
import random, sys

INTS = [("signed char", 1), ("unsigned char", 1), ("short", 2), ("unsigned short", 2), ("int", 4), ("unsigned", 4),
        ("long", 8), ("unsigned long", 8)]
CONSTANTS = [0, 1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 31, 32, 63, 100, 127, 128, 129, 200, 255, 256, 1000, 4096, 32767, 32768, 65535, 65536,
             0x7FFFFFFF, 0x80000000, 0xFFFFFFFF, 0x100000000, 0x123456789, 0x8000000000, 0xFFFFFFFFFF, 0x3C3C3C3C3C3C]


class Gen:
    def __init__(self, seed, functions):
        self.r = random.Random(seed)
        self.functions = functions

    def constant(self):
        value = self.r.choice(CONSTANTS)
        return f"{value}ul" if self.r.random() < 0.7 else f"-{value}ul"

    def narrowed(self, text):
        """The text through one narrower type, as a word again."""
        return f"(unsigned long)({self.r.choice(['unsigned', 'unsigned', 'unsigned', 'int', 'unsigned short', 'short', 'unsigned char', 'signed char'])})({text})"

    def small(self):
        """A value of 0 to 15 whose upper half may be anything until it is cast."""
        r = self.r
        k = r.random()
        if k < 0.3: return f"x{r.choice(['l', 'i', 'u', 's', 'c'])}[{r.randrange(8)}]"
        if k < 0.5: return f"({r.choice(self.words)} & {r.choice([1, 3, 7, 15])})"
        c = r.randrange(9)
        if k < 0.75: return f"(unsigned)(far[{r.randrange(8)}] {r.choice(['+ ' + str(c), '- ' + str(-c % 8)])} & 15)"
        return f"(unsigned)(far[{r.randrange(4)}] - {r.choice([0, 1, 2])})"

    def pointer(self):
        r = self.r
        name = r.choice(self.pointers)
        return name

    def place(self, size):
        """A place of `size` bytes: a pointer (into the first 48 of 80 bytes) and what is added to it."""
        r = self.r
        p = self.pointer()
        k = r.random()
        if k < 0.6: return f"({p} + {r.choice([0, 0, 1, 2, 4, 8, 12, 16])})"
        if k < 0.85: return f"({p} + {self.small()})"
        return f"({p} + {self.small()} {r.choice(['+ 1', '+ 4', '+ 8'])})"

    def load(self):
        t, size = self.r.choice(INTS)
        if self.r.random() < 0.2:
            shift = self.r.choice([4, 8])
            return f"(({'unsigned' if shift == 4 else 'long'} *){self.pointer()})[{self.r.randrange(3)}]"
        return f"*({t} *){self.place(size)}"

    def word(self, depth=2):
        r = self.r
        k = r.random()
        if depth == 0 or k < 0.25: return r.choice(self.words)
        if k < 0.35: return f"(unsigned long){self.load()}"
        if k < 0.60: return self.narrowed(self.word(depth - 1))
        if k < 0.80: return f"({self.word(depth - 1)} {r.choice(['+', '+', '-', '-', '^', '&', '|', '*'])} {self.constant()})"
        if k < 0.90: return f"({self.word(depth - 1)} {r.choice(['<<', '<<', '>>'])} {r.choice([1, 1, 2, 2, 3, 3, 4, 8, 16, 31, 32, 33, 63])})"
        if k < 0.93: return f"(-{self.word(depth - 1)})"
        return f"({self.word(depth - 1)} {r.choice(['+', '+', '-', '^', '&', '|', '*'])} {self.word(depth - 1)})"

    def atomic(self, value=True):
        """An atomic change of a place that lies as its type wants it, and what it changes by."""
        r = self.r
        t, size = r.choice(INTS)
        by = r.choice([1, 1, 2, 3, 128, 255, 0x80000000, 0x100000001]) if r.random() < 0.7 else None
        ops = ["fetch_add", "fetch_sub", "fetch_add", "fetch_sub", "sub_fetch", "add_fetch", "fetch_or", "fetch_and", "fetch_xor", "fetch_nand", "exchange_n"]
        op = r.choice(ops)
        text = f"__atomic_{op}(({t} *)((unsigned long){self.place(size)} & -{size}ul), ({t}){f'{by}ul' if by else self.word(1)}, 5)"
        return text, t, by

    def condition(self, changes=True):
        r = self.r
        if changes and r.random() < 0.12:
            text, t, by = self.atomic()
            return f"{text} {r.choice(['==', '!=', '=='])} ({t}){r.choice([by or 1, by or 0, -(by or 1), 0, 1])}"
        if r.random() < 0.12:
            return f"({r.choice([self.load(), self.word(1), self.narrowed(self.word(1))])} >> {r.choice([1, 3, 5, 6, 7, 15, 28, 31])}) & {r.choice([1, 1, 1, 3, 4, 0x70, 0xFFF, 0xF00000000])}"
        k = r.random() * (1 if changes else 0.84)
        t = r.choice(INTS)[0]
        if k < 0.25: return f"({t}){self.word(1)} {r.choice(['<', '<=', '>', '>=', '==', '!='])} ({t}){self.constant()}"
        if k < 0.45: return f"{self.load()} {r.choice(['<', '<=', '>', '>=', '==', '!='])} ({t}){r.choice([self.constant(), self.word(1)])}"
        if k < 0.60: return f"{self.word(1)} & {self.constant()}"
        if k < 0.75: return f"{self.load()} & {r.choice([1, 2, 8, 128, 255, 256, 0x8000, 0x10000, 0x80000000])}"
        if k < 0.85: return f"!{self.load()}"
        size = r.choice(INTS)
        return f"{r.choice(['--', '++'])}*({size[0]} *){self.place(size[1])} {r.choice(['== 0', '!= 0', '< 0', '> 0', '>= 0'])}"

    def statement(self, depth, pad):
        r = self.r
        k = r.random()
        if k < 0.22:
            name = f"w{self.count}"
            self.count += 1
            text = self.word()
            self.words.append(name)
            self.fresh.append(f"unsigned long {name} = 1;")
            return [f"{pad}{name} = {text};"]
        if k < 0.36:
            name = f"p{self.count}"
            self.count += 1
            # (Within the first 48 bytes: a first pointer and 0 to 15 or 0 to 24.)
            text = r.choice([f"p + {self.small()}", f"q + {self.small()}", f"p + {self.small()} * 2", f"p + (unsigned long){self.small()} * 4 / 4 + 1", f"q + {r.randrange(9)}"])
            self.fresh.append(f"unsigned char *{name} = p;")
            self.pointers.append(name)
            self.pointers.append(name)
            return [f"{pad}{name} = {text};"]
        if k < 0.52:
            t, size = r.choice(INTS)
            place = self.place(size)
            u = r.choice([t, t, "unsigned", "int", "unsigned short", "unsigned char"])
            op = r.choice(["+", "-", "^", "|", "&"])
            by = r.choice([self.constant(), r.choice(self.words), self.word(1)])
            if r.random() < 0.15: return [f"{pad}*({t} *){place} = ({t})({u})({r.choice(['-', '~'])}*({t} *){place});"]
            if r.random() < 0.15: return [f"{pad}*({t} *){place} = ({t})({u})(*({t} *){place} {r.choice(['<<', '>>'])} {r.randrange(size * 8)});"]
            return [f"{pad}*({t} *){place} = ({t})({u})(*({t} *){place} {op} {by});"]
        if k < 0.60:
            t, size = r.choice(INTS[:6])
            p = self.pointer()
            at = r.randrange(4)
            return [f"{pad}(({t} *){p})[{at + i}] = ({t}){self.constant()};" for i in range(r.choice([2, 2, 3, 4]))]
        if k < 0.70:
            t, size = r.choice(INTS)
            return [f"{pad}*({t} *){self.place(size)} = ({t}){r.choice([self.word(), self.condition(False) if r.random() < 0.5 else self.word()])};"]
        if k < 0.78: return [f"{pad}sum = sum * 3 + {self.word()};"]
        if k < 0.80:
            text, t, by = self.atomic()
            return [f"{pad}{r.choice(['', '', 'sum = sum * 3 + (unsigned long)'])}{text};"]
        if k < 0.83: return [f"{pad}sum += ({self.condition()}) ? {self.word(1)} : {self.word(1)};"]
        if k < 0.86: return [f"{pad}sum ^= leave({self.pointer()}, {self.word(1)});"]
        if depth == 0: return [f"{pad}sum += {self.word(1)};"]
        inner = pad + "    "
        if k < 0.94:
            out = [f"{pad}if ({self.condition()}) {{"]
            for _ in range(r.randrange(1, 4)): out += self.statement(depth - 1, inner)
            if r.random() < 0.15: out.append(f"{inner}return sum;")
            if r.random() < 0.5:
                out.append(f"{pad}}} else {{")
                for _ in range(r.randrange(1, 3)): out += self.statement(depth - 1, inner)
            return out + [f"{pad}}}"]
        i = f"i{self.count}"
        self.count += 1
        if r.random() < 0.35:
            # (Left in the middle.)
            out = [f"{pad}for (unsigned long {i} = 0;;) {{"]
            self.words.append(i)
            for _ in range(r.randrange(1, 3)): out += self.statement(depth - 1, inner)
            out.append(f"{inner}if (++{i} == {r.choice([2, 3, 5, 8])}{r.choice(['', ' || (' + self.condition() + ')'])}) break;")
            for _ in range(r.randrange(1, 3)): out += self.statement(depth - 1, inner)
            self.words.remove(i)
            return out + [f"{pad}}}"]
        out = [f"{pad}for (unsigned long {i} = 0; {i} < {r.choice([2, 3, 5, 8])}; {i}++) {{"]
        self.words.append(i)
        for _ in range(r.randrange(1, 4)): out += self.statement(depth - 1, inner)
        out.append(f"{inner}sum = sum * 5 + {self.pointer()}[{i} & {r.choice([1, 3, 7])}];")
        self.words.remove(i)
        return out + [f"{pad}}}"]

    def function(self, number):
        self.words = ["a", "b"]
        self.pointers = ["p", "q"]
        self.fresh = []
        self.count = 0
        body = []
        for _ in range(self.r.randrange(4, 12)): body += self.statement(2, "    ")
        out = [f"static unsigned long f{number}(unsigned char *p, unsigned char *q, unsigned long a, unsigned long b) {{", "    unsigned long sum = 0;"]
        out += [f"    {line}" for line in self.fresh] + body
        used = [w for w in self.words if w[0] == "w"][-3:]
        out += [f"    return sum{''.join(' * 7 + ' + w for w in used)};", "}"]
        return "\n".join(out)

    def program(self):
        lines = ["int printf(const char *, ...);",
                 "static unsigned char area[128] __attribute__((aligned(16)));",
                 "static long xl[8] = {3, 0, 15, 7, 1, 9, 12, 4};",
                 "static int xi[8] = {5, 1, 0, 14, 8, 2, 11, 6};",
                 "static unsigned xu[8] = {0, 13, 4, 2, 9, 15, 1, 10};",
                 "static unsigned short xs[8] = {7, 3, 12, 0, 5, 8, 1, 14};",
                 "static unsigned char xc[8] = {2, 6, 0, 11, 15, 4, 9, 3};",
                 "static unsigned long far[8] = {0x700000002ul, 0xFFFFFFFF00000005ul, 0x10000000Dul, 0x8000000000000009ul, 3, 0x7F00000000000001ul, 0xABCDEF0000000008ul, 12};",
                 "static const unsigned long edge[8] = {0, 0x1122334455667788ul, 0xFFFFFFFFFFFFFFF0ul, 0x80000000ul, 0xFFFFFFFFul, 0x7FFFFFFFFFFFFFFFul, 5, 0xFFFFFFFF80000001ul};",
                 "static unsigned long mix(unsigned long h, unsigned long v) { h ^= v + 0x9E3779B97F4A7C15ul + (h << 6) + (h >> 2); return h * 0xFF51AFD7ED558CCDul; }",
                 "__attribute__((noinline)) static unsigned long leave(unsigned char *p, unsigned long v) { p[1] ^= (unsigned char)v; return p[0] * 3 + (v >> 3); }"]
        for number in range(self.functions): lines.append(self.function(number))
        for n in range(self.functions):
            lines.append(f"static void t{n}(void) {{ unsigned long h = {n}; for (int k = 0; k < 16; k++) {{ for (int i = 0; i < 128; i++) area[i] = (unsigned char)(i * 37 + k * 11); "
                         f"h = mix(h, f{n}(area, area + (k < 8 ? 40 : k), edge[k & 7], edge[k * 5 + 3 & 7])); for (int i = 0; i < 128; i++) h = mix(h, area[i]); }} printf(\"f{n} %lx\\n\", h); }}")
        lines.append("int main(void) {")
        lines += [f"    t{n}();" for n in range(self.functions)]
        lines += ["    return 0;", "}"]
        return "\n".join(lines) + "\n"


if __name__ == "__main__":
    sys.stdout.write(Gen(int(sys.argv[1]), int(sys.argv[2]) if len(sys.argv) > 2 else 40).program())
