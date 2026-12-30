// With MLX_CC_SAVE_POINTS=1 a function saves the callee-saved registers
// it keeps values in where its blocks first use them, not on entry
// (compiler/selfhost/ir/save_points.mlx): the short way out of `cached` and its like neither
// saves nor restores; tools/check_cc.sh counts the labels that save per
// function and reads `cached`'s code. Each function is called through
// `kept`, which puts known values in rbx and r12 to r15 and says which
// came back changed: none may, on the short way or the long one, with a
// loop around the long way, two long ways, a way that joins the short
// one again, a parameter that lives across the calls (its register saved
// on entry, the others where the long way starts), and a long way that
// does not return.
#include <stdio.h>
#include <stdint.h>
#include <setjmp.h>
long kept(void* f, long a, long b, long c, long d, long* result);
__asm__(".text\n.globl kept\n.type kept, @function\nkept:\n"
    "push %rbx\npush %r12\npush %r13\npush %r14\npush %r15\npush %r9\nsub $8, %rsp\n"
    "mov %rdi, %rax\nmov %rsi, %rdi\nmov %rdx, %rsi\nmov %rcx, %rdx\nmov %r8, %rcx\n"
    "mov $0x1b01, %rbx\nmov $0x1c02, %r12\nmov $0x1d03, %r13\nmov $0x1e04, %r14\nmov $0x1f05, %r15\n"
    "call *%rax\n"
    "mov 8(%rsp), %rcx\nmov %rax, (%rcx)\nxor %eax, %eax\n"
    "cmp $0x1b01, %rbx\nje 1f\nor $1, %eax\n1:\ncmp $0x1c02, %r12\nje 2f\nor $2, %eax\n2:\ncmp $0x1d03, %r13\nje 3f\nor $4, %eax\n3:\n"
    "cmp $0x1e04, %r14\nje 4f\nor $8, %eax\n4:\ncmp $0x1f05, %r15\nje 5f\nor $16, %eax\n5:\n"
    "add $8, %rsp\npop %r9\npop %r15\npop %r14\npop %r13\npop %r12\npop %rbx\nret\n.size kept, .-kept\n");
struct C { long key, value, n; long* table; };
static jmp_buf out;
long calls;
__attribute__((noinline)) long slow(long a, long b) { calls++; return a * 31 + b; }
__attribute__((noinline)) long other(long a) { calls += 2; return a ^ 0x5555; }
__attribute__((noreturn, noinline)) void die(long code) { calls += code; longjmp(out, 1); }
// The short way out touches no callee-saved register: one label saves.
__attribute__((noinline)) long cached(struct C* c) {
    if (c->key == 7) return c->value;
    long a = slow(c->n, 1);
    long b = slow(a, 2);
    long d = other(a + b);
    return a * b + d;
}
// The parameter lives across the calls: its register is saved on entry,
// the long way's two where it starts.
__attribute__((noinline)) long param(struct C* c, long key) {
    if (c->key == key) return c->value;
    long a = slow(key, 1);
    long b = slow(key, 2);
    return a * b + other(a + b) + key;
}
// A loop on the long way.
__attribute__((noinline)) long looped(struct C* c) {
    if (c->n <= 0) return -1;
    long n = slow(c->n, 4) & 7;
    long sum = slow(n, 1);
    for (long i = 0; i < n; i++) sum += other(sum) + i;
    return sum;
}
// Two long ways.
__attribute__((noinline)) long two(struct C* c) {
    if (c->key == 1) { long a = slow(c->n, 5); long b = slow(a, 6); return a + b * other(a); }
    if (c->key == 2) { long a = slow(c->n, 7); long b = other(a); return a * 3 + b * slow(b, a); }
    return c->value + 1;
}
// The long way joins the short one again.
__attribute__((noinline)) long joins(struct C* c) {
    long r = c->value;
    if (c->key != 7) { long a = slow(c->n, 8); long b = slow(a, 9); r = a * b + other(a - b); }
    return r + c->n;
}
// The long way is taken in some turns of a loop.
__attribute__((noinline)) long turns(struct C* c) {
    long sum = 0;
    for (long i = 0; i < c->n; i++) {
        if (c->table[i] < 0) { long a = slow(i, 3); long b = slow(a, sum); sum += a * b + other(a); } else sum += c->table[i];
    }
    return sum;
}
// The long way does not return.
__attribute__((noinline)) long ends(struct C* c) {
    if (c->key == 7) return c->value;
    long a = slow(c->n, 1);
    long b = slow(a, 2);
    if (a + b != 12345) die(a * b + other(a));
    return a;
}
static uint64_t hash = 1469598103934665603ull;
static void mix(uint64_t v) { hash = (hash ^ v) * 1099511628211ull; }
static long table[6] = {3, -4, 5, -6, 7, 8};
static void run(void* f, long key, long n) {
    struct C c = {key, 1000 + key, n, table};
    long result = 0;
    volatile long changed = 99;
    if (setjmp(out) == 0) { changed = kept(f, (long)&c, key == 3 ? 3 : 9, 0, 0, &result); mix((uint64_t)result); } else mix(0xdead);
    mix((uint64_t)changed); mix((uint64_t)calls);
    if (changed != 0 && changed != 99) printf("a callee-saved register changed: %ld\n", (long)changed);
}
int main(void) {
    void* functions[7] = {cached, param, looped, two, joins, turns, ends};
    for (int f = 0; f < 7; f++) for (long key = 0; key < 9; key++) for (long n = -1; n < 6; n += 2) run(functions[f], key, n);
    printf("%016llx\n", (unsigned long long)hash);
    return 0;
}
