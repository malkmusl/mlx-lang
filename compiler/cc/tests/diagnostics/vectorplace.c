// vector_size where it is not read is an error, not a scalar.
float *__attribute__((vector_size(16))) p;
