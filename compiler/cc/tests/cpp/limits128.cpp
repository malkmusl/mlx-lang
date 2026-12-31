// numeric_limits of the 128-bit integers: without them the general template
// answers 0 for min and max, and WTF's checked multiplication of __int128
// (Int128.h, CheckedArithmetic.h) called a product too large that is not
// (a negative duration in Intl.DurationFormat, the time in the bar of
// <video controls>).
#include <limits>
#include <stdio.h>

typedef __int128 wide;
typedef unsigned __int128 uwide;

static void say(const char* name, uwide value) {
    printf("%s %016llx%016llx\n", name, (unsigned long long)(value >> 64), (unsigned long long)value);
}

// What WTF's CheckedArithmetic does before it multiplies.
template <class R> static bool multiply(R left, R right, R& out) {
    if (left < 0) {
        if (right > 0 && left < std::numeric_limits<R>::min() / right) return false;
        if (right < 0 && left < std::numeric_limits<R>::max() / right) return false;
    } else if (right > 0 && left > std::numeric_limits<R>::max() / right) {
        return false;
    }
    out = left * right;
    return true;
}

static_assert(std::numeric_limits<wide>::is_specialized && std::numeric_limits<wide>::is_signed && std::numeric_limits<wide>::is_integer);
static_assert(std::numeric_limits<uwide>::is_specialized && !std::numeric_limits<uwide>::is_signed);
static_assert(std::numeric_limits<wide>::digits == 127 && std::numeric_limits<wide>::digits10 == 38);
static_assert(std::numeric_limits<uwide>::digits == 128 && std::numeric_limits<uwide>::digits10 == 38);
static_assert(std::numeric_limits<wide>::min() < 0 && std::numeric_limits<wide>::min() == std::numeric_limits<wide>::lowest());
static_assert(std::numeric_limits<wide>::max() + std::numeric_limits<wide>::min() == -1);

int main() {
    say("min", (uwide)std::numeric_limits<wide>::min());
    say("max", (uwide)std::numeric_limits<wide>::max());
    say("umin", std::numeric_limits<uwide>::min());
    say("umax", std::numeric_limits<uwide>::max());
    volatile long long seconds = -2, nanoseconds = 1000000000;
    wide product = 0;
    bool fits = multiply<wide>(seconds, nanoseconds, product);
    printf("%d %lld\n", fits, (long long)product);
    fits = multiply<wide>(std::numeric_limits<wide>::min(), nanoseconds, product);
    printf("%d\n", fits);
    fits = multiply<wide>(std::numeric_limits<wide>::max() / nanoseconds, nanoseconds, product);
    printf("%d\n", fits);
    fits = multiply<wide>(std::numeric_limits<wide>::max() / nanoseconds + 1, nanoseconds, product);
    printf("%d\n", fits);
}
