#include <stdio.h>
#include <string.h>
typedef int v4si __attribute__((vector_size(16)));
typedef float v4sf __attribute__((vector_size(16)));
typedef __attribute__((vector_size(16))) unsigned short v8hu;
typedef unsigned char __attribute__((vector_size(16))) v16qu;
typedef double v2df __attribute__((vector_size(16)));
static void pi(const char *n, v4si v) { printf("%s %d %d %d %d\n", n, v[0], v[1], v[2], v[3]); }
static void pf(const char *n, v4sf v) { printf("%s %g %g %g %g\n", n, v[0], v[1], v[2], v[3]); }
int main(void) {
    v4si a = {1, -2, 3, 0x7fffffff}, b = {10, 20, -30, 1};
    pi("add", a + b); pi("sub", a - b); pi("mul", a * b); pi("and", a & b); pi("or", a | b); pi("xor", a ^ b);
    pi("shl", a << 3); pi("shr", a >> 1); pi("neg", -a); pi("not", ~a);
    pi("eq", a == b); pi("ne", a != b); pi("lt", a < b); pi("le", a <= b); pi("gt", a > b); pi("ge", a >= b);
    pi("div", a / b); pi("mod", a % b); pi("sc", a + 5); pi("cs", 100 - a);
    v4sf x = {1.5f, -0.0f, 3.25f, 1e30f}, y = {2.0f, 0.0f, -1.0f, 1e30f};
    pf("fadd", x + y); pf("fsub", x - y); pf("fmul", x * y); pf("fdiv", x / y); pf("fneg", -x);
    pi("feq", x == y); pi("flt", x < y); pi("fge", x >= y); pi("fne", x != y);
    pf("fs", x * 2.0f);
    v4si c = a; c += b; c <<= 2; pi("comp", c);
    c[2] = 77; pi("idx", c);
    v4sf z = (v4sf)a; v4si w = (v4si)x; pi("cast", w);
    printf("%zu %zu %zu\n", sizeof(v4si), _Alignof(v4sf), sizeof(v8hu));
    v8hu h = {1, 2, 3, 65535, 5, 6, 7, 8}; h = h * h + 1; printf("h %u %u\n", h[3], h[7]);
    v8hu hc = h > 20; printf("hc %d %d %d\n", (short)hc[0], (short)hc[3], (short)hc[7]);
    v16qu q = {250, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 200}; q = q + q; q = q >> 1; printf("q %u %u %u\n", q[0], q[1], q[15]);
    v16qu qc = q < 100; printf("qc %d %d\n", (signed char)qc[0], (signed char)qc[1]);
    v2df d = {1.5, 2.5}; d = d * d - 1.0; printf("d %g %g\n", d[0], d[1]);
    (void)z;
    return 0;
}
