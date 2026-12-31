// The forms of the fast back end's machine code (compiler/selfhost/
// backend/fx/x86/select.mlx): loads read in place and changes made in
// memory where nothing may stand between them, and not where something
// does; compares and tests with memory; ways that need no frame; copies
// of every size; values that change places around a loop. The functions
// that begin with `m_` are looked at by tools/check_fx_select.sh too.
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#define APART __attribute__((noinline))

typedef struct Node { struct Node *next; int32_t count; uint8_t kind; int8_t level; uint16_t mask; int64_t total; float weight; double ratio; } Node;

// Read in place.
APART int m_add_memory(const int *p, int x) { return x + *p; }
APART long m_sub_memory(const long *p, long x) { return x - *p; }
APART int m_compare_immediate(const Node *n) { return n->count == 77 ? 5 : 9; }
APART int m_compare_byte(const Node *n) { return n->kind == 200 ? 5 : 9; }
APART int m_compare_signed_byte(const Node *n) { return n->level < -3 ? 5 : 9; }
APART int m_test_bit(const Node *n) { return n->mask & 0x400 ? 5 : 9; }
APART float m_multiply_memory(const float *p, float x) { return x * *p; }
APART int m_widen_memory(const Node *n) { return n->level; }

// Not read in place: a store that may be to the same place is between.
APART int m_store_between(const int *p, int *q, int x) { int a = *p; *q = 1; return a + x; }
APART int m_call_between(const int *p, int x);
static int hidden = 3;
APART void change(void) { hidden += 4; }
APART int m_call_between(const int *p, int x) { int a = *p; change(); return a + x; }
// Read twice: once from memory.
APART int m_read_twice(const int *p, int x) { int a = *p; return (x + a) ^ a; }
// Volatile: as often as it is written down, each on its own.
APART int m_volatile(volatile int *p, int x) { int a = *p; return x + a + *p; }

// Changed in memory.
APART void m_count_up(Node *n, int by) { n->count += by; }
APART void m_total_down(Node *n) { n->total -= 1; }
APART void m_set_bits(Node *n) { n->mask |= 0x101; }
APART void m_clear_bits(Node *n, uint8_t bits) { n->kind &= (uint8_t)~bits; }
APART void m_shift_down(Node *n) { n->count >>= 3; }
APART void m_shift_mask(Node *n) { n->mask >>= 3; }
APART void m_shift_up(Node *n) { n->mask <<= 5; }
APART void m_shift_level(Node *n) { n->level = (int8_t)((unsigned)n->level >> 2); }
APART void m_negate(Node *n) { n->total = -n->total; }
// Not in memory: another store between, the value used again, another place.
APART void m_update_between(int *p, int *q) { int a = *p; *q = 5; *p = a + 1; }
APART int m_update_used(int *p) { return *p += 9; }
APART void m_update_other(int *p) { p[1] = p[0] + 1; }
// A byte's sum is a byte's, whatever is above it.
APART void m_byte_sum(uint8_t *p, int x) { *p = (uint8_t)(*p + x); }

// No frame on the way that needs none.
APART long slow(Node *n, long x) { return n->total * x + 1; }
APART long m_early_out(Node *n, long x) {
    if (!n) return x;
    long a = slow(n, x);
    return a + slow(n, a) + x;
}
APART long m_early_load(Node *n, long x) {
    if (n->count < 0) return n->total + x;
    long a = slow(n, x);
    return a * 3 + slow(n, a) + x + n->count;
}

#define COPY(N) typedef struct { unsigned char b[N]; } B##N; APART void copy##N(B##N *to, const B##N *from) { *to = *from; } APART void zero##N(B##N *to) { memset(to, 0, N); }
COPY(1) COPY(2) COPY(3) COPY(5) COPY(7) COPY(8) COPY(9) COPY(12) COPY(15) COPY(16) COPY(17) COPY(23) COPY(24) COPY(31) COPY(32) COPY(33) COPY(47) COPY(63) COPY(100) COPY(128) COPY(129) COPY(200)
static unsigned check_copies(void) {
    unsigned char from[260], to[260];
    unsigned sum = 0;
#define TRY(N) \
    for (int i = 0; i < 260; i++) { from[i] = (unsigned char)(i * 7 + N); to[i] = 0xEE; } \
    copy##N((B##N *)(to + 3), (const B##N *)(from + 5)); \
    for (int i = 0; i < 260; i++) { unsigned char want = i >= 3 && i < 3 + N ? from[i + 2] : 0xEE; if (to[i] != want) printf("copy of %d wrong at %d\n", N, i); sum = sum * 31 + to[i]; } \
    zero##N((B##N *)(from + 9)); \
    for (int i = 0; i < 260; i++) { unsigned char want = i >= 9 && i < 9 + N ? 0 : (unsigned char)(i * 7 + N); if (from[i] != want) printf("zero of %d wrong at %d\n", N, i); }
    TRY(1) TRY(2) TRY(3) TRY(5) TRY(7) TRY(8) TRY(9) TRY(12) TRY(15) TRY(16) TRY(17) TRY(23) TRY(24) TRY(31) TRY(32) TRY(33) TRY(47) TRY(63) TRY(100) TRY(128) TRY(129) TRY(200)
    return sum;
}

