// Accesses through volatile lvalues are made as the program says, one
// for one (C11 5.1.2.3p6). The front end dropped the qualifier, and the
// passes joined such reads as any others: an equality chain read its
// operand once, `*p + *p` loaded once, two 32-bit members read one after
// the other became one 64-bit load. Each access is counted here through a
// guarded page: it faults, the handler opens the page and single-steps
// the instruction, the trap closes the page again.
#define _GNU_SOURCE
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <ucontext.h>

struct Port { int status, data; unsigned mode : 3, rate : 13; double level; float gain; short bytes[4]; struct { char low, high; } part; };

static struct Port *port;
static volatile int accesses;

static void onFault(int number, siginfo_t *info, void *context) {
    (void)number;
    (void)info;
    accesses++;
    mprotect(port, 4096, PROT_READ | PROT_WRITE);
    ((ucontext_t *)context)->uc_mcontext.gregs[REG_EFL] |= 0x100;
}
static void onStep(int number, siginfo_t *info, void *context) {
    (void)number;
    (void)info;
    mprotect(port, 4096, PROT_NONE);
    ((ucontext_t *)context)->uc_mcontext.gregs[REG_EFL] &= ~0x100L;
}

#define NOINLINE __attribute__((noinline))
// An equality chain: a read for each comparison made.
NOINLINE static int among(volatile int *p) { return *p == 1 || *p == 2 || *p == 7; }
NOINLINE static int noneOf(volatile int *p) { return *p != 1 && *p != 2; }
NOINLINE static int memberAmong(volatile struct Port *p) { return p->data == 1 || p->data == 2 || p->data == 3; }
// Reads of one place in one expression.
NOINLINE static int sum(volatile int *p) { return *p + *p; }
NOINLINE static double product(volatile struct Port *p) { return p->level * p->level + p->gain * p->gain; }
NOINLINE static int bits(volatile struct Port *p) { return p->mode * 10000 + p->rate; }
NOINLINE static int elements(volatile struct Port *p) { return p->bytes[1] * 10 + p->bytes[1] + p->part.low; }
// Two 32-bit members copied one after the other.
struct Pair { int a, b; };
NOINLINE static long halves(volatile struct Port *p) {
    struct Pair pair;
    pair.a = p->status;
    pair.b = p->data;
    return (long)pair.a * 1000 + pair.b;
}
NOINLINE static struct Pair copied(volatile struct Port *p) {
    struct Pair pair;
    pair.a = p->status;
    pair.b = p->data;
    return pair;
}
// Writes: each one made, what was written read again.
NOINLINE static int writes(volatile int *p) { *p = 5; *p = 6; *p = 7; return *p; }
NOINLINE static int updates(volatile struct Port *p) { p->data += 4; p->data++; --p->data; return p->data; }
NOINLINE static void rate(volatile struct Port *p) { p->rate = 77; p->mode = 5; }
// Reads whose value nothing uses, and a loop on one.
NOINLINE static void drained(volatile int *p) { *p; (void)*p; }
NOINLINE static int polled(volatile int *p) { int n = 0; while (*p == 7 && n < 5) n++; return n; }
// A pointer that is itself volatile, to memory that is not.
static struct Port *volatile current;

#define COUNT(name, format, ...) do { mprotect(port, 4096, PROT_NONE); accesses = 0; \
    __typeof__(__VA_ARGS__) value = __VA_ARGS__; int made = accesses; mprotect(port, 4096, PROT_READ | PROT_WRITE); \
    printf("%s " format ": %d\n", name, value, made); } while (0)

// Volatile locals, globals and parameters keep their values.
static volatile double level = 2.5;
static volatile _Bool flag;
NOINLINE static int parameter(volatile int p) { p += 3; p++; return p * p; }
NOINLINE static int throughPlain(void) {
    int plain = 3;
    volatile int *p = (volatile int *)&plain;
    *p = *p + *p;
    p[0]++;
    return plain;
}

int main(void) {
    struct sigaction action;
    memset(&action, 0, sizeof action);
    action.sa_flags = SA_SIGINFO;
    action.sa_sigaction = onFault;
    sigaction(SIGSEGV, &action, 0);
    action.sa_sigaction = onStep;
    sigaction(SIGTRAP, &action, 0);
    port = mmap(0, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    *port = (struct Port){ 7, 3, 4, 1000, 1.5, 2.5f, { 1, 2, 3, 4 }, { 5, 6 } };
    volatile int *status = &port->status;
    COUNT("among", "%d", among(status));
    COUNT("none of", "%d", noneOf(status));
    COUNT("member among", "%d", memberAmong(port));
    COUNT("sum", "%d", sum(status));
    COUNT("product", "%g", product(port));
    COUNT("bits", "%d", bits(port));
    COUNT("elements", "%d", elements(port));
    COUNT("halves", "%ld", halves(port));
    COUNT("copied", "%d", copied(port).b);
    COUNT("writes", "%d", writes(status));
    COUNT("updates", "%d", updates(port));
    COUNT("rate", "%d", (rate(port), 0));
    COUNT("drained", "%d", (drained(status), 0));
    COUNT("polled", "%d", polled(status));
    printf("%d %d %d\n", port->mode, port->rate, port->data);

    current = port;
    current->data = 8;
    level += 0.25;
    flag = 4;
    volatile struct Port local = { 1, 2, 3, 4, 5.5, 6.5f, { 7, 8, 9, 10 }, { 11, 12 } };
    local.bytes[2]++;
    local.rate -= 1;
    struct Port taken = local;
    volatile long table[2][2] = { { 1, 2 }, { 3, 4 } };
    printf("%d %g %d %d %d\n", current->data, level * level, flag, parameter(2), throughPlain());
    printf("%d %d %g %g %d %d %ld\n", taken.mode, taken.rate, taken.level, (double)taken.gain, taken.bytes[2], taken.part.high, table[0][1] * 10 + table[1][0]);
    return 0;
}
