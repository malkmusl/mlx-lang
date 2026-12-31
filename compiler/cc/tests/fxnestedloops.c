// Loops within loops whose next value is the inner loop's own counter:
// the block in front of the inner loop is then the outer loop's header,
// and its phis read what comes out of the inner one (libpas's
// decommit_all is this).
#include <stdio.h>

typedef struct {
    unsigned long size;
    int a[32];
} List;

__attribute__((noinline)) static void out(unsigned long a, int b) { printf("%lu:%d\n", a, b); }

__attribute__((noinline)) static void runs(List *l, int real)
{
    unsigned long start;
    for (start = l->size; start;) {
        int last = l->a[start];
        unsigned long end = start;
        for (;;) {
            unsigned long next = end - 1;
            if (!next) break;
            int value = l->a[next];
            if (value != last + 1) break;
            last = value;
            end = next;
        }
        if (real) out(end, last);
        start = end - 1;
    }
    for (unsigned long i = l->size; i; i--) {
        int value = l->a[i];
        if (!value) continue;
        if (value == 7 && --l->size) continue;
        out(i, value);
    }
}

// The outer's variable is the inner's, unchanged between them.
__attribute__((noinline)) static int words(const char *p)
{
    int count = 0;
    while (*p) {
        while (*p == ' ') p++;
        if (!*p) break;
        count++;
        while (*p && *p != ' ') p++;
    }
    return count;
}

// Three deep, each going on where the inner one ended.
__attribute__((noinline)) static unsigned deep(unsigned n)
{
    unsigned sum = 0;
    while (n) {
        while (n & 1) {
            while (n & 2) { n -= 2; sum += 3; }
            n--;
            sum++;
        }
        n >>= 1;
        sum += 100;
    }
    return sum;
}

int main(void)
{
    List l = {12, {0, 9, 8, 5, 4, 3, 7, 6, 5, 1, 2, 1, 0}};
    runs(&l, 1);
    runs(&l, 0);
    printf("%lu %d %d %d\n", l.size, words("  a bc   def  "), words(""), words("x"));
    printf("%u %u %u\n", deep(0), deep(1), deep(1234567));
    return 0;
}
