// The array behind a std::initializer_list is a temporary bound to the
// list as a reference would be ([dcl.init.list]/6): its elements end with
// the full expression for an argument, with the list it initializes for a
// variable or a member of an aggregate made by braces.
#include <cstdio>
#include <initializer_list>
#include <map>
#include <string>
#include <vector>
struct Say {
    int n;
    static int alive;
    explicit Say(int n) : n(n) { alive++; std::printf("+%d ", n); }
    Say(const Say &o) : n(o.n) { alive++; std::printf("c%d ", n); }
    ~Say() { alive--; std::printf("-%d ", n); }
};
int Say::alive;
int sum(std::initializer_list<Say> list) { int s = 0; for (const Say &e : list) s += e.n; return s; }
struct Bag { int total = 0; Bag() {} Bag(std::initializer_list<Say> list) { for (const Say &e : list) total += e.n; } };
struct Member { Bag bag; Member() : bag{ Say(10), Say(11) } {} };
struct Named { std::initializer_list<Say> list; int k; };
struct Held { const Say &e; };
void line(const char *what, int value) { std::printf("| %s %d alive %d\n", what, value, Say::alive); }
int main() {
    int r = sum({ Say(1), Say(2) }); line("argument", r);
    { Bag bag{ Say(3), Say(4) }; line("constructor", bag.total); }
    { Bag bag = { Say(3), Say(4) }; line("copied", bag.total); }
    r = Bag{ Say(5) }.total; line("temporary", r);
    { Bag *bag = new Bag{ Say(6), Say(7) }; line("new", bag->total); delete bag; }
    { Member m; line("member", m.bag.total); }
    { std::initializer_list<Say> named = { Say(12), Say(13) }; line("variable", named.size()); } line("after", 0);
    { std::initializer_list<Say> named{ Say(12), Say(13) }; line("variable", named.begin()->n); } line("after", 0);
    { auto named = { Say(14), Say(15) }; line("auto", named.begin()[1].n); } line("after", 0);
    { const std::initializer_list<Say> &r = { Say(16), Say(17) }; line("reference", r.begin()[1].n); } line("after", 0);
    { Named n{ { Say(18), Say(19) }, 1 }; line("aggregate", n.list.begin()[1].n); } line("after", 0);
    { Named n = { { Say(18), Say(19) }, 1 }; line("aggregate", n.list.begin()[1].n); } line("after", 0);
    { const Named &n = Named{ { Say(20) }, 1 }; line("temporary aggregate", n.list.begin()->n); } line("after", 0);
    { std::initializer_list<Held> l = { { Say(21) }, { Say(22) } }; line("references", l.begin()[1].e.n); } line("after", 0);
    for (int i = 0; i < 2; i++) { r = i ? sum({ Say(23) }) : sum({ Say(24), Say(25) }); line("branch", r); }
    r = Say::alive > 0 && sum({ Say(26) }); line("not reached", r);
    {
        std::vector<std::string> words{ "a string longer than its own buffer", "short" };
        std::map<std::string, std::vector<std::string>> m = { { "a key longer than its own buffer", { "one", "another string longer than its own" } }, { "k", {} } };
        std::printf("%zu %s %zu %s\n", words.size(), words[0].c_str(), m.size(), m.begin()->second[1].c_str());
    }
    return 0;
}
