// operator delete[](void *, size_t): operator delete[](void *).
#include <new>

void operator delete[](void *p, size_t) noexcept { operator delete[](p); }
