#!/usr/bin/env python3
"""random_program.py SEED [SIZE]: a random C++ program without undefined
behaviour that prints a checksum after every call (tools/check_fx_random.sh).

Everything a program does is defined under -fwrapv -fno-strict-aliasing:
shift counts are masked, divisors are never 0 or -1, a float becomes an
integer only inside the integer's range, a NaN is hashed as one value,
calls are statements of their own, every loop is bounded, every variable
has a value from its start.

With -DPART=1 and -DPART=2 the same text is two translation units (for a
program put together from two compilers' objects); without PART it is one.
"""
import random
import sys

INTS = ['i8', 'u8', 'i16', 'u16', 'i32', 'u32', 'i64', 'u64']
BITS = {'i8': 8, 'u8': 8, 'i16': 16, 'u16': 16, 'i32': 32, 'u32': 32, 'i64': 64, 'u64': 64, 'i128': 128, 'u128': 128, 'bool': 1}
FLOATS = ['f32', 'f64']
PRELUDE = '''typedef signed char i8; typedef unsigned char u8; typedef short i16; typedef unsigned short u16;
typedef int i32; typedef unsigned int u32; typedef long i64; typedef unsigned long u64;
typedef __int128 i128; typedef unsigned __int128 u128; typedef float f32; typedef double f64;
extern "C" int printf(const char*, ...);
extern "C" void* memcpy(void*, const void*, unsigned long);
extern "C" void* memset(void*, int, unsigned long);
extern "C" void* memmove(void*, const void*, unsigned long);
#define NOINLINE __attribute__((noinline))
#define ALWAYS inline __attribute__((always_inline))
#ifndef PART
#define PART 0
#endif
static u64 mix(u64 h, u64 v) { h ^= v + 0x9E3779B97F4A7C15ul + (h << 6) + (h >> 2); return h * 0xFF51AFD7ED558CCDul; }
static u64 fbits(f64 v) { u64 b; if (v != v) return 0x7FF8000000000000ul; memcpy(&b, &v, 8); return b; }
static u64 fbits(f32 v) { u32 b; if (v != v) return 0x7FC00000ul; memcpy(&b, &v, 4); return b; }
static ALWAYS i32 toint(f64 v) { return v > -2e9 && v < 2e9 ? (i32)v : 7; }
static ALWAYS i64 tolong(f64 v) { return v > -9e18 && v < 9e18 ? (i64)v : 9; }
static ALWAYS u64 toulong(f64 v) { return v > -0.5 && v < 1.8e19 ? (u64)v : 11; }
static ALWAYS u32 touint(f32 v) { return v > -0.5f && v < 4.2e9f ? (u32)v : 13; }
'''


class Var:
    def __init__(self, name, type, kind='var', length=0, const=False):
        self.name, self.type, self.kind, self.length, self.const = name, type, kind, length, const
        self.volatile = name.startswith(('vol', 'gvol'))


