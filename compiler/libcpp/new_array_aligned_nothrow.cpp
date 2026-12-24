// operator new[](size_t, align_val_t, nothrow_t).
#include <new>

void *operator new[](size_t size, std::align_val_t alignment, const std::nothrow_t &) noexcept { return operator new[](size, alignment); }
