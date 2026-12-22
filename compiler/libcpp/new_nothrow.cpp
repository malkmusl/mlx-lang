// operator new(size_t, nothrow_t): operator new (which ends the program
// rather than throw when memory runs out).
#include <new>

void *operator new(size_t size, const std::nothrow_t &) noexcept { return operator new(size); }
