// Float values kept in registers within a block and past labels reached
// from the block before (the x86_64 cache), field chains as one
// displacement, constant int-to-float casts, and jumps through blocks
// that only branch on.
#include <stdio.h>

struct Inner { float a[4]; double d; };
struct Box { float x, y, w, h; struct Inner in; float border[4]; };

__attribute__((noinline)) float layout(struct Box* boxes, int n, float width) {
    float y = 0;
    for (int i = 0; i < n; i++) {
        struct Box* b = &boxes[i];
        float avail = width - b->border[1] - b->border[3];
        b->w = avail > 0 ? avail : 0;
        b->x = b->border[3];
        b->y = y + b->border[0];
        b->h = b->w * 0.25f + 10;
        b->in.a[2] = b->h - b->x;
        b->in.d = (double)b->in.a[2] * 1.5;
        y = b->y + b->h + b->border[2];
    }
    return y;
}

__attribute__((noinline)) double mix(double a, float b, int k, unsigned long u) {
    double s = a * a + b;
    float t = (float)k * b - 3;
    if (s > t) s = s - t; else s = t - s;
    double v = (double)u + s;
    long r = (long)v;
    float half = (float)r / 2;
    return half + (s < 0 ? -s : s) + (float)(k + 1);
}

__attribute__((noinline)) float sum(const float* v, int n) {
    float s = 0, m = 1;
    for (int i = 0; i < n; i++) {
        float x = v[i];
        if (x > 2) { s += x * m; m = m * 0.5f; }
        else if (x < -2) s -= x;
        if (s > 1000) break;
    }
    return s + m;
}

__attribute__((noinline)) long list(const int* flags, int n) {
    long s = 0;
    for (int i = 0; i < n; i++) { if (flags[i] & 2) s += flags[i]; }
    return s;
}

int main(void) {
    static struct Box boxes[16];
    for (int i = 0; i < 16; i++)
        for (int j = 0; j < 4; j++) boxes[i].border[j] = (float)((i + j) % 5);
    printf("%.3f\n", layout(boxes, 16, 800));
    printf("%.3f %.3f %.3f %.3f\n", boxes[3].w, boxes[3].h, boxes[7].in.a[2], boxes[9].in.d);
    printf("%.4f\n", mix(1.5, 2.25f, 7, 40));
    printf("%.4f\n", mix(-3.0, 0.5f, -4, 1ul << 40));
    float v[10] = { 1, 3, -5, 4, 2.5f, -1, 7, -3, 9, 0.5f };
    printf("%.4f\n", sum(v, 10));
    int flags[8] = { 1, 2, 3, 6, 7, 8, 10, 11 };
    printf("%ld\n", list(flags, 8));
    return 0;
}
