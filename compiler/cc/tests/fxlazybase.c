/* The value of a load kept in a register that a counter lives in: the
   counter's old value, read after the load, goes to another register
   first. It took the one of the load's own base (State.cacheLazy): the
   table was read at the counter's value. */
int printf(const char *, ...);

struct Pair { float f; signed char a; unsigned char b; };

unsigned char table[8] = {179, 253, 4, 255, 232, 6, 6, 15};
struct Pair pair;
unsigned char which;
unsigned long sum;

__attribute__((noinline)) static unsigned long step(unsigned long x, int depth, struct Pair v, double y) {
    sum += x + (unsigned long)depth + v.b + (unsigned long)y;
    return sum;
}

__attribute__((noinline)) static unsigned meet(void) {
    unsigned char all = 0;
    for (int i = 0; i < 8; i++)
        for (int j = 0; j < 4; j++) all = all | table[(i * 7 + j) & 7];
    if (which + 5 == 19) {
        step(11, 4, pair, 25.0);
        step(11, 3, pair, 51.0);
        unsigned high = all >> 5 & 127;
        if (high == 6 || high == 4) sum++;
    }
    return 1;
}

int main(void) {
    unsigned met = meet();
    printf("%u %lu\n", met, sum);
    which = 14;
    met = meet();
    printf("%u %lu\n", met, sum);
    return 0;
}
