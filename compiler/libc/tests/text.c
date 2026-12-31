// Numbers from text and to text (compiler/libc/stdlib.mlx, format.mlx,
// decimal.mlx) held to glibc's, which are exact: every bit of the value,
// where the number ended, errno, every byte printed.
//
//   - strtod and strtof: doubles printed with 1 to 25 digits, digits of any
//     length to 40 with any exponent, whole numbers, the middles between two
//     neighbours written out in full (up to 770 digits) and those with one
//     more digit far behind, the ends of the range, texts that are no
//     number or only half one, and hexadecimal ones (these against the
//     processor's own rounding);
//   - strtol, strtoul and theirs: every base, the limits, signs, spaces;
//   - snprintf: %d to %x with flags, widths and precisions, %s and %c, %e %f
//     %g of doubles and long doubles of any size, of short decimals, of
//     whole numbers and of the middles where rounding turns, and of long
//     doubles beyond double's range to their last digit;
//   - vsnprintf with any patterns at all, %n and texts without an end too;
//   - sscanf with any patterns on texts of numbers and half numbers;
//   - gmtime_r: a time of each day of 4000 years, any time, the first and
//     the last there are;
//   - streams: any calls that write (and read between), every buffering, and
//     streams in memory.
//
//   text LIBMLXC [COUNT] [SEED]     (COUNT values a kind, 100000 as a rule)
//
// Prints one line and exits 0; else says the first differences and exits 1.
#define _GNU_SOURCE
#undef _FORTIFY_SOURCE // (glibc would refuse a %n)
#include <dlfcn.h>
#include <errno.h>
#include <fenv.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <fcntl.h>
#include <unistd.h>
#include <stdarg.h>
#include <sys/mman.h>

typedef uint64_t u64;
static u64 state = 88172645463325252ull;
static u64 rnd(void) { state ^= state << 13; state ^= state >> 7; state ^= state << 17; return state * 0x2545F4914F6CDD1Dull; }
static unsigned below(unsigned n) { return (unsigned)(rnd() >> 33) % n; }
static double of(u64 u) { double d; memcpy(&d, &u, 8); return d; }
static u64 bits(double d) { u64 u; memcpy(&u, &d, 8); return u; }
static unsigned fbits(float d) { unsigned u; memcpy(&u, &d, 4); return u; }

static double (*o_strtod)(const char *, char **);
static float (*o_strtof)(const char *, char **);
static long (*o_strtol)(const char *, char **, int);
static unsigned long (*o_strtoul)(const char *, char **, int);
static int (*o_atoi)(const char *);
static int (*o_snprintf)(char *, size_t, const char *, ...);
static void (*o_free)(void *);
static int *(*o_errno)(void);
static int (*o_vsnprintf)(char *, size_t, const char *, va_list);
static int (*o_sscanf)(const char *, const char *, ...);
static struct tm *(*o_gmtime_r)(const time_t *, struct tm *);
static unsigned long checks, wrong;

