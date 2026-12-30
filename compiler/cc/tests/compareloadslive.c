// A load compared in memory with a value in a register (the back end's
// State.compareLoads, tests/compareloads.c): the value's last reader is
// the comparison, which makes no code, so by the branch it was in no
// register any more and the compare read rax, whatever that held. Found
// in libpas's pas_min_heap add (pas_page_sharing_pool.c), where the old
// capacity was compared with itself and the assertion `new > old` failed
// in bmalloc's scavenger. The three names keep the callee-saved registers
// busy, so that both capacities live in the frame.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
struct heap { size_t size; long* inline_array[1]; long** outline_array; size_t outline_capacity; };
struct config { void* (*allocate)(size_t, const char*, int, void*); void (*deallocate)(void*, size_t, int, void*); void* arg; };
static long calls;
static void* take(size_t n, const char* name, int kind, void* arg) { calls += (long)n + name[0] + kind + (arg != 0); return malloc(n); }
static void give(void* p, size_t n, int kind, void* arg) { calls += (long)n * 3 + kind + (arg != 0); free(p); }
__attribute__((noinline)) static void fail(const char* file, const char* what, const char* who, int line) { printf("assertion of line %d (%s, %s, %s)\n", line, file, what, who); exit(1); }
static const char* volatile file_name = "compareloadslive.c"; static const char* volatile heap_name = "heap"; static const char* volatile who_name = "add";
#define CHECK(x) do { if (!(x)) fail(file, what, who, __LINE__); } while (0)
static inline long** slot(struct heap* h, size_t index, const char* file, const char* what, const char* who) { CHECK(index); index--; if (index < 1) return h->inline_array + index; index -= 1; CHECK(index < h->outline_capacity); return h->outline_array + index; }
// (The shape of libpas's pas_min_heap add: the new capacity, the larger
// of two values, is last read by the comparison with the old one, which
// is a load the branch compares in memory.)
__attribute__((noinline)) void add(struct heap* h, long* element, const struct config* c) {
    const char* file = file_name; const char* what = heap_name; const char* who = who_name;
    size_t size; size_t outline_capacity; size_t index;
    size = h->size; outline_capacity = h->outline_capacity;
    if (size >= 1 + outline_capacity) {
        long** fresh; size_t fresh_capacity;
        CHECK(size == 1 + outline_capacity);
        fresh_capacity = (size_t)4 > outline_capacity << 1 ? (size_t)4 : outline_capacity << 1;
        CHECK(fresh_capacity > outline_capacity);
        fresh = (long**)c->allocate(fresh_capacity * sizeof(long*), "heap/outline_array", 0, c->arg);
        CHECK(size < 1 + fresh_capacity);
        memset(fresh, 0, sizeof(long*) * fresh_capacity);
        memcpy(fresh, h->outline_array, (size - 1) * sizeof(long*));
        c->deallocate(h->outline_array, outline_capacity * sizeof(long*), 0, c->arg);
        outline_capacity = fresh_capacity;
        h->outline_array = fresh; h->outline_capacity = fresh_capacity;
    }
    index = ++size;
    CHECK(size <= 1 + outline_capacity);
    memset(slot(h, index, file, what, who), 0, sizeof(long*));
    h->size = size;
    while (index > 1) {
        size_t parent = index >> 1; long** mine = slot(h, index, file, what, who); long** theirs = slot(h, parent, file, what, who);
        if (*theirs && **theirs <= *element) break;
        *mine = *theirs; index = parent;
    }
    *slot(h, index, file, what, who) = element;
}
int main(void) {
    static long values[40]; struct heap h = { 0 }; struct config c = { take, give, &h };
    for (int i = 0; i < 40; i++) { values[i] = (i * 37) % 41; add(&h, &values[i], &c); }
    long sum = 0; for (size_t i = 1; i <= h.size; i++) sum = sum * 7 + **slot(&h, i, "main", "sum", "main");
    printf("%zu %zu %ld %ld\n", h.size, h.outline_capacity, sum, calls); return 0;
}
