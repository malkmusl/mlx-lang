// What of an object's data the program only reads: const objects whose
// initial bytes are their value, literals, vtables; and what it writes
// though it is const: a mutable member, an object made when the program
// starts or at its declaration. With one of these among what is only
// read, the program ends in a crash (tools/check_cpp.sh reads the
// symbols' sections, too).
#include <stdio.h>

struct Point { int x, y; };
struct Counter {
    constexpr Counter(int start) : value(start) { }
    int next() const { return ++value; }
    mutable int value;
};
struct Holder { Counter counters[2]; };
struct Computed {
    Computed(int n) : square(n * n) { }
    int square;
};
struct Shape { virtual int corners() const { return 0; } virtual ~Shape() { } };
struct Square : Shape { int corners() const override { return 4; } };

extern const Point plain;
const Point plain = { 1, 2 };
extern const int table[4];
const int table[4] = { 3, 1, 4, 1 };
extern const char* const names[2];
const char* const names[2] = { "one", "two" };
extern const Counter counting;
const Counter counting = 5;
extern const Holder holding;
const Holder holding = { { 7, 8 } };
extern const volatile int watched;
const volatile int watched = 9;
extern const Computed computed;
const Computed computed(6);
int zeros[100];
int counted = 11;
template<class T> constexpr T shared = T(2.5);
inline const Counter inlineCounter = 20;

int once(int n)
{
    static const Computed made(n);
    static const Counter constant = 30;
    static const int squares[] = { 0, 1, 4, 9 };
    return made.square + constant.next() + squares[n & 3];
}

int main()
{
    printf("%d %d %s\n", plain.x + plain.y, table[2], names[1]);
    printf("%d %d\n", counting.next(), counting.next());
    printf("%d %d %d\n", holding.counters[0].next(), holding.counters[1].next(), holding.counters[1].next());
    printf("%d %d\n", watched, computed.square);
    printf("%d %d\n", once(3), once(4));
    zeros[50] = 1;
    printf("%d %d %.1f %d\n", zeros[50] + zeros[51], ++counted, shared<double>, inlineCounter.next());
    const double* address = &shared<double>;
    Square square;
    const Shape& shape = square;
    printf("%d %d\n", shape.corners(), *address == 2.5);
    return 0;
}
