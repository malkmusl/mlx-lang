// Small aggregates kept in slots, one per member, instead of in the frame (split.mlx): what it must do (rectangles, vectors of floats in nested structs, layout units and optionals, boxes of floats: the engine's shapes) and what it must leave alone (an address taken, volatile and atomic members, inline assembly, an index that is no constant), with the copies to and from memory, the calls and the type puns between them.
#include <stdio.h>
#include <string.h>
#include <stdint.h>
#include <stdarg.h>
#define NOINLINE __attribute__((noinline))
#define AI __attribute__((always_inline)) inline

// (What a function does not write is not zero by luck.)
NOINLINE void dirty(unsigned char fill) { volatile unsigned char b[2048]; for (int i = 0; i < 2048; i++) b[i] = (unsigned char)(fill + i * 13); }

// --- must act: integer rectangles by value in a loop (Skia's SkIRect).
struct IRect { int l, t, r, b; bool isEmpty() const { return l >= r || t >= b; } bool intersect(const IRect& o) { IRect x { l > o.l ? l : o.l, t > o.t ? t : o.t, r < o.r ? r : o.r, b < o.b ? b : o.b }; if (x.isEmpty()) return false; *this = x; return true; } IRect offset(int dx, int dy) const { return { l + dx, t + dy, r + dx, b + dy }; } };
extern "C" NOINLINE long long k_rects(const IRect* r, unsigned n, IRect clip) { long long area = 0; for (unsigned i = 0; i < n; ++i) { IRect x = r[i].offset((int)(i & 7), -(int)(i & 3)); if (x.intersect(clip)) area += (long long)(x.r - x.l) * (x.b - x.t); } return area; }

// --- must act: SkVx's vectors as nested structs, loaded and stored by memcpy.
template<int N, typename T> struct alignas(N * sizeof(T)) V { V<N / 2, T> lo, hi; }; template<typename T> struct V<1, T> { T val; };
template<int N, typename T> static inline V<N, T> load(const void* p) { V<N, T> v; memcpy(&v, p, sizeof(v)); return v; }
static inline V<1, float> operator*(const V<1, float>& a, float b) { return { a.val * b }; } static inline V<1, float> operator+(const V<1, float>& a, const V<1, float>& b) { return { a.val + b.val }; }
template<int N> static inline V<N, float> operator*(const V<N, float>& a, float b) { return { a.lo * b, a.hi * b }; } template<int N> static inline V<N, float> operator+(const V<N, float>& a, const V<N, float>& b) { return { a.lo + b.lo, a.hi + b.hi }; }
extern "C" NOINLINE void k_concat(float* o, const float* a, const float* b) { auto c0 = load<4, float>(a), c1 = load<4, float>(a + 4), c2 = load<4, float>(a + 8), c3 = load<4, float>(a + 12); float m[16];
  for (int i = 0; i < 4; ++i) { auto r = c0 * b[4 * i] + c1 * b[4 * i + 1] + (c2 * b[4 * i + 2] + c3 * b[4 * i + 3]); memcpy(m + 4 * i, &r, 16); } memcpy(o, m, 64); }

// --- must act: LayoutUnit, an optional of it, rectangles of them (flex layout).
struct LayoutUnit { int v; static AI int sat(long long x) { return x > 2147483647 ? 2147483647 : x < -2147483647 - 1 ? -2147483647 - 1 : (int)x; } LayoutUnit() : v(0) { } explicit LayoutUnit(int i) : v(sat((long long)i * 64)) { } static LayoutUnit raw(int r) { LayoutUnit u; u.v = r; return u; }
  LayoutUnit operator+(LayoutUnit o) const { return raw(sat((long long)v + o.v)); } LayoutUnit operator-(LayoutUnit o) const { return raw(sat((long long)v - o.v)); } bool operator<(LayoutUnit o) const { return v < o.v; } bool operator>(LayoutUnit o) const { return v > o.v; } };