// Values that change places from round to round, three in a circle.
APART unsigned long rotate(unsigned long a, unsigned long b, unsigned long c, int n) {
    while (n--) { unsigned long t = a; a = b; b = c + 1; c = t ^ n; }
    return a * 3 + b * 5 + c * 7;
}
APART double rotate_floats(double a, double b, double c, int n) {
    while (n--) { double t = a; a = b; b = c + 1; c = t * 0.5; }
    return a * 3 + b * 5 + c * 7;
}
// More values than registers, over calls.
APART long crowd(Node *n, long a, long b, long c, long d, long e) {
    long s = 0;
    for (int i = 0; i < 5; i++) {
        long f = a * b + i, g = b * c - i, h = c * d + i, k = d * e - i, l = e * a + i, m = a - e, o = b ^ d, p = c | a;
        s += slow(n, f) + g * h - k + l * m + o - p;
        a += f; b ^= g; c -= h; d += k; e ^= l;
        n->count += i;
        n->total += m & 3;
        s ^= f + g + h + k + l + m + o + p + n->count;
    }
    return s;
}
APART int choose(int x, const int *p, const int *q) { return x > 3 ? *p : *q; }
APART unsigned masks(unsigned long x) { return ((x & 0xFF) != 0) + ((x & 0x8000000000000000ul) != 0) * 2 + ((x & 0x100000000ul) == 0) * 4 + ((x & 0xFFFFFFFF80000000ul) != 0) * 8 + ((x & 0xFFFF) << 4) + (x & 0xFFFFFFFF); }
APART long sums(long a, long b) { return (a + b * 8 + 40) ^ (a * 9) ^ (b * 5 - 3) ^ (a + a) ^ (long)((int)a + (int)b * 4 + 1); }
APART int narrow(unsigned char *p, int i) { return (p[i] + p[i + 1]) / 3 + p[i] % 7 + (signed char)(p[i] + 100); }
APART int ways(int x) {
    switch (x) {
    case 0: return 3; case 1: return 9; case 2: return 9; case 3: return 9; case 4: return 1; case 5: return 2; case 6: return 2; case 7: return 88; case 9: return 5;
    }
    return -1;
}

// One slot above the array, three words passed below it: nothing of the
// three lies over another.
typedef struct { long a, b, c; } Three;
APART long areas(long x, int depth, Three v, double y) {
    long a[4] = {x, depth, 3, x * 5};
    if (depth <= 0) return x ^ v.a ^ v.b * 3 ^ v.c * 5;
    long u = areas(x * 3 + a[depth & 3], depth - 1, v, y * 0.5);
    long z = depth & 1 ? areas(u + x, depth - 2, v, y + 1.0) : a[x & 3];
    return u * 5 + z - x + a[(depth + 1) & 3] + (long)y;
}

// Equal, and not equal, of floats: not in order is not equal. As a branch
// (over a few bytes, over many, back to a loop's head) and as a choice.
static int calls;
APART void tick(int by) { calls = calls * 3 + by; }
APART void m_equal_branch(double a, double b) { if (a == b) tick(1); }
APART void m_unequal_branch(float a, float b) { if (a != b) tick(2); }
APART int both_ways(double a, double b, int n) {
    if (a == b) { tick(n); tick(n + 1); n += calls; } else { tick(n + 2); n -= calls; }
    if (a != b) n ^= 21; else n += 3;
    return n;
}
APART unsigned long far_equal(double a, double b, unsigned long *p) {
    if (a == b) {
        p[0] += p[1] * 3; p[1] ^= p[2] + 1234567; p[2] -= p[3] * 5; p[3] += p[0] ^ 7654321; p[4] = p[1] + p[2] * p[3];
        p[5] += p[4] * 9; p[6] ^= p[5] + 2345678; p[7] -= p[6] * 7; p[8] += p[7] ^ 8765432; p[9] = p[6] + p[7] * p[8];
    }
    if (a != b) {
        p[0] -= p[1] * 7; p[1] += p[2] ^ 1234567; p[2] ^= p[3] * 3; p[3] -= p[0] + 7654321; p[4] = p[1] - p[2] * p[3];
        p[5] -= p[4] * 3; p[6] += p[5] ^ 2345678; p[7] ^= p[6] * 9; p[8] -= p[7] + 8765432; p[9] = p[6] - p[7] * p[8];
    }
    return p[0] + p[3] + p[9];
}
APART int until_equal(double a, double b) { int n = 0; do { a = a + 1; n++; } while (a != b && n < 50); return n; }
APART int while_equal(const float *p) { int n = 0; while (p[n] == p[n + 1]) n++; return n; }
APART int m_choose_equal(double a, double b, int x, int y) { return a == b ? x : y; }
APART long m_choose_unequal(float a, float b, long x, long y) { return a != b ? x : y; }
APART int equal_twice(double a, double b, int x) { int e = a == b; if (e) x += 5; return x * 2 + e; }

