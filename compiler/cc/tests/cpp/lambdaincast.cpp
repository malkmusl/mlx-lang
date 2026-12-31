// A functional cast in parentheses whose argument is a lambda, as
// `(std::thread([&] () { ... })).join();`: no cast to a function's type.
#include <stdio.h>

struct Runs {
    int value;
    template <class F> Runs(F f) : value(f()) {}
    int get() { return value; }
};

using Call = int (*)([[maybe_unused]] int);

static int twice([[maybe_unused]] int a) { return 2 * a; }

int main() {
    int a = 4;
    printf("%d\n", (Runs([&] () { return a; })).get());
    printf("%d\n", (Runs([] { return 5; })).get() + (Runs([a] () { return a * 2; })).get());
    printf("%d\n", (int([=] () { return a + 1; }())) * 2);
    // Still casts: to a type of functions whose parameter has an attribute.
    void *p = (void *)twice;
    printf("%d %d\n", ((Call)p)(8), ((int (*)([[maybe_unused]] int))p)(9));
    return 0;
}