template<typename T> struct Opt { T value; bool has = false; Opt() : value() { } Opt(T t) : value(t), has(true) { } explicit operator bool() const { return has; } T operator*() const { return value; } };
struct LayoutRect { LayoutUnit x, y, w, h; LayoutUnit maxX() const { return x + w; } LayoutUnit maxY() const { return y + h; } void unite(const LayoutRect& o) { LayoutUnit nx = x < o.x ? x : o.x, ny = y < o.y ? y : o.y; LayoutUnit mx = maxX() > o.maxX() ? maxX() : o.maxX(), my = maxY() > o.maxY() ? maxY() : o.maxY(); x = nx; y = ny; w = mx - nx; h = my - ny; } };
struct FlexItem { LayoutUnit base, minSize; Opt<LayoutUnit> maxSize; LayoutUnit margin; LayoutRect frame; };
static inline LayoutUnit clampSize(const FlexItem& it, LayoutUnit s) { if (it.maxSize && s > *it.maxSize) s = *it.maxSize; return s < it.minSize ? it.minSize : s; }
extern "C" NOINLINE long long k_flex(unsigned n) { static FlexItem items[16]; long long sum = 0; for (unsigned r = 0; r < n; ++r) { for (unsigned i = 0; i < 16; ++i) { items[i].base = LayoutUnit(20 + (i * 37 + r) % 90); items[i].minSize = LayoutUnit(10); items[i].maxSize = i % 3 ? Opt<LayoutUnit>(LayoutUnit(40 + i)) : Opt<LayoutUnit>(); items[i].margin = LayoutUnit(i % 5); }
    LayoutUnit x; LayoutRect bounds { LayoutUnit(), LayoutUnit(), LayoutUnit(), LayoutUnit() }; for (unsigned i = 0; i < 16; ++i) { FlexItem& it = items[i]; LayoutUnit got = clampSize(it, it.base + it.margin); x = x + it.margin; it.frame.x = x; it.frame.y = LayoutUnit(i & 1); it.frame.w = got; it.frame.h = LayoutUnit(40) - it.margin; x = x + it.frame.w + it.margin; bounds.unite(it.frame); } sum += bounds.w.v + bounds.h.v + x.v; } return sum; }

// --- must act: boxes of floats appended to a line (inline layout).
struct Box { float x, y, w, h; unsigned run; };
extern "C" NOINLINE float k_inline(unsigned n) { static Box line[64]; float total = 0; for (unsigned r = 0; r < n; ++r) { float x = 0, y = 0; unsigned count = 0; for (unsigned i = 0; i < 64; ++i) { float w = 4.5f + (i * 13 % 40); if (x + w > 300 + r % 50) { x = 0; y += 18; } Box b = { x, y, w, 18, i }; line[count++] = b; x += w; } Box last = line[count - 1]; total += last.y + last.x + last.w; } return total; }

// --- must act: a property slot found and handed back by value (JavaScriptCore).
struct Slot { uint64_t value; unsigned attributes; unsigned offset; bool found; };
static inline Slot lookup(const unsigned* keys, unsigned count, unsigned key) { for (unsigned i = 0; i < count; ++i) if (keys[i] == key) { Slot s; s.value = (uint64_t)key * 3; s.attributes = i & 3; s.offset = i; s.found = true; return s; } Slot none; none.found = false; return none; }
extern "C" NOINLINE uint64_t k_property(const unsigned* keys, unsigned count, unsigned n) { uint64_t sum = 0; for (unsigned i = 0; i < n; ++i) { Slot s = lookup(keys, count, i % (count + 3)); if (s.found) sum += s.value + s.attributes + s.offset; } return sum; }

// --- an optional whose value nothing wrote, copied and returned whole: the flag is its own.
struct MaybeU { unsigned value; bool has; };
static inline MaybeU none() { MaybeU m; m.has = false; return m; }
static inline MaybeU some(unsigned v) { MaybeU m; m.value = v; m.has = true; return m; }
NOINLINE MaybeU pick(unsigned i) { MaybeU m = i % 3 ? some(i * 7) : none(); MaybeU copy = m; return copy; }
NOINLINE unsigned count_some(unsigned n) { unsigned total = 0; for (unsigned i = 0; i < n; ++i) { MaybeU m = pick(i); if (m.has) total += m.value; else total += 1000000; } return total; }
struct MaybeBytes { unsigned char value[3]; bool has; unsigned short more; };
NOINLINE MaybeBytes pick_bytes(unsigned i) { MaybeBytes m; if (i & 1) { m.value[0] = (unsigned char)i; m.value[2] = 9; m.has = true; m.more = 7; } else { m.has = false; } MaybeBytes copy = m; return copy; }

