// A vector is no condition (C has no lane-wise ?:).
typedef int i4 __attribute__((vector_size(16)));
i4 f(i4 a, i4 b, i4 c) { return a ? b : c; }