class Gen:
    def __init__(self, seed, size=1.0):
        self.r = random.Random(seed)
        self.size = size
        self.out = []
        self.structs = {}      # name -> [(field, type, arraylen, bits)]
        self.functions = []    # (name, ret, [types], cost, linkage)
        self.globals = []
        self.count = 0
        self.scopes = []
        self.cost = 0
        self.weight = 1
        self.indent = 1
        self.inloop = 0
        self.inswitch = 0
        self.nowrite = 0
        self.localness = self.r.choice([0.2, 0.7, 0.95])
        self.weird = 0

    # -- names, choices ---------------------------------------------------
    def name(self, p):
        self.count += 1
        return f'{p}{"_" if p in "iuf" else ""}{self.count}'

    def chance(self, p):
        return self.r.random() < p

    def pick(self, items):
        return self.r.choice(items)

    def emit(self, text):
        self.out.append('    ' * self.indent + text)

    # -- types --------------------------------------------------------------
    def struct_types(self):
        return [t for t in self.structs]

    def scalar(self):
        x = self.r.random()
        if x < 0.66: return self.pick(INTS)
        if x < 0.90: return self.pick(FLOATS)
        if x < 0.95: return 'bool'
        return self.pick(['i128', 'u128'])

    def make_structs(self):
        n = self.r.randint(3, 6)
        for _ in range(n):
            name = self.name('S')
            fields = []
            shape = self.r.random()
            left = self.pick([1, 2, 3, 4, 6, 8, 12, 16, 16, 20, 24, 24, 40])
            pool = INTS + FLOATS
            if shape < 0.25: pool = FLOATS
            elif shape < 0.35: pool = ['u8', 'i8', 'u16']
            elif shape < 0.45: pool = ['f32', 'i32']
            elif shape < 0.5: pool = ['i64', 'f64']
            bytes_used = 0
            while bytes_used < left and len(fields) < 9:
                t = self.pick(pool)
                b = {'f32': 4, 'f64': 8}.get(t) or BITS[t] // 8
                if bytes_used + b > left:
                    t, b = self.pick(['u8', 'i8']), 1
                fname = self.name('m')
                if self.chance(0.12) and b * 2 + bytes_used <= left:
                    k = 2 if b * 4 + bytes_used > left else self.pick([2, 4])
                    fields.append((fname, t, k, 0)); bytes_used += b * k
                elif t in ('i32', 'u32', 'u8', 'u16', 'i64') and self.chance(0.12):
                    w = self.r.randint(1, BITS[t] - 1)
                    fields.append((fname, t, 0, w)); bytes_used += b
                else:
                    fields.append((fname, t, 0, 0)); bytes_used += b
            inner = [s for s in self.structs if len(self.structs[s]) < 4]
            if inner and self.chance(0.15):
                fields.append((self.name('m'), self.pick(inner), 0, 0))
            self.structs[name] = fields
            self.out.append(f'struct {name} {{ ' + ' '.join(
                f'{t} {f}' + (f'[{k}]' if k else '') + (f' : {w}' if w else '') + ';' for f, t, k, w in fields) + ' };')
        for name, fields in self.structs.items():
            parts = []
            for f, t, k, w in fields:
                for i in (range(k) if k else [None]):
                    x = f'v.{f}' + (f'[{i}]' if i is not None else '')
                    parts.append(f'h = mix(h, {self.hash_of(t, x)});')
            self.out.append(f'static u64 hash_{name}(const {name}& v) {{ u64 h = {len(fields)}; {" ".join(parts)} return h; }}')

    def hash_of(self, t, x):
        if t in FLOATS: return f'fbits({x})'
        if t in ('i128', 'u128'): return f'(u64)({x}) ^ (u64)((u128)({x}) >> 64)'
        if t in self.structs: return f'hash_{t}({x})'
        return f'(u64)({x})'

    # -- constants -----------------------------------------------------------
    def constant(self, t):
        r = self.r
        if t == 'f64':
            return self.pick(['0.0', '-0.0', '1.0', '-1.0', '0.5', '3.0', '1e10', '-7.25', '1e-300', '1e300', '255.0', '4294967296.0', f'{r.randint(-1000, 1000)}.{r.randint(0, 99)}'])
        if t == 'f32':
            return self.pick(['0.0f', '-0.0f', '1.0f', '-1.0f', '0.5f', '2.0f', '1e10f', '-7.25f', '1e30f', '255.0f', f'{r.randint(-1000, 1000)}.{r.randint(0, 99)}f'])
        if t == 'bool': return self.pick(['true', 'false'])
        bits = BITS[t]
        x = r.random()
        if x < 0.35: v = r.randint(-4, 8)
        elif x < 0.6: v = (1 << r.randint(0, bits - 1)) + r.randint(-1, 1)
        elif x < 0.7: v = -(1 << r.randint(0, bits - 1)) + r.randint(-1, 1)
        elif x < 0.85: v = r.randint(-200, 300)
        else: v = r.getrandbits(bits)
        if bits == 128:
            v &= (1 << 128) - 1
            return f'({t})(((u128)0x{v >> 64:x}ul << 64) | 0x{v & (2 ** 64 - 1):x}ul)'
        v &= (1 << bits) - 1
        if bits == 64: return f'({t})0x{v:x}ul'
        if self.chance(0.5) and v < 2 ** 31: return str(v) if t[0] == 'u' or v < 1 << (bits - 1) else f'({t}){v}'
        return f'({t})0x{v:x}u'

    # -- places ----------------------------------------------------------------
    def vars(self):
        return [v for s in self.scopes for v in s] + self.globals

    def places(self, want=None, write=False):
        """(text, type) of the scalar places in sight."""
        found = []
        for v in self.vars():
            if write and v.const: continue
            if write and self.nowrite and v not in self.globals and not v.volatile: continue
            if v.kind == 'var':
                if v.type in self.structs:
                    found += self.fields_of(v.name + '.', v.type)
                else: found.append((v.name, v.type))
            elif v.kind == 'array':
                i = self.index(v.length)
                if v.type in self.structs: found += self.fields_of(f'{v.name}[{i}].', v.type)
                else: found.append((f'{v.name}[{i}]', v.type))
            elif v.kind == 'pointer':
                if v.type in self.structs: found += self.fields_of(v.name + '->', v.type)
                else:
                    found.append((f'(*{v.name})' if self.chance(0.7) else f'{v.name}[0]', v.type))
        if want is not None: found = [p for p in found if p[1] in want]
        return found

    def fields_of(self, prefix, t):
        found = []
        for f, ft, k, w in self.structs[t]:
            if k: found.append((f'{prefix}{f}[{self.r.randrange(k)}]' if self.chance(0.6) else f'{prefix}{f}[{self.index(k)}]', ft))
            elif ft in self.structs: found += self.fields_of(f'{prefix}{f}.', ft)
            else: found.append((prefix + f, ft))
        return found

    def index(self, length):
        """An index inside [0, length), length a power of two."""
        candidates = [v for v in self.vars() if v.kind == 'var' and v.type in INTS]
        if candidates and self.chance(0.6):
            v = self.pick(candidates)
            if self.chance(0.3): return f'({v.name} + {self.r.randint(-3, 9)}) & {length - 1}'
            return f'{v.name} & {length - 1}'
        return str(self.r.randrange(length))

    # -- expressions -------------------------------------------------------------
    def leaf(self, t):
        if self.chance(0.8):
            near = self.places([t])
            if near and self.chance(self.localness):
                # The function's own places (register pressure), not the globals.
                own = [p for p in near if p[0].lstrip('(*')[0] != 'g']
                if own: near = own
            if near:
                # (A bit-field is promoted to int: its own type says how far a shift may go.)
                place = self.pick(near)[0]
                return f'({t}){place}' if self.is_bitfield(place) else place
        if t not in ('i128', 'u128') and self.chance(0.5):
            other = self.places(FLOATS if t in FLOATS else INTS + ['bool'])
            if other:
                x, xt = self.pick(other)
                return f'({t}){x}' if xt not in ('i128', 'u128') else self.constant(t)
        return self.constant(t)

    def cond(self, depth):
        x = self.r.random()
        if depth <= 0 or x < 0.1: return f'({self.leaf("bool")})'
        if x < 0.62:
            t = self.pick(INTS + INTS + FLOATS + ['i128', 'u128'])
            a = self.expr(t, depth - 1)
            b = self.constant(t) if self.chance(0.4) else self.expr(t, depth - 1)
            return f'({a} {self.pick(["<", ">", "<=", ">=", "==", "!="])} {b})'
        if x < 0.8: return f'({self.cond(depth - 1)} {self.pick(["&&", "||"])} {self.cond(depth - 1)})'
        if x < 0.87: return f'(!{self.cond(depth - 1)})'
        t = self.pick(INTS)
        if x < 0.95: return f'(({self.expr(t, depth - 1)} >> {self.r.randrange(BITS[t])}) & 1)'
        return f'__builtin_expect(({self.expr(t, depth - 1)} & {self.constant(t)}) != 0, {self.r.randint(0, 1)})'

    def expr(self, t, depth):
        r = self.r
        if depth <= 0 or self.chance(0.12): return self.leaf(t)
        if t == 'bool': return self.cond(depth)
        if t in FLOATS: return self.float_expr(t, depth)
        bits = BITS[t]
        x = r.random()
        if x < 0.40:
            op = self.pick(['+', '-', '*', '&', '|', '^', '+', '-'])
            u = t if self.chance(0.7) or bits == 128 else self.pick([q for q in INTS if BITS[q] >= bits])
            a, b = self.expr(u, depth - 1), self.expr(u, depth - 1)
            if self.chance(0.25): b = self.constant(u)
            return f'({t})({a} {op} {b})' if self.chance(0.8) or u != t or bits == 128 else f'(({a}) {op} ({b}))' if bits >= 32 else f'({t})({a} {op} {b})'
        if x < 0.55:
            op = self.pick(['<<', '>>', '>>'])
            count = str(r.randrange(bits)) if self.chance(0.5) else f'({self.expr(self.pick(["i32", "u32", "u8", "i64"]), depth - 1)} & {bits - 1})'
            u = t if self.chance(0.7) else self.pick([q for q in INTS + ['u128'] if BITS[q] >= bits])
            return f'({t})({self.expr(u, depth - 1)} {op} {count})'
        if x < 0.63:
            op = self.pick(['/', '%'])
            a = self.expr(t, depth - 1)
            if self.chance(0.65):
                c = r.choice([2, 3, 4, 5, 7, 8, 9, 10, 11, 12, 13, 16, 24, 25, 60, 100, 125, 127, 641, 1000, 65536, 1000000007])
                if c >= 1 << (bits - 1): c %= 100; c += 2
                if t[0] == 'i' and self.chance(0.25): c = -c
                return f'({t})({a} {op} ({t}){c})'
            return f'({t})({a} {op} ({t})(({self.expr(t, depth - 1)} & 0x3f) + {r.randint(1, 9)}))'
        if x < 0.70: return f'({t})({self.pick(["-", "~"])}{self.expr(t, depth - 1)})'
        if x < 0.79:
            return f'({t})({self.cond(depth - 1)} ? {self.expr(t, depth - 1)} : {self.expr(t, depth - 1)})'
        if x < 0.89:
            u = self.pick(INTS + ['bool', 'i128', 'u128'])
            return f'({t}){self.paren(self.expr(u, depth - 1))}'
        if x < 0.94:
            k = self.pick(['toint', 'tolong', 'toulong', 'touint'])
            return f'({t}){k}({self.expr("f32" if k == "touint" else self.pick(FLOATS), depth - 1)})'
        if bits == 128: return self.leaf(t)
        k = r.randrange(9)
        if k == 0: return f'({t})__builtin_popcountl({self.expr("u64", depth - 1)})'
        if k == 1: return f'({t})__builtin_clz({self.expr("u32", depth - 1)} | 1u)'
        if k == 2: return f'({t})__builtin_ctzl({self.expr("u64", depth - 1)} | 0x8000000000000000ul)'
        if k == 3: return f'({t})__builtin_bswap32({self.expr("u32", depth - 1)})'
        if k == 4: return f'({t})__builtin_bswap64({self.expr("u64", depth - 1)})'
        if k == 5: return f'({t})__builtin_clzl({self.expr("u64", depth - 1)} | 1ul)'
        if k == 6: return f'({t})__builtin_bswap16({self.expr("u16", depth - 1)})'
        if k == 7:
            c = r.randrange(1, 32); e = self.leaf('u32')
            return f'({t})(({e} << {c}) | ({e} >> {32 - c}))'
        return f'({t})(u64)(((u128){self.leaf("u64")} * {self.leaf("u64")}) >> 64)'

    def paren(self, e):
        return f'({e})'

    def float_expr(self, t, depth):
        x = self.r.random()
        suffix = 'f' if t == 'f32' else ''
        if x < 0.6:
            a, b = self.expr(t, depth - 1), self.expr(t, depth - 1)
            return f'({a} {self.pick(["+", "-", "*", "/", "+", "*"])} {b})'
        if x < 0.68: return f'(-({self.expr(t, depth - 1)}))'
        if x < 0.8: return f'({self.cond(depth - 1)} ? {self.expr(t, depth - 1)} : {self.expr(t, depth - 1)})'
        if x < 0.9: return f'({t})({self.expr(self.pick(INTS), depth - 1)})'
        if x < 0.95: return f'({t})({self.expr("f64" if t == "f32" else "f32", depth - 1)})'
        if x < 0.975: return f'__builtin_fabs{suffix}({self.expr(t, depth - 1)})'
        e, g = self.leaf(t), self.leaf(t)
        return f'({e} < {g} ? {e} : {g})'

    # -- statements ------------------------------------------------------------------
    def local(self, scope_level=-1):
        r = self.r
        x = r.random()
        volatile = 'volatile ' if self.chance(0.06) else ''
        if x < 0.55:
            t = self.scalar()
            if volatile and t in ('i128', 'u128'): volatile = ''
            n = self.name('vol' if volatile else 'v')
            self.emit(f'{volatile}{t} {n} = {self.expr(t, 2)};')
            self.scopes[scope_level].append(Var(n, t))
        elif x < 0.75 and self.structs:
            t = self.pick(list(self.structs)); n = self.name('s')
            same = [v for v in self.vars() if v.type == t and v.kind in ('var', 'pointer')]
            if same and self.chance(0.6):
                v = self.pick(same)
                self.emit(f'{t} {n} = {"*" if v.kind == "pointer" else ""}{v.name};')
            else:
                self.emit(f'{t} {n} = {{}};')
                self.scopes[scope_level].append(Var(n, t))
                for p, pt in self.fields_of(n + '.', t):
                    if self.chance(0.7): self.emit(f'{p} = {self.expr(pt, 1)};')
                return
            self.scopes[scope_level].append(Var(n, t))
        elif x < 0.88:
            t = self.pick(INTS + FLOATS + list(self.structs)); k = self.pick([2, 4, 8, 8, 16, 32] + ([1024] if self.chance(0.1) else []))
            n = self.name('a')
            self.emit(f'{t} {n}[{k}] = {{}};' if self.chance(0.7) else f'{t} {n}[{k}]; memset({n}, {r.choice([0, 0, 1, 85, 255]) if t not in FLOATS and t not in self.structs else 0}, sizeof {n});')
            self.scopes[scope_level].append(Var(n, t, 'array', k))
        else:
            self.pointer(scope_level)

    def pointer(self, scope_level=-1):
        targets = []
        for v in self.vars():
            if v.const or v.volatile or (v.kind == 'var' and v.type in ('bool', 'i128', 'u128')): continue
            if v.kind == 'var': targets.append((f'&{v.name}', v.type))
            elif v.kind == 'array': targets.append((f'&{v.name}[{self.index(v.length)}]', v.type))
            elif v.kind == 'pointer': targets.append((v.name, v.type))
        if not targets: return
        x, t = self.pick(targets)
        same = [q for q, qt in targets if qt == t]
        n = self.name('p')
        if len(same) > 1 and self.chance(0.4): x = f'{self.cond(1)} ? {x} : {self.pick(same)}'
        self.emit(f'{t}* {n} = {x};')
        self.scopes[scope_level].append(Var(n, t, 'pointer'))

    def assign(self):
        places = self.places(write=True)
        if not places: return
        p, t = self.pick(places)
        x = self.r.random()
        if x < 0.55 or t == 'bool': self.emit(f'{p} = {self.expr(t, 3)};')
        elif x < 0.85:
            if t in FLOATS: self.emit(f'{p} {self.pick(["+=", "-=", "*="])} {self.expr(t, 2)};')
            else: self.emit(f'{p} {self.pick(["+=", "-=", "*=", "^=", "|=", "&="])} {self.expr(t, 2)};')
        elif t in INTS: self.emit(f'{p}{self.pick(["++", "--"])};' if self.chance(0.7) else f'{p} {self.pick(["<<=", ">>="])} {self.r.randrange(min(BITS[t], 31) if self.is_bitfield(p) else BITS[t])};')
        else: self.emit(f'{p} = {self.expr(t, 2)};')

    def struct_assign(self):
        vs = [v for v in self.vars() if v.type in self.structs and v.kind in ('var', 'pointer') and not (self.nowrite and v not in self.globals)]
        if len(vs) < 2: return self.assign()
        a = self.pick(vs)
        same = [v for v in vs if v.type == a.type and v is not a]
        if not same: return self.assign()
        b = self.pick(same)
        d = lambda v: ('*' if v.kind == 'pointer' else '') + v.name
        x = self.r.random()
        if x < 0.6: self.emit(f'{d(a)} = {d(b)};')
        elif x < 0.75: self.emit(f'{d(a)} = {self.cond(1)} ? {d(a)} : {d(b)};')
        elif x < 0.9: self.emit(f'memmove(&{d(a)}, &{d(b)}, sizeof({a.type}));')
        else:
            t = self.name('t'); self.emit(f'{{ {a.type} {t} = {d(a)}; {d(a)} = {d(b)}; {d(b)} = {t}; }}')

    def argument(self, t):
        if t.endswith('*'):
            u = t[:-1]
            options = [f'&{v.name}' for v in self.vars() if v.kind == 'var' and v.type == u and not v.const and not v.volatile]
            options += [v.name for v in self.vars() if v.kind == 'pointer' and v.type == u]
            options += [f'&{v.name}[{self.r.randrange(v.length)}]' for v in self.vars() if v.kind == 'array' and v.type == u]
            return self.pick(options) if options else None
        if t in self.structs:
            options = [v.name for v in self.vars() if v.kind == 'var' and v.type == t] + [f'*{v.name}' for v in self.vars() if v.kind == 'pointer' and v.type == t]
            return self.pick(options) if options else f'{t}{{}}'
        return self.expr(t, 2)

    def call(self):
        options = [f for f in self.functions if f[3] * self.weight + self.cost < 60000]
        if not options: return self.assign()
        f = self.pick(options[-6:] if self.chance(0.5) else options)
        name, ret, params, cost, linkage = f
        args = [self.argument(t) for t in params]
        if None in args: return self.assign()
        if name.startswith('va'):
            args = [f'"{params}"']
            n = self.r.randint(1, 14); fmt = ''; rest = []
            for _ in range(n):
                c = self.pick('ildl'); fmt += c
                rest.append(self.expr({'i': 'i32', 'l': 'i64', 'd': 'f64'}[c], 1))
            args = [f'"{fmt}"'] + rest
        self.cost += cost * self.weight
        text = f'{name}({", ".join(args)})'
        if linkage == 'pointer' or self.chance(0.06):
            text = f'({name if self.chance(0.5) else "*&" + name})({", ".join(args)})'
        if ret == 'void': return self.emit(text + ';')
        n = self.name('v')
        if self.nowrite:
            t = self.pick([v for v in self.globals if v.kind == 'var' and v.type in INTS]).name
            if ret in INTS: return self.emit(f'{t} = {text};')
            return self.emit(f'(void){text};')
        self.emit(f'{ret} {n} = {text};')
        self.scopes[-1].append(Var(n, ret))
        if ret not in self.structs and self.chance(0.5):
            g = self.places([ret], write=True)
            if g: self.emit(f'{self.pick(g)[0]} = {n};')

    def block(self, count):
        self.scopes.append([])
        self.indent += 1
        for _ in range(count): self.statement()
        self.indent -= 1
        self.scopes.pop()

    def loop(self):
        n = self.pick([1, 2, 3, 4, 5, 7, 8, 13, 16, 20]) if self.weight < 200 else self.pick([1, 2, 3])
        if self.weight * n > 4000: return self.assign()
        k = self.r.randrange(8)
        i = self.name('i')
        old = self.weight
        self.weight *= n
        self.scopes.append([])
        self.inloop += 1; sw, self.inswitch = self.inswitch, 0
        t = self.pick(['i32', 'i32', 'u32', 'u64', 'i64', 'u8', 'i16'])
        bound = str(n)
        limit = [v.name for v in self.vars() if v.kind == 'var' and v.type in INTS and not v.volatile]
        if limit and self.chance(0.5):
            m = 1
            while m * 2 <= n + 1: m *= 2
            b = self.name('n'); self.emit(f'{t} {b} = ({t})({self.pick(limit)} & {m - 1});'); bound = b
        # The counter is read-only in the body.
        self.scopes[-1].append(Var(i, t, const=True))
        if k < 3:
            self.emit(f'for ({t} {i} = 0; {i} < {bound}; {i}++) {{')
        elif k == 3:
            self.emit(f'for ({t} {i} = {bound}; {i} > 0; {i}--) {{')
        elif k == 4:
            step = self.r.randint(2, 5)
            self.emit(f'for ({t} {i} = {self.r.randint(0, 3)}; {i} < {bound}; {i} += {step}) {{')
        elif k == 5:
            self.emit(f'for ({t} {i} = 0; {i} != {bound}; ++{i}) {{')
        elif k == 6:
            self.emit(f'{t} {i} = 0; while ({i} < {bound} && {self.cond(1)}) {{ {i}++;')
        else:
            self.emit(f'{t} {i} = 0; do {{')
        self.block(self.r.randint(1, 4))
        if self.chance(0.25): self.emit('    ' + f'if ({self.cond(2)}) {self.pick(["break", "continue" if k < 6 else "break"])};')
        if k == 7: self.emit(f'}} while (++{i} < {bound});')
        else: self.emit('}')
        self.inloop -= 1; self.inswitch = sw
        self.scopes.pop()
        self.weight = old

    def switch(self):
        t = self.pick(['i32', 'u32', 'u8', 'i64', 'i16', 'u64'])
        dense = self.chance(0.6)
        base = self.r.choice([0, 0, 0, 1, 5, -3 if t[0] == 'i' else 3, 100])
        count = self.r.randint(2, 12)
        values = [base + i for i in range(count)] if dense else sorted(self.r.sample(range(0 if t[0] == 'u' else -100, 120), count))
        if dense and self.chance(0.3): values = [v for v in values if self.chance(0.7)] or values
        span = 1
        while span < count + 2: span *= 2
        subject = f'({t})(({self.expr(t, 2)} & {span - 1}) + ({t}){base})' if dense else self.expr(t, 2) if self.chance(0.3) else f'({t})({self.expr(t, 2)} & 127)'
        self.emit(f'switch ({subject}) {{')
        self.inswitch += 1
        k = 0
        while k < len(values):
            many = self.r.choice([1, 1, 1, 2, 3])
            for v in values[k:k + many]: self.emit(f'case ({t}){v}:' if t in ('u8', 'i16') else f'case {v}:')
            k += many
            self.emit('{')
            self.block(self.r.randint(0, 2))
            self.emit('}')
            if self.chance(0.75): self.emit('break;')
        if self.chance(0.7):
            self.emit('default: {'); self.block(1); self.emit('}')
        self.inswitch -= 1
        self.emit('}')

    def irreducible(self):
        """Labels one can enter from three sides, with a turn counter."""
        if self.weight > 50: return self.assign()
        n = self.name('L'); f = self.name('fuel'); k = self.r.randint(2, 4)
        old = self.weight; self.weight *= 12
        self.emit(f'{{ i32 {f} = {self.r.randint(3, 10)};')
        self.emit(f'switch ({self.expr("u32", 1)} & 3) {{')
        inloop, self.inloop = self.inloop, 0
        for i in range(k):
            self.emit(f'case {i}: {n}_{i}: {{')
            sw, self.inswitch = self.inswitch, 0
            self.block(self.r.randint(1, 3))
            self.inswitch = sw
            self.emit('}')
            self.emit(f'if (--{f} < 0) goto {n}_end;')
            if self.chance(0.75): self.emit(f'if ({self.cond(2)}) goto {n}_{self.r.randrange(k)};')
        self.emit(f'}} {n}_end:; }}')
        self.inloop = inloop
        self.weight = old

    def atomic(self):
        ps = [(p, t) for p, t in self.places(INTS, write=True) if (v := p) and ':' not in p]
        ps = [(p, t) for p, t in ps if not self.is_bitfield(p)]
        if not ps: return self.assign()
        p, t = self.pick(ps)
        order = self.pick(['__ATOMIC_SEQ_CST', '__ATOMIC_ACQ_REL', '__ATOMIC_RELAXED'])
        k = self.r.randrange(5)
        n = self.name('v')
        if self.nowrite and k != 0: return self.assign()
        if k == 0: self.emit(f'__atomic_store_n(&{p}, {self.expr(t, 1)}, {self.pick(["__ATOMIC_SEQ_CST", "__ATOMIC_RELEASE", "__ATOMIC_RELAXED"])});'); return
        if k == 1: self.emit(f'{t} {n} = __atomic_load_n(&{p}, {self.pick(["__ATOMIC_SEQ_CST", "__ATOMIC_ACQUIRE", "__ATOMIC_RELAXED"])});')
        elif k == 2:
            op = self.pick(['fetch_add', 'fetch_sub', 'fetch_and', 'fetch_or', 'fetch_xor', 'add_fetch', 'sub_fetch', 'and_fetch', 'exchange_n'])
            self.emit(f'{t} {n} = __atomic_{op}(&{p}, {self.expr(t, 1)}, {order});')
        elif k == 3:
            e = self.name('e')
            self.emit(f'{t} {e} = {p if self.chance(0.5) else self.expr(t, 1)};')
            self.emit(f'bool {n} = __atomic_compare_exchange_n(&{p}, &{e}, {self.expr(t, 1)}, false, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);')
            self.scopes[-1].append(Var(e, t)); self.scopes[-1].append(Var(n, 'bool')); return
        else: self.emit(f'{t} {n} = __sync_val_compare_and_swap(&{p}, {self.leaf(t)}, {self.leaf(t)});')
        self.scopes[-1].append(Var(n, t))

    def is_bitfield(self, p):
        tail = p.replace('->', '.').split('.')[-1].split('[')[0]
        return any(w and f == tail for fs in self.structs.values() for f, t, k, w in fs)

    def chain(self):
        """Compares of one value with constants, as a chain or as one condition."""
        t = self.pick(['i32', 'u32', 'u8', 'i64', 'u16'])
        n = self.name('v')
        self.emit(f'{t} {n} = ({t})({self.expr(t, 2)} & {self.pick([7, 15, 31, 63, 127])});')
        self.scopes[-1].append(Var(n, t, const=True))
        values = self.r.sample(range(0, 40), self.r.randint(3, 9)) if self.chance(0.5) else [self.r.randint(0, 9) + k for k in range(self.r.randint(3, 9))]
        if self.chance(0.5):
            text = ' || '.join(f'{n} == {v}' if self.chance(0.9) else f'({n} >= {v} && {n} < {v + 5})' for v in values)
            self.emit(f'if ({text}) {{'); self.block(1); self.emit('} else {'); self.block(1); self.emit('}')
            return
        g = self.places(write=True)
        if not g: return
        p, pt = self.pick(g)
        first = True
        for v in values:
            self.emit(f'{"" if first else "else "}if ({n} {self.pick(["==", "==", "==", "<", ">"])} {v}) {p} = {self.expr(pt, 1)};'); first = False
        if self.chance(0.5): self.emit(f'else {p} = {self.expr(pt, 1)};')

    def sweep(self):
        """A loop over an array: by a pointer, a scaled index or two of them."""
        arrays = [v for v in self.vars() if v.kind == 'array' and v.type not in self.structs and not v.const and v.length <= 64]
        if self.nowrite: arrays = [v for v in arrays if v in self.globals]
        if not arrays: return self.assign()
        a = self.pick(arrays); same = [v for v in arrays if v.type == a.type]; b = self.pick(same)
        n = min(a.length, b.length)
        if self.weight * n > 4000: return self.assign()
        self.cost += self.weight * n
        t = a.type; s = self.name('v'); i = self.name('i'); k = self.r.randrange(7); c = self.r.choice([1, 2, 3, 5, 7, 12, -1])
        self.emit(f'{t} {s} = {self.leaf(t)};')
        op = self.pick(['+', '-', '*']) if t in FLOATS else self.pick(['+', '-', '*', '^', '|'])
        it = self.pick(['i32', 'u32', 'u64', 'i64'])
        m = f'({it}){n - 1}'
        if k == 0: self.emit(f'for ({t}* {i} = {a.name}; {i} != {a.name} + {n}; ++{i}) {s} = ({t})({s} {op} *{i});')
        elif k == 1: self.emit(f'for ({it} {i} = 0; {i} < {n}; {i}++) {a.name}[{i}] = ({t})({b.name}[({i} * ({it}){c}) & {m}] {op} {s});')
        elif k == 2: self.emit(f'for ({it} {i} = 0; {i} < {n}; {i} += 2) {{ {t} x = {a.name}[{i}]; {a.name}[{i}] = {b.name}[{i} + 1]; {b.name}[{i} + 1] = x; {s} = ({t})({s} {op} x); }}')
        elif k == 3: self.emit(f'for ({it} {i} = {n - 1}; {i} > 0; {i}--) {a.name}[{i}] = ({t})({a.name}[{i} - 1] {op} {b.name}[{i}]);')
        elif k == 4: self.emit(f'{{ const {t}* {i} = {b.name}; {t}* o = {a.name}; i32 n = {n}; while (n--) {{ {s} = ({t})({s} {op} *{i}); *o++ = *{i}++; }} }}')
        elif k == 5: self.emit(f'for (i32 {i} = 0; {i} < {n}; {i}++) for (i32 j = 0; j < {self.r.randint(1, 5)}; j++) {s} = ({t})({s} {op} {a.name}[({i} * {self.r.randint(2, 9)} + j) & {n - 1}]);')
        else: self.emit(f'for ({it} {i} = 0; {i} < {n}; {i}++) {{ if ({a.name}[{i}] == {b.name}[({i} + 1) & {m}]) {{ {s} = ({t}){i}; {self.pick(["break;", "continue;", ""])} }} {b.name}[{i}] = {s}; }}')
        self.scopes[-1].append(Var(s, t))

    def bytes(self):
        """Parts of objects moved as bytes."""
        vs = [v for v in self.vars() if v.kind == 'array' and v.type in INTS and not v.const and not v.volatile]
        if self.nowrite: vs = [v for v in vs if v in self.globals]
        if not vs: return self.assign()
        a, b = self.pick(vs), self.pick(vs)
        size = min(a.length * BITS[a.type], b.length * BITS[b.type]) // 8
        n = self.r.randint(1, size) if self.chance(0.6) else size
        x, y = self.r.randint(0, size - n), self.r.randint(0, size - n)
        k = self.r.randrange(4)
        if k == 0: self.emit(f'memmove((u8*){a.name} + {x}, (u8*){b.name} + {y}, {n});')
        elif k == 1: self.emit(f'memset((u8*){a.name} + {x}, {self.leaf("u8")}, {n});')
        elif k == 2 and a is not b: self.emit(f'memcpy((u8*){a.name} + {x}, (u8*){b.name} + {y}, {n});')
        else:
            t = self.pick(INTS); w = BITS[t] // 8
            if size < w: return self.assign()
            o = self.r.randint(0, size - w); n = self.name('v')
            self.emit(f'{t} {n}; memcpy(&{n}, (u8*){a.name} + {o}, {w});'); self.scopes[-1].append(Var(n, t))
            if self.chance(0.6): self.emit(f'{n} ^= {self.leaf(t)}; memcpy((u8*){b.name} + {o}, &{n}, {w});')

    def overflow(self):
        ps = [(p, t) for p, t in self.places(['i32', 'u32', 'i64', 'u64', 'u8', 'i16'], write=True) if not self.is_bitfield(p) and 'vol' not in p]
        if not ps: return self.assign()
        p, t = self.pick(ps)
        n = self.name('v')
        self.emit(f'bool {n} = __builtin_{self.pick(["add", "sub", "mul"])}_overflow({self.expr(t, 1)}, {self.expr(t, 1)}, &{p});')
        self.scopes[-1].append(Var(n, 'bool'))

    def escape(self):
        """An address given away in one branch only."""
        vs = [v for v in self.vars() if v.kind == 'var' and v.type in INTS and not v.const and v.name[0] == 'v' and not v.volatile]
        if not vs or self.nowrite: return self.assign()
        v = self.pick(vs)
        self.emit(f'if ({self.cond(2)}) {{')
        if self.chance(0.5): self.emit(f'    poke_{v.type}(&{v.name}, {self.expr(v.type, 1)});')
        else:
            self.emit(f'    kept_{v.type} = &{v.name}; poke_{v.type}(kept_{v.type}, {self.leaf(v.type)}); touch();')
        self.emit('}')

    def clobber(self):
        vs = [v for v in self.vars() if v.kind == 'var' and v.type in INTS and not v.const and not v.volatile]
        x = self.r.random()
        if x < 0.35 or not vs: self.emit('asm volatile("" : : : "memory");')
        elif x < 0.5: self.emit('__atomic_signal_fence(__ATOMIC_SEQ_CST);')
        elif x < 0.6: self.emit('__atomic_thread_fence(__ATOMIC_SEQ_CST);')
        elif x < 0.8: self.emit(f'asm volatile("" : : "r"({self.pick(vs).name}) : "memory");')
        elif not self.nowrite:
            v = self.pick(vs)
            self.emit(f'asm volatile("" : "+r"({v.name}));')
        else: self.emit('touch();')

    def weave(self):
        """Few variables handed round through loops in loops: the phis of
        one header read what comes out of another."""
        if self.weight > 60: return self.assign()
        r = self.r
        self.cost += self.weight * 200
        types = [self.pick(['i64', 'u64', 'i32', 'i32', 'u32', 'i16', 'u8'])] * 5 if self.chance(0.6) else [self.pick(INTS) for _ in range(5)]
        types = [t if t in BITS and BITS[t] <= 64 else 'i64' for t in types]
        ws = [self.name('w') for _ in types]
        of = dict(zip(ws, types))
        out = self.name('L'); fuel = self.name('fuel')
        tables = [v for v in self.vars() if v.kind == 'array' and v.type in INTS and not v.volatile and v.length & (v.length - 1) == 0]
        writable = [v for v in tables if not v.const and (not self.nowrite or v in self.globals)]
        called = self.chance(0.4)
        # (Declared apart: a goto may not pass an initialization.)
        self.emit(f'{{ i32 {fuel} = {r.randint(5, 150)}; ' + ' '.join(f'{t} {w} = {self.leaf(t)};' for w, t in of.items()))
        if called: self.emit(f'turns = {r.randint(5, 150)};')
        burn = f'if (burn()) goto {out};' if called else f'if (--{fuel} < 0) goto {out};'
        def cond():
            a, b = r.choice(ws), r.choice(ws)
            k = r.randrange(6)
            if k == 0: return a
            if k == 1: return f'!{a}'
            if k == 2: return f'({a} & {r.choice([1, 2, 3, 4, 8, 16])})'
            if k == 3: return f'{a} {r.choice(["<", ">", "==", "!=", "<=", ">="])} {r.choice([0, 1, 2, 3, 7, 10, 100])}'
            return f'({of[a]}){a} {r.choice(["<", ">", "==", "!=", "<=", ">="])} ({of[a]}){b}'
        def step():
            a, b, c = r.choice(ws), r.choice(ws), r.choice(ws)
            k = r.randrange(14)
            t = of[a]
            if k < 3: return f'{a} = {b};'
            if k == 3: return f'{a}--;'
            if k == 4: return f'{a}++;'
            if k == 5: return f'{a} = {b} {r.choice(["+", "-"])} {r.choice([1, 1, 2, 3, 8])};'
            if k == 6: return f'{a} = {b} {r.choice(["+", "-", "^", "&", "|", "*"])} {c};'
            if k == 7: return f'{a} = {b} >> {r.randint(1, 7)};'
            if k == 8: return f'{a} = {cond()} ? {b} : {c};'
            if k == 9: return f'{a} = {b} / {r.choice([2, 3, 5, 16])};'
            if k == 10: return f'{{ {t} x = {a}; {a} = {b}; {b} = x; }}'
            if k == 11: return f'{a} = {b} & {r.choice([1, 3, 7, 15, 31])};'
            if k == 12 and tables:
                v = r.choice(tables); return f'{a} = {v.name}[{b} & {v.length - 1}];'
            if k == 13 and writable:
                v = r.choice(writable); return f'{v.name}[{b} & {v.length - 1}] = {c};'
            return f'{a} += {b};'
        def body(depth, loop):
            for _ in range(r.randint(1, 4)):
                k = r.random()
                if k < 0.55 or depth > 4: self.emit(step())
                elif k < 0.70:
                    self.emit(f'if ({cond()}) {{'); self.indent += 1; body(depth + 1, loop); self.indent -= 1
                    if r.random() < 0.4: self.emit('} else {'); self.indent += 1; body(depth + 1, loop); self.indent -= 1
                    self.emit('}')
                elif k < 0.80 and loop: self.emit(f'if ({cond()}) {r.choice(["break", "break", "continue"])};')
                else:
                    shape = r.randrange(5)
                    self.emit(f'while ({cond()}) {{' if shape < 2 else 'for (;;) {' if shape == 2 else 'do {' if shape == 3 else f'while ({cond()} && {cond()}) {{')
                    self.indent += 1
                    self.emit(burn)
                    if shape == 2 and r.random() < 0.8: self.emit(step()); self.emit(f'if ({cond()}) break;')
                    body(depth + 1, True)
                    self.indent -= 1
                    self.emit(f'}} while ({cond()});' if shape == 3 else '}')
        self.indent += 1
        body(0, False); body(0, False)
        self.indent -= 1
        self.emit(f'{out}:;')
        g = [(p, t) for p, t in self.places(INTS, write=True)]
        if g:
            p, t = self.pick(g)
            self.emit(f'{p} = ({t})({" ^ ".join(f"(u64){w} * {2 * i + 3}" for i, w in enumerate(ws))});')
        self.emit('}')

    def setjmp(self):
        if self.nowrite or self.weight > 100: return self.assign()
        self.uses_setjmp = True
        n = self.name('vol'); j = self.name('jb')
        self.emit(f'volatile i32 {n} = {self.expr("i32", 1)}; jmp_buf {j};')
        self.emit(f'if (setjmp({j}) == 0) {{')
        self.nowrite += 1; loop, self.inloop = self.inloop, 0; sw, self.inswitch = self.inswitch, 0
        self.scopes.append([Var(n, 'i32')])
        self.indent += 1
        for _ in range(self.r.randint(1, 3)):
            (self.call if self.chance(0.5) else self.assign)()
        self.emit(f'{n} = {self.expr("i32", 1)};')
        self.emit(f'if ({self.cond(1)}) jump(&{j}, {self.r.randint(1, 3)});')
        self.indent -= 1
        self.scopes.pop()
        self.nowrite -= 1; self.inloop = loop; self.inswitch = sw
        self.scopes[-1].append(Var(n, 'i32'))
        self.emit('} else {')
        self.block(2)
        self.emit('}')

    def statement(self):
        x = self.r.random()
        deep = len(self.scopes) > 5 or self.budget <= 0
        self.budget -= 1
        self.cost += self.weight
        if x < 0.30 or deep and x > 0.6: self.assign()
        elif x < 0.38 and not self.nowrite: self.local()
        elif x < 0.45: self.struct_assign()
        elif x < 0.58: self.call()
        elif x < 0.68:
            self.emit(f'if ({self.cond(3)}) {{'); self.block(self.r.randint(1, 3))
            if self.chance(0.5): self.emit('} else {'); self.block(self.r.randint(1, 3))
            self.emit('}')
        elif x < 0.74: self.loop()
        elif x < 0.76: self.sweep()
        elif x < 0.775: self.weave()
        elif x < 0.785: self.bytes()
        elif x < 0.80: self.chain()
        elif x < 0.84: self.switch()
        elif x < 0.87: self.irreducible()
        elif x < 0.90: self.atomic()
        elif x < 0.92: self.overflow()
        elif x < 0.94: self.escape()
        elif x < 0.96: self.clobber()
        elif x < 0.965 and self.jumps: self.setjmp()
        elif self.inloop and not self.inswitch and x < 0.98: self.emit(f'if ({self.cond(1)}) {self.pick(["break", "break"])};')
        elif x < 0.99 and self.ret != 'void' and self.chance(0.3): self.emit(f'if ({self.cond(2)}) return {self.result()};')
        else: self.assign()

    def result(self):
        if self.ret in self.structs: return self.argument(self.ret)
        return self.expr(self.ret, 2)

    # -- functions ----------------------------------------------------------------------
    def function(self, index):
        r = self.r
        kind = r.random()
        linkage = 'extern' if kind < 0.45 else 'static NOINLINE' if kind < 0.6 else 'static' if kind < 0.8 else 'static ALWAYS'
        small = linkage in ('static ALWAYS',) or self.chance(0.4)
        ret = self.pick([self.scalar(), self.scalar(), self.pick(list(self.structs)), 'void'])
        many = self.pick([0, 1, 2, 2, 3, 4, 5, 6, 7, 9, 12])
        params = []
        for _ in range(many):
            x = r.random()
            params.append(self.scalar() if x < 0.62 else self.pick(list(self.structs)) if x < 0.85 else self.pick(INTS + ['f64'] + list(self.structs)) + '*')
        name = self.name('f')
        self.ret, self.cost, self.weight, self.budget = ret, 1, 1, r.randint(2, 5) if small else int(r.randint(6, 22) * self.size)
        self.jumps = linkage != 'static ALWAYS' and self.chance(0.15)
        names = [self.name('q') for _ in params]
        head = f'{ret} {name}({", ".join(f"{t} {n}" for t, n in zip(params, names)) or "void"})'
        part = 0
        if linkage == 'extern':
            part = 1 + index % 2
            self.out.append(f'{head};')
            self.out.append(f'#if PART != {3 - part}')
            self.out.append(head + ' {')
        else: self.out.append(f'{linkage} {head} {{')
        self.scopes = [[Var(n, t[:-1], 'pointer') if t.endswith('*') else Var(n, t) for t, n in zip(params, names)]]
        for _ in range(r.randint(0, 2) if small else r.randint(1, 6)): self.local(0)
        top = max(1, self.budget // (1 if small else 2))
        for _ in range(top): self.statement()
        if ret != 'void': self.emit(f'return {self.result()};')
        self.scopes = []
        self.out.append('}')
        if part: self.out.append('#endif')
        self.functions.append((name, ret, params, self.cost + 1, linkage))

    def recursion(self):
        """A bounded recursive function with a frame the calls must keep."""
        n = self.name('f'); t = self.pick(INTS[4:]); k = self.pick([2, 3, 5])
        s = self.pick(list(self.structs))
        self.out.append(f'static {t} {n}_r({t} x, i32 d, {s} v, f64 y) {{ {s} w = v; {t} a[4] = {{x, ({t})d, 3, ({t})(x * {k})}}; if (d <= 0) return ({t})(x ^ hash_{s}(w)); '
                        f'{t} u = {n}_r(({t})(x * 3 + a[d & 3]), d - 1, w, y * 0.5); {t} z = d & 1 ? {n}_r(({t})(u + x), d - 2, v, y + 1.0) : a[x & 3]; '
                        f'return ({t})(u * {k} + z - x + a[(d + 1) & 3] + ({t})tolong(y)); }}')
        self.out.append(f'{t} {n}({t} x, {s} v);')
        self.out.append(f'#if PART != 2\n{t} {n}({t} x, {s} v) {{ return {n}_r(x, 6, v, 100.0); }}\n#endif')
        self.functions.append((n, t, [t, s], 60, 'extern'))

    def variadic(self):
        n = self.name('va')
        self.out.append(f'u64 {n}(const char* what, ...);\n#if PART != 1\n#include <stdarg.h>\nu64 {n}(const char* what, ...) {{ va_list list; va_start(list, what); u64 h = 5; '
                        'for (; *what; what++) { if (*what == \'i\') h = mix(h, (u64)va_arg(list, int)); else if (*what == \'l\') h = mix(h, (u64)va_arg(list, long)); '
                        'else h = mix(h, fbits(va_arg(list, double))); } va_end(list); return h; }\n#endif')
        self.functions.append((n, 'u64', [], 30, 'extern'))

    def program(self):
        r = self.r
        self.out = [PRELUDE, '#include <setjmp.h>']
        self.make_structs()
        gs = []
        for _ in range(r.randint(6, 12)):
            t = self.scalar(); vol = self.chance(0.15) and t not in ('i128', 'u128')
            n = self.name('gvol' if vol else 'g')
            gs.append((('volatile ' if vol else '') + t, n, '', self.constant(t)))
            self.globals.append(Var(n, t))
        for _ in range(r.randint(2, 4)):
            t = self.pick(INTS + FLOATS); k = self.pick([4, 8, 16, 64]); n = self.name('ga')
            gs.append((t, n, f'[{k}]', '{' + ', '.join(self.constant(t) for _ in range(min(k, 8))) + '}'))
            self.globals.append(Var(n, t, 'array', k))
        for t in self.structs:
            n = self.name('gs'); gs.append((t, n, '', None)); self.globals.append(Var(n, t))
        for t in INTS: gs.append((f'{t}*', f'kept_{t}', '', '0'))
        for t, n, dims, init in gs:
            self.out.append(f'extern {t} {n}{dims};')
        self.out.append('#if PART != 2')
        for t, n, dims, init in gs: self.out.append(f'{t} {n}{dims}' + (f' = {init}' if init else '') + ';')
        self.out.append('int touched; i32 turns;')
        self.out.append('#endif')
        self.out.append('extern int touched; extern i32 turns; bool burn(); void touch(); void jump(jmp_buf* where, int value);')
        for t in INTS: self.out.append(f'void poke_{t}({t}* p, {t} v);')
        self.out.append('#if PART != 1\nNOINLINE void touch() { touched++; }\nNOINLINE bool burn() { return --turns < 0; }\nNOINLINE void jump(jmp_buf* where, int value) { touched += value; longjmp(*where, value); }')
        for t in INTS: self.out.append(f'NOINLINE void poke_{t}({t}* p, {t} v) {{ *p = ({t})(*p + v); }}')
        self.out.append('#endif')
        self.variadic()
        self.recursion()
        for i in range(int(r.randint(4, 9) * self.size)): self.function(i)
        # main: every extern function, a few times, a checksum after each.
        self.out.append('#if PART != 2\nstatic u64 all;\nstatic void show(const char* name, u64 h) { all = mix(all, h); printf("%s %lx\\n", name, h); }')
        self.out.append('static u64 state() { u64 h = 1;')
        for v in self.globals:
            if v.kind == 'array': self.out.append(f'    for (int i = 0; i < {v.length}; i++) h = mix(h, {self.hash_of(v.type, v.name + "[i]")});')
            else: self.out.append(f'    h = mix(h, {self.hash_of(v.type, v.name)});')
        self.out.append('    return h; }')
        self.out.append('int main() {')
        self.scopes = [[]]
        for t in INTS + ['f64']:
            n = self.name('w'); self.emit(f'{t} {n}[4] = {{{", ".join(self.constant(t) for _ in range(4))}}};'); self.scopes[0].append(Var(n, t, 'array', 4))
        for t in self.structs:
            n = self.name('w'); self.emit(f'{t} {n} = {{}};'); self.scopes[0].append(Var(n, t))
            for p, pt in self.fields_of(n + '.', t): self.emit(f'{p} = {self.constant(pt)};')
        for name, ret, params, cost, linkage in self.functions:
            if name.startswith('va'):
                self.emit(f'show("{name}", {name}("ildildlliidd", 1, 2l, 3.0, -4, -5l, 6.5, 7l, 8l, 9, 10, 11.0, -0.0));'); continue
            for turn in range(4 if cost < 3000 else 2):
                args = [self.argument(t) or '0' for t in params]
                if ret == 'void': self.emit(f'{name}({", ".join(args)}); show("{name}", state());')
                else: self.emit(f'{{ {ret} x = {name}({", ".join(args)}); show("{name}", {self.hash_of(ret, "x")}); show("state", state()); }}')
        for v in self.scopes[0]:
            if v.kind == 'array': self.emit(f'for (int i = 0; i < 4; i++) show("{v.name}", {self.hash_of(v.type, v.name + "[i]")});')
            else: self.emit(f'show("{v.name}", {self.hash_of(v.type, v.name)});')
        self.emit('printf("all %lx %d\\n", all, touched); return 0;')
        self.out.append('}\n#endif')
        return '\n'.join(self.out) + '\n'


if __name__ == '__main__':
    print(Gen(int(sys.argv[1]), float(sys.argv[2]) if len(sys.argv) > 2 else 1.0).program(), end='')
