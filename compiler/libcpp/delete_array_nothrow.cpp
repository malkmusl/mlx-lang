// operator delete[](void *, nothrow_t): operator delete[](void *).
#include <new>

void operator delete[](void *p, const std::nothrow_t &) noexcept { operator delete[](p); }
