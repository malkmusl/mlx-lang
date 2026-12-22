// An int where the parameter is a structure. An argument is what could
// be assigned to the parameter (C11 6.5.2.2), and a structure is assigned
// a structure of its type only (6.5.16.1). mlx-cc compiled the call, the
// int passed where the callee reads a struct S.
struct S { int a; };
void f(struct S);
int main(void)
{
    f(1);
    return 0;
}
