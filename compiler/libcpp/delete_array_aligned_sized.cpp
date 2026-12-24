// operator delete[](void *, size_t, align_val_t).
#include <new>

void operator delete[](void *p, size_t, std::align_val_t alignment) noexcept { operator delete[](p, alignment); }
