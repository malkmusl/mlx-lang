// A jump out of a statement expression in the middle of an expression:
// what the expression had pushed on the stack is given back, or a loop of
// such jumps runs out of stack and a call after them has it misaligned.
#include <stdio.h>

__attribute__((noinline)) static unsigned long frame(void) { return (unsigned long)__builtin_frame_address(0); }
static int f(int a, int b, int c) { return a * 100 + b * 10 + c; }

int main(int argc, char **argv) {
    int r = 0, k = 0;
    unsigned long before = frame();
    for (int i = 0; i < 3; i++) r = i + ({ if (argc) break; 1; });
    printf("%g %d\n", 1.5 * argc, frame() == before);
    for (int i = 0; i < 1000001; i++) r = f(i, 2, ({ if (argc) continue; 1; }));
    printf("%g %d\n", 1.5 * argc, frame() == before);
again:
    r = k * ({ if (k++ < 101) goto again; k; });
    printf("%d %g %d\n", r, 1.5 * argc, frame() == before);
    // Jumps that stay inside the statement expression, words around it.
    r = 1 + ({ int z = 0; for (int j = 0; j < 5; j++) z += j * ({ if (j == 3) break; j; }); z; });
    printf("%d %g %d\n", r, 1.5 * argc, frame() == before);
    r = 1 + ({ int z = 0; back: z++; z += 1 + ({ if (z < 20) goto back; 2; }); z; });
    printf("%d %g %d\n", r, 1.5 * argc, frame() == before);
    switch (argc) { default: r = 3 * ({ if (k) break; 2; }); }
    printf("%d %g %d\n", r, 1.5 * argc, frame() == before);
    r = 7 - f(1, ({ goto out; 1; }), 3);
out:
    printf("%d %g %d\n", r, 1.5 * argc, frame() == before);
    return 0;
}
