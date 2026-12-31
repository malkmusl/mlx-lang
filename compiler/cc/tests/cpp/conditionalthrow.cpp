// `c ? value : throw e` has the value's type: it was void, the value lost.
#include <cstdio>
struct P { int a, b; };
static int side; static int hit() { side++; return 4; }
static double f(int c) { double d = c > 2 ? throw c : 2.5 * c; return d; }
static const char* name(int c) { return c == 0 ? "zero" : c == 1 ? "one" : throw (const char*)"none"; }
static P g(int c) { P p{1, 2}; return c ? p : throw 7L; }
static float t(int c, float x) { return c ? (x < 0 ? throw 1.5 : x) : throw 'c'; }
template <class T> static T pos(T v) { return v > T(0) ? v : throw v; }
int main() { printf("%g %g\n", f(1), f(2)); try { f(3); } catch (int e) { printf("int %d\n", e); } printf("%s %s\n", name(0), name(1)); try { name(2); } catch (const char* e) { printf("%s\n", e); }
  printf("%d\n", g(1).b); try { g(0); } catch (long e) { printf("long %ld\n", e); }
  printf("%g\n", t(1, 3)); try { t(1, -3); } catch (double e) { printf("double %g\n", e); } try { t(0, 3); } catch (char e) { printf("char %c\n", e); } printf("%d %g\n", pos(3), pos(2.5)); try { pos(-2.5); } catch (double e) { printf("double %g\n", e); }
  int v = side ? throw 1 : hit(); unsigned long long u = side > 5 ? throw 2 : ~0ull; int* p = side ? &v : throw 3; printf("%d %llx %d %d\n", v, u, *p, side); (void)(side ? (void)0 : throw 4); }
