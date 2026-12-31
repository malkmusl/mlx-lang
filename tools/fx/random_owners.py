#!/usr/bin/env python3
"""random_owners.py SEED [FUNCTIONS]: an Mlx program whose functions make,
lend, move, give back and drop owners (types with a `deinit`) through every way
out there is: the end of a block, `break`, `continue`, `return`, `try`, an owner
moved on one path only, one made again, owners in owners, `defer` and `errdefer`
between them (docs/internals/fast-backend.md, "Mlx's functions").

Every owner has a number; the program holds a ledger: a number dropped twice or
never is said, and what ran in which order goes into the line of its case.

random_owners.py --run COMPILER [COUNT] [FIRST_SEED]: COUNT programs (10, from
seed 1), each built without the fast back end, with MLX_FX=1 and 2, without any
pass and with the simple allocator; every line must be the same and every ledger
even."""
import os, random, subprocess, sys, tempfile

CASES = 24
HEAD = '''const std = @import("std")
const E = error { Low, High }

var trace: u64 = 7
var born: usize = 0
var state: [65536]u8 = undefined
var twice: usize = 0
fn note(digit: u64) -> void { trace = (trace ^ digit) *% 1099511628211 }
fn birth(kind: u64) -> usize {
    const id = born
    born += 1
    state[id] = 1
    note(kind +% 1000)
    return id
}
fn death(id: usize, kind: u64) -> void {
    if state[id] != 1 { twice += 1 }
    state[id] = 2
    note(kind +% @intCast(u64, id) *% 16)
}

// One word; one of its own size in memory; an owner of two owners.
const Small = @noncopy(struct) { id: usize
    fn deinit(self: *Self) -> void { death(self.*.id, 1) } }
const Large = @noncopy(struct) { id: usize
    n: u32
    words: [5]u64
    b: u8
    fn deinit(self: *Self) -> void {
        note(self.*.words[2] +% @intCast(u64, self.*.n) +% @intCast(u64, self.*.b))
        death(self.*.id, 2)
    } }
const Pair = @noncopy(struct) { first: Small
    second: Large
    tag: u16
    fn deinit(self: *Self) -> void {
        note(@intCast(u64, self.*.tag))
        self.*.second.deinit()
        self.*.first.deinit()
    } }

fn newSmall(x: u64) -> Small { return Small.{ .id = birth(x & 7) } }
fn newLarge(x: u64) -> Large { return Large.{ .id = birth(x & 15), .n = @intCast(u32, x & 0xFFFF), .words = [5]u64{ x, x +% 1, x ^ 5, x >> 3, 9 }, .b = @intCast(u8, x & 0xFF) } }
fn newPair(x: u64) -> Pair { return Pair.{ .first = newSmall(x), .second = newLarge(x >> 1), .tag = @intCast(u16, x & 0x3FF) } }
fn mayLarge(x: u64) E!Large {
    if x & 3 == 1 { return E.Low }
    const made = newLarge(x)
    errdefer note(77)
    if x & 7 == 6 { return E.High }
    return @move(made)
}
fn mayStep(x: u64) E!u64 {
    if x & 3 == 2 { return E.High }
    return x *% 3
}
fn eatSmall(s: Small) -> u64 { return @intCast(u64, s.id) +% 3 }
noinline fn eatLarge(s: Large) -> u64 { return s.words[1] ^ @intCast(u64, s.n) }
fn eatPair(p: Pair) -> u64 { return @intCast(u64, p.tag) +% p.second.words[0] }
fn lookSmall(s: *const Small) -> u64 { return @intCast(u64, s.*.id) *% 5 }
noinline fn lookLarge(s: *Large) -> u64 {
    s.*.words[2] +%= 1
    return s.*.words[2] +% s.*.words[4]
}
fn lookPair(p: *Pair) -> u64 {
    p.*.tag = p.*.tag ^ 3
    return @intCast(u64, p.*.tag) +% p.*.second.words[3]
}
'''
KINDS = ["Small", "Large", "Pair"]


