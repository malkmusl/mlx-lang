// Functions reached through their addresses (compiler/selfhost/backend/
// fx/passes/inline.mlx, `direct`): a comparator handed down, a struct of
// functions, a lambda as a pointer, one of two, a function of another
// prototype called through a cast, and one whose address is compared.
extern "C" int printf(const char *, ...);
typedef unsigned long size;

static int less(int a, int b) { return a < b; }
static int more(int a, int b) { return a > b; }
template<typename T> static inline void sort(T *at, size n, int (*before)(T, T)) {
    for (size i = 1; i < n; ++i)
        for (size k = i; k > 0 && before(at[k], at[k - 1]); --k) { T kept = at[k]; at[k] = at[k - 1]; at[k - 1] = kept; }
}

struct Class { unsigned align; bool bump; unsigned (*of)(unsigned); };
static unsigned sixteenth(unsigned bytes) { return (bytes + 15) >> 4; }
static inline unsigned classed(const Class c, unsigned bytes) { return c.of(bytes) * c.align + c.bump; }

struct Operations { int (*add)(int, int); int (*other)(int, int); };
static int add(int a, int b) { return a + b; }
static __attribute__((noinline)) int product(int a, int b) { return a * b; }
static const Operations operations = { add, product };
static inline int use(const Operations *o, int a, int b) { return o->add(a, b) * 1000 + o->other(a, b); }

static int counted;
static void count(int by) { counted += by; }
static void each(int n, void (*f)(int)) { for (int i = 0; i < n; ++i) f(i); }

static int narrow(signed char x) { return x; }
typedef int (*Wide)(int);

static int self(int n, int (*next)(int, void *), void *data) { return n <= 0 ? 7 : next(n - 1, data) + 1; }
static int step(int n, void *data) { return self(n, step, data); }

int main(int argc, char **) {
    int numbers[] = { 5, 3, 9, 1, 7, 3 };
    sort(numbers, 6, argc > 100 ? more : less);
    for (int x : numbers) printf("%d ", x);
    sort(numbers, 6, more);
    for (int x : numbers) printf("%d ", x);
    printf("\n");
    Class c { 16, true, sixteenth };
    printf("%u %u\n", classed(c, 100), classed(c, 17u * argc));
    Operations mine = { product, add };
    printf("%d %d\n", use(&operations, 6, 7), use(&mine, 6, 7));
    each(5, count);
    each(4, [](int i) { counted += i * 100; });
    printf("%d\n", counted);
    // (The low byte of what the register holds, as the callee has it.)
    Wide wide = (Wide)(void *)narrow;
    printf("%d\n", wide(0x17F));
    printf("%d %d\n", step(20, nullptr), (void *)less == (void *)more);
}
