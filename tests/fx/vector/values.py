# values.py SEED COUNT: random functions over values of 128 bits, in the
# fx text form: operations of SSE2 with and without an immediate, lanes
# put in and taken out, splats and constants, half of them in a loop that
# carries a value around whose lanes are partly, wholly or not written
# anew; a few lanes or halves of the last values are stored. Which bytes
# of a value are read decides what the pass may leave out of it. Every
# function has its own few operations and habits: a rule that needs two
# rare things together is met.
import random, sys
seed, count = int(sys.argv[1]), int(sys.argv[2])
R = random.Random(seed)
TWO = '''paddb paddw paddd paddq paddsb paddusw psubb psubw psubd psubq pavgb pmaxsw pminub pmulhw pmullw pmuludq pmaddwd psadbw
pcmpeqb pcmpeqw pcmpeqd pcmpgtb pcmpgtw pcmpgtd pand pandn por pxor packsswb packssdw packuswb punpcklbw punpcklwd punpckldq punpcklqdq
punpckhbw punpckhwd punpckhdq punpckhqdq psllw pslld psllq psrlw psrld psrlq psraw psrad addps addpd addss addsd mulps mulpd mulss subps subsd
minps minss maxpd andps andnps orpd xorps unpcklps unpcklpd unpckhps unpckhpd movhlps movlhps movss movsd'''.split()
TWO += ['pand', 'por', 'pxor', 'paddd', 'addps', 'mulps', 'punpcklqdq', 'movss', 'movsd', 'movhlps', 'movlhps', 'unpcklps'] * 3
TWOIMM = ['cmpps', 'shufps', 'shufps', 'shufps', 'shufpd']
ONE = ['cvtdq2ps', 'cvtdq2pd', 'pshufd', 'pshufd', 'pshufd', 'pshuflw', 'pshufhw']
SHIFT = ['psrlwi', 'psrawi', 'psllwi', 'psrldi', 'psradi', 'pslldi', 'psrlqi', 'psllqi'] + ['psrldq', 'pslldq'] * 4
class F:
    def __init__(s): s.n = 0; s.l = []
    def v(s, ty, text): r = 'v%d' % s.n; s.n += 1; s.l.append('  %s: %s = %s' % (r, ty, text)); return r
    def e(s, text): s.l.append(text)
