// std::atomic of class types of every size: 1, 2, 4 and 8 bytes through
// the builtins (aligned to their size), 3, 5 to 7 and more than 8 bytes
// under a lock, which writes no byte beside the object and keeps all of
// it; threads doing compare_exchange on a 16-byte value lose no update.
#include <atomic>
#include <thread>
#include <cstdio>
struct C3 { char a, b, c; };
struct C4 { char a[4]; };
struct C6 { char a[6]; };
struct C8 { char a[8]; };
struct P16 { long x, y; };
struct Holder { std::atomic<C3> v; char after[5]; };
struct Holder6 { std::atomic<C6> v; char after[2]; };
static std::atomic<P16> shared;
static void work() {
    for (int i = 0; i < 20000; i++) {
        P16 seen = shared.load();
        while (!shared.compare_exchange_weak(seen, P16{seen.x + 1, seen.y + 2})) {}
    }
}
int main() {
    Holder h;
    for (int i = 0; i < 5; i++) h.after[i] = 'A' + i;
    h.v.store(C3{1, 2, 3});
    C3 r = h.v.load();
    printf("C3 sizeof %zu after=%.5s %d %d %d\n", sizeof(std::atomic<C3>), h.after, r.a, r.b, r.c);
    Holder6 g;
    g.after[0] = 'x'; g.after[1] = 'y';
    g.v.store(C6{{1, 2, 3, 4, 5, 6}});
    C6 old = g.v.exchange(C6{{7, 7, 7, 7, 7, 7}});
    printf("C6 after=%.2s old %d %d new %d\n", g.after, old.a[0], old.a[5], g.v.load().a[5]);
    std::atomic<P16> p;
    p.store(P16{11, 22});
    P16 q = p.load();
    printf("P16 %ld %ld\n", q.x, q.y);
    P16 e{11, 22};
    bool ok = p.compare_exchange_strong(e, P16{33, 44});
    q = p.load();
    printf("cas %d %ld %ld\n", ok, q.x, q.y);
    e = P16{11, 99};
    ok = p.compare_exchange_strong(e, P16{55, 66});
    q = p.load();
    printf("cas %d expected %ld %ld now %ld %ld\n", ok, e.x, e.y, q.x, q.y);
    printf("aligned %zu %zu\n", alignof(std::atomic<C4>), alignof(std::atomic<C8>));
    printf("lock free %d %d %d\n", (int)std::atomic<C4>::is_always_lock_free, (int)std::atomic<C8>().is_lock_free(), (int)std::atomic<int>::is_always_lock_free);
    printf("not lock free %d %d\n", (int)std::atomic<C3>::is_always_lock_free, (int)std::atomic<P16>::is_always_lock_free);
    shared.store(P16{0, 0});
    std::thread a(work), b(work), c(work);
    work();
    a.join(); b.join(); c.join();
    P16 total = shared.load();
    printf("threads %ld %ld\n", total.x, total.y);
    return 0;
}
