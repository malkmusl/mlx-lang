// Epoch 112: a copy or bitcast whose result is a float moves its bits
// between registers (movd/movq) rather than through a slot: a struct of
// one float passed by value, the bits of a float read as an integer and
// back, a union, unions of a double.
#include <stdio.h>
#include <string.h>
struct Zoom { float value; };
struct Width { float value; };
__attribute__((noinline)) int evaluate(const Width& w, Zoom zoom, float scale) {
    float v = w.value * zoom.value;
    float minimum = 1.0f / scale;
    if (v > 0 && v < minimum) v = minimum;
    else v = __builtin_floorf(v * scale) / scale;
    double d = (double)v * 64.0;
    if (d >= 2147483647.0) return 2147483647;
    if (d <= -2147483648.0) return -2147483647 - 1;
    return (int)d;
}
__attribute__((noinline)) unsigned bitsOf(float f) { unsigned u; memcpy(&u, &f, 4); return u; }
__attribute__((noinline)) float fromBits(unsigned u) { float f; memcpy(&f, &u, 4); return f; }
__attribute__((noinline)) unsigned long long bitsOfDouble(double d) { unsigned long long u; memcpy(&u, &d, 8); return u; }
__attribute__((noinline)) double fromBitsDouble(unsigned long long u) { double d; memcpy(&d, &u, 8); return d; }
union Pun { float f; unsigned u; };
__attribute__((noinline)) float flipSign(float f) { Pun p; p.f = f; p.u ^= 0x80000000u; return p.f; }
__attribute__((noinline)) float nextUp(float f) { unsigned u = bitsOf(f); return fromBits(u + 1) - f; }
__attribute__((noinline)) Zoom twice(Zoom z) { Zoom r = { z.value * 2.0f }; return r; }
__attribute__((noinline)) float sum(Zoom a, Zoom b, Zoom c) { return twice(a).value + b.value * c.value; }
int main() {
    Width w = { 2.5f };
    Zoom z = { 1.5f };
    int a = evaluate(w, z, 2.0f);
    Width tiny = { 0.1f };
    int b = evaluate(tiny, z, 2.0f);
    unsigned c = bitsOf(-3.25f);
    float d = fromBits(0x40490fdbu);
    unsigned long long e = bitsOfDouble(1.0 / 3.0);
    double f = fromBitsDouble(0x400921fb54442d18ull);
    float g = flipSign(7.75f);
    float h = nextUp(1.0f) * 8388608.0f;
    float i = sum(z, Zoom{ 3.0f }, Zoom{ 0.5f });
    printf("%d %d %08x %.6f %016llx %.12f %.3f %.3f %.3f\n", a, b, c, d, e, f, g, h, i);
    return 0;
}
