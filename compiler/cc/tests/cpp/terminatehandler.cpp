// std::set_terminate and get_terminate, std::uncaught_exceptions while
// a throw destroys locals, a destructor that throws and catches inside
// itself during that, and one whose exception leaves it during that:
// std::terminate, which runs the handler set.
#include <cstdio>
#include <cstdlib>
#include <exception>
static void handler() {
    printf("my terminate\n");
    fflush(stdout);
    _Exit(3);
}
struct Watch {
    ~Watch() { printf("~Watch uncaught=%d\n", std::uncaught_exceptions()); }
};
struct Inner {
    ~Inner() {
        try { throw 5; } catch (int i) { printf("~Inner caught %d inside\n", i); }
    }
};
struct Bad {
    ~Bad() noexcept(false) { throw 2; }
};
int main() {
    std::terminate_handler first = std::set_terminate(handler);
    printf("default set %d, now %d\n", first != nullptr, std::get_terminate() == handler);
    printf("uncaught=%d %d\n", std::uncaught_exceptions(), (int)std::uncaught_exception());
    try {
        Watch w;
        Inner i;
        throw 1;
    } catch (int e) {
        printf("caught %d uncaught=%d\n", e, std::uncaught_exceptions());
    }
    try {
        Bad b;
        throw 1;
    } catch (int e) {
        printf("caught %d\n", e);
    }
    printf("after\n");
    return 0;
}