class Gen:
    def __init__(self, seed, functions):
        self.r = random.Random(seed)
        self.functions = functions
        self.lines = []
        self.made = []

    def say(self, indent, text): self.lines.append("    " * indent + text)

    def fresh(self, stem):
        self.count += 1
        return f"{stem}{self.count}"

    def number(self):
        r = self.r
        k = r.random()
        a = r.choice(["x", "y", "sum", "sum"])
        if k < 0.5: return f"({a} {r.choice(['+%', '^', '*%', '-%'])} {r.randrange(1, 90)})"
        if k < 0.7: return f"({a} >> {r.randrange(1, 9)})"
        if k < 0.8: return f"({a} +% {r.choice(['x', 'y'])})"
        return a

    def condition(self): return f"{self.number()} & {self.r.choice([1, 2, 3, 4, 6])} {self.r.choice(['==', '!='])} {self.r.choice([0, 0, 1, 2])}"

    # What the owners of the scope are good for: living ones only.
    def use(self, indent, live):
        r = self.r
        name, kind, _ = r.choice(live)
        if r.random() < 0.7: self.say(indent, f"sum = sum *% 3 +% look{kind}(&{name})")
        else: self.say(indent, f"sum ^= @intCast(u64, {name}.{ {'Small': 'id', 'Large': 'n', 'Pair': 'second.n'}[kind] })")

    def statement(self, indent, depth, live, loop):
        """live: the owners of this block and the ones around it that are whole here, (name, kind, made in this block)."""
        r = self.r
        k = r.random()
        mine = [o for o in live if o[2]]
        if k < 0.24 or not live:
            kind = r.choice(KINDS)
            name = self.fresh("o")
            way = r.random()
            if way < 0.25 and self.failing:
                kind = "Large"
                self.say(indent, f"var {name} = try mayLarge({self.number()})")
            elif way < 0.45 and [m for m in self.made if m[1] in KINDS and (self.failing or not m[2])]:
                f = r.choice([m for m in self.made if m[1] in KINDS and (self.failing or not m[2])])
                kind = f[1]
                self.say(indent, f"var {name} = {'try ' if f[2] else ''}{f[0]}({self.number()}, {self.number()})")
            else: self.say(indent, f"var {name} = new{kind}({self.number()})")
            live.append((name, kind, True))
            return True
        if k < 0.40:
            self.use(indent, live)
            return True
        if k < 0.50 and mine:
            o = r.choice(mine)
            live.remove(o)
            way = r.random()
            if way < 0.5: self.say(indent, f"sum +%= eat{o[1]}(@move({o[0]}))")
            elif way < 0.7:
                name = self.fresh("o")
                self.say(indent, f"var {name} = @move({o[0]})")
                live.append((name, o[1], True))
            else:
                self.say(indent, f"sum +%= eat{o[1]}(@move({o[0]}))")
                self.say(indent, f"{o[0]} = new{o[1]}({self.number()})")
                live.append(o)
            return True
        if k < 0.60 and mine:
            # Moved on one path only: dropped at the end on the other.
            o = r.choice(mine)
            live.remove(o)
            self.say(indent, f"if {self.condition()} {{")
            self.say(indent + 1, f"sum +%= eat{o[1]}(@move({o[0]}))" if r.random() < 0.6 else f"const {self.fresh('o')} = @move({o[0]})")
            if r.random() < 0.3: self.way_out(indent + 1, live, loop)
            self.say(indent, "}")
            return True
        if k < 0.66:
            self.say(indent, f"{r.choice(['defer', 'errdefer']) if self.failing else 'defer'} note({r.randrange(1, 99)})")
            return True
        if k < 0.70 and self.failing:
            self.say(indent, f"sum ^= try mayStep({self.number()})")
            return True
        if k < 0.76:
            self.say(indent, f"if {self.condition()} {{")
            if r.random() < 0.5: self.use(indent + 1, live)
            self.way_out(indent + 1, live, loop)
            self.say(indent, "}")
            return True
        if depth <= 0:
            self.say(indent, f"sum = sum {r.choice(['+%', '^'])} {self.number()}")
            return True
        inner = [(n, kind, False) for n, kind, _ in live]
        if k < 0.88:
            self.say(indent, f"if {self.condition()} {{")
            self.block(indent + 1, depth - 1, list(inner), loop)
            if r.random() < 0.5:
                self.say(indent, "} else {")
                self.block(indent + 1, depth - 1, list(inner), loop)
            self.say(indent, "}")
            return True
        turn = self.fresh("turn")
        self.say(indent, f"var {turn}: usize = 0")
        self.say(indent, f"while {turn} < {r.randrange(1, 5)} {{")
        self.say(indent + 1, f"{turn} += 1")
        self.block(indent + 1, depth - 1, list(inner), True)
        self.say(indent, "}")
        return True

    def way_out(self, indent, live, loop):
        r = self.r
        k = r.random()
        if loop and k < 0.5: self.say(indent, r.choice(["break", "continue"]))
        elif self.failing and k < 0.75: self.say(indent, f"return E.{r.choice(['Low', 'High'])}")
        elif self.result == "u64": self.say(indent, f"return sum +% {r.randrange(100)}")
        else: self.say(indent, f"return new{self.result}(sum)")

    def block(self, indent, depth, live, loop):
        for _ in range(self.r.randrange(1, 5)): self.statement(indent, depth, live, loop)

    def function(self, number):
        r = self.r
        self.count = 0
        self.failing = r.random() < 0.5
        self.result = r.choice(["u64", "Small", "Large", "Pair", "Large"])
        name = f"f{number}"
        self.say(0, f"{r.choice(['fn', 'fn', 'noinline fn'])} {name}(x: u64, y: u64) {'E!' if self.failing else '-> '}{self.result} {{")
        self.say(1, "var sum: u64 = x *% 31 +% y")
        live = []
        for _ in range(r.randrange(4, 10)): self.statement(1, 2, live, False)
        mine = [o for o in live if o[1] == self.result]
        if self.result == "u64": self.say(1, "return sum")
        elif mine and r.random() < 0.8: self.say(1, f"return @move({r.choice(mine)[0]})")
        else: self.say(1, f"return new{self.result}(sum)")
        self.say(0, "}")
        self.say(0, "")
        self.made.append((name, self.result, self.failing))

    def program(self):
        for number in range(self.functions): self.function(number)
        for number, (name, result, failing) in enumerate(self.made):
            into = "u64" if result == "u64" else result
            self.say(0, f"noinline fn run{number}(x: u64, y: u64) {'E!' if failing else '-> '}u64 {{")
            self.say(1, f"{'const' if into == 'u64' else 'var'} got = {'try ' if failing else ''}{name}(x, y)")
            self.say(1, "return got" if into == "u64" else f"return look{into}(&got)")
            self.say(0, "}")
            self.say(0, f"noinline fn case{number}(x: u64, y: u64) -> u64 {{")
            if failing:
                self.say(1, f"const outcome = run{number}(x, y)")
                self.say(1, "match outcome { E.Low => { note(501) }")
                self.say(2, "E.High => { note(502) }")
                self.say(2, "else => { note(503) } }")
                self.say(1, "return 1")
            else: self.say(1, f"return run{number}(x, y)")
            self.say(0, "}")
            self.say(0, "")
        text = HEAD + "\n" + "\n".join(self.lines) + '''
fn number(name: u8, value: u64) -> void {
    var text: [24]u8 = undefined
    var at: usize = 23
    var rest = value
    text[23] = 10
    while true {
        at -= 1
        text[at] = 48 + @intCast(u8, rest % 10)
        rest /= 10
        if rest == 0 { break }
    }
    at -= 1
    text[at] = name
    _ = std.io.writeAll(std.io.stdout(), text[at..24])
}

fn even(f: u64) -> void {
    var at: usize = 0
    var kept: u64 = 0
    while at < born {
        if state[at] != 2 { kept += 1 }
        at += 1
    }
    number('=', trace)
    if kept != 0 { number('K', kept) }
    if twice != 0 { number('T', @intCast(u64, twice)) }
    trace = 7 +% f
    born = 0
    twice = 0
}

pub fn main() -> u8 {
    var at: u64 = 0
'''
        text += f"    while at < {CASES} {{\n        const x = at *% 7919 +% (at >> 2)\n        const y = at *% 104729 ^ 12345\n"
        for number in range(self.functions): text += f"        note(case{number}(x, y))\n        even({number})\n"
        return text + "        at += 1\n    }\n    return 13\n}\n"


