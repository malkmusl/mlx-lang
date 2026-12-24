// Two structures with the same members are two types (C11 6.2.7, in one
// file): one is no argument for the other.
struct S { int a; };
struct T { int a; };
int f(struct S s);
int g(struct T *t)
{
    return f(*t);
}
