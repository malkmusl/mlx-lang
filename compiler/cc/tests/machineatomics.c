// Atomic changes in the fast back end's machine code (compiler/selfhost/
// backend/fx/x86/select.mlx): `lock add` and its kin where nobody wants
// what was there before, the flags of the change where only "is nothing
// left?" is asked, and xadd or a loop where the old value is wanted, asked
// for something else, or something stands between. The functions that begin
// with `m_` are looked at by tools/check_fx_select.sh too.
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#define APART __attribute__((noinline))
#define ORDER __ATOMIC_SEQ_CST

static int gone;
APART void drop(void) { gone++; }

// Nobody reads the old value.
APART void m_ref(uint32_t *refs) { __atomic_fetch_add(refs, 2, ORDER); }
APART void m_unref(int64_t *refs) { __atomic_fetch_sub(refs, 1, ORDER); }
APART void m_add_register(uint16_t *p, unsigned by) { __atomic_fetch_add(p, (uint16_t)by, ORDER); }
APART void m_set(uint8_t *p, uint8_t bits) { __atomic_fetch_or(p, bits, ORDER); }
APART void m_clear(uint32_t *p) { __atomic_fetch_and(p, ~0x10u, ORDER); }
APART void m_turn(uint64_t *p) { __atomic_fetch_xor(p, 0x80000000ul, ORDER); }
APART void m_add_far(uint64_t *p) { __atomic_fetch_add(p, 0x123456789ul, ORDER); }
APART void m_add_128(uint32_t *p) { __atomic_fetch_add(p, 128, ORDER); }
APART void sub_128(int8_t *p) { __atomic_fetch_sub(p, (int8_t)-128, ORDER); }
APART void not_and(uint32_t *p, uint32_t bits) { __atomic_fetch_nand(p, bits, ORDER); }
APART void m_element(uint32_t *p, long i) { __atomic_add_fetch(p + i + 3, 1, ORDER); }

// Whether nothing is left, and no more.
APART void m_deref(uint32_t *refs) { if (__atomic_fetch_sub(refs, 2, ORDER) == 2) drop(); }
APART void m_deref_new(int32_t *refs) { if (__atomic_sub_fetch(refs, 1, ORDER) == 0) drop(); }
APART void m_deref_plain(int64_t *refs) { if (!__atomic_sub_fetch(refs, 1, ORDER)) drop(); }
APART int m_deref_kept(uint16_t *refs) { return __atomic_fetch_sub(refs, 1, ORDER) != 1; }
APART long m_choose(int8_t *refs, long a, long b) { return __atomic_fetch_add(refs, 1, ORDER) == -1 ? a : b; }
APART int m_deref_register(uint32_t *refs, uint32_t by) { return __atomic_fetch_sub(refs, by, ORDER) == 1; }
APART void m_ref_unref(uint32_t *refs) { __atomic_fetch_add(refs, 2, ORDER); if (__atomic_fetch_add(refs, -2u, ORDER) == 2) drop(); }

// Something else is asked, or something stands between.
APART void m_other_constant(uint32_t *refs) { if (__atomic_fetch_sub(refs, 2, ORDER) == 3) drop(); }
APART void m_old_zero(uint32_t *refs) { if (__atomic_fetch_add(refs, 1, ORDER) == 0) drop(); }
APART int m_wraps(uint8_t *refs) { return __atomic_fetch_add(refs, 1, ORDER) == 255; }
APART int never(uint8_t *refs) { return __atomic_fetch_sub(refs, 1, ORDER) == 257; }
APART int never_signed(int8_t *refs) { return __atomic_fetch_sub(refs, (int8_t)129, ORDER) == 129; }
APART int m_wide_compare(uint32_t *refs) { return (uint64_t)__atomic_fetch_sub(refs, 1, ORDER) + 0xFFFFFFFFul == 0x100000000ul; }
APART void m_below(int32_t *refs) { if (__atomic_sub_fetch(refs, 1, ORDER) < 0) drop(); }
APART int m_asked_twice(uint32_t *refs) { uint32_t old = __atomic_fetch_sub(refs, 1, ORDER); return old == 1 ? 7 : old; }
APART int m_store_after(uint32_t *refs, int *done) { uint32_t old = __atomic_fetch_sub(refs, 1, ORDER); *done = 4; return old == 1 ? 7 : 9; }
APART int m_load_after(uint32_t *refs, const uint32_t *other) { uint32_t old = __atomic_fetch_sub(refs, 1, ORDER), left = *other; return old == 1 ? left + 7 : left; }
APART int m_load_before(uint32_t *refs, const uint32_t *other) { uint32_t before = *other; return __atomic_fetch_sub(refs, 1, ORDER) == 1 ? before + 7 : before; }
APART int m_divide_after(uint32_t *refs, int a, int b) { uint32_t old = __atomic_fetch_sub(refs, 1, ORDER); int q = a / b; return old == 1 ? q : q + 1; }
APART int m_later(uint32_t *refs, int way) { uint32_t old = __atomic_fetch_sub(refs, 1, ORDER); if (way) drop(); return old == 1; }