// --- floats are moved as bits: a signalling NaN and a negative zero pass through copies, calls and returns.
struct Mixed { float f; int i; double d; };
static inline Mixed pass(Mixed m) { Mixed n = m; return n; }
NOINLINE Mixed far_pass(Mixed m) { return pass(m); }
struct FourFloats { float a, b, c, d; };
NOINLINE FourFloats rotate(FourFloats v) { FourFloats r = { v.d, v.a, v.b, v.c }; return r; }
NOINLINE void nan_moves() { uint32_t bits = 0x7fa00001u, zero = 0x80000000u; uint64_t dbits = 0x7ff4000000000001ull; Mixed m; memcpy(&m.f, &bits, 4); m.i = -5; memcpy(&m.d, &dbits, 8); Mixed n = far_pass(pass(m)); uint32_t fb; uint64_t db; memcpy(&fb, &n.f, 4); memcpy(&db, &n.d, 8); printf("nan %08x %d %016llx\n", fb, n.i, (unsigned long long)db);
  FourFloats v; memcpy(&v.a, &bits, 4); memcpy(&v.b, &zero, 4); v.c = 1.5f; v.d = -2.25f; FourFloats r = rotate(rotate(v)); uint32_t out[4]; memcpy(out, &r, 16); printf("rot %08x %08x %08x %08x\n", out[0], out[1], out[2], out[3]); }

// --- type puns: a union read as another member, memcpy at an offset that is no member's.
union Pun { double d; uint64_t u; struct { uint32_t lo, hi; } s; unsigned char b[8]; };
NOINLINE uint64_t puns(uint64_t x) { Pun p; p.d = (double)(int64_t)x * 0.5; Pun q = p; q.s.hi ^= 0x80000000u; q.b[0] ^= 1; Pun r = q; struct { int a; int b; } two = { (int)x, (int)(x >> 3) }; uint32_t middle; memcpy(&middle, (char*)&two + 2, 4); return r.u ^ middle; }

// --- bit-fields keep their unit.
struct Bits { unsigned a : 3; int b : 5; unsigned c : 24; unsigned char tail; };
NOINLINE unsigned bit_fields(unsigned x) { Bits v; v.a = x; v.b = -(int)(x & 7); v.c = x * 2654435761u; v.tail = (unsigned char)(x >> 2); Bits w = v; w.a += 1; w.b -= 1; Bits z = w; return z.a + (unsigned)z.b * 8 + z.c + z.tail; }

// --- narrow members: signs kept, each store cut to its width.
struct Narrow { signed char a; unsigned char b; short c; unsigned short d; bool e; };
NOINLINE Narrow widen(Narrow n) { Narrow m = n; m.a = (signed char)(m.a - 100); m.c = (short)(m.c * 3); m.d = (unsigned short)(m.d + m.b); return m; }
NOINLINE long narrow_members(int x) { Narrow n = { (signed char)x, (unsigned char)(x * 3), (short)(x * 1000), (unsigned short)(x * 7919), (x & 1) != 0 }; Narrow m = widen(n); return (long)m.a * 1000000 + m.b * 10000 + m.c + m.d + m.e; }

// --- members beside padding arrive through copies from and to memory (what the padding holds after a copy is not the language's to say, and not printed).
struct Padded { char c; int i; short s; };
NOINLINE void padding(unsigned char* out, const unsigned char* in) { Padded a; memcpy(&a, in, sizeof a); Padded b = a; b.i += 1; Padded c = b; memcpy(out, &c, sizeof c); }

// --- a swap: each copy reads what its place held when it was made.
struct Pair { long first; int second; };
NOINLINE long swaps(long x) { Pair a = { x, 1 }, b = { x * 3, 2 }; for (int i = 0; i < 3; ++i) { Pair t = a; a = b; b = t; b.second += (int)a.first; } return a.first * 7 + a.second + b.first + b.second * 5; }

// --- must NOT act: an address taken and written through.
struct Open { int a; int b; };
static int* escaped;
NOINLINE void bump() { *escaped += 10; }
NOINLINE int address_taken(int x) { Open o = { x, x + 1 }; escaped = &o.b; bump(); int first = o.b; bump(); return first + o.b + o.a; }

