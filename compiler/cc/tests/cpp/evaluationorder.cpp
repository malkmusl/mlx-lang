// The orders of evaluation C++17 fixes: a call's object and callee before
// its arguments, an assignment's right side before its left one, a
// subscript's array before its index, a shift's left operand first, an
// overloaded operator in operator notation as the built-in one, and a
// braced list from its first element to its last, also when it becomes a
// constructor's arguments.
#include <stdio.h>
#include <initializer_list>

static void mark(const char *what) { printf(" %s", what); }
template <class T> static T say(const char *what, T value) { mark(what); return value; }
template <class T> static T &ref(const char *what, T &object) { mark(what); return object; }
static void line(const char *what) { printf("\n%s:", what); }

struct Small { int a; };
struct Pair { double x, y; };
struct Big { long w[5]; };
struct Moved {
    int v;
    Moved(int v) : v(v) {}
    Moved(const Moved &o) : v(o.v) { mark("copy"); }
    ~Moved() {}
};

struct Builder {
    int total = 0;
    virtual ~Builder() {}
    Builder &add(int v) { total = total * 10 + v; return *this; }
    Builder &mix(int a, double b, Small c, Pair d, Big e, const Moved &f, Moved g, int h, int i, int j, long double k) {
        total += a + (int)b + c.a + (int)d.x + (int)e.w[4] + f.v + g.v + h + i + j + (int)k;
        return *this;
    }
    virtual Builder &over(int v) { total += v; return *this; }
    int operator()(int a, int b) { return a - b; }
    int &operator[](int i) { total += i; return total; }
    Builder &operator+=(int v) { total += v; return *this; }
    Builder &operator=(int v) { total = v; return *this; }
    Builder &operator<<(int v) { total = total * 2 + v; return *this; }
};
static Builder &operator>>(Builder &b, int v) { b.total -= v; return b; }
struct Flag { bool on; };
static bool operator&&(Flag a, Flag b) { return a.on & b.on; }
static bool operator||(const Flag &a, const Flag &b) { return a.on | b.on; }

struct Three {
    int a; double b; Big c; Small d;
    Three(int a, double b, Big c, Small d) : a(a), b(b), c(c), d(d) {}
    Three(std::initializer_list<int>) = delete;
};
struct Two { int a, b; Two(int a, int b) : a(a), b(b) {} };
struct Base { int a, b; Base(int a, int b) : a(a), b(b) {} };
struct Derived : Base {
    Two member;
    using Base::Base;
    Derived() : Base{say("d1", 1), say("d2", 2)}, member{say("d3", 3), say("d4", 4)} {}
};
struct Heir : Base { using Base::Base; };
template <class A, class B> struct Tuple { A a; B b; template <class U, class V> Tuple(U &&u, V &&v) : a(u), b(v) {} };
static Two made() { return {say("r1", 1), say("r2", 2)}; }
static int sum(Two t) { return t.a * 10 + t.b; }
static int minus(int a, int b) { return a - b; }
static int cells[8];
static int *array(const char *what) { mark(what); return cells; }

int main() {
    Builder b;
    Builder *p = &b;
    line("chain"); b.add(say("1", 1)).add(say("2", 2)).add(say("3", 3)); printf(" = %d", b.total);
    line("object"); ref("o", b).add(say("1", 1)); say("p", p)->add(say("2", 2)); say("p", p)->over(say("3", 3));
    line("many");
    ref("o", b).mix(1, 2.0, Small{3}, Pair{4, 5}, Big{{1, 2, 3, 4, 5}}, Moved(6), Moved(7), 8, 9, 10, 11.0L);
    printf(" = %d", b.total);
    line("callee"); printf(" = %d", say("f", &minus)(say("a", 5), 3));
    int (Builder::*call)(int, int) = &Builder::operator();
    line("member pointer"); printf(" = %d", (ref("o", b).*say("m", call))(say("a", 9), 4));
    line("operator()"); printf(" = %d", ref("o", b)(say("a", 9), 5));
    line("operator[]"); ref("o", b)[say("i", 1)] = say("v", 4);
    line("operator="); ref("l", b) = say("r", 5);
    line("operator+="); ref("l", b) += say("r", 6);
    line("operator<<"); ref("l", b) << say("1", 1) << say("2", 2);
    line("operator>>"); ref("l", b) >> say("1", 1) >> say("2", 2);
    printf(" = %d", b.total);
    line("&&"); { bool both = Flag{say("a", true)} && Flag{say("b", false)}; printf(" = %d", both); }
    line("||"); { bool either = Flag{say("c", true)} || Flag{say("d", false)}; printf(" = %d", either); }
    line("="); array("a")[say("i", 1)] = say("v", 3);
    line("+="); array("a")[say("i", 1)] += say("v", 4); printf(" = %d", cells[1]);
    line("<<="); array("a")[say("i", 1)] <<= say("v", 2); printf(" = %d", cells[1]);
    double d[2] = {1.5, 2.5};
    line("double *="); ref("d", d)[say("i", 1)] *= say("v", 2.0); printf(" = %g", d[1]);
    line("pointer +="); { int *q = cells; ref("q", q) += say("v", 3); printf(" = %d", (int)(q - cells)); }
    line("<<"); printf(" = %d", say("l", 3) << say("r", 2));
    line(">>"); printf(" = %d", (int)(say("l", (__int128)48) >> say("r", 2)));
    line("x += f(x)"); { int x = 1; auto f = [&] { x = 10; return 5; }; x += f(); printf(" = %d", x); }
    line("p = next"); { int i = 0; int v[3] = {0, 0, 0}; v[i] = ++i; printf(" = %d%d%d", v[0], v[1], v[2]); }
    line("braces");
    Two t{say("1", 1), say("2", 2)};
    Two u = {say("3", 3), say("4", 4)};
    Two *n = new Two{say("5", 5), say("6", 6)};
    printf(" = %d %d %d", sum(t), sum(u), sum(*n));
    delete n;
    line("temporary"); printf(" = %d", sum(Two{say("1", 1), say("2", 2)}));
    line("argument"); printf(" = %d", sum({say("1", 1), say("2", 2)}));
    line("result"); printf(" = %d", sum(made()));
    line("classes"); Three three{say("1", 1), say("2", 2.0), say("3", Big{{1, 2, 3, 4, 5}}), say("4", Small{4})};
    printf(" = %d %g %ld %d", three.a, three.b, three.c.w[4], three.d.a);
    line("changed"); { Big big{{1, 2, 3, 4, 5}}; Three c{big.w[4] == 5, (double)++big.w[4], big, Small{(int)++big.w[4]}}; printf(" = %d %g %ld %d", c.a, c.b, c.c.w[4], c.d.a); }
    line("bases"); Derived derived; printf(" = %d %d", derived.a * 10 + derived.b, sum(derived.member));
    line("inherited"); Heir heir{say("1", 1), say("2", 2)}; printf(" = %d", heir.a * 10 + heir.b);
    line("template"); Tuple<int, double> tuple{say("1", 1), say("2", 2.5)}; printf(" = %d %g", tuple.a, tuple.b);
    line("deduced"); Tuple<int, int> other = Tuple<int, int>{say("1", 1), say("2", 2)}; printf(" = %d %d", other.a, other.b);
    printf("\n");
    return 0;
}
