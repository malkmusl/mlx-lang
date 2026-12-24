// C++23 (P2718): every temporary of a range-based for's range lives until
// the loop ends, not only the one the range is bound to.
#include <cstdio>
struct Say {
    const char *name;
    int values[2] = { 1, 2 };
    Say(const char *name) : name(name) { std::printf("+%s ", name); }
    ~Say() { values[0] = values[1] = -1; std::printf("-%s ", name); }
    const Say &itself() const { return *this; }
    const int *begin() const { return values; }
    const int *end() const { return values + 2; }
};
const Say &through(const Say &s, int) { return s; }
int main() {
    for (int x : Say("a").itself()) std::printf("%d ", x);
    std::printf("\n");
    for (int x : through(Say("b"), 1)) { std::printf("%d ", x); break; }
    std::printf("\n");
    const Say &r = Say("d").itself();
    std::printf("%s\n", r.name);
    return 0;
}
