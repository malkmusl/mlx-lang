// operator new[](size_t, nothrow_t): operator new[].
#include <new>

void *operator new[](size_t size, const std::nothrow_t &) noexcept { return operator new[](size); }
