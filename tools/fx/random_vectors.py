# random_vectors.py SEED: a random C++ program over values of 128 bits:
# SSE2's intrinsics, GCC's vector types with their operators, lanes read
# and written one by one, in loops and in branches, structs of four
# floats, values taken apart into words and put together again, over
# calls, operations that change nothing, neighbours in memory over an
# address with several varying parts, rows of scalars whose sources and
# target may be the same bytes of one buffer. Every function gets a few
# operations and habits of its own; it prints a sum of all bytes it
# leaves. (tools/check_fx_random.sh)
import random, sys
R = random.Random(int(sys.argv[1]))
print('''#include <emmintrin.h>
#include <stdio.h>
#include <string.h>
typedef int I4 __attribute__((vector_size(16)));
typedef unsigned U4 __attribute__((vector_size(16)));
typedef short S8 __attribute__((vector_size(16)));
typedef unsigned short W8 __attribute__((vector_size(16)));
typedef unsigned char B16 __attribute__((vector_size(16)));
typedef long long L2 __attribute__((vector_size(16)));
typedef float F4 __attribute__((vector_size(16)));
struct Four { float x, y, z, w; };
#define NOINLINE __attribute__((noinline))
static unsigned char in[512], out[512];
static unsigned long long sum;
static void add(const void *at, int bytes) { const unsigned char *p = (const unsigned char *)at; for (int i = 0; i < bytes; i++) sum = (sum ^ p[i]) * 1099511628211ull + 7; }
NOINLINE __m128i pass(__m128i a, __m128i b, int k) { return k & 1 ? _mm_xor_si128(a, b) : _mm_add_epi32(a, b); }
NOINLINE Four mix(Four a, float k) { Four r = {a.y + k, a.x * k, a.w - k, a.z}; return r; }
static inline __m128i apart(__m128i a) { unsigned long long w[2]; memcpy(w, &a, 16); __m128i r; memcpy(&r, w, 16); return r; }''')
TWO = ['_mm_%s_epi%d' % (o, w) for o in ('add', 'sub', 'cmpeq', 'cmpgt', 'unpacklo', 'unpackhi') for w in (8, 16, 32)]
TWO += '_mm_adds_epu8 _mm_subs_epi16 _mm_avg_epu8 _mm_max_epi16 _mm_min_epu8 _mm_mulhi_epu16 _mm_mullo_epi16 _mm_mul_epu32 _mm_madd_epi16 _mm_sad_epu8 _mm_packs_epi32 _mm_packus_epi16 _mm_and_si128 _mm_or_si128 _mm_xor_si128 _mm_andnot_si128 _mm_add_epi64 _mm_unpacklo_epi64 _mm_unpackhi_epi64'.split()
TWO += ['_mm_and_si128', '_mm_or_si128', '_mm_xor_si128'] * 3
SHIFT = [('_mm_%s_epi%d' % (o, w), w) for o in ('slli', 'srli') for w in (16, 32, 64)] + [('_mm_srai_epi16', 16), ('_mm_srai_epi32', 32)] + [('_mm_slli_si128', 16), ('_mm_srli_si128', 16)] * 4
VECTOR = [('U4', o) for o in ('+', '-', '*', '&', '|', '^', '<', '<=', '>', '==', '!=')] + [('I4', o) for o in ('<', '>=')] + [('S8', o) for o in ('*', '<', '-')] + [('W8', o) for o in ('<', '>=', '+')] + [('B16', o) for o in ('+', '<', '>', '&')] + [('L2', '+'), ('L2', '^')]
LANES = [('U4', 4, 'unsigned'), ('U4', 4, 'unsigned'), ('W8', 8, 'unsigned short'), ('L2', 2, 'long long'), ('B16', 16, 'unsigned char')]
class Habits:
    def __init__(h):
        h.two = R.sample(TWO, R.choice([2, 3, 6]))
        h.shift = R.sample(SHIFT, R.choice([1, 2]))
        h.vector = R.sample(VECTOR, R.choice([1, 2, 4]))
        h.lanes = R.sample(LANES, R.choice([1, 2]))
        h.kinds = R.sample(['two', 'two', 'shift', 'shuffle', 'vector', 'vector', 'not', 'splat', 'const', 'call', 'apart', 'load', 'float', 'words', 'neutral', 'mask', 'indexed', 'slide'], R.choice([2, 3, 5])) + ['lanes'] * R.choice([0, 1, 2])
