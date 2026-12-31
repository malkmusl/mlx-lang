// asm statements without an instruction (WTF::compilerFence and opaque,
// JavaScriptCore's ensureStillAliveHere, a benchmark's DoNotOptimize) and
// the signal fences do what they say: "memory" is a barrier no load or
// store crosses, made of no code; the operands are evaluated once each;
// what "+r" and "=r"/"0" give back is unknown to the optimizer; a value
// given to an asm is in a register or in the frame until there, so that a
// collector scanning the stack and the callee-saved registers finds it.
// tools/check_cc.sh looks at the functions' instructions, beside each the
// neighbour without the barrier, where the optimizer still does its work.
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define FENCE() asm volatile("" ::: "memory")
#define NOINLINE __attribute__((noinline))

int flag;
struct pair { int a, b; long c; };
struct pair shared;

// A load is made again after the barrier, once without.
NOINLINE int load_fenced(int *p) { int a = *p; FENCE(); return a * 3 + *p; }
NOINLINE int load_plain(int *p) { int a = *p; return a * 3 + *p; }
NOINLINE int load_basic(int *p) { int a = *p; asm(""); return a * 3 + *p; }
NOINLINE int load_signal(int *p) { int a = *p; __atomic_signal_fence(__ATOMIC_SEQ_CST); return a * 3 + *p; }
NOINLINE int load_thread(int *p) { int a = *p; __atomic_thread_fence(__ATOMIC_SEQ_CST); return a * 3 + *p; }
// (An atomic load of another place that acquires: what another thread
// wrote before its release is seen after it.)
NOINLINE int load_acquire(int *p, int *ready) { int a = *p; __atomic_load_n(ready, __ATOMIC_ACQUIRE); return a * 3 + *p; }
// (No "memory": the asm says it touches none.)
NOINLINE int load_keeps(int *p) { int a = *p; asm volatile("" : : "r"(a)); return a * 3 + *p; }
static inline __attribute__((always_inline)) void compilerFence(void) { FENCE(); }
NOINLINE int load_inlined(struct pair *p) { int a = p->a; compilerFence(); return a * 3 + p->a; }
NOINLINE int load_after_store(int *p) { *p = 5; FENCE(); return *p; }
NOINLINE int load_of_store(int *p) { *p = 5; return *p; }
// A loop waiting on a place another thread or a handler writes.
NOINLINE long load_loop(int *p, long n) { long s = 0; for (long i = 0; i < n; i++) { s += *p; FENCE(); } return s; }
// A load of every turn, one before the loop.
NOINLINE long load_turns(struct pair *p, long n) { long s = p->c; for (long i = 0; i < n; i++) { FENCE(); s += p->c; } return s; }
NOINLINE long load_once(struct pair *p, long n) { long s = p->c; for (long i = 0; i < n; i++) s += p->c; return s; }
// A barrier in one arm: made again there.
NOINLINE int load_arm(int *p, int c, int *q) { int a = *p; if (c) { FENCE(); *q = *p; } return a; }
NOINLINE int load_plain_arm(int *p, int c, int *q) { int a = *p; if (c) *q = *p; return a; }
// A reader of a sequence lock (WTF's SequenceLocked): the count again
// behind the values.
NOINLINE long load_sequence(long *count, struct pair *p) {
    long before, sum;
    do { before = *count; FENCE(); sum = p->a + p->c; FENCE(); } while (before != *count);
    return sum;
}

// Stores on both sides stay, and in their order.
NOINLINE void store_fenced(struct pair *p) { p->a = 1; FENCE(); p->a = 2; }
NOINLINE void store_order(struct pair *p) { p->b = 1; FENCE(); p->a = 2; FENCE(); p->b = 3; }

