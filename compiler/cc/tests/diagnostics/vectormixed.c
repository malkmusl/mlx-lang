// Vectors of different element types do not mix without a cast.
typedef int i4 __attribute__((vector_size(16)));
typedef float f4 __attribute__((vector_size(16)));
i4 f(i4 a, f4 b) { return a + b; }
