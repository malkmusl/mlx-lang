// Unary plus performs the integral promotions ([expr.unary.op]/7): `auto`
// and overload resolution see an int, a decayed array, a function pointer.
#include <stdio.h>
static const char *kind(int) { return "int"; }
static const char *kind(unsigned) { return "unsigned"; }
static const char *kind(unsigned char) { return "unsigned char"; }
static const char *kind(char) { return "char"; }
static const char *kind(short) { return "short"; }
static const char *kind(bool) { return "bool"; }
static const char *kind(float) { return "float"; }
static const char *kind(const char *) { return "const char *"; }
static const char *kind(int (*)(int)) { return "function"; }
template <typename T> auto plus(T value) { return +value; }
template <typename T> constexpr unsigned plusSize = sizeof(+T{});
enum Color : unsigned char { Red, Green };
volatile unsigned char byte = 200;
volatile short word = -129;
int main() {
    unsigned char c = byte;
    short s = word;
    auto sum = +c;
    sum += 100;
    auto scaled = +s;
    scaled *= 1000;
    printf("%s %s %s %s %s\n", kind(+c), kind(+s), kind(+true), kind(+'a'), kind(+Green));
    printf("%s %s %s %s\n", kind(+1.5f), kind(+7u), kind(+"text"), kind(+[](int x) { return x; }));
    printf("%d %d %d %d\n", sum, scaled, (int)sizeof(+c), (int)sizeof(+s));
    printf("%s %s %d %d\n", kind(plus('a')), kind(plus(1.0f)), (int)plusSize<bool>, (int)plusSize<long>);
    int &&bound = +c;
    bound = 1000;
    printf("%d %d\n", bound, c);
    return 0;
}
