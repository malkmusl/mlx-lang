// A class without a conversion function to the vector is not one.
typedef float f4 __attribute__((vector_size(16)));
struct N { float a, b, c, d; };
float s(f4 v) { return v[0]; }
float f(N n) { return s(n); }
