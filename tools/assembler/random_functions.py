#!/usr/bin/env python3
"""A program of random functions with @asm, each beside the same function
in Mlx alone (spec/00-language/asm.xml).

    tools/assembler/random_functions.py SEED > program.mlx

Every function holds more values than there are registers, in branches,
loops and calls of one another, and texts among them: operands of every
class in places of the compiler's choice and by name, results of one word,
of narrow types and of structs with flags between them, floats, addresses
of locals, pushes, loops, calls, texts that take r14 and r15. Each text
leaves garbage in its scratch registers and in what it clobbers. The
program calls both forms with the same numbers and exits 13 when all agree,
else with 100 and the number of the function: what the compiler kept in a
register that a text changed, or put a result where it does not belong, is
a wrong number (or a crash). tests/run_inline_assembly.sh --random COUNT
compiles and runs programs of it at every optimization level.
"""
import random
import sys

GENERAL = ['rax', 'rcx', 'rdx', 'rsi', 'rdi', 'r8', 'r9', 'r10', 'r11', 'rbx', 'r12', 'r13']
LOST_BY_A_CALL = ['rax', 'rcx', 'rdx', 'rsi', 'rdi', 'r8', 'r9', 'r10', 'r11']
VECTORS = ['xmm%d' % n for n in range(16)]
NUMBERS = [0, 1, 2, 5, 127, 128, 255, 65535, 2**31 - 1, 2**31, 2**32 - 1, 2**32, 2**63, 2**64 - 1]
FUNCTIONS = 8

HEAD = '''const Pair = struct { x: u64, y: u64 }
const Mixed = struct { small: u8, wide: u64, yes: bool, half: u32, real: f64 }
fn bitsOf(x: f64) -> u64 { return @bitCast(u64, x) }
fn realOf(x: u64) -> f64 { return @floatFromInt(f64, x & 1048575) }
noinline fn nothing() -> void { }
export fn added(a: u64, b: u64) -> u64 { return a *% 3 +% b }
fn loopOf(n: u64, first: u64) -> u64 {
    var left = n
    var value = first
    while left != 0 {
        value = value *% 4 +% 3
        left -= 1
    }
    return value
}
// a * b, both words, by its halves.
fn wide(a: u64, b: u64) -> Pair {
    const al = a & 4294967295
    const ah = a >> 32
    const bl = b & 4294967295
    const bh = b >> 32
    const ll = al *% bl
    const lh = al *% bh
    const hl = ah *% bl
    const middle = (ll >> 32) +% (lh & 4294967295) +% (hl & 4294967295)
    return Pair.{ .x = a *% b, .y = ah *% bh +% (lh >> 32) +% (hl >> 32) +% (middle >> 32) }
}
fn signed8(x: u64) -> u64 { return ((x & 255) ^ 128) -% 128 }
fn signed16(x: u64) -> u64 { return ((x & 65535) ^ 32768) -% 32768 }
fn mixed(a: u64, b: u64, f: u64) -> Mixed {
    return Mixed.{ .small = @intCast(u8, b & 255), .wide = a, .yes = a +% b < a, .half = @intCast(u32, (b +% 1) & 4294967295), .real = realOf(f) + realOf(f) }
}
fn mixedOf(m: Mixed) -> u64 {
    return @intCast(u64, m.small) ^ m.wide *% 5 ^ (if m.yes { 1 << 40 } else { 0 }) ^ @intCast(u64, m.half) *% 7 ^ bitsOf(m.real)
}'''


