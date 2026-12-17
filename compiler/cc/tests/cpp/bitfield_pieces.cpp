// A bit-field unit copied whole into a local, one byte of it updated in
// place (the field's read-modify-write at one byte), the unit copied
// back: the byte read at the start of the stored value is a piece of
// it, but the address stays the one the update writes through, so the
// copy back reads the update (the style validity of a node, a 3-bit
// field next to 13 bits of flags).
#include <stdio.h>
#include <stdint.h>
struct Bits {
    uint16_t validity : 3 { 0 };
    uint16_t flags : 13 { 0 };
    int getValidity() const { return validity; }
    void setValidity(int v) { validity = v; }
    void setFlag(int f) { flags = flags | f; }
};
struct Node {
    uint32_t count;
    uint16_t type;
    Bits bits;
    uint16_t state;
    Bits get() const { return bits; }
    void set(Bits b) { bits = b; }
    void adjust(int v, int mode) {
        if (v > get().getValidity()) {
            auto b = get();
            b.setValidity(v);
            set(b);
        }
        if (mode == 1) state |= 4;
    }
    void flag(int f) {
        auto b = get();
        b.setFlag(f);
        set(b);
    }
};
int main() {
    Node n { 1, 2, {}, 0 };
    n.flag(0x100);
    n.adjust(2, 1);
    printf("%d %d %d\n", n.bits.validity, n.bits.flags, n.state);
    n.adjust(1, 0);
    n.adjust(5, 0);
    printf("%d %d\n", n.bits.validity, n.bits.flags);
    n.flag(3);
    printf("%d %d %d\n", n.bits.validity, n.bits.flags, n.type);
    return 0;
}
