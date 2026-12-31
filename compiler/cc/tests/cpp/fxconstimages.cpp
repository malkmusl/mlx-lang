// A constexpr local of a class type is the bytes the evaluator made: the
// fast back end reads them where they lie in the constant data
// (tools/check_fx.sh counts what the functions store), and copies them
// when the program can tell (it changes a copy, or gives the address
// away). WTF::enumName's table of names is one.
extern "C" int printf(const char *, ...);

struct Name { const char *text; unsigned long length; };
template<int N> constexpr Name nameOf() { return N % 3 == 0 ? Name { "three", 5 } : N & 1 ? Name { "odd", 3 } : Name { "even", 4 }; }

template<class T, unsigned long N> struct Table {
    T values[N];
    constexpr const T &operator[](unsigned long at) const { return values[at]; }
    constexpr T &operator[](unsigned long at) { return values[at]; }
    constexpr unsigned long size() const { return N; }
};
template<int... I> struct Numbers { };
template<int N, int... I> struct UpTo : UpTo<N - 1, N - 1, I...> { };
template<int... I> struct UpTo<0, I...> { typedef Numbers<I...> type; };
template<int... I> constexpr auto tableOf(Numbers<I...>) { return Table<Name, sizeof...(I)> { { nameOf<I>()... } }; }
constexpr auto names() { return tableOf(UpTo<12>::type()); }

[[gnu::noinline]] Name nameAt(unsigned long at)
{
    constexpr auto all = names();
    if (at >= all.size()) return Name { "none", 0 };
    return all[at];
}

struct Weights { int a[5]; double scale; constexpr int operator[](int at) const { return a[at]; } };
constexpr Weights weights() { return Weights { { 1, 3, 9, 27, 81 }, 0.5 }; }

[[gnu::noinline]] double weigh(const int *values)
{
    constexpr Weights w = weights();
    int sum = 0;
    for (int at = 0; at < 5; at++) sum += w[at] * values[at];
    return sum * w.scale;
}

// The program changes its copy: the next call finds the first bytes.
[[gnu::noinline]] unsigned long changed(unsigned long at)
{
    constexpr auto all = names();
    auto mine = all;
    mine[at].length += 100;
    unsigned long sum = 0;
    for (unsigned long k = 0; k < mine.size(); k++) sum = sum * 3 + mine[k].length;
    return sum + all[at].length;
}

// Two activations' objects are two.
[[gnu::noinline]] int differ(const Weights *other, int depth)
{
    constexpr Weights w = weights();
    if (depth == 0) return differ(&w, 1);
    return (other != &w) * 10 + other->a[2] + w.a[3];
}

// A member the program may write although the object is constant.
struct Counted { mutable int uses; int start[6]; constexpr int next(int at) const { return start[at]; } };
constexpr Counted counted() { return Counted { 0, { 5, 4, 3, 2, 1, 0 } }; }
[[gnu::noinline]] int uses(int at)
{
    constexpr Counted c = counted();
    c.uses += at;
    c.uses += c.next(at);
    return c.uses;
}

// Aligned further than its type.
[[gnu::noinline]] unsigned long placed(int at)
{
    alignas(64) constexpr Weights w = weights();
    const Weights *p = &w;
    return (reinterpret_cast<unsigned long>(p) & 63) + (unsigned long)p->a[at];
}

int main()
{
    unsigned long total = 0;
    for (unsigned long at = 0; at < 14; at++) {
        Name n = nameAt(at);
        total = total * 7 + n.length;
        printf("%s ", n.text);
    }
    printf("%lu\n", total);
    int values[5] = { 2, 0, 1, 1, 3 };
    printf("%.2f\n", weigh(values));
    printf("%lu %lu %lu\n", changed(2), changed(2), changed(7));
    printf("%d\n", differ(nullptr, 0));
    printf("%d %d\n", uses(1), uses(3));
    printf("%lu %lu\n", placed(0), placed(4));
    return 0;
}
