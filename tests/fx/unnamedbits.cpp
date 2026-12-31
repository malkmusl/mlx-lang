// An unnamed bit-field takes no initializer of a list by position (C11
// 6.7.9p9, C++ [class.bit]): the values go to the members with names, in
// globals, in locals, in arrays, in what is made of a parameter, in a
// union and with a pack; an unnamed union is given one.
#include <stdio.h>
struct One { unsigned : 0; signed value : 25; };
struct Two { int a; unsigned : 3; int b; };
struct Three { signed a : 5; unsigned : 3; signed b : 7; int : 0; short c; };
struct Inner { unsigned : 4; struct { int : 0; char x; } y; int : 5; char z; };
struct WithUnion { int a; int : 7; union { int b; float c; }; int : 0; int d; };
union Either { unsigned : 3; struct { int : 2; int low; int high; } parts; long all; };
static One one = {-17};
static Two two = {1, 2};
static Three three[2] = {{1, 2, 3}, {4, 5, 6}};
static Three flat[2] = {1, 2, 3, 4, 5, 6};
static Inner inner = {{7}, 8};
static WithUnion with_union = {1, {2}, 3};
static Either either = {{5, 6}};
static constexpr Two fixed = {8, 9};
static_assert(fixed.a == 8 && fixed.b == 9);
template <typename... T> [[gnu::noinline]] int packed(T... values) { Three made = {values...}; return made.a * 100 + made.b * 10 + made.c; }
[[gnu::noinline]] int local(int a, int b, int c) { Three made = {(short)a, (short)b, (short)c}; Two other = {b, c}; WithUnion third = {a, {b}, c}; return made.a * 100 + made.b * 10 + made.c + other.a * 10000 + other.b * 1000 + third.a * 1000000 + third.b * 100000 + third.d * 10000000; }
[[gnu::noinline]] Two made(int a, int b) { return {a, b}; }
[[gnu::noinline]] int takes(Two t) { return t.a * 10 + t.b; }
struct Holds { Two two; int more; Holds(int a, int b) : two{a, b}, more(5) {} };
[[gnu::noinline]] int listed(int x) {
    Two assigned; assigned = {x, 3};
    Two *given = new Two{x, 4};
    Holds holds(x, 5);
    auto [first, second] = made(x, 6);
    WithUnion elided = {x, 7, 8};
    return assigned.b + given->b * 10 + holds.two.b * 100 + second * 1000 + takes({x, 9}) * 10000 + (first == x) * 1000000 + elided.b * 2000000 + elided.d * 20000000;
}
int main() {
    printf("%d %d %d %d %d %d %d %d %d\n", one.value, two.a, two.b, three[0].a, three[0].b, three[0].c, three[1].a, three[1].b, three[1].c);
    printf("%d %d %d %d %d %d %d %d\n", flat[0].a, flat[0].b, flat[0].c, flat[1].a, flat[1].b, flat[1].c, inner.y.x, inner.z);
    printf("%d %d %d %d %d %d %d\n", with_union.a, with_union.b, with_union.d, either.parts.low, either.parts.high, fixed.a, fixed.b);
    printf("%d %d %d %d\n", packed((short)1, (short)2, (short)3), local(4, 5, 6), made(7, 8).a, made(7, 8).b);
    printf("%d\n", listed(2));
    return 0;
}
