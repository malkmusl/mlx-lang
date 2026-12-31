// The conservative collector's rule through the fast back end: while an
// object is still used, a word that points into it stands in a
// callee-saved register or in the frame at every call. The object's
// address is known to nothing else (`hidden` is its complement); pointers
// that wander (strength reduction), biased indices, end pointers and
// sums taken apart must not be all that is left of it.
#include <stdio.h>
#include <stdlib.h>
typedef unsigned long u64;
typedef struct Item { long a; int b; char c[12]; } Item;
typedef struct Cell { u64 head; long n; long data[64]; Item items[16]; struct Cell* next; } Cell;
static u64 hidden;
static char* top;
static int lost[16], which;
__attribute__((noinline)) static void scrub(void) {
    volatile char b[4096];
    for (int i = 0; i < 4096; i++) b[i] = 0;
}
__attribute__((noinline)) static Cell* make(long n) {
    // (Room round the object: a pointer beside it is not one into it.)
    char* room = malloc(3 * sizeof(Cell));
    Cell* c = (Cell*)(room + sizeof(Cell));
    c->head = 0x77;
    c->n = n;
    for (int i = 0; i < 64; i++) c->data[i] = i * 3;
    for (int i = 0; i < 16; i++) { c->items[i].a = i; c->items[i].b = i * 5; for (int k = 0; k < 12; k++) c->items[i].c[k] = (char)(i + k); }
    c->next = 0;
    hidden = ~(u64)c;
    return c;
}
static int into(u64 word) { return word - ~hidden < sizeof(Cell); }
__attribute__((noinline)) static long collect(long x) {
    u64 regs[5];
    int found = 0;
    __asm__ volatile("movq %%rbx,%0" : "=m"(regs[0]));
    __asm__ volatile("movq %%r12,%0" : "=m"(regs[1]));
    __asm__ volatile("movq %%r13,%0" : "=m"(regs[2]));
    __asm__ volatile("movq %%r14,%0" : "=m"(regs[3]));
    __asm__ volatile("movq %%r15,%0" : "=m"(regs[4]));
    for (int i = 0; i < 5; i++) found |= into(regs[i]);
    // (From where a frame keeps the registers it saves on.)
    for (char* p = (char*)__builtin_frame_address(0) - 40; p < top; p += 8) found |= into(*(u64*)p);
    if (!found) lost[which]++;
    return x;
}
#define F __attribute__((noinline)) static long
F byIndex(long n) { Cell* c = make(n); scrub(); long s = 0; for (long i = 0; i < c->n; i++) s += collect(c->data[i]); return s; }
F byPointer(long n) { Cell* c = make(n); scrub(); long *p = c->data, *e = p + n, s = 0; while (p != e) { s += collect(*p); p++; } return s + (long)c->head; }
F bothEnds(long n) { Cell* c = make(n); scrub(); long s = 0; for (int i = 0; i < (int)n; i++) { c->data[i] += collect(1); s ^= c->data[63 - i]; } return s; }
F straight(long n) { Cell* c = make(n); scrub(); long s = collect(2); s += c->data[n]; collect(3); s += c->data[n + 1]; collect(4); return s + c->data[n + 2]; }
F narrow(long n) { Cell* c = make(n); scrub(); unsigned char* b = (unsigned char*)c->data; long s = 0; for (unsigned i = 0; i < (unsigned)n * 8; i += 8) s += collect(b[i]); return s; }
F biased(long n) { Cell* c = make(n); scrub(); long s = 0; for (long i = 1000; i < 1000 + n; i++) s = s * 3 + collect(c->data[i - 1000]); return s; }
F down(long n) { Cell* c = make(n); scrub(); long s = 0; for (long i = n; i-- > 0;) s = s * 3 + collect(c->data[i]); return s; }
F records(long n) { Cell* c = make(n); scrub(); long s = 0; for (int i = 0; i < 16; i++) { s += c->items[i].a * collect(i); s ^= c->items[i].b; s += c->items[i].c[i & 7]; } return s + c->n; }
F rows(long n) { Cell* c = make(n); scrub(); long s = 0; for (int i = 0; i < 8; i++) for (int k = 0; k < 8; k++) { s = s * 5 + c->data[i * 8 + k]; collect(s); } return s; }
F byEnd(long n) { Cell* c = make(n); scrub(); long s = 0; for (long i = -n; i != 0; i++) { s = s * 3 + c->data[n + i]; collect(i); s ^= c->data[n + i]; } return s; }
F stride(long n) { Cell* c = make(n); scrub(); long s = 0; for (long i = 5; i < 64; i += 7) { s = s * 3 + c->data[i - 5] + c->data[i] - c->data[i - 3]; collect(i); } return s; }
F many(long n) { Cell* c = make(n); scrub(); long a = 1, b = 2, d = 3, e = 4, f = 5, g = 6, s = 0; for (long i = 0; i < n; i++) { a += b ^ i; b += d; d ^= e; e += f; f ^= g; g += collect(a); s += c->data[i] ^ a; } return s + a + b + d + e + f + g; }
int main(void) {
    top = (char*)__builtin_frame_address(0);
    long (*fs[])(long) = { byIndex, byPointer, bothEnds, straight, narrow, biased, down, records, rows, byEnd, stride, many };
    for (which = 0; which < 12; which++) {
        long r = fs[which](20);
        printf("%d: %ld, lost %d\n", which, r, lost[which]);
    }
    return 0;
}
