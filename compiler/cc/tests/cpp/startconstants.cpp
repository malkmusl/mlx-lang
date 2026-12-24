// A const integer whose initializer runs when the program starts is no
// constant expression: what is initialized from it is set then too, in
// order; an address made a number likewise.
#include <cstdio>

static int storage;
static int four() { return 4; }
static const long address = reinterpret_cast<long>(&storage);
static const int number = four();
static const long widened = number;
static const int computed = number * 2 + 1;
extern const unsigned char narrow;
const unsigned char narrow = number;
static const int table[] = {number, 7, computed};
struct Late {
    static const int member;
    static const int next;
    int value = number;
};
const int Late::member = four();
const int Late::next = member + 1;
static const int known = 3;
static char sized[known];

int main() {
    static const int kept = number;
    const int local = number;
    const long copied = address;
    std::printf("%d %ld %d %d\n", number, widened, computed, narrow);
    std::printf("%d %d %d\n", table[0], table[1], table[2]);
    std::printf("%d %d %d\n", Late::member, Late::next, Late().value);
    std::printf("%d %d %d\n", kept, local, static_cast<int>(sizeof sized));
    std::printf("%d %d %d\n", copied == address, address != 0, copied == reinterpret_cast<long>(&storage));
    std::printf("%d %d\n", number ? 1 : 2, address ? 1 : 2);
    if (!number) std::printf("no number\n");
    return 0;
}
