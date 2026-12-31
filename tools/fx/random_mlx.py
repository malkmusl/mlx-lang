#!/usr/bin/env python3
"""random_mlx.py SEED [FUNCTIONS]: an Mlx program of many small functions on
edge values, for what only Mlx's code has (docs/internals/fast-backend.md,
"Mlx's functions"): checked, wrapping and saturating arithmetic of every
width, conversions that may trap, slices and arrays with their bounds,
optionals, error unions, structs by value, loops whose counter the bounds
come from, and calls that may be copied into their callers.

random_mlx.py --run COMPILER [COUNT] [FIRST_SEED]: COUNT programs (10, from
seed 1), each built without the fast back end and with MLX_FX=1 and 2, the
verifier running, and run: every call must give the same number or end in the
same trap at the same line; with --wide-overflow=report and =wrap too, where
an overflow does not end the program. A program that differs is named by its
seed.

The program made: `program N` calls from case N on and prints a line for each
case before it and one behind it; a trap ends it, the driver goes on with the
next case."""
import os, random, re, subprocess, sys, tempfile

TYPES = [("i8", 8, 1), ("i16", 16, 1), ("i32", 32, 1), ("i64", 64, 1),
         ("u8", 8, 0), ("u16", 16, 0), ("u32", 32, 0), ("u64", 64, 0), ("usize", 64, 0)]
BY = {t[0]: t for t in TYPES}
VECTORS = 20


