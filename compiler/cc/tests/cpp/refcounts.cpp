// Reference counts and other updates of memory: an atomic add or sub of a
// constant whose old value is unread (a locked add), compared with the
// constant that makes the count 0 by the branch right after (a deref: a
// locked add and a jump on its ZF), at 4 and 8 bytes, signed and
// unsigned; `*p = *p op c` through a pointer (one instruction on
// memory); masks and extensions of values whose top bits are known 0.
#include <atomic>
#include <cstdio>

struct Counted {
    std::atomic<int> count { 3 };
    std::atomic<unsigned> unsignedCount { 3 };
    std::atomic<long> wide { 3 };
    std::atomic<unsigned long> unsignedWide { 3 };
    int plain = 10;
    unsigned short bits = 0x1f5;
};

static int hits[8];

__attribute__((noinline)) static void derefInt(Counted* c) { if (c->count.fetch_sub(1) == 1) hits[0]++; }
__attribute__((noinline)) static void derefUnsigned(Counted* c) { if (c->unsignedCount.fetch_sub(1) == 1) hits[1]++; }
__attribute__((noinline)) static void derefWide(Counted* c) { if (c->wide.fetch_sub(1) == 1) hits[2]++; else hits[3]++; }
__attribute__((noinline)) static void derefByAdd(Counted* c) { if (c->unsignedWide.fetch_add(-1UL) == 1) hits[4]++; }
__attribute__((noinline)) static void notMinusOne(Counted* c) { if (c->count.fetch_add(1) != -1) hits[5]++; }
__attribute__((noinline)) static void derefTwo(Counted* c, Counted* other) { if (c->count.fetch_sub(2) == 2) { hits[6]++; other->count.fetch_add(5); } }
__attribute__((noinline)) static bool lastRef(Counted* c) { return c->count.fetch_sub(1) == 1; }
__attribute__((noinline)) static void ref(Counted* c) { c->count.fetch_add(1); c->wide.fetch_add(100000); c->unsignedCount.fetch_sub(7); }

__attribute__((noinline)) static void bump(Counted* c, int n)
{
    for (int i = 0; i < n; i++) {
        c->plain += 3;
        c->plain -= 1;
        c->plain ^= 0x40;
        c->plain |= 0x100;
        c->plain &= 0x7fff;
    }
}

__attribute__((noinline)) static unsigned masked(Counted* c, unsigned char flag)
{
    unsigned char low = (unsigned char)(c->bits & 0xfe);
    unsigned char both = (unsigned char)(low & 0xfd);
    unsigned once = (unsigned)(flag & 1) & 1;
    unsigned shifted = (unsigned)((c->bits >> 2) & 0x7fffffff) & 0x7fffffff;
    return both * 1000000u + once * 100000u + shifted;
}

int main()
{
    Counted a, b;
    for (int i = 0; i < 6; i++) {
        derefInt(&a);
        derefUnsigned(&a);
        derefWide(&a);
        derefByAdd(&a);
        notMinusOne(&b);
        derefTwo(&b, &a);
    }
    for (int i = 0; i < 8; i++) printf("%d ", hits[i]);
    printf("\n%d %u %ld %lu %d\n", a.count.load(), a.unsignedCount.load(), a.wide.load(), a.unsignedWide.load(), b.count.load());
    Counted c;
    ref(&c);
    printf("ref %d %u %ld\n", c.count.load(), c.unsignedCount.load(), c.wide.load());
    int last = 0;
    for (int i = 0; i < 6; i++) last = last * 10 + (lastRef(&c) ? 1 : 0);
    printf("last %d %d\n", last, c.count.load());
    bump(&c, 5);
    printf("plain %d\n", c.plain);
    printf("masked %u %u\n", masked(&c, 3), masked(&c, 0xfe));
    return 0;
}
