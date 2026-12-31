# lanes.py SEED COUNT: random functions whose stores are rows of the
# same (or nearly the same) operation, in the fx text form: loads of 1 to
# 8 bytes, integer and float operations lane by lane, words put together
# and taken apart by shifts, masks, vectors in between; some with other
# stores among them, some cut into several blocks (a row's loads and its
# stores in different ones).
import random, sys
seed, count = int(sys.argv[1]), int(sys.argv[2])
R = random.Random(seed)
class F:
    def __init__(s): s.n = 0; s.l = []; s.p = [s.v('i64', 'param int %d' % i) for i in range(3)]; s.k = {}
    def v(s, ty, text): r = 'v%d' % s.n; s.n += 1; s.l.append('%s: %s = %s' % (r, ty, text)); return r
    def e(s, text): s.l.append(text)
    def c(s, k):
        if k not in s.k: s.k[k] = s.v('i64', 'const %d' % k)
        return s.k[k]
def row(f, width, lanes, depth, floats):
    # The values of `lanes` lanes of `width` bytes each.
    kind = R.random()
    ty = 'f32' if width == 4 else 'f64'
    if floats:
        if depth == 0 or kind < 0.25:
            base, at = R.choice(f.p[1:]), R.randint(0, 3) * width
            order = list(range(lanes))
            if R.random() < 0.35: R.shuffle(order)
            if R.random() < 0.15: order = [order[0]] * lanes
            return [f.v(ty, 'load.%d %s + %d !w' % (width, base, at + o * width)) for o in order]
        op = R.choice(['fadd', 'fsub', 'fmul', 'fmin', 'fmax', 'fadd', 'fmul'])
        a, b = row(f, width, lanes, depth - 1, True), row(f, width, lanes, depth - 1, True)
        ops = [op] * lanes
        if R.random() < 0.15: ops[R.randrange(lanes)] = R.choice(['fadd', 'fsub', 'fmin', 'fmax'])
        if R.random() < 0.15: ops = [op] * (lanes // 2) + [R.choice(['fmin', 'fmax', 'fmul'])] * (lanes - lanes // 2)
        out = []
        for i in range(lanes):
            x, y = a[i], b[i]
            if R.random() < 0.3 and ops[i] in ('fadd', 'fmul'): x, y = y, x
            out.append(f.v(ty, '%s %s, %s' % (ops[i], x, y)))
        return out
    if depth == 0 or kind < 0.2:
        what = R.random()
        base, at = R.choice(f.p[1:]), R.randint(0, 3) * width
        if what < 0.55:
            order = list(range(lanes))
            if R.random() < 0.25: R.shuffle(order)
            if R.random() < 0.15: order = [order[0]] * lanes
            return [f.v('i64', 'load.%d%s %s + %d !w' % (width, R.choice(['', 's']) if width < 8 else '', base, at + o * width)) for o in order]
        if what < 0.75 and width < 8:
            # Pieces of longer words.
            whole = R.choice([w for w in (2, 4, 8) if w > width])
            words = {}
            out = []
            for i in range(lanes):
                o = i * width
                if o // whole not in words: words[o // whole] = f.v('i64', 'load.%d %s + %d !w' % (whole, base, at + o // whole * whole))
                s = o % whole * 8
                out.append(words[o // whole] if s == 0 else f.v('i64', '%s %s, %s' % (R.choice(['shr', 'shr', 'sar']), words[o // whole], f.c(s))))
            return out
        if what < 0.9:
            if R.random() < 0.5: return [f.c(R.choice([0, 1, 255, 128, 0x7f7f, -1, 1000003]))] * lanes
            return [f.c(R.randint(0, 300)) for i in range(lanes)]
        return [R.choice(f.p)] * lanes
    out = []
    if kind < 0.72:
        op = R.choice(['add', 'sub', 'and', 'or', 'xor', 'add', 'mul'])
        a, b = row(f, width, lanes, depth - 1, False), row(f, width, lanes, depth - 1, False)
        ops = [op] * lanes
        if R.random() < 0.08: ops[R.randrange(lanes)] = R.choice(['add', 'sub', 'xor'])
        for i in range(lanes):
            x, y = a[i], b[i]
            if R.random() < 0.2 and ops[i] != 'sub': x, y = y, x
            out.append(f.v('i64', '%s %s, %s' % (ops[i], x, y)))
        return out
    a = row(f, width, lanes, depth - 1, False)
    if kind < 0.88:
        # A shift by one count, of the value as it is or cut to its lane.
        by = f.c(R.randint(0, width * 8 - 1)) if R.random() < 0.8 else f.p[2]
        op = R.choice(['shl', 'shr', 'sar'])
        cut = R.random()
        for i in range(lanes):
            x = a[i]
            if cut < 0.7 and width < 8: x = f.v('i64', '%sext%d %s' % ('s' if op == 'sar' else 'z', width * 8, x))
            out.append(f.v('i64', '%s %s, %s' % (op, x, by)))
        return out
    if kind < 0.94: return [f.v('i64', 'not %s' % x) for x in a]
    k = f.c(R.choice([0xff, 0xf, 0x7f, 0xffff, 0xff00]))
    return [f.v('i64', 'and %s, %s' % (x, k)) for x in a]
for index in range(count):
    f = F()
    for group in range(R.randint(1, 2)):
        width = R.choice([1, 2, 4, 4, 8])
        floats = width >= 4 and R.random() < 0.5
        lanes = 16 // width
        base = f.p[0] if R.random() < 0.9 else f.p[1]
        at = group * 16 + (R.choice([0, 0, 0, width, 5]))
        if not floats and R.random() < 0.3 and width < 8:
            # Wider than they are stored, or put together into words.
            values = row(f, width, lanes, R.randint(1, 2), False)
            if R.random() < 0.5 or width == 4:
                size = 8
                per = size // width
                words = []
                for w in range(lanes // per):
                    acc = None
                    for i in range(per):
                        x = values[w * per + i]
                        if R.random() < 0.95: x = f.v('i64', 'zext%d %s' % (width * 8, x))
                        if i: x = f.v('i64', 'shl %s, %s' % (x, f.c(i * width * 8))); x = f.v('i64', 'or %s, %s' % (acc, x))
                        acc = x
                    words.append(acc)
                for i, w in enumerate(words): f.e('store.8 %s + %d, %s !w' % (base, at + i * 8, w))
            else:
                values = values[:lanes // 2]
                for i, x in enumerate(values): f.e('store.%d %s + %d, %s !w' % (width * 2, base, at + i * width * 2, x))
            continue
        values = row(f, width, lanes, R.randint(1, 3), floats)
        order = list(range(lanes))
        if R.random() < 0.3: R.shuffle(order)
        for i in order: f.e('store.%d %s + %d, %s !w' % (width, base, at + i * width, values[i]))
    if R.random() < 0.3:
        for i in range(R.randint(1, 3)):
            # (Behind a load, near what it read.)
            width = R.choice([1, 2, 4, 8])
            reads = [k for k, l in enumerate(f.l) if '= load' in l]
            if not reads: break
            k = R.choice(reads)
            words = f.l[k].split()
            f.l.insert(k + 1, 'store.%d %s + %d, %s !w' % (width, words[4], max(0, int(words[6]) + R.randint(-2, 3) * width), R.choice(f.p)))
    if R.random() < 0.4:
        cuts = R.sample(range(3, len(f.l) + 1), min(R.randint(1, 3), len(f.l) - 2))
        if R.random() < 0.7: cuts = [max([k for k, l in enumerate(f.l) if '= load' in l] + [2]) + 1]
        cuts.sort(reverse=True)
        for i, at in enumerate(cuts): f.l[at:at] = ['BR b%d' % (len(cuts) - i), 'b%d:' % (len(cuts) - i)]
        f.l = ['br ' + l[3:] if l[:3] == 'BR ' else l for l in f.l]
    f.e('ret %s' % f.p[0])
    print('func @r%d_%d sysv (int, int, int) -> (int) {\nb0: ; entry' % (seed, index))
    for l in f.l: print(l if l[-1] == ':' else '  ' + l)
    print('}')
