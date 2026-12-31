// The C library's functions of memory with sizes the compiler knows,
// their results used, places that overlap, literals and constant tables
// (the fast back end makes loads, stores and numbers of them,
// passes/libcalls.mlx; the same is printed either way).
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <stdint.h>

typedef struct { int a; char b[9]; short c; } Small;

static const unsigned char table[16] = { 3, 1, 4, 1, 5, 9, 2, 6, 5, 3, 5, 8, 9, 7, 9, 3 };
static const char *const words[3] = { "one", "three", "" };
static unsigned char place[128];

__attribute__((noinline)) static void show(const unsigned char *p, int n) {
    unsigned h = 0;
    for (int i = 0; i < n; i++) h = h * 31 + p[i];
    printf(" %08x", h);
}

#define COPIES(n) do { \
    for (int i = 0; i < 128; i++) place[i] = (unsigned char)(i * 7 + n); \
    unsigned char *r = memcpy(place + 64, place + 1, n); r[0] ^= 1; show(place, 128); \
    r = memmove(place + 3, place, n); r[0] ^= 2; show(place, 128); \
    r = memmove(place, place + 5, n); r[0] ^= 3; show(place, 128); \
    r = memset(place + 9, 0, n); r[0] ^= 4; show(place, 128); \
    r = memset(place + 11, 0x1c3, n); r[0] ^= 5; show(place, 128); \
    r = memset(place + 13, seed + n, n); r[0] ^= 6; show(place, 128); \
    memcpy(place + 40, place + 80, n); \
    printf(" %d", memcmp(place + 40, place + 80, n) == 0); place[40 + n - 1] ^= 128; \
    printf("%d", memcmp(place + 40, place + 80, n) != 0); place[40 + n - 1] ^= 128; place[40] += 1; \
    printf("%d%d", !memcmp(place + 40, place + 80, n), memcmp(place + 40, place + 80, n) > 0); \
    printf(" %d\n", n); } while (0)

__attribute__((noinline)) static double bits(uint64_t x) { double d; memcpy(&d, &x, sizeof d); return d; }
__attribute__((noinline)) static uint32_t three(const void *p) { uint32_t x = 0; memcpy(&x, p, 3); return x; }
__attribute__((noinline)) static int sum(Small s) { Small t; memcpy(&t, &s, sizeof t); t.b[3] = 1; return t.a + t.b[3] + t.b[4] + t.c + s.b[3]; }
__attribute__((noinline)) static int is(const char *s) { return memcmp(s, "GET ", 4) == 0 ? 1 : memcmp(s, "POST /", 6) == 0 ? 2 : !memcmp(s, table, 5) ? 3 : 0; }
__attribute__((noinline)) static size_t lengths(int i) { return strlen("a literal") + strlen("") + strlen("cut\0off") + strlen(words[i]) + strlen(&"tail"[1]); }
__attribute__((noinline)) static int kept(char *s) { char c = s[0]; size_t n = strlen(s); return c + s[0] + (int)n + strcmp(s, "abd"); }
__attribute__((noinline)) static int tables(int i) { return table[5] * 100 + table[i] + words[1][2]; }
__attribute__((noinline)) static void ends(int *p) { if (!p) { printf("no place\n"); exit(7); } printf("%d\n", *p); }

int main(void) {
    volatile int forty = 40;
    int seed = forty;
    COPIES(1); COPIES(2); COPIES(3); COPIES(4); COPIES(5); COPIES(6); COPIES(7); COPIES(8); COPIES(9);
    COPIES(12); COPIES(15); COPIES(16); COPIES(17); COPIES(23); COPIES(24); COPIES(31); COPIES(32); COPIES(33); COPIES(40);
    memcpy(place, place + 1, 0); memmove(place, place + 1, 0); memset(place, 1, 0); printf("%d\n", memcmp(place, place + 1, 0));
    printf("%g %g %x\n", bits(0x3ff8000000000000), bits(0xc059000000000000), three("abc"));
    Small s = { 5, "xy", 9 };
    printf("%d\n", sum(s));
    printf("%d %d %d %d\n", is("GET /"), is("POST /x"), is((const char *)table), is("PUT /xxx"));
    printf("%zu %zu %zu\n", lengths(0), lengths(1), lengths(2));
    char text[8] = "abc";
    printf("%d\n", kept(text));
    printf("%d %d\n", tables(0), tables(15));
    char *grown = malloc(300);
    memset(grown, 0, 300); grown[299] = 5; memcpy(grown + 1, grown + 200, 100);
    printf("%d %d\n", grown[100], grown[99]);
    ends(&seed); ends(0);
    return 0;
}
