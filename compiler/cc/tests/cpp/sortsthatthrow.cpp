// Sorts whose comparison, or an element's copy or move, throws at every
// possible moment: what stable_sort holds outside the range is destroyed
// and its room given back, every element of the range can still be used,
// and none is destroyed twice.
#include <algorithm>
#include <cstdio>
#include <stdexcept>
#include <utility>
#include <vector>

static long alive, blocks, fuse;
static void burn() { if (fuse > 0 && --fuse == 0) throw std::runtime_error("now"); }

struct Owner {
    int v;
    int *held;
    void take(int value) { held = new int(value); blocks++; }
    void drop() { if (held) blocks--; delete held; held = nullptr; }
    Owner(int v) : v(v), held(nullptr) { take(v); alive++; }
    Owner(const Owner &o) : v(o.v), held(nullptr) { burn(); take(o.v); alive++; }
    Owner(Owner &&o) : v(o.v), held(nullptr) { burn(); held = o.held; o.held = nullptr; alive++; }
    Owner &operator=(const Owner &o) { burn(); if (this != &o) { drop(); v = o.v; take(o.v); } return *this; }
    Owner &operator=(Owner &&o) { burn(); std::swap(held, o.held); std::swap(v, o.v); return *this; }
    ~Owner() { drop(); alive--; }
};

int main() {
    const char *names[] = { "sort", "stable_sort", "partial_sort", "nth_element" };
    for (int op = 0; op < 4; op++) {
        int bad = 0, threw = 0, sorted = 0;
        for (long at = 1; at < 3000; at += 7) {
            {
                std::vector<Owner> v;
                v.reserve(70);
                for (int i = 0; i < 70; i++) v.emplace_back(i * 29 % 70);
                auto less = [](const Owner &a, const Owner &b) { burn(); return a.v < b.v; };
                fuse = at;
                try {
                    if (op == 0) std::sort(v.begin(), v.end(), less);
                    else if (op == 1) std::stable_sort(v.begin(), v.end(), less);
                    else if (op == 2) std::partial_sort(v.begin(), v.begin() + 20, v.end(), less);
                    else std::nth_element(v.begin(), v.begin() + 20, v.end(), less);
                    sorted++;
                } catch (const std::exception &) {
                    threw++;
                }
                fuse = 0;
                for (Owner &o : v) { if (o.held && *o.held != o.v) bad++; o = Owner(3); }
                if (alive != 70 || blocks != 70) bad++;
            }
            if (alive != 0 || blocks != 0) { bad++; alive = blocks = 0; }
        }
        printf("%s: %s, %d bad\n", names[op], threw > 0 && sorted > 0 ? "thrown at and sorted" : "not both", bad);
    }
}