// --- must NOT act: a volatile member is read and written each time the program says.
struct Device { volatile int status; int plain; };
NOINLINE int volatile_member(int x) { Device d; d.status = x; d.plain = 1; int a = d.status; d.status = a + 1; int b = d.status; return a + b + d.plain; }

// --- must NOT act: an atomic member.
struct Counted { int refs; int other; };
NOINLINE int atomic_member(int x) { Counted c = { x, 5 }; __atomic_fetch_add(&c.refs, 3, __ATOMIC_SEQ_CST); int old = __atomic_exchange_n(&c.refs, 100, __ATOMIC_SEQ_CST); return old + c.refs + c.other; }

// --- must NOT act: inline assembly reads and writes a member in memory.
NOINLINE int assembly_member(int x) { Open o = { x, 2 }; __asm__("addl $5, %0" : "+m"(o.a)); __asm__("" ::: "memory"); return o.a * o.b; }

// --- must NOT act: an index that is no constant.
struct Table { int cells[4]; int sum; };
NOINLINE int indexed(unsigned x) { Table t = { { 1, 2, 3, 4 }, 0 }; for (unsigned i = 0; i < 6; ++i) t.cells[(x + i) & 3] += (int)i; t.sum = t.cells[0] + t.cells[1] * 10 + t.cells[2] * 100 + t.cells[3] * 1000; return t.sum; }

// --- a variadic callee gets members and a whole struct.
NOINLINE long variadic(int count, ...) { va_list ap; va_start(ap, count); long sum = 0; for (int i = 0; i < count; ++i) sum += va_arg(ap, int); Pair p = va_arg(ap, Pair); double d = va_arg(ap, double); va_end(ap); return sum + p.first + p.second + (long)d; }
NOINLINE long call_variadic(int x) { Pair p = { x * 100L, x }; Open o = { x, x + 1 }; Mixed m = { 0.5f, 3, 2.75 * x }; return variadic(3, o.a, o.b, m.i, p, m.d); }

// --- a struct of 64 bytes is split, one of more is not; both copy whole.
struct Big { long w[8]; }; struct Bigger { long w[9]; };
NOINLINE long big(long x) { Big a; for (int i = 0; i < 8; ++i) a.w[i] = 0; a.w[0] = x; a.w[7] = x * 2; a.w[3] = 5; Big b = a; Bigger c; for (int i = 0; i < 9; ++i) c.w[i] = x + i; Bigger d = c; return b.w[0] + b.w[7] + b.w[3] + d.w[8] + d.w[0]; }

// --- references to members bound in inlined bodies: a slot that only ever holds one member's address is that member.
struct Quad { V<2, float> lo, hi; };
static inline float first(const V<2, float>& v) { return v.lo.val; } static inline float second(const V<2, float>& v) { return v.hi.val; }
static inline void scale(V<2, float>& v, float by) { v.lo.val *= by; v.hi.val *= by; }
NOINLINE float member_references(float x) { Quad q = { { { x }, { x + 1 } }, { { x + 2 }, { x + 3 } } }; scale(q.hi, 2); scale(q.lo, 0.5f); const V<2, float>& low = q.lo; return first(low) + second(low) * 10 + first(q.hi) * 100 + second(q.hi) * 1000; }

// --- must NOT forward: a pointer that holds one member or another, and one that moves.
NOINLINE int either_member(int x) { Open o = { 10, 20 }; int* p = x & 1 ? &o.a : &o.b; *p += x; int* q = &o.a; if (x & 2) q = &o.b; *q += 100; return o.a * 1000 + o.b; }
NOINLINE int moving_pointer(int x) { IRect r = { 1, 2, 3, 4 }; int* p = &r.l; int sum = 0; for (int i = 0; i < 4; ++i) { *p += x; sum = sum * 10 + *p; ++p; } return sum + r.l + r.b; }

