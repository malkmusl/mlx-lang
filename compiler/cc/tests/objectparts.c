/* What an object holds when the linker may take its functions and
   variables one by one: an address belongs to the object it was formed
   from (one past an array's end is not the next array), labels' places
   to their function, a weak definition gives way to another file's, and
   what `used` or `weak` marks is made though nothing here refers to it
   (tools/check_cc.sh reads the symbols). */
#include <stdio.h>
#include <string.h>

/* Neighbours, and the ends of each. */
static int first[4] = {1, 2, 3, 4};
static int second[4] = {10, 20, 30, 40};
static const char texts[2][4] = {"ab", "cd"};
struct range {
    const int *begin, *end;
};
static struct range ranges[] = {{first, first + 4}, {second, second + 4}, {&first[1], &(&first[4])[-1]}};
static const char *const textsEnd = texts[2];

static int sum(const int *p, const int *end)
{
    int total = 0;
    while (p != end) total += *p++;
    return total;
}

static const int *endOf(int which) { return which ? second + 4 : first + 4; }

/* A label's address and a table of them. */
static int walk(const char *program)
{
    static const void *const steps[] = {&&add, &&twice, &&stop};
    int value = 1;
    goto *steps[*program - '0'];
add:
    value += 3;
    goto *steps[*++program - '0'];
twice:
    value *= 2;
    goto *steps[*++program - '0'];
stop:
    return value;
}

static int choose(int n)
{
    switch (n) {
    case 0: return 7;
    case 1: return 70;
    case 2: return 41;
    case 3: return 9;
    case 4: return 77;
    case 5: return 63;
    case 6: return 5;
    case 7: return 8;
    default: return -1;
    }
}

/* Weak ones: this file's, and those objectparts2.c has its own of. */
__attribute__((weak)) int mine(void) { return 1; }
int trailing(void) __attribute__((weak));
int trailing(void) { return 2; }
__attribute__((weak)) int theirs(void) { return 3; }
/* (Its call is a call, small as it is: the other file's stands for it.) */
static int theirsTwice(void) { return theirs() * 2; }
int count __attribute__((weak)) = 5;
int countOfOther(void);
__attribute__((weak)) int unreferenced(void) { return 6; }
const int limits[2] = {100, 200};

/* Kept though nothing refers to them, and left out because nothing does. */
__attribute__((used)) static int keptFunction(void) { return 7; }
static int __attribute__((used)) keptVariable = 8;
static const char keptText[] __attribute__((__used__)) = "@(#) kept";
static int droppedFunction(void) { return 9; }
static int droppedVariable = 10;

/* Reached by one name, named by another. */
static int twiceNamed(int x) { return x + 1; }
static int (*const handlers[])(int) = {twiceNamed, choose, twiceNamed};
static long double wide = 1.5L;

int main(void)
{
    printf("%d %d %d\n", sum(ranges[0].begin, ranges[0].end), sum(ranges[1].begin, ranges[1].end), sum(ranges[2].begin, ranges[2].end));
    printf("%d %d\n", sum(first, endOf(0)), sum(second, endOf(1)));
    printf("%d %s\n", (int)(textsEnd - texts[0]), texts[1]);
    printf("%d %d\n", walk("0112"), walk("1002"));
    int total = 0;
    for (int i = -1; i < 9; i++) total = total * 3 + choose(i);
    printf("%d\n", total);
    printf("%d %d %d %d %d %d\n", mine(), trailing(), theirs(), theirsTwice(), count, countOfOther());
    printf("%d %d\n", handlers[0](4), handlers[1](2) + handlers[2](1));
    printf("%d %.2Lf %s\n", limits[0] + limits[1], wide * 2.25L, __func__);
    return 0;
}
