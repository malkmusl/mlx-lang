// What is behind a call that never returns is not reached: wherever the
// declaration says so (a member's in its class, [[noreturn]] in front, an
// attribute after the declarator), and where nothing does but the body
// has no way to a return. tools/check_fx.sh looks at the functions named
// at..., which hold one call and then nothing.
#include <stdio.h>
#include <stdlib.h>
#include <setjmp.h>

static jmp_buf back;
static int calls;

struct Crash {
    static __attribute__((noreturn)) void inClass(int);
    __attribute__((noinline)) static __attribute__((__noreturn__)) void defined(int n) { calls += n; longjmp(back, n); }
    [[noreturn]] void standard(int);
    void after(int) __attribute__((noreturn));
};
[[noreturn]] void front(int);
void behind(int) __attribute__((noreturn));
template<int N> struct Checked {
    int values[N];
    // (Nothing says that it does not return.)
    static void overflowed(int n) { calls += n; if (n > 1000) abort(); longjmp(back, n + 1); }
    int at(int i) const
    {
        if (i >= N) [[unlikely]] overflowed(i);
        return values[i];
    }
};
// One of the two ways returns: the call may come back.
__attribute__((noinline)) static void mayReturn(int n)
{
    calls += n;
    if (n > 2) longjmp(back, n);
}

__attribute__((noinline)) int atInClass(int *p, int n) { if (n > 2) Crash::inClass(n); return p[n]; }
__attribute__((noinline)) int atDefined(int *p, int n) { if (n > 2) Crash::defined(n); return p[n]; }
__attribute__((noinline)) int atStandard(int *p, int n) { if (n > 2) Crash().standard(n); return p[n]; }
__attribute__((noinline)) int atFront(int *p, int n) { if (n > 2) front(n); return p[n]; }
__attribute__((noinline)) int atBehind(int *p, int n) { if (n > 2) behind(n); return p[n]; }
__attribute__((noinline)) int atInferred(const Checked<3> *p, int a, int b, int c) { return p->at(a) + p->at(b) * 10 + p->at(c) * 100; }
__attribute__((noinline)) int mayAt(int *p, int n) { if (n > 1) mayReturn(n); return p[n & 1]; }

void Crash::inClass(int n) { calls += n; longjmp(back, n); }
void Crash::standard(int n) { calls += n; longjmp(back, n); }
void front(int n) { calls += n; longjmp(back, n); }
void behind(int n) { calls += n; longjmp(back, n); }

int main()
{
    int values[3] = { 4, 5, 6 };
    int (*const all[])(int *, int) = { atInClass, atDefined, atStandard, atFront, atBehind, mayAt };
    for (int (*f)(int *, int) : all) {
        for (int n = 1; n < 5; n++) {
            int left = setjmp(back);
            if (left == 0) printf("%d ", f(values, n)); else printf("left %d ", left);
        }
        printf("(%d)\n", calls);
    }
    Checked<3> checked = { { 7, 8, 9 } };
    for (int k = 0; k < 4; k++) {
        int left = setjmp(back);
        if (left == 0) printf("%d ", atInferred(&checked, k == 1 ? 5 : 0, k == 2 ? 6 : 1, k == 3 ? 7 : 2)); else printf("left %d ", left);
    }
    printf("(%d)\n", calls);
    return 0;
}
