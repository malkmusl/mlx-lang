// [[gnu::vector_size(N)]] would be passed over: an error.
typedef float f4 [[gnu::vector_size(16)]];
f4 g;
