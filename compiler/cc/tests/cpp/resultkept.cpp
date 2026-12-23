// `return local;` is made where the caller wants it, and what the other
// locals' destructors do to it after the return stays. They were run, and
// then the object's old bytes put back.
extern "C" int printf(const char*, ...);
struct List {
    int* data = nullptr;
    int size = 0;
    List() { }
    List(List&& o) : data(o.data), size(o.size) {
        o.data = nullptr;
        o.size = 0;
    }
    ~List() { delete[] data; }
    void append(int v) {
        int* n = new int[size + 1];
        for (int i = 0; i < size; ++i) n[i] = data[i];
        n[size++] = v;
        delete[] data;
        data = n;
    }
};
struct Guard {
    List& list;
    ~Guard() { list.append(2); }
};
List make() {
    List result;
    result.append(1);
    Guard guard { result };
    return result;
}
struct Count {
    int n;
    char fill[40];
    Count(int n) : n(n) { }
    Count(const Count& o) : n(o.n) { }
    ~Count() { }
};
struct Bump {
    int& n;
    int by;
    ~Bump() { n = n * 10 + by; }
};
int plain() {
    int n = 1;
    Bump b { n, 2 };
    return n;
}
Count big() {
    Count c(1);
    Bump b { c.n, 2 };
    Bump d { c.n, 3 };
    return c;
}
Count either(bool early) {
    Count c(5);
    Bump b { c.n, 1 };
    if (early) return c;
    c.n = 6;
    Bump d { c.n, 2 };
    return c;
}
template <class T> T inTemplate(T start) {
    T t = start;
    t.n++;
    Bump b { t.n, 7 };
    return t;
}
int main() {
    printf("%d %d %d %d %d\n", plain(), big().n, either(true).n, either(false).n,
        inTemplate(Count(3)).n);
    auto l = [] {
        Count c(8);
        Bump b { c.n, 9 };
        return c;
    };
    printf("%d\n", l().n);
    List a = make();
    printf("size %d (2)\n", a.size);
}
