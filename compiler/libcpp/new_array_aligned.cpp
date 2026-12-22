// operator new[](size_t, align_val_t).
#include <new>

void *operator new[](size_t size, std::align_val_t alignment) { return operator new(size, alignment); }