// --- memcpy of a constant size from and to a place: the bits of a float, a vector loaded unaligned, a struct written to a buffer; a size that is no constant stays a call.
static inline uint32_t bits_of(float f) { uint32_t u; memcpy(&u, &f, 4); return u; } static inline float float_of(uint32_t u) { float f; memcpy(&f, &u, 4); return f; }
NOINLINE uint32_t float_bits(float f) { return bits_of(float_of(bits_of(f) ^ 0x80000000u) * 2) + bits_of(-0.0f); }
NOINLINE float unaligned(const unsigned char* bytes) { auto v = load<4, float>(bytes + 1); auto w = v * 2.0f + v; unsigned char out[17]; memcpy(out + 1, &w, 16); float back[4]; memcpy(back, out + 1, 16); return back[0] + back[1] * 2 + back[2] * 4 + back[3] * 8; }
NOINLINE unsigned sized_copy(unsigned n) { IRect a = { 1, 2, 3, 4 }, b = { 0, 0, 0, 0 }; memcpy(&b, &a, n); IRect c; memcpy(&c, &b, sizeof c); memcpy(&c.t, &c.l, 4); return c.l + c.t * 10 + c.r * 100 + c.b * 1000; }

int main() {
    static IRect rects[32]; for (int i = 0; i < 32; ++i) rects[i] = { i * 3 - 20, i * 2 - 10, i * 5 + 4, i * 4 + 6 };
    dirty(0xa5); printf("rects %lld\n", k_rects(rects, 32, IRect { 0, 0, 60, 50 }));
    float a[16], b[16], o[16]; for (int i = 0; i < 16; ++i) { a[i] = (float)(i * 3 % 7) - 2.5f; b[i] = (float)(i * 5 % 11) * 0.25f; }
    dirty(0x11); k_concat(o, a, b); double sum = 0; for (int i = 0; i < 16; ++i) sum += o[i] * (i + 1); printf("concat %.3f\n", sum);
    dirty(0x5a); printf("flex %lld\n", k_flex(5));
    dirty(0xff); printf("inline %.2f\n", (double)k_inline(7));
    static unsigned keys[16]; for (unsigned i = 0; i < 16; ++i) keys[i] = i * 2 + 1;
    dirty(0x77); printf("property %llu\n", (unsigned long long)k_property(keys, 16, 100));
    dirty(0xa5); printf("some %u\n", count_some(30));
    dirty(0xc3); unsigned bytes = 0; for (unsigned i = 0; i < 8; ++i) { MaybeBytes m = pick_bytes(i); if (m.has) bytes += m.value[0] + m.value[2] * 16 + m.more * 256; else bytes += 3; } printf("bytes %u\n", bytes);
    dirty(0x3c); nan_moves();
    printf("puns %016llx %016llx\n", (unsigned long long)puns(12345), (unsigned long long)puns(0xfffffffffff1ull));
    printf("bits %u %u\n", bit_fields(5), bit_fields(0xabcdef12u));
    printf("narrow %ld %ld\n", narrow_members(3), narrow_members(-77));
    unsigned char in[12], out[12]; for (int i = 0; i < 12; ++i) in[i] = (unsigned char)(0x90 + i); padding(out, in); printf("padded members %02x %02x%02x%02x%02x %02x%02x\n", out[0], out[4], out[5], out[6], out[7], out[8], out[9]);
    printf("swaps %ld\n", swaps(11));
    printf("address %d\n", address_taken(4));
    printf("volatile %d\n", volatile_member(20));
    printf("atomic %d\n", atomic_member(7));
    printf("assembly %d\n", assembly_member(6));
    printf("indexed %d %d\n", indexed(1), indexed(6));
    printf("variadic %ld\n", call_variadic(9));
    printf("big %ld\n", big(1000));
    printf("references %.2f\n", (double)member_references(3));
    printf("either %d %d %d %d\n", either_member(0), either_member(1), either_member(2), either_member(3));
    printf("moving %d\n", moving_pointer(5));
    printf("floatbits %08x %08x\n", float_bits(1.5f), float_bits(-0.0f));
    unsigned char raw[20]; for (int i = 0; i < 20; ++i) raw[i] = 0; float four[4] = { 1.5f, -2, 0.25f, 8 }; memcpy(raw + 1, four, 16); printf("unaligned %.2f\n", (double)unaligned(raw));
    printf("sized %u %u\n", sized_copy(16), sized_copy(8));
    return 0;
}
