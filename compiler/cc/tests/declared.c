// What a declaration says besides its type: functions run at the
// program's start and end (`constructor`, `destructor`, by priority, once
// though the declaration and the definition say it, before main and after
// what atexit registered), the name the linker sees (`asm("name")`, for
// later declarations too), the register an asm statement's operand is in
// (`register long a asm("r10")`), and `#pragma push_macro`, `pop_macro`.
// gcc prints the same.
#include <stdio.h>
#include <stdlib.h>
static void late(void) { printf("atexit\n"); }
static void first(void) __attribute__((constructor(101)));
__attribute__((constructor)) static void third(void) { printf("third\n"); atexit(late); }
static void __attribute__((__constructor__(102))) second(void) { printf("second\n"); }
static void first(void) { printf("first\n"); }
void __attribute__((constructor, destructor)) both(void) { printf("both\n"); }
__attribute__((destructor(101))) static void last(void) { printf("last\n"); }
__attribute__((destructor(102))) static void beforeLast(void) { printf("before last\n"); }
extern void elsewhere(void) __attribute__((constructor));
int labelled(int x) __asm__("other_name");
int labelled(int x);
int labelled(int x) { return x + 1; }
extern int variable __asm__("other_variable");
int other_name(int);
extern int other_variable;
int variable = 7;
long word(long v) {
    register long a __asm__("r10") = v;
    register long b __asm__("r8") = v + 1;
    long out;
    __asm__("lea 3(%%r10,%%r8,2), %0" : "=r"(out) : "r"(a), "r"(b));
    return out;
}
#define NAME 1
#define KEPT 5
#pragma push_macro("NAME")
#pragma push_macro("ABSENT")
#undef NAME
#define NAME 2
#define ABSENT 9
#pragma push_macro("NAME")
#undef NAME
static int middle =
#ifdef NAME
 1
#else
 0
#endif
 ;
#pragma pop_macro("NAME")
static int inner = NAME;
#pragma pop_macro("NAME")
#pragma pop_macro("ABSENT")
#pragma pop_macro("KEPT")
#ifndef ABSENT
#define ABSENT 0
#endif
int main(void) {
    printf("main %d %d\n", other_name(4), other_variable);
    printf("%ld\n", word(20));
    printf("macros %d %d %d %d %d\n", NAME, inner, middle, ABSENT, KEPT);
    return 0;
}
