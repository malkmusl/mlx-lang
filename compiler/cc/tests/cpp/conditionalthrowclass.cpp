// The same of a class: the object chosen, copied or made in place.
#include <cstdio>
#include <string>
struct C { int v; C(int x) : v(x) { printf("C%d ", x); } C(const C& o) : v(o.v) { printf("copy%d ", v); } C(C&& o) : v(o.v) { o.v = 0; printf("move%d ", v); } ~C() { printf("~%d ", v); } };
static C mk(int c) { return c ? C(5) : throw 1; } static C mk2(int c, const C& o) { return c ? o : throw 2; } static int ref(int c, C& o) { C& r = c ? o : throw 3; return ++r.v; }
static std::string s(int c) { return c ? std::string("yes") : throw 8L; }
int main() { { C a = mk(1); } printf("\n"); try { C a = mk(0); } catch (int e) { printf("%d\n", e); } { C o(9); C b = mk2(1, o); printf("%d\n", ref(1, o)); try { mk2(0, o); } catch (int e) { printf("%d ", e); } try { ref(0, o); } catch (int e) { printf("%d ", e); } } printf("\n");
 printf("%s\n", s(1).c_str()); try { s(0); } catch (long e) { printf("long %ld\n", e); } }
