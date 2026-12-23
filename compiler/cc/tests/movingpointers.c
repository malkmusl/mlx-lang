/* A pointer that starts as a local's address and is given another one
 * later: what is changed through it is what it points to then. The first
 * local was changed. libpas's pas_page_base_add_free_range and its like. */
int printf(const char*, ...);
typedef unsigned long size_t;
struct summary { size_t free_eligible, free_decommitted, meta_eligible; };
__attribute__((noinline)) void add(struct summary* result, int kind, const unsigned char* counts, int first, int last)
{
    size_t* eligible;
    size_t* decommitted;
    size_t dummy;
    int i;
    eligible = 0;
    decommitted = 0;
    switch (kind) {
    case 0:
        eligible = &result->free_eligible;
        decommitted = &result->free_decommitted;
        break;
    case 1:
        eligible = &result->meta_eligible;
        decommitted = &dummy;
        break;
    }
    for (i = first; i <= last; ++i) {
        switch (counts[i]) {
        case 0: *eligible += 10; break;
        case 1: *decommitted += 10; break;
        }
    }
}
static void bump(int *p, int *q) { *p += 1; p = q; *p += 10; }
struct entry { int v; struct entry *next; };
static int walk(struct entry *n) { int s = 0; for (; n; n = n->next) { n->v += 1; struct entry *m = n; m = m->next; s += n->v; } return s; }
static __attribute__((noinline)) int either(int *sum, int local) { int own = 100; int *at = sum; if (local) at = &own; *at += 5; return own; }
static void straight(void)
{
    { int x = 1, y = 2; int *p = &x; p = &y; *p += 5; printf("%d %d (1 7)\n", x, y); }
    { int x = 1, y = 2; int *p = &x; for (int i = 0; i < 2; ++i) { *p += 5; p = &y; } printf("%d %d (6 7)\n", x, y); }
    { int x[2] = { 1, 2 }; int *p = &x[0]; for (int i = 0; i < 2; ++i) { *p += 5; ++p; } printf("%d %d (6 7)\n", x[0], x[1]); }
    { int x = 1, y = 2; bump(&x, &y); printf("%d %d (2 12)\n", x, y); }
    { int x = 1, y = 2; int *p = &x; int **pp = &p; *pp = &y; *p += 3; printf("%d %d (1 5)\n", x, y); }
    { struct entry b = { 2, 0 }, a = { 1, &b }; int s = walk(&a); printf("%d %d %d (2 3 5)\n", a.v, b.v, s); }
    { struct entry b = { 2, 0 }, a = { 1, &b }; struct entry *p = &a; do { struct entry c = *p; printf("%d ", c.v); p = p->next; } while (p); printf("(1 2)\n"); }
    { unsigned v = 0x01020304; unsigned char *p = (unsigned char *)&v; for (int i = 0; i < 4; ++i) { *p ^= 0x10; ++p; } printf("%x (11121314)\n", v); }
    { int sum = 1; int a = either(&sum, 0), b = either(&sum, 1); printf("%d %d %d (100 105 6)\n", a, b, sum); }
}
int main(void)
{
    straight();
    struct summary s = { 0, 0, 0 };
    unsigned char counts[4] = { 0, 1, 1, 0 };
    add(&s, 0, counts, 0, 3);
    printf("%lu %lu %lu (20 20 0)\n", s.free_eligible, s.free_decommitted, s.meta_eligible);
    return 0;
}