// Whether an extended value is 0: the bytes it was made from say so, and
// not those above them.
APART int m_low_byte(long x) { return (unsigned char)x ? 5 : 9; }
APART int m_low_half(long x) { return (short)x == 0 ? 5 : 9; }
APART int m_byte_in_memory(const Node *n) { return (unsigned char)n->count ? 5 : 9; }
APART int m_byte_sign(long x) { return (signed char)x < 0 ? 5 : 9; }
APART int byte_twice(long x) { unsigned char c = x; return c ? c + 1 : -1; }
// Both are below 2^32, and what is chosen is read whole.
APART unsigned long m_choose_words(unsigned a, unsigned b, int c) { return (c > 3 ? (unsigned long)a : (unsigned long)b) << 8 >> 4; }
APART long choose_signed(int a, int b, int c) { return c > 3 ? (long)a : (long)b; }

// Constants side by side are one store; a store or a load of another place
// between them ends it.
typedef union { unsigned char bytes[16]; uint16_t halves[8]; uint32_t words[4]; float floats[4]; } Row;
APART void m_constant_bytes(Row *r) { r->bytes[4] = 'a'; r->bytes[5] = 'b'; r->bytes[6] = 'c'; r->bytes[7] = 0xFF; }
APART void m_constant_floats(Row *r) { r->floats[0] = 1.0f; r->floats[1] = 0.0f; }
APART void m_constants_backward(Row *r) { r->words[3] = 0xFFFFFFFF; r->words[2] = 0x80000005; }
APART void m_constants_wide(Row *r) { r->words[0] = 3; r->words[1] = 4; }
APART void m_constants_three(Row *r) { r->bytes[1] = 1; r->bytes[2] = 2; r->bytes[3] = 3; }
APART void m_constants_store(Row *r, uint32_t *q) { r->words[0] = 7; *q = 9; r->words[1] = 0; }
APART uint32_t m_constants_load(Row *r, uint32_t *q) { r->words[0] = 7; uint32_t was = *q; r->words[1] = 0; return was; }
APART void m_constants_volatile(volatile uint32_t *p) { p[0] = 7; p[1] = 0; }
APART void constants_indexed(Row *r, long i) { r[i].halves[0] = 0x1234; r[i].halves[1] = 0x5678; r[i].halves[4] = 1; r[i + 1].halves[5] = 2; }
// What the place holds already is not stored, when nobody may have
// written it.
APART void m_same_value(Node *n) { int a = n->count; a++; n->count = a; a = n->count; a--; n->count = a; }
APART void m_same_between(int *p, int *q) { int a = *p; *q = 3; *p = a; }
// A float's bits go from memory into the register they are wanted in, and
// back.
typedef union { float f; int32_t i; double d; int64_t l; } Bits;
APART int m_float_bits(const Bits *b) { Bits c; c.f = b->f; return c.i < 0 ? -(c.i & 0x7FFFFFFF) : c.i; }
APART long m_double_bits(const Bits *b) { Bits c; c.d = b->d; return c.l >> 52; }
APART float m_bits_float(const Bits *b, float x) { Bits c; c.i = b->i; return c.f * x + c.f; }
APART double bits_twice(const Bits *b) { Bits c; c.d = b->d; return c.d * 2 + (double)(c.l & 0xFF); }
// Equal does not ask which is which: the one in memory is read in place.
APART void m_equal_memory(const float *p, float x) { if (*p == x) tick(4); }
APART int least_and_most(const int *p, int n) {
    int least = p[0], most = p[0], turns = 0;
    for (int i = 1; i < n; i++) { least = p[i] < least ? p[i] : least; turns += most < p[i]; most = most < p[i] ? p[i] : most; }
    return most * 100 + least * 3 + turns;
}
APART long saturating(const long *p, int n) {
    long sum = 0, low = 0;
    for (int i = 0; i < n; i++) {
        sum += p[i]; sum = sum > 0x7FFFFFFF ? 0x7FFFFFFF : sum < -0x7FFFFFFFl - 1 ? -0x7FFFFFFFl - 1 : sum;
        low -= p[i] * 3; if (low > 0x7FFFFFFF) low = 0x7FFFFFFF; if (low < -0x7FFFFFFFl - 1) low = -0x7FFFFFFFl - 1;
    }
    return sum * 7 + low;
}
// The small places of a frame lie next to rbp, the large ones behind.
APART void fill(char *p, long n, int by) { for (long i = 0; i < n; i++) p[i] = (char)(i * by); }
APART long m_places(int by) {
    char large[1000]; long one[2]; char other[600]; long two[2];
    fill(large, 1000, by); fill((char *)one, 16, by + 1); fill(other, 600, by + 2); fill((char *)two, 16, by + 3);
    return one[0] ^ one[1] * 3 ^ two[0] * 5 ^ two[1] * 7 ^ large[by] ^ other[by + 1];
}
// The address of a place in the frame is made where it is wanted: no
// register is kept for it round the loop.
APART long m_local_address(int n) { long sum = 0; for (int i = 0; i < n; i++) { char part[8]; fill(part, 8, i); sum = sum * 3 + part[i & 7]; } return sum; }
// Of a product the factor is changed that nobody needs any more: not the
// one every round needs, and in a sum of digits the sum.
APART long m_outer_factor(const int *p, long n, int by) { int sum = 0; for (long i = 0; i < n; i++) sum += by * (p[i] ^ 5); return sum; }
APART float m_outer_float(const float *p, long n, float by) { float sum = 0; for (long i = 0; i < n; i++) sum += by * (p[i] - 1.5f); return sum; }
APART long m_number(const char *p, long base) { long sum = 0; while (*p >= '0') sum = base * sum + (*p++ - '0'); return sum; }
// Which way of a branch is the usual one: the body of an `if` stands where
// it is written unless it is seldom run (a call is a sign of that), a loop
// goes on, and a pointer that is read behind the question is one.
APART int m_if_body(const int *p, int n, int by) { int hits = 0; do { if (*p == by) { hits += p[1]; hits ^= 5; } p++; } while (--n); return hits; }
APART int m_if_calls(const int *p, int n, int by) { int hits = 0; do { if (*p == by) { change(); hits += p[1]; } p++; } while (--n); return hits; }
APART int m_no_pointer(const Node *n) { if (n == 0) { change(); return -1; } return n->count * 3; }
APART int m_search(const int *p, int n, int what) { for (int i = 0; i < n; i++) if (p[i] == what) { change(); return i; } return -1; }
// The variable of a loop and its next value.
APART long m_walk(const char *p, char stop) { const char *q = p; while (*q++ != stop) ; return q - p; }
APART long next_index(const int *p, long n, int stop) { long i = 0; while (++i < n && p[i] != stop) ; return i; }
APART void copy_up(char *to, const char *from, long n) { while (n-- > 0) *to++ = (char)(*from++ + 1); }
APART void shift_down(int *p, long n) { for (long i = 0; i + 1 < n; i++) { p[i] += p[i + 1]; p[i + 1] -= i; } }