// The old value itself, of every width.
APART uint32_t m_old(uint32_t *p) { return __atomic_fetch_add(p, 0xFFFFFFFEu, ORDER); }
APART uint64_t m_old_widened(uint32_t *p) { return __atomic_fetch_sub(p, 1, ORDER); }
APART int64_t old_signed(int32_t *p) { return __atomic_fetch_sub(p, 3, ORDER); }
APART int64_t old_byte(int8_t *p) { return __atomic_fetch_add(p, 100, ORDER); }
APART uint64_t old_half(uint16_t *p, uint64_t by) { return __atomic_fetch_sub(p, (uint16_t)by, ORDER); }
APART uint64_t old_word(uint64_t *p, uint64_t by) { return __atomic_fetch_sub(p, by, ORDER); }
APART uint64_t m_exchange(uint32_t *p) { return __atomic_exchange_n(p, 0x80000001u, ORDER); }
APART int64_t exchange_signed(int32_t *p, int32_t by) { return __atomic_exchange_n(p, by, ORDER); }
APART uint64_t old_and(uint32_t *p) { return __atomic_fetch_and(p, 0xF0F0F0F0u, ORDER); }
APART int64_t old_or(int32_t *p) { return __atomic_fetch_or(p, 5, ORDER); }
APART int old_byte_narrow(int8_t *p) { return __atomic_fetch_xor(p, 0x55, ORDER) * 3; }
APART uint32_t m_in_loop(uint32_t *p, int n) { uint32_t s = 0; for (int i = 0; i < n; i++) s += __atomic_fetch_add(p, 3, ORDER); return s; }
APART uint32_t loop_only(uint32_t *p, int n) { do __atomic_fetch_add(p, 3, ORDER); while (--n); return *p; }
APART int on_the_stack(int n) { int left = n; drop(); while (__atomic_sub_fetch(&left, 1, ORDER)) gone += 2; return left + gone; }

// A mask of more than 32 bits over a value whose upper bits nobody else
// reads: the mask is what is changed in place, the value is read as far as
// the mask goes.
typedef struct { uint64_t a, b; } Two;
APART Two two_words(uint64_t x) { Two t = {x * 3, x * 0x9E3779B97F4A7C15ul}; return t; }
APART uint64_t m_long_mask(uint64_t x, uint32_t least) {
    Two t = two_words(x);
    uint64_t kept = t.b & 0xFFFFFFFFFFul;
    if ((uint32_t)t.b < least) kept += (uint32_t)t.b * 5u;
    return kept;
}
APART uint64_t long_mask_sum(uint64_t x, uint64_t y, uint32_t *low) { uint64_t s = x + y; *low = s; return s & 0x3FFFFFFFFFFul; }
APART uint64_t long_mask_holes(const uint64_t *p, uint32_t *low) { uint64_t s = *p; *low = s + 1; return s & 0xF0F0F0F0F0ul; }
APART int long_mask_asked(uint64_t x, uint64_t y, uint32_t *low) { uint64_t s = x - y; *low = s; return (s & 0x7000000000ul) != 0; }

