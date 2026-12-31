/* A configuration of a thousand bytes passed by value through inlined
   calls, as libpas passes its heaps': the object is cleared and written
   whole, two of its fields are read. The clearing hid the object from
   the fast back end's passes (an instruction of the front end's own that
   got its address), every copy was built in full, and the places of the
   copies stayed in the frame: one allocation function of 77 kB with
   35 kB of stack. A recursion 9,000 deep has to fit in the usual 8 MB. */
#include <stdio.h>

struct page { unsigned long size, shift, payload; unsigned char kind, on; unsigned min; double part; };
struct heap {
    unsigned char active;
    struct page pages[16];
    int (*slow)(int);
    unsigned long limit;
};

static int slow(int x) { return x * 3 + 1; }

#define PAGE(n) { 4096ul << (n), 12 + (n), 4000ul << (n), (n), 1, 16, 0.5 + (n) }
#define HEAP ((struct heap){ .active = 1, .pages = { PAGE(0), PAGE(1), PAGE(2), PAGE(3), PAGE(4), PAGE(5), PAGE(6), PAGE(7) }, .slow = slow, .limit = 1000 })

static inline __attribute__((always_inline)) unsigned long page_size(struct heap h, int which) { return h.pages[2].size + (unsigned long)which; }
static inline __attribute__((always_inline)) unsigned long rounded(struct heap h, unsigned long n) { return (n + page_size(h, 1) - 1) / page_size(h, 0); }
static inline __attribute__((always_inline)) int choose(struct heap h, unsigned long n) { return rounded(h, n) > h.limit ? h.slow((int)n) : (int)rounded(h, n * 3); }

__attribute__((noinline)) int down(int depth, unsigned long n) {
    int here = choose(HEAP, n) + choose(HEAP, n * 5);
    if (depth == 0) return here;
    return down(depth - 1, n * 7 + 13) * 31 + here;
}

/* The same where the object is read by a place that is not known: it
   stays an object, cleared and written, and every field is right. */
__attribute__((noinline)) unsigned long any(int k) {
    struct heap h = HEAP;
    unsigned long sum = 0;
    for (int i = 0; i < 16; i++) sum = sum * 5 + h.pages[(i + k) & 15].size + h.pages[(i * k) & 15].min + h.pages[i].kind;
    return sum + h.active;
}

int main(void) {
    printf("%d\n", down(9000, 1));
    printf("%lu %lu\n", any(3), any(14));
    return 0;
}