// Two floats in one register: taken apart, made, stored.
struct Point { float x, y; };
APART struct Point m_point_sum(struct Point a, struct Point b) { struct Point r = {a.x + b.x, a.y + b.y}; return r; }
APART float m_point_above(struct Point a) { return a.y; }
APART void m_point_store(unsigned long *out, float a, float b) { union { struct Point p; unsigned long word; } u = {{a, b}}; *out = u.word; }
// (Not one: more than a float is below.)
APART float m_point_wide(unsigned long low, float b) { union { struct { unsigned a, b; } n; float f[2]; unsigned long word; } u; u.f[0] = b; u.word = low | ((unsigned long)u.n.a << 32); return u.f[1] - u.f[0]; }
// Two loads of 1 or 2 bytes, extended alike: compared as they are in memory.
APART int m_bytes_differ(const uint8_t *a, const uint8_t *b) { return a[3] != b[7] ? 5 : 9; }
APART int m_bytes_below(const uint8_t *a, const uint8_t *b) { return a[3] < b[7] ? 5 : 9; }
APART int m_levels_below(const int8_t *a, const int8_t *b) { return a[3] < b[7] ? 5 : 9; }
APART int m_halves_above(const uint16_t *a, unsigned long x) { return a[1] > (uint16_t)x ? 5 : 9; }
APART int m_byte_and_level(const uint8_t *a, const int8_t *b) { return a[3] == b[7] ? 5 : 9; }
APART int m_byte_and_word(const uint8_t *a, int x) { return a[3] == x ? 5 : 9; }
APART int m_same_text(const char *a, const char *b, unsigned n) { for (; n; --n) if (*a++ != *b++) return 0; return 1; }

// A division written as a multiplication: what is left is known to be
// small (a division by b of 4 bytes), unless the factor is no 1 / 10.
#define REST(NAME, K, S, C) APART unsigned long NAME(unsigned a, unsigned b) { unsigned long x = a; return (x - (x * K >> S) * C) % b; }
REST(m_rest_of_ten, 0xCCCCCCCDul, 35, 10)
REST(m_rest_of_three, 0xAAAAAAABul, 33, 3)
REST(m_rest_wrong_factor, 0xCCCCCCCEul, 35, 10)
REST(m_rest_wrong_divisor, 0xCCCCCCCDul, 35, 11)
APART unsigned long m_rest_of_seven(unsigned a, unsigned b) { unsigned long x = a, p = x * 0x24924925ul >> 32; return (x - ((p + ((x - p) >> 1)) >> 2) * 7) % b; }
APART unsigned long m_rest_of_ninety(unsigned a, unsigned b) { unsigned long x = a; return (x - ((x >> 1) * 0xB60B60B7ul >> 37) * 90) % b; }

// A condition used twice, and one used behind other flags.
APART long m_condition_twice(long a, long b, int x, int y) { int c = a < b; int r = c ? x : y; long q = c ? a : b * 3; return r + q; }
APART long condition_late(long a, long b, long x, long y) { long c = a < b; long r = x + y * c; return c ? r : r - a; }
APART long condition_float(double a, double b, long x, long y) { int c = a < b; long r = c ? x : y; long q = c ? y + 1 : x - 1; return r * 3 + q; }

