// A class all of whose copy and move constructors are deleted is not
// trivial for the purposes of calls (the Itanium C++ ABI, 3.1.2.3 and
// 3.1.3.1): passed by reference to the object the caller made and
// returned in the caller's, at one address all the time. One with a
// trivial copy or move constructor left goes in registers. Deleted as
// written, implicitly by a move operation declared, by a member's or a
// base's (the last two in registers with g++, against the ABI and
// [class.temporary]p3; clang++ has them so).
#include <cstdio>
#include <utility>

#define MADE(T) long value; T *self; T(long v) : value(v), self(this) {} T *place() const { return self; }
struct NoCopy { MADE(NoCopy) NoCopy(const NoCopy &) = delete; };
struct NoMove { MADE(NoMove) NoMove(NoMove &&) = delete; };
struct Neither { MADE(Neither) Neither(const Neither &) = delete; Neither(Neither &&) = delete; };
struct MoveOnly { MADE(MoveOnly) MoveOnly(const MoveOnly &) = delete; MoveOnly(MoveOnly &&) = default; };
struct CopyOnly { MADE(CopyOnly) CopyOnly(const CopyOnly &) = default; CopyOnly(CopyOnly &&) = delete; };
struct MoveAssigned { MADE(MoveAssigned) MoveAssigned &operator=(MoveAssigned &&) = default; };
struct NotAssigned { MADE(NotAssigned) NotAssigned &operator=(const NotAssigned &) = delete; };
struct Small { char c; Small(char v) : c(v) {} Small(const Small &) = delete; };
struct Mover { char c; Mover(char v) : c(v) {} Mover(Mover &&) = default; };
struct Copier { char c; Copier(char v) : c(v) {} Copier(const Copier &) = default; Copier(Copier &&) = delete; };
struct Member { Small small; Member *self; Member(long v) : small(char(v)), self(this) {} Member *place() const { return self; } };
struct Moving { Mover small; Moving *self; Moving(long v) : small(char(v)), self(this) {} Moving *place() const { return self; } };
struct Mixed { Mover m; Copier c; Mixed *self; Mixed(long v) : m(char(v)), c(char(v)), self(this) {} Mixed *place() const { return self; } };
struct Listed { Small each[2]; Listed *self; Listed(long v) : each{ char(v), char(v) }, self(this) {} Listed *place() const { return self; } };
struct Derived : Small { Derived *self; Derived(long v) : Small(char(v)), self(this) {} Derived *place() const { return self; } };
template <class T> struct Held { T value; Held *self; Held(long v) : value(v), self(this) {} Held(const Held &) = delete; Held *place() const { return self; } };

template <class T> [[gnu::noinline]] int take(int before, T t, int after) { return before + after == 3 && t.place() == &t; }
template <class T> [[gnu::noinline]] int took(int before, T t, int after) { return before + after == 3 ? int(t.value) : -1; }
template <class T> [[gnu::noinline]] T make(long v) { return T(v); }
template <class T> [[gnu::noinline]] T passed(bool c, long v) { if (c) return make<T>(v); return T(v + 1); }
template <class T> [[gnu::noinline]] int stacked(T t, long double unused) { return unused > 0 && t.place() == &t; }
template <class T> static void show(const char *name) {
    T made = make<T>(2), through = passed<T>(true, 3);
    std::printf("%s: %d %d %d %d %d\n", name, take<T>(1, T(1), 2), take<T>(1, make<T>(1), 2), made.place() == &made, through.place() == &through, stacked<T>(T(4), 1.0L));
}
#define SHOW(T) show<T>(#T)
template <class T> static void value(const char *name) {
    T made = make<T>(2), through = passed<T>(false, 3);
    std::printf("%s: %d %d %d\n", name, took<T>(1, T(1), 2), took<T>(1, std::move(made), 2), took<T>(1, make<T>(5), 2) + (through.value == 4));
}
#define VALUE(T) value<T>(#T)

int main() {
    SHOW(NoCopy);
    SHOW(NoMove);
    SHOW(Neither);
    VALUE(MoveOnly);
    std::printf("CopyOnly: %d\n", took<CopyOnly>(1, CopyOnly(7), 2));
    SHOW(MoveAssigned);
    VALUE(NotAssigned);
    SHOW(Member);
    std::printf("Moving: %ld\n", long(sizeof(Moving)));
    SHOW(Mixed);
    SHOW(Listed);
    SHOW(Derived);
    SHOW(Held<int>);
    int (*pointer)(int, NoCopy, int) = take<NoCopy>;
    std::printf("%d\n", pointer(1, NoCopy(5), 2));
    return 0;
}
