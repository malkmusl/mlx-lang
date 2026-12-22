// Structs passed by value between code g++ compiled and ours (System V
// x86-64 3.2.3 and 3.5.7): to parameters, where one that needs registers
// of one kind only still gets them when those of the other kind ran out,
// and through `...`, where va_arg takes each from the registers or from
// memory as its class has it passed and va_start starts after the
// registers of the named parameters, structs among them.
// Each side has the same functions under its own names (OURS(name), and
// THEIRS(name) for the other side's): they return what they saw, every
// field in order, and Calls calls the other side's.
#include <cstdarg>

struct II { int a; int b; };
struct LL { long a; long b; };
struct ID { int a; double d; };
struct DD { double a; double b; };
struct FI { float f; int i; };
struct B24 { long a; long b; long c; };

struct Seen {
    unsigned long sum = 0;
    void add(double v) { sum = sum * 31 + (unsigned long)(long)(v * 4); }
};

unsigned long THEIRS(Fixed)(int a, int b, int c, int d, int e, int f, int g, ID id, DD dd, int h);
unsigned long THEIRS(Sse)(double a, double b, double c, double d, double e, double f, double g, double h, double i, ID id, LL ll, double j);
unsigned long THEIRS(List)(const char* kinds, ...);
unsigned long THEIRS(Named)(DD first, LL second, ID third, B24 fourth, ...);

// Seven integers: `id` is in memory (no general register is left for its
// first eightbyte), `dd` in xmm0 and xmm1.
unsigned long OURS(Fixed)(int a, int b, int c, int d, int e, int f, int g, ID id, DD dd, int h)
{
    Seen s;
    s.add(a); s.add(b); s.add(c); s.add(d); s.add(e); s.add(f); s.add(g);
    s.add(id.a); s.add(id.d); s.add(dd.a); s.add(dd.b); s.add(h);
    return s.sum;
}

// Nine doubles: `id` is in memory, `ll` in rdi and rsi.
unsigned long OURS(Sse)(double a, double b, double c, double d, double e, double f, double g, double h, double i, ID id, LL ll, double j)
{
    Seen s;
    s.add(a); s.add(b); s.add(c); s.add(d); s.add(e); s.add(f); s.add(g); s.add(h); s.add(i);
    s.add(id.a); s.add(id.d); s.add(ll.a); s.add(ll.b); s.add(j);
    return s.sum;
}

// Each letter of `kinds` is the next argument's type.
static void OURS(Read)(Seen& s, const char* kinds, va_list ap)
{
    for (const char* k = kinds; *k; k++) {
        switch (*k) {
        case 'I': s.add(va_arg(ap, int)); break;
        case 'D': s.add(va_arg(ap, double)); break;
        case 'E': s.add((double)va_arg(ap, long double)); break;
        case 'c': { II v = va_arg(ap, II); s.add(v.a); s.add(v.b); break; }
        case 'd': { LL v = va_arg(ap, LL); s.add(v.a); s.add(v.b); break; }
        case 'e': { ID v = va_arg(ap, ID); s.add(v.a); s.add(v.d); break; }
        case 'g': { DD v = va_arg(ap, DD); s.add(v.a); s.add(v.b); break; }
        case 'k': { FI v = va_arg(ap, FI); s.add(v.f); s.add(v.i); break; }
        case 'l': { B24 v = va_arg(ap, B24); s.add(v.a); s.add(v.b); s.add(v.c); break; }
        }
    }
}

unsigned long OURS(List)(const char* kinds, ...)
{
    Seen s;
    va_list ap;
    va_start(ap, kinds);
    OURS(Read)(s, kinds, ap);
    va_end(ap);
    return s.sum;
}

// Named structs before the list: two SSE registers, two general ones, one
// of each, memory.
unsigned long OURS(Named)(DD first, LL second, ID third, B24 fourth, ...)
{
    Seen s;
    s.add(first.a); s.add(first.b); s.add(second.a); s.add(second.b); s.add(third.a); s.add(third.d);
    s.add(fourth.a); s.add(fourth.b); s.add(fourth.c);
    va_list ap;
    va_start(ap, fourth);
    OURS(Read)(s, "IgcDeIdD", ap);
    va_end(ap);
    return s.sum;
}

// The other side's functions called: what each returned.
const int CALLS = 12;
void OURS(Calls)(unsigned long* seen)
{
    II ii = { 11, 12 };
    LL ll = { 21, 22 };
    ID id = { 31, 32.5 };
    DD dd = { 51.5, 52.5 };
    FI fi = { 61.5f, 62 };
    B24 b24 = { 101, 102, 103 };
    seen[0] = THEIRS(Fixed)(1, 2, 3, 4, 5, 6, 7, id, dd, 8);
    seen[1] = THEIRS(Sse)(1.5, 2.5, 3.5, 4.5, 5.5, 6.5, 7.5, 8.5, 9.5, id, ll, 10.5);
    // in registers, in memory
    seen[2] = THEIRS(List)("cdegkl", ii, ll, id, dd, fi, b24);
    // the registers run out part-way
    seen[3] = THEIRS(List)("cdegkcdegk", ii, ll, id, dd, fi, ii, ll, id, dd, fi);
    seen[4] = THEIRS(List)("ggggggIdDcek", dd, dd, dd, dd, dd, dd, 1, ll, 2.5, ii, id, fi);
    // one general register left, one SSE register left
    seen[5] = THEIRS(List)("IIIIdIe", 1, 2, 3, 4, ll, 5, id);
    seen[6] = THEIRS(List)("DDDDDDDgDe", 1.5, 2.5, 3.5, 4.5, 5.5, 6.5, 7.5, dd, 8.5, id);
    // those of one kind ran out
    seen[7] = THEIRS(List)("IIIIIIegI", 1, 2, 3, 4, 5, 6, id, dd, 7);
    seen[8] = THEIRS(List)("DDDDDDDDDedkD", 1.5, 2.5, 3.5, 4.5, 5.5, 6.5, 7.5, 8.5, 9.5, id, ll, fi, 10.5);
    seen[9] = THEIRS(Named)(dd, ll, id, b24, 1, dd, ii, 2.5, id, 3, ll, 4.5);
}
// (With a long double: our side's calls here are the stack back end's.)
void OURS(MoreCalls)(unsigned long* seen)
{
    LL ll = { 21, 22 };
    ID id = { 31, 32.5 };
    DD dd = { 51.5, 52.5 };
    FI fi = { 61.5f, 62 };
    long double extended = 71.25L;
    seen[10] = THEIRS(List)("EIIIIIegIkEd", extended, 1, 2, 3, 4, 5, id, dd, 6, fi, extended, ll);
    seen[11] = THEIRS(List)("DDDDDDDDEedgD", 1.5, 2.5, 3.5, 4.5, 5.5, 6.5, 7.5, 8.5, extended, id, ll, dd, 9.5);
}
