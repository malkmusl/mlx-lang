// Instructions written as asm without operands stand between what comes
// before and after them; __builtin_trap ends the run where it stands, a
// written ud2 goes on when a signal handler steps over it.
#define _GNU_SOURCE
#include <signal.h>
#include <setjmp.h>
#include <stdio.h>
#include <ucontext.h>
#define N __attribute__((noinline))
static int steps, caught;
static jmp_buf out;
static void onTrap(int number, siginfo_t *info, void *context) {
    caught++;
    if (steps) ((ucontext_t *)context)->uc_mcontext.gregs[REG_RIP] += 2;
    else siglongjmp(out, 1);
}
N int at(const int *p, unsigned n, unsigned i) {
    if (i >= n) __builtin_trap();
    return p[i];
}
N int sum(const int *p, unsigned n, unsigned reach) {
    int s = 0;
    for (unsigned i = 0; i < reach; i++) {
        if (i >= n) __builtin_trap();
        s += p[i];
    }
    return s;
}
N int over(int x) {
    int y = x * 3;
    __asm__ volatile("ud2");
    return y + 1;
}
N int spins(int *flag, int n) {
    int k = 0;
    while (k < n) {
        __asm__ volatile("pause");
        *flag = k++;
        __asm__ volatile("mfence");
        k += *flag & 1;
        __asm__ volatile("nop");
    }
    return k;
}
N float halves(const float *p, int n) {
    float s = 0;
    for (int i = 0; i < n; i++) {
        if (p[i] < 0) __asm__ volatile("int3");
        s += p[i] * 0.5f;
    }
    return s;
}
N int never(int x) { if (x > 0) return x; __builtin_trap(); }
int main(void) {
    struct sigaction action = { 0 };
    action.sa_sigaction = onTrap;
    action.sa_flags = SA_SIGINFO | SA_NODEFER;
    sigaction(SIGILL, &action, 0);
    int p[4] = { 5, 6, 7, 8 }, flag = 0;
    float f[3] = { 1, 2, 3.5f };
    printf("%d %d %d\n", at(p, 4, 3), sum(p, 4, 4), never(9));
    if (!sigsetjmp(out, 1)) printf("%d\n", at(p, 4, 4)); else puts("trapped");
    if (!sigsetjmp(out, 1)) printf("%d\n", sum(p, 3, 4)); else puts("trapped");
    if (!sigsetjmp(out, 1)) printf("%d\n", never(-1)); else puts("trapped");
    steps = 1;
    printf("%d %d\n", over(4), caught);
    printf("%d %d %g\n", spins(&flag, 7), flag, halves(f, 3));
    return 0;
}
