// A pointer that is still to be used stands whole in a register or in the frame at every call (split.mlx keeps its word one slot), whatever else its bytes are: the byte an empty optional stores, a union's narrow members, bytes something is constructed in. A collector that scans the stack conservatively (JavaScriptCore's) finds its objects so. And the parts of such a word, read, written, copied and zeroed one by one.
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <new>
#include <optional>
#define NOINLINE __attribute__((noinline))

struct Cell { int v; };
static uintptr_t top;
static Cell cells[4];

// What the collector does: the registers a callee keeps pushed, then
// every word from there to main's frame compared. (The address looked
// for is passed inverted: the argument itself is no hit.)
extern "C" NOINLINE int scan(uintptr_t hidden, uintptr_t* from) {
    for (uintptr_t* p = from; (uintptr_t)p < top; p++) if (~*p == hidden) return 1;
    return 0;
}
extern "C" int visible(uintptr_t hidden);
asm(".text\n.globl visible\n.type visible, @function\nvisible:\n"
    "push %rbx\npush %rbp\npush %r12\npush %r13\npush %r14\npush %r15\nsub $8, %rsp\n"
    "mov %rsp, %rsi\ncall scan\n"
    "add $8, %rsp\npop %r15\npop %r14\npop %r13\npop %r12\npop %rbp\npop %rbx\nret\n");
NOINLINE Cell* allocate(int i) { cells[i].v = i + 1; return &cells[i]; }
// (No old copy of the address below the frame, and none in its holes.)
NOINLINE void clean() { volatile uintptr_t a[512]; for (int i = 0; i < 512; i++) a[i] = 0; }
NOINLINE uintptr_t hide(int i) { return ~(uintptr_t)&cells[i]; }
#define SEEN(i) (clean(), visible(hide(i)))

template<class T> struct Optional {
    union { char empty; T value; };
    bool has;
    Optional() : empty(0), has(false) {}
    void operator=(T v) { new (&value) T(v); has = true; }
};
struct Value {
    union { int64_t whole; Cell* cell; struct { int32_t payload, tag; } bits; } u;
    Value(Cell* c) { u.cell = c; }
};
union Variant { int number; Cell* cell; float real; };
struct Pair { int kind; int size; union { char empty; Cell* cell; long number; }; };
struct Storage { alignas(8) unsigned char bytes[16]; };

NOINLINE int optional_pointer(int i) { Optional<Cell*> o; if (i > 0) o = allocate(i); int seen = SEEN(i); return o.has ? o.value->v * 10 + seen : 0; }
NOINLINE int optional_value(int i) { Optional<Value> o; if (i > 0) o = Value(allocate(i)); int seen = SEEN(i); return o.has ? o.value.u.cell->v * 10 + seen : 0; }
NOINLINE int std_optional(int i) { std::optional<Cell*> o; if (i > 0) o = allocate(i); int seen = SEEN(i); return o ? (*o)->v * 10 + seen : 0; }
NOINLINE int variant(int i) { Variant v; int which = 0; v.number = i; if (i > 0) { v.cell = allocate(i); which = 1; } int seen = SEEN(i); return which ? v.cell->v * 10 + seen : v.number; }
NOINLINE Pair make(int i) { Pair p; p.kind = i; p.size = 7; p.empty = 0; if (i > 0) p.cell = allocate(i); return p; }
NOINLINE int returned(int i) { Pair p = make(i); int seen = SEEN(i); return p.kind > 0 ? p.cell->v * 10 + seen : p.size; }
NOINLINE int storage(int i) { Storage s; s.bytes[0] = 1; s.bytes[8] = 0; if (i > 0) { new (s.bytes) Cell*(allocate(i)); s.bytes[8] = 1; } int seen = SEEN(i); return s.bytes[8] ? (*(Cell**)s.bytes)->v * 10 + seen : s.bytes[0]; }
// (Moved from memory to memory over the call: the word nowhere read.)
NOINLINE int moved(Optional<Value>* from, Optional<Value>* to, int i) { Optional<Value> o = *from; from->has = false; from->value.u.whole = 0; int seen = SEEN(i); if (!o.has) o.empty = 1; *to = o; return seen; }
NOINLINE int exchanged(int i) { static Optional<Value> a, b; a = Value(allocate(i)); int seen = moved(&a, &b, i); return b.value.u.cell->v * 10 + seen; }

