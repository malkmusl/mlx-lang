// std::sort, stable_sort, stable_partition and inplace_merge on large
// ranges: 200000 equal keys, ascending, descending, organ-pipe and
// pseudo-random inputs (a quicksort that sends equal keys to one side
// recurses n deep; an insertion sort takes n^2 steps), checking the
// order, stability and that every element is kept.
#include <algorithm>
#include <vector>
#include <cstdio>
struct Item { int key, seq; };
static unsigned next(unsigned &s) { s = s * 1103515245u + 12345u; return s >> 8; }
static bool sorted(const std::vector<int> &v) {
    for (size_t i = 1; i < v.size(); i++)
        if (v[i] < v[i - 1]) return false;
    return true;
}
static long sum(const std::vector<int> &v) {
    long t = 0;
    for (int x : v) t += x;
    return t;
}
int main() {
    const int n = 200000;
    unsigned seed = 7;
    for (int shape = 0; shape < 5; shape++) {
        std::vector<int> v(n);
        for (int i = 0; i < n; i++) {
            if (shape == 0) v[i] = 5;
            else if (shape == 1) v[i] = i;
            else if (shape == 2) v[i] = n - i;
            else if (shape == 3) v[i] = i < n / 2 ? i : n - i;
            else v[i] = (int)(next(seed) % 1000);
        }
        long before = sum(v);
        std::vector<int> w = v;
        std::sort(v.begin(), v.end());
        std::sort(w.begin(), w.end(), [](int a, int b) { return a > b; });
        std::reverse(w.begin(), w.end());
        printf("sort shape %d: %d %d %d\n", shape, sorted(v), sum(v) == before, v == w);
    }
    std::vector<Item> items(n);
    for (int i = 0; i < n; i++) items[i] = Item{(int)(next(seed) % 100), i};
    std::stable_sort(items.begin(), items.end(), [](const Item &a, const Item &b) { return a.key < b.key; });
    bool stable = true;
    for (int i = 1; i < n; i++)
        if (items[i].key < items[i - 1].key || (items[i].key == items[i - 1].key && items[i].seq < items[i - 1].seq)) stable = false;
    printf("stable_sort: %d\n", stable);
    std::vector<int> p(n);
    for (int i = 0; i < n; i++) p[i] = i;
    auto cut = std::stable_partition(p.begin(), p.end(), [](int x) { return x % 3 == 0; });
    bool parted = true;
    for (auto at = p.begin(); at != p.end(); ++at) {
        if ((at < cut) != (*at % 3 == 0)) parted = false;
        if (at != p.begin() && at != cut && *at < *(at - 1)) parted = false;
    }
    printf("stable_partition: %ld %d\n", (long)(cut - p.begin()), parted);
    std::vector<int> m(n);
    for (int i = 0; i < n; i++) m[i] = i < n / 2 ? 2 * i : 2 * (i - n / 2) + 1;
    std::inplace_merge(m.begin(), m.begin() + n / 2, m.end());
    bool merged = true;
    for (int i = 0; i < n; i++)
        if (m[i] != i) merged = false;
    printf("inplace_merge: %d\n", merged);
    std::vector<int> e(n, 3);
    e[n / 3] = 1;
    std::nth_element(e.begin(), e.begin(), e.end());
    std::partial_sort(e.begin(), e.begin() + 10, e.end());
    printf("nth_element and partial_sort: %d %d\n", e[0], e[9]);
    std::vector<int> small = {5, 3, 9, 1, 1, 7, 0, 2, 8, 6, 4, 3, 2, 9, 0, 1, 5, 7, 3, 2};
    std::sort(small.begin(), small.end());
    for (int x : small) printf("%d", x);
    printf("\n");
    return 0;
}
