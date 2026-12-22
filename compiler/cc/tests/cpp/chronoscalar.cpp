// A duration times or over a count is a duration of the common type of
// the two reps (seconds(3) * 1.5 is 4.5 seconds, not 4), from either
// side; of two integers it stays an integer.
#include <chrono>
#include <cstdio>
#include <type_traits>
using namespace std::chrono;
int main() {
    auto a = seconds(3) * 1.5;
    printf("seconds(3)*1.5 = %g double %d\n", (double)a.count(), (int)std::is_same<decltype(a)::rep, double>::value);
    auto b = milliseconds(10) / 4.0;
    printf("ms(10)/4.0 = %g\n", (double)b.count());
    auto c = 2.5f * seconds(2);
    printf("2.5f*s(2) = %g\n", (double)c.count());
    auto d = minutes(7) / 2;
    printf("min(7)/2 = %lld integer %d\n", (long long)d.count(), (int)std::is_integral<decltype(d)::rep>::value);
    milliseconds e = duration_cast<milliseconds>(seconds(1) * 0.25);
    printf("s(1)*0.25 = %lld ms\n", (long long)e.count());
    printf("ratio s(10)/s(4) = %lld\n", (long long)(seconds(10) / seconds(4)));
    return 0;
}
