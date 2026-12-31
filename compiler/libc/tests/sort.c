// qsort, qsort_r and bsearch: every element size from 1 to 80 bytes, counts
// around the runs and the room on the stack, arrays random, sorted, reversed,
// of few values, and off their alignment. The result is in order, stable
// (qsort says so of glibc's too), a permutation of what was there, and nothing
// beside the array is touched. A comparison that contradicts itself must
// neither hang nor leave the array; one may sort in turn; what it is given is
// aligned as the array is; and without memory it still sorts, errno untouched.
#define _GNU_SOURCE
#include <errno.h>
#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>

static uint64_t state = 88172645463325252ull;
static uint64_t next(void) { state ^= state << 13; state ^= state >> 7; state ^= state << 17; return state; }
static int failures, checks, calls;
// (Of mlxlibc alone: glibc's merges look at each pair again.)
extern size_t mlxlibc_version(void) __attribute__((weak));
#define CHECK(what, ...) do { checks++; if (!(what)) { failures++; if (failures < 20) printf("FAIL " __VA_ARGS__); } } while (0)

// An element: its key in the first byte (or two), its place in the rest.
static size_t keyBytes = 1;
static int order(const void *a, const void *b) { calls++; return memcmp(a, b, keyBytes); }
// (Of elements an instruction for aligned ones may read: __m128, __int128.)
static size_t alignment;
static int alignedOrder(const void *a, const void *b) { if (((uintptr_t)a | (uintptr_t)b) & (alignment - 1)) calls++; return memcmp(a, b, 1); }
static char token;
static int orderWith(const void *a, const void *b, void *argument) { calls++; if (argument != &token) abort(); return -memcmp(a, b, keyBytes); }
static int nonsense(const void *a, const void *b) { (void)a; (void)b; calls++; return (int)(next() % 3) - 1; }
static int ints(const void *a, const void *b) { int x = *(const int *)a, y = *(const int *)b; return (x > y) - (x < y); }
static int extremes(const void *a, const void *b) { int o = ints(a, b); return o < 0 ? INT_MIN : o > 0 ? INT_MAX : 0; }
static int nested(const void *a, const void *b) { int t[9] = { 5, 3, 9, 1, 2, 8, 7, 4, 6 }; qsort(t, 9, sizeof *t, ints); if (t[0] != 1 || t[8] != 9) failures++; return ints(a, b); }

static void array(size_t count, size_t size, int shape, int offset, int with) {
    size_t bytes = count * size;
    unsigned char *room = malloc(bytes + 64 + 64), *a = room + 32 + offset, *copy = malloc(bytes + 1);
    memset(room, 0xA5, bytes + 128);
    for (size_t i = 0; i < count; i++) {
        unsigned char *e = a + i * size;
        for (size_t k = 0; k < size; k++) e[k] = (unsigned char)(i >> (8 * (k & 3)));
        unsigned v = shape == 0 ? (unsigned)next() : shape == 1 ? (unsigned)(i * 255 / (count + 1)) : shape == 2 ? (unsigned)((count - i) * 255 / (count + 1)) : (unsigned)(next() % 3);
        e[0] = (unsigned char)v;
        if (size >= 8) { e[1] = (unsigned char)i; e[2] = (unsigned char)(i >> 8); e[3] = (unsigned char)(i >> 16); }
    }
    memcpy(copy, a, bytes);
    keyBytes = 1; calls = 0;
    if (with) qsort_r(a, count, size, orderWith, &token); else qsort(a, count, size, order);
    int bad = 0;
    long seen[256] = { 0 };
    for (size_t i = 0; i < count; i++) {
        seen[a[i * size]]++; seen[copy[i * size]]--;
        if (i == 0) continue;
        int o = memcmp(a + (i - 1) * size, a + i * size, 1) * (with ? -1 : 1);
        if (o > 0) bad = 1;
        // Equal keys keep their order.
        if (o == 0 && size >= 8) { unsigned p = a[(i - 1) * size + 1] | a[(i - 1) * size + 2] << 8 | a[(i - 1) * size + 3] << 16, q = a[i * size + 1] | a[i * size + 2] << 8 | a[i * size + 3] << 16; if (p >= q) bad = 2; }
        // The element came whole.
        if (size >= 8) { unsigned p = a[i * size + 1] | a[i * size + 2] << 8 | a[i * size + 3] << 16; if (p >= count || memcmp(copy + p * size, a + i * size, size)) bad = 3; }
    }
    for (int k = 0; k < 256; k++) if (seen[k]) bad = 4;
    CHECK(!bad, "%zu elements of %zu bytes, shape %d, offset %d: %s\n", count, size, shape, offset, bad == 1 ? "not in order" : bad == 2 ? "equal ones changed places" : bad == 3 ? "an element is torn" : "not the same elements");
    for (size_t i = 0; i < (size_t)(32 + offset); i++) if (room[i] != 0xA5) bad = 5;
    for (size_t i = 32 + offset + bytes; i < bytes + 128; i++) if (room[i] != 0xA5) bad = 5;
    CHECK(bad != 5, "%zu elements of %zu bytes: written beside the array\n", count, size);
    if (mlxlibc_version && shape == 1 && !with) CHECK(calls <= (int)count * 2 + 16, "%zu sorted elements took %d comparisons\n", count, calls);
    // Whatever the comparison says: it ends, and every element is still there.
    qsort(a, count, size, nonsense);
    memset(seen, 0, sizeof seen);
    for (size_t i = 0; i < count; i++) { seen[a[i * size]]++; seen[copy[i * size]]--; }
    bad = 0;
    for (int k = 0; k < 256; k++) if (seen[k]) bad = 1;
    CHECK(!bad, "%zu elements of %zu bytes: a comparison without sense loses some\n", count, size);
    free(room); free(copy);
}

