// An inlined function's pointer parameter given a local's address and
// stepped in the body (`src++`, `*(src++)`: the front end's `tmp = &src;
// *tmp = *tmp + 1`) keeps storage of its own: it is no alias of the
// local it was given (Lua's copywithendian inlined into str_pack, the
// address of `f` its `src`, stopped mlx-cc with "the address of a local
// held as a value"). The bytes come out the same without inlining
// (-fno-inline).
#include <stdio.h>
#include <string.h>

static const union { int dummy; char little; } native = { 1 };

static void copywithendian(char *dest, const char *src, int size, int islittle) {
    if (islittle == native.little)
        memcpy(dest, src, size);
    else {
        dest += size - 1;
        while (size-- != 0)
            *(dest--) = *(src++);
    }
}

// The parameter stepped before it is read.
static int sumbytes(const unsigned char *p, int n) {
    int total = 0;
    p++;
    while (--n > 0)
        total += *p++;
    return total;
}

static void show(const char *what, const char *bytes, int size) {
    printf("%s", what);
    for (int i = 0; i < size; i++)
        printf(" %02x", (unsigned char)bytes[i]);
    printf("\n");
}

static void pack(float g, double d, int islittle) {
    char out[8];
    float f = g;
    copywithendian(out, (char *)&f, sizeof(f), islittle);
    show(islittle ? "float little" : "float big", out, sizeof(f));
    double e = d;
    copywithendian(out, (const char *)&e, sizeof(e), islittle);
    show(islittle ? "double little" : "double big", out, sizeof(e));
}

int main(void) {
    pack(1.5f, -2.25, 1);
    pack(1.5f, -2.25, 0);
    unsigned char word[4] = { 9, 1, 2, 3 };
    unsigned int value = 0x04030201u;
    printf("%d %d\n", sumbytes(word, 4), sumbytes((const unsigned char *)&value, 4));
    return 0;
}
