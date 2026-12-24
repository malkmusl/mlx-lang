// operator delete[](void *): operator delete.
#include <new>

void operator delete[](void *p) { operator delete(p); }
