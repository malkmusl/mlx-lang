// A variable declared `decltype(auto)` has the type decltype(e) of its
// initializer ([dcl.type.auto.deduct]): that of a name as declared, a
// reference to an lvalue in parentheses or returned by reference. And
// decltype of a member access whose object is in parentheses is the
// member's declared type; `*s.p` is no member access.
#include <cstdio>
#include <type_traits>
#define SAME(e, T) static_assert(std::is_same<decltype(e), T>::value, #e)

int g = 1;
const int cg = 2;
struct S { int a; int &r; int list[2]; int *p; };
S s = {3, g, {1, 2}, &g};
static int &lvalue() { return g; }
static int &&xvalue() { return static_cast<int &&>(g); }
static int value() { return 5; }

decltype(auto) first = (g);
decltype(auto) second = g;
decltype(auto) third = lvalue();
decltype(auto) member = (s.a);

template<class F> static int category(F f) {
    decltype(auto) r = f();
    return std::is_reference<decltype(r)>::value * 10 + std::is_lvalue_reference<decltype(r)>::value;
}

int main() {
    decltype(auto) a = (g);
    a = 7;
    decltype(auto) b = g;
    b = 9;
    decltype(auto) c = cg;
    decltype(auto) d = (cg);
    decltype(auto) e = s.a;
    e = 100;
    decltype(auto) f = (s.a);
    f = 50;
    decltype(auto) h = lvalue();
    h++;
    decltype(auto) i = xvalue();
    decltype(auto) j = value();
    decltype(auto) k = s.r;
    k += 3;
    decltype(auto) l = g + 1;
    decltype(auto) m = s;
    m.a = 1;
    decltype(auto) n = (s);
    n.a = 77;
    decltype(auto) o = (s.list);
    o[1] = 6;
    decltype(auto) q = "abc";
    decltype(auto) t = ++g;
    decltype(auto) u(g);
    static decltype(auto) w = (g);
    SAME(a, int &); SAME(b, int); SAME(c, const int); SAME(d, const int &); SAME(e, int); SAME(f, int &);
    SAME(h, int &); SAME(i, int &&); SAME(j, int); SAME(k, int &); SAME(l, int); SAME(m, S); SAME(n, S &);
    SAME(o, int(&)[2]); SAME(q, const char(&)[4]); SAME(t, int &); SAME(u, int);
    SAME(first, int &); SAME(second, int); SAME(third, int &); SAME(member, int &);
    S *ps = &s;
    SAME((*ps).a, int); SAME(((*ps).a), int &); SAME((s).r, int &); SAME(*s.p, int &); SAME(*ps->p, int &); SAME(-s.a, int); SAME((0, s.a), int &);
    w++;
    printf("%d %d %d %d %d %d\n", g, a, b, s.a, s.list[1], u);
    first = 1;
    member = 2;
    printf("%d %d %d %d\n", g, s.a, second, third);
    printf("%d %d %d\n", category(lvalue), category(xvalue), category(value));
    return 0;
}
