// An enumeration without enumerators has the values of one with the
// single enumerator 0 ([dcl.enum]/7, 8): an unsigned underlying type, and
// a bit-field of it is not negative.
#include <cstdio>
#include <type_traits>

enum Empty {};
enum One { one };
enum Negative { negative = -1 };
struct Fields { Empty e : 3; One o : 1; Negative n : 2; };

int main() {
    static_assert(std::is_same<std::underlying_type<Empty>::type, unsigned>::value, "");
    static_assert(std::is_same<std::underlying_type<One>::type, unsigned>::value, "");
    static_assert(std::is_same<std::underlying_type<Negative>::type, int>::value, "");
    Fields f;
    f.e = Empty(7);
    f.o = one;
    f.n = negative;
    printf("%d %d %d %d\n", (int)f.e, (int)f.o, (int)f.n, (int)sizeof(Empty));
    return 0;
}
