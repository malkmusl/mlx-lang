// `for (x : expression)`: the expression is evaluated once, as the
// initializer of `auto &&range = expression;` ([stmt.ranged]). Its other
// temporaries end once, before the loop; the one the range is, or is a
// member of, after it. The comparison, the increment and the element are
// full expressions of their own, each time around.
#include <cstdio>
#include <initializer_list>
#include <utility>
static int data[3] = { 1, 2, 3 };
struct Say {
    const char *name;
    static int alive;
    Say(const char *name) : name(name) { alive++; std::printf("+%s ", name); }
    Say(const Say &o) : name(o.name) { alive++; std::printf("c%s ", name); }
    ~Say() { alive--; std::printf("-%s ", name); }
};
int Say::alive;
struct Items { int *first, *last; int *begin() const { return first; } int *end() const { return last; } };
struct Source { Items items() { return { data, data + 3 }; } };
static Source source;
struct Handle : Say { Handle() : Say("handle") {} Source *operator->() const { return &source; } };
Handle protect() { return Handle(); }
struct Range : Say {
    int values[2] = { 4, 5 };
    Range() : Say("range") {}
    int *begin() { return values; }
    int *end() { return values + 2; }
};
struct Owner : Say { Range inner; int array[2] = { 8, 9 }; Owner() : Say("owner") {} Range make() { return Range(); } };

// An iterator whose operations make temporaries.
struct Element : Say { int n; Element(int n) : Say("element"), n(n) {} };
struct Same : Say { bool value; Same(bool value) : Say("same"), value(value) {} operator bool() const { return value; } };
struct Iterator : Say {
    int at;
    Iterator(int at) : Say("iterator"), at(at) {}
    Element operator*() const { return Element(at); }
    Same operator!=(const Iterator &o) const { return Same(at != o.at); }
    Say operator++() { at++; return Say("next"); }
};
struct Counted { int count; Iterator begin() const { Say s("begin"); return Iterator(0); } Iterator end() const { return Iterator(count); } };
struct Pairs {
    struct It { int at; std::pair<Element, int> operator*() const { return { Element(at), at }; } bool operator!=(const It &o) const { return at != o.at; } void operator++() { at++; } };
    It begin() const { return { 0 }; }
    It end() const { return { 2 }; }
};

int found() { for (int x : Range()) if (x == 5) return x; return 0; }

int main() {
    for (int x : protect()->items()) std::printf("%d ", x); std::printf("alive %d\n", Say::alive);
    for (int x : Range()) std::printf("%d ", x); std::printf("alive %d\n", Say::alive);
    for (int x : Owner().inner) std::printf("%d ", x); std::printf("alive %d\n", Say::alive);
    for (int x : Owner().make()) std::printf("%d ", x); std::printf("alive %d\n", Say::alive);
    for (int x : Owner().array) std::printf("%d ", x); std::printf("alive %d\n", Say::alive);
    for (int x : Range()) { if (x == 4) continue; std::printf("%d ", x); break; } std::printf("alive %d\n", Say::alive);
    std::printf("%d ", found()); std::printf("alive %d\n", Say::alive);
    for (const Say &s : { Say("a"), Say("b") }) std::printf("%s ", s.name); std::printf("alive %d\n", Say::alive);
    for (Say s : { Say("a"), Say("b") }) std::printf("%s ", s.name); std::printf("alive %d\n", Say::alive);
    for (auto &&e : Counted{ 2 }) std::printf("[%d] ", e.n); std::printf("alive %d\n", Say::alive);
    for (auto e : Counted{ 1 }) std::printf("[%d] ", e.n); std::printf("alive %d\n", Say::alive);
    for (auto &&[e, n] : Pairs()) std::printf("[%d %d] ", e.n, n); std::printf("alive %d\n", Say::alive);
    for (int i = 0; i < 2; i++) for (int x : protect()->items()) if (x > i) { std::printf("%d ", x); break; }
    std::printf("alive %d\n", Say::alive);
    return 0;
}
