/* The x87, SSE and AVX registers of a C program's threads on brixOS
   through mlxlibc (tools/check_brix_libc.sh), as tests/threads/
   vector_state_brixos.mlx checks them for a program in Mlx: WORKERS
   pthreads each keep values of their own in all sixteen vector registers
   (YMM0 to YMM15 where CPUID says AVX, which the kernel must then have
   enabled: CR4.OSXSAVE, XCR0 with x87, SSE and AVX; XMM0 to XMM15 on a
   processor without AVX) through ROUNDS rounds each of a spin (the
   timer's preemptions, a processor shared) and, on every other thread, a
   sleep (brixOS's wait until a deadline, made by the vector code itself:
   a call of the C library would be free to use the registers), and end
   with each value as it was. Meanwhile the main thread sends each of
   them SIGUSR1 after SIGUSR1 (pthread_kill: thread_event); where the
   signal interrupted the vector code the handler checks the ucontext_t:
   uc_mcontext.fpregs is Linux's fpstate (the XMM registers in the legacy
   area, the upper halves of the YMM registers where CPUID 0xD puts AVX's
   state, the software bytes at 464 with FP_XSTATE_MAGIC1, the sizes and
   XCR0's states, FP_XSTATE_MAGIC2 right after the area, UC_FP_XSTATE in
   uc_flags; without XSAVE FXSAVE's 512 bytes, no software bytes), then
   puts other values in every vector register before it returns (the
   thread's come back from the context).
   Prints what it checked and "vector state ok", and exits 0; on a
   failure, what failed. */
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ucontext.h>
#include <time.h>
#include <unistd.h>

enum { WORKERS = 6, ROUNDS = 400, SPIN = 20000, SLEEP = 1000000 };
/* brixOS's native calls (std.os.brix): clock_read and wait. */
enum { NATIVE_CLOCK_READ = 0x4020, NATIVE_WAIT = 0x4003 };
/* CPUID 1's ECX. */
#define XSAVE 0x4000000UL
#define OSXSAVE 0x8000000UL
#define AVX 0x10000000UL
/* Linux's fpstate: the legacy area's XMM0, the software bytes, the
   header's XSTATE_BV; uc_flags's UC_FP_XSTATE. */
#define FP_XMM 160
#define FP_SOFTWARE 464
#define FP_XSTATE_BV 512
#define FP_XSTATE_MAGIC1 0x46505853U
#define FP_XSTATE_MAGIC2 0x46505845U
#define UC_FP_XSTATE 1UL

/* The vector code (block: the values, where the registers go at the end,
   the rounds, the spin's turns, the sleep's nanoseconds, the two native
   calls' numbers, the progress counter, the phase: 1 with the registers
   loaded, 2 once they are stored). vs_probe(out): out[0] CPUID 1's ECX;
   with OSXSAVE out[1] XCR0, out[2] CPUID 0xD.0's EBX (XSAVE's bytes for
   XCR0), out[3] CPUID 0xD.2's EBX (AVX's offset). vs_fill_y and vs_fill_x
   put `values` in the sixteen registers. */
#define LOAD_Y \
    "vmovdqu 0(%rax), %ymm0\n" "vmovdqu 32(%rax), %ymm1\n" "vmovdqu 64(%rax), %ymm2\n" "vmovdqu 96(%rax), %ymm3\n" \
    "vmovdqu 128(%rax), %ymm4\n" "vmovdqu 160(%rax), %ymm5\n" "vmovdqu 192(%rax), %ymm6\n" "vmovdqu 224(%rax), %ymm7\n" \
    "vmovdqu 256(%rax), %ymm8\n" "vmovdqu 288(%rax), %ymm9\n" "vmovdqu 320(%rax), %ymm10\n" "vmovdqu 352(%rax), %ymm11\n" \
    "vmovdqu 384(%rax), %ymm12\n" "vmovdqu 416(%rax), %ymm13\n" "vmovdqu 448(%rax), %ymm14\n" "vmovdqu 480(%rax), %ymm15\n"
#define STORE_Y \
    "vmovdqu %ymm0, 0(%rax)\n" "vmovdqu %ymm1, 32(%rax)\n" "vmovdqu %ymm2, 64(%rax)\n" "vmovdqu %ymm3, 96(%rax)\n" \
    "vmovdqu %ymm4, 128(%rax)\n" "vmovdqu %ymm5, 160(%rax)\n" "vmovdqu %ymm6, 192(%rax)\n" "vmovdqu %ymm7, 224(%rax)\n" \
    "vmovdqu %ymm8, 256(%rax)\n" "vmovdqu %ymm9, 288(%rax)\n" "vmovdqu %ymm10, 320(%rax)\n" "vmovdqu %ymm11, 352(%rax)\n" \
    "vmovdqu %ymm12, 384(%rax)\n" "vmovdqu %ymm13, 416(%rax)\n" "vmovdqu %ymm14, 448(%rax)\n" "vmovdqu %ymm15, 480(%rax)\n"