def scalar(f, words, values):
    if R.random() < 0.55: return R.choice(words)
    w = R.choice([1, 2, 4, 4, 8, 8])
    return f.v('i64', 'vextract %s, %d, %d' % (R.choice(values), R.randrange(16 // w), w))
class Habits:
    def __init__(h):
        h.two = R.sample(TWO, R.choice([2, 4, 8]))
        h.shift = R.sample(SHIFT, R.choice([1, 2, 4]))
        h.whole = R.choice([0, 0.25, 0.7])
        h.kinds = R.sample(['two', 'two', 'two', 'twoimm', 'one', 'shift', 'shift', 'splat', 'const'], R.choice([1, 2, 2, 4])) + ['lanes'] * R.choice([1, 1, 2, 4])
def value(f, words, values, h):
    kind = R.choice(h.kinds)
    a, b = R.choice(values[-6:]), R.choice(values)
    if kind == 'two': return f.v('v128', 'vop %s %s, %s' % (R.choice(h.two), a, b))
    if kind == 'twoimm':
        op = R.choice(TWOIMM)
        return f.v('v128', 'vop %s.%d %s, %s' % (op, R.randrange(8 if op == 'cmpps' else 4 if op == 'shufpd' else 256), a, b))
    if kind == 'one':
        op = R.choice(ONE)
        return f.v('v128', 'vop %s%s %s' % (op, '.%d' % R.randrange(256) if op.startswith('pshuf') else '', a))
    if kind == 'shift': return f.v('v128', 'vop %s.%d %s' % (R.choice(h.shift), R.choice([1, 3, 4, 5, 8, 8, 12, 16, 24, 31]), a))
    if kind == 'splat':
        w = R.choice([1, 2, 4, 8])
        return f.v('v128', 'vsplat %s, %d' % (scalar(f, words, values), w))
    if kind == 'const': return f.v('v128', 'vconst 0x%x 0x%x' % (R.choice([0, 0xff, 2**64 - 1, 0x3f8000003f800000, R.getrandbits(64)]), R.choice([0, 2**64 - 1, 0x80000000, R.getrandbits(64)])))
    # Lanes of one width: one, some, or all in some order, now and then
    # what stood there before.
    w = R.choice([2, 4, 4, 4, 8, 8])
    lanes = list(range(16 // w))
    R.shuffle(lanes)
    if R.random() < 0.6: lanes = lanes[:R.randint(1, len(lanes))]
    whole = R.random() < h.whole
    for lane in lanes:
        x = f.v('i64', 'vextract %s, %d, %d' % (b, lane, w)) if whole else scalar(f, words, values)
        a = f.v('v128', 'vinsert %s, %s, %d, %d' % (a, x, lane, w))
    return a
for index in range(count):
    f = F()
    h = Habits()
    p = [f.v('i64', 'param int %d' % i) for i in range(3)]
    values = [f.v('v128', 'load.16 %s + %d !w' % (R.choice(p[1:]), R.randint(0, 6) * 8)) for i in range(R.randint(2, 3))]
    words = [p[1], p[2]] + [f.v('i64', 'load.%d %s + %d !w' % (w, R.choice(p[1:]), R.randint(0, 40))) for w in (4, 8, 2)]
    loop = R.random() < 0.5
    if loop:
        zero, one, turns = f.v('i64', 'const 0'), f.v('i64', 'const 1'), f.v('i64', 'const %d' % R.randint(1, 4))
        f.e('  br b1')
        f.e('b1:')
        at = len(f.l)
        carried = []
        for x in values[:2]:
            carried.append((f.n, x))
            f.n += 1
        counter = 'v%d' % f.n
        f.n += 1
        values = values[2:] + ['v%d' % c for c, x in carried]
    for i in range(R.randint(2, 7)): values.append(value(f, words, values, h))
    if loop:
        next = f.v('i64', 'add %s, %s' % (counter, one))
        phis = ['  v%d: v128 = phi [b0: %s] [b1: %s]' % (c, x, R.choice(values[-4:])) for c, x in carried]
        phis.append('  %s: i64 = phi [b0: %s] [b1: %s]' % (counter, zero, next))
        f.l[at:at] = phis
        f.e('  brif %s, b1, b2' % f.v('i64', 'icmp.lt %s, %s' % (next, turns)))
        f.e('b2:')
    for i in range(R.randint(1, 3)):
        x = R.choice(values[-3:])
        how = R.random()
        if how < 0.3:
            f.e('  store.16 %s + %d, %s !w' % (p[0], i * 16, x))
        elif how < 0.6:
            # All of it in its lanes, now and then one from elsewhere.
            w = R.choice([2, 4, 4, 8, 8, 8])
            odd = R.randrange(16) if R.random() < 0.3 else 16
            lanes = [f.v('i64', 'vextract %s, %d, %d' % (R.choice(values) if k == odd else x, k, w)) for k in range(16 // w)]
            for k in range(16 // w): f.e('  store.%d %s + %d, %s !w' % (w, p[0], i * 16 + k * w, lanes[k]))
        else:
            w = R.choice([1, 2, 4, 4, 8, 8])
            f.e('  store.%d %s + %d, %s !w' % (w, p[0], i * 16, f.v('i64', 'vextract %s, %d, %d' % (x, R.randrange(16 // w), w))))
    print('func @values%d sysv (int, int, int) -> () {' % index)
    print('b0: ; entry')
    for line in f.l: print(line)
    print('  ret\n}')
