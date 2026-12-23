// A library opened with RTLD_LAZY that calls a function nobody has: it
// opens, and what does not call that function runs (tools/check_mlxlibc.sh:
// under glibc and under libmlxc.so.1 as the loader). Built with -DLIBRARY it
// is that library.
#ifdef LIBRARY
int nobody_has_this(int);
int lazy_known(int value) { return value + 7; }
int lazy_unknown(int value) { return nobody_has_this(value); }
#else
#include <dlfcn.h>
#include <stdio.h>
int main(int count, char **arguments)
{
    if (count < 2) return 2;
    void *library = dlopen(arguments[1], RTLD_LAZY);
    if (!library) { printf("dlopen: %s\n", dlerror()); return 1; }
    int (*known)(int) = (int (*)(int))dlsym(library, "lazy_known");
    printf("%d\n", known ? known(35) : -1);
    printf("the other is %s\n", dlsym(library, "lazy_unknown") ? "there" : "missing");
    return 0;
}
#endif
