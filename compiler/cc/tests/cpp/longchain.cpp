// A chain of eighty member calls in a function that may be inlined: each
// call's object is under its callee and its first argument, and the count
// of the body's size (ir.mlx, inlineCost) went down both of them past its
// limit, 2^80 steps (ANGLE's Compiler.cpp did not end).
#include <stdio.h>

struct Out {
    unsigned sum = 0;
    int count = 0;
    Out &operator<<(int value) {
        sum = sum * 31 + (unsigned)value;
        count++;
        return *this;
    }
};

inline void line(Out &out) {
    out << 0 << 1 << 2 << 3 << 4 << 5 << 6 << 7 << 8 << 9
        << 0 << 1 << 2 << 3 << 4 << 5 << 6 << 7 << 8 << 9
        << 0 << 1 << 2 << 3 << 4 << 5 << 6 << 7 << 8 << 9
        << 0 << 1 << 2 << 3 << 4 << 5 << 6 << 7 << 8 << 9
        << 0 << 1 << 2 << 3 << 4 << 5 << 6 << 7 << 8 << 9
        << 0 << 1 << 2 << 3 << 4 << 5 << 6 << 7 << 8 << 9
        << 0 << 1 << 2 << 3 << 4 << 5 << 6 << 7 << 8 << 9
        << 0 << 1 << 2 << 3 << 4 << 5 << 6 << 7 << 8 << 9;
}

int main() {
    Out out;
    line(out);
    line(out);
    printf("%d %u\n", out.count, out.sum);
    return 0;
}