class Text:
    """One @asm in the making: its items and lines, and the registers left."""

    def __init__(self, choose):
        self.choose = choose
        self.free = GENERAL[:]
        self.used = 0
        self.items = []
        self.lines = []

    def operand(self, name, kind, value=None, place=None):
        if place is None and self.choose.random() < .5:
            place = self.choose.choice(self.free)
        if place in self.free:
            self.free.remove(place)
        self.used += 1
        self.items.append('.%s = %s(%s%s)' % (name, kind, place or 'reg', '' if value is None else ', ' + value))

    def vector(self, name, kind, value, names):
        place = self.choose.choice(['vec'] + names)
        self.items.append('.%s = %s(%s%s)' % (name, kind, place, '' if value is None else ', ' + value))

    def garbage(self, first):
        """Scratch registers and clobbers, each left with a number of its own."""
        lines = []
        for number in range(self.choose.choice([0, 0, 1, 2, 3, 12])):
            if self.used >= 12 or not self.free:
                break
            if self.choose.random() < .3:
                self.operand('t%d' % number, 'scratch')
                lines.append('mov {t%d}, -%d' % (number, number + 1))
            else:
                register = self.choose.choice(self.free)
                self.free.remove(register)
                self.used += 1
                self.items.append('clobber(%s)' % register)
                lines.append('mov %s, -%d' % (register, number + 77))
        if self.choose.random() < .15:
            self.items.append('clobber(r14, r15)')
            lines += ['mov r14, -5', 'mov r15, 9']
        self.lines = lines + self.lines if first or self.choose.random() < .5 else self.lines + lines
        if self.choose.random() < .3:
            named = [x for x in VECTORS if not any(x + ',' in item or x + ')' in item for item in self.items)]
            lost = self.choose.sample(named, self.choose.choice([1, 2, 5]))
            self.items.append('clobber(%s)' % ', '.join(lost))
            self.lines = ['pcmpeqd %s, %s' % (x, x) for x in lost] + self.lines

    def written(self, type_name):
        return 'unsafe { @asm(%s, "%s"%s) }' % (type_name, '\\n'.join(self.lines or ['nop']), ''.join(', ' + item for item in self.items))


