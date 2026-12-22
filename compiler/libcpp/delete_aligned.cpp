// operator delete(void *, align_val_t): free (the aligned operator new's
// memory is posix_memalign's).
#include <new>
#include <stdlib.h>

void operator delete(void *p, std::align_val_t) noexcept { free(p); }
