// A jump out of a statement expression (return, break, continue, goto)
// ends the temporaries already made in the expressions around it. They
// stayed. The value returned from one among the arguments of an unused
// call was lost when the function was inlined, and a statement may start
// with the making of an object.
#include <cstdio>
struct T {
    int v;
    T(int v) : v(v) { printf("T%d ", v); }
    T(const T& o) : v(o.v) { printf("C%d ", v); }
    ~T() { printf("~T%d ", v); }
    int get() const { return v; }
    T& add(int k) {
        v += k;
        return *this;
    }
};
struct Chain {
    int sum = 0;
    Chain& operator<<(int k) {
        sum += k;
        return *this;
    }
    Chain& operator<<(const T& t) {
        sum += t.v;
        return *this;
    }
};
int both(const T& t, int k) { return t.v + k; }
int nested(int k) {
    T a(1);
    return (both(T(2).add(1), 0), (T(3), ({
        T b(4);
        (both(T(5), 0), (T(6), ({
            T c(7);
            if (k == 1) return 70;
            if (k == 2) goto out;
            c.v;
        })));
    })));
out:
    return 71;
}
int loops(int k) {
    int sum = 0;
    for (int i = 0; i < 4; i++) {
        Chain().operator<<(T(i)) << ({
            if (i == k) continue;
            if (i == k + 2) break;
            i;
        });
        sum += i;
    }
    return sum;
}
int branch(int k) {
    int a = (k & 1 ? T(1).v : 0);
    return a << ((k & 2) && (T(2), ({
        if (k & 4) return 100 + k;
        true;
    }))
                   ? 1
                   : (T(3), ({
                         if (k & 8) return 200 + k;
                         2;
                     })));
}
int back(int k) {
    int n = 0;
again:
    n++;
    Chain() << T(n) << ({
        if (n < k) goto again;
        n;
    });
    return n;
}
T result(int k) {
    return T((T(1), ({
        if (k) return T(8);
        9;
    })));
}
void nothing(int k) {
    T(1), ({
        if (k) return;
    });
    printf("on ");
}
int twice(int k) {
    return (T(1), ({
        if (k == 1) return 1;
        5;
    })) && (T(2), ({
        if (k == 2) return 2;
        6;
    }))
        ? 7
        : 8;
}
struct M {
    T a;
    int b;
    M(int k)
        : a(1),
          b((T(2), ({
              if (k) goto done;
          done:
              3;
          }))) { }
};
template <class F> void part(const char* name, F f) {
    for (int k = 0; k < 4; k++) {
        printf("%s %d: ", name, k);
        f(k);
        printf("\n");
    }
}
int f(int k) {
    int n = (T(1), ({
        if (k) return 5;
        3;
    }));
    return n;
}
struct N {
    int v;
    N(int v) : v(v) { }
};
struct D {
    ~D() { }
};
static int unused(int k) {
    D d;
    N a(({
        if (k) return 1;
        6;
    }));
    return 8;
}
M member(int k) { return M(k); }
int main() {
    printf("= %d\n", f(0));
    printf("= %d\n", f(1));
    printf("%d %d\n", unused(1), unused(0));
    {
        Chain c;
        T(3);
        T(4).add(1);
        Chain() << T(5);
        c << T(6) << 1;
        T(7), printf("%d\n", c.sum);
    }
    part("nested", [](int k) {
        if (k < 3) printf("= %d ", nested(k));
    });
    part("loops", [](int k) { printf("= %d ", loops(k)); });
    part("branch", [](int k) {
        printf("= %d ", branch(k));
        printf("= %d ", branch(k + 4));
        printf("= %d ", branch(k + 8));
    });
    part("back", [](int k) { printf("= %d ", back(k)); });
    part("result", [](int k) { printf("= %d ", result(k & 1).v); });
    part("nothing", [](int k) { nothing(k & 1); });
    part("twice", [](int k) { printf("= %d ", twice(k)); });
    part("lambda", [](int k) {
        auto f = [&](int z) {
            return (T(z), ({
                if (z == k) return -1;
                z;
            }));
        };
        printf("= %d ", f(0));
        printf("= %d ", f(1));
    });
    part("member", [](int k) { printf("= %d ", member(k & 1).b != 0 || k & 1); });
}