#define LOAD_X \
    "movdqu 0(%rax), %xmm0\n" "movdqu 16(%rax), %xmm1\n" "movdqu 32(%rax), %xmm2\n" "movdqu 48(%rax), %xmm3\n" \
    "movdqu 64(%rax), %xmm4\n" "movdqu 80(%rax), %xmm5\n" "movdqu 96(%rax), %xmm6\n" "movdqu 112(%rax), %xmm7\n" \
    "movdqu 128(%rax), %xmm8\n" "movdqu 144(%rax), %xmm9\n" "movdqu 160(%rax), %xmm10\n" "movdqu 176(%rax), %xmm11\n" \
    "movdqu 192(%rax), %xmm12\n" "movdqu 208(%rax), %xmm13\n" "movdqu 224(%rax), %xmm14\n" "movdqu 240(%rax), %xmm15\n"
#define STORE_X \
    "movdqu %xmm0, 0(%rax)\n" "movdqu %xmm1, 16(%rax)\n" "movdqu %xmm2, 32(%rax)\n" "movdqu %xmm3, 48(%rax)\n" \
    "movdqu %xmm4, 64(%rax)\n" "movdqu %xmm5, 80(%rax)\n" "movdqu %xmm6, 96(%rax)\n" "movdqu %xmm7, 112(%rax)\n" \
    "movdqu %xmm8, 128(%rax)\n" "movdqu %xmm9, 144(%rax)\n" "movdqu %xmm10, 160(%rax)\n" "movdqu %xmm11, 176(%rax)\n" \
    "movdqu %xmm12, 192(%rax)\n" "movdqu %xmm13, 208(%rax)\n" "movdqu %xmm14, 224(%rax)\n" "movdqu %xmm15, 240(%rax)\n"
/* The rounds: ++*progress, the spin, and with a sleep clock_read(0) and
   wait(0, 0, then + sleep). */
#define ROUND_LOOP \
    "movq 64(%r8), %rax\nmovq $1, (%rax)\nmovq 16(%r8), %r9\n" \
    "1: testq %r9, %r9\njz 4f\nmovq 56(%r8), %rax\nincq (%rax)\nmovq 24(%r8), %rcx\n" \
    "2: testq %rcx, %rcx\njz 3f\ndecq %rcx\njmp 2b\n" \
    "3: movq 32(%r8), %r10\ntestq %r10, %r10\njz 5f\n" \
    "movq 40(%r8), %rax\nxorl %edi, %edi\nsyscall\naddq %rax, %r10\n" \
    "movq 48(%r8), %rax\nxorl %edi, %edi\nxorl %esi, %esi\nmovq %r10, %rdx\nsyscall\n" \
    "5: decq %r9\njmp 1b\n4: movq 8(%r8), %rax\n"
__asm__(
    ".text\n"
    ".globl vs_probe\nvs_probe:\n"
    "pushq %rbx\nmovq %rdi, %r8\nmovl $1, %eax\nxorl %ecx, %ecx\ncpuid\nmovq %rcx, 0(%r8)\n"
    "xorl %eax, %eax\nmovq %rax, 8(%r8)\nmovq %rax, 16(%r8)\nmovq %rax, 24(%r8)\n"
    "testl $0x8000000, %ecx\njz 1f\nxorl %ecx, %ecx\nxgetbv\nshlq $32, %rdx\norq %rdx, %rax\nmovq %rax, 8(%r8)\n"
    "movl $13, %eax\nxorl %ecx, %ecx\ncpuid\nmovq %rbx, 16(%r8)\n"
    "movl $13, %eax\nmovl $2, %ecx\ncpuid\nmovq %rbx, 24(%r8)\n"
    "1: popq %rbx\nret\n"
    ".globl vs_run_y\nvs_run_y:\n"
    "movq %rdi, %r8\nmovq 0(%r8), %rax\n" LOAD_Y ROUND_LOOP STORE_Y
    "movq 64(%r8), %rax\nmovq $2, (%rax)\nvzeroupper\nxorl %eax, %eax\nret\n"
    ".globl vs_run_x\nvs_run_x:\n"
    "movq %rdi, %r8\nmovq 0(%r8), %rax\n" LOAD_X ROUND_LOOP STORE_X
    "movq 64(%r8), %rax\nmovq $2, (%rax)\nxorl %eax, %eax\nret\n"
    ".globl vs_fill_y\nvs_fill_y:\n"
    "movq %rdi, %rax\n" LOAD_Y "ret\n"
    ".globl vs_fill_x\nvs_fill_x:\n"
    "movq %rdi, %rax\n" LOAD_X "ret\n");

