/* A struct made of a value narrower than its half and padding (a bool
   and an int), passed by value as one word: the word is composed in
   registers (region_loads.composeHalves), not loaded from the narrower
   stores. */
#include <stdio.h>
#include <stdbool.h>
struct R { bool ok; int code; };
struct Q { char a; short b; char c; int d; };
__attribute__((noinline)) int use(struct R r) { return r.ok * 1000 + r.code; }
__attribute__((noinline)) int useq(struct Q q) { return q.a + q.b * 10 + q.c * 100 + q.d * 1000; }
static inline struct R make(bool ok, int code) { struct R r = { ok, code }; return r; }
int main(int argc, char** argv) {
    printf("%d %d %d\n", use(make(true, 0)), use(make(false, 7)), use(make(argc > 0, -3)));
    struct Q q = { 1, 2, 3, 4 };
    printf("%d\n", useq(q));
    return 0;
}
