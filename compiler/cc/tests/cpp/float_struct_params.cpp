#include <stdio.h>
// Structs whose eightbytes hold one float: passed in xmm registers, the
// float read back from the parameter's slot.
struct One { float v; };
struct Three { float a, b, c; };
struct Mixed { double d; float f; };
__attribute__((noinline)) float one(One x, float k) { return x.v * k; }
__attribute__((noinline)) float three(Three t) { return t.a + t.b * 2 + t.c * 4; }
__attribute__((noinline)) double mixed(Mixed m, One o) { return m.d + m.f * 3 + o.v; }
__attribute__((noinline)) float many(One a, One b, One c, One d, One e, One f, One g, One h, One i, One j) {
    return a.v + b.v + c.v + d.v + e.v + f.v + g.v + h.v + i.v * 10 + j.v * 100;
}
int main() {
    One o{1.5f};
    Three t{1.0f, 2.0f, 3.0f};
    Mixed m{0.25, 0.5f};
    printf("%g %g %g\n", one(o, 3.0f), three(t), mixed(m, o));
    printf("%g\n", many(One{1}, One{2}, One{3}, One{4}, One{5}, One{6}, One{7}, One{8}, One{9}, One{10}));
    float s = 0;
    for (int i = 0; i < 100; i++) s += one(One{i * 0.5f}, 2.0f);
    printf("%g\n", s);
}
