// A structure's initializer is a braced list or one expression of its
// type (C11 6.7.9p13, p16). mlx-cc took `= 1` for the list without its
// braces, and a structure of another type for the value.
struct S { int a; int b; };
struct S one(void)
{
    struct S s = 1;
    return s;
}
