// operator delete(void *): free.
#include <new>
#include <stdlib.h>

void operator delete(void *p) { free(p); }
