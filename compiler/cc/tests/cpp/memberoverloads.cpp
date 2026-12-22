// `&C::f` of an overloaded member function: the overload of the
// signature the pointer it initializes, is assigned to or passed as has
// ([over.over]).
#include <cstdio>

struct Base {
    long base = 1;
    long shared(long) { return 10; }
    long shared(int) { return 20; }
    long shared(int) const { return 30; }
};
struct Other { long other = 2; virtual ~Other() {} virtual int turn(int) { return 40; } virtual int turn(double) { return 50; } };
struct Widget : Base, Other {
    int f(int x) { return x + 1; }
    int f(double x) { return static_cast<int>(x) + 2; }
    int f(const char *, int x) { return x + 3; }
    int f() const { return 4; }
    int f() { return 5; }
    static int f(char) { return 6; }
    template <class T> int f(T *) { return 7; }
    long widget = 3;
};

typedef int (Widget::*OnInt)(int);
typedef int (Widget::*OnDouble)(double);
static const OnDouble global = &Widget::f;
static int callInt(Widget &w, OnInt member) { return (w.*member)(1); }
struct Slot { int (Widget::*text)(const char *, int); int (Widget::*constant)() const; int (Widget::*plain)(); };
static const Slot slot = {&Widget::f, &Widget::f, &Widget::f};

int main() {
    Widget w;
    OnInt onInt = &Widget::f;
    OnDouble onDouble = &Widget::f;
    std::printf("%d %d %d\n", (w.*onInt)(1), (w.*onDouble)(1), (w.*global)(1));
    std::printf("%d\n", callInt(w, &Widget::f));
    std::printf("%d %d %d\n", (w.*slot.text)("", 1), (w.*slot.constant)(), (w.*slot.plain)());
    std::printf("%d\n", (w.*static_cast<int (Widget::*)(double)>(&Widget::f))(5));
    int (Widget::*assigned)() const = nullptr;
    assigned = &Widget::f;
    std::printf("%d\n", (w.*assigned)());
    long (Widget::*onLong)(long) = &Widget::shared;
    long (Widget::*sharedInt)(int) = &Widget::shared;
    long (Widget::*sharedConst)(int) const = &Widget::shared;
    std::printf("%ld %ld %ld\n", (w.*onLong)(1), (w.*sharedInt)(1), (w.*sharedConst)(1));
    int (Widget::*turnInt)(int) = &Widget::turn;
    int (Other::*turnDouble)(double) = &Other::turn;
    std::printf("%d %d %ld\n", (w.*turnInt)(1), (w.*turnDouble)(1), w.other);
    return 0;
}