// A local another function has the address of is memory; one nobody has
// is not.
int *kept;
NOINLINE void keep(int *p) { kept = p; *p = 3; }
NOINLINE int local_escaped(void) { int v; keep(&v); v = 7; FENCE(); return v; }
NOINLINE int local_private(void) { int v = 7; FENCE(); return v; }
NOINLINE long struct_escaped(struct pair *out) { struct pair v = {1, 2, 3}; kept = &v.a; FENCE(); long s = v.a + v.b + v.c; kept = 0; *out = v; return s; }
NOINLINE long struct_private(void) { struct pair v = {1, 2, 3}; FENCE(); return v.a + v.b + v.c; }

// What an asm gives back is not what went in, for the optimizer.
NOINLINE int opaque_constant(void) { int x = 5; asm("" : "+r"(x)); return x * 7; }
NOINLINE int plain_constant(void) { int x = 5; asm volatile("" : : "r"(x)); return x * 7; }
NOINLINE int opaque_tied(void) { int x = 5, y; asm("" : "=r"(y) : "0"(x)); return x == y ? y * 7 : -1; }
NOINLINE long opaque_same(long v) { long w = v; asm volatile("" : "+r"(w) : :); return w - v; }
NOINLINE long plain_same(long v) { long w = v; asm volatile("" : : "r"(w)); return w - v; }
static inline __attribute__((always_inline)) struct pair *opaque(struct pair *p) { asm("" : "+r"(p)); return p; }
NOINLINE int opaque_address(struct pair *p) { int a = p->a; return a * 3 + opaque(p)->a; }
NOINLINE double opaque_double(double d) { asm("" : "+x"(d)); return d * 2; }
// Memory operands: the place is read and written there.
NOINLINE int memory_operand(int v) { int x = v; asm volatile("" : "+m"(x)); return x; }
NOINLINE int memory_or_register(int v) { int x = v; asm volatile("" : "+m,r"(x) : : "memory"); return x; }
NOINLINE long memory_struct(long c) { struct pair x = {1, 2, c}; asm volatile("" : : "m"(x) : "memory"); return x.c + x.a; }

// The operands, each evaluated once, in their order.
static int calls, order;
static int called(int which) { calls++; order = order * 10 + which; return which; }
static int cells[8] = {10, 11, 12, 13, 14, 15, 16, 17};
static int at;
static int *next(void) { calls++; return &cells[at++]; }
NOINLINE void operands(void) {
    calls = order = 0;
    asm volatile("" : : "r"(called(1)), "g"(called(2)) : "memory");
    asm volatile("" : : "i"(3), "rm"(called(3)));
    printf("inputs %d %d\n", calls, order);
    calls = at = 0;
    asm volatile("" : "+r"(*next()) : : "memory");
    printf("in and out %d %d %d\n", calls, at, cells[0]);
    asm volatile("" : "=r"(*next()) : "0"(called(9)) : "memory");
    printf("tied %d %d %d\n", calls, at, cells[1]);
    int *p = cells + 2;
    asm volatile("" : "+r"(*p++));
    asm volatile("" : "+m"(*p++));
    printf("moved %d %d %d\n", (int)(p - cells), cells[2], cells[3]);
    calls = at = 0;
    asm volatile("addl $5, %0" : "+r"(*next()));
    printf("an instruction's %d %d %d %d\n", calls, at, cells[0], cells[1]);
    unsigned char byte = 0xf1;
    short half = -2;
    _Bool truth = 1;
    float single = 1.5f;
    enum { ONE = 1, TWO } number = TWO;
    asm("" : "+r"(byte), "+r"(half), "+q"(truth), "+x"(single), "+r"(number));
    printf("%d %d %d %g %d\n", byte, half, truth, single, number);
}
// An instruction of no operands given some (a crash's reasons, for a
// debugger): they are evaluated before it. (Not called.)
NOINLINE void crash(int reason) { asm volatile("int3" : : "r"(called(reason)), "r"(called(2))); }

