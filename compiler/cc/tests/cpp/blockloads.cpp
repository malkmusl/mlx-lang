// Loads carried into a block reached only from the block before it, and
// narrow values extended from registers and slots; bit-fields read
// shifted and masked.
#include <cstdio>

struct Style { unsigned kind : 5; unsigned flags : 3; int depth : 6; unsigned wide : 20; };
struct Node { Style* style; Node* next; int count; unsigned char tag; short delta; };

__attribute__((noinline)) long touch(Node* n) { n->count += 1; return n->count; }

static inline bool isList(Node* n) { return n->style && n->style->kind == 27; }

long walk(Node* n) {
    long total = 0;
    while (n) {
        if (isList(n)) total += touch(n);
        // Read again after the call: touch changed it.
        if (n->style && n->count > 1) total += n->count * 100;
        n = n->next;
    }
    return total;
}

long narrow(Node* n, int k) {
    long sum = 0;
    for (int i = 0; i < k; i++) {
        unsigned char t = (unsigned char)(n->tag + i);
        short d = (short)(n->delta - i * 1000);
        int c = n->count - i;
        sum += t + d + (long)(unsigned)c;
    }
    return sum;
}

int main() {
    Style a = { 27, 5, -9, 1000000 };
    Style b = { 3, 1, 31, 7 };
    Node n3 = { &a, nullptr, 0, 250, -30000 };
    Node n2 = { nullptr, &n3, 5, 1, 2 };
    Node n1 = { &b, &n2, 2, 3, 4 };
    Node n0 = { &a, &n1, 1, 4, 5 };
    long w = walk(&n0);
    printf("walk %ld %d %d\n", w, n0.count, n3.count);
    printf("bits %u %u %d %u %u %d\n", a.kind, a.flags, a.depth, a.wide, b.kind, b.depth);
    printf("narrow %ld %ld\n", narrow(&n3, 9), narrow(&n0, 3));
    return 0;
}
