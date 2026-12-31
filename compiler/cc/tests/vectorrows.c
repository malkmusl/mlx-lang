/* 128-bit values that live in registers, and rows of scalars that become
   them: across calls, more than there are registers, through loops and
   branches, in and out of memory of every width, and the places where a
   row must stay as it is written (stores that overlap what is read). */
#include <emmintrin.h>
#include <stdio.h>
#include <string.h>

typedef float F4 __attribute__((vector_size(16)));
typedef unsigned short H8 __attribute__((vector_size(16)));
typedef struct { float x, y, z, w; } Four;
typedef struct { float l, t, r, b; } Rect;
typedef struct { float m[16]; } Matrix;

__attribute__((noinline)) static void out(const char *name, const void *data, int bytes)
{
    const unsigned char *at = data;
    printf("%s", name);
    for (int k = 0; k < bytes; k++) printf("%s%02x", k % 4 ? "" : " ", at[k]);
    printf("\n");
}

/* Live over a call: all xmm registers are the callee's to use. */
__attribute__((noinline)) static __m128i asked(__m128i v, int n)
{
    __m128i w = _mm_add_epi32(v, _mm_set1_epi32(n));
    out("asked", &v, 16);
    return _mm_xor_si128(w, v);
}

__attribute__((noinline)) static __m128i across(__m128i a, __m128i b)
{
    __m128i c = _mm_mullo_epi16(a, b);
    __m128i d = asked(a, 7);
    __m128i e = asked(c, 9);
    return _mm_sub_epi8(_mm_add_epi32(d, e), _mm_or_si128(b, c));
}

/* Twenty values at once. */
__attribute__((noinline)) static __m128i many(const __m128i *from)
{
    __m128i v[20];
    for (int k = 0; k < 20; k++) v[k] = _mm_loadu_si128(from + k);
    __m128i sum = _mm_setzero_si128();
    for (int k = 0; k < 20; k++) sum = _mm_add_epi32(_mm_slli_epi32(sum, 1), _mm_xor_si128(v[k], v[(k * 7 + 3) % 20]));
    for (int k = 19; k >= 0; k--) sum = _mm_sub_epi16(sum, _mm_and_si128(v[k], v[(k * 3 + 1) % 20]));
    return sum;
}

/* A value a loop carries, and one of two a branch chooses. */
__attribute__((noinline)) static __m128i carried(const unsigned *from, int n, int which)
{
    __m128i a = _mm_set1_epi32(3), b = _mm_set_epi32(4, 3, 2, 1);
    for (int k = 0; k < n; k++) {
        __m128i next = _mm_add_epi32(_mm_unpacklo_epi8(_mm_cvtsi32_si128((int)from[k]), _mm_setzero_si128()), a);
        if (from[k] & 1) { a = b; b = next; } else { a = _mm_shuffle_epi32(next, 0x1b); }
    }
    return which ? a : b;
}

/* Four of a kind, from memory to memory. */
__attribute__((noinline)) static void add4(Four *to, const Four *a, const Four *b)
{
    Four r = { a->x + b->x, a->y + b->y, a->z + b->z, a->w + b->w };
    *to = r;
}

/* The same, but each written before the next is read: `to` may be the
   element before `a`. */
__attribute__((noinline)) static void step4(float *to, const float *a)
{
    to[0] = a[0] * 2.0f;
    to[1] = a[1] * 2.0f;
    to[2] = a[2] * 2.0f;
    to[3] = a[3] * 2.0f;
}

__attribute__((noinline)) static void concat(Matrix *to, const Matrix *a, const Matrix *b)
{
    Matrix r;
    for (int c = 0; c < 4; c++)
        for (int k = 0; k < 4; k++)
            r.m[c * 4 + k] = a->m[k] * b->m[c * 4] + a->m[4 + k] * b->m[c * 4 + 1] + a->m[8 + k] * b->m[c * 4 + 2] + a->m[12 + k] * b->m[c * 4 + 3];
    *to = r;
}

__attribute__((noinline)) static int join(Rect *r, const Rect *o)
{
    if (!(o->l < o->r && o->t < o->b)) return 0;
    if (!(r->l < r->r && r->t < r->b)) { *r = *o; return 1; }
    r->l = o->l < r->l ? o->l : r->l;
    r->t = o->t < r->t ? o->t : r->t;
    r->r = r->r < o->r ? o->r : r->r;
    r->b = r->b < o->b ? o->b : r->b;
    return 2;
}

/* Smaller and greater, each way round and with the equal case: which of
   two zeros, and what of a NaN, is the order of the operands. */
__attribute__((noinline)) static void ends(float *to, const float *a, const float *b)
{
    to[0] = a[0] < b[0] ? a[0] : b[0];
    to[1] = a[1] > b[1] ? a[1] : b[1];
    to[2] = a[2] <= b[2] ? a[2] : b[2];
    to[3] = a[3] >= b[3] ? a[3] : b[3];
    to[4] = b[0] < a[0] ? a[0] : b[0];
    to[5] = !(a[1] < b[1]) ? a[1] : b[1];
    to[6] = !(a[2] > b[2]) ? b[2] : a[2];
    to[7] = a[3] == b[3] ? a[3] : b[3];
}

/* The bytes of four pixels, scaled and put back. */
__attribute__((noinline)) static void blend(unsigned *to, const unsigned *from, int n, unsigned scale)
{
    while (n >= 4) {
        unsigned short lanes[16];
        unsigned char bytes[16];
        memcpy(bytes, from, 16);
        for (int k = 0; k < 16; k++) lanes[k] = bytes[k];
        for (int k = 0; k < 16; k++) lanes[k] = (unsigned short)((lanes[k] * scale + 128) >> 8);
        for (int k = 0; k < 16; k++) bytes[k] = (unsigned char)lanes[k];
        memcpy(to, bytes, 16);
        to += 4; from += 4; n -= 4;
    }
}

