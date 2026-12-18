// A C++ program on brixOS with mlxlibcpp (libmlxcpp.a, the host's archive:
// mlx-cc's objects call the C library, whichever system it runs on;
// -fexceptions -lmlxcpp, tools/check_brix_libc.sh): exceptions thrown through several
// frames and caught by type, std::thread, an exception thrown and caught
// on each thread (each keeps its own try frames), and a thread_local
// int that each thread has a copy of, starting from its initial value.
#include <atomic>
#include <cstdio>
#include <stdexcept>
#include <string>
#include <thread>
#include <vector>

thread_local int perThread = 5;
static std::atomic<int> total{0};

struct Failure : std::runtime_error {
    explicit Failure(const char *what) : std::runtime_error(what) {}
    int code = 42;
};

static int deep(int depth) {
    if (depth == 0) throw Failure("deep");
    return deep(depth - 1) + 1;
}

int main() {
    try {
        deep(5);
        std::puts("no exception");
        return 1;
    } catch (const Failure &failure) {
        std::printf("caught %s %d\n", failure.what(), failure.code);
    }
    try {
        throw std::string("a string");
    } catch (const std::exception &) {
        std::puts("caught as std::exception");
        return 2;
    } catch (const std::string &text) {
        std::printf("caught %s\n", text.c_str());
    }
    std::vector<std::thread> threads;
    for (int index = 0; index < 4; index++) {
        threads.emplace_back([index] {
            perThread += index;
            try {
                if (index % 2 == 1) throw std::runtime_error("odd");
            } catch (const std::exception &) {
                perThread += 100;
            }
            total += perThread;
        });
    }
    for (std::thread &thread : threads) thread.join();
    std::printf("main's thread_local %d\n", perThread);
    std::printf("the threads' sum %d\n", total.load());
    std::puts("C++ runtime ok");
    return 0;
}
