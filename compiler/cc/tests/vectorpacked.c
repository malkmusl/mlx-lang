// A GCC vector's operation is the packed instruction (tools/check_cc.sh
// looks for paddd, mulps and pcmpgtw in the object, and for none of
// them with MLX_CC_VECTOR_LANES=1).
typedef int i4 __attribute__((vector_size(16)));
typedef float f4 __attribute__((vector_size(16)));
typedef short s8 __attribute__((vector_size(16)));
i4 add(i4 a, i4 b) { return a + b; }
f4 mul(f4 a, f4 b) { return a * b; }
s8 greater(s8 a, s8 b) { return a > b; }
int printf(const char *, ...);
int main(void) {
    i4 a = add((i4){1, 2, 3, 4}, (i4){10, 20, 30, 40});
    f4 m = mul((f4){1.5f, 2, 3, 4}, (f4){2, 2, 2, 0.5f});
    s8 g = greater((s8){1, 5, -3, 4, 0, 0, 7, -8}, (s8){0, 5, -4, 9, 0, -1, 7, 8});
    printf("%d %d %g %g %d %d %d %d\n", a[0], a[3], m[0], m[3], g[0], g[1], g[2], g[7]);
    return 0;
}