/* Written in parts and read whole, read in parts and written whole. */
__attribute__((noinline)) static __m128i parts(unsigned char *b, unsigned v)
{
    memcpy(b, &v, 4);
    b[4] = 1; b[5] = 2;
    unsigned short h = 0x1234;
    memcpy(b + 6, &h, 2);
    unsigned long long w = 0x1122334455667788ull;
    memcpy(b + 8, &w, 8);
    __m128i all = _mm_loadu_si128((const __m128i *)b);
    __m128i low = _mm_loadl_epi64((const __m128i *)b);
    return _mm_add_epi16(all, _mm_unpacklo_epi8(low, _mm_srli_si128(all, 8)));
}

__attribute__((noinline)) static void shifted(int *to, const int *a, int by)
{
    to[0] = a[0] >> by; to[1] = a[1] >> by; to[2] = a[2] >> by; to[3] = a[3] >> by;
    to[4] = a[4] << by; to[5] = a[5] << by; to[6] = a[6] << by; to[7] = a[7] << by;
}

/* A row whose values are read again afterwards. */
__attribute__((noinline)) static float shared(float *to, const float *a)
{
    float x = a[0] + 1.0f, y = a[1] + 2.0f, z = a[2] + 3.0f, w = a[3] + 4.0f;
    to[0] = x; to[1] = y; to[2] = z; to[3] = w;
    return x * w - y / z;
}

__attribute__((noinline)) static F4 generic(F4 a, F4 b, H8 *h)
{
    H8 c = { 1, 2, 3, 4, 5, 6, 7, 8 };
    *h = (*h + c) * c >> 1;
    a[1] = b[2];
    return a * b - (F4){ 1, 2, 3, 4 };
}

/* Copies of a known size that overlap by one element, one after another. */
__attribute__((noinline)) static void copies(unsigned char *b)
{
    unsigned char t[24];
    memcpy(t, b, 24);
    memcpy(b + 1, t, 24);
    memset(b + 30, 0, 17);
    memcpy(b + 60, b + 1, 13);
    memmove(b + 3, b, 40);
}

static void seen(float value)
{
    unsigned bits;
    memcpy(&bits, &value, 4);
    if (value != value) printf(" nan"); else printf(" %08x", bits);
}

int main(void)
{
    __m128i v[20];
    unsigned words[80];
    for (int k = 0; k < 80; k++) words[k] = (unsigned)k * 2654435761u ^ (unsigned)k << 7;
    memcpy(v, words, sizeof v);
    __m128i r = across(v[0], v[1]);
    out("across", &r, 16);
    r = many(v);
    out("many", &r, 16);
    for (int k = 0; k < 6; k++) { r = carried(words + k, k * 3, k & 1); out("carried", &r, 16); }

    Four a = { 1.5f, -2.25f, 1e10f, 0.0f }, b = { 3.0f, 7.5f, -1e10f, -0.0f }, s;
    add4(&s, &a, &b); out("add4", &s, 16);
    add4(&a, &a, &b); out("add4 onto itself", &a, 16);
    float line[8] = { 1, 2, 3, 4, 5, 6, 7, 8 };
    step4(line + 1, line); out("step4 one on", line, 32);
    step4(line, line + 1); out("step4 one back", line, 32);
    step4(line + 4, line); out("step4 apart", line, 32);

    Matrix m, n;
    for (int k = 0; k < 16; k++) { m.m[k] = (float)(k * 3 % 7) - 2.5f; n.m[k] = (float)(k * 5 % 11) * 0.25f; }
    concat(&m, &m, &n); out("concat", &m, 64);
    concat(&n, &m, &n); out("concat", &n, 64);

    Rect q = { 1, 2, 3, 4 }, o = { 0, 3, 5, 3.5f }, none = { 5, 5, 5, 6 };
    printf("join %d\n", join(&q, &o)); out("join", &q, 16);
    printf("join %d\n", join(&q, &none)); out("join", &q, 16);
    printf("join %d\n", join(&none, &q)); out("join", &none, 16);
    printf("join %d\n", join(&q, &q));

    float nan = __builtin_nanf(""), left[4] = { 0.0f, -0.0f, nan, 1 }, right[4] = { -0.0f, 0.0f, 2, nan }, end[8];
    ends(end, left, right);
    for (int k = 0; k < 8; k++) seen(end[k]);
    ends(end, right, left);
    for (int k = 0; k < 8; k++) seen(end[k]);
    printf("\n");

    unsigned pixels[12];
    blend(pixels, words + 10, 12, 77); out("blend", pixels, 48);
    blend(pixels + 1, pixels, 8, 256); out("blend one on", pixels, 48);

    unsigned char bytes[96];
    r = parts(bytes, 0xCAFEBABE); out("parts", &r, 16);
    int to[8];
    shifted(to, (const int *)words + 3, 5); out("shifted", to, 32);
    shifted(to, to, 31); out("shifted onto itself", to, 32);
    printf("shared %g\n", (double)shared(line, line + 2)); out("shared", line, 32);
    H8 h = { 9, 8, 7, 6, 65535, 4, 3, 40000 };
    F4 g = generic((F4){ 1, 2, 3, 4 }, (F4){ 5, 6, 7, 8 }, &h);
    out("generic", &g, 16); out("generic", &h, 16);
    for (int k = 0; k < 96; k++) bytes[k] = (unsigned char)(k * 7 + 1);
    copies(bytes); out("copies", bytes, 96);
    return 0;
}
