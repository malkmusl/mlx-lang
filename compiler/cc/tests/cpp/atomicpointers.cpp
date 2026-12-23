// std::atomic of pointers (their arithmetic counts in objects) and of
// floating-point types; ATOMIC_FLAG_INIT.
#include <atomic>
#include <cstdio>

template<class T> static void scalar(T x, T y) {
    std::atomic<T> a{x};
    T was = a.exchange(y);
    T expected = x;
    bool wrong = a.compare_exchange_strong(expected, x);
    bool right = a.compare_exchange_strong(expected, x);
    printf("%g %g %d %g %d %g\n", (double)was, (double)y, wrong, (double)expected, right, (double)a.load());
}

int main() {
    int array[8];
    std::atomic<int *> p{array};
    int *first = p++, *second = ++p;
    p += 3;
    int *third = p--;
    int *fourth = p.fetch_add(2), *fifth = p.fetch_sub(4);
    p -= 1;
    printf("%d %d %d %d %d %d\n", (int)(first - array), (int)(second - array), (int)(third - array), (int)(fourth - array), (int)(fifth - array), (int)(p - array));
    scalar<double>(1.5, 2.5);
    scalar<float>(0.25f, -3);
    std::atomic_flag flag = ATOMIC_FLAG_INIT;
    printf("%d ", flag.test_and_set());
    printf("%d\n", flag.test_and_set());
}