int main(void) {
    uint32_t words[8] = {5, 2, 0xFFFFFFFF, 0, 1, 3, 0x7FFFFFFF, 0x80000000};
    int64_t longs[4] = {1, 0, -5, 0x100000001l};
    uint16_t halves[4] = {1, 0, 0xFFFF, 0x8000};
    int8_t bytes[4] = {-1, 0, 1, -128};
    for (int i = 0; i < 8; i++) { m_ref(words + i); m_add_128(words + i); m_clear(words + i); not_and(words + i, 0xF7FFFFFF + i); m_element(words, i % 5); }
    for (int i = 0; i < 4; i++) { m_unref(longs + i); m_add_register(halves + i, 0x1FFFF - i); m_set((uint8_t *)bytes + i, 0x41 << (i & 1)); m_turn((uint64_t *)longs + i); m_add_far((uint64_t *)longs + i); sub_128(bytes + i); }
    for (int i = 0; i < 8; i++) printf("%x ", words[i]);
    for (int i = 0; i < 4; i++) printf("%lx %x %d ", longs[i], halves[i], bytes[i]);
    printf("\n");
    for (int start = -4; start < 5; start++) {
        uint32_t w = start; int32_t s = start; int64_t l = start; uint16_t h = start; int8_t b = start; uint8_t u = start;
        gone = 0; m_deref(&w); printf("%d", gone);
        gone = 0; m_deref_new(&s); printf("%d", gone);
        gone = 0; m_deref_plain(&l); printf("%d", gone);
        printf("%d", m_deref_kept(&h));
        printf("%ld", m_choose(&b, 4, 6));
        printf("%d", m_deref_register(&w, start + 1));
        w = start; gone = 0; m_ref_unref(&w); printf("%d", gone);
        gone = 0; m_other_constant(&w); printf("%d", gone);
        gone = 0; w = start; m_old_zero(&w); printf("%d", gone);
        printf("%d%d", m_wraps(&u), never(&u));
        printf("%d", never_signed(&b));
        w = start; printf("%d", m_wide_compare(&w));
        gone = 0; m_below(&s); printf("%d ", gone);
        int done = 0; uint32_t other = 11;
        w = start; printf("%d ", m_asked_twice(&w));
        w = start; printf("%d ", m_store_after(&w, &done));
        w = start; printf("%d ", m_load_after(&w, &other));
        w = start; printf("%d ", m_load_after(&w, &w));
        w = start; printf("%d ", m_load_before(&w, &w));
        w = start; printf("%d ", m_divide_after(&w, 100, 7));
        w = start; printf("%d", m_later(&w, start & 1));
        w = start; printf("%d %d: ", m_later(&w, 0), done);
        printf("%x %d %ld %x %d %x\n", w, s, l, h, b, u);
    }
    uint32_t w = 1; int32_t s = 1; uint64_t l = 1; uint16_t h = 1; int8_t b = 100;
    printf("%x ", m_old(&w)); printf("%lx ", m_old_widened(&w)); printf("%lx ", m_old_widened(&w));
    printf("%ld ", old_signed(&s)); printf("%ld ", old_signed(&s)); printf("%ld ", old_byte(&b)); printf("%ld ", old_byte(&b));
    printf("%lx ", old_half(&h, 0x12345678)); printf("%lx ", old_half(&h, 1)); printf("%lx ", old_word(&l, 2)); printf("%lx\n", old_word(&l, 0x123456789));
    printf("%lx ", m_exchange(&w)); printf("%lx ", m_exchange(&w)); printf("%ld ", exchange_signed(&s, -7)); printf("%ld ", exchange_signed(&s, 7));
    printf("%lx ", old_and(&w)); s = -8; printf("%ld ", old_or(&s)); printf("%d ", old_byte_narrow(&b)); printf("%d ", old_byte_narrow(&b));
    printf("%x ", m_in_loop(&w, 9)); printf("%x ", loop_only(&w, 5)); gone = 0; printf("%d ", on_the_stack(6));
    printf("%x %d %lx %x %d\n", w, s, l, h, b);
    uint32_t low = 0; uint64_t far = 0xFEDCBA9876543210ul;
    for (uint64_t x = 1; x < 1ul << 60; x = x * 1021 + 7) {
        printf("%lx ", m_long_mask(x, 0x80000000u)); printf("%lx ", long_mask_sum(x, far, &low)); printf("%x ", low);
        printf("%d%x ", long_mask_asked(x, far, &low), low);
    }
    printf("%lx ", long_mask_holes(&far, &low));
    printf("%x\n", low);
    return 0;
}
