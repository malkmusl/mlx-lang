// A member of a const object is const ([expr.ref]/6.2) whatever its type:
// overload resolution and template deduction see `const int`, unless the
// member is mutable or a reference; as a value it has no const.
#include <algorithm>
#include <stdio.h>
#include <type_traits>
#include <utility>
#include <vector>
struct Node { int value; Node *next; const char *name; mutable int hits; double list[2]; enum Kind { A, B } kind; bool flag; };
struct Link { Node node; int &ref; };
static int which(int &) { return 1; }
static int which(const int &) { return 2; }
static int which(int &&) { return 3; }
static int pointer(Node *&) { return 1; }
static int pointer(Node *const &) { return 2; }
template <typename T> int isConst(T &) { return std::is_const_v<T>; }
template <typename T> int universal(T &&) { return std::is_const_v<std::remove_reference_t<T>> * 2 + std::is_lvalue_reference_v<T>; }
template <typename T> T copyOf(T v) { return v; }
struct Counter {
    int n = 0;
    Node *p = nullptr;
    int get() const { return which(n); }
    int set() { return which(n); }
    int through() const { return p ? which(p->value) : 0; }
};
// A const pointer reads a modifiable object: `*held` of a const member
// function, where `held` is `int *const`.
template <typename T> int place(T &) { return 1; }
template <typename T> int place(const T &) { return 2; }
struct Holder {
    std::vector<int> *held;
    int *raw;
    std::vector<int> &ref;
    std::vector<int> own;
    int all() const { return place(*held) * 1000 + place(raw[0]) * 100 + place(ref) * 10 + place(own); }
    bool same() const { return std::is_same_v<decltype(std::begin(*held)), std::vector<int>::iterator> && std::begin(*held) == held->begin(); }
};
int main() {
    Node plain{1, nullptr, "a", 0, {1, 2}, Node::B, true};
    const Node fixed = plain;
    const Node *p = &plain;
    int x = 5;
    const Link link{plain, x};
    printf("%d %d %d %d\n", which(plain.value), which(fixed.value), which(p->value), which(p->hits));
    printf("%d %d %d %d\n", pointer(plain.next), pointer(fixed.next), which(link.ref), which(link.node.value));
    printf("%d %d %d %d\n", isConst(fixed.name), isConst(fixed.kind), isConst(fixed.flag), isConst(plain.flag));
    printf("%d %d %d\n", universal(fixed.value), universal(plain.value), universal(std::move(fixed).value));
    static_assert(std::is_same_v<decltype(fixed.value), int> && std::is_same_v<decltype((fixed.value)), const int &>);
    static_assert(std::is_same_v<decltype(copyOf(fixed.value)), int> && std::is_same_v<decltype(fixed.value + 1), int>);
    auto a = fixed.value;
    a++;
    auto q = fixed.next;
    q = &plain;
    static_assert(std::is_same_v<decltype(a), int> && std::is_same_v<decltype(q), Node *>);
    p->hits++;
    fixed.hits = 4;
    Counter c;
    c.p = &plain;
    const Counter still = c;
    printf("%d %d %d %d\n", c.get(), c.set(), c.through(), still.get());
    std::vector<int> v;
    v.push_back(fixed.value);
    v.push_back(std::max(fixed.value, 7));
    v.push_back(std::min(p->value, plain.value));
    auto pair = std::make_pair(fixed.value, fixed.next);
    pair.first++;
    pair.second = &plain;
    std::vector<Node *> nodes;
    nodes.push_back(fixed.next);
    printf("%d %d %d\n", v[0] + v[1] + v[2], pair.first, a + (q != nullptr) + plain.hits + fixed.hits);
    Holder holder{&v, &x, v, v};
    printf("%d %d %d\n", holder.all(), holder.same(), place(holder.own));
    for (const Node &node : {plain, fixed}) printf("%d ", which(node.value));
    for (Node &node : std::vector<Node>{plain}) printf("%d\n", which(node.value));
    return 0;
}
