// The C++ shapes of ../classreads.c: a small trivially copyable object
// passed by value right after one of its doubles was read through the
// same reference or `this` (an accessor's test, then the call). The
// object's words and the double are two values, each in the registers of
// its own class (load forwarding passed the word that had been read as a
// double in an xmm register, and the callee saw a shifted object).
#include <cstdio>
#include <cstring>
#include <optional>
#include <utility>

struct Timing {
    double start; double duration; int iterations;
    bool running() const { return duration > 0; }
    double end() const { return start + duration * iterations; }
    void schedule() const;
};
struct Seconds {
    double value;
    explicit operator bool() const { return value != 0; }
    unsigned long bits() const { unsigned long word; std::memcpy(&word, &value, sizeof word); return word; }
};
struct Sample { Seconds at; long count; };

__attribute__((noinline)) void schedule(Timing t) { std::printf("schedule %g %g %d\n", t.start, t.duration, t.iterations); }
__attribute__((noinline)) void scheduleUntil(Timing t, double end) { std::printf("schedule %g %g %d until %g\n", t.start, t.duration, t.iterations, end); }
__attribute__((noinline)) void setOffset(int a, int b, int c, int d, int e, int f, std::optional<double> offset) {
    std::printf("offset: engaged %d value %g (after %d)\n", (int)offset.has_value(), offset ? *offset : -1.0, a + b + c + d + e + f);
}
__attribute__((noinline)) void setPair(int a, int b, int c, int d, int e, int f, std::pair<double, int> p) {
    std::printf("pair %g %d (after %d)\n", p.first, p.second, a + b + c + d + e + f);
}
__attribute__((noinline)) void record(Sample s, Seconds at) { std::printf("sample %g %ld at %g\n", s.at.value, s.count, at.value); }
__attribute__((noinline)) void recordBits(unsigned long bits, Seconds at) { std::printf("bits %lx of %g\n", bits, at.value); }

void Timing::schedule() const { if (running()) ::schedule(*this); }
__attribute__((noinline)) void scheduleIfRunning(const Timing &t) { if (t.running()) schedule(t); }
__attribute__((noinline)) void scheduleToEnd(const Timing &t) { scheduleUntil(t, t.end()); }
__attribute__((noinline)) void offsetIfLarge(const std::optional<double> &o) { if (o && *o > 1) setOffset(1, 2, 3, 4, 5, 6, o); }
__attribute__((noinline)) void pairIfLarge(const std::pair<double, int> &p) { if (p.first > 1) setPair(1, 2, 3, 4, 5, 6, p); }
__attribute__((noinline)) void recordIfSet(const Sample &s) { if (s.at) record(s, s.at); }
__attribute__((noinline)) void bitsOf(const Seconds &s) { recordBits(s.bits(), s); }
__attribute__((noinline)) Timing later(const Timing &t) { Timing copy = t; copy.start = t.start + t.duration; return copy; }

int main() {
    Timing timing = { 2.5, 4.5, 3 };
    scheduleIfRunning(timing);
    scheduleToEnd(timing);
    timing.schedule();
    schedule(later(timing));
    std::optional<double> o = 7.5;
    offsetIfLarge(o);
    std::pair<double, int> p(8.5, 9);
    pairIfLarge(p);
    Sample s = { Seconds { 10.5 }, 11 };
    recordIfSet(s);
    bitsOf(s.at);
    return 0;
}
