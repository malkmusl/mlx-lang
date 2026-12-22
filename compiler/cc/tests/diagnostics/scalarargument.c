// A structure where the parameter is a scalar, the second argument of a
// call through a pointer: it converts to no scalar (mlx-cc made a
// conversion of the struct's bytes).
struct S { long a; };
long call(long (*function)(int, long), struct S s)
{
    return function(1, s);
}
