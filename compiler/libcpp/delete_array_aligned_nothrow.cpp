// operator delete[](void *, align_val_t, nothrow_t).
#include <new>

void operator delete[](void *p, std::align_val_t alignment, const std::nothrow_t &) noexcept { operator delete[](p, alignment); }
