// A structure assigned a structure of another type, named by its typedef
// alone.
struct S { int a; };
typedef struct { int a; } Other;
void set(struct S *s, Other other)
{
    *s = other;
}
