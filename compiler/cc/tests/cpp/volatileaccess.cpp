// C++'s volatile lvalues: a member of a volatile object, `*this` in a
// volatile member function, a reference and a template's parameter
// deduced from one. Each access is counted through a guarded page
// (../volatileaccess.c).
#include <signal.h>
#include <cstdio>
#include <cstring>
#include <sys/mman.h>
#include <ucontext.h>

struct Port {
    int value, other;
    int twice() volatile { return value + value; }
    int among() const volatile { return value == 4 || value == 5 || value == 9; }
    void set(int v) volatile { value = v; other = v + 1; }
    int difference() { return value - other; }
};

static Port *port;
static volatile int accesses;

static void onFault(int, siginfo_t *, void *context) {
    accesses++;
    mprotect(port, 4096, PROT_READ | PROT_WRITE);
    static_cast<ucontext_t *>(context)->uc_mcontext.gregs[REG_EFL] |= 0x100;
}
static void onStep(int, siginfo_t *, void *context) {
    mprotect(port, 4096, PROT_NONE);
    static_cast<ucontext_t *>(context)->uc_mcontext.gregs[REG_EFL] &= ~0x100L;
}

[[gnu::noinline]] static int called(volatile Port &p) { return p.twice() + p.among(); }
[[gnu::noinline]] static int referred(volatile int &r) { return r * r; }
template <class T> [[gnu::noinline]] int twiceAt(volatile T *p) { return p[0] + p[0]; }
template <class T> [[gnu::noinline]] int total(T *p) { return *p + *p; }

template <class F> static void count(const char *name, F f) {
    mprotect(port, 4096, PROT_NONE);
    accesses = 0;
    int value = f();
    int made = accesses;
    mprotect(port, 4096, PROT_READ | PROT_WRITE);
    std::printf("%s %d: %d\n", name, value, made);
}

// A constant one is no constant expression: read each time, and (C++
// [basic.link]) of external linkage at namespace scope.
const volatile int version = 11;
template <class T> struct Box {
    volatile T held;
    T get() const { return held; }
    void put(T value) { held = value; }
};

int main() {
    struct sigaction action;
    std::memset(&action, 0, sizeof action);
    action.sa_flags = SA_SIGINFO;
    action.sa_sigaction = onFault;
    sigaction(SIGSEGV, &action, nullptr);
    action.sa_sigaction = onStep;
    sigaction(SIGTRAP, &action, nullptr);
    port = static_cast<Port *>(mmap(nullptr, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0));
    volatile Port *shared = port;
    shared->set(9);
    count("called", [&] { return called(*shared); });
    count("referred", [&] { return referred(shared->value); });
    count("twice at", [&] { return twiceAt(&shared->other); });
    count("total", [&] { return total(&shared->value); });
    count("set", [&] { shared->set(4); return 0; });

    volatile Port held;
    held.set(4);
    Port plain;
    plain.set(6);
    std::printf("%d %d %d %d\n", held.twice(), held.among(), plain.twice(), plain.difference());
    Box<double> real;
    real.put(2.5);
    Box<bool> flag;
    flag.put(true);
    std::printf("%g %d %d\n", real.get(), flag.get(), version + version);
    volatile int x = 5;
    auto y = x;
    y += 1;
    auto &z = x;
    z = y;
    const auto c = x;
    int *volatile pointer = &y;
    *pointer += 1;
    [&x] { x = x + 1; }();
    std::printf("%d %d %d\n", x, y, c);
    volatile Port *made = new Port{ 1, 2 };
    made->value++;
    std::printf("%d %d\n", made->twice(), made->among());
    return 0;
}