long vs_probe(unsigned long *out);
long vs_run_y(unsigned long *block);
long vs_run_x(unsigned long *block);
long vs_fill_y(const unsigned long *values);
long vs_fill_x(const unsigned long *values);

struct worker {
    unsigned long values[64], out[64], block[9];
    volatile unsigned long progress, phase;
    pthread_t thread;
    volatile int ready;
    volatile long signals, checked;
    volatile int failure;
};

static struct worker workers[WORKERS];
static unsigned long garbage[64];
static int wide;              /* AVX: YMM registers (32 bytes), or XMM (16) */
static int xsaved;            /* the kernel keeps the state by XSAVE (OSXSAVE) */
static unsigned long xcr0, state_size, avx_offset;
static volatile long stray;

static unsigned long pattern(int t, int r, int q) {
    return 0xC000000000000000UL | ((unsigned long)(t + 1) << 40) | ((unsigned long)r << 24) | ((unsigned long)q << 8) | 0x5A;
}

static int per_register(void) { return wide ? 4 : 2; }

static unsigned long word(const unsigned char *at) { unsigned long v; memcpy(&v, at, 8); return v; }
static unsigned word32(const unsigned char *at) { unsigned v; memcpy(&v, at, 4); return v; }

static struct worker *me(void) {
    pthread_t self = pthread_self();
    for (int i = 0; i < WORKERS; i++)
        if (workers[i].ready && pthread_equal(workers[i].thread, self)) return &workers[i];
    return 0;
}

/* The ucontext_t against the worker's values (`w` inside its vector
   code): 0, or what differs. */
static int check(struct worker *w, ucontext_t *uc) {
    const unsigned char *fp = (const unsigned char *)uc->uc_mcontext.fpregs;
    if (!fp) return 1;
    int n = per_register();
    for (int r = 0; r < 16; r++) {
        if (word(fp + FP_XMM + 16 * r) != w->values[r * n] || word(fp + FP_XMM + 16 * r + 8) != w->values[r * n + 1]) return 20 + r;
        if (wide && (word(fp + avx_offset + 16 * r) != w->values[r * n + 2] || word(fp + avx_offset + 16 * r + 8) != w->values[r * n + 3])) return 40 + r;
    }
    if (xsaved) {
        if (!(uc->uc_flags & UC_FP_XSTATE)) return 60;
        if (word32(fp + FP_SOFTWARE) != FP_XSTATE_MAGIC1) return 61;
        if (word32(fp + FP_SOFTWARE + 4) != state_size + 4) return 62;
        if (word(fp + FP_SOFTWARE + 8) != xcr0) return 63;
        if (word32(fp + FP_SOFTWARE + 16) != state_size) return 64;
        if (word32(fp + state_size) != FP_XSTATE_MAGIC2) return 65;
        if (wide && (word(fp + FP_XSTATE_BV) & 7) != 7) return 66;
    } else {
        if (uc->uc_flags & UC_FP_XSTATE) return 67;
        if (word32(fp + FP_SOFTWARE) != 0) return 68;
    }
    return 0;
}

/* SIGUSR1 on a worker: its ucontext_t checked when the signal interrupted
   the vector code with the registers loaded (its rip in vs_run_y or
   vs_run_x, the phase 1; not a handler already under way), then other
   values in every vector register. */
static void on_usr1(int number, siginfo_t *info, void *context) {
    (void)number;
    (void)info;
    struct worker *w = me();
    if (!w) { stray++; return; }
    ucontext_t *uc = context;
    w->signals++;
    uintptr_t rip = (uintptr_t)uc->uc_mcontext.gregs[REG_RIP];
    if (rip >= (uintptr_t)vs_run_y && rip < (uintptr_t)vs_fill_y && __atomic_load_n(&w->phase, __ATOMIC_ACQUIRE) == 1) {
        int failed = check(w, uc);
        if (failed && !w->failure) w->failure = failed;
        w->checked++;
    }
    if (wide) vs_fill_y(garbage);
    else vs_fill_x(garbage);
}

