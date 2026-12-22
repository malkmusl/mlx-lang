// A static initializer with a comma whose left operand does something is
// no constant expression: the call runs, once, when the program starts
// or when control first reaches the local static.
#include <stdio.h>
static int calls;
static int setup() { return ++calls; }
static bool note(const char *what) { printf("%s ", what); return true; }
static bool atStart = (setup(), true);
static const char *text = (setup(), "text");
static double number = (setup(), 2.5);
static int table[] = { 1, (setup(), 2), 3 };
struct Pair { int a; bool b; };
static Pair pair = { 4, (setup(), true) };
static int *place = (setup(), &calls);
static int chosen = calls > 0 ? (setup(), 7) : 8;
constexpr int check(int x) { return x; }
constexpr int folded = (check(1), 5);
static int plain = ((void)0, 6);
static int nested = ((check(2), check(3)), (void)plain, 9);
template <typename... T> int all(T... names) {
    static bool done = (note(names), ...);
    return done;
}
static bool once() {
    static bool done = (setup(), true);
    return done;
}
static int counted() {
    static int number = (setup(), calls * 10);
    return number;
}
int main() {
    char room[(check(1), 3)];
    printf("%d %d %s %g\n", calls, atStart, text, number);
    printf("%d %d %d %d %d\n", table[0] + table[1] + table[2], pair.a, pair.b, *place, chosen);
    printf("%d %d %d %d\n", folded, plain, nested, (int)sizeof room);
    bool first = once(), second = once();
    printf("%d %d %d\n", first, second, calls);
    int a = counted(), b = counted();
    printf("%d %d\n", a, b);
    a = all("one", "two"); b = all("three", "four");
    printf("%d %d\n", a, b);
    return 0;
}
