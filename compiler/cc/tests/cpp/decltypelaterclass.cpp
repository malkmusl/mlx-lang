// A call's class result named in decltype while a class it holds is
// declared only, the class defined after: the result is laid out when
// it is needed, with that class. mlx-cc laid `std::pair<Later, char>`
// out in `decltype(make())`, Later declared only, at 1 byte and kept
// that: make() called after Later's definition took its 40 bytes in
// registers (no buffer) and sizeof said 1. A member function and a
// class template's decltype alike.
#include <cstdio>
#include <type_traits>
#include <utility>
class Later;
std::pair<Later, char> make();
using Made = decltype(make());
Made* none = nullptr;

class Member;
struct Maker {
    std::pair<Member, short> made(int) const;
};
using MadeByMember = decltype(std::declval<const Maker&>().made(1));

class Called;
template <class F> struct ResultOf {
    using type = decltype(std::declval<F&>()());
};
using CalledResult = ResultOf<std::pair<Called, long> (*)()>::type;

class Later { public: long a, b, c, d; };
class Member { public: int x[5]; };
class Called { public: char s[24]; };

std::pair<Later, char> make() { return { Later { 1, 2, 3, 4 }, 'x' }; }
std::pair<Member, short> Maker::made(int k) const { return { Member { { k, k + 1, k + 2, k + 3, k + 4 } }, 7 }; }
std::pair<Called, long> called()
{
    std::pair<Called, long> r {};
    for (int i = 0; i < 24; i++) r.first.s[i] = (char)('a' + i);
    r.second = 42;
    return r;
}

int main()
{
    std::pair<Later, char> p = make();
    printf("%d %d %ld %ld %ld %ld %c\n", (int)sizeof(std::pair<Later, char>), (int)sizeof(Made), p.first.a, p.first.b, p.first.c, p.first.d, p.second);
    printf("%d\n", (int)std::is_same<Made, std::pair<Later, char>>::value);
    Maker maker;
    MadeByMember m = maker.made(10);
    printf("%d %d %d %d\n", (int)sizeof(MadeByMember), m.first.x[0], m.first.x[4], m.second);
    std::pair<Called, long> (*f)() = called;
    CalledResult c = f();
    printf("%d %.24s %ld\n", (int)sizeof(CalledResult), c.first.s, c.second);
    return none == nullptr ? 3 : 4;
}
