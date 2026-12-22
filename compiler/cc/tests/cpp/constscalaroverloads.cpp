// Which function a const scalar lvalue calls (a member in a const member
// function, a `T *const`): a parameter by value takes it as well as a
// `const T &` does, and of the templates `f(const T &)` and `f(T *)` the
// second is the more specialized ([temp.deduct.partial]), whichever comes
// first. WTF's `is<ExecutableBase>(m_callee)` in a const member function
// of JSC's CallVariant took `is(const T &)` for a JSCell *.
#include <stdio.h>
struct Cell { int x; };
template<typename E, typename T> int is(const T&) { return 1; }
template<typename E, typename T> int is(T*) { return 2; }
template<typename T> int two(const T&) { return 1; }
template<typename T> int two(T) { return 2; }
template<typename T> int ref(T&) { return 1; }
template<typename T> int ref(T*) { return 2; }
int plain(int* const&) { return 1; }
int plain(void*) { return 2; }
template<typename T> struct Deduce { static const int value = 1; };
template<typename T> struct Deduce<T const> { static const int value = 2; };
template<typename T> int deduced(T) { return Deduce<T>::value; }
template<typename T> int deducedRef(T&) { return Deduce<T>::value; }
template<typename T> int fwd(T&&) { return sizeof(T); }
struct Holder {
    Cell* p; const Cell* q; int n; int (*f)(int);
    int a() const { return is<int>(p); }
    int b() const { return is<int>(q); }
    int c() const { return ref(p); }
    int d() const { return plain(nullptr == p ? p : p); }
    int e() const { return deduced(p) * 10 + deduced(n); }
    int g() const { return deducedRef(p) * 10 + deducedRef(n); }
    int h() const { auto v = p; v = nullptr; auto m = n; m++; return m; }
    int i() const { return is<int>(f); }
    int j() { return is<int>(p) * 10 + ref(p); }
};
template<typename T> int A(T*) { return 2; }
template<typename T> int A(const T&) { return 1; }
template<typename T> int G(T*) { return 2; }
template<typename T> int G(T) { return 1; }
int H(int*) { return 2; }
template<typename T> int H(const T&) { return 1; }
int I(int) { return 2; }
template<typename T> int I(const T&) { return 1; }
int J(int) { return 2; }
template<typename T> int J(T&) { return 1; }
int K(int) { return 2; }
template<typename T> int K(T&&) { return 1; }
template<typename T> int L(const T*) { return 3; }
template<typename T> int L(T*) { return 2; }
template<typename T> int L(const T&) { return 1; }
template<typename T, typename U> int M(const T&, const U&) { return 1; }
template<typename T, typename U> int M(T*, const U&) { return 2; }
template<typename T> struct Box { T v; };
template<typename T, typename U> int N(const T&, const U&) { return 1; }
template<typename T, typename U> int N(Box<T>, U) { return 2; }
template<typename T> int O(T&&) { return 1; }
template<typename T> int O(const T&) { return 2; }
int main() {
    Cell c{3}; Holder h{&c, &c, 4, nullptr}; Cell* const local = &c;
    printf("%d %d %d %d %d %d %d %d %d\n", h.a(), h.b(), h.c(), h.d(), h.e(), h.g(), h.h(), h.i(), h.j());
    printf("%d %d\n", is<int>(local), ref(local));
    const Holder& r = h;
    printf("%d %d %d\n", is<int>(r.p), is<int>(r.q), is<int>((&r)->p));
    int v = 1; int* const pv = &v; const int n = 3; int* q = &v; const int* const cp = &n;
    printf("%d %d %d %d %d %d | %d %d %d %d\n", A(local), G(local), H(pv), I(n), J(n), K(n), H(q), I(v), J(v), K(v));
    const Box<int> box{1};
    printf("%d %d %d %d %d | %d %d | %d %d\n", L(pv), L(q), L(cp), L(n), L(&n), M(pv, 1), M(pv, n), N(box, n), O(n));
}
