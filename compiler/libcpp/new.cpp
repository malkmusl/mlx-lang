// operator new(size_t), which `new` calls (include/c++/new), over
// malloc. A program may define its own instead: the linker takes this
// from the archive only when nothing else defines it.
// (Each replaceable allocation function is an object of its own in
// libmlxcpp.a, so a program that defines some of them and uses the others
// gets the archive's others without a second definition of its own.)
#include <new>
#include <stdlib.h>
#include <stdio.h>

void *operator new(size_t size) {
    void *memory = malloc(size ? size : 1);
    if (!memory) {
        fputs("operator new: out of memory\n", stderr);
        abort();
    }
    return memory;
}