def edges(t):
    name, bits, signed = t
    top = (1 << (bits - signed)) - 1
    out = [0, 1, 2, 3, 5, 7, 8, 9, 15, 16, 31, 64, 100, 126, 127]
    if bits > 8: out += [128, 255, 256, 1000, 32767]
    if bits > 16: out += [65535, 65536, 1000000, 2147483647]
    if bits > 32: out += [4294967295, 4294967296, 1 << 40]
    out += [top, top - 1, top - 7, top // 2, top // 2 + 1]
    if signed: out += [-1, -2, -3, -8, -9, -100, -top, -top + 6, -(top // 2)]
    return sorted(set(v for v in out if -top <= v <= top))


class Gen:
    def __init__(self, seed, functions):
        self.r = random.Random(seed)
        self.functions = functions
        self.made = []      # (name, parameter types, result type, kind)
        self.lines = []

    def literal(self, t):
        name, bits, signed = t
        if self.r.random() < 0.7: v = self.r.choice(edges(t))
        else: v = self.r.getrandbits(self.r.randrange(1, bits - signed + 1))
        if v < 0: return f"({v})"
        return str(v)

    def leaf(self, t):
        names = [n for n, k in self.scope if k == t[0]]
        if names and self.r.random() < 0.85: return self.r.choice(names)
        if self.r.random() < 0.3 and t[0] in ("u32", "i64", "u8", "usize"): return f"g_{t[0]}"
        return self.cast(t, self.r.choice([(n, k) for n, k in self.scope if k in BY]))

    # The number `value` (its text and its type's name) as a `t`: mostly one
    # that fits by its bits, sometimes one that may trap.
    def cast(self, t, value):
        text, kind = value
        if kind == t[0]: return text
        name, bits, signed = BY[kind]
        room = t[1] - t[2]
        if self.r.random() < 0.18: return f"@intCast({t[0]}, {text})"
        low = min(room, bits - signed)
        if self.r.random() < 0.4: low = self.r.randrange(1, low + 1)
        if low >= bits - signed and not signed: return f"@intCast({t[0]}, {text})"
        return f"@intCast({t[0]}, {text} & {(1 << low) - 1})"

    def expression(self, t, depth):
        r = self.r
        if depth <= 0 or r.random() < 0.12: return self.leaf(t)
        name, bits, signed = t
        a = lambda: self.expression(t, depth - 1)
        k = r.random()
        right = lambda: self.literal(t) if r.random() < 0.5 else a()
        if k < 0.24:
            # Checked, of numbers that mostly have room.
            op = r.choice("+-*")
            if r.random() < 0.35: return f"({a()} {op} {right()})"
            cut = (1 << r.randrange(1, max(2, (bits - signed) // 2 if op == "*" else bits - 1 - signed))) - 1
            if op == "-" and not signed: return f"(({a()} | {cut}) - ({a()} & {cut}))"
            return f"(({a()} & {cut}) {op} ({a()} & {cut}))"
        if k < 0.40: return f"({a()} {r.choice(['+%', '-%', '*%'])} {right()})"
        if k < 0.45: return f"({a()} {r.choice(['+|', '-|'])} {right()})"
        if k < 0.56: return f"({a()} {r.choice('&|^')} {right()})"
        if k < 0.64:
            by = str(r.randrange(1, bits)) if r.random() < 0.7 else f"({a()} & {bits - 1})"
            if r.random() < 0.6: return f"({a()} >> {by})"
            small = r.randrange(1, max(2, bits // 2))
            return f"(({a()} & {(1 << max(1, bits - signed - small)) - 1}) << {small})"
        if k < 0.70:
            by = r.choice([v for v in (2, 3, 4, 5, 7, 8, 10, 16, 25, 60, 64, 100, 127, 255, 1000, 1024, 65535, 1000000) if v < 1 << (bits - signed)])
            if r.random() < 0.25: return f"({a()} {r.choice('/%')} ({a()} & 7 | 1))"
            if r.random() < 0.1: return f"({a()} / {self.leaf(t)})"
            return f"({a()} {r.choice('/%')} {by})"
        if k < 0.74: return f"(-{a()})" if signed and r.random() < 0.6 else f"(~{a()})"
        if k < 0.82: return f"(if {self.condition(depth - 1)} {{ {a()} }} else {{ {a()} }})"
        if k < 0.88:
            of = r.choice(TYPES)
            return self.cast(t, (self.expression(of, depth - 1), of[0]))
        if k < 0.94:
            array = r.choice([(n, k) for n, k in self.scope if k.startswith("[")])
            of = array[1][1:]
            return self.cast(t, (f"{array[0]}[{self.index(array[0], depth - 1)}]", of))
        calls = [m for m in self.made if m[3] == "plain" and m[2] == name]
        if calls:
            f = r.choice(calls)
            return f"{f[0]}({', '.join(self.expression(BY[p], 0) for p in f[1])}, s)"
        return self.leaf(t)

    def index(self, array, depth):
        r = self.r
        k = r.random()
        counters = [n for n, kind in self.scope if n.startswith("at")]
        if counters and k < 0.5: return r.choice(counters)
        whole = self.expression(BY["usize"], depth)
        if k < 0.8: return f"({whole} & 7)"
        if k < 0.95: return f"({whole} % {array}.length)"
        return whole

    def condition(self, depth):
        r = self.r
        k = r.random()
        if depth > 0 and k < 0.2: return f"({self.condition(depth - 1)} {r.choice(['&&', '||'])} {self.condition(depth - 1)})"
        if depth > 0 and k < 0.25: return f"!({self.condition(depth - 1)})"
        t = r.choice(TYPES)
        other = self.literal(t) if r.random() < 0.6 else self.expression(t, depth - 1)
        return f"{self.expression(t, max(0, depth - 1))} {r.choice(['<', '<=', '>', '>=', '==', '!='])} {other}"

    def say(self, indent, text): self.lines.append("    " * indent + text)

    def fresh(self, stem):
        self.count += 1
        return f"{stem}{self.count}"

    def statement(self, indent, depth):
        r = self.r
        k = r.random()
        held = list(self.scope)
        variables = [(n, kind) for n, kind in self.scope if n.startswith("v")]
        if k < 0.25 or not variables:
            t = r.choice(TYPES)
            name = self.fresh("v")
            self.say(indent, f"var {name}: {t[0]} = {self.expression(t, 2)}")
            self.scope.append((name, t[0]))
            return
        if k < 0.45:
            name, kind = r.choice(variables)
            self.say(indent, f"{name} {r.choice(['=', '+%=', '^=', '=', '-%='])} {self.expression(BY[kind], 3)}")
            return
        if k < 0.52:
            name, kind = r.choice(variables)
            self.say(indent, f"{name} {r.choice(['+=', '-='])} {self.expression(BY[kind], 1)} & {r.choice([1, 3, 7, 15])}")
            return
        if k < 0.60:
            self.say(indent, f"room[{self.index('room', 1)}] = {self.expression(BY[self.room], 2)}")
            return
        if k < 0.66:
            self.say(indent, f"p.{r.choice(['a', 'd'])} = {self.expression(BY['i16'], 2)}" if r.random() < 0.5 else f"p.b = {self.expression(BY['u32'], 2)}")
            return
        if k < 0.72:
            calls = [m for m in self.made if m[3] == "optional"]
            if calls:
                f = r.choice(calls)
                name = self.fresh("o")
                self.say(indent, f"const {name} = {f[0]}({', '.join(self.expression(BY[p], 1) for p in f[1])}, s)")
                into, kind = r.choice(variables)
                self.say(indent, f"if {name} != null {{ {into} = {self.cast(BY[kind], (name + '.?', f[2]))} }} else {{ {into} = {self.leaf(BY[kind])} }}")
                return
        if k < 0.77 and self.kind == "failing":
            calls = [m for m in self.made if m[3] == "failing"]
            if calls and r.random() < 0.7:
                f = r.choice(calls)
                name = self.fresh("v")
                self.say(indent, f"var {name}: {f[2]} = try {f[0]}({', '.join(self.expression(BY[p], 1) for p in f[1])}, s)")
                self.scope.append((name, f[2]))
            else:
                self.say(indent, f"if {self.condition(1)} {{ return Bad.{r.choice(['Low', 'High'])} }}")
            return
        if depth <= 0: return
        if k < 0.88:
            self.say(indent, f"if {self.condition(2)} {{")
            for _ in range(r.randrange(1, 4)): self.statement(indent + 1, depth - 1)
            self.scope = list(held)
            if r.random() < 0.5:
                self.say(indent, "} else {")
                for _ in range(r.randrange(1, 3)): self.statement(indent + 1, depth - 1)
                self.scope = list(held)
            self.say(indent, "}")
            return
        at = self.fresh("at")
        end = r.choice(["s.length", "room.length", str(r.randrange(1, 9)), "s.length - 1", f"({self.leaf(BY['usize'])} & 15)"])
        self.say(indent, f"var {at}: usize = {r.choice(['0', '0', '1'])}")
        self.say(indent, f"while {at} < {end} {{")
        self.scope.append((at, "usize"))
        for _ in range(r.randrange(1, 4)): self.statement(indent + 1, depth - 1)
        if r.random() < 0.2: self.say(indent + 1, f"if {self.condition(1)} {{ break }}")
        # (A bound that wrapped: the loop would go on for years.)
        if "- 1" in end: self.say(indent + 1, f"if {at} > 40 {{ break }}")
        self.say(indent + 1, f"{at} += {r.choice([1, 1, 1, 2, 3])}")
        self.say(indent, "}")
        self.scope = list(held)

    def function(self, number):
        r = self.r
        self.count = 0
        parameters = [r.choice(TYPES)[0] for _ in range(r.randrange(1, 4))]
        result = r.choice(TYPES)
        self.kind = r.choice(["plain", "plain", "optional", "failing"])
        self.room = r.choice(TYPES)[0]
        self.scope = [(f"x{i}", p) for i, p in enumerate(parameters)] + [("s", "[u16"), ("room", "[" + self.room), ("p.a", "i16"), ("p.b", "u32"), ("p.d", "i16")]
        name = f"f{number}"
        answer = {"plain": "", "optional": "?", "failing": "Bad!"}[self.kind] + result[0]
        head = r.choice(["fn", "fn", "noinline fn"])
        self.say(0, f"{head} {name}({', '.join(f'x{i}: {p}' for i, p in enumerate(parameters))}, s: []const u16) {answer if self.kind == 'failing' else '-> ' + answer} {{")
        self.say(1, f"var room: [8]{self.room} = [8]{self.room}{{ {', '.join(str(r.randrange(0, 100)) for _ in range(8))} }}")
        self.say(1, f"var p = Pair.{{ .a = {r.randrange(-9, 99)}, .b = {r.randrange(0, 70000)}, .d = {r.randrange(0, 99)} }}")
        for _ in range(r.randrange(3, 8)): self.statement(1, 2)
        if self.kind == "optional": self.say(1, f"if {self.condition(1)} {{ return null }}")
        whole = self.expression(result, 2)
        for n, kind in self.scope:
            if n.startswith("v") and r.random() < 0.7: whole = f"{whole} ^ {self.cast(result, (n, kind)) if kind != result[0] else n}"
        self.say(1, f"return {whole}")
        self.say(0, "}")
        self.say(0, "")
        self.made.append((name, parameters, result[0], self.kind))

    def program(self):
        self.lines += ['const std = @import("std")', 'const crash = @import("std.crash")', "",
                       "const Bad = error { Low, High }",
                       "const Pair = struct {", "    a: i16", "    b: u32", "    d: i16", "}",
                       "var g_u32: u32 = 77 // (per run)", "var g_i64: i64 = -5 // (per run)", "var g_u8: u8 = 200 // (per run)", "var g_usize: usize = 6 // (per run)",
                       "var words: [8]u16 = [8]u16{ 1, 65535, 3, 200, 32768, 0, 77, 9 } // (per run)", ""]
        for t in TYPES:
            values = edges(t)
            self.say(0, f"const edges_{t[0]} = [{len(values)}]{t[0]}{{ {', '.join(map(str, values))} }}")
        self.say(0, "")
        for number in range(self.functions): self.function(number)
        for number, (name, parameters, result, kind) in enumerate(self.made):
            self.say(0, f"noinline fn case{number}(at: usize) -> u64 {{")
            given = []
            for i, p in enumerate(parameters):
                n = len(edges(BY[p]))
                given.append(f"edges_{p}[(at * {self.r.choice([1, 3, 5, 7, 11, 13])} + {self.r.randrange(n)}) % {n}]")
            self.say(1, f"const length = {self.r.choice(['8', '8', 'at % 9'])}")
            call = f"{name}({', '.join(given)}, words[0..length])"
            bits = (lambda text: f"@intCast(u64, {text})" if not BY[result][2] else f"signed(@intCast(i64, {text}))")
            if kind == "plain": self.say(1, f"return {bits(call)}")
            elif kind == "optional":
                self.say(1, f"const found = {call}")
                self.say(1, "if found == null { return 4242424242 }")
                self.say(1, f"return {bits('found.?')}")
            else:
                self.say(1, f"const outcome = {call}")
                self.say(1, "match outcome {")
                self.say(2, "Bad.Low => { return 1111111111 }")
                self.say(2, "Bad.High => { return 2222222222 }")
                self.say(2, "else => {}")
                self.say(1, "}")
                self.say(1, f"return reached{number}(outcome)")
            self.say(0, "}")
            if kind == "failing":
                self.say(0, f"fn reached{number}(outcome: Bad!{result}) -> u64 {{")
                self.say(1, f"const value = took{number}(outcome)")
                self.say(1, "if value == null { return 3333333333 }")
                self.say(1, f"return {bits('value.?')}")
                self.say(0, "}")
                self.say(0, f"fn took{number}(outcome: Bad!{result}) -> ?{result} {{")
                self.say(1, f"var got: ?{result} = null")
                self.say(1, f"@discardError(give{number}(outcome, &got))")
                self.say(1, "return got")
                self.say(0, "}")
                self.say(0, f"fn give{number}(outcome: Bad!{result}, into: *?{result}) Bad!void {{")
                self.say(1, "into.* = try outcome")
                self.say(0, "}")
            self.say(0, "")
        text = "\n".join(self.lines)
        text += """
fn signed(value: i64) -> u64 {
    if value < 0 { return ~@intCast(u64, -(value + 1)) }
    return @intCast(u64, value)
}

fn put(first: u8, number: u64) -> void {
    var text: [24]u8 = undefined
    text[23] = '\\n'
    var at: usize = 23
    var rest = number
    while true {
        at -= 1
        text[at] = '0' + @intCast(u8, rest % 10)
        rest /= 10
        if rest == 0 { break }
    }
    at -= 1
    text[at] = first
    _ = std.io.writeAll(std.io.stdout(), text[at..24])
}

fn number(text: [*]const u8) -> usize {
    var value: usize = 0
    var at: usize = 0
    while unsafe { text[at] } != 0 {
        value = value * 10 + @intCast(usize, unsafe { text[at] } - '0')
        at += 1
    }
    return value
}

pub fn main(arguments: [][*]const u8) -> u8 {
    _ = crash.install()
    if arguments.length != 2 { return 3 }
    var n = number(arguments[1])
"""
        text += f"    while n < {self.functions * VECTORS} {{\n        put('c', @intCast(u64, n))\n        const at = n % {VECTORS}\n        const f = n / {VECTORS}\n"
        for number in range(self.functions): text += f"        if f == {number} {{ put('=', case{number}(at)) }}\n"
        text += "        n += 1\n    }\n    return 13\n}\n"
        return text


FRAME = re.compile(r"\+0x[0-9a-f]+")
# An overflow that goes on in a copied function: the line goes on with the
# function the copy is in, which the old way, where it is a call, does not say.
COPIED = re.compile(r"(goes on\) in \S+ at \S+) in .*")


# What a run of every case gives: per case its number, or the trap's report.
def trace(program, cases, state):
    out, at, reports = [], 0, []
    environment = dict(os.environ, XDG_STATE_HOME=state)
    while at < cases:
        run = subprocess.run([program, str(at)], capture_output=True, text=True, errors="replace", env=environment, timeout=60)
        lines = run.stdout.split("\n")
        last = at
        for line in lines:
            if line.startswith("c"): last = int(line[1:])
            elif line.startswith("="): out.append((last, line))
        said = [FRAME.sub("", line).replace(" (inlined) at ", " at ") for line in run.stderr.split("\n") if line.startswith(("  at ", "  from ")) or "overflow" in line or "trap" in line.lower() or "bounds" in line]
        # An overflow that goes on is said once for each address it is at,
        # and a condition the fast way wrote twice (a loop's) has two: the
        # different lines are compared, not how often each stands there.
        said = list(dict.fromkeys(COPIED.sub(r"\1", line) for line in said))
        if run.returncode == 13:
            reports.append(tuple(said))
            break
        out.append((last, "trap", run.returncode, tuple(said)))
        at = last + 1
    return out + reports


def main():
    if sys.argv[1] != "--run":
        sys.stdout.write(Gen(int(sys.argv[1]), int(sys.argv[2]) if len(sys.argv) > 2 else 16).program())
        return
    compiler = sys.argv[2]
    count = int(sys.argv[3]) if len(sys.argv) > 3 else 10
    first = int(sys.argv[4]) if len(sys.argv) > 4 else 1
    functions = 16
    clean = {k: v for k, v in os.environ.items() if not k.startswith("MLX_FX")}
    ran = traps = skipped = 0
    with tempfile.TemporaryDirectory(prefix="mlx-fx-random.") as work:
        source = work + "/random.mlx"
        for seed in range(first, first + count):
            with open(source, "w") as f: f.write(Gen(seed, functions).program())
            for mode in ("trap", "report", "wrap"):
                plain = None
                for level in ("0", "1", "2"):
                    os.makedirs(f"{work}/{level}", exist_ok=True)
                    program = f"{work}/{level}/random"
                    environment = dict(clean, MLX_FX=level, **({} if level == "0" else {"MLX_FX_VERIFY": "2"}))
                    made = subprocess.run([compiler, "--quiet", f"--wide-overflow={mode}", source, "-o", program], capture_output=True, text=True, env=environment)
                    if made.returncode != 0:
                        if level == "0":
                            skipped += 1
                            print(f"seed {seed}: the compiler refuses it: {(made.stdout + made.stderr).strip().splitlines()[0][:200]}")
                            break
                        sys.exit(f"seed {seed} ({mode}) does not compile with MLX_FX={level}: {(made.stdout + made.stderr)[-600:]}")
                    got = trace(program, functions * VECTORS, work)
                    if plain is None:
                        plain = got
                        ran += functions * VECTORS
                        traps += sum(1 for g in got if len(g) == 4 and g[1] == "trap")
                    elif got != plain:
                        for a, b in zip(plain, got):
                            if a != b: sys.exit(f"seed {seed} ({mode}): MLX_FX={level} gives {b}\n  without fx {a}\n  (tools/fx/random_mlx.py {seed} writes the program)")
                        sys.exit(f"seed {seed} ({mode}): MLX_FX={level} gives {len(got)} results, {len(plain)} without fx")
                if plain is None: break
    if skipped * 4 > count: sys.exit(f"{skipped} of {count} programs are refused by the compiler: the generator writes what is no Mlx")
    print(f"{count - skipped} programs, {ran} calls in three overflow modes, {traps} of them end in a trap: the same with fx and without")


main()
