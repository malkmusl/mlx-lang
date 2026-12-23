// The temporaries of a full expression are destroyed in the reverse order
// of their construction ([class.temporary]/4), whatever order its operands
// are evaluated in.
#include <cstdio>

static int made[64], count;
static int wrong, total;

struct T {
    int id;
    T(int i) : id(i) { made[count++] = i; total++; }
    T(int i, const T &other) : id(i + other.id - other.id) { made[count++] = i; total++; }
    T(const T &o) : id(o.id + 100) { made[count++] = id; total++; }
    ~T() { if (count == 0 || made[--count] != id) wrong++; }
    int get() const { return id; }
    T plus(const T &o) const { return T(id + o.id); }
    T &operator=(const T &o) { id = id + o.id - o.id; return *this; }
    operator bool() const { return id != 0; }
};
static T operator+(const T &a, const T &b) { return T(a.id * 10 + b.id); }
static bool operator<(const T &a, const T &b) { return a.id < b.id; }
struct Big { long a[6]; Big(long v) : a{v, v, v, v, v, v} {} };

static int use(const T &a, const T &b, const T &c) { return a.id + b.id + c.id; }
static int mixed(const T &a, Big big, const T &b, double d, int i, const T &c, long, long, long, const T &last) { return a.id + int(big.a[5]) + b.id + int(d) + i + c.id + last.id; }
static int one(const T &a) { return a.id; }
static const T &same(const T &a) { return a; }
static T make(int i) { return T(i); }
static int array[10];
static int *at(const T &t) { return array + t.id % 3; }

static void check(const char *what) {
    std::printf("%-12s %2d made, %d left, %s\n", what, total, count, wrong ? "NOT in reverse order" : "in reverse order");
    count = wrong = total = 0;
}

struct Holder {
    int a, b;
    Holder(int i) : a(use(T(1), T(2), T(i))), b(one(T(4)) + one(T(5))) {}
};

static int returned(int i) { return use(T(1), T(i), T(3)) - one(T(4)); }
static T built(int i) { return T(i, T(i + 1)) + T(8); }

int main(int argc, char **) {
    use(T(1), T(2), T(3)); check("arguments");
    int r = use(T(1), T(2), T(3)) + use(T(4), T(5), T(6)); check("two calls");
    r += use(T(1, T(2)), T(3, T(4, T(5))), make(6)); check("nested");
    r += use(make(1), 2, T(argc)); check("conversions");
    r += mixed(T(1), Big(2), T(3), 4.5, 5, T(6), 7, 8, 9, T(10)); check("in memory");
    *at(T(1)) = one(T(2)) + one(T(3)) * one(T(4)); check("assignment");
    at(T(1))[one(T(2)) % 2] += one(T(3)); check("subscript");
    r += T(1).plus(T(2)).plus(T(3)).get(); check("chain");
    r += (T(1) + T(2) + T(3)).get() - (T(4) + (T(5) + T(6))).get(); check("operators");
    r += one(T(1)) << (one(T(2)) & 3) >> one(T(1)); check("shifts");
    r += T(1) < T(2) || T(3) < T(4); check("or");
    r += (T(1) < T(2) && T(3) < T(4)) ? use(T(5), T(6), T(7)) : one(T(8)); check("condition");
    r += argc ? same(argc > 5 ? T(1) : T(2, T(3))).id : one(T(4)); check("branches");
    r += int(one(T(1)) * 1.5 + one(T(2)) / 2.0); check("floats");
    r += (one(T(1)), one(T(2)), one(T(3))); check("commas");
    { Holder h(argc); r += h.a + h.b; } check("initializers");
    r += returned(2); check("return");
    { T t = built(3); r += t.id; } check("built");
    { const T &k = T(1, T(2, T(3))); int n = use(k, T(4), T(5)); r += n; } check("extended");
    { T list[] = {T(1, T(2)), T(3, T(4)), 5}; r += list[1].id; } check("list");
    { T x(9), y(8); x = y = T(1, T(2)); use(x, y, T(3)); } check("assigned");
    if (use(T(1), T(2), T(3)) > one(T(4)) && T(5)) r++;
    check("if");
    for (int i = one(T(1)) + one(T(2)); i < use(T(3), T(0), T(1)); i += one(T(1)) + one(T(0))) r++;
    check("for");
    while (use(T(1), T(argc), T(3)) < one(T(2))) {}
    switch (use(T(1), T(2), T(3)) - one(T(1))) { case 5: r++; }
    check("switch");
    auto f = [&](const T &a, const T &b) { return use(a, b, T(3)); };
    r += f(T(1), T(2)); check("lambda");
    std::printf("%d %d\n", r, array[1]);
    return 0;
}
