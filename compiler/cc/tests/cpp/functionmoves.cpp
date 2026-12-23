// std::function moves the callable it is given in: what a lambda holds is
// moved, not copied; copying the function copies it.
#include <cstdio>
#include <functional>
#include <utility>

struct A {
    int v;
    A(int x) : v(x) {}
    A(const A &o) : v(o.v) { printf(" copy%d", v); }
    A(A &&o) : v(o.v) { o.v = 0; }
    ~A() {
        if (v) printf(" ~%d", v);
    }
};

struct Counts {
    int calls = 0;
    int operator()(int x) { return ++calls * 100 + x; }
};
int plain(int x) { return x + 1; }
int member(int (*f)(int)) {
    std::function<int(int)> g(f);
    return g ? g(1) : -1;
}

int main() {
    {
        A a(1);
        std::function<int()> f = [a = std::move(a)] { return a.v; };
        printf(" %d", f());
        std::function<int()> g = f;
        std::function<int()> h = std::move(f);
        printf(" %d %d %d", g(), h(), !f);
    }
    puts("");
    {
        std::function<int()> f;
        auto l = [a = A(2)] { return a.v; };
        f = l;
        printf(" %d", f());
        f = std::move(l);
        printf(" %d", f());
        f = nullptr;
        printf(" %d", !f);
    }
    puts("");
    {
        Counts c;
        std::function<int(int)> f(c), g(std::ref(c));
        f(1);
        g(1);
        printf(" %d", f(2));
        printf(" %d", g(2));
        printf(" %d", c.calls);
        printf(" %d %d", member(plain), member(nullptr));
        const Counts k;
        std::function<int(int)> h(k);
        printf(" %d", h(3));
    }
    puts("");
}
