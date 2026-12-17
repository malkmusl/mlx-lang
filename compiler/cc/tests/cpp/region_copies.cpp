// Epoch 111: a copy of 1, 2, 4 or 8 bytes out of a local one store
// wrote (memcpy(buffer + index, &value, sizeof value), an assembler's
// buffer) is the store of the value; a local changed on one way only is
// still copied; a field's base in its home serves the loads and stores
// through the field after other blocks; a 64-bit operation before a zero
// extension is its 32-bit form.
#include <stdio.h>
#include <string.h>
struct Buffer {
    unsigned char bytes[64]; unsigned index;
    template<typename T> void put(T value) { memcpy(bytes + index, &value, sizeof(T)); index += sizeof(T); }
};
__attribute__((noinline)) void emit(Buffer& b, int r, int imm, short s, long l, float f, double d) {
    b.put((signed char)0x48); b.put((unsigned char)(0xb8 | (r & 7))); b.put(imm); b.put(s); b.put(l); b.put(f); b.put(d);
}
__attribute__((noinline)) void maybe(Buffer& b, int v, bool twice) {
    int value = v;
    if (twice) value *= 2;
    memcpy(b.bytes + b.index, &value, 4); b.index += 4;
}
struct Counter { long total; unsigned count; unsigned limit; };
__attribute__((noinline)) int step(Counter* c) {
    if (!c) return 0;
    unsigned v = c->count;
    if (v + 1 > c->limit) return 5;
    c->count = v + 1;
    return 7;
}
__attribute__((noinline)) unsigned mix(unsigned a, unsigned b) { return ((a ^ b) * 2654435761u + (a << 5)) ^ (b - a); }
int main() {
    Buffer b; b.index = 0;
    emit(b, 11, -123456, -2, 0x1122334455667788L, 1.5f, -2.25);
    maybe(b, 21, false); maybe(b, 21, true);
    unsigned long sum = 0;
    for (unsigned i = 0; i < b.index; ++i) sum = sum * 31 + b.bytes[i];
    Counter c { 0, 0, 2 };
    int s1 = step(&c), s2 = step(&c), s3 = step(&c);
    printf("%u %lu %d %d %d %u %u\n", b.index, sum, s1, s2, s3, c.count, mix(0x9e3779b9u, 12345u));
    return 0;
}