class F:
    def __init__(f, name):
        f.name, f.h, f.n, f.depth, f.lines = name, Habits(), 0, 1, []
        f.v = ['a', 'b']
        f.k = ['i', 'k', 'm']
    def e(f, text): f.lines.append('    ' * f.depth + text)
    def pick(f): return R.choice(f.v[-5:])
    def new(f, text): r = 'v%d' % f.n; f.n += 1; f.e('__m128i %s = %s;' % (r, text)); f.v.append(r); return r
    def word(f): return R.choice(f.k + ['%d' % R.choice([0, 1, 255, -1, 65535, 77])])
def step(f):
    h = f.h
    kind = R.choice(h.kinds)
    a, b = f.pick(), f.pick()
    if kind == 'two': f.new('%s(%s, %s)' % (R.choice(h.two), a, b))
    elif kind == 'shift':
        name, top = R.choice(h.shift)
        f.new('%s(%s, %d)' % (name, a, R.randrange(top)))
    elif kind == 'shuffle': f.new(R.choice(['_mm_shuffle_epi32(%s, %d)', '_mm_shufflelo_epi16(%s, %d)', '_mm_shufflehi_epi16(%s, %d)', '_mm_shuffle_epi32(%s, %d)']) % (a, R.randrange(256)) if R.random() < 0.7 else '_mm_castps_si128(_mm_shuffle_ps(_mm_castsi128_ps(%s), _mm_castsi128_ps(%s), %d))' % (a, b, R.randrange(256)))
    elif kind == 'vector':
        ty, op = R.choice(h.vector)
        f.new('(__m128i)((%s)%s %s (%s)%s)' % (ty, a, op, ty, b))
    elif kind == 'not': f.new(R.choice(['(__m128i)~(U4)%s' % a, '(__m128i)(((U4)%s & (U4)%s) | (~(U4)%s & (U4)%s))' % (a, b, a, f.pick())]))
    elif kind == 'splat': f.new('_mm_set1_epi%d(%s)' % (R.choice([8, 16, 32]), f.word()))
    elif kind == 'const': f.new('_mm_set_epi32(%s)' % ', '.join(str(R.choice([0, 0, -1, 1, 255, 0x3f800000, 65537, R.randrange(-2**31 + 1, 2**31)])) for i in range(4)))
    elif kind == 'call': f.new('pass(%s, %s, %s)' % (a, b, f.word()))
    elif kind == 'apart': f.new('apart(%s)' % a)
    elif kind == 'load':
        at = R.randrange(0, 200)
        f.new(R.choice(['_mm_loadu_si128((const __m128i *)(p + %d))', '_mm_loadl_epi64((const __m128i *)(p + %d))', '_mm_cvtsi32_si128(*(const int *)(p + %d))']) % (at & ~3))
    elif kind == 'float':
        # Small whole numbers, so that nothing depends on the order of
        # two NaNs.
        x = '_mm_cvtepi32_ps(_mm_srai_epi32(%s, 16))'
        what = R.choice(['_mm_add_ps', '_mm_sub_ps', '_mm_mul_ps', '_mm_min_ps', '_mm_max_ps', '_mm_cmplt_ps', '_mm_cmple_ps'])
        t = '%s(%s, %s)' % (what, x % a, x % b)
        if R.random() < 0.4 and 'cmp' not in what: t = '_mm_xor_ps(%s, _mm_set1_ps(-0.0f))' % t
        f.new(R.choice(['_mm_cvttps_epi32(%s)', '_mm_castps_si128(%s)']) % t if 'cmp' not in what else '_mm_castps_si128(%s)' % t)
    elif kind == 'neutral':
        # Operations that change nothing, and their neighbours that do
        # (x + 0 and x - -0 make +0 of -0).
        t = '_mm_xor_ps(_mm_cvtepi32_ps(_mm_srai_epi32(%s, %d)), _mm_set1_ps(-0.0f))' % (a, R.choice([16, 28, 31]))
        w = R.choice(['_mm_sub_ps(%s, _mm_set1_ps(0.0f))', '_mm_add_ps(%s, _mm_set1_ps(-0.0f))', '_mm_mul_ps(_mm_set1_ps(1.0f), %s)', '_mm_div_ps(%s, _mm_set1_ps(1.0f))', '_mm_add_ps(%s, _mm_setzero_ps())', '_mm_sub_ps(%s, _mm_set1_ps(-0.0f))', '_mm_sub_ps(_mm_setzero_ps(), %s)', '_mm_sub_ps(%s, _mm_set_ps(0.0f, -0.0f, 0.0f, 0.0f))', '_mm_mul_ps(%s, _mm_set_ps(1, 1, 2, 1))'])
        f.new('_mm_castps_si128(%s)' % w % t)
    elif kind == 'mask':
        # Masks and constants of all or no bits, as floats write them.
        m = '_mm_castsi128_ps(_mm_cmpgt_epi32(%s, %s))' % (a, b)
        x, zero, all = '_mm_castsi128_ps(%s)' % f.pick(), '_mm_setzero_ps()', '_mm_castsi128_ps(_mm_set1_epi32(-1))'
        k = R.choice(['_mm_set1_ps(1.0f)', '_mm_set1_ps(0.5f)', x])
        f.new('_mm_castps_si128(%s)' % R.choice([
            '_mm_or_ps(_mm_and_ps(%s, %s), _mm_andnot_ps(%s, %s))' % (m, k, m, zero),
            '_mm_or_ps(_mm_and_ps(%s, %s), _mm_andnot_ps(%s, %s))' % (m, zero, m, k),
            '_mm_and_ps(%s, %s)' % (x, all), '_mm_xor_ps(%s, %s)' % (all, x), '_mm_andnot_ps(%s, %s)' % (all, x),
            '_mm_andnot_ps(%s, %s)' % (zero, x), '_mm_and_ps(%s, _mm_castsi128_ps(_mm_set_epi32(-1, 0, -1, 0)))' % x]))
    elif kind == 'slide':
        # A shuffled value moved by some bytes and read lane by lane:
        # lanes that lie over the edge of what was shuffled.
        r = 'x%d' % f.n
        f.n += 1
        x = R.choice(['_mm_set1_epi32(%s)' % f.word(), '_mm_set1_epi16(%s)' % f.word(), '_mm_shuffle_epi32(%s, %d)' % (a, R.randrange(256)), '_mm_shuffle_epi32(%s, %d)' % (a, R.choice([0x39, 0x4e, 0x93, 0xf9, 0x90, 0xe9])), '_mm_unpacklo_epi32(%s, %s)' % (a, b), '_mm_unpackhi_epi16(%s, %s)' % (a, b)])
        ty, n, el = R.choice(LANES)
        f.e('%s %s = (%s)%s(%s, %d);' % (ty, r, ty, R.choice(['_mm_slli_si128', '_mm_srli_si128']), x, R.randrange(1, 12)))
        ty2, n2, el2 = R.choice(LANES)
        w = 'x%d' % f.n
        f.n += 1
        f.e('%s %s = {0};' % (ty2, w))
        for j in range(n2):
            if R.random() < 0.9: f.e('%s[%d] = ((%s)%s)[%d];' % (w, j, ty2, r, j if R.random() < 0.9 else R.randrange(n2)))
        f.new('(__m128i)%s' % w)
    elif kind == 'indexed':
        # Neighbours in memory over an address with several varying parts.
        r = 'x%d' % f.n
        f.n += 1
        el, n, ty = R.choice([('unsigned', 4, 'U4'), ('unsigned', 4, 'U4'), ('long long', 2, 'L2'), ('unsigned short', 8, 'W8')])
        size = 16 // n
        one, two, add = R.choice(['i', 'k']), R.choice(['(m & 15)', '(k & 7)', '(i & 3)']), R.choice([0, 0, 4, 16])
        f.e('%s %s;' % (ty, r))
        f.e('{ const unsigned char *row = p + %s * %d; %s e;' % (one, R.choice([1, 4]), el))
        for j in range(n):
            f.e('  memcpy(&e, row + %s * %d + %d, %d); %s[%d] = e;' % (two, size, add + (j if R.random() < 0.95 else R.randrange(n)) * size, size, r, j))
        f.e('}')
        f.new('(__m128i)%s' % r)
    elif kind == 'words':
        r = 'w%d' % f.n
        f.n += 1
        f.e('int %s = %s;' % (r, R.choice(['_mm_cvtsi128_si32(%s)' % a, '_mm_movemask_epi8(%s)' % a, '_mm_extract_epi16(%s, %d)' % (a, R.randrange(8)), '((I4)%s)[%d]' % (a, R.randrange(4))])))
        f.k = f.k + [r]
    else:
        # Lanes one by one: all or some, from words, from another value,
        # by a loop.
        ty, n, el = R.choice(h.lanes)
        r = 'l%d' % f.n
        f.n += 1
        how = R.random()
        f.e('%s %s = (%s)%s;' % (ty, r, ty, a) if R.random() < 0.6 else '%s %s = {0};' % (ty, r))
        if how < 0.35:
            f.e('for (int j = 0; j < %d; j++) %s[j] = (%s)(((%s)%s)[%s] %s %s);' % (R.choice([n, n, n, n // 2]), r, el, ty, b, R.choice(['j', 'j', '%d - j' % (n - 1), '0']), R.choice(['+', '^', '&', '>>']), R.choice(['3', '1', '5'])))
        else:
            for j in range(n):
                if R.random() < (0.9 if how < 0.7 else 0.4): f.e('%s[%d] = (%s)%s;' % (r, j, el, '((%s)%s)[%d]' % (ty, b, j if R.random() < 0.8 else R.randrange(n)) if how < 0.85 else f.word()))
        f.new('(__m128i)%s' % r)
def body(f, count):
    for s in range(count):
        c = R.random()
        if c < 0.1 and f.depth < 4:
            # A choice in a branch.
            target = f.new(f.pick())
            f.e('if (%s & %d) {' % (f.word(), R.choice([1, 2, 4])))
            keep, words = list(f.v), list(f.k)
            f.depth += 1
            body(f, R.randint(1, 3))
            f.e('%s = %s;' % (target, f.pick()))
            f.depth -= 1
            f.v, f.k = keep, words
            f.e('}')
        elif c < 0.2 and f.depth < 3:
            # A value carried around a loop.
            carried = f.new(f.pick())
            t = 't%d' % f.n
            f.n += 1
            f.e('for (int %s = 0; %s < %s; %s++) {' % (t, t, R.choice(['3', '4', '(k & 7)']), t))
            keep, words = list(f.v), list(f.k)
            f.k = f.k + [t]
            f.depth += 1
            body(f, R.randint(1, 4))
            f.e('%s = %s;' % (carried, f.pick()))
            f.depth -= 1
            f.v, f.k = keep, words
            f.e('}')
        else: step(f)
def arms(f, at):
    # Four fields filled in one of two or three arms, or turn by turn in
    # a loop, then written side by side.
    ty = R.choice(['float', 'float', 'int'])
    names = ['g%d_%d' % (at, j) for j in range(4)]
    seen = ['(%s)%s' % (ty, w) for w in ('i', 'k', 'm', '(m - k)')]
    print('    { const %s *s = (const %s *)(q + %d); %s %s;' % (ty, ty, 256 if ty == 'float' else 320, ty, ', '.join('%s = %s' % (n, R.choice(seen)) for n in names)))
    def fill(own):
        how = R.random()
        first = R.randrange(5)
        a, b = R.choice(seen), R.choice(seen)
        for j, n in enumerate(names):
            if R.random() < 0.08: continue
            o = R.choice(['+', '-', '*'])
            if how < 0.3: t = 's[%d]' % (first + j if R.random() < 0.95 else R.randrange(8))
            elif how < 0.6: t = 's[%d] %s %s' % (first + j, '+*-'[first % 3], a)
            elif how < 0.7: t = R.choice(['0', '1', '-3'])
            elif how < 0.85 and own: t = '%s %s %s' % (n, '+-'[first % 2], R.choice([a, 's[%d]' % (first + j)]))
            else: t = '%s %s %s' % (R.choice(seen), o, R.choice([b, 's[%d]' % R.randrange(8)]))
            print('        %s = %s;' % (n, t))
    if R.random() < 0.25:
        print('      for (int t = 0; t < (k & 3) + 1; t++) {')
        fill(True)
        print('      }')
    else:
        print('      if (%s & 1) {' % R.choice(f.k))
        fill(False)
        if R.random() < 0.3:
            print('      } else if (%s & 2) {' % R.choice(f.k))
            fill(False)
        if R.random() < 0.8:
            print('      } else {')
            fill(False)
        print('      }')
    if R.random() < 0.15: print('      if (%s & 4) %s = %s;' % (R.choice(f.k), names[0], names[3]))
    print('      %s *d = (%s *)(q + %d); %s }' % (ty, ty, at * 16, ' '.join('d[%d] = %s;' % (j, n) for j, n in enumerate(names))))
def rows(name):
    # Rows of scalars read and written in one buffer whose places are only
    # known at run time: source and target may be the same bytes, lie over
    # each other or beside each other, by a loop or lane by lane.
    el, size = R.choice([('unsigned char', 1), ('unsigned char', 1), ('unsigned short', 2), ('unsigned', 4), ('unsigned', 4), ('int', 4), ('float', 4), ('unsigned long long', 8), ('double', 8)])
    n = R.choice([16 // size, 16 // size, 8 // size or 1, 32 // size, 16 // size + 1])
    real = el in ('float', 'double')
    base = lambda: 'q + %s * %d + %d' % (R.choice(['i', 'k', '(i & 3)', '(k & 1)', '0']), size, 64 + R.randrange(0, 5) * size)
    print('NOINLINE void %s(const unsigned char *p, unsigned char *q, int i, int k) {' % name)
    if real: print('    for (int j = 0; j < 40; j++) { %s e = (%s)((int)p[j] - 100); memcpy(q + 64 + j * %d, &e, %d); }' % (el, el, size, size))
    else: print('    memcpy(q + 64, p, 160);')
    print('    int m = i * 3 + k; (void)m;')
    d = base()
    print('    %s *d = (%s *)(%s);' % (el, el, d))
    for s in ('s', 't'):
        print('    const %s *%s = (const %s *)(%s);' % (el, s, el, d + ' + %d' % (R.randrange(-2, 6) * size) if R.random() < 0.4 else base()))
    ops = ['%s + %s', '%s - %s', '%s * %s'] + ([] if real else ['%s & %s', '%s | %s', '%s ^ %s', '%s + (%s >> 1)', '(%s >> 2) + %s', '(%s & 15) + (%s & 240)'])
    ops += ['(%s < %s ? s[AT] : t[AT])', '(%s > %s ? s[AT] : t[AT])'] if real or size < 8 else []
    one, two = R.choice(ops), R.choice(ops)
    k1, k2 = R.choice(['3', 'k', 'm', 'i']), R.choice([0, 0, 0, 1, 2])
    def value(j, swap):
        a, b = ('t', 's') if swap else ('s', 't')
        x = one % ('%s[%s]' % (a, j), '%s[%s]' % (b, j) if k2 < 2 else '(%s)%s' % (el, k1))
        if k2 == 1: x = two % ('(%s)(%s)' % (el, x), 'd[%s]' % j)
        return '(%s)(%s)' % (el, x.replace('AT', j))
    if R.random() < 0.6:
        step = R.choice([1, 1, 1, -1])
        print('    for (int j = %s; %s; j%s) d[j] = %s;' % (('0', 'j < %d' % n, '++') if step == 1 else ('%d' % (n - 1), 'j >= 0', '--'), ) if False else '    for (int j = %s; %s; j%s) d[j] = %s;' % (*(('0', 'j < %d' % n, '++') if step == 1 else ('%d' % (n - 1), 'j >= 0', '--')), value('j', False)))
    elif R.random() < 0.5:
        # All read before the first is written.
        for j in range(n): print('    %s e%d = %s;' % (el, j, value('%d' % j, False)))
        for j in R.sample(range(n), n) if R.random() < 0.3 else range(n): print('    d[%d] = e%d;' % (j, j))
    else:
        for j in range(n): print('    d[%d] = %s;' % (j, value('%d' % (j if R.random() < 0.96 else R.randrange(n)), R.random() < 0.05)))
    print('}')
ranges = 12
for index in range(ranges): rows('r%d' % index)
functions = 24
for index in range(functions):
    f = F('f%d' % index)
    body(f, R.randint(3, 9))
    print('%s void %s(const unsigned char *p, unsigned char *q, int i, int k) {' % (R.choice(['NOINLINE', 'static inline']), f.name))
    print('    int m = i * 3 + k;')
    print('    __m128i a = _mm_loadu_si128((const __m128i *)(p + i)), b = _mm_loadu_si128((const __m128i *)(p + k * 4));')
    for line in f.lines: print(line)
    for o in range(R.randint(1, 3)):
        x = f.pick()
        way = R.random()
        if way < 0.4: print('    _mm_storeu_si128((__m128i *)(q + %d), %s);' % (o * 16, x))
        elif way < 0.55: print('    _mm_storel_epi64((__m128i *)(q + %d), %s);' % (o * 16, x))
        elif way < 0.7: print('    { Four s; memcpy(&s, &%s, 16); if (!(s.x == s.x && s.y == s.y && s.z == s.z && s.w == s.w) || s.x > 1e6f || s.y > 1e6f || s.z > 1e6f || s.w > 1e6f || s.x < -1e6f || s.y < -1e6f || s.z < -1e6f || s.w < -1e6f) s = Four{1, 2, 3, 4}; s = mix(s, 2.0f); memcpy(q + %d, &s, 16); }' % (x, o * 16))
        else:
            ty, n, el = R.choice(LANES)
            w = 16 // n
            for j in range(n): print('    { %s e = ((%s)%s)[%d]; memcpy(q + %d, &e, %d); }' % (el, ty, x, j, o * 16 + j * w, w))
    if R.random() < 0.5: arms(f, 3)
    print('}')
print('int main(void) {')
print('    unsigned s = %d;' % R.randrange(1, 10**6))
print('    for (int i = 0; i < 512; i++) { s = s * 1103515245u + 12345u; in[i] = i % 7 < 2 ? 0 : i % 11 == 0 ? 255 : s >> 16; }')
for index in range(functions):
    print('    for (int i = 0; i < 6; i++) { memset(out, 0, 64); for (int j = 0; j < 8; j++) { int v = (i * j + s + j) & 255; float w = (float)v; memcpy(out + 256 + j * 4, &w, 4); memcpy(out + 320 + j * 4, &v, 4); } f%d(in + i * 48, out, i * 3, i + 1); add(out, 64); }' % index)
    print('    printf("f%d %%016llx\\n", sum);' % index)
for index in range(ranges):
    print('    for (int i = 0; i < 6; i++) { memset(out, 0, 512); r%d(in + i * 48, out, i * 3 %% 7, i + 1); add(out + 64, 320); }' % index)
    print('    printf("r%d %%016llx\\n", sum);' % index)
print('    return 0;\n}')
