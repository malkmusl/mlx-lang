// std::function made (or assigned) from a null function pointer, a null
// pointer to a member function, or an empty std::function of another
// signature is empty; from non-null ones it calls them.
#include <functional>
#include <cstdio>
struct S {
    int v = 3;
    int get() { return v; }
};
static int seven() { return 7; }
int main() {
    void (*fp)() = nullptr;
    std::function<void()> f = fp;
    printf("from null fp: %d\n", (bool)f);
    int (S::*pm)() = nullptr;
    std::function<int(S &)> g = pm;
    printf("from null pmf: %d\n", (bool)g);
    std::function<int()> e;
    std::function<long()> h = e;
    printf("from empty function: %d\n", (bool)h);
    h = std::function<int()>(seven);
    printf("assigned function: %d %ld\n", (bool)h, h());
    h = e;
    printf("assigned empty function: %d\n", (bool)h);
    int (*sp)() = seven;
    std::function<int()> k = sp;
    k = (int (*)())nullptr;
    printf("assigned null fp: %d\n", (bool)k);
    std::function<int(S &)> m = &S::get;
    S s;
    printf("pmf call %d\n", m(s));
    return 0;
}
