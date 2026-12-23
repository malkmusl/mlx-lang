// `packed` on one member: that member at any byte, the others at their
// alignment.
#include <stddef.h>
#include <stdio.h>
#define PACKED __attribute__((packed))

struct A { char c; int i PACKED; short s; };
struct B { char c; int i __attribute__((__packed__)), j; };
struct C { char c; double d __attribute__((packed, aligned(2))); };
struct D { char c; int a[3] PACKED; long l PACKED; };
struct E { char c; struct { int x; } in PACKED; char d; };
union U { char c; long l PACKED; };

__attribute__((noinline)) static struct A twice(struct A a) {
    a.i *= 2;
    a.s++;
    return a;
}

int main(void) {
    printf("%zu %zu %zu\n", offsetof(struct A, i), offsetof(struct A, s), sizeof(struct A));
    printf("%zu %zu %zu\n", offsetof(struct B, i), offsetof(struct B, j), sizeof(struct B));
    printf("%zu %zu\n", offsetof(struct C, d), sizeof(struct C));
    printf("%zu %zu %zu\n", offsetof(struct D, a), offsetof(struct D, l), sizeof(struct D));
    printf("%zu %zu %zu\n", offsetof(struct E, in), offsetof(struct E, d), sizeof(struct E));
    printf("%zu %zu\n", sizeof(union U), _Alignof(union U));
    struct A a = {1, 21, 3};
    a = twice(a);
    struct D d = {1, {2, 3, 4}, 5};
    d.a[1] += 7;
    printf("%d %d %d %d %ld\n", a.c, a.i, a.s, d.a[1], d.l);
    return 0;
}
