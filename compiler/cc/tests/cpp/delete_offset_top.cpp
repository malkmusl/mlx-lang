#include <stdio.h>
#include <stdlib.h>
#include <new>
// delete through a base that is not first: with a virtual destructor the
// deleting destructor frees the whole object; with a destroying delete it
// is called with the pointer as given. A local only stored to is dropped.
struct A { long a = 1; virtual ~A() { printf("~A %ld\n", a); } };
struct B { long b = 2; virtual ~B() { printf("~B %ld\n", b); } };
struct C : A, B { long c = 3; ~C() override { printf("~C %ld\n", c); } };
struct D { int d = 4; void operator delete(D *p, std::destroying_delete_t) { printf("destroying %d\n", p->d); p->~D(); ::operator delete(p); } };
__attribute__((noinline)) void drop(B *b) { delete b; }
__attribute__((noinline)) int onlyStored(int x) { int unused; unused = x * 3; unused = x + 1; return x; }
int main() {
    drop(new C);
    delete new D;
    A *a = new C;
    delete a;
    printf("%d\n", onlyStored(5));
}
