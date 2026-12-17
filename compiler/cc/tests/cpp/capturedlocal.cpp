// Locals captured by reference in inlined lambdas: the closure's words
// hold only their addresses, so the locals live in registers; a local
// whose address is handed on stays in memory.
#include <stdio.h>

struct N { N* next; N* child; int kind; int refs; };

__attribute__((noinline)) N* skip(N* n) { return n->next; }
__attribute__((noinline)) N* deep(N* n) { return n->child ? n->child : n->next; }
__attribute__((noinline)) void bump(int* p) { *p += 100; }

__attribute__((noinline)) N* find(N* start, int wanted)
{
    N* current = start;
    int steps = 0;
    auto advance = [&] {
        ++steps;
        if (current->kind & 1)
            current = skip(current);
        else
            current = deep(current);
    };
    advance();
    while (current) {
        if (current->kind == wanted) {
            printf("found %d after %d\n", wanted, steps);
            return current;
        }
        advance();
    }
    printf("none after %d\n", steps);
    return nullptr;
}

struct Ref {
    N* p;
    Ref(N* n) : p(n) { if (p) p->refs++; }
    ~Ref() { if (p) p->refs--; }
    Ref& operator=(N* n) { if (n) n->refs++; if (p) p->refs--; p = n; return *this; }
    N* operator->() const { return p; }
    explicit operator bool() const { return p; }
};

__attribute__((noinline)) int walk(N* start)
{
    Ref current(start);
    int total = 0;
    auto step = [&] { total += current->kind; current = current->next; };
    while (current)
        step();
    return total;
}

__attribute__((noinline)) int escapes(int start)
{
    int value = start;
    auto add = [&](int n) { value += n; };
    add(1);
    bump(&value);
    add(2);
    return value;
}

__attribute__((noinline)) long nested(long a)
{
    long x = a;
    long y = 0;
    auto outer = [&] {
        auto inner = [&] { y += x; x -= 1; };
        while (x > 0)
            inner();
    };
    outer();
    return y;
}

int main()
{
    N n[5] = {};
    n[0].next = &n[1]; n[1].next = &n[2]; n[2].child = &n[3]; n[3].next = &n[4];
    n[1].kind = 1; n[3].kind = 6; n[4].kind = 9;
    find(&n[0], 9);
    find(&n[0], 7);
    printf("walk %d refs %d %d\n", walk(&n[0]), n[0].refs, n[4].refs);
    printf("escapes %d\n", escapes(5));
    printf("nested %ld\n", nested(10));
    return 0;
}
