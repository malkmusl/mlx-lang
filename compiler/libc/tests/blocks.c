// The functions over bytes and texts (compiler/libc/blocks.mlx,
// search.mlx, string.mlx) against the plainest C of each, byte by byte:
//
//   - at the ends of memory: every range ends right before an unmapped
//     page, or begins right behind one, for each length to 300 and some
//     longer ones, so a read or a write outside faults;
//   - at each alignment of 64 of either operand;
//   - ranges that overlap, by each distance up to 70 and some more, both
//     ways, short and long (the copies);
//   - the byte looked for at each place, beyond the end and before the
//     beginning, where it must not count;
//   - searches in texts of two letters (many half matches), and in one
//     made to be slow, which has a limit in time.
//
// Prints one line and exits 0; else says the function and the numbers.
// tools/check_mlxlibc.sh runs it on glibc and on libmlxc, there with the
// narrow vectors too (MLXLIBC_VECTORS=16).
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/mman.h>
#include <time.h>
#include <wchar.h>

typedef unsigned char u8;
enum { PAGE = 4096, ROOM = 16 * PAGE };
static u8 *left, *right;            // two areas of ROOM bytes, unmapped pages around
static u8 before[ROOM], wanted[ROOM];
static unsigned long checks;

// (Its end at an odd or an even page, `odd`: whoever looks at one bit too
// many of an address finds one of the two in order.)
static u8 *area(int odd) {
    u8 *p = mmap(0, ROOM + 3 * PAGE, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (p == MAP_FAILED) { perror("mmap"); exit(2); }
    if ((((size_t)p + ROOM) / PAGE & 1) == (size_t)odd) p += PAGE;
    if (mprotect(p + PAGE, ROOM, PROT_READ | PROT_WRITE)) { perror("mprotect"); exit(2); }
    return p + PAGE;
}
static void bad(const char *what, long a, long b, long c) { printf("FAIL %s %ld %ld %ld\n", what, a, b, c); exit(1); }
static int sign(int x) { return (x > 0) - (x < 0); }
static unsigned seed = 1;
static unsigned rnd(void) { seed = seed * 1103515245 + 12345; return seed >> 16 & 0x7fff; }

static const int longer[] = {511, 512, 513, 1000, 1024, 2047, 2048, 2049, 4095, 4096, 4097, 8191, 8192, 8193, 20000, 40000};
#define COUNT(a) ((int)(sizeof(a) / sizeof *(a)))
static int size_of(int k) { return k <= 300 ? k : longer[k - 301]; }
#define SIZES (301 + COUNT(longer))

// Calls through pointers: the compiler puts nothing of its own there.
static void *(*volatile p_memcpy)(void *, const void *, size_t) = memcpy;
static void *(*volatile p_memmove)(void *, const void *, size_t) = memmove;
static void *(*volatile p_mempcpy)(void *, const void *, size_t) = mempcpy;
static void *(*volatile p_memset)(void *, int, size_t) = memset;
static int (*volatile p_memcmp)(const void *, const void *, size_t) = memcmp;
static int (*volatile p_bcmp)(const void *, const void *, size_t) = bcmp;
static void *(*volatile p_memchr)(const void *, int, size_t) = memchr;
static void *(*volatile p_memrchr)(const void *, int, size_t) = memrchr;
static void *(*volatile p_rawmemchr)(const void *, int) = rawmemchr;
static void *(*volatile p_memccpy)(void *, const void *, int, size_t) = memccpy;
static void *(*volatile p_memmem)(const void *, size_t, const void *, size_t) = memmem;
static size_t (*volatile p_strlen)(const char *) = strlen;
static size_t (*volatile p_strnlen)(const char *, size_t) = strnlen;
static int (*volatile p_strcmp)(const char *, const char *) = strcmp;
static int (*volatile p_strncmp)(const char *, const char *, size_t) = strncmp;
static int (*volatile p_strcasecmp)(const char *, const char *) = strcasecmp;
static int (*volatile p_strncasecmp)(const char *, const char *, size_t) = strncasecmp;
static char *(*volatile p_strchr)(const char *, int) = strchr;
static char *(*volatile p_strchrnul)(const char *, int) = strchrnul;
static char *(*volatile p_strrchr)(const char *, int) = strrchr;
static char *(*volatile p_strstr)(const char *, const char *) = strstr;
static char *(*volatile p_strcasestr)(const char *, const char *) = strcasestr;
static size_t (*volatile p_strspn)(const char *, const char *) = strspn;
static size_t (*volatile p_strcspn)(const char *, const char *) = strcspn;
static char *(*volatile p_strpbrk)(const char *, const char *) = strpbrk;
static char *(*volatile p_strcpy)(char *, const char *) = strcpy;
static char *(*volatile p_stpcpy)(char *, const char *) = stpcpy;
static char *(*volatile p_strncpy)(char *, const char *, size_t) = strncpy;
static char *(*volatile p_stpncpy)(char *, const char *, size_t) = stpncpy;
static char *(*volatile p_strncat)(char *, const char *, size_t) = strncat;
static wchar_t *(*volatile p_wmemchr)(const wchar_t *, wchar_t, size_t) = wmemchr;
static size_t (*volatile p_wcslen)(const wchar_t *) = wcslen;
static int (*volatile p_wcscmp)(const wchar_t *, const wchar_t *) = wcscmp;
static int (*volatile p_wcsncmp)(const wchar_t *, const wchar_t *, size_t) = wcsncmp;
static int (*volatile p_wmemcmp)(const wchar_t *, const wchar_t *, size_t) = wmemcmp;
static size_t (*volatile p_wcsnlen)(const wchar_t *, size_t) = wcsnlen;
// (glibc's reads the wrong elements of a text that is not on 4 bytes.)
extern size_t mlxlibc_version(void) __attribute__((weak));

// The whole left area is as `wanted` says.
static void area_is(const char *what, long a, long b, long c) {
    for (int i = 0; i < ROOM; i++) if (left[i] != wanted[i]) { printf("at %d: %d, not %d\n", i, left[i], wanted[i]); bad(what, a, b, c); }
    checks++;
}
static void fresh(void) { for (int i = 0; i < ROOM; i++) left[i] = wanted[i] = before[i]; }

static void copies(void) {
    for (int k = 0; k < SIZES; k++) {
        int n = size_of(k);
        for (int edge = 0; edge < 4; edge++) {
            u8 *t = edge & 1 ? left + ROOM - n : left, *s = edge & 2 ? right + ROOM - n : right;
            for (int f = 0; f < 3; f++) {
                fresh();
                for (int i = 0; i < n; i++) wanted[t - left + i] = s[i];
                void *r = f == 0 ? p_memcpy(t, s, n) : f == 1 ? p_memmove(t, s, n) : p_mempcpy(t, s, n);
                if (r != (void *)(f == 2 ? t + n : t)) bad("copy: result", f, n, edge);
                area_is("copy", f, n, edge);
            }
            fresh();
            for (int i = 0; i < n; i++) wanted[t - left + i] = 0xA5;
            if (p_memset(t, 0x7A5, n) != t) bad("memset: result", n, edge, 0);
            area_is("memset", n, edge, 0);
        }
    }
    // Each alignment of both, a few lengths about the steps.
    static const int about[] = {1, 2, 3, 4, 7, 8, 9, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 128, 129, 130, 159, 191, 255, 256, 257, 300, 777, 8200};
    for (int k = 0; k < COUNT(about); k++) for (int a = 0; a < 64; a++) for (int b = 0; b < 64; b += 1 + (a & 1)) {
        int n = about[k];
        p_memcpy(left + 100 + a, right + 50 + b, n);
        if (left[99 + a] != before[99 + a] || left[100 + a + n] != before[100 + a + n]) bad("memcpy: beside", n, a, b);
        for (int i = 0; i < n; i++) if (left[100 + a + i] != right[50 + b + i]) bad("memcpy: aligned", n, a, b);
        for (int i = 0; i < n; i++) left[100 + a + i] = before[100 + a + i];
        checks++;
    }
    // Overlaps.
    static const int far[] = {71, 95, 96, 97, 127, 128, 129, 255, 256, 300, 1000, 4096};
    for (int k = 0; k < SIZES; k += k < 140 ? 1 : 7) for (int d = 1; d <= 70 + COUNT(far); d++) for (int back = 0; back < 4; back++) {
        // (The end at the area's, then anywhere: a copy from the end goes by
        // the vectors its target's end lies on.)
        int n = size_of(k), by = d <= 70 ? d : far[d - 71], at = ROOM - n - by - (back > 1 ? 1 + (d * 7 + k) % 63 : 0);
        if ((n > 9000 && d % 9) || at < 0) continue;
        u8 *low = left + at, *high = low + by, *t = back & 1 ? high : low, *s = back & 1 ? low : high;
        for (int i = at - 64 > 0 ? at - 64 : 0; i < ROOM; i++) left[i] = before[i];
        for (int i = 0; i < n; i++) wanted[i] = s[i];
        if (p_memmove(t, s, n) != t) bad("memmove: result", n, by, back);
        for (int i = 0; i < n; i++) if (t[i] != wanted[i]) bad("memmove: overlap", n, by, back);
        for (int i = 0; i < by; i++) { u8 *o = back & 1 ? low + i : high + n - by + i; if (o >= t && o < t + n) continue; if (*o != before[o - left]) bad("memmove: beside", n, by, back); }
        checks++;
    }
}

static void bytes(void) {
    for (int k = 0; k < SIZES; k++) for (int edge = 0; edge < 2; edge++) {
        int n = size_of(k); u8 *t = edge ? left + ROOM - n : left, *s = edge ? right + ROOM - n : right;
        memset(left, 'x', ROOM); memset(right, 'x', ROOM);
        int step = n > 300 ? n / 37 + 1 : 1;
        if (p_memcmp(t, s, n) || p_bcmp(t, s, n)) bad("memcmp: alike", n, edge, 0);
        if (p_memchr(t, 'y', n) || p_memrchr(t, 'y', n)) bad("memchr: nothing", n, edge, 0);
        // What lies beside the range does not count.
        if (edge == 0) { t[n] = 'y'; s[n] = 'z'; if (p_memchr(t, 'y', n) || p_memrchr(t, 'y', n) || p_memcmp(t, s, n)) bad("memchr: behind", n, 0, 0); t[n] = s[n] = 'x'; }
        else if (n < ROOM) { t[-1] = 'y'; s[-1] = 'z'; if (p_memchr(t, 'y', n) || p_memrchr(t, 'y', n) || p_memcmp(t, s, n)) bad("memchr: before", n, 1, 0); t[-1] = s[-1] = 'x'; }
        for (int i = 0; i < n; i += step) {
            t[i] = 0xF1;
            if (sign(p_memcmp(t, s, n)) != 1 || sign(p_memcmp(s, t, n)) != -1 || !p_bcmp(t, s, n)) bad("memcmp", n, edge, i);
            if (p_memchr(t, 0x4F1, n) != t + i || p_memrchr(t, 0xF1, n) != t + i || p_rawmemchr(t, 0xF1) != t + i) bad("memchr", n, edge, i);
            if (p_memchr(t, 0xF1, (size_t)-1) != t + i) bad("memchr: no count", n, edge, i);
            // The first and the last of several, and of several differences.
            int j = i + 1 + rnd() % 70;
            if (j < n) {
                t[j] = 0xF1; s[j] = 0xFE;
                if (p_memchr(t, 0xF1, n) != t + i || p_memrchr(t, 0xF1, n) != t + j) bad("memchr: two", n, i, j);
                if (sign(p_memcmp(t, s, n)) != 1) bad("memcmp: first", n, i, j);
                s[j] = 'x'; t[j] = 'x';
            }
            t[i] = 'x'; checks++;
        }
    }
    for (int k = 0; k < SIZES; k++) for (int edge = 0; edge < 2; edge++) {
        int n = size_of(k); if (n * 4 > ROOM) continue;
        wchar_t *t = (wchar_t *)(edge ? left + ROOM - 4 * n : left);
        for (int i = 0; i < ROOM / 4; i++) ((wchar_t *)left)[i] = 0x01010101;
        if (p_wmemchr(t, 1, n)) bad("wmemchr: nothing", n, edge, 0);
        for (int i = 0; i < n; i += n > 300 ? 97 : 1) {
            t[i] = 1; if (p_wmemchr(t, 1, n) != t + i) bad("wmemchr", n, edge, i);
            t[i] = 0; if (p_wcslen(t) != (size_t)i) bad("wcslen", n, edge, i);
            if (p_wcsnlen(t, n) != (size_t)i || p_wcsnlen(t, i) != (size_t)i || p_wcsnlen(t, (size_t)-1) != (size_t)i) bad("wcsnlen", n, edge, i);
            t[i] = 0x01010101; checks++;
        }
        if (p_wcsnlen(t, n) != (size_t)n) bad("wcsnlen: no end", n, edge, 0);
    }
    // Wide characters have a sign.
    static const wchar_t row[] = {-2147483647 - 1, -2, -1, 1, 2, 0x10FFFF, 2147483647};
    for (int i = 0; i < COUNT(row); i++) for (int j = 0; j < COUNT(row); j++) {
        wchar_t a[] = {'x', row[i], 0}, b[] = {'x', row[j], 0};
        if (sign(p_wcscmp(a, b)) != sign(i - j) || sign(p_wcsncmp(a, b, 2)) != sign(i - j) || sign(p_wmemcmp(a, b, 2)) != sign(i - j) || p_wcsncmp(a, b, 1)) bad("wcscmp: signs", i, j, 0);
        checks++;
    }
    // Wide characters that do not lie on 4 bytes.
    if (mlxlibc_version) for (int off = 1; off < 36; off++) for (int n = 0; n < 90; n++) {
        if (off % 4 == 0) continue;
        u8 *t = left + ROOM - 4 * (n + 1) - off; int end = 0, wide = 0x05060708;
        memset(left, 1, ROOM);
        memcpy(t + 4 * n, &end, 4);
        if (p_wcslen((wchar_t *)t) != (size_t)n || p_wcsnlen((wchar_t *)t, n + 1) != (size_t)n || p_wcsnlen((wchar_t *)t, n) != (size_t)n) bad("wcslen: off 4", n, off, 0);
        memcpy(t + 4 * n, &wide, 4);
        if ((u8 *)p_wmemchr((wchar_t *)t, wide, n + 1) != t + 4 * n || p_wmemchr((wchar_t *)t, wide, n)) bad("wmemchr: off 4", n, off, 0);
        checks++;
    }
}

// Texts that end at a page's end, or begin at one's start; `off` more
// bytes away from it.
static void texts(void) {
    for (int k = 0; k < SIZES; k++) for (int place = 0; place < 40; place += 1 + (k > 70)) {
        int n = size_of(k); if (n > ROOM - 4 * PAGE) continue;
        int off = place / 2;
        // (place odd: the end at the area's; even: across a page's end)
        u8 *t = place & 1 ? left + ROOM - 1 - n - off : left + PAGE - (n > 2 * PAGE ? 9 : n / 2 % 200) - off;
        u8 *s = place % 3 ? right + ROOM - 1 - n : right + 2 * PAGE - n % 61 - off;
        for (int i = 0; i <= n + 64; i++) { if (t + i < left + ROOM) t[i] = 'q'; if (s + i < right + ROOM) s[i] = 'q'; }
        for (int i = 0; i < n; i++) t[i] = s[i] = "abcdefghijklmnopqrstuvwxyABCDEFGHIJKLMNOPQRSTUVWXY0123456789@[`{\xC4\xE4"[(i * 7 + k) % 66];
        t[n] = s[n] = 0;
        // (Behind the end lies what is looked for: it does not count.)
        for (int i = n + 1; i <= n + 64; i++) if (t + i < left + ROOM) t[i] = 'z';
        const char *a = (char *)t, *b = (char *)s;
        if (p_strlen(a) != (size_t)n) bad("strlen", n, place, p_strlen(a));
        for (int l = n > 3 ? n - 3 : 0; l < n + 4; l++) if (p_strnlen(a, l) != (size_t)(l < n ? l : n)) bad("strnlen", n, place, l);
        if (p_strnlen(a, (size_t)-1) != (size_t)n) bad("strnlen: no count", n, place, 0);
        if (p_strcmp(a, b) || p_strncmp(a, b, n + 9) || p_strcasecmp(a, b) || p_strncasecmp(a, b, -1)) bad("strcmp: alike", n, place, 0);
        if (p_strchr(a, 0) != a + n || p_strrchr(a, 0) != a + n || p_strchrnul(a, 'z') != a + n) bad("strchr: the end", n, place, 0);
        if (p_strchr(a, 'z') || p_strrchr(a, 'z') || p_strpbrk(a, "zZ")) bad("strchr: nothing", n, place, 0);
        if (p_strcspn(a, "zZ") != (size_t)n || p_strcspn(a, "") != (size_t)n) bad("strcspn: nothing", n, place, 0);
        if (p_strspn(a, "abcdefghijklmnopqrstuvwxyABCDEFGHIJKLMNOPQRSTUVWXY0123456789@[`{\xC4\xE4") != (size_t)n || p_strspn(a, "")) bad("strspn: all", n, place, 0);
        for (int i = 0; i < n; i += n > 300 ? n / 23 : 1 + (k > 70) * 5) {
            u8 was = t[i], other = s[i];
            t[i] = 'z';
            if (sign(p_strcmp(a, b)) != sign('z' - other) || sign(p_strcmp(b, a)) != sign(other - 'z')) bad("strcmp", n, place, i);
            if (sign(p_strncmp(a, b, n + 5)) != sign('z' - other) || p_strncmp(a, b, i) || !p_strncmp(a, b, i + 1)) bad("strncmp", n, place, i);
            if (p_strchr(a, 'z') != a + i || p_strrchr(a, 'z') != a + i || p_strchrnul(a, 'z') != a + i || p_strpbrk(a, "_z") != a + i) bad("strchr", n, place, i);
            if (p_strcspn(a, "~z") != (size_t)i) bad("strcspn", n, place, i);
            if (p_strspn(a, "abcdefghijklmnopqrstuvwxyABCDEFGHIJKLMNOPQRSTUVWXY0123456789@[`{\xC4\xE4") != (size_t)i) bad("strspn", n, place, i);
            int j = i + 1 + rnd() % 60;
            if (j < n) { u8 w = t[j]; t[j] = 'z'; if (p_strchr(a, 'z') != a + i || p_strrchr(a, 'z') != a + j) bad("strchr: two", n, i, j); t[j] = w; }
            // The case of letters, and of nothing else.
            t[i] = was ^ 32;
            int letter = (was >= 'a' && was <= 'z') || (was >= 'A' && was <= 'Z');
            int fa = t[i] >= 'A' && t[i] <= 'Z' ? t[i] + 32 : t[i], fb = other >= 'A' && other <= 'Z' ? other + 32 : other;
            if (sign(p_strcasecmp(a, b)) != sign(fa - fb) || (fa == fb) != letter) bad("strcasecmp", n, place, i);
            if (sign(p_strncasecmp(a, b, i + 1)) != sign(fa - fb) || p_strncasecmp(a, b, i)) bad("strncasecmp", n, place, i);
            // One text ends before the other.
            t[i] = 0;
            if (sign(p_strcmp(a, b)) != -1 || sign(p_strcmp(b, a)) != 1 || p_strlen(a) != (size_t)i || p_strncmp(a, b, i)) bad("strcmp: shorter", n, place, i);
            t[i] = was; checks++;
        }
        // Copies of texts: to a target that ends where the area ends.
        if (place < 4) {
            u8 *c = left + ROOM - n - 1; if (place & 1 && c > t && c <= t + n) c = t;
            memcpy(wanted, s, n + 1);
            if (p_strcpy((char *)c, b) != (char *)c || memcmp(c, wanted, n + 1)) bad("strcpy", n, place, 0);
            c[n] = 1; if (p_stpcpy((char *)c, b) != (char *)c + n || memcmp(c, wanted, n + 1)) bad("stpcpy", n, place, 0);
            for (int l = 0; l <= n + 40; l += n > 300 ? n / 5 : 7) {
                u8 *d = left + ROOM - l; for (int i = 0; i < l; i++) d[i] = 9;
                if (l && d - left > 1) d[-1] = 77;
                if (p_strncpy((char *)d, b, l) != (char *)d) bad("strncpy: result", n, l, 0);
                for (int i = 0; i < l; i++) if (d[i] != (i < n ? s[i] : 0)) bad("strncpy", n, l, i);
                if (l && d - left > 1 && d[-1] != 77) bad("strncpy: before", n, l, 0);
                for (int i = 0; i < l; i++) d[i] = 9;
                if (p_stpncpy((char *)d, b, l) != (char *)d + (l < n ? l : n)) bad("stpncpy: result", n, l, 0);
                for (int i = 0; i < l; i++) if (d[i] != (i < n ? s[i] : 0)) bad("stpncpy", n, l, i);
                if (l) { u8 *e = d; e[0] = 0; int m = l - 1 < n ? l - 1 : n; if (p_strncat((char *)e, b, l - 1) != (char *)e) bad("strncat", n, l, 0); for (int i = 0; i < m; i++) if (e[i] != s[i]) bad("strncat", n, l, i); if (e[m]) bad("strncat: end", n, l, 0); }
                if (l) { u8 *e = d; void *r = p_memccpy(e, b, 0, l); if (r != (l > n ? (void *)(e + n + 1) : 0)) bad("memccpy", n, l, 0); if (memcmp(e, s, l > n ? n + 1 : l)) bad("memccpy: bytes", n, l, 0); }
                checks++;
            }
        }
    }
}

// Sets of 0 to 40 bytes that end where the area ends, and texts anywhere.
static void sets(void) {
    for (int round = 0; round < 40000; round++) {
        int m = rnd() % (round & 1 ? 41 : 18), n = rnd() % 90, letters = 2 + rnd() % 60;
        u8 *x = right + ROOM - 1 - m - (round % 4 == 3 ? rnd() % 40 : 0), *t = left + ROOM - 1 - n - (round % 4 == 2 ? rnd() % 40 : 0);
        for (int i = 0; i < m; i++) x[i] = 190 + rnd() % letters;
        for (int i = 0; i < n; i++) t[i] = round % 3 && m ? x[rnd() % m] : 190 + rnd() % letters;
        if (round % 3 == 2 && n) t[rnd() % n] = 190 + rnd() % letters;
        x[m] = t[n] = 0;
        int in = 0, out = 0;
        while (t[in] && memchr(x, t[in], m)) in++;
        while (t[out] && !memchr(x, t[out], m)) out++;
        const char *a = (char *)t, *b = (char *)x;
        if (p_strspn(a, b) != (size_t)in) bad("strspn: a set", n, m, in);
        if (p_strcspn(a, b) != (size_t)out || p_strpbrk(a, b) != (t[out] ? a + out : 0)) bad("strcspn: a set", n, m, out);
        checks += 3;
    }
}

static void *plain_memmem(const u8 *h, size_t n, const u8 *x, size_t m) {
    if (!m) return (void *)h;
    for (size_t i = 0; i + m <= n; i++) { size_t j = 0; while (j < m && h[i + j] == x[j]) j++; if (j == m) return (void *)(h + i); }
    return 0;
}
static void searches(void) {
    for (int round = 0; round < 60000; round++) {
        int letters = 1 + rnd() % 3, n = rnd() % (round % 5 ? 90 : 900), m = rnd() % (round % 3 ? 7 : 60), off = rnd() % 50;
        u8 *h = round & 1 ? left + ROOM - 1 - n : left + 2 * PAGE - n / 2 - off, *x = right + ROOM - 1 - m;
        for (int i = 0; i < n; i++) h[i] = 'a' + rnd() % letters;
        for (int i = 0; i < m; i++) x[i] = 'a' + rnd() % letters;
        if (n >= m && round % 4 == 0) { int at = n - m ? rnd() % (n - m) : 0; for (int i = 0; i < m; i++) x[i] = h[at + i]; }
        h[n] = 0; x[m] = 0;
        void *r = plain_memmem(h, n, x, m);
        if (p_memmem(h, n, x, m) != r) bad("memmem", n, m, round);
        if (p_strstr((char *)h, (char *)x) != r) bad("strstr", n, m, round);
        for (int i = 0; i < m; i++) if (rnd() & 1) x[i] ^= 32;
        if (p_strcasestr((char *)h, (char *)x) != r) bad("strcasestr", n, m, round);
        checks += 3;
    }
    // Long texts of long needles, and of a needle's last place.
    for (int m = 2; m < 6000; m = m * 3 / 2 + 1) {
        int n = 40000; u8 *h = left + ROOM - 1 - n, *x = right + ROOM - 1 - m;
        for (int i = 0; i < n; i++) h[i] = 'a' + (i % 7 == 0);
        for (int i = 0; i < m; i++) x[i] = h[n - m + i];
        h[n] = 0; x[m] = 0; h[n - 1] = 'Q'; x[m - 1] = 'Q';
        if (p_memmem(h, n, x, m) != h + n - m || p_strstr((char *)h, (char *)x) != (char *)h + n - m) bad("strstr: long", n, m, 0);
        x[m / 2] ^= 1;
        if (p_memmem(h, n, x, m) || p_strstr((char *)h, (char *)x)) bad("strstr: long, not there", n, m, 0);
        checks += 4;
    }
    // Many places that are none first, so that the search is changed for the
    // one that goes over the text once; then the needle at the very end, or
    // short of its last byte. Needle and text end where the area ends.
    for (int round = 0; round < 6000; round++) {
        int m = 3 + rnd() % (round % 3 ? 20 : 200), n = m + 300 + rnd() % 900, stretch = 1 + rnd() % m;
        u8 *h = left + ROOM - n, *x = right + ROOM - m;
        for (int i = 0; i < m; i++) x[i] = i < stretch ? 'a' + (rnd() % 5 == 0) : x[i - stretch];
        x[0] = x[m - 1] = 'a'; if (round & 1) x[m / 2] = 'b';
        memset(h, 'a', n);
        if (round % 5 == 4) for (int i = 0; i < n; i++) h[i] = x[i % m];
        // (The needle's period going on, with a wrong letter here and there.)
        if (round % 5 > 1) for (int i = 260; i < n; i++) h[i] = x[i % stretch] ^ (rnd() % (m * 2) == 0);
        if (round % 5 != 3) memcpy(h + n - m, x, m);
        if (p_memmem(h, n, x, m) != plain_memmem(h, n, x, m)) bad("memmem: at the end", n, m, round);
        if (p_memmem(h, n - 1, x, m) != plain_memmem(h, n - 1, x, m)) bad("memmem: short of the end", n, m, round);
        checks += 2;
    }
    // Made to be slow: a^k b a^k in a^n. Going over it once is under a
    // millisecond, one compare a place is thirty; the best of six.
    int n = 60000, m = 30001; u8 *h = left, *x = right;
    memset(h, 'a', n); h[n] = 0; memset(x, 'a', m); x[m / 2] = 'b'; x[m] = 0;
    double best = 1e9;
    for (int i = 0; i < 6; i++) {
        struct timespec a, b; clock_gettime(CLOCK_MONOTONIC, &a);
        if (p_memmem(h, n, x, m) || p_strstr((char *)h, (char *)x)) bad("strstr: slow", n, m, 0);
        clock_gettime(CLOCK_MONOTONIC, &b);
        double ms = (b.tv_sec - a.tv_sec) * 1e3 + (b.tv_nsec - a.tv_nsec) / 1e6;
        if (ms < best) best = ms;
    }
    if (best > 5) bad("strstr: quadratic, milliseconds", best, 0, 0);
}

int main(void) {
    for (int odd = 0; odd < 2; odd++) {
        left = area(odd); right = area(!odd);
        for (int i = 0; i < ROOM; i++) { before[i] = rnd(); right[i] = rnd(); }
        if (!odd) copies();
        bytes(); texts(); sets(); searches();
    }
    printf("blocks: %lu checks\n", checks);
    return 0;
}
