/* tools/check_crash_report.sh: a leaf mlx-cc compiles without a frame
   (leaf) crashes, called by code that keeps no frame pointer (rbp zeroed
   around a direct call, as C built without frame pointers leaves it).
   std.crash finds the leaf's caller at rsp, and the chain along rbp ends
   at once: the words on the stack that point into code still stand in,
   so outer and main are named. */
#include <stdio.h>

int leaf(int *p) { return *p + 1; }

int trampoline(int *p) {
    int r;
    __asm__ volatile("push %%rbp\n\txor %%ebp, %%ebp\n\tcall leaf\n\tpop %%rbp" : "=a"(r) : "D"(p) : "rsi", "rcx", "rdx", "r8", "r9", "r10", "r11", "memory");
    return r;
}

int outer(int *p) { return trampoline(p) * 2; }

int main(void) {
    printf("about to crash\n");
    fflush(stdout);
    return outer((int *)0);
}