static void *run(void *argument) {
    struct worker *w = argument;
    int index = (int)(w - workers);
    int n = per_register();
    for (int r = 0; r < 16; r++)
        for (int q = 0; q < n; q++) {
            w->values[r * n + q] = pattern(index, r, q);
            w->out[r * n + q] = 0;
        }
    w->block[0] = (unsigned long)w->values;
    w->block[1] = (unsigned long)w->out;
    w->block[2] = ROUNDS;
    w->block[3] = SPIN;
    w->block[4] = index % 2 ? SLEEP : 0;
    w->block[5] = NATIVE_CLOCK_READ;
    w->block[6] = NATIVE_WAIT;
    w->block[7] = (unsigned long)&w->progress;
    w->block[8] = (unsigned long)&w->phase;
    w->thread = pthread_self();
    __atomic_store_n(&w->ready, 1, __ATOMIC_RELEASE);
    if (wide) vs_run_y(w->block);
    else vs_run_x(w->block);
    for (int r = 0; r < 16 * n; r++)
        if (w->out[r] != w->values[r] && !w->failure) w->failure = 100 + r / n;
    return 0;
}

int main(void) {
    unsigned long probed[4] = { 0, 0, 0, 0 };
    vs_probe(probed);
    unsigned long ecx = probed[0];
    xcr0 = probed[1];
    state_size = probed[2];
    avx_offset = probed[3];
    if ((ecx & XSAVE) && !(ecx & OSXSAVE)) { printf("the processor has XSAVE, the kernel did not set CR4.OSXSAVE\n"); return 3; }
    if ((ecx & AVX) && (!(ecx & OSXSAVE) || (xcr0 & 7) != 7)) { printf("the processor has AVX, XCR0 does not have x87, SSE and AVX: 0x%lx\n", xcr0); return 4; }
    wide = (ecx & AVX) != 0;
    xsaved = (ecx & OSXSAVE) != 0;
    if (wide && (avx_offset < 576 || state_size < avx_offset + 256)) { printf("CPUID 0xD does not place AVX's state\n"); return 5; }
    for (int k = 0; k < 64; k++) garbage[k] = 0xDEADBEEF00000000UL | (unsigned long)k;

    struct sigaction action;
    memset(&action, 0, sizeof(action));
    action.sa_sigaction = on_usr1;
    action.sa_flags = SA_RESTART | SA_SIGINFO;
    sigemptyset(&action.sa_mask);
    if (sigaction(SIGUSR1, &action, 0) != 0) { printf("sigaction SIGUSR1 failed\n"); return 2; }
    pthread_t threads[WORKERS];
    for (int k = 0; k < WORKERS; k++)
        if (pthread_create(&threads[k], 0, run, &workers[k]) != 0) { printf("pthread_create failed\n"); return 6; }
    /* SIGUSR1 to each worker inside its vector code, until all are out of
       it. */
    long sent = 0;
    struct timespec pause = { 0, 2000000 };
    for (;;) {
        int inside = 0;
        for (int k = 0; k < WORKERS; k++) {
            struct worker *w = &workers[k];
            unsigned long phase = __atomic_load_n(&w->phase, __ATOMIC_ACQUIRE);
            if (phase != 2) inside++;
            if (phase == 1 && __atomic_load_n(&w->ready, __ATOMIC_ACQUIRE) && pthread_kill(w->thread, SIGUSR1) == 0) sent++;
        }
        if (!inside) break;
        nanosleep(&pause, 0);
    }
    for (int k = 0; k < WORKERS; k++) pthread_join(threads[k], 0);

    int failures = 0;
    long signals = 0, checked = 0;
    unsigned long rounds = 0;
    for (int k = 0; k < WORKERS; k++) {
        struct worker *w = &workers[k];
        if (w->failure) {
            printf("thread %d failed: %d (20+r: XMMr in fpregs, 40+r: YMMr's upper half there, 60-68: uc_flags, the software bytes or the header, 100+r: register r at the end)\n", k, w->failure);
            failures++;
        }
        signals += w->signals;
        checked += w->checked;
        rounds += w->progress;
    }
    if (rounds != (unsigned long)WORKERS * ROUNDS) { printf("the threads ran %lu rounds\n", rounds); failures++; }
    if (!checked) { printf("no signal came while a thread was in its vector code\n"); failures++; }
    if (stray) { printf("%ld signals on no worker\n", stray); failures++; }
    if (failures) return 8;
    if (xsaved) printf("XSAVE: XCR0 0x%lx, %lu bytes of state, UC_FP_XSTATE and the software bytes in fpregs\n", xcr0, state_size);
    else printf("FXSAVE: 512 bytes of state in fpregs\n");
    printf("%d threads kept their %s registers through %d rounds each of spins and sleeps and %ld signals (%ld inside the vector code, their ucontext_t checked; %ld sent)\n",
           WORKERS, wide ? "YMM" : "XMM", ROUNDS, signals, checked, sent);
    printf("vector state ok\n");
    return 0;
}
