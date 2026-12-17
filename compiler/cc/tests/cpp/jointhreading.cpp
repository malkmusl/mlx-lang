// Joins of `p ? x : nullptr` (a downcast inlined) tested right after:
// the constant's way goes straight past the test, the value's way still
// reads the join. The value read in the taken branch, in the other one,
// in both, after the join; a boolean join; and a join whose local is
// read again later (its store stays); an inlined `return a && b` after an
// early return, tested where it is called (a join stored from another).
#include <cstdio>

struct Node {
    unsigned short flags;
    Node* next;
    int value;
};

static inline Node* asElement(Node* node) { return (node->flags & 8) ? node : nullptr; }
static inline Node* asText(Node* node) { return (node->flags & 4) ? node : nullptr; }

__attribute__((noinline)) static Node* firstElement(Node* node)
{
    while (node) {
        if (Node* element = asElement(node))
            return element;
        node = node->next;
    }
    return nullptr;
}

__attribute__((noinline)) static int sumElements(Node* node)
{
    int sum = 0;
    for (; node; node = node->next) {
        if (Node* element = asElement(node))
            sum += element->value;
        else
            sum -= 1;
    }
    return sum;
}

__attribute__((noinline)) static long readAfter(Node* node)
{
    long total = 0;
    for (; node; node = node->next) {
        Node* element = asElement(node);
        if (!element)
            total += 1000;
        total += element ? element->value * 3 : 7;
    }
    return total;
}

__attribute__((noinline)) static int both(Node* node)
{
    int count = 0;
    for (; node; node = node->next) {
        bool marked = (node->flags & 1) && node->value > 2;
        if (marked)
            count += 10;
        if (Node* text = asText(node))
            count += text->value;
        else if (Node* element = asElement(node))
            count += element->value * 100;
    }
    return count;
}

struct Rare {
    Node* style;
};

struct Holder {
    unsigned char flags;
    Rare* rare;
    Holder* next;
};

static inline bool hasContents(const Holder* holder)
{
    if (!(holder->flags & 2))
        return false;
    Node* style = holder->rare->style;
    return style && (style->flags & 31) == 13;
}

__attribute__((noinline)) static int countContents(Holder* holder)
{
    int count = 0;
    for (; holder; holder = holder->next) {
        if (hasContents(holder))
            count += 1;
        else
            count += 100;
    }
    return count;
}

int main()
{
    Node nodes[8];
    unsigned short flags[8] = { 0, 1, 4, 9, 0, 13, 8, 5 };
    for (int i = 0; i < 8; ++i) {
        nodes[i].flags = flags[i];
        nodes[i].value = i + 1;
        nodes[i].next = i + 1 < 8 ? &nodes[i + 1] : nullptr;
    }
    Node* first = firstElement(&nodes[0]);
    std::printf("first %d\n", first ? first->value : -1);
    std::printf("none %d\n", firstElement(&nodes[7]) ? 1 : 0);
    std::printf("sum %d\n", sumElements(&nodes[0]));
    std::printf("after %ld\n", readAfter(&nodes[0]));
    std::printf("both %d\n", both(&nodes[0]));
    std::printf("empty %d %ld %d\n", sumElements(nullptr), readAfter(nullptr), both(nullptr));
    Rare rares[3] = { { &nodes[5] }, { nullptr }, { &nodes[3] } };
    Holder holders[5];
    unsigned char holderFlags[5] = { 2, 2, 0, 3, 2 };
    for (int i = 0; i < 5; ++i) {
        holders[i].flags = holderFlags[i];
        holders[i].rare = &rares[i % 3];
        holders[i].next = i + 1 < 5 ? &holders[i + 1] : nullptr;
    }
    std::printf("contents %d\n", countContents(&holders[0]));
    return 0;
}
