// The library functions of a C program, one time each and per size: the same
// binary runs on glibc (as it is) and on mlxlibc (libmlxc.so.1 bench).
//   bench [PART...]     PART: mem str heap math sort sync misc
// (compiler/libc/README.md, Speed)
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <pthread.h>
#include <time.h>
#include <sys/time.h>
#include <unistd.h>
#include <ctype.h>
#include <errno.h>
#include <wchar.h>
#include <x86intrin.h>
typedef unsigned long u64;
static double perNs;
static void calibrate(void) {
    struct timespec a, b; clock_gettime(CLOCK_MONOTONIC, &a); u64 s = __rdtsc();
    do clock_gettime(CLOCK_MONOTONIC, &b); while ((b.tv_sec - a.tv_sec) * 1e9 + (b.tv_nsec - a.tv_nsec) < 5e7);
    perNs = (__rdtsc() - s) / ((b.tv_sec - a.tv_sec) * 1e9 + (b.tv_nsec - a.tv_nsec));
}
volatile u64 sink;
volatile double fsink;
// The best of some rounds, each of about a millisecond, in ns a call.
#define TIME(NAME, SIZE, CODE) do { \
    u64 rounds = 16; double best = 1e18; \
    for (;;) { u64 s = __rdtsc(); for (u64 i = 0; i < rounds; i++) { CODE; } double t = (__rdtsc() - s) / perNs; if (t > 4e5) break; rounds *= t < 5e4 ? 8 : 2; } \
    for (int r = 0; r < 9; r++) { u64 s = __rdtsc(); for (u64 i = 0; i < rounds; i++) { CODE; } double t = (__rdtsc() - s) / perNs / rounds; if (t < best) best = t; } \
    printf("%s\t%lu\t%.3f\n", NAME, (u64)(SIZE), best); } while (0)
static const size_t sizes[] = { 1, 3, 7, 8, 15, 16, 24, 32, 48, 64, 96, 128, 200, 256, 400, 512, 1024, 2048, 4096, 8192, 32768, 131072, 1048576 };
#define COUNT(A) (sizeof(A) / sizeof(A[0]))
static char *a, *b, *big;
static int part(int n, char **v, const char *name) { if (n < 2) return 1; for (int i = 1; i < n; i++) if (!strcmp(v[i], name)) return 1; return 0; }
// Lengths as programs have them: most under 64, some hundreds.
static unsigned short mix[1024];
static void makeMix(void) { unsigned s = 1; for (int i = 0; i < 1024; i++) { s = s * 1103515245 + 12345; unsigned r = (s >> 16) & 1023; mix[i] = r < 700 ? r % 40 : r < 950 ? r % 160 : r; } }