class Function:
    """One function in its two forms, line by line."""

    def __init__(self, choose, number, counts):
        self.choose = choose
        self.number = number
        self.counts = counts
        self.values = ['p%d' % n for n in range(counts[number])]
        self.made = 0
        self.depth = 0
        self.assembly = []
        self.plain = []

    def line(self, text, plain=None):
        indent = '    ' * (self.depth + 1)
        self.assembly.append(indent + text)
        self.plain.append(indent + (text if plain is None else plain))

    def name(self, letter):
        self.made += 1
        return '%s%d' % (letter, self.made)

    def value(self):
        if self.choose.random() < .78:
            return self.choose.choice(self.values)
        return '@intCast(u64, %d)' % self.choose.choice(NUMBERS + [self.choose.getrandbits(64)])

    def expression(self, depth=0):
        kind = self.choose.random()
        if depth > 2 or kind < .3:
            return self.value()
        if kind > .93:
            return '(%s >> %d)' % (self.expression(depth + 1), self.choose.randrange(64))
        operator = self.choose.choice(['+%', '-%', '*%', '^', '|', '&'])
        return '(%s %s %s)' % (self.expression(depth + 1), operator, self.expression(depth + 1))

    def assign(self, text, plain=None):
        """`text` into a variable, or into a new one."""
        variables = [name for name in self.values if name[0] == 'v']
        if variables and self.choose.random() < .5:
            target, name = self.choose.choice(variables) + ' = ', None
        else:
            name = self.name('v')
            target = 'var %s: u64 = ' % name
        self.line(target + text, None if plain is None else target + plain)
        if name:
            self.values.append(name)

    def assemble(self):
        text = Text(self.choose)
        a, b, f = self.expression(1), self.expression(1), self.expression(1)
        kind = self.choose.choice(['lea', 'inout', 'spent', 'pair', 'mixed', 'load', 'store', 'real', 'void', 'narrow', 'loop', 'mul', 'push', 'call'])
        if kind == 'lea':
            scale, more = self.choose.choice([1, 2, 4, 8]), self.choose.choice([0, 8, -8, 1000])
            text.operand('a', 'in', a), text.operand('b', 'in', b), text.operand('r', 'out')
            text.lines = ['lea {r}, [{a} + {b}*%d %s %d]' % (scale, '-' if more < 0 else '+', abs(more))]
            plain = '(%s) +%% (%s) *%% %d +%% %d' % (a, b, scale, more % 2**64)
        elif kind == 'inout':
            instruction, operator = self.choose.choice([('add', '+%'), ('xor', '^'), ('sub', '-%'), ('imul', '*%')])
            text.operand('r', 'inout', a), text.operand('b', 'in', b)
            text.lines = ['%s {r}, {b}' % instruction]
            plain = '(%s) %s (%s)' % (a, operator, b)
        elif kind == 'spent':
            text.operand('s', 'spent', a), text.operand('b', 'in', b), text.operand('r', 'out')
            text.lines = ['mov {r}, {s}', 'mov {s}, -1', 'xor {r}, {b}']
            plain = '(%s) ^ (%s)' % (a, b)
        elif kind == 'loop':
            text.operand('n', 'spent', '((%s) & 7)' % a), text.operand('r', 'inout', b)
            text.lines = ['jmp test', 'again:', 'lea {r}, [{r}*4 + 3]', 'dec {n}', 'test:', 'cmp {n}, 0', 'jnz again']
            plain = 'loopOf((%s) & 7, %s)' % (a, b)
        elif kind == 'load':
            text.operand('p', 'in', self.choose.choice(['&room', '&room[0]'])), text.operand('i', 'in', '((%s) & 7)' % a), text.operand('r', 'out')
            text.lines = ['mov {r}, [{p} + {i}*8]']
            plain = 'room[@intCast(usize, (%s) & 7)]' % a
        elif kind == 'push':
            text.operand('a', 'in', a), text.operand('b', 'in', b), text.operand('r', 'out')
            text.lines = ['push {a}', 'push {b}', 'sub rsp, 128', 'mov [rsp], {a}', 'add rsp, 128', 'pop {r}', 'xor {r}, [rsp]', 'add rsp, 8']
            plain = '(%s) ^ (%s)' % (a, b)
        elif kind == 'call':
            text.items = ['.f = symbol(added)', '.a = spent(rdi, %s)' % a, '.b = spent(rsi, %s)' % b, '.r = out(rax)', 'clobber(sysv)']
            text.lines = ['call {f}']
            self.choose.shuffle(text.items)
            self.assign(text.written('u64'), 'added(%s, %s)' % (a, b))
            return
        if kind in ('lea', 'inout', 'spent', 'loop', 'load', 'push'):
            text.garbage(False)
            self.choose.shuffle(text.items)
            self.assign(text.written('u64'), plain)
        elif kind == 'mul':
            text.operand('x', 'inout', a, 'rax'), text.operand('y', 'out', None, 'rdx'), text.operand('b', 'in', b)
            text.lines = ['mul {b}']
            text.garbage(False)
            name = self.name('q')
            self.line('const %s = %s' % (name, text.written('Pair')), 'const %s = wide(%s, %s)' % (name, a, b))
            self.assign('%s.x ^ %s.y' % (name, name))
        elif kind == 'pair':
            text.operand('y', 'out'), text.operand('a', 'in', a), text.operand('x', 'out'), text.operand('b', 'in', b)
            text.lines = ['mov {y}, {b}', 'mov {x}, {a}', 'add {y}, {x}']
            text.garbage(False)
            self.choose.shuffle(text.items)
            name = self.name('q')
            self.line('const %s = %s' % (name, text.written('Pair')), 'const %s = Pair.{ .x = %s, .y = (%s) +%% (%s) }' % (name, a, a, b))
            self.assign('%s.x *%% 3 +%% %s.y' % (name, name))
        elif kind == 'mixed':
            text.operand('a', 'spent', a), text.operand('b', 'in', b), text.operand('small', 'out'), text.operand('wide', 'out'), text.operand('half', 'out')
            text.vector('f', 'in', 'realOf(%s)' % f, ['xmm3', 'xmm15']), text.vector('real', 'out', None, ['xmm0', 'xmm7'])
            text.items.append('.yes = flag(%s)' % self.choose.choice(['b', 'c']))
            text.lines = ['mov {small}, {b:8}', 'mov {wide}, {a}', 'mov {half}, {b:32}', 'movapd {real}, {f}', 'addsd {real}, {f}', 'lea {half}, [{half} + 1]', 'add {a}, {b}']
            text.garbage(True)
            self.choose.shuffle(text.items)
            name = self.name('q')
            self.line('const %s = %s' % (name, text.written('Mixed')), 'const %s = mixed(%s, %s, %s)' % (name, a, b, f))
            self.assign('mixedOf(%s)' % name)
        elif kind == 'store':
            text.operand('p', 'in', '&room'), text.operand('i', 'in', '((%s) & 7)' % a), text.operand('v', 'in', b)
            text.lines = ['mov [{p} + {i}*8], {v}']
            text.garbage(False)
            self.line(text.written('void'), 'room[@intCast(usize, (%s) & 7)] = %s' % (a, b))
        elif kind == 'real':
            text.vector('r', 'inout', 'realOf(%s)' % a, ['xmm0', 'xmm9']), text.vector('b', 'in', 'realOf(%s)' % b, ['xmm1', 'xmm12'])
            text.lines = ['addsd {r}, {b}']
            text.garbage(False)
            self.assign('bitsOf(%s)' % text.written('f64'), 'bitsOf(realOf(%s) + realOf(%s))' % (a, b))
        elif kind == 'narrow':
            bits, type_name = self.choose.choice([(8, 'u8'), (16, 'u16'), (32, 'u32'), (8, 'i8'), (16, 'i16')])
            text.operand('a', 'in', a), text.operand('r', 'out')
            text.lines = ['mov {r}, {a:%d}' % bits, 'not {r}']
            text.garbage(False)
            inverse = '((%s) ^ 18446744073709551615)' % a
            if type_name[0] == 'u':
                self.assign('@intCast(u64, %s)' % text.written(type_name), '%s & %d' % (inverse, 2**bits - 1))
            else:
                self.assign('@bitCast(u64, @intCast(i64, %s))' % text.written(type_name), 'signed%d(%s)' % (bits, inverse))
        else:
            text.garbage(False)
            self.line(text.written('void'), 'nothing()')

    def block(self, count):
        seen = len(self.values)
        self.depth += 1
        for _ in range(count):
            self.statement()
        self.depth -= 1
        del self.values[seen:]

    def statement(self):
        kind = self.choose.random()
        if kind < .5:
            self.assemble()
        elif kind < .72 or self.depth >= 2:
            self.assign(self.expression())
        elif kind < .82:
            self.line('if %s > %s {' % (self.expression(1), self.expression(1)))
            self.block(self.choose.randrange(1, 4))
            if self.choose.random() < .5:
                self.line('} else {')
                self.block(self.choose.randrange(1, 4))
            self.line('}')
        elif kind < .9:
            name = self.name('c')
            self.line('var %s: u64 = 0' % name)
            self.line('while %s < %d {' % (name, self.choose.randrange(1, 5)))
            self.values.append(name)
            self.block(self.choose.randrange(1, 4))
            self.values.remove(name)
            self.line('    %s += 1' % name)
            self.line('}')
        elif self.number > 0:
            other = self.choose.randrange(self.number)
            given = ', '.join(self.value() for _ in range(self.counts[other]))
            self.assign('assembly%d(%s)' % (other, given), 'plain%d(%s)' % (other, given))

    def written(self):
        self.line('var room: [%d]u64 = undefined' % self.choose.choice([8, 8, 600]))
        self.line('var fill: usize = 0')
        self.line('while fill < 8 {')
        self.line('    room[fill] = @intCast(u64, fill) *% 1311768467463790320 +% p0')
        self.line('    fill += 1')
        self.line('}')
        for _ in range(self.choose.randrange(4, 14)):
            self.statement()
        words = ['%s *%% %d' % (name, 2 * at + 1) for at, name in enumerate(self.values)]
        self.line('return %s ^ room[0] ^ room[1] *%% 3 ^ room[2] *%% 5 ^ room[7] *%% 11' % ' ^ '.join(words))
        given = ', '.join('p%d: u64' % n for n in range(self.counts[self.number]))
        head = self.choose.choice(['noinline fn', 'fn'])
        return ['%s assembly%d(%s) -> u64 {' % (head, self.number, given)] + self.assembly + ['}', 'noinline fn plain%d(%s) -> u64 {' % (self.number, given)] + self.plain + ['}']


def main():
    choose = random.Random(int(sys.argv[1]))
    counts = [choose.randrange(1, 8) for _ in range(FUNCTIONS)]
    lines = ['// tools/assembler/random_functions.py %s' % sys.argv[1], HEAD]
    for number in range(FUNCTIONS):
        lines += Function(choose, number, counts).written()
    lines += ['pub fn main() -> u8 {', '    var s: u64 = %d' % choose.getrandbits(60), '    var round: usize = 0', '    while round < 40 {']
    for number in range(FUNCTIONS):
        lines.append('        {')
        for at in range(counts[number]):
            lines.append('            s = s *% 6364136223846793005 +% 1442695040888963407')
            lines.append('            const a%d = if s >> 62 == 0 { s >> 60 } else { s ^ (s >> 29) }' % at)
        given = ', '.join('a%d' % at for at in range(counts[number]))
        lines.append('            if assembly%d(%s) != plain%d(%s) { return %d }' % (number, given, number, given, 100 + number))
        lines.append('        }')
    lines += ['        round += 1', '    }', '    return 13', '}']
    print('\n'.join(lines))


main()
