// <new>'s other allocation functions: std::nothrow and the nothrow
// forms, std::align_val_t and the aligned forms (memory aligned as
// asked), the sized deletes, and std::allocator of a type aligned to 64
// bytes.
#include <new>
#include <memory>
#include <cstdio>
#include <cstdint>
struct alignas(64) Line { char bytes[64]; };
int main() {
    int *a = new (std::nothrow) int(5);
    int *b = new (std::nothrow) int[3]{1, 2, 3};
    printf("nothrow %d %d\n", *a, b[2]);
    delete a;
    delete[] b;
    int misaligned = 0;
    for (int i = 0; i < 20; i++) {
        void *p = ::operator new(100, std::align_val_t(64));
        void *q = ::operator new[](40, std::align_val_t(128));
        void *r = ::operator new(8, std::align_val_t(256), std::nothrow);
        misaligned += (uintptr_t)p % 64 != 0;
        misaligned += (uintptr_t)q % 128 != 0;
        misaligned += r == nullptr || (uintptr_t)r % 256 != 0;
        ::operator delete(p, std::align_val_t(64));
        ::operator delete[](q, 40, std::align_val_t(128));
        ::operator delete(r, std::align_val_t(256), std::nothrow);
    }
    void *s = ::operator new(24);
    ::operator delete(s, 24);
    void *t = ::operator new[](24, std::nothrow);
    ::operator delete[](t, 24);
    std::allocator<Line> lines;
    for (int i = 0; i < 20; i++) {
        Line *l = lines.allocate(3);
        misaligned += (uintptr_t)l % 64 != 0;
        lines.deallocate(l, 3);
    }
    printf("misaligned %d\n", misaligned);
    return 0;
}
