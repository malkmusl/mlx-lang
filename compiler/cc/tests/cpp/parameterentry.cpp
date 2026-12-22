// The C++ shapes of ../parameterentry.c: a parameter set again before it
// is read (a limit or a count replaced after a loop), while the loop
// reads a parameter after it: an object passed by value, a reference, a
// one-word class, with `this` before them all in a virtual function. The
// local of the parameter set again took the later parameter's register
// for the value nothing reads, and the loop read the wrong parameter.
// (The virtual functions are called through a reference of unknown
// dynamic type and the template through a volatile pointer, so the
// functions themselves run, not copies inlined into main.)
#include <cstdio>

struct Range { long lo, hi; };
struct Unit { double scale; };
struct Px {
    int value;
    Px operator+(Px other) const { return Px{value + other.value}; }
    bool operator<(Px other) const { return value < other.value; }
};

__attribute__((noinline)) void note() { }

struct Shape {
    virtual long place(long offset, long available, Range range) const = 0;
    virtual long placeIn(long offset, long available, const Range &range) const = 0;
    virtual double scaled(double width, double slack, Unit unit, bool tight) const = 0;
};

struct Layout : Shape {
    long base;
    explicit Layout(long base) : base(base) { }
    long place(long offset, long available, Range range) const override {
        for (int i = 0; i < 2; i++) offset += range.lo < base ? 3 : range.lo;
        available = 100;
        note();
        return offset + available;
    }
    long placeIn(long offset, long available, const Range &range) const override {
        for (int i = 0; i < 2; i++) offset += range.hi < base ? 3 : range.hi - range.lo;
        available = base;
        note();
        return offset + available;
    }
    double scaled(double width, double slack, Unit unit, bool tight) const override {
        for (int i = 0; i < 2; i++) width += unit.scale + unit.scale * 0.5 + (unit.scale < 1000.0 ? 3.0 : unit.scale) + unit.scale * 0.25;
        if (tight) slack = 100.0; else slack = 200.0;
        return width + slack;
    }
};

__attribute__((noinline)) const Shape &shape() {
    static Layout layout(1000);
    return layout;
}

// A one-word class by value (a length in a unit of its own).
__attribute__((noinline)) Px fit(Px sum, Px limit, Px step) {
    for (int i = 0; i < 2; i++) sum = sum + (step < Px{1000} ? Px{3} : step);
    limit = Px{100};
    note();
    return sum + limit;
}

template<typename T> T gather(T sum, T limit, const T &step, bool high) {
    for (int i = 0; i < 2; i++) sum += step + step / 2 + (step < 1000 ? 3 : step);
    if (high) limit = 100; else limit = 200;
    return sum + limit;
}
long (*volatile gatherLong)(long, long, const long &, bool) = gather<long>;
double (*volatile gatherReal)(double, double, const double &, bool) = gather<double>;

int main() {
    const Shape &layout = shape();
    std::printf("%ld %ld\n", layout.place(1, 20, Range{5000, 6000}), layout.place(1, 20, Range{30, 40}));
    Range wide{5000, 6000}, narrow{30, 40};
    std::printf("%ld %ld\n", layout.placeIn(1, 20, wide), layout.placeIn(1, 20, narrow));
    std::printf("%g %g\n", layout.scaled(1.0, 20.0, Unit{5000.0}, true), layout.scaled(1.0, 20.0, Unit{30.0}, false));
    std::printf("%d %d\n", fit(Px{1}, Px{20}, Px{5000}).value, fit(Px{1}, Px{20}, Px{30}).value);
    long large = 5000, small = 30;
    std::printf("%ld %ld\n", gatherLong(1, 20, large, true), gatherLong(1, 20, small, false));
    double largeReal = 5000.0, smallReal = 30.0;
    std::printf("%g %g\n", gatherReal(1.0, 20.0, largeReal, true), gatherReal(1.0, 20.0, smallReal, false));
    return 0;
}
