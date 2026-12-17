// Inlined bodies whose pointer locals start as a copy of a pointer
// parameter and are then stepped through their address:
//   - a second site of one function, whose local was given a place of the
//     frame at the first (std::upper_bound's `middle`, advanced by
//     reference, twice in one caller);
//   - a local stepped by `bytes++` after `bytes = data` (Skia's
//     KeyBuilder::addBytes, inlined at sites with and without a local's
//     address as its argument).
// And `!`, `!!` and bool conversions of comparisons and bools.
#include <cstdio>
#include <cstdint>
#include <initializer_list>
#include <string_view>
template <class It, class D> void step(It &it, D n) { it += n; }
template <typename I, typename T, typename C> I upper(I first, I last, const T &value, C less)
{
    long n = last - first;
    while (n > 0) {
        long half = n / 2;
        I middle = first;
        step(middle, half);
        if (!less(value, *middle)) {
            first = ++middle;
            n -= half + 1;
        } else
            n = half;
    }
    return first;
}
struct Less {
    bool operator()(const int& a, const int& b) const { return a < b; }
};
struct Keys {
    uint32_t value = 0;
    virtual ~Keys() { }
    virtual void addBits(uint32_t bits, uint32_t v, std::string_view label) { value = value * 31 + v + bits + label.size(); }
    void addBytes(uint32_t count, const void* data, std::string_view label)
    {
        const uint8_t* bytes = reinterpret_cast<const uint8_t*>(data);
        for (; count-- > 0; bytes++)
            this->addBits(8, *bytes, label);
    }
};
struct Face {
    uint16_t a, b, c;
    uint8_t d, e;
};
struct Settings {
    Face cw, ccw;
    void key(Keys* k, bool refs) const
    {
        if (refs) {
            k->addBytes(sizeof(Face), &cw, "cw");
            k->addBytes(sizeof(Face), &ccw, "ccw");
        } else {
            Face faces[2];
            faces[0] = cw;
            faces[0].a = 0;
            faces[1] = ccw;
            faces[1].a = 0;
            k->addBytes(sizeof(Face), &faces[0], "cw");
            k->addBytes(sizeof(Face), &faces[1], "ccw");
        }
    }
};
static bool flag(unsigned v, unsigned f) { return v & f; }
static bool both(unsigned v) { return flag(v, 8) && flag(v, 0x200); }
int main()
{
    int numbers[7] = { 1, 2, 2, 2, 4, 6, 6 };
    int* two = upper(numbers, numbers + 7, 2, Less { });
    int* five = upper(numbers, numbers + 7, 5, Less { });
    printf("upper: %d %d\n", int(two - numbers), int(five - numbers));
    Settings settings { { 1, 2, 3, 4, 5 }, { 6, 7, 8, 9, 10 } };
    Keys with, without;
    settings.key(&with, true);
    settings.key(&without, false);
    printf("keys: %u %u\n", with.value, without.value);
    for (unsigned v : { 0u, 8u, 0x200u, 0x208u }) {
        bool b = both(v);
        printf("%u: %d %d %d %d\n", v, int(b), int(!b), int(!!both(v)), int(!(v < 0x200)));
    }
    return 0;
}
