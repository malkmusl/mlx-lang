/* The integer promotions of a bit-field (C11 6.3.1.1p2): to int when int
   holds all its values, whatever type it was declared with; to unsigned
   int for 32 unsigned bits; one wider than int keeps its type. */
#include <stdio.h>
enum Color { RED, GREEN, BLUE };
struct Fields {
    unsigned five : 5;
    unsigned full : 32;
    unsigned most : 31;
    int small : 6;
    _Bool flag : 1;
    enum Color color : 3;
    unsigned long long longer : 20;
    unsigned long long wide : 40;
};
int table[8] = {10, 11, 12, 13, 14, 15, 16, 17};

#define OUT __attribute__((noinline))
OUT int below(struct Fields *s, int limit) { return s->five < limit; }
OUT int above(struct Fields *s, int limit) { return s->five > limit; }
OUT int fullBelow(struct Fields *s, int limit) { return s->full < limit; }
OUT int mostBelow(struct Fields *s, int limit) { return s->most < limit; }
OUT int longerBelow(struct Fields *s, int limit) { return s->longer < limit; }
OUT int wideBelow(struct Fields *s, int limit) { return s->wide < limit; }
OUT long difference(struct Fields *s) { return s->five - 4; }
OUT long fullDifference(struct Fields *s) { return s->full - 4; }
OUT long longerDifference(struct Fields *s) { return s->longer - 4; }
OUT long flagDifference(struct Fields *s) { return s->flag - 2; }
OUT long colorDifference(struct Fields *s) { return s->color - 5; }
OUT double real(struct Fields *s) { return s->five - 4; }
OUT int half(struct Fields *s) { return (s->five - 5) / 2; }
OUT int remainder5(struct Fields *s) { return (s->five - 10) % 5; }
OUT int shifted(struct Fields *s) { return (s->five - 9) >> 1; }
OUT long negated(struct Fields *s) { return -s->five; }
OUT long inverted(struct Fields *s) { return ~s->five; }
OUT long shiftedLeft(struct Fields *s) { return s->most << 1; }
OUT int *element(struct Fields *s) { return table + 5 + (s->five - 4); }
OUT long two(struct Fields *s, struct Fields *t) { return s->five - t->most; }
OUT long chosen(struct Fields *s, int c) { return (c ? s->five : s->most) - 7; }
OUT long mixed(struct Fields *s, int c) { return c ? s->five : -1; }
OUT long subtracted(struct Fields *s, int by) { long r = s->small -= by; return r / 2; }
OUT long assigned(struct Fields *s, int v) { return (s->five = v) - 4; }
OUT long throughComma(struct Fields *s) { return (s->five++, s->five) - 9; }
OUT int size(struct Fields *s) { return (int)sizeof(s->longer + 0) * 10 + (int)sizeof(s->five - s->five); }

int main(void) {
    struct Fields s = {3, 3, 3, -5, 1, BLUE, 3, 3};
    struct Fields t = {9, 9, 9, 9, 0, RED, 9, 9};
    printf("%d %d %d %d\n", below(&s, -1), above(&s, -1), below(&s, 4), above(&s, 3));
    printf("%d %d %d %d\n", fullBelow(&s, -1), mostBelow(&s, -1), longerBelow(&s, -1), wideBelow(&s, -1));
    printf("%ld %ld %ld %ld %ld\n", difference(&s), fullDifference(&s), longerDifference(&s), flagDifference(&s), colorDifference(&s));
    printf("%g %d %d %d\n", real(&s), half(&s), remainder5(&s), shifted(&s));
    printf("%ld %ld %ld\n", negated(&s), inverted(&s), shiftedLeft(&s));
    printf("%ld %d\n", (long)(element(&s) - table), *element(&s));
    printf("%ld %ld %ld %ld\n", two(&s, &t), chosen(&s, 1), chosen(&s, 0), mixed(&s, 0));
    printf("%ld\n", subtracted(&s, 6));
    printf("%ld\n", assigned(&s, 2));
    printf("%ld %d\n", throughComma(&s), size(&s));
    return 0;
}
