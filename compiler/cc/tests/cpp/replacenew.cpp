// A program replacing only operator new(size_t) and operator
// delete(void *): new[] and delete[] (the library's) call them, and the
// library's own definitions of the two are not linked in beside them.
#include <cstdio>
#include <cstdlib>
#include <new>
static int news, deletes;
void *operator new(size_t n) {
    news++;
    return malloc(n ? n : 1);
}
void operator delete(void *p) noexcept {
    if (p) deletes++;
    free(p);
}
int main() {
    int *a = new int[4];
    int *b = new int(5);
    a[3] = *b;
    delete[] a;
    delete b;
    printf("news=%d deletes=%d\n", news, deletes);
    return 0;
}
