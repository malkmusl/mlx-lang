// Joins that only test what their predecessors stored (`a && b`, `p ? q
// : nullptr` of inlined bodies) are passed over, and a small flag struct
// whose address an inlined member took stays out of memory: the values
// and the paths taken stay as they were.
#include <cstdio>
#include <cstdint>

template<typename E> struct Flags {
    uint16_t bits;
    constexpr Flags(uint16_t b) : bits(b) {}
    constexpr bool containsAny(Flags o) const { return !!(*this & o); }
    friend constexpr Flags operator&(Flags a, Flags b) { return Flags(a.bits & b.bits); }
    constexpr explicit operator bool() const { return bits != 0; }
};
enum class Kind : uint16_t { Element = 8, Pseudo = 0x200, Text = 4 };

struct Node {
    Flags<Kind> flags { 0 };
    Node* next = nullptr;
    Node* parent = nullptr;
    Node* after = nullptr;
    int id = 0;
    bool isElement() const { return flags.containsAny(Flags<Kind>(8)); }
    bool isPseudo() const { return isElement() && flags.containsAny(Flags<Kind>(0x200)); }
    Node* host() const { return isPseudo() ? parent : nullptr; }
    Node* parentElement() const { return parent && parent->isElement() ? parent : nullptr; }
    __attribute__((noinline)) Node* awareNext() const {
        Node* p = isPseudo() ? host() : parentElement();
        if (p && !next) {
            if (!isPseudo())
                return p->after;
        }
        return next;
    }
};

__attribute__((noinline)) static int walk(Node* n) {
    int sum = 0;
    for (; n; n = n->awareNext()) sum = sum * 3 + n->id;
    return sum;
}

__attribute__((noinline)) static int chains(int a, int b, int c) {
    int count = 0;
    for (int i = 0; i < 40; i++) {
        bool x = (a + i) % 3 == 0 && (b - i) % 5 != 0;
        bool y = x || ((c ^ i) & 4);
        int* p = y ? &count : nullptr;
        if (p && !x) *p += 2;
        else if (x && y) count += 7;
        long w = (i & 1) ? (long)i * 1000000007L : 0;
        if (w) count ^= (int)(w & 0xff);
    }
    return count;
}

int main() {
    Node parent, a, b, c, after;
    parent.flags = Flags<Kind>(8); parent.id = 1; parent.after = &after;
    a.flags = Flags<Kind>(8); a.id = 2; a.parent = &parent; a.next = &b;
    b.flags = Flags<Kind>(4); b.id = 3; b.parent = &parent; b.next = &c;
    c.flags = Flags<Kind>(8 | 0x200); c.id = 4; c.parent = &parent;
    after.flags = Flags<Kind>(8); after.id = 5; after.parent = &parent;
    printf("%d %d %d\n", walk(&a), walk(&c), walk(&b));
    printf("%d %d %d\n", chains(1, 2, 3), chains(7, 11, 13), chains(0, 0, 0));
    printf("%d %d\n", (int)(a.host() == nullptr), (int)(c.host() == &parent));
    return 0;
}
