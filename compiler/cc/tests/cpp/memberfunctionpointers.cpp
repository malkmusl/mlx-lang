// A pointer to a member function of a base converted to one of a derived
// class ([conv.mem]/2): a call through it gives the function the base's
// part of the object, virtual functions their own subobject's table.
#include <cstdio>
#include <functional>

struct First { long first = 5; long getFirst(long x) const { return first * x; } virtual long virtualFirst(long x) { return first + x; } };
struct Second {
    long second = 6;
    long getSecond(long x) const { return second * x; }
    virtual long virtualSecond(long x) { return second + x; }
    virtual long hidden(long x) { return second - x; }
    long over(long x) { return second + x * 100; }
    void set(long v) { second = v; }
};
struct Both : First, Second { long both = 7; long own(long x) const { return both * x; } long virtualSecond(long x) override { return both + second + x; } };
struct Further : First, Both { long further = 8; };

typedef long (Both::*Getter)(long) const;
typedef long (Both::*Caller)(long);
__attribute__((noinline)) static long call(const Both &object, Getter getter, long x) { return (object.*getter)(x); }
__attribute__((noinline)) static long callIt(Both *object, Caller caller, long x) { return caller ? (object->*caller)(x) : -1; }

static const Getter table[] = {&Both::getFirst, &Both::getSecond, &Both::own, &Second::getSecond, nullptr};
static const Caller callers[] = {&Both::virtualFirst, &Both::virtualSecond, &Both::hidden, &Second::virtualSecond, &Second::over};
constexpr Getter known = &Both::getSecond;
struct Entry { const char *name; Getter getter; };
static constexpr Entry entries[] = {{"first", &First::getFirst}, {"second", &Second::getSecond}, {"own", &Both::own}};

template <class T, class R, class... A> static R apply(T &object, R (T::*function)(A...), A... args) { return (object.*function)(args...); }
template <Getter getter> static long through(const Both &object) { return (object.*getter)(1); }
template <auto function, class T> static long automatic(T &object) { return (object.*function)(1); }

struct Timer {
    Second *object;
    void (Second::*function)(long);
    void fire(long v) { (object->*function)(v); }
};

int main(int argc, char **) {
    Both object;
    Getter first = &Both::getFirst;
    Getter second = &Both::getSecond;
    std::printf("%ld %ld\n", call(object, first, 2), call(object, second, 2));
    std::printf("%ld %ld\n", (object.*second)(3), (object.*known)(4));
    long (Second::*inSecond)(long) const = argc > 100 ? nullptr : &Second::getSecond;
    long (Second::*none)(long) const = argc > 100 ? inSecond : nullptr;
    Getter converted = inSecond;
    std::printf("%ld %d %d\n", call(object, converted, 5), converted == second, converted == first);
    Getter nothing = none;
    std::printf("%d %d\n", nothing == nullptr, !nothing);
    for (Getter getter : table) std::printf("%ld ", getter ? call(object, getter, 1) : -1);
    std::printf("\n");
    for (Caller caller : callers) std::printf("%ld ", callIt(&object, caller, 1));
    std::printf("\n");
    for (const Entry &e : entries) std::printf("%s %ld ", e.name, (object.*e.getter)(10));
    std::printf("\n");
    long (Second::*back)(long) const = static_cast<long (Second::*)(long) const>(second);
    Second alone;
    alone.second = 9;
    std::printf("%ld %d\n", (alone.*back)(1), back == inSecond);
    long (Second::*virtualOne)(long) = &Second::virtualSecond;
    std::printf("%ld %ld\n", (object.*virtualOne)(1), (alone.*virtualOne)(1));
    Caller virtualCaller = virtualOne;
    Further further;
    long (Further::*deep)(long) = virtualCaller;
    further.second = 60;
    std::printf("%ld %ld %ld\n", callIt(&object, virtualCaller, 1), (further.*deep)(1), callIt(&further, virtualCaller, 2));
    std::printf("%ld %ld\n", apply<Both>(object, &Both::virtualSecond, 1L), apply<Second>(object, &Second::over, 1L));
    std::printf("%ld %ld %ld\n", through<&Both::own>(object), automatic<&Second::getSecond>(object), automatic<&Both::getSecond>(object));
    Timer timer{&object, &Second::set};
    timer.fire(70);
    std::printf("%ld %ld\n", object.second, object.first);
    std::function<long(const Both &, long)> function = second;
    std::printf("%ld %ld %ld\n", function(object, 2), std::invoke(second, object, 3), std::mem_fn(second)(&object, 4));
    return 0;
}