// A mark a collector would look for: a pointer that is nowhere but in the
// function that holds it. `sweep` clears the stack below, then looks for
// it from its own frame up to main's, and in the callee-saved registers
// (as JavaScriptCore's MachineStackMarker, whose RegisterState these
// asm statements are).
struct cell { long values[4]; };
static uintptr_t hidden;
static uintptr_t *stack_top;
static int found;
struct registers { uint64_t rbx, r12, r13, r14, r15; };
#define SAVE_REG(name, where) asm volatile("movq %%" #name ", %0" : "=m"(where) : : "memory")
NOINLINE static void look(uintptr_t *from) {
    found = 0;
    for (uintptr_t *p = from; p < stack_top; p++) if (~*p == hidden) found = 1;
}
NOINLINE static void sweep(void) {
    struct registers registers;
    SAVE_REG(rbx, registers.rbx);
    SAVE_REG(r12, registers.r12);
    SAVE_REG(r13, registers.r13);
    SAVE_REG(r14, registers.r14);
    SAVE_REG(r15, registers.r15);
    look((uintptr_t *)&registers);
}
NOINLINE static struct cell *make(long v) {
    struct cell *c = malloc(sizeof *c);
    for (int i = 0; i < 4; i++) c->values[i] = v + i;
    hidden = ~(uintptr_t)c;
    return c;
}
NOINLINE long alive_kept(long v) {
    struct cell *c = make(v);
    long *inside = &c->values[2];
    sweep();
    long result = *inside;
    asm volatile("" : : "g"(c) : "memory");
    return result;
}
struct scope { struct cell *cell; };
static inline void leave(struct scope *s) { asm volatile("" : : "r"((uintptr_t)s->cell) : "memory"); }
NOINLINE long alive_scope(long v, int n) {
    struct scope s __attribute__((cleanup(leave))) = { make(v) };
    long *inside = s.cell->values + 1, sum = 0;
    for (int i = 0; i < n; i++) { sweep(); sum += inside[i] * found; }
    return sum;
}
// (The neighbour: only the pointer into the cell is kept.)
NOINLINE long alive_dropped(long v, int n) {
    struct scope s = { make(v) };
    long *inside = s.cell->values + 1, sum = 0;
    for (int i = 0; i < n; i++) { sweep(); sum += inside[i]; }
    return sum;
}

// The callee-saved registers as an asm sees them: the caller's.
uint64_t seen[5];
NOINLINE void see(void) {
    struct registers registers;
    SAVE_REG(rbx, registers.rbx);
    SAVE_REG(r12, registers.r12);
    SAVE_REG(r13, registers.r13);
    SAVE_REG(r14, registers.r14);
    SAVE_REG(r15, registers.r15);
    memcpy(seen, &registers, sizeof seen);
}
// JavaScriptCore's callWithCurrentThreadState: a collector scans the copy
// of the registers and the stack from a local of this function up. What
// its caller has in a callee-saved register is in one of the two, though
// the function has values of its own to keep over its calls. (`visited`
// gets a bit for each of the five with_registers holds.)
struct state { uintptr_t *top, *origin; struct registers *registers; };
int visited;
NOINLINE void visit(struct state *state) {
    visited = 0;
    for (int i = 0; i < 5; i++) {
        uintptr_t mark = 0x1111 * (i + 1);
        for (uintptr_t *p = state->top; p < state->origin; p++) if (*p == mark) visited |= 1 << i;
        for (int k = 0; k < 5; k++) if ((&state->registers->rbx)[k] == mark) visited |= 1 << i;
    }
}
NOINLINE uintptr_t *stack_origin(void) { return stack_top; }
NOINLINE int current_state(void (*call)(struct state *), int turns) {
    struct state state;
    state.top = (uintptr_t *)&state;
    state.origin = stack_origin();
    struct registers registers;
    SAVE_REG(rbx, registers.rbx);
    SAVE_REG(r12, registers.r12);
    SAVE_REG(r13, registers.r13);
    SAVE_REG(r14, registers.r14);
    SAVE_REG(r15, registers.r15);
    state.registers = &registers;
    for (int i = 0; i < turns; i++) call(&state);
    return turns;
}
// Calls `see` with 0x1111 in rbx, 0x2222 in r12, ... (all of them pushed
// and put back around it), then `writes`, below, which is to leave them so:
// how many of them it did not.
int with_registers(void);
asm(".text\n.globl with_registers\n.type with_registers, @function\nwith_registers:\n"
    "pushq %rbx\npushq %r12\npushq %r13\npushq %r14\npushq %r15\n"
    "movl $0x1111, %ebx\nmovl $0x2222, %r12d\nmovl $0x3333, %r13d\nmovl $0x4444, %r14d\nmovl $0x5555, %r15d\n"
    "call see\nleaq visit(%rip), %rdi\nmovl $2, %esi\ncall current_state\ncall writes\nxorl %eax, %eax\n"
    "cmpl $0x1111, %ebx\nsetne %al\ncmpl $0x2222, %r12d\nje 1f\nincl %eax\n1: cmpl $0x3333, %r13d\nje 2f\nincl %eax\n"
    "2: cmpl $0x4444, %r14d\nje 3f\nincl %eax\n3: cmpl $0x5555, %r15d\nje 4f\nincl %eax\n4:\n"
    "popq %r15\npopq %r14\npopq %r13\npopq %r12\npopq %rbx\nret\n");
