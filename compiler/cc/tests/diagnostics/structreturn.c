// A scalar returned where the function's result is a structure (C11
// 6.8.6.4: converted as if by assignment).
struct S { int a; };
struct S make(int a)
{
    return a;
}
