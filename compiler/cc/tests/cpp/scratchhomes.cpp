// Locals and values in caller-saved registers (r10, r9) where no call
// writes them, shared by the liveness of the blocks: a hash loop with no
// call, a value read after a call that clobbers them, a local copied
// along a chain of joins in a loop that calls, six arguments read from
// them, and two locals live in turn across the same call.
#include <cstdio>

struct Node {
    int value;
    int flags;
    Node* next;
};

__attribute__((noinline)) static Node* step(Node* node, int skip)
{
    // (Writes the caller-saved registers as any call may.)
    volatile long a = 1, b = 2, c = 3, d = 4, e = 5;
    if (!node)
        return nullptr;
    return skip > 0 && node->next ? node->next->next : node->next;
}

__attribute__((noinline)) static long six(long a, long b, long c, long d, long e, long f)
{
    return a * 1 + b * 10 + c * 100 + d * 1000 + e * 10000 + f * 100000;
}

static unsigned long hash(const char* text, unsigned long length)
{
    unsigned long h = 1469598103934665603ul;
    for (unsigned long i = 0; i < length; ++i)
        h = (h ^ static_cast<unsigned char>(text[i])) * 1099511628211ul;
    return h;
}

static Node* nextFlagged(Node* from)
{
    Node* current = step(from, 0);
    while (current) {
        Node* flagged = (current->flags & 8) ? current : nullptr;
        Node* found = flagged;
        if (found)
            return found;
        current = step(current, current->value & 1);
    }
    return nullptr;
}

static long acrossCall(Node* list, int n)
{
    long sum = 0;
    long kept = n * 3;
    for (int i = 0; i < n; ++i) {
        long before = sum + i;
        Node* got = step(list, i);
        sum = before + (got ? got->value : -1) + kept;
    }
    return sum;
}

static long inTurn(Node* list)
{
    long first = list->value * 7;
    Node* a = step(list, 0);
    long second = first + (a ? a->value : 0);
    Node* b = step(a, 1);
    long third = second * 2 + (b ? b->value : 0);
    return third + six(first & 7, second & 7, third & 7, first & 3, second & 3, third & 3);
}

int main()
{
    Node nodes[8];
    for (int i = 0; i < 8; ++i) {
        nodes[i].value = i * 5 + 1;
        nodes[i].flags = (i == 6 || i == 7) ? 8 : 0;
        nodes[i].next = i + 1 < 8 ? &nodes[i + 1] : nullptr;
    }
    const char text[] = "voyager walks the lists";
    std::printf("hash %lu\n", hash(text, sizeof text - 1) % 1000003);
    Node* flagged = nextFlagged(&nodes[0]);
    std::printf("flagged %d\n", flagged ? flagged->value : -1);
    std::printf("across %ld\n", acrossCall(&nodes[0], 6));
    std::printf("turn %ld\n", inTurn(&nodes[1]));
    long a = nodes[1].value, b = nodes[2].value, c = nodes[3].value;
    long d = a + b, e = b + c, f = a + c;
    std::printf("six %ld\n", six(a, b, c, d % 10, e % 10, f % 10));
    return 0;
}