// (By a pointer: glibc's header has a bsearch of its own that gcc would take.)
static void *(*volatile search)(const void *, const void *, size_t, size_t, int (*)(const void *, const void *)) = bsearch;
static void searches(void) {
    static int a[1000];
    for (int i = 0; i < 1000; i++) a[i] = i * 3;
    for (int n = 0; n < 1000; n += n < 20 ? 1 : 97) for (int k = -2; k < 3 * n + 3; k++) {
        int *found = search(&k, a, (size_t)n, sizeof *a, ints);
        CHECK(k >= 0 && k % 3 == 0 && k / 3 < n ? found == &a[k / 3] : !found, "bsearch of %d in %d\n", k, n);
    }
}

int main(void) {
    static const size_t counts[] = { 0, 1, 2, 3, 5, 6, 7, 8, 12, 13, 14, 25, 31, 60, 63, 64, 65, 127, 128, 170, 250, 254, 255, 256, 257, 1000, 3001 };
    for (size_t size = 1; size <= 80; size++) for (unsigned c = 0; c < sizeof counts / sizeof *counts; c++) for (int shape = 0; shape < 4; shape++) array(counts[c], size, shape, (int)(next() % 9), shape == 3 && c % 2);
    array(100000, 4, 0, 0, 0); array(100000, 32, 3, 0, 0); array(50000, 48, 3, 0, 0);
    searches();
    int t[50];
    for (int i = 0; i < 50; i++) t[i] = (int)(next() % 100);
    qsort(t, 50, sizeof *t, nested);
    for (int i = 1; i < 50; i++) CHECK(t[i - 1] <= t[i], "a sort whose comparison sorts\n");
    // An element is where its type may be, in the room as in the array.
    for (size_t size = 16; size <= 128; size *= 2) for (size_t count = 2; count < 400; count += 1 + count / 3) {
        unsigned char *a = aligned_alloc(128, (count * size + 127) & ~(size_t)127);
        for (size_t i = 0; i < count * size; i++) a[i] = (unsigned char)next();
        alignment = size; calls = 0;
        qsort(a, count, size, alignedOrder);
        CHECK(calls == 0, "%zu elements of %zu bytes: %d comparisons of one off its alignment\n", count, size, calls);
        free(a);
    }
    // The answers furthest from 0 are answers too.
    int u[64];
    for (int i = 0; i < 64; i++) u[i] = (int)(next() % 100);
    qsort(u, 64, sizeof *u, extremes);
    for (int i = 1; i < 64; i++) CHECK(u[i - 1] <= u[i], "a comparison that answers INT_MIN and INT_MAX\n");
    // The room's neighbours: every other block of each size is free for it.
    enum { SIZES = 40, EACH = 32 };
    static unsigned char *blocks[SIZES][EACH];
    for (int i = 0; i < SIZES; i++) for (int k = 0; k < EACH; k++) memset(blocks[i][k] = malloc((size_t)(i + 1) * 256), 0x5A, (size_t)(i + 1) * 256);
    for (int i = 0; i < SIZES; i++) for (int k = 1; k < EACH; k += 2) free(blocks[i][k]);
    for (size_t count = 40; count < 2400; count += 59) for (size_t size = 4; size <= 40; size += 4) if (count * size < 19000) array(count, size, 0, 0, 0);
    for (int i = 0; i < SIZES; i++) for (int k = 0; k < EACH; k += 2) {
        int bad = 0;
        for (int b = 0; b < (i + 1) * 256; b++) bad |= blocks[i][k][b] != 0x5A;
        CHECK(!bad, "written beside the room (a block of %d bytes)\n", (i + 1) * 256);
        free(blocks[i][k]);
    }
    // No memory for the room: sorted in place all the same.
    size_t many = 24u << 20;
    int *large = malloc(many * sizeof *large);
    if (large) {
        for (size_t i = 0; i < many; i++) large[i] = (int)next();
        struct rlimit limit;
        getrlimit(RLIMIT_AS, &limit);
        struct rlimit tight = { 1 << 20, limit.rlim_max };
        size_t part = 300000;
        static void *hold[60000]; int held = 0;
        setrlimit(RLIMIT_AS, &tight);
        for (size_t size = part * 2; size >= 1024; size -= size / 16) while (held < 60000 && (hold[held] = malloc(size))) held++;
        errno = 77;
        qsort(large, part, sizeof *large, ints);
        int then = errno, bad = 0;
        // (Of a few hundred elements, in the rest of it: every start of a heap.)
        for (size_t count = 520; count < 1020; count++) qsort(large + part + (count - 520) * 1024, count, sizeof *large, ints);
        setrlimit(RLIMIT_AS, &limit);
        while (held > 0) free(hold[--held]);
        CHECK(then == 77, "without memory: errno is %d\n", then);
        for (size_t i = 1; i < part; i++) bad |= large[i - 1] > large[i];
        for (size_t count = 520; count < 1020; count++) for (size_t i = 1; i < count; i++) bad |= large[part + (count - 520) * 1024 + i - 1] > large[part + (count - 520) * 1024 + i];
        CHECK(!bad, "without memory: not in order\n");
        free(large);
    }
    if (failures) { printf("%d of %d failed\n", failures, checks); return 1; }
    printf("ok   sort: %d checks\n", checks);
}
