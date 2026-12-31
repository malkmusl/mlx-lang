// An object converted by its class's conversion function to a pointer, and that pointer
// to the parameter's: only where the second conversion exists (WTF's ASCIILiteral with
// `operator const char *()`, given to JavaScriptCore's throwVMError, is no Exception *).
#include <cstdio>
struct Exception;
struct Global { };
struct Literal {
    const char* text;
    constexpr operator const char*() const { return text; }
};
constexpr Literal operator""_s(const char* text, unsigned long) { return Literal { text }; }
struct String {
    const char* text;
    String(Literal literal) : text(literal.text) { }
private:
    explicit String(const char* text) : text(text) { }
};
struct Cell { };
struct Value {
    long bits;
    Value(Cell*) : bits(1) { }
    Value(const Cell*) : bits(2) { }
};
inline void raise(Global*, Exception*) { std::puts("exception"); }
inline long raise(Global*, Value) { std::puts("value"); return 1; }
inline long raise(Global*, const String& s) { std::printf("string %s\n", s.text); return 2; }
void one(void*) { std::puts("void *"); }
void one(const String&) { std::puts("string"); }
void two(const void*) { std::puts("const void *"); }
void two(int) { std::puts("int"); }
void three(char*) { std::puts("char *"); }
void three(const String&) { std::puts("string"); }
void four(void*) { std::puts("void *"); }
void four(const void*) { std::puts("const void *"); }
void four(...) { std::puts("..."); }
void five(int*) { std::puts("int *"); }
void five(bool) { std::puts("bool"); }

// The conversions that do exist: to a base, to const, to void, through a template's.
struct Base { int b = 3; };
struct Derived : Base { int d = 4; };
template<typename T> struct Pointer {
    T* p;
    operator T*() const { return p; }
};
struct Memory {
    void* p;
    operator void*() const { return p; }
};
void six(Base* b) { std::printf("base %d\n", b->b); }
void six(int*) { std::puts("int *"); }
void seven(const Derived* d) { std::printf("const derived %d\n", d->d); }
void seven(const String&) { std::puts("string"); }
void eight(const void* p) { std::printf("memory %d\n", p != nullptr); }
void eight(Base*) { std::puts("base"); }
// (A scoped enum converts to no number.)
enum class Kind { First = 5, Second };
struct HasKind {
    operator Kind() const { return Kind::Second; }
};
void nine(int) { std::puts("int"); }
void nine(Kind) { std::puts("kind"); }
template<typename T> concept TakesException = requires(T t) { raise(static_cast<Global*>(nullptr), t); };
template<typename T> constexpr bool toException = __is_convertible(T, Exception*);

int main()
{
    Global global;
    std::printf("%ld\n", raise(&global, "abc"_s));
    raise(&global, static_cast<Exception*>(nullptr));
    one("x"_s);
    two("x"_s);
    three("x"_s);
    const int constant = 1;
    int variable = 2;
    void* memory = &variable;
    four(&constant);
    four(&variable);
    five(memory);
    five(&variable);
    Derived derived;
    Pointer<Derived> pointer { &derived };
    six(pointer);
    seven(pointer);
    eight(pointer.p);
    eight(Memory { memory });
    nine(HasKind { });
    std::printf("%d\n", __is_convertible(HasKind, int));
    std::printf("%d %d %d\n", TakesException<Literal>, toException<Literal>, toException<Memory>);
}