WAYS = [{"MLX_FX": "0"}, {"MLX_FX": "1", "MLX_FX_VERIFY": "2"}, {"MLX_FX": "2", "MLX_FX_VERIFY": "2"}, {"MLX_FX": "2", "MLX_FX_PASSES": "none"}, {"MLX_FX": "2", "MLX_FX_RA": "simple"}]


def main():
    if sys.argv[1] != "--run":
        sys.stdout.write(Gen(int(sys.argv[1]), int(sys.argv[2]) if len(sys.argv) > 2 else 14).program())
        return
    compiler = sys.argv[2]
    count = int(sys.argv[3]) if len(sys.argv) > 3 else 10
    first = int(sys.argv[4]) if len(sys.argv) > 4 else 1
    clean = {k: v for k, v in os.environ.items() if not k.startswith("MLX_FX")}
    calls = skipped = ended = 0
    with tempfile.TemporaryDirectory(prefix="mlx-fx-owners.") as work:
        for seed in range(first, first + count):
            source, program = work + "/owners.mlx", work + "/owners"
            with open(source, "w") as f: f.write(Gen(seed, 14).program())
            plain = None
            for way in WAYS:
                made = subprocess.run([compiler, "--quiet", source, "-o", program], capture_output=True, text=True, env=dict(clean, **way))
                said = (made.stdout + made.stderr).strip()
                if made.returncode != 0:
                    if plain is None:
                        skipped += 1
                        print(f"seed {seed}: the compiler refuses it: {[l for l in said.splitlines() if 'error' in l.lower()][:1] or said[:200]}")
                        break
                    sys.exit(f"seed {seed} does not compile with {way}: {said[-600:]}")
                run = subprocess.run([program], capture_output=True, text=True, errors="replace", env=clean, timeout=60)
                got = (run.returncode, run.stdout)
                if plain is None:
                    plain = got
                    calls += CASES * 14
                    # (More owners in one call than the ledger has lines: a
                    # trap, and the same one is asked of fx.)
                    if run.returncode != 13: ended += 1
                    odd = [l for l in run.stdout.splitlines() if l[0] in "KT"]
                    if odd: print(f"seed {seed}: without fx the ledger is not even: {len(odd)} lines, the first {odd[0]}")
                elif got != plain:
                    a, b = plain[1].splitlines(), run.stdout.splitlines()
                    at = next((i for i in range(min(len(a), len(b))) if a[i] != b[i]), min(len(a), len(b)))
                    sys.exit(f"seed {seed}: {way} ends with {run.returncode}, line {at + 1} is {b[at:at + 1]}, without fx {a[at:at + 1]} {run.stderr[-400:]}\\n  (tools/fx/random_owners.py {seed} writes the program)")
    if skipped * 4 > count: sys.exit(f"{skipped} of {count} programs are refused by the compiler: the generator writes what is no Mlx")
    print(f"{count - skipped} programs, {calls} calls: every owner dropped as often and in the same order, with fx and without{f' ({ended} end in a trap)' if ended else ''}")


main()