// A parameter that stays and is passed on; a slot's value that a register has.
typedef struct Kept { struct Kept *next; long seen; } Kept;
APART long note(Kept *k, long by) { k->seen += by; return k->seen; }
APART long m_pass_on(Kept *k, long by) { if (k->seen & 1) note(k, by); k->seen *= 3; return k->seen; }

// Values made by calls and wanted behind others: stored from where they are made.
APART float next_float(float x) { calls++; return x * 1.5f + 1.0f; }
APART float m_float_calls(float x) { float a = next_float(x), b = next_float(a), c = next_float(b); return (a - b) * (a + c) + b * c; }

// A bit-field's flag is asked where it is, and not where the shift has
// lost it, somebody else reads it or a store is between.
typedef struct { unsigned kind : 6, seen : 1, last : 1, count : 24; unsigned long wide : 39, high : 1, rest : 24; } Flags;
APART int m_flag(const Flags *f) { return f->seen ? 5 : 9; }
APART int m_flag_high(const Flags *f) { return f->high ? 5 : 9; }
APART int m_flag_kept(const Flags *f) { int seen = f->seen; return seen ? seen + 5 : 9; }
APART int m_flag_store(const Flags *f, unsigned *q) { unsigned seen = f->seen; *q = 0; return seen ? 5 : 9; }
APART int m_flag_register(unsigned long x, unsigned long y, unsigned *low) { unsigned long d = x - y; *low = d; return d >> 39 & 1 ? 5 : 9; }
APART int m_flag_level(int x) { return x >> 30 & 2 ? 5 : 9; }
APART int flag_sign(int x) { return x >> 31 & 6 ? 5 : 9; }
APART int flag_beyond(unsigned x) { return (x >> 28 & 0xF0) ? 5 : 9; }
APART int flags_some(unsigned long x) { return x >> 7 & 0x5A5A5A5A5 ? 5 : 9; }

// Loops that are left in the middle: the way round has no jump of its own.
APART long m_turned(const char *text) { long n = -1; do n++; while (text[n]); return n; }
APART const Node *m_turned_list(const Node *n, int kind) { for (;;) { if (n->kind == kind) return n; if (!n->next) return 0; n = n->next; } }
APART int turned_outer(const int *p, int n, int m) {
    int found = 0, i = 0;
    for (;;) {
        for (int j = 0;; j++) { if (p[j] > i) found += p[j]; if (j == m) break; }
        if (++i >= n) return found;
        if (found > 1000) { change(); found -= 900; }
    }
}

// The same end written several times is there once, another one is not it.
APART int m_same_ends(int *p, int a, int b) {
    if (p[0] == a) return 0;
    if (p[1] == b) return 0;
    change(); p[2] = hidden;
    if (p[3] == a) return 1;
    change(); p[4] = hidden;
    if (p[5] == b) return 0;
    if (p[6] == a) return 1;
    change(); p[7] = hidden;
    return p[a & 7];
}
APART long m_other_ends(long *p, long a, long b) {
    if (p[0] == a) return a;
    if (p[1] == b) return b;
    if (p[2] == a) { p[3]++; return a; }
    if (p[3] == b) return a;
    return p[2] == 5 ? b : -1;
}

// Whether a call's narrow result is 0 is asked of the bits the callee has
// made; what else is in the register is no part of it.
APART long left_over(long a) { return a; }
typedef _Bool (*asks_bool)(long);
typedef unsigned char (*asks_byte)(long);
typedef signed char (*asks_char)(long);
typedef unsigned short (*asks_word)(long);
typedef short (*asks_short)(long);
long (*volatile left_over_bits)(long) = left_over;
APART int m_asks_bool(asks_bool ask, long a) { return ask(a) ? 5 : 9; }
APART int m_asks_byte(asks_byte ask, long a) { if (ask(a)) return change(), 1; return 2; }
APART int m_asks_char(asks_char ask, long a) { int n = 0; while (ask(a) != 0) { n++; a -= 1; } return n; }
APART int m_asks_word(asks_word ask, long a) { return !ask(a); }
APART int m_asks_short(asks_short ask, long a) { return ask(a) == 0 && ask(a + 1) != 0; }
APART int asks_and_reads(asks_byte ask, long a) { int v = ask(a); if (v) hidden += v; return v + 1; }
APART int asks_as_int(asks_char ask, long a) { return (int)ask(a) < 0 ? -1 : (unsigned char)ask(a) == 0 ? 0 : 1; }

// A condition asked of another one's result; what it says goes on through
// a copy within one register before it is returned.
APART unsigned long m_not_below(float a, float b) { return (unsigned long)((unsigned)(a < b) == 0); }
APART unsigned long m_not_same(long a, int b) { return (unsigned long)(((unsigned)((float)(int)(a - b) < (float)1000u)) == 0u); }

