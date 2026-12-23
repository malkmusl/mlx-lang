// `auto x = f();` with f returning a reference to a class template's
// instance that nothing has completed yet: it is made whole for its copy
// constructor and its destructor. It was copied by its bytes and never
// destroyed: WebCore's `auto sessions = this->sessions();` shared the
// list's table with the manager's own and freed it under it.
#include <cstdio>

template<int N> struct List {
    List() { }
    List(const List& other) { id = other.id + 1; printf("  %d copied\n", N); }
    List(List&& other) { id = other.id + 100; printf("  %d moved\n", N); }
    List& operator=(const List& other) { id = other.id + 10; printf("  %d assigned\n", N); return *this; }
    ~List() { printf("  %d destroyed\n", N); }
    int id { 1 };
};
template<int N> struct Set { int count() const { return m_list.id; } List<N> m_list; };
template<int N> struct Direct { Direct() { } Direct(const Direct&) { printf("  %d direct copied\n", N); } ~Direct() { printf("  %d direct destroyed\n", N); } int a[6]; };
extern Set<1>& one(); extern Set<2>& two(); extern Set<3>& three(); extern Set<4>* four(); extern Set<5>&& five(); extern Direct<6>& six();
extern Set<7>& seven(); extern const Set<8>& eight(); extern Set<9>& nine(); extern Set<10>& ten(); extern Set<11>& eleven();
void takes(Set<7>) { printf("  taken\n"); }
Set<8> gives() { return eight(); }
struct Holds { Holds() : copy(nine()) { } Set<9> copy; };
template<typename T> void generic(T value) { printf("  generic\n"); }
int main()
{
    printf("auto\n"); { auto x = one(); }
    printf("typed\n"); { Set<2> x = two(); }
    printf("auto braces\n"); { auto x { three() }; }
    printf("auto *pointer\n"); { auto x = *four(); }
    printf("auto &&\n"); { auto x = five(); }
    printf("auto direct\n"); { auto x = six(); }
    printf("argument\n"); takes(seven());
    printf("return\n"); { auto&& x = gives(); }
    printf("member\n"); { Holds x; }
    printf("capture\n"); { auto f = [x = ten()] { }; }
    printf("generic\n"); generic(eleven());
}
template<typename T> T& made() { return *new T(); }
Set<1>& one() { return made<Set<1>>(); } Set<2>& two() { return made<Set<2>>(); } Set<3>& three() { return made<Set<3>>(); }
Set<4>* four() { return &made<Set<4>>(); } Set<5>&& five() { return static_cast<Set<5>&&>(made<Set<5>>()); } Direct<6>& six() { return made<Direct<6>>(); }
Set<7>& seven() { return made<Set<7>>(); } const Set<8>& eight() { return made<Set<8>>(); } Set<9>& nine() { return made<Set<9>>(); }
Set<10>& ten() { return made<Set<10>>(); } Set<11>& eleven() { return made<Set<11>>(); }