static void mem(void) {
    for (int k = 0; k < COUNT(sizes); k++) { size_t n = sizes[k]; TIME("memcpy", n, memcpy(a + (i & 15), b + (i * 5 & 31), n)); }
    TIME("memcpy.mix", 0, memcpy(a + (i & 15), b + (i * 5 & 31), mix[i & 1023]));
    for (int k = 0; k < COUNT(sizes); k++) { size_t n = sizes[k]; TIME("memmove.back", n, memmove(a + 8 + (i & 15), a + (i & 15), n)); }
    for (int k = 0; k < COUNT(sizes); k++) { size_t n = sizes[k]; TIME("memmove.fwd", n, memmove(a + (i & 15), a + 8 + (i & 15), n)); }
    for (int k = 0; k < COUNT(sizes); k++) { size_t n = sizes[k]; TIME("memset", n, memset(a + (i & 15), 7, n)); }
    TIME("memset.mix", 0, memset(a + (i & 15), 7, mix[i & 1023]));
    memset(a, 'x', 2 << 20); memset(b, 'x', 2 << 20);
    for (int k = 0; k < COUNT(sizes); k++) { size_t n = sizes[k]; TIME("memcmp", n, sink += memcmp(a + (i & 15), b + (i * 5 & 31), n)); }
    TIME("memcmp.mix", 0, sink += memcmp(a + (i & 15), b + (i * 5 & 31), mix[i & 1023]));
    for (int k = 0; k < COUNT(sizes); k++) { size_t n = sizes[k]; TIME("memchr", n, sink += (u64)memchr(a + (i & 15), 'y', n)); }
    for (int k = 0; k < COUNT(sizes); k++) { size_t n = sizes[k]; TIME("memrchr", n, sink += (u64)memrchr(a + (i & 15), 'y', n)); }
    for (int k = 0; k < COUNT(sizes); k++) { size_t n = sizes[k]; if (n >= 16) TIME("memmem", n, sink += (u64)memmem(a + (i & 15), n, "xxxxxy", 6)); }
    for (int k = 0; k < COUNT(sizes); k++) { size_t n = sizes[k]; if (n >= 4) TIME("wmemchr", n, sink += (u64)wmemchr((wchar_t *)a + (i & 3), L'y', n / 4)); }
}
static void str(void) {
    for (int k = 0; k < COUNT(sizes); k++) {
        size_t n = sizes[k]; if (n > 131072) break;
        memset(a, 'x', n + 64); memset(b, 'x', n + 64); a[n] = 0; b[n] = 0;
        // (one alignment a size: a text ends where it ends)
        char *volatile p = a, *volatile q = b;
        TIME("strlen", n, sink += strlen(p));
        TIME("strnlen", n, sink += strnlen(p, n + 100));
        TIME("strcmp", n, sink += strcmp(p, q));
        TIME("strncmp", n, sink += strncmp(p, q, n + 1));
        TIME("strcasecmp", n, sink += strcasecmp(p, q));
        TIME("strchr", n, sink += (u64)strchr(p, 'y'));
        TIME("strrchr", n, sink += (u64)strrchr(p, 'y'));
        TIME("strcpy", n, sink += (u64)strcpy(big, p));
        TIME("strncpy", n, sink += (u64)strncpy(big, p, n));
        TIME("strstr", n, sink += (u64)strstr(p, "xxxy"));
        TIME("strcspn", n, sink += strcspn(p, "yz,;"));
        TIME("strspn", n, sink += strspn(p, "wxyz"));
    }
}
static void *worker(void *x) {
    void *held[64] = { 0 }; unsigned s = (unsigned)(u64)x + 1;
    for (int i = 0; i < 400000; i++) { s = s * 1103515245 + 12345; int k = (s >> 16) & 63; free(held[k]); held[k] = malloc(mix[s >> 20 & 1023] + 1); }
    for (int i = 0; i < 64; i++) free(held[i]);
    return 0;
}
static void heap(void) {
    static const size_t s[] = { 8, 16, 24, 32, 40, 64, 100, 128, 200, 256, 500, 1000, 1024, 2000, 4000, 8000, 16000, 30000, 40000, 65536, 100000, 200000, 1000000 };
    for (int k = 0; k < COUNT(s); k++) { size_t n = s[k]; TIME("malloc+free", n, { char *volatile p = malloc(n); free(p); }); }
    for (int k = 0; k < COUNT(s); k++) { size_t n = s[k]; TIME("malloc+touch+free", n, { char *p = malloc(n); for (size_t j = 0; j < n; j += 4096) ((volatile char *)p)[j] = 1; free(p); }); }
    for (int k = 0; k < COUNT(s); k++) { size_t n = s[k]; TIME("calloc+free", n, { char *volatile p = calloc(1, n); free(p); }); }
    { static void *held[1024]; unsigned x = 1;
      TIME("heap.random1024", 0, { x = x * 1103515245 + 12345; int q = (x >> 16) & 1023; free(held[q]); held[q] = malloc(mix[(x >> 8) & 1023] + 1); }); }
    { static void *held[20000];
      TIME("heap.fifo20000x40", 0, { for (int j = 0; j < 20000; j++) held[j] = malloc(40); for (int j = 0; j < 20000; j++) free(held[j]); }); }
    TIME("realloc.grow", 0, { char *p = 0; for (int j = 16; j < 20000; j += j / 2) p = realloc(p, j); free(p); });
    for (int t = 1; t <= 4; t *= 2) { pthread_t id[4]; char name[32]; double best = 1e18;
        for (int r = 0; r < 5; r++) { u64 q = __rdtsc(); for (int i = 0; i < t; i++) pthread_create(&id[i], 0, worker, (void *)(u64)i); for (int i = 0; i < t; i++) pthread_join(id[i], 0); double e = (__rdtsc() - q) / perNs / 400000; if (e < best) best = e; }
        printf("heap.threads\t%d\t%.3f\n", t, best); }
}
#define M1(F, LOW, HIGH) do { static double in[256]; for (int i = 0; i < 256; i++) in[i] = (LOW) + ((HIGH) - (LOW)) * i / 256.0; TIME(#F, 0, fsink += F(in[i & 255])); } while (0)
#define M1F(F, LOW, HIGH) do { static float in[256]; for (int i = 0; i < 256; i++) in[i] = (LOW) + ((HIGH) - (LOW)) * i / 256.0; TIME(#F, 0, fsink += F(in[i & 255])); } while (0)
#define M2(F, LOW, HIGH, L2, H2) do { static double in[256], jn[256]; for (int i = 0; i < 256; i++) { in[i] = (LOW) + ((HIGH) - (LOW)) * i / 256.0; jn[i] = (L2) + ((H2) - (L2)) * (i * 37 & 255) / 256.0; } TIME(#F, 0, fsink += F(in[i & 255], jn[i & 255])); } while (0)
#define M2F(F, LOW, HIGH, L2, H2) do { static float in[256], jn[256]; for (int i = 0; i < 256; i++) { in[i] = (LOW) + ((HIGH) - (LOW)) * i / 256.0; jn[i] = (L2) + ((H2) - (L2)) * (i * 37 & 255) / 256.0; } TIME(#F, 0, fsink += F(in[i & 255], jn[i & 255])); } while (0)
static void math(void) {
    M1(sin, -10, 10); M1(cos, -10, 10); M1(tan, -10, 10); M1(asin, -1, 1); M1(acos, -1, 1); M1(atan, -10, 10);
    M1(sinh, -10, 10); M1(cosh, -10, 10); M1(tanh, -4, 4); M1(asinh, -10, 10); M1(acosh, 1, 10); M1(atanh, -1, 1);
    M1(exp, -20, 20); M1(exp2, -20, 20); M1(expm1, -2, 2); M1(log, 0.1, 100); M1(log2, 0.1, 100); M1(log10, 0.1, 100); M1(log1p, 0, 2);
    M1(cbrt, -10, 10); M1(sqrt, 0, 100); M1(floor, -10, 10); M1(ceil, -10, 10); M1(trunc, -10, 10); M1(round, -10, 10); M1(rint, -10, 10); M1(nearbyint, -10, 10); M1(lround, -10, 10); M1(lrint, -10, 10);
    M1(erf, -2, 2); M1(tgamma, 1, 10); M1(lgamma, 1, 10); M1(fabs, -10, 10);
    M2(pow, 0.1, 10, -5, 5); M2(atan2, -10, 10, -10, 10); M2(fmod, 0, 100, 0.5, 7); M2(hypot, -10, 10, -10, 10); M2(fmin, -10, 10, -10, 10); M2(fmax, -10, 10, -10, 10); M2(copysign, -10, 10, -10, 10); M2(remainder, 0, 100, 0.5, 7);
    { static double in[256]; for (int i = 0; i < 256; i++) in[i] = 0.1 + i / 25.6; TIME("pow(x,2)", 0, fsink += pow(in[i & 255], 2.0)); TIME("pow(x,0.5)", 0, fsink += pow(in[i & 255], 0.5)); TIME("fmod(big)", 0, fsink += fmod(in[i & 255] * 1e9, 1.7)); int e; TIME("frexp", 0, fsink += frexp(in[i & 255], &e)); TIME("ldexp", 0, fsink += ldexp(in[i & 255], 3)); double w; TIME("modf", 0, fsink += modf(in[i & 255], &w)); }
    M1F(sinf, -10, 10); M1F(cosf, -10, 10); M1F(tanf, -10, 10); M1F(expf, -20, 20); M1F(logf, 0.1, 100); M1F(log2f, 0.1, 100); M1F(floorf, -10, 10); M1F(ceilf, -10, 10); M1F(roundf, -10, 10); M1F(truncf, -10, 10); M1F(sqrtf, 0, 100); M1F(atanf, -10, 10); M1F(acosf, -1, 1); M1F(cbrtf, -10, 10); M1F(lroundf, -10, 10);
    M2F(powf, 0.1, 10, -5, 5); M2F(atan2f, -10, 10, -10, 10); M2F(fmodf, 0, 100, 0.5, 7); M2F(hypotf, -10, 10, -10, 10); M2F(fminf, -10, 10, -10, 10);
}
static int cmpInt(const void *x, const void *y) { int p = *(const int *)x, q = *(const int *)y; return (p > q) - (p < q); }
struct rec { double key; char name[24]; };
static int cmpRec(const void *x, const void *y) { double p = ((const struct rec *)x)->key, q = ((const struct rec *)y)->key; return (p > q) - (p < q); }
static void sort(void) {
    static const int s[] = { 10, 100, 1000, 100000 };
    for (int k = 0; k < 4; k++) { int n = s[k]; int *from = malloc(n * 4), *to = malloc(n * 4); unsigned x = 5; for (int i = 0; i < n; i++) { x = x * 1103515245 + 12345; from[i] = x >> 4; }
        TIME("qsort.int", n, { memcpy(to, from, n * 4); qsort(to, n, 4, cmpInt); });
        qsort(from, n, 4, cmpInt); TIME("qsort.int.sorted", n, { memcpy(to, from, n * 4); qsort(to, n, 4, cmpInt); });
        TIME("bsearch", n, sink += (u64)bsearch(&from[i * 7 % n], from, n, 4, cmpInt)); free(from); free(to);
        struct rec *f = malloc(n * sizeof *f), *t = malloc(n * sizeof *t); for (int i = 0; i < n; i++) { x = x * 1103515245 + 12345; f[i].key = x >> 4; }
        TIME("qsort.rec32", n, { memcpy(t, f, n * sizeof *f); qsort(t, n, sizeof *t, cmpRec); }); free(f); free(t); }
}
static pthread_mutex_t m = PTHREAD_MUTEX_INITIALIZER, m2 = PTHREAD_MUTEX_INITIALIZER; static pthread_cond_t c = PTHREAD_COND_INITIALIZER; static pthread_rwlock_t rw = PTHREAD_RWLOCK_INITIALIZER; static pthread_key_t key; static pthread_once_t once = PTHREAD_ONCE_INIT; static void nothing(void) {}
static volatile int turn; static u64 shared;
static void *pong(void *x) { for (int i = 0; i < 20000; i++) { pthread_mutex_lock(&m); while (turn != 1) pthread_cond_wait(&c, &m); turn = 0; pthread_cond_signal(&c); pthread_mutex_unlock(&m); } return 0; }
static void *adder(void *x) { for (int i = 0; i < 200000; i++) { pthread_mutex_lock(&m2); shared++; pthread_mutex_unlock(&m2); } return 0; }
static void *empty(void *x) { return 0; }
static void sync_(void) {
    TIME("mutex.lock+unlock", 0, { pthread_mutex_lock(&m); pthread_mutex_unlock(&m); });
    TIME("mutex.trylock+unlock", 0, { pthread_mutex_trylock(&m); pthread_mutex_unlock(&m); });
    TIME("cond.signal(nobody)", 0, pthread_cond_signal(&c)); TIME("cond.broadcast(nobody)", 0, pthread_cond_broadcast(&c));
    TIME("rwlock.rd+un", 0, { pthread_rwlock_rdlock(&rw); pthread_rwlock_unlock(&rw); }); TIME("rwlock.wr+un", 0, { pthread_rwlock_wrlock(&rw); pthread_rwlock_unlock(&rw); });
    pthread_key_create(&key, 0); TIME("setspecific", 0, pthread_setspecific(key, (void *)i)); TIME("getspecific", 0, sink += (u64)pthread_getspecific(key));
    TIME("pthread_self", 0, sink += (u64)pthread_self()); TIME("pthread_once", 0, pthread_once(&once, nothing)); TIME("errno", 0, errno = i);
    { pthread_t t; double best = 1e18; for (int r = 0; r < 3; r++) { turn = 0; u64 q = __rdtsc(); pthread_create(&t, 0, pong, 0); for (int i = 0; i < 20000; i++) { pthread_mutex_lock(&m); while (turn != 0) pthread_cond_wait(&c, &m); turn = 1; pthread_cond_signal(&c); pthread_mutex_unlock(&m); } pthread_join(t, 0); double e = (__rdtsc() - q) / perNs / 20000; if (e < best) best = e; } printf("cond.pingpong\t0\t%.3f\n", best); }
    for (int n = 2; n <= 4; n += 2) { double best = 1e18; for (int r = 0; r < 5; r++) { pthread_t t[4]; u64 q = __rdtsc(); for (int i = 0; i < n; i++) pthread_create(&t[i], 0, adder, 0); for (int i = 0; i < n; i++) pthread_join(t[i], 0); double e = (__rdtsc() - q) / perNs / 200000; if (e < best) best = e; } printf("mutex.contended\t%d\t%.3f\n", n, best); }
    TIME("thread.create+join", 0, { pthread_t t; pthread_create(&t, 0, empty, 0); pthread_join(t, 0); });
}
static void misc(void) {
    struct timespec ts; struct timeval tv; char out[256];
    TIME("clock_gettime.mono", 0, { clock_gettime(CLOCK_MONOTONIC, &ts); sink += ts.tv_nsec; }); TIME("clock_gettime.real", 0, clock_gettime(CLOCK_REALTIME, &ts)); TIME("clock_gettime.coarse", 0, clock_gettime(CLOCK_MONOTONIC_COARSE, &ts));
    TIME("clock_gettime.thread", 0, clock_gettime(CLOCK_THREAD_CPUTIME_ID, &ts));
    TIME("gettimeofday", 0, gettimeofday(&tv, 0)); TIME("time", 0, sink += time(0)); TIME("getpid", 0, sink += getpid());
    setenv("BENCH_VALUE", "1", 1); TIME("getenv.found", 0, sink += (u64)getenv("BENCH_VALUE")); TIME("getenv.none", 0, sink += (u64)getenv("BENCH_NOTHING"));
    TIME("snprintf.%d", 0, snprintf(out, sizeof out, "%d", (int)i)); TIME("snprintf.%s", 0, snprintf(out, sizeof out, "%s=%s;", "name", "some value")); TIME("snprintf.%g", 0, snprintf(out, sizeof out, "%g", i * 0.37)); TIME("snprintf.%.17g", 0, snprintf(out, sizeof out, "%.17g", i * 0.37)); TIME("snprintf.%.2f", 0, snprintf(out, sizeof out, "%.2f", i * 0.37)); TIME("snprintf.%08x", 0, snprintf(out, sizeof out, "%08x", (unsigned)i));
    TIME("strtol", 0, sink += strtol("1234567", 0, 10)); TIME("strtod", 0, fsink += strtod("3.14159", 0)); TIME("strtod.long", 0, fsink += strtod("0.12345678901234567e-30", 0)); TIME("atoi", 0, sink += atoi("4711"));
    TIME("isalpha", 0, sink += isalpha(i & 127)); TIME("toupper", 0, sink += toupper(i & 127)); TIME("rand", 0, sink += rand());
    struct tm tm; time_t now = 1700000000; TIME("gmtime_r", 0, { now += 1; gmtime_r(&now, &tm); }); TIME("localtime_r", 0, { now += 1; localtime_r(&now, &tm); }); TIME("timegm", 0, sink += timegm(&tm)); TIME("mktime", 0, sink += mktime(&tm));
    FILE *f = fopen("/dev/null", "w"); TIME("fwrite.10", 0, fwrite("0123456789", 1, 10, f)); TIME("fputc", 0, fputc('x', f)); TIME("fprintf", 0, fprintf(f, "%d %s\n", (int)i, "x")); fclose(f);
}
int main(int n, char **v) {
    calibrate(); makeMix(); a = aligned_alloc(4096, 4 << 20); b = aligned_alloc(4096, 4 << 20); big = aligned_alloc(4096, 4 << 20); memset(a, 1, 4 << 20); memset(b, 2, 4 << 20); memset(big, 3, 4 << 20);
    if (part(n, v, "mem")) mem(); if (part(n, v, "str")) str(); if (part(n, v, "heap")) heap(); if (part(n, v, "math")) math(); if (part(n, v, "sort")) sort(); if (part(n, v, "sync")) sync_(); if (part(n, v, "misc")) misc();
    return 0;
}