// One that writes them names them: the caller's come back.
NOINLINE void writes(void) { asm volatile("xorl %%ebx, %%ebx\n\txorl %%r12d, %%r12d\n\txorl %%r15d, %%r15d" ::: "rbx", "r12", "r15"); }
NOINLINE long holds(long a, long b, long c) {
    long x = a * 3, y = b * 5, z = c * 7, w = a + b, v = b + c;
    writes();
    asm volatile("xorl %%ebx, %%ebx\n\txorl %%r12d, %%r12d\n\txorl %%r13d, %%r13d\n\txorl %%r14d, %%r14d\n\txorl %%r15d, %%r15d" ::: "rbx", "r12", "r13", "r14", "r15");
    return x + y * 10 + z * 100 + w * 1000 + v * 10000;
}

int main(int argc, char **argv) {
    (void)argv;
    stack_top = (uintptr_t *)__builtin_frame_address(0);
    flag = 4;
    printf("%d %d %d %d %d %d\n", load_fenced(&flag), load_plain(&flag), load_basic(&flag), load_signal(&flag), load_thread(&flag), load_keeps(&flag));
    struct pair p = {7, 8, 9};
    printf("%d %d %d ", load_acquire(&p.a, &p.b), load_inlined(&p), load_of_store(&p.b));
    printf("%d ", load_after_store(&flag));
    printf("%ld ", load_loop(&flag, 6));
    long count = 2;
    printf("%ld %ld %d ", load_turns(&p, 3), load_once(&p, 3), load_arm(&p.a, 1, &flag));
    printf("%d %ld\n", load_plain_arm(&p.b, 1, &flag), load_sequence(&count, &p));
    store_fenced(&p);
    printf("%d ", p.a);
    store_order(&p);
    printf("%d %d\n", p.a, p.b);
    printf("%d %d %ld %ld ", local_escaped(), local_private(), struct_escaped(&shared), struct_private());
    printf("%ld\n", shared.c);
    printf("%d %d %d %ld %ld %d %g\n", opaque_constant(), plain_constant(), opaque_tied(), opaque_same(3), plain_same(3), opaque_address(&p), opaque_double(1.25));
    printf("%d %d %ld\n", memory_operand(6), memory_or_register(7), memory_struct(8));
    operands();
    if (argc > 5) crash(argc);
    printf("%ld ", alive_kept(100));
    printf("%d\n", found);
    printf("%ld\n", alive_dropped(200, 2));
    printf("%ld\n", alive_scope(300, 3));
    printf("%d ", with_registers());
    printf("%llx %llx %llx %llx %llx\n", (unsigned long long)seen[0], (unsigned long long)seen[1], (unsigned long long)seen[2], (unsigned long long)seen[3], (unsigned long long)seen[4]);
    printf("%d ", visited);
    printf("%ld\n", holds(1, 2, 3));
    return 0;
}
