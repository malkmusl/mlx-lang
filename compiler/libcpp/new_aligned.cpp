// operator new(size_t, align_val_t): memory aligned as asked, from
// posix_memalign (freed by free, so by the aligned operator delete).
#include <new>
#include <stdlib.h>
#include <stdio.h>

void *operator new(size_t size, std::align_val_t alignment) {
    size_t align = (size_t)alignment;
    if (align < sizeof(void *)) align = sizeof(void *);
    void *memory = 0;
    if (posix_memalign(&memory, align, size ? size : 1) != 0 || !memory) {
        fputs("operator new: out of memory\n", stderr);
        abort();
    }
    return memory;
}
