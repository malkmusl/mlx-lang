// What is written outside a lambda and read in its body (the default
// arguments of a call, the default initializers of a class's members, a
// template's default arguments) names what it names where it stands: not
// the locals of the function around the lambda, nor the members of the
// class whose `this` the lambda captures. `this` in a member's default
// initializer is the object being made, whatever function makes it, also
// for a lambda there that captures it.
#include <cstdio>

const int base = 7;
enum { Unknown = 9 };
int make(int v) { return v + 1; }

struct Slot {
    enum Context : unsigned char { None, ById };
    static const int width = 3;
    Slot(int v, bool strict = false, Context context = ById, int w = width)
        : v(v),
          context(context),
          w(w) { }
    int v;
    Context context;
    int w;
};

struct Plain {
    int x = base;
    int y = Unknown;
};
struct Made {
    int x = make(base);
    int z;
    Made(int k) : z(k + base) { }
};
int pick(int v = base, int w = Unknown) { return v * 10 + w; }
template <int N = base> int fixed() { return N; }
template <class T> int pickBy(T t, int v = base) { return t + v; }

template <class F> int call(F&& f) { return f(1, 2); }

struct Holder {
    int m = 3;
    // (Members of the names used outside.)
    int base = 100, Unknown = 200, None = 300;
    int make(int) { return 5; }

    int slot(int k) {
        return call([this, k](int a, int b) {
            if (m == 4) return 0;
            Slot s(k);
            return s.v + a + b + m + s.context * 10 + s.w * 100;
        });
    }

    int plain() {
        auto one = [this] {
            Plain a {};
            Plain b;
            Made c(1);
            return a.x + a.y + b.x + b.y + c.x + c.z + pick() + fixed() + pickBy(1) + make(1)
                + base;
        };
        auto two = [this](auto z) {
            Plain a {};
            Plain b;
            Made c(z);
            return a.x + a.y + b.x + b.y + c.x + c.z + pick() + fixed() + pickBy(1) + make(1)
                + base;
        };
        return one() * 1000 + two(1);
    }
};

int locals() {
    int base = 30, Unknown = 40;
    auto one = [=] {
        Plain a {};
        Plain b;
        Made c(1);
        return a.x + a.y + b.x + b.y + c.x + c.z + pick() + fixed() + pickBy(1) + base + Unknown;
    };
    auto two = [&](auto z) {
        auto inner = [&] {
            Plain a {};
            Made c(z);
            return a.x + a.y + c.x + c.z + pick() + fixed() + pickBy(1) + base + Unknown;
        };
        Plain b;
        return inner() + b.x + b.y;
    };
    return one() * 1000 + two(1);
}

struct Node {
    int x;
    int twice = [this] { return x * 2 + base; }();
    int thrice = [&] { return x * 3 + base; }();
    int nested = [this] { return [this] { return x * 5 + twice; }(); }();
    int sum() const { return twice + thrice * 100 + nested * 10000; }
    // (Another object of the class than this function's.)
    int next() {
        Node n { x + 1 };
        return n.sum();
    }
};
struct Pair {
    Node first { 3 };
    int total = [this] { return first.x + first.twice; }();
};
template <class T> struct Box {
    T x;
    T twice = [this] { return x * 2 + base; }();
};

struct User {
    int x = 50, twice = 60;
    int direct() {
        Node n { 5 };
        return n.sum();
    }
    int inLambda() {
        return [&] {
            Node n { 5 };
            return n.sum() + x + twice;
        }();
    }
    int inGeneric() {
        return [&](auto z) {
            return [&] {
                Node n { z };
                return n.sum() + x + twice;
            }();
        }(5);
    }
};

Node global { 6 };

int main() {
    Holder h;
    printf("%d %d\n", h.slot(5), h.plain());
    printf("%d\n", locals());
    Node n { 5 };
    printf("%d %d %d\n", n.sum(), n.next(), global.sum());
    Pair p {};
    Pair q;
    Box<long> b { 8 };
    printf("%d %d %ld\n", p.total, q.total, b.twice);
    User u;
    printf("%d %d %d\n", u.direct(), u.inLambda(), u.inGeneric());

    // A local class's name the statics and enumerators of the function.
    static int count = 5;
    enum { Step = 6 };
    auto local = [&] {
        static int more = 2;
        struct Counter {
            int x = Step + count + more;
            int y = 1;
            int z = [this] { return y + x; }();
        };
        Counter a;
        Counter c {};
        return a.x + c.x * 100 + c.z * 10000;
    };
    printf("%d\n", local());
    return 0;
}
