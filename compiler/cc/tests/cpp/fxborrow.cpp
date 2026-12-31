// Objects whose address goes to calls that give it back: they live in
// registers between the calls (fx's pass borrow), and every call sees
// what was written before it.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define COLD __attribute__((noinline, cold))

template<class T> struct Vec {
    T* items = nullptr;
    unsigned size = 0;
    unsigned room = 0;
    Vec() {}
    Vec(const Vec&) = delete;
    ~Vec() { free(items); }
    void add(T v) {
        if (__builtin_expect(size == room, 0)) grow();
        items[size++] = v;
    }
    void grow();
};

// (Too large to be taken into its callers: its address only is read and
// written through.)
template<class T> void Vec<T>::grow() {
    unsigned next = room ? room * 2 : 4;
    T* made = (T*)malloc(next * sizeof(T));
    for (unsigned i = 0; i < size; i++) made[i] = items[i];
    for (unsigned i = size; i < next; i++) made[i] = T(i * 7 + 1);
    for (unsigned i = 0; i < next; i += 3) made[i] ^= T(0);
    if (next > 100000) { printf("large\n"); next = 100000; }
    free(items);
    items = made;
    room = next;
}

// The hot loop has no memory but the items.
__attribute__((noinline)) unsigned long fill(unsigned n) {
    Vec<unsigned long> v;
    for (unsigned i = 0; i < n; i++) v.add(i * 3ul);
    unsigned long sum = v.size;
    for (unsigned i = 0; i < v.size; i++) sum = sum * 31 + v.items[i];
    return sum;
}

// Two at once, and one of them read by the other's call.
__attribute__((noinline)) unsigned long two(unsigned n) {
    Vec<unsigned long> a;
    Vec<unsigned> b;
    for (unsigned i = 0; i < n; i++) {
        a.add(i);
        if (i & 1) b.add(i ^ a.size);
    }
    unsigned long sum = 0;
    for (unsigned i = 0; i < b.size; i++) sum = sum * 17 + b.items[i] + a.items[i];
    return sum + a.size * 1000 + b.size;
}

struct Counter {
    unsigned long total;
    unsigned steps;
    int last;
    long spare[3];
};

// Gives the address back.
COLD Counter& settle(Counter& c, int by) {
    c.total += c.steps * 5ul + (unsigned)by;
    c.steps = 0;
    c.spare[by & 1] += c.last;
    if (c.spare[1] > 100000) { printf("far\n"); c.spare[1] = 0; }
    return c;
}

__attribute__((noinline)) unsigned long counted(const int* p, unsigned n) {
    Counter c = { 1, 0, 0, { 0, 0, 0 } };
    for (unsigned i = 0; i < n; i++) {
        c.total += p[i];
        c.steps++;
        c.last = p[i];
        if (__builtin_expect(c.steps == 50, 0)) settle(c, (int)i);
    }
    return c.total * 7 + c.steps + c.last + c.spare[0] * 3 + c.spare[1];
}

// The address the call gives back is used.
__attribute__((noinline)) unsigned long chained(const int* p, unsigned n) {
    Counter c = { 1, 0, 0, { 0, 0, 0 } };
    for (unsigned i = 0; i < n; i++) {
        c.total += p[i];
        c.steps++;
        c.last = p[i];
        if (__builtin_expect(c.steps == 40, 0)) settle(settle(c, 1), 2).total += 11;
    }
    return c.total * 7 + c.steps + c.last + c.spare[0] * 3 + c.spare[1];
}

// Kept: written through the kept address later.
static Counter* kept;
COLD void keep(Counter& c) {
    kept = &c;
    c.total ^= 3;
    if (c.steps > 100000) printf("many\n");
}
COLD void through(int by) {
    kept->total += by;
    kept->last = by * 2;
    if (by > 100000) printf("much\n");
}
__attribute__((noinline)) unsigned long keeping(const int* p, unsigned n) {
    Counter c = { 1, 0, 0, { 0, 0, 0 } };
    keep(c);
    for (unsigned i = 0; i < n; i++) {
        c.total += p[i];
        c.steps++;
        if (__builtin_expect(i % 37 == 5, 0)) through((int)i);
        c.total += c.last;
    }
    return c.total * 7 + c.steps + c.last;
}

// Lent on by the callee, and kept by the callee's callee.
COLD void hands(Counter& c, int by) { c.last += by; keep(c); c.steps += 2; }
__attribute__((noinline)) unsigned long handed(const int* p, unsigned n) {
    Counter c = { 1, 0, 0, { 0, 0, 0 } };
    for (unsigned i = 0; i < n; i++) {
        c.total += p[i];
        c.steps++;
        if (__builtin_expect(i % 41 == 7, 0)) { hands(c, (int)i); through((int)i); }
        c.total += c.last;
    }
    return c.total * 7 + c.steps + c.last;
}

// Parts of the object, and more of it than the function names.
COLD void inner(long* spare, unsigned n) { for (unsigned i = 0; i < n; i++) spare[i] = spare[i] * 3 + i + 1; if (n > 1000) printf("long\n"); }
__attribute__((noinline)) unsigned long inside(const int* p, unsigned n) {
    Counter c = { 1, 0, 0, { 1, 2, 3 } };
    for (unsigned i = 0; i < n; i++) {
        c.spare[1] += p[i];
        c.total += c.spare[1];
        c.steps++;
        if (__builtin_expect(c.steps % 32 == 0, 0)) inner(c.spare, 3);
    }
    return c.total * 7 + c.steps + (unsigned long)c.spare[0] * 3 + (unsigned long)c.spare[1] + (unsigned long)c.spare[2];
}

// A narrow part beside a wide one, a float among them.
struct Mixed { double weight; unsigned char kind; unsigned short count; float scale; };
COLD void mix(Mixed& m, double by) { m.weight = m.weight * 0.5 + by; m.kind += 3; m.count /= 2; m.scale += 0.25f; if (by > 1e9) printf("heavy\n"); }
__attribute__((noinline)) double mixed(const int* p, unsigned n) {
    Mixed m = { 0, 1, 0, 1 };
    for (unsigned i = 0; i < n; i++) {
        m.weight += p[i] * m.scale;
        m.count++;
        m.kind ^= (unsigned char)p[i];
        if (__builtin_expect(m.count == 60, 0)) mix(m, i);
    }
    return m.weight + m.kind * 1000.0 + m.count * 7 + m.scale;
}

int main() {
    int values[300];
    for (int i = 0; i < 300; i++) values[i] = (i * 37 + 11) % 101 - 20;
    printf("fill %lu %lu %lu\n", fill(0), fill(3), fill(1000));
    printf("two %lu %lu\n", two(5), two(777));
    printf("counted %lu %lu\n", counted(values, 7), counted(values, 300));
    printf("chained %lu %lu\n", chained(values, 7), chained(values, 300));
    printf("keeping %lu\n", keeping(values, 300));
    printf("handed %lu\n", handed(values, 300));
    printf("inside %lu\n", inside(values, 300));
    printf("mixed %.3f\n", mixed(values, 300));
}
