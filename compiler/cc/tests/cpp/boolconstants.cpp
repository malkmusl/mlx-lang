// A value converted to bool is true when it is not zero ([conv.bool]),
// in a constant evaluation as at run time: a constexpr function's
// result and parameter, a member's initializer, a default member
// initializer, an array's elements, a static member.
#include <stdio.h>
enum : unsigned { Bold = 1u << 0, Hidden = 1u << 9, Far = 1u << 31 };
constexpr bool has(unsigned flags, unsigned flag) { return flags & flag; }
constexpr int takes(bool given) { return given + 1; }
constexpr bool wide(long long v) { bool b = v; return b; }
constexpr bool real(double v) { return v; }
constexpr int steps(int flags) {
    bool any = false;
    for (int bit = 1; bit < 0x1000; bit <<= 1) any = any || (flags & bit);
    bool last = flags & 0x100;
    return any * 10 + last;
}
struct Style {
    bool hidden;
    bool bold;
    bool far : 1;
    constexpr Style(unsigned flags) : hidden(flags & Hidden), bold(flags & Bold), far(flags & Far) { }
};
struct Defaults { bool enabled = 512; int after = 7; };
struct Feature { static const bool enabled = Hidden; static constexpr bool other = has(Far, Far); };
template <unsigned F> struct Mask { static constexpr bool set = F & Hidden; };
constexpr bool hiddenSet = has(Bold | Hidden, Hidden);
constexpr Style style(Bold | Hidden);
constexpr Style far(Far);
constexpr Defaults defaults{};
constexpr bool flags[] = { bool(256), (Bold | Hidden) != Bold, wide(1LL << 40) };
const bool global = Hidden;
int object;
bool address = &object;

static_assert(has(0x300, 0x100), "bit 8 is set");
static_assert(has(0x300, 0x100) == true && !has(0x300, 0x400));
static_assert(takes(Hidden) == 2 && takes(0) == 1 && wide(1LL << 40) && real(0.25) && !real(-0.0));
static_assert(style.hidden && style.bold && !style.far && far.far && !far.hidden);
static_assert(defaults.enabled && defaults.after == 7 && Mask<Hidden>::set && !Mask<Bold>::set);
static_assert(steps(0x100) == 11 && steps(0x200) == 10 && steps(0) == 0);

__attribute__((noinline)) static int widen(int x) { return x; }
int main() {
    volatile unsigned some = Bold | Hidden;
    Style atRunTime(some);
    printf("%d %d %d %d\n", widen(hiddenSet), widen(style.hidden), widen(style.bold), widen(defaults.enabled));
    printf("%d %d %d\n", widen(flags[0]), widen(flags[1]), widen(flags[2]));
    printf("%d %d %d %d\n", widen(Feature::enabled), widen(Feature::other), widen(global), widen(address));
    printf("%d %d %d\n", widen(has(some, Hidden)), widen(atRunTime.hidden), widen(atRunTime.far));
    return 0;
}
