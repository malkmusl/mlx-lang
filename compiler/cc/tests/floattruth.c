// A floating constant is true when it compares unequal to 0 (C11
// 6.5.3.3p5, 6.5.13, 6.5.15), not when its integer part is not 0; so is
// an address.
#include <stdio.h>
#include <stdbool.h>
#define OPACITY 0.5
static const int visible = OPACITY ? 1 : 2;
static const int hidden = !OPACITY;
static const int both = OPACITY && 1;
static const int either = 0.0 || 0.25;
static const int negativeZero = -0.0 ? 1 : 2;
static const int notZero = !-0.0f;
static const int tiny = 1e-300 && 4e-320 && 1e-40f;
static const double chosen = 0.1f ? 0.5 : 1.5;
static const bool flag = 0.25 && 0.75;
static const bool converted = 0.25, none = -0.0;
static const int infinite = 1e308 * 10 ? 1 : 0, noNumber = 0.0 / 0.0 ? 1 : 0;
static int object;
static int function(void) { return 1; }
static const int named = &object ? 3 : 4, called = !function, folded = function && &object;
static const int whole = 3 ? 5 : 6, nothing = !3;
enum { Visible = OPACITY ? 1 : 0 };
static char sized[OPACITY ? 3 : 5];
struct Style { int on : 2; double alpha; };
static struct Style style = {OPACITY ? 1 : 0, !OPACITY ? 1.0 : 0.25};
int main(void) {
    volatile double opacity = OPACITY, minus = -0.0;
    printf("%d %d %d %d %d %d\n", visible, hidden, both, either, Visible, (int)sizeof sized);
    printf("%d %d %d %g %d %d %d\n", negativeZero, notZero, tiny, chosen, flag, converted, none);
    printf("%d %d %d %d %d %d %d\n", infinite, noNumber, named, called, folded, whole, nothing);
    printf("%d %g\n", style.on, style.alpha);
    printf("%d %d %d %d\n", opacity ? 1 : 2, !opacity, opacity && 1, minus ? 1 : 2);
    switch (visible) { case OPACITY ? 1 : 2: printf("one\n"); break; default: printf("other\n"); }
    if (OPACITY) printf("shown\n");
    while (!OPACITY) printf("never\n");
    return 0;
}
