// operator delete[](void *, align_val_t).
#include <new>

void operator delete[](void *p, std::align_val_t alignment) noexcept { operator delete(p, alignment); }
