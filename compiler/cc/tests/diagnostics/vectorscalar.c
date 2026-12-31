// A vector does not become a scalar.
typedef int i4 __attribute__((vector_size(16)));
int f(i4 a) { int r = a; return r; }
