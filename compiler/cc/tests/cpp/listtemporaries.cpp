// The temporaries of a full expression end in the reverse of the order they
// were completed in: the array of a braced list after its last element, so
// before the temporaries its elements were made from; those of a range-based
// for's range (all kept for the loop in C++23, P2718) so too.
#include <cstdio>
#include <initializer_list>

struct A {
    int v;
    static inline bool live[100];
    A(int v) : v(v) { live[v] = true; }
    A(const A &o) : v(o.v + 10) { live[v] = true; }
    ~A() {
        printf(" ~A%d", v);
        live[v] = false;
    }
    void get() const { printf(" %d%s", v, live[v] ? "" : " gone"); }
};
// Looks at what it refers to when it ends.
struct View {
    const A &a;
    int k[2] = { 1, 2 };
    View(const A &a) : a(a) {}
    View(const View &o) : a(o.a) { printf(" copy"); }
    ~View() {
        printf(" ~View(");
        a.get();
        printf(" )");
    }
    const int *begin() const { return k; }
    const int *end() const { return k + 2; }
};
View made(const A &a) { return View(a); }
struct Holder {
    View v;
    const View &get() const { return v; }
};

void listed(std::initializer_list<View> l) {
    for (auto &v : l) v.a.get();
}
struct FromList {
    int n = 0;
    FromList(std::initializer_list<View> l) {
        for (auto &v : l) n += v.a.v;
    }
};

int loops() {
    for (int i : made(A(20))) printf(" [%d]", i);
    puts("");
    for (int i : Holder{ { A(21) } }.v) printf(" [%d]", i);
    puts("");
    for (int i : Holder{ { A(22) } }.get()) printf(" [%d]", i);
    puts("");
    for (auto &v : std::initializer_list<View>{ { A(23) }, { A(24) } }) v.a.get();
    puts("");
    for (int i : (A(25).get(), made(A(26)))) {
        printf(" [%d]", i);
        if (i == 1) continue;
        break;
    }
    puts("");
    for (int i : made(A(27))) return i;
    return 0;
}

int main() {
    listed({ A(1), A(2), A(3) });
    puts("");
    listed({ View(A(4)), A(5) });
    puts("");
    FromList l{ A(6), A(7) };
    printf(" %d\n", l.n);
    const View &r = (listed({ A(8) }), View(A(9)));
    printf(" kept\n");
    printf(" %d\n", loops());
    // (Its A is gone.)
    (void)r;
    puts("");
}