static void bad(const char *what, const char *text, const char *ours, const char *theirs) {
    if (wrong++ < 20) printf("FAIL %s(\"%.200s%s\"): %s, not %s\n", what, text, strlen(text) > 200 ? "..." : "", ours, theirs);
}
static void number(const char *t) {
    char *e1, *e2, a[80], b[80];
    errno = 0; double x = strtod(t, &e1); int n1 = errno;
    *o_errno() = 0; double y = o_strtod(t, &e2); int n2 = *o_errno();
    if ((bits(x) != bits(y) && !(isnan(x) && isnan(y))) || e1 != e2 || n1 != n2) { snprintf(a, 80, "%a to %d errno %d", y, (int)(e2 - t), n2); snprintf(b, 80, "%a to %d errno %d", x, (int)(e1 - t), n1); bad("strtod", t, a, b); }
    errno = 0; float f = strtof(t, &e1); n1 = errno;
    *o_errno() = 0; float g = o_strtof(t, &e2); n2 = *o_errno();
    if ((fbits(f) != fbits(g) && !(isnan(f) && isnan(g))) || e1 != e2 || n1 != n2) { snprintf(a, 80, "%a to %d errno %d", g, (int)(e2 - t), n2); snprintf(b, 80, "%a to %d errno %d", f, (int)(e1 - t), n1); bad("strtof", t, a, b); }
    checks += 2;
}
static double some(void) {
    switch (below(8)) {
    case 0: return (double)below(100000) / 100;
    case 1: return (double)(int64_t)(rnd() >> below(60)) * (below(2) ? 1 : -1);
    case 2: return (double)(rnd() >> 11) / (double)(1ull << 53);
    case 3: return ((double)below(1u << 20)) / (double)(1 << below(21));                 // ends soon: ties
    case 4: return (double)(rnd() >> (11 + below(40))) * pow(10, (int)below(40) - 20);
    case 5: return of((u64)(1023 - 70 + below(140)) << 52 | rnd() >> 12);
    case 6: { double d = of(rnd()); return isfinite(d) ? d : 1.5; }
    default: return (double)(below(2000000)) * 0.5;
    }
}
// bits.(zeros zeros)tail times 2^e. The processor's conversion of a long
// double is the reference: glibc 2.39 drops a bit below the normal numbers
// (0x6f6a11d7ff372ap-1078 is nearer to 0x6f6a11d7ff373p-1074, not to the one
// before) and forgets ERANGE at times.
static void hexadecimal(char *t, unsigned long bits, int zeros, unsigned long tail, int e) {
    char u[40]; int length = sprintf(u, "%lx", tail), up = __builtin_clzl(bits);
    sprintf(t, "0x%lx.%.*s%sp%d", bits, zeros, "00000000000000000000", u, e);
    unsigned __int128 all = (unsigned __int128)bits << 64, rest = (unsigned __int128)tail << (64 - 4 * length);
    unsigned long under = zeros >= 16 ? 0 : (unsigned long)(rest >> 4 * zeros); int lost = zeros >= 16 ? tail != 0 : (unsigned __int128)under << 4 * zeros != rest;
    all = (all | under) << up; long double exact = (long double)((unsigned long)(all >> 64) | (lost || (unsigned long)all != 0));
    volatile long double value = scalbnl(exact, e - up); char *e1, a[80], b[80];
    feclearexcept(FE_ALL_EXCEPT); volatile double x = value; int n1 = fetestexcept(FE_UNDERFLOW | FE_OVERFLOW) ? ERANGE : 0;
    *o_errno() = 0; double y = o_strtod(t, &e1); int n2 = *o_errno(); checks++;
    if (x != y || n1 != n2 || *e1) { snprintf(a, 80, "%a to %d errno %d", y, (int)(e1 - t), n2); snprintf(b, 80, "%a errno %d", x, n1); bad("strtod", t, a, b); }
    feclearexcept(FE_ALL_EXCEPT); volatile float f = value; n1 = fetestexcept(FE_UNDERFLOW | FE_OVERFLOW) ? ERANGE : 0;
    *o_errno() = 0; float g = o_strtof(t, &e1); n2 = *o_errno(); checks++;
    if (f != g || n1 != n2 || *e1) { snprintf(a, 80, "%a to %d errno %d", g, (int)(e1 - t), n2); snprintf(b, 80, "%a errno %d", f, n1); bad("strtof", t, a, b); }
}
// A long double by way of scanf.
static void longNumber(const char *t) {
    long double l1 = 0, l2 = 0; char p[80], q[80]; errno = 0; int m = sscanf(t, "%Lf", &l1), n1 = errno; *o_errno() = 0; int n = o_sscanf(t, "%Lf", &l2), n2 = *o_errno(); checks++;
    if (m != n || n1 != n2 || memcmp(&l1, &l2, 10)) { snprintf(p, 80, "%La errno %d", l2, n2); snprintf(q, 80, "%La errno %d", l1, n1); bad("sscanf %Lf", t, p, q); }
}
// (m + 1/2) 2^e written out, as digits with a point or with an exponent.
static void middle(char *t, u64 m, int e, int plain) {
    static unsigned part[200]; int parts = 0, down = 1 - e; unsigned __int128 w = (unsigned __int128)m * 2 + 1;
    for (; w; w /= 1000000000) part[parts++] = w % 1000000000;
    for (int k = down < 0 ? -down : down; k; k--) { u64 carry = 0; for (int i = 0; i < parts; i++) { carry += part[i] * (down < 0 ? 2ull : 5ull); part[i] = carry % 1000000000; carry /= 1000000000; } if (carry) part[parts++] = carry; }
    int n = sprintf(t, "%u", part[parts - 1]); for (int i = parts - 2; i >= 0; i--) n += sprintf(t + n, "%09u", part[i]);
    if (down < 0) return;
    if (plain && n > down) { memmove(t + n - down + 1, t + n - down, down + 1); t[n - down] = '.'; } else { memmove(t + 2, t + 1, n); t[1] = '.'; char u[1300]; strcpy(u, t); sprintf(t, "%se%d", u, n - 1 - down); }
}
static void numbers(long count) {
    static char t[2000], u[4000];
    for (long i = 0; i < count; i++) {
        double d = some();
        snprintf(t, sizeof t, below(2) ? "%.*g" : "%.*e", below(25) + 1, d); number(t);
        snprintf(t, sizeof t, "%.*f", below(12), fabs(d) < 1e40 ? d : 1.0); number(t);
        // digits, a point somewhere, an exponent
        int n = 1 + below(below(4) ? 21 : 40), point = below(3) ? (int)below(n + 1) : -1, at = 0;
        if (below(3) == 0) t[at++] = below(2) ? '-' : '+';
        for (int k = 0; k < n; k++) { if (k == point) t[at++] = '.'; t[at++] = '0' + (below(4) ? below(10) : below(2) * 9); }
        if (below(2)) at += sprintf(t + at, "e%d", (int)below(below(2) ? 30 : 700) - (below(2) ? 15 : 350));
        t[at] = 0; number(t);
        // hexadecimal: any bits, or ones with a few others at a rounding place, from the ends of both ranges
        unsigned long bits = below(3) ? rnd() >> below(64) : (~0ul << below(64)) ^ (1ul << below(64)), tail = below(2) ? 0 : rnd() >> below(64); static const int ends[] = { -1074, -149, 1024, 127 };
        hexadecimal(t, bits ? bits : 1, below(20), tail, below(2) ? ends[below(4)] - (int)below(90) + 10 : (int)below(2400) - 1300);
        // long doubles, by way of scanf
        if (i % 32 == 0) {
            at = 1; t[0] = '1' + below(9); t[at++] = '.'; for (int k = below(30); k >= 0; k--) t[at++] = '0' + below(10);
            sprintf(t + at, "e%d", below(4) ? below(2) ? (int)below(24) - 4954 : (int)below(120) - 60 : (int)below(9900) - 4950);
            longNumber(t);
            middle(t, rnd() | 1ul << 63, (int)below(1080) - 1040, i & 32); longNumber(t); // (the middle between two, in full)
            t[at = strlen(t)] = '0' + below(10); t[at + 1] = '0' + below(10); t[at + 2] = 0; longNumber(t);
            t[at - 1] ^= 1; longNumber(t);
            at = sprintf(t, "0x%lx", rnd() >> below(64)); if (below(2)) t[at++] = '.'; sprintf(t + at, "%0*lxp%d", (int)below(70), below(2) ? rnd() : 0, (int)below(1 << (4 + below(11))) - 100); longNumber(t);
        }
        // the middle between two doubles (floats), in full and moved a little
        double low = i & 1 ? fabs(d) : (double)fabsf((float)d);
        if (i % 32 == 1) { unsigned long few = rnd() >> (9 + below(4)); memcpy(&low, &few, 8); } // (the most digits: near and below the least normal double)
        if (!(low > 0 && low < 1e300)) continue;
        double high = i & 1 ? nextafter(low, INFINITY) : (double)nextafterf((float)low, INFINITY);
        if (i % 16 < 2 || (low > 1e-20 && low < 1e40)) {
            // the number itself in full: exact, no ERANGE below the normal numbers either
            snprintf(t, sizeof t, "%.*e", 1100, low); number(t);
            long double middle = ((long double)low + high) / 2;
            snprintf(t, sizeof t, "%.*Le", 1100, middle); char *e = strchr(t, 'e'), *z = e; while (z[-1] == '0') z--;
            sprintf(u, "%.*s%s", (int)(z - t), t, e); number(u);
            sprintf(u, "%.*s%.*s1%s", (int)(z - t), t, (int)below(e - z + 1), z, e); number(u);
            if (z[-1] != '.') { z[-1]--; sprintf(u, "%.*s999%s", (int)(z - t), t, e); number(u); }
            // the same with its zeros and no exponent, and with an exponent that undoes a shift
            snprintf(t, sizeof t, "%.*Lf", 1200, middle); number(t); if (below(2)) { t[strlen(t) - 1] = '1'; number(t); }
            int down = below(300); sprintf(u, "0.%0*d%s", down + 1, 0, t); char *p = strrchr(u, '.'); if (p > u + 1) { memmove(p, p + 1, strlen(p)); sprintf(u + strlen(u), "e%d", down + 1 + (int)(strchr(t, '.') - t)); } number(u);
        }
    }
    static const char *some_texts[] = { "", " ", "-", "+", ".", "-.", ".e5", "0", "-0", "+0.0", "0e5", "0x", "0x.p1", "0x1", "0x1p", "0x1.8p3z", "-0x.8", "1e", "1e+", "1e-", "1e-x", "1.e5", ".5", "-.5e1", "5.", "5.x", "1..2", "1e5.5", "\t\n\v\f\r 12", "- 1", "+-1", "inf", "-INFinity", "infinit", "nan", "NAN(12)", "nan(", "nano", "1e400", "-1e400", "1e-400", "4.9e-324", "2.4e-324", "2.5e-324", "2.4703282292062327e-324", "2.4703282292062328e-324", "1.7976931348623157e308", "1.7976931348623158e308", "1.7976931348623159e308", "2.2250738585072014e-308", "2.2250738585072011e-308", "2.2250738585072012e-308", "2.2250738585072009e-308", "2.22507385850720138e-308", "2.225073858507201383e-308", "2.2250738585072013e-308", "2.2250738585072015e-308", "1.17549430e-38", "1.1754943e-38", "1.17549429e-38", "1.1754943508222874e-38", "1.17549435082228e-38", "3.4028235e38", "3.4028236e38", "1.17549435e-38", "1.1754942e-38", "1.4e-45", "7e-46", "7.1e-46", "1e999999999999999999999", "1e-999999999999999999999", "0e999999999999999999", "0.000000000000000000000000000000000000000000000000000012345678901234567890123e30", "00000000000000000000000000000001.5", "123456789012345678901234567890", "1e0000000000000000000000000005", "9007199254740993", "9007199254740992.5", "9007199254740993.0000000000000000000000000000000000001", "1,5", "12e3e4", "1E5", "1p5", "1x5", "0x1P-3", "0X1.fffffffffffff8p0", "0x1p-1074", "0x1.8p-1074", "0x1p-1075", "0x1.8p-1075", "0x0.8p-1022", "0x1.fffffffffffffp-1023", "0x1.fffffffffffff8p-1023", "0x1.fffffffffffff7p-1023", "0x1.ffffffffffffcp-1023", "0x1p-149", "0x1.8p-149", "0x1p-150", "0x1.8p-150", "0x1.fffffep-127", "0x1.ffffffp-127", "0x1.ffffff8p-127", "0x1.fffffcp-127", "0x1.fffffep127", "0x1.ffffffp127", "0x1.fffffefp127", "0x1p1024", "0x1.fffffffffffff7p1023", "0x1.fffffffffffff8p1023", "0x1.fffffffffffff800000000000001p1023", "0x123456789abcdef0123456789abcdefp-60", "0x.00000000000000000000000000000001p128", "0x1p99999999999999999999", "0x1p-99999999999999999999", "0x0p99999" };
    for (unsigned i = 0; i < sizeof some_texts / sizeof *some_texts; i++) number(some_texts[i]);
    for (int e = -400; e < 400; e++) for (int d = 1; d < 40; d += 3) { snprintf(t, sizeof t, "%d.%de%d", d / 10, d % 10, e); number(t); snprintf(t, sizeof t, "%de%d", d, e); number(t); }
}
static void whole(const char *t, int base) {
    char *e1, *e2, a[80], b[80];
    errno = 0; long x = strtol(t, &e1, base); int n1 = errno; *o_errno() = 0; long y = o_strtol(t, &e2, base); int n2 = *o_errno();
    if (x != y || e1 != e2 || n1 != n2) { snprintf(a, 80, "%ld to %d errno %d", y, (int)(e2 - t), n2); snprintf(b, 80, "%ld to %d errno %d (base %d)", x, (int)(e1 - t), n1, base); bad("strtol", t, a, b); }
    errno = 0; unsigned long v = strtoul(t, &e1, base); n1 = errno; *o_errno() = 0; unsigned long w = o_strtoul(t, &e2, base); n2 = *o_errno();
    if (v != w || e1 != e2 || n1 != n2) { snprintf(a, 80, "%lu to %d errno %d", w, (int)(e2 - t), n2); snprintf(b, 80, "%lu to %d errno %d (base %d)", v, (int)(e1 - t), n1, base); bad("strtoul", t, a, b); }
    if (atoi(t) != o_atoi(t)) bad("atoi", t, "otherwise", "so");
    checks += 3;
}
static void wholes(long count) {
    static const char *t[] = { "", "-", "+", " ", "0", "-0", "0x", "0xg", "0x1F", "-0x1F", "08", "010", "z", "Zz", "9223372036854775807", "9223372036854775808", "-9223372036854775808", "-9223372036854775809", "18446744073709551615", "18446744073709551616", "-18446744073709551615", "-18446744073709551616", "999999999999999999", "9999999999999999999", "99999999999999999999999", "000000000000000000000000000000000012", "\t\n\v\f\r -12x", "- 12", "+-12", "7fffffffffffffff", "8000000000000000", "ffffffffffffffff", "10000000000000000", "1777777777777777777777", "2000000000000000000000", "3w5e11264sgsf", "3w5e11264sgsg", "12 34", "1.5", "4711" };
    for (unsigned i = 0; i < sizeof t / sizeof *t; i++) for (int base = 0; base <= 36; base++) if (base != 1) whole(t[i], base);
    char s[90];
    for (long i = 0; i < count; i++) {
        int at = 0, base = below(3) ? 10 : 2 + below(35), n = below(24);
        while (below(5) == 0 && at < 5) s[at++] = ' ';
        if (below(3) == 0) s[at++] = below(2) ? '-' : '+';
        for (int k = 0; k < n; k++) { int d = below(base); s[at++] = d < 10 ? '0' + d : (below(2) ? 'a' : 'A') + d - 10; }
        if (below(2)) s[at++] = " x.9/:"[below(6)];
        s[at] = 0; whole(s, base);
    }
}
// (Each argument is reckoned twice: no rnd() among them.)
#define SAME(...) do { char p[2600], q[2600]; memset(p, 'x', 64); memset(q, 'x', 64); size_t room = below(20) ? sizeof p : below(24); int m = snprintf(p, room, __VA_ARGS__), k = o_snprintf(q, room, __VA_ARGS__); checks++; if (m != k || (room && strcmp(p, q))) { q[300] = p[300] = 0; char what[90]; snprintf(what, 90, "snprintf %s ", f); bad(what, room < 30 ? "in a small room" : "", p, q); } } while (0)
static void printed(long count) {
    static const char *flag[] = { "", "", "", "", "-", "0", "+", " ", "#", "-+", "0+", " 0", "#0", "-#" };
    char f[60];
    for (long i = 0; i < count; i++) {
        char w[12] = "", p[12] = ""; const char *g = flag[below(14)];
        if (below(3) == 0) sprintf(w, "%d", below(30));
        if (below(3) == 0) sprintf(p, ".%d", below(24));
        u64 v = rnd() >> below(64);
        if (below(2)) v = -v;
        snprintf(f, sizeof f, "%%%s%s%s%c", g, w, p, "diuxXo"[below(6)]); SAME(f, (int)v);
        snprintf(f, sizeof f, "<%%%s%s%s%s%c>", g, w, p, below(2) ? "l" : "z", "diuxXo"[below(6)]); SAME(f, (long)v);
        snprintf(f, sizeof f, "%%%s%s%s%c", g, w, p, "diuxXo"[below(6)]); SAME(f, (int)v);
        if (i % 4 == 0) { snprintf(f, sizeof f, "a%%%shh%c b%%h%c%%%%", w, "diuxXo"[below(6)], "diuxXo"[below(6)]); SAME(f, (int)v, (int)(v >> 7)); }
        if (i % 4 == 1) { char s[64]; int n = below(60); for (int k = 0; k < n; k++) s[k] = 'a' + k % 26; s[n] = 0; snprintf(f, sizeof f, "[%%%s%s%ss]%%c%%p", below(2) ? "-" : "", w, p); int c = 33 + below(90); SAME(f, s, c, (void *)v); }
        { static const char text[] = "a text of some length, no less"; int width = (int)below(41) - 20, some_digits = (int)below(30) - 5, c = below(2) ? 'q' : 'z'; const char *t = text + below(20); double x = (double)below(100000) / 8;
          SAME((strcpy(f, "%*d|%.*s|%-*s|"), f), width, (int)v, some_digits, t, width, t); SAME((strcpy(f, "%.*s"), f), some_digits, t); SAME((strcpy(f, "%0*.*f%c%s"), f), width, some_digits, x, c, t); SAME((strcpy(f, "%d %d %d %d %d %d %s %.*g %d"), f), 1, (int)v, 3, 4, (int)(v >> 9), 6, t, some_digits, x, 7);
          SAME((strcpy(f, "%*.*d %*a %d"), f), width, some_digits, (int)v, width, x, 9); SAME((strcpy(f, "%2$s %1$d %2$.3s"), f), (int)v, t); SAME((strcpy(f, "%2$*1$d|%3$s"), f), width, (int)v, t); SAME((strcpy(f, "%g %g %g %g %g %g %g %g %g %d %s"), f), x, 2.5, 3.5, 4.5, 5.5, 6.5, x, 8.5, 9.5, (int)v, t); SAME((strcpy(f, "%*s%*c%%%5%"), f), width, t, width, c); }
        double d = some();
        if (below(4) == 0) d = -d;
        if (below(3) == 0) sprintf(p, ".%d", below(20));
        snprintf(f, sizeof f, "%%%s%s%s%c", g, w, p, "eEfFgG"[below(6)]); SAME(f, d);
        SAME((strcpy(f, "%.17g"), f), d); SAME((strcpy(f, "%g"), f), d); SAME((strcpy(f, "%.16g %.15g"), f), d, d); SAME((strcpy(f, "%.2f"), f), d);
        snprintf(f, sizeof f, "%%.%d%c", below(18), "efg"[below(3)]); SAME(f, (double)(float)d); SAME(f, d);
        // a decimal that ends in 5 right where the precision ends
        int cut = below(9); snprintf(f, sizeof f, "%%.%df", cut); double five = (2.0 * below(1u << 24) + 1) / (double)(2ull << cut); SAME(f, five); snprintf(f, sizeof f, "%%.%dg", cut + 1); five = (double)((u64)below(1u << 30) * 10 + 5); SAME(f, five);
        long double l = (long double)d * (1 + 0x1p-60L * below(16)); snprintf(f, sizeof f, "%%%s%s%sL%c", g, w, p, "eEfFgG"[below(6)]); SAME(f, l);
    }
    static const double ends[] = { 0.0, -0.0, 5e-324, 2.2250738585072014e-308, 2.2250738585072009e-308, 1.7976931348623157e308, 1e22, 1e23, 9.5, 99.5, 999999.5, 9999995, 0.00001, 0.0001, 0.000099999999, 1e15, 1e16, 1e17, 1e18, 9.2e18, 1.8446744073709552e19, 0.5, 1.5, 2.5, 0.05, 0.25, 1e-5, 123456, 1234567, 1e5, 1e6, 9.9999995, 0.1, INFINITY, -INFINITY, NAN };
    for (unsigned i = 0; i < sizeof ends / sizeof *ends; i++) for (int c = 0; c < 6; c++) for (int p = 0; p < 30; p++) for (int g = 0; g < 14; g++) { snprintf(f, sizeof f, "%%%s%s.%d%c", flag[g], p & 1 ? "20" : "", p, "eEfFgG"[c]); SAME(f, ends[i]); }
    for (int e = -1074; e < 1024; e++) for (int p = 0; p < 20; p += 1 + (p > 3) * 4) { snprintf(f, sizeof f, "%%.%de", p); SAME(f, ldexp(1, e)); SAME(f, nextafter(ldexp(1, e), 0)); snprintf(f, sizeof f, "%%.%dg", p); SAME(f, ldexp(1, e)); }
    for (int e = -323; e < 309; e++) for (int p = 0; p < 20; p++) { char t[20]; sprintf(t, "1e%d", e); double d = strtod(t, 0); snprintf(f, sizeof f, "%%.%dg", p); SAME(f, d); SAME(f, nextafter(d, 0)); SAME(f, nextafter(d, INFINITY)); snprintf(f, sizeof f, "%%.%de", p); SAME(f, d * 9.5); }
}
// Long doubles beyond double's range, to their last digit (below 1 always a 5,
// so one place before it is a middle), beside powers of ten, and where the
// precision ends at the first digit.
static void vast(long count) {
    static char x[24000], y[24000]; char f[30], t[40];
    for (long i = 0; i < count; i++) {
        long double d = ldexpl(rnd() | 1ul << 63, below(2) ? (int)below(15300) + 961 : -(int)below(15370) - 1138);
        if (below(3) == 0) { sprintf(t, "%s1e%d", below(2) ? "0." : "", below(2) ? (int)below(4600) + 320 : -(int)below(4600) - 330); d = strtold(t, 0); if (below(3)) d = nextafterl(d, below(2) ? 0 : INFINITY); }
        int n = snprintf(x, sizeof x, "%.11700Le", d), place = atoi(strchr(x, 'e') + 1), digits = strchr(x, 'e') - x - 1; (void)n;
        while (x[digits] == '0') digits--;
        for (int k = 0; k < 6; k++) {
            int c = below(3), precision = below(5) ? digits - 4 + (int)below(6) : (int)below(40); if (precision < 0) precision = 0;
            if (c == 1) precision = below(3) ? precision : -place - 3 + (int)below(6) + (below(2) ? digits : 0); // (%f: the places behind the point)
            if (precision < 0) precision = below(9);
            if (precision > 20000) precision = 20000;
            sprintf(f, "<%%%s%s.*L%c>", (const char *[]){ "", "#", "-", "0", "+" }[below(5)], below(4) ? "" : "7000", "efgEFG"[c + (below(2) ? 3 : 0)]);
            size_t room = below(8) ? sizeof x : below(5000); x[0] = y[0] = 0; int m = snprintf(x, room, f, precision, d), o = o_snprintf(y, room, f, precision, d); checks++;
            if (m != o || (room && strcmp(x, y))) { int at = 0; while (x[at] && x[at] == y[at]) at++; at = at > 30 ? at - 30 : 0; snprintf(t, 40, "%La, %d", d, precision); x[at + 80] = y[at + 80] = 0; bad(f, t, y + at, x + at); }
        }
    }
}
// Any pattern: conversions with any flags, widths, precisions and sizes and
// text between them, the arguments in a va_list written by hand (in the
// registers' areas, on the stack, long doubles aligned), texts without an
// end where a precision bounds them, right before a page nobody may read.
struct list { unsigned whole, real; void *stack, *area; };
static unsigned long area[22], stack[64]; static int inWhole, inReal, onStack; static char *border;
static void pass(unsigned long w) { if (inWhole < 6) area[inWhole++] = w; else stack[onStack++] = w; }
static void passReal(double d) { unsigned long w; memcpy(&w, &d, 8); if (inReal < 8) area[6 + 2 * inReal++] = w; else stack[onStack++] = w; }
static void passLong(long double d) { onStack += onStack & 1; memset(stack + onStack, 0, 16); memcpy(stack + onStack, &d, 10); onStack += 2; }
static unsigned long whole64(void) { int k = below(64); switch (below(5)) { case 0: return below(100); case 1: return -(long)below(100); case 2: return rnd() >> k; case 3: return 1ul << k; default: return (1ul << k) - 1; } }
static double real64(void) { switch (below(6)) { case 0: return below(1000) / 8.0; case 1: { unsigned long w = rnd(); double d; memcpy(&d, &w, 8); return d; } case 2: return 0.0; case 3: return -(double)below(100000) / 1000; case 4: return below(3) ? INFINITY : -0.0; default: return (double)rnd(); } }
static void patterns(long count) {
    static const char *sizes[] = { "hh", "h", "", "l", "ll", "z", "j", "t", "q" }, *texts[] = { "", "x", "some text", "a longer text that has more than thirty two bytes in it", 0 };
    static char x[8000], y[8000]; static long stored[8]; long first[8];
    border = mmap(0, 8192, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0); munmap(border + 4096, 4096); memset(border, 'q', 4096); border += 4096;
    for (long i = 0; i < count; i++) {
        char t[400], *p = t; int stores = 0, conversions = 1 + below(5);
        inWhole = below(2) ? below(6) : 0; inReal = below(3) ? 0 : below(9); onStack = 0;
        struct list a = { inWhole * 8, 48 + inReal * 16, stack, area }, b = a;
        while (conversions--) {
            for (int k = below(4); k; k--) *p++ = below(9) ? 'a' + below(26) : 128 + below(100);
            *p++ = '%'; if (below(12) == 0) { *p++ = '%'; continue; }
            if (below(20) == 0 && stores < 8) { p += sprintf(p, "%sn", sizes[below(6)]); pass((unsigned long)&stored[stores++]); continue; }
            for (int k = below(4); k; k--) *p++ = "-+ #0"[below(5)];
            int precision = -1; unsigned long high = rnd() << 32; // (an int's upper half is anything)
            if (below(3) == 0) { if (below(4) == 0) { *p++ = '*'; pass((unsigned)((int)below(60) - 30) | high); } else p += sprintf(p, "%d", (int)below(40) + 1); }
            if (below(3) == 0) { *p++ = '.'; int how = below(24); precision = how < 6 ? (int)below(40) - 8 : how < 9 ? 0 : (int)below(40); if (how < 6) { *p++ = '*'; pass((unsigned)precision | high); } else if (how >= 9) p += sprintf(p, "%d", precision); }
            switch (below(9)) {
            case 0: case 1: case 2: p += sprintf(p, "%s%c", sizes[below(9)], "diuxXo"[below(6)]); pass(whole64()); break;
            case 3: *p++ = 'c'; pass(whole64()); break;
            case 4: case 5: *p++ = 's'; pass((unsigned long)(precision >= 0 && below(2) ? border - precision : texts[below(5)])); break;
            case 6: *p++ = 'p'; pass(below(5) ? whole64() : 0); break;
            case 7: *p++ = "fFeEgGaA"[below(8)]; passReal(real64()); break;
            case 8: *p++ = 'L'; if (below(4)) { *p++ = "fFeEgG"[below(6)]; passLong(below(3) ? real64() : below(2) ? (long double)rnd() / 3 : ldexpl(rnd(), (int)below(32900) - 16500)); } else { *p++ = "aA"[below(2)]; passLong(ldexpl(rnd(), (int)below(32900) - 16500)); } break;
            }
        }
        *p = 0; size_t size = below(4) ? sizeof x : below(60); memset(x, '?', 100); memset(y, '?', 100);
        memset(stored, 85, sizeof stored); int n1 = vsnprintf(x, size, t, *(va_list *)&a); memcpy(first, stored, sizeof first);
        memset(stored, 85, sizeof stored); int n2 = o_vsnprintf(y, size, t, *(va_list *)&b); checks++;
        if (n1 != n2 || memcmp(x, y, size ? strnlen(x, size) + 1 : 1) || memcmp(first, stored, sizeof first) || a.whole != b.whole || a.real != b.real || a.stack != b.stack) { y[400] = x[400] = 0; bad("vsnprintf", t, y, x); }
    }
}
// scanf's: texts of numbers and half numbers read with any patterns, by the
// names C99's and C23's headers give the function.
static int (*scan[2])(const char *, const char *, ...), (*o_scan[2])(const char *, const char *, ...);
static void scans(long count) {
    static const char *parts[] = { "12", "-7", "+0x1f", "0x", "0b11", "077", "3.5", "-2.5e3", "1e", "1e+", "inf", "nan", "infinit", ".5", ".", "abc", "a b", " ", "\t", "\n", "%", "99999999999999999999", "-99999999999999999999", "0x1.8p3", "1.5.5", "--3", "08", "]", "x", "1,2", ",", "NAN(1)", "infinity", "-", "0x.8", "2147483648" };
    static const char *kinds[] = { "d", "i", "u", "x", "o", "hd", "hhd", "ld", "lld", "zu", "jd", "li", "hx", "p", "f", "lf", "g", "le", "a", "Lf", "s", "s", "c", "c", "[0-9a-f]", "[^,]", "[]x]", "n", "d", "i" };
    static char x[4][300], y[4][300];
    for (long i = 0; i < count; i++) {
        char t[200] = "", p[200], *q = p; int which = below(2);
        for (int k = 1 + below(6); k; k--) strcat(t, parts[below(36)]);
        for (int k = 1 + below(4); k; k--) { if (below(3) == 0) *q++ = " ,x1"[below(4)]; *q++ = '%'; if (below(8) == 0) *q++ = '*'; if (below(3) == 0) q += sprintf(q, "%d", (int)below(8) + 1); q += sprintf(q, "%s", kinds[below(30)]); }
        memset(x, 51, sizeof x); memset(y, 51, sizeof y); checks++;
        int n1 = scan[which](t, p, x[0], x[1], x[2], x[3]), n2 = o_scan[which](t, p, y[0], y[1], y[2], y[3]);
        if (n1 != n2 || memcmp(x, y, sizeof x)) { char u[500], o[20], g[20]; snprintf(u, 500, "%s\", \"%s", t, p); snprintf(o, 20, "%d", n2); snprintf(g, 20, "%d", n1); bad("sscanf", u, o, g); }
    }
}
static void when(long at) {
    struct tm a, b; memset(&a, 0, sizeof a); memset(&b, 0, sizeof b);
    struct tm *x = gmtime_r(&at, &a), *y = o_gmtime_r(&at, &b); checks++;
    char t[30], p[99] = "nothing", q[99] = "nothing"; snprintf(t, 30, "%ld", at);
    if (x) snprintf(p, 99, "%d-%d-%d %d:%d:%d, %d %d %d %ld", a.tm_year, a.tm_mon, a.tm_mday, a.tm_hour, a.tm_min, a.tm_sec, a.tm_wday, a.tm_yday, a.tm_isdst, a.tm_gmtoff);
    if (y) snprintf(q, 99, "%d-%d-%d %d:%d:%d, %d %d %d %ld", b.tm_year, b.tm_mon, b.tm_mday, b.tm_hour, b.tm_min, b.tm_sec, b.tm_wday, b.tm_yday, b.tm_isdst, b.tm_gmtoff);
    if (strcmp(p, q)) bad("gmtime_r", t, p, q);
}
static void times(long count) {
    for (long d = -800000; d < 800000; d++) when(d * 86400 + (d & 1 ? 0 : 86399));
    for (long i = 0; i < count; i++) when((long)rnd() >> below(60));
    static const long ends[] = { -67768040609740800, 67768036191676799, -62167219200, -62162035200, 0, 951782400, 4107542400, 13569465600 };
    for (unsigned i = 0; i < sizeof ends / sizeof *ends; i++) for (long d = -100000; d <= 100000; d += 1 + (d < -3 || d > 3) * 996) when(ends[i] + d);
}
// The same calls on a stream of each library, each into a file of its own:
// the answers, what the files hold after every flush, and at the end.
struct streams {
    FILE *(*open)(const char *, const char *); int (*close)(FILE *), (*flush)(FILE *), (*c)(int, FILE *), (*cu)(int, FILE *), (*s)(const char *, FILE *), (*su)(const char *, FILE *);
    size_t (*w)(const void *, size_t, size_t, FILE *), (*r)(void *, size_t, size_t, FILE *); int (*p)(FILE *, const char *, ...), (*seek)(FILE *, long, int), (*set)(FILE *, char *, int, size_t); long (*tell)(FILE *);
};
static void *need(void *l, const char *name) { void *f = dlsym(l, name); if (!f) { printf("FAIL %s is missing\n", name); exit(1); } return f; }
static struct streams streamsOf(void *l) {
    struct streams t = { need(l, "fopen"), need(l, "fclose"), need(l, "fflush"), need(l, "fputc"), need(l, "putc_unlocked"), need(l, "fputs"), need(l, "fputs_unlocked"), need(l, "fwrite"), need(l, "fread"), need(l, "fprintf"), need(l, "fseek"), need(l, "setvbuf"), need(l, "ftell") };
    return t;
}
static long held(int fd, char *to, size_t most) { return pread(fd, to, most, 0); }
static void stream(struct streams *a, struct streams *b, const char *pathA, const char *pathB) {
    static const char *modes[] = { "w", "w+", "a", "a+", "r+", "r" };
    static char text[9001], x[200000], y[200000], own[2][9000];
    for (int i = 0; i < 9000; i++) text[i] = 'a' + i % 26;
    const char *mode = modes[below(6)]; char what[99], p[60], q[60];
    FILE *f = a->open(pathA, mode), *g = b->open(pathB, mode); int fd = open(pathA, O_RDONLY), gd = open(pathB, O_RDONLY);
    if (!f || !g || fd < 0 || gd < 0) { printf("FAIL no stream\n"); exit(1); }
    int kind = below(5), size = 1 + below(9000);
    if (kind < 4) { static const int ways[] = { _IOFBF, _IOLBF, _IONBF, _IOFBF }; a->set(f, kind == 3 ? 0 : own[0], ways[kind], size); b->set(g, kind == 3 ? 0 : own[1], ways[kind], size); }
    long total = 0;
    for (int step = 0; step < 60 && total < 150000; step++) {
        long u = 0, w = 0; int does = below(12), n = below(8) ? below(40) : below(9000), c = below(5) ? 'A' + below(26) : below(2) ? 10 : 255; const char *line = text + 9000 - n;
        snprintf(what, 99, "%s, buffering %d %d, step %d", mode, kind, size, step);
        switch (does) {
        case 0: case 1: u = a->c(c, f); w = b->c(c, g); break;
        case 2: u = a->cu(c, f); w = b->cu(c, g); break;
        case 3: case 4: u = a->s(line, f) >= 0; w = b->s(line, g) >= 0; break;
        case 5: u = a->su(line, f) >= 0; w = b->su(line, g) >= 0; break;
        case 6: case 7: u = a->w(text, 1 + n % 3, n / 3, f); w = b->w(text, 1 + n % 3, n / 3, g); break;
        case 8: u = a->p(f, "%d %s\n%5c", step, line, c); w = b->p(g, "%d %s\n%5c", step, line, c); break;
        case 9: u = a->flush(f); w = b->flush(g); { long h = held(fd, x, sizeof x), i = held(gd, y, sizeof y); if (h != i || memcmp(x, y, h > 0 ? h : 0)) { snprintf(p, 60, "%ld bytes", h); snprintf(q, 60, "%ld bytes", i); bad("a stream's file", what, p, q); } } break;
        case 10: if (below(3) == 0) { u = a->seek(f, n, SEEK_SET); w = b->seek(g, n, SEEK_SET); } break;
        case 11: if (below(3) == 0 && *mode != 'w' && *mode != 'a') { a->seek(f, 0, SEEK_CUR); b->seek(g, 0, SEEK_CUR); u = a->r(x, 1, n, f); w = b->r(y, 1, n, g); if (u == w && memcmp(x, y, u)) w = -1; a->seek(f, 0, SEEK_CUR); b->seek(g, 0, SEEK_CUR); } break;
        }
        total += n; checks++;
        if (u == w) { u = a->tell(f); w = b->tell(g); does += 100; }
        if (u != w) { snprintf(p, 60, "%d: %ld", does, u); snprintf(q, 60, "%d: %ld", does, w); bad("a stream", what, p, q); break; }
    }
    long u = a->close(f), w = b->close(g), h = held(fd, x, sizeof x), i = held(gd, y, sizeof y); checks++;
    if (u != w || h != i || memcmp(x, y, h > 0 ? h : 0)) { snprintf(p, 60, "%ld, %ld bytes", u, h); snprintf(q, 60, "%ld, %ld bytes", w, i); bad("a closed stream's file", what, p, q); }
    close(fd); close(gd);
}
// The streams in memory (open_memstream): the same calls on both, the text and
// its size after each flush and at the close. (No seek past the end: there
// glibc's size is the position, POSIX's the smaller of the two, as here.)
struct memory { FILE *(*open)(char **, size_t *); int (*close)(FILE *), (*flush)(FILE *), (*put)(int, FILE *), (*puts)(const char *, FILE *), (*print)(FILE *, const char *, ...), (*seek)(FILE *, long, int); size_t (*write)(const void *, size_t, size_t, FILE *); long (*tell)(FILE *); };
static struct memory memoryOf(void *l) {
    struct memory m; m.open = dlsym(l, "open_memstream"); m.close = dlsym(l, "fclose"); m.flush = dlsym(l, "fflush"); m.put = dlsym(l, "fputc"); m.puts = dlsym(l, "fputs"); m.print = dlsym(l, "fprintf"); m.seek = dlsym(l, "fseek"); m.write = dlsym(l, "fwrite"); m.tell = dlsym(l, "ftell");
    return m;
}
static void memories(void *l, long count) {
    struct memory a = memoryOf(l), b = memoryOf(RTLD_DEFAULT); static char text[9001]; char p[60], q[60];
    for (int i = 0; i < 9000; i++) text[i] = 'a' + i % 26;
    for (long i = 0; i < count; i++) {
        char *x = 0, *y = 0; size_t m = 0, n = 0; FILE *f = a.open(&x, &m), *g = b.open(&y, &n); const char *what = "closed";
        if (!f || !g) { bad("open_memstream", "", f ? "open" : "NULL", g ? "open" : "NULL"); return; }
        for (int k = below(30); k; k--) {
            int c = 'A' + below(26); size_t some = below(8) ? below(50) : below(9000); const char *t = text + 9000 - some; long u = 0, w = 0, to;
            switch (below(7)) {
            case 0: case 1: what = "fputc"; u = a.put(c, f); w = b.put(c, g); break;
            case 2: what = "fputs"; u = a.puts(t, f) >= 0; w = b.puts(t, g) >= 0; break;
            case 3: what = "fwrite"; u = a.write(t, 1, some, f); w = b.write(t, 1, some, g); break;
            case 4: what = "fprintf"; u = a.print(f, "%d-%s|", k, t); w = b.print(g, "%d-%s|", k, t); break;
            case 5: what = "fflush"; u = a.flush(f); w = b.flush(g); if (m != n || memcmp(x, y, n + 1)) w = -77; break;
            case 6: what = "fseek"; to = below(60); if (to > b.tell(g)) to = b.tell(g); u = a.seek(f, to, SEEK_SET); w = b.seek(g, to, SEEK_SET); break;
            }
            checks++;
            if (u != w || a.tell(f) != b.tell(g)) { snprintf(p, 60, "%ld at %ld", u, a.tell(f)); snprintf(q, 60, "%ld at %ld", w, b.tell(g)); bad("a stream in memory", what, p, q); break; }
        }
        a.close(f); b.close(g); checks++;
        if (m != n || memcmp(x, y, n + 1)) { snprintf(p, 60, "%zu bytes", m); snprintf(q, 60, "%zu bytes", n); bad("a stream in memory", what, p, q); }
        o_free(x); free(y);
    }
}
static void streams(void *l, long count) {
    struct streams a = streamsOf(l), b = streamsOf(RTLD_DEFAULT); char p[200], q[200]; const char *dir = getenv("TMPDIR");
    snprintf(p, 200, "%s/text.XXXXXX", dir ? dir : "/tmp"); strcpy(q, p);
    int fd = mkstemp(p), gd = mkstemp(q); if (fd < 0 || gd < 0) { printf("FAIL no file\n"); exit(1); }
    close(fd); close(gd);
    for (long i = 0; i < count; i++) stream(&a, &b, p, q);
    unlink(p); unlink(q);
}
int main(int n, char **v) {
    if (n < 2) return 2;
    void *l = dlopen(v[1], RTLD_NOW | RTLD_LOCAL);
    if (!l) { printf("%s\n", dlerror()); return 2; }
    o_free = dlsym(l, "free"); o_strtod = dlsym(l, "strtod"); o_strtof = dlsym(l, "strtof"); o_strtol = dlsym(l, "strtol"); o_strtoul = dlsym(l, "strtoul"); o_atoi = dlsym(l, "atoi"); o_snprintf = dlsym(l, "snprintf"); o_errno = dlsym(l, "__errno_location");
    for (int i = 0; i < 2; i++) { const char *name = i ? "__isoc23_sscanf" : "__isoc99_sscanf"; o_scan[i] = dlsym(l, name); scan[i] = dlsym(RTLD_DEFAULT, name); if (!scan[i]) scan[i] = scan[0]; }
    o_vsnprintf = dlsym(l, "vsnprintf"); o_sscanf = dlsym(l, "sscanf"); o_gmtime_r = dlsym(l, "gmtime_r");
    long count = n > 2 ? atol(v[2]) : 100000;
    if (n > 3) state ^= strtoull(v[3], 0, 0) * 0x9E3779B97F4A7C15ull;
    numbers(count); wholes(count); printed(count); vast(count / 200); patterns(count); scans(count); times(count); streams(l, count / 40); memories(l, count / 40);
    if (wrong) { printf("FAIL numbers and text: %lu of %lu checks\n", wrong, checks); return 1; }
    printf("ok   numbers and text: %lu checks as glibc's\n", checks);
    return 0;
}
