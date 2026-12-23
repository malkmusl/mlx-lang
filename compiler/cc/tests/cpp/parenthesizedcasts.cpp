// `(T((x)).f())`: parentheses around a functional cast whose own argument
// is parenthesized are an expression; they were read as a type's name.
#include <cstdio>
struct Cx {
    int v;
    Cx(int v) : v(v) { }
    Cx(const Cx& o) : v(o.v + 1) { }
    int g() const { return v; }
};
int two(int x) { return x * 2; }
template <class T> struct Is {
    static const int v = 0;
};
template <class R, class A> struct Is<R(A)> {
    static const int v = 1;
};
int main() {
    Cx c(4);
    Cx* u = &c;
    printf("%d %d %d %d %d\n", (int)(Cx((*u)).g()), (Cx(*u).g()), (Cx((*u)).g()), (Cx((c)).g()),
        (int)(Cx((5)).g()));
    printf("%d %d %d %d %d %d\n", (Cx((two)(3))).v, (int)sizeof(int((*)[3])), Is<int(int)>::v,
        Is<int((int))>::v, (int((3)) + 1), (int)(double(((1.5))) * 2));
}
