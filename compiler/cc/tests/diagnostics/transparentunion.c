// GCC's transparent union as a parameter takes an argument of one of
// its members' types (compiler/cc/tests/structvalues.c), not a
// structure that is none of them.
struct S { int *p; };
typedef union { int *ip; char *cp; } Pointer __attribute__((transparent_union));
int take(Pointer p);
int give(struct S s)
{
    return take(s);
}