// The parts of a word that stays whole.
struct Half { uint32_t a, b; };
struct Quarter { uint16_t a; uint8_t b, c; };
union Word { uint64_t whole; Half half; struct { uint16_t low; Quarter middle __attribute__((packed)); int16_t high; } part; float real; uint8_t bytes[8]; double wide; Cell* cell; };
NOINLINE unsigned long parts(uint64_t x, int i) {
    Word w; w.whole = x;
    unsigned long sum = w.half.a + 3ul * w.half.b + 5ul * w.part.low + 7ul * (long)w.part.high + 11ul * w.bytes[5];
    w.half.b = (uint32_t)i; sum = sum * 31 + w.whole;
    w.part.high = (int16_t)-i; sum = sum * 31 + w.whole;
    w.bytes[3] = 0; sum = sum * 31 + w.whole;
    w.bytes[0] = (uint8_t)(i * 77); sum = sum * 31 + w.whole;
    w.real = (float)i; sum = sum * 31 + w.whole;
    if (i & 1) w.whole = ~w.whole; else w.wide = -0.0;
    return sum * 31 + w.whole;
}
NOINLINE unsigned long halves(Word* m, Half h, Quarter* q) {
    Word w = *m, z; z.whole = 0;
    Half kept = w.half;          // the whole word as its halves
    z.half = h; z.half.a = kept.b;
    Quarter t = w.part.middle;   // four bytes out of the middle
    w.part.middle = *q; *q = t;  // and four into it
    m->whole = w.whole ^ z.whole;
    return w.whole * 3 + z.whole + t.a * 5ul + t.b + t.c;
}
NOINLINE unsigned long zeroed(uint64_t x, int i) { Word w[2]; w[0].whole = x; w[1].whole = ~x; memset((char*)w + 5, 0, 6); if (i) w[1].half.a = (uint32_t)i; return w[0].whole * 3 + w[1].whole; }
// (A packed member copied to a word and back: across the words there.)
struct __attribute__((packed)) Packed { uint8_t kind; Value value; uint16_t rest; };
NOINLINE unsigned long packed(Packed p, Value v) { Packed q = p; q.value = v; q.rest = 9; Value back = p.value; back.u.bits.tag ^= 1; p.value = q.value; q.value = back; return p.value.u.whole * 3 + q.value.u.whole + q.kind + q.rest; }
struct Flags { uint64_t pointer : 48; uint64_t flags : 16; };
NOINLINE unsigned long fields(uint64_t x, int i) { union { Flags f; uint64_t whole; } u; u.whole = x; u.f.flags = (uint64_t)i; unsigned long a = u.whole; u.f.pointer = u.f.pointer + (uint64_t)i; return a * 3 + u.whole + u.f.flags; }

int main() {
    top = (uintptr_t)__builtin_frame_address(0);
    for (int i = 0; i < 4; i++) {
        printf("%d %d %d %d %d %d", optional_pointer(i), optional_value(i), std_optional(i), variant(i), returned(i), storage(i));
        printf(" %d\n", exchanged(i));
    }
    for (int i = 0; i < 4; i++) {
        printf("%lx %lx %lx\n", parts(0x8182838485868788ul * (i + 1), i * 1001), zeroed(0x1122334455667788ul, i), fields(0xfedcba9876543210ul, i * 900));
        Word m; m.whole = 0xf1e2d3c4b5a69788ul >> i;
        Quarter q = {(uint16_t)(i * 4099), 200, 100};
        unsigned long r = halves(&m, Half{17u * i, 0x80000000u}, &q);
        printf("%lx %lx %x %x %x\n", r, (unsigned long)m.whole, q.a, q.b, q.c);
    }
    Packed p = {3, Value((Cell*)0x1234567890abul), 4};
    printf("%lx\n", packed(p, Value((Cell*)0xba9876543210ul)));
}
