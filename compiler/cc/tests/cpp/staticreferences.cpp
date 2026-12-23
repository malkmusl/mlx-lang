// A static reference bound to a small class a call returns in registers: the
// object is a static one, written where it is, not in the frame of the
// function whose initializer made it.
#include <cstdio>
struct Two { int a, b; }; struct Mixed { double d; long n; }; struct Floats { float x, y, z; }; struct Odd { char c[5]; };
Two two() { return { 1, 2 }; } Mixed mixed() { return { 1.5, 3 }; } Floats floats() { return { 1, 2, 3 }; } Odd odd() { return { { 'a', 'b', 'c', 'd', 0 } }; }
struct Refs { const Two &two; const Mixed &mixed; };
const Two &t = two(); const Mixed &m = mixed(); const Floats &f = floats(); const Odd &o = odd();
const Refs refs = { two(), mixed() };
const Two &st() { static const Two &t = two(); return t; } const Mixed &sm() { static const Mixed &m = mixed(); return m; } const Floats &sf() { static const Floats &f = floats(); return f; }
const Odd &so() { static const Odd &o = odd(); return o; }
const Refs &sr() { static const Refs refs{ two(), mixed() }; return refs; }
void scribble() { volatile char b[4096]; for (int i = 0; i < 4096; i++) b[i] = 77; }
int main() { st(); sm(); sf(); so(); sr(); scribble();
  printf("%d %d %g %ld %g %g %g %s\n", t.a, t.b, m.d, m.n, f.x, f.y, f.z, o.c);
  printf("%d %d %g %ld %g %g %g %s\n", st().a, st().b, sm().d, sm().n, sf().x, sf().y, sf().z, so().c);
  printf("%d %g %d %g\n", refs.two.b, refs.mixed.d, sr().two.b, sr().mixed.d);
}
