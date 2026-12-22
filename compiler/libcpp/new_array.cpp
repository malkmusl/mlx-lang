// operator new[](size_t): calls operator new (a program's, when it has one).
#include <new>

void *operator new[](size_t size) { return operator new(size); }
