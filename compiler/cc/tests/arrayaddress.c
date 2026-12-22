// The address of an array is a pointer to the array (C11 6.5.3.2p3), not
// to its first element: arithmetic on it goes by whole arrays, and what
// it points at has the array's size.
#include <stdio.h>
#include <string.h>
struct shape { int before; short sides[5]; char names[2][8]; };
static int table[4] = { 1, 2, 3, 4 };
static int *const past = (int *)(&table + 1);
static int (*const second)[4] = &table + 1;
static const char *const end = (const char *)(&"abc" + 1);
static const unsigned long between = sizeof(*&table) + sizeof(&table)[0];
static int sum(int (*rows)[3], int count) {
    int total = 0;
    for (int i = 0; i < count; i++) for (int j = 0; j < 3; j++) total += rows[i][j];
    return total;
}
static void fill(void *at, int value, size_t size) { memset(at, value, size); }
#define COUNT(a) (int)(*(&(a) + 1) - (a))
int main(void) {
    int list[3] = { 1, 2, 3 }, grid[2][3] = { { 1, 2, 3 }, { 4, 5, 6 } };
    struct shape shape = { 1, { 1, 2, 3, 4, 5 }, { "one", "two" } }, *s = &shape;
    char text[] = "hello";
    printf("%d %d %d\n", (int)((char *)(&list + 1) - (char *)list), (int)sizeof(*&list), (int)sizeof(&list));
    printf("%d %d %d\n", (int)((char *)(&s->sides + 1) - (char *)s->sides), (int)sizeof(*&s->names), (int)((char *)&s->names[1] - (char *)&s->names[0]));
    printf("%d %d %d %d\n", COUNT(list), COUNT(grid), COUNT(s->sides), COUNT(text));
    printf("%d %d %d\n", sum(&grid[0], 2), sum(&list, 1), sum(&grid[0] + 1, 1));
    printf("%d %d %d\n", (*&list)[1], (&list)[0][2], (*(&grid[0] + 1))[2]);
    printf("%d %d %d %lu\n", (int)(past - table), (int)((int *)second - table), end[-2], between);
    printf("%d %d\n", _Generic(&list, int (*)[3]: 1, int *: 2, default: 3), _Generic(&*&list[0], int *: 1, default: 2));
    int (*row)[3] = &grid[0];
    row += 1;
    printf("%d %d %d\n", (*row)[0], (int)(row - &grid[0]), row == &grid[1]);
    fill(&list, 0, sizeof list), fill(&s->names, 'x', sizeof s->names);
    printf("%d %d %d %c%c\n", list[0], list[1], list[2], s->names[0][0], s->names[1][7]);
    __typeof__(&list) same = &list;
    (*same)[1] = 7;
    printf("%d %d\n", list[1], *(&list)[0] == 0);
    return 0;
}