// More constants than there are registers, wanted in a loop: each is made
// where it is wanted, and only there.
#define SOME(n, c) case n: h = (h ^ c) * 31 + v; break;
APART unsigned long m_many_constants(const unsigned char *p, const unsigned char *end, unsigned long h) {
    while (p < end) {
        const unsigned long v = *p++;
        switch (v & 15) {
            SOME(0, 0x1122334455667701ul) SOME(1, 0x1122334455667702ul) SOME(2, 0x1122334455667703ul) SOME(3, 0x1122334455667704ul)
            SOME(4, 0x1122334455667705ul) SOME(5, 0x1122334455667706ul) SOME(6, 0x1122334455667707ul) SOME(7, 0x1122334455667708ul)
            SOME(8, 0x1122334455667709ul) SOME(9, 0x112233445566770aul) SOME(10, 0x112233445566770bul) SOME(11, 0x112233445566770cul)
            SOME(12, 0x112233445566770dul) SOME(13, 0x112233445566770eul) SOME(14, 0x112233445566770ful) SOME(15, 0x1122334455667710ul)
        }
    }
    return h;
}

int main(void) {
    Node a = {0, 77, 200, -5, 0x400, 1000, 1.5f, 2.5}, b = {&a, -9, 3, 4, 0x8001, -7, -2.0f, 0.25};
    m_shift_up(&a); m_shift_up(&b); m_shift_level(&a); m_shift_level(&b);
    printf("%x %x %d %d\n", a.mask, b.mask, a.level, b.level);
    a.mask = 0x400; b.mask = 0x8001; a.level = -5; b.level = 4;
    int numbers[4] = {10, 20, 30, 40};
    long wide = 1000;
    float third = 0.25f;
    printf("%d %ld %d %d %d %d %d %d %d %d\n", m_add_memory(numbers, 5), m_sub_memory(&wide, 7), m_compare_immediate(&a), m_compare_immediate(&b), m_compare_byte(&a), m_compare_byte(&b), m_compare_signed_byte(&a), m_compare_signed_byte(&b), m_test_bit(&a), m_test_bit(&b));
    printf("%g %d %d\n", m_multiply_memory(&third, 3.0f), m_widen_memory(&a), m_widen_memory(&b));
    printf("%d %d %d %d\n", m_store_between(numbers, numbers, 5), m_call_between(&hidden, 1), m_read_twice(numbers + 1, 6), m_volatile(numbers + 2, 1));
    m_count_up(&a, -100); m_total_down(&a); m_set_bits(&a); m_clear_bits(&a, 0x88); m_shift_down(&a); m_shift_mask(&a); m_negate(&b); m_count_up(&b, 1 << 30);
    printf("%d %ld %x %d %ld %d\n", a.count, (long)a.total, a.mask, a.kind, (long)b.total, b.count);
    m_update_between(numbers, numbers); m_update_between(numbers + 1, numbers + 2);
    int used = m_update_used(numbers + 3);
    m_update_other(numbers + 2); m_byte_sum(&b.kind, 0x1FE);
    printf("%d %d %d %d %d %d\n", numbers[0], numbers[1], numbers[2], numbers[3], used, b.kind);
    printf("%ld %ld %ld %ld\n", m_early_out(0, 4), m_early_out(&a, 4), m_early_load(&a, 5), m_early_load(&b, 6));
    printf("%u\n", check_copies());
    for (int n = 0; n < 5; n++) printf("%lu %g ", rotate(1, 2, 3, n), rotate_floats(1, 2, 3, n));
    printf("\n%ld %d %ld\n", crowd(&b, 3, 5, 7, 11, 13), b.count, (long)b.total);
    printf("%d %d %u %u %u\n", choose(4, numbers, numbers + 1), choose(3, numbers, numbers + 1), masks(0), masks(0x80000001000000FFul), masks(0x180000100ul));
    printf("%ld %ld %d\n", sums(12345678901l, -77), sums(-1, 1l << 33), narrow((unsigned char *)"\xF0\x90", 0));
    for (int x = -1; x < 11; x++) printf("%d ", ways(x));
    printf("\n%ld %ld\n", areas(7, 6, (Three){1, 2, 3}, 100.0), areas(-3, 5, (Three){9, 8, 7}, 0.5));
    const double nan = __builtin_nan(""), values[] = {0.0, -0.0, 1.5, 7, nan, __builtin_inf()};
    unsigned long words[10] = {1, 2, 3, 4, 5, 6, 7, 8, 9, 10};
    for (int i = 0; i < 6; i++) for (int k = 0; k < 6; k++) {
        double x = values[i], y = values[k];
        calls = 1;
        m_equal_branch(x, y); m_unequal_branch(x, y);
        printf("%d %d %lu %d %d %ld %d|", calls, both_ways(x, y, i), far_equal(x, y, words), until_equal(x, y), m_choose_equal(x, y, 3, 4), m_choose_unequal(x, y, -5, 1l << 40), equal_twice(x, y, 7));
    }
    const float row[] = {2, 2, 2, 5, 5}, odd[] = {nan, nan, 1};
    printf("\n%d %d %d\n", while_equal(row), while_equal(row + 3 - 1), while_equal(odd));
    for (int i = 0; i < 6; i++) {
        static const long bits[] = {0, 0x100, 0x10000, 0x80, -256, 0x7F8000};
        a.count = bits[i];
        printf("%d %d %d %d %d ", m_low_byte(bits[i]), m_low_half(bits[i]), m_byte_in_memory(&a), m_byte_sign(bits[i]), byte_twice(bits[i]));
    }
    printf("\n%lu %lu %ld %ld\n", m_choose_words(0xFFFFFFFFu, 7, 4), m_choose_words(1, 0x80000001u, 3), choose_signed(-1, 5, 4), choose_signed(1, -5, 0));
    Row rows[3];
    memset(rows, 0x11, sizeof rows);
    m_constant_bytes(rows); m_constant_floats(rows + 1); m_constants_backward(rows + 1); m_constants_wide(rows + 2); m_constants_three(rows);
    constants_indexed(rows, 1);
    for (int i = 0; i < 48; i++) printf("%02x", rows[i / 16].bytes[i % 16]);
    m_constants_store(rows, &rows[0].words[0]);
    printf(" %x %x %x", rows[0].words[0], rows[0].words[1], m_constants_load(rows + 1, &rows[1].words[0]));
    m_constants_store(rows, &rows[0].words[1]); m_constants_volatile(&rows[2].words[1]);
    printf(" %x %x %x %x\n", rows[0].words[0], rows[0].words[1], rows[2].words[1], rows[2].words[2]);
    a.count = -4; m_same_value(&a);
    int same[2] = {5, 6};
    m_same_between(same, same); m_same_between(same, same + 1);
    Bits some[4]; some[0].l = 0; some[0].f = -1.5f; some[1].l = 0; some[1].f = 2.25f; some[2].d = -3.5; some[3].i = 0x40490FDB;
    printf("%d %d %d %d %d %ld %g %g\n", a.count, same[0], same[1], m_float_bits(some), m_float_bits(some + 1), m_double_bits(some + 2), m_bits_float(some + 3, 2.0f), bits_twice(some + 2));
    calls = 1;
    const float zero = -0.0f, none = (float)nan;
    m_equal_memory(&third, 0.25f); m_equal_memory(&zero, 0.0f); m_equal_memory(&none, none); m_equal_memory(&third, none);
    const int heap[] = {5, -3, 9, 9, 2, 14, -8, 0};
    const long big[] = {0x7FFFFFF0, 5, 0x100, -7, -0x7FFFFFFFl, -0x7FFFFFFFl, -0x7FFFFFFFl, 12};
    printf("%d %d %d %ld %ld %ld\n", calls, least_and_most(heap, 8), least_and_most(heap, 1), saturating(big, 3), saturating(big, 8), saturating(big + 4, 1));
    int row_of[] = {1, 2, 3, 4, 5, 6, 7, 8};
    char text[] = "a long word", copy[16] = {0};
    copy_up(copy, text, 11); shift_down(row_of, 8);
    printf("%ld %ld %ld %ld %s %ld", m_places(3), m_walk(text, 'w'), next_index(heap, 8, 2), next_index(heap, 8, 99), copy, m_walk(text, 0));
    for (int i = 0; i < 8; i++) printf(" %d", row_of[i]);
    const float some_floats[] = {1.0f, 2.5f, -8.0f};
    printf(" %ld %ld %g %ld %ld\n", m_local_address(9), m_outer_factor(heap, 8, 3), m_outer_float(some_floats, 3, 0.5f), m_number("1205", 10), m_number("7071!", 8));
    int few[8] = {3, 4, 9, 4, 7, 4, 1, 0};
    printf("%d %d %d %d %d %d\n", m_if_body(few, 7, 4), m_if_calls(few, 7, 4), m_no_pointer(0), m_no_pointer(&a), m_search(few, 8, 4), m_search(few, 8, 1000));
    struct Point corner = {1.5f, -2.0f}, by = {0.25f, 8.0f};
    unsigned long word = 0;
    m_point_store(&word, 3.0f, -0.0f);
    by = m_point_sum(corner, by);
    printf("%g %g %g %lx %g\n", by.x, by.y, m_point_above(corner), word, m_point_wide(0x3F800000ul, 4.0f));
    printf("%g\n", m_float_calls(2.0f));
    unsigned long rests = 0;
    static const unsigned dividends[] = {0, 1, 6, 7, 9, 10, 11, 89, 90, 91, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFE, 0xFFFFFFFF, 0xFFFFFFFC, 4294967289u, 3000000000u};
    for (int i = 0; i < 17; i++) for (unsigned b = 1; b < 90; b += 11) {
        unsigned a = dividends[i];
        rests += (m_rest_of_ten(a, b) == a % 10 % b) + (m_rest_of_three(a, b) == a % 3 % b) + (m_rest_of_seven(a, b) == a % 7 % b) + (m_rest_of_ninety(a, b) == a % 90 % b);
        rests = rests * 5 + m_rest_wrong_factor(a, b) + m_rest_wrong_divisor(a, b) * 3;
    }
    printf("%lx\n", rests);
    for (int i = 0; i < 9; i++) printf("%ld %ld %ld ", m_condition_twice(i, 4, 100, 200), condition_late(i % 3, i / 3, 10, 20), condition_float(i % 3 == 1 ? nan : i, 4, 7, 8));
    Kept kept = {0, 5};
    printf("%ld ", m_pass_on(&kept, 3));
    printf("%ld\n", m_pass_on(&kept, 4));
    uint8_t left[4] = {0}, right[8] = {0}; uint16_t half[2] = {0, 0x8001}; int narrow_ones[7] = {0};
    for (int i = 0; i < 256; i++) for (int j = 0; j < 256; j++) {
        left[3] = i; right[7] = j;
        int d = m_bytes_differ(left, right), b = m_bytes_below(left, right), l = m_levels_below((int8_t *)left, (int8_t *)right), m = m_byte_and_level(left, (int8_t *)right), w = m_byte_and_word(left, j * 256 + i % 7);
        narrow_ones[0] += d == (i != j ? 5 : 9); narrow_ones[1] += b == (i < j ? 5 : 9); narrow_ones[2] += l == ((int8_t)i < (int8_t)j ? 5 : 9); narrow_ones[3] += m; narrow_ones[4] += w;
    }
    for (unsigned long x = 0x7FF0; x < 0x8010; x++) narrow_ones[5] += m_halves_above(half, x | 0xABCD0000ul);
    for (unsigned i = 0; i < 9; i++) narrow_ones[6] = narrow_ones[6] * 2 + m_same_text("equal te", "equal tx", i);
    for (int i = 0; i < 7; i++) printf("%d ", narrow_ones[i]);
    printf("\n");
    Flags flags[2]; memset(flags, 0, sizeof flags);
    flags[0].seen = 1; flags[0].count = 77; flags[1].high = 1; flags[1].last = 1; flags[1].kind = 63;
    for (int i = 0; i < 2; i++) printf("%d%d%d ", m_flag(flags + i), m_flag_high(flags + i), m_flag_kept(flags + i));
    unsigned word_of[2]; memcpy(word_of, flags, 4);
    unsigned below = 0;
    printf("%d ", m_flag_store((const Flags *)flags, (unsigned *)&below)); printf("%d ", m_flag_store(flags + 1, &below));
    for (int i = 36; i < 43; i++) printf("%d", m_flag_register(1ul << i, 0, &below) + m_flag_register(0, 1ul << i, &below));
    printf(" %x ", below);
    for (int i = 27; i < 32; i++) printf("%d%d%d%d%d%d ", m_flag_level(1u << i), m_flag_level(-1 << i), flag_sign(1u << i), flag_sign(-1 << i), flag_beyond(1u << i), flag_beyond(~0u));
    for (int i = 5; i < 50; i++) printf("%d", flags_some(1ul << i));
    Node chain[4]; memset(chain, 0, sizeof chain);
    for (int i = 0; i < 4; i++) { chain[i].next = i < 3 ? chain + i + 1 : 0; chain[i].kind = i * 3; }
    const Node *third_of = m_turned_list(chain, 6);
    printf(" %ld %ld %d %d %d ", m_turned(""), m_turned("eleven more"), (int)(third_of - chain), m_turned_list(chain, 7) == 0, m_turned_list(chain, 0) == chain);
    int high_ones[5] = {900, 1, 2, 3, 4};
    printf("%d ", turned_outer(high_ones, 5, 4)); printf("%d\n", turned_outer(high_ones, 1, 0));
    hidden = 50;
    for (int i = 0; i < 8; i++) {
        int ends[8] = {10, 11, 12, 13, 14, 15, 16, 17};
        int got = m_same_ends(ends, 10 + i, i == 3 ? 15 : i == 5 ? 11 : 0);
        long longs[4] = {10, 11, 12, 13};
        long last = m_other_ends(longs, 10 + i, 9 + (i ^ 5));
        printf("%d %d %d %ld %ld ", got, ends[2], ends[4], last, longs[3]);
    }
    printf("\n");
    for (int i = 0; i < 6; i++) {
        long bits[6] = {0, 0x100, 0x1200, 0x7F0001, -65536, 0x10080};
        void *ask = (void *)left_over_bits;
        printf("%d %d %d ", m_asks_bool((asks_bool)ask, bits[i] & ~0xFEl), m_asks_byte((asks_byte)ask, bits[i]), m_asks_char((asks_char)ask, bits[i] + 3));
        printf("%d %d ", m_asks_word((asks_word)ask, bits[i]), m_asks_short((asks_short)ask, bits[i]));
        printf("%d %d\n", asks_and_reads((asks_byte)ask, bits[i]), asks_as_int((asks_char)ask, bits[i]));
    }
    for (int i = -2; i < 3; i++) printf("%lu %lu ", m_not_below((float)i, 0.5f), m_not_same(1000 + i, 1));
    printf("\n");
    unsigned char mixed[64];
    for (int i = 0; i < 64; i++) mixed[i] = i * 37 + (i >> 4);
    printf("%lx %lx %lx\n", m_many_constants(mixed, mixed + 64, 7), m_many_constants(mixed, mixed + 1, 7), m_many_constants(mixed, mixed, 7));
    return 0;
}
