// The runtime's parts beside each other: threads that sort, normalize, map
// case, collate, find breaks, print and read numbers, look into the
// environment and the time zone and keep containers of the C++ library,
// all on one process's memory (mlxlibc's malloc, and std's heap, where
// std.unicode's is); and children of fork made meanwhile, each of which
// does all of it itself, whatever the other threads were in the middle of,
// and ends by _exit, by exit or in another program.
//   seams [SECONDS [THREADS [WHAT]]]     (WHAT: letters of `one` below)
#include <algorithm>
#include <map>
#include <memory>
#include <string>
#include <unordered_map>
#include <vector>
#include <locale.h>
#include <math.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#include <unicode/ucol.h>
#include <unicode/unorm2.h>
#include <unicode/ustring.h>
#include <unicode/ubrk.h>
#include <unicode/utext.h>

static void bad(const char* what, long a, long b) { char t[200]; int n = snprintf(t, sizeof t, "wrong: %s (%ld, %ld) in %d\n", what, a, b, (int)getpid()); if (write(2, t, n)) { } _exit(1); }
static volatile bool stop;
static UCollator* common;
static const char* parts = "qnucpetbmsg";

struct Random { uint64_t s; uint64_t operator()() { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s; } };

struct Wide { long key; __attribute__((aligned(16))) char rest[32]; };
static int byKey(const void* a, const void* b) {
    // (A comparison that allocates, as a program's may.)
    char* p = (char*)malloc(24); p[0] = 1; free(p);
    long x = ((const Wide*)a)->key, y = ((const Wide*)b)->key; return x < y ? -1 : x > y;
}
static void sorts(Random& r) {
    size_t n = r() % 300; std::vector<Wide> v(n); long sum = 0;
    for (auto& w : v) { w.key = r() % 1000; memset(w.rest, w.key & 127, 32); sum += w.key; }
    qsort(v.data(), n, sizeof(Wide), byKey);
    for (size_t i = 0; i < n; i++) { sum -= v[i].key; if (i && v[i - 1].key > v[i].key) bad("qsort", n, i); if (v[i].rest[31] != (char)(v[i].key & 127)) bad("qsort's elements", n, i); }
    if (sum) bad("qsort lost", n, sum);
    std::vector<std::string> names; for (size_t i = 0; i < n; i++) names.push_back(std::to_string(r() % 100000));
    std::stable_sort(names.begin(), names.end(), [](const std::string& a, const std::string& b) { return a.size() < b.size(); });
    for (size_t i = 1; i < n; i++) if (names[i - 1].size() > names[i].size()) bad("stable_sort", n, i);
}
static int text(Random& r, UChar* into, int most) {
    static const UChar some[] = { 'a', 'Z', ' ', 0xe4, 0x301, 0x308, 0xdf, 0x130, 0x3c3, 0xac00, 0x4e2d, 0x41, 0x327 };
    int n = r() % most; for (int i = 0; i < n; i++) into[i] = some[r() % 13];
    into[n] = 0; return n;
}
static void normalizes(Random& r) {
    UErrorCode e = U_ZERO_ERROR; const UNormalizer2* nfc = unorm2_getNFCInstance(&e); const UNormalizer2* nfd = unorm2_getNFDInstance(&e);
    UChar a[400], b[1600], c[1600], d[1600]; int n = text(r, a, 390);
    int bn = unorm2_normalize(nfd, a, n, b, 1600, &e), cn = unorm2_normalize(nfc, b, bn, c, 1600, &e), dn = unorm2_normalize(nfc, a, n, d, 1600, &e);
    if (U_FAILURE(e) || cn != dn || memcmp(c, d, cn * 2)) bad("normalize", n, e);
}
static void cases(Random& r) {
    UErrorCode e = U_ZERO_ERROR; UChar a[400], b[1300], c[1300]; int n = text(r, a, 390);
    int bn = u_strToUpper(b, 1300, a, n, "de", &e); int cn = u_strToLower(c, 1300, b, bn, "tr", &e); int back = u_strFoldCase(b, 1300, c, cn, U_FOLD_CASE_DEFAULT, &e);
    if (U_FAILURE(e) || bn < n || back < cn) bad("case", n, e);
}
static void collates(Random& r) {
    UChar a[60], b[60]; int an = text(r, a, 50), bn = text(r, b, 50);
    int one = ucol_strcoll(common, a, an, b, bn), two = ucol_strcoll(common, b, bn, a, an); if (one != -two) bad("strcoll", one, two);
    uint8_t ka[600], kb[600]; ucol_getSortKey(common, a, an, ka, 600); ucol_getSortKey(common, b, bn, kb, 600);
    int by = strcmp((char*)ka, (char*)kb); if ((by < 0) != (one < 0) || (by > 0) != (one > 0)) bad("sort keys", one, by);
}
// (Not in a child: the lock around the opened locales is std.unicode's own,
// which fork does not know, as it does not know ICU's.)
static void opens(Random& r) {
    UErrorCode e = U_ZERO_ERROR; static const char* const all[] = { "de", "sv", "de@collation=phonebook", "ja", "es" }; UCollator* c = ucol_open(all[r() % 5], &e); if (U_FAILURE(e)) bad("ucol_open", e, 0); ucol_close(c);
}
static void prints(Random& r) {
    double x = ldexp((double)(int64_t)r(), (int)(r() % 200) - 100); char t[100]; snprintf(t, sizeof t, "%.17g", x); if (strtod(t, 0) != x) bad("strtod", 0, 0);
    long k = (long)r(); snprintf(t, sizeof t, "%ld", k); if (strtol(t, 0, 10) != k) bad("strtol", k, 0);
    char* m; size_t s; FILE* f = open_memstream(&m, &s); fprintf(f, "%s|%d", t, 7); fclose(f); if (strncmp(m, t, strlen(t))) bad("open_memstream", s, 0); free(m);
    FILE* z = fopen("/dev/null", "w"); if (!z) bad("fopen", 0, 0); fputs(t, z); fclose(z);
}
static void environment(Random& r) {
    char name[16], value[16]; int i = r() % 40; snprintf(name, sizeof name, "SEAM%d", i); snprintf(value, sizeof value, "%d", i); setenv(name, value, 1);
    const char* path = getenv("PATH"); if (!path) bad("getenv", 0, 0); if (r() % 8 == 0) unsetenv("SEAM1");
}
static void times(Random& r) { time_t t = r() % 4000000000u; struct tm m; localtime_r(&t, &m); if (r() % 16 == 0) tzset(); if (mktime(&m) != t) bad("mktime", t, 0); random(); }
static void breaks(Random& r) {
    UErrorCode e = U_ZERO_ERROR; UChar a[300]; int n = text(r, a, 290); UBreakIterator* b = ubrk_open(UBRK_CHARACTER, "en", a, n, &e); if (U_FAILURE(e)) bad("ubrk_open", e, 0);
    int last = 0; for (int p = ubrk_first(b); p != UBRK_DONE; p = ubrk_next(b)) last = p; if (last != n) bad("breaks", last, n); ubrk_close(b);
}
static void maps(Random& r) {
    std::map<std::string, std::unique_ptr<int>> m; std::unordered_map<int, std::string> u; int n = r() % 200;
    for (int i = 0; i < n; i++) { int k = r() % 500; m[std::to_string(k)] = std::make_unique<int>(k); u[k] = std::string(k % 60, 'x'); }
    if (m.size() != u.size()) bad("maps", m.size(), u.size()); for (auto& p : m) if (std::to_string(*p.second) != p.first || u[*p.second].size() != size_t(*p.second % 60)) bad("map", *p.second, 0);
}
static void maths(Random& r) { double x = (r() >> 12) * 0x1p-52 * 20; if (fabs(log(exp(x)) - x) > 1e-14 * (1 + x)) bad("exp and log", 0, 0); if (fabs(sin(x) * sin(x) + cos(x) * cos(x) - 1) > 1e-15) bad("sin and cos", 0, 0); }

static void one(Random& r, bool child) {
    switch (parts[r() % strlen(parts)]) {
    case 'q': sorts(r); break; case 'n': normalizes(r); break; case 'u': cases(r); break; case 'c': collates(r); break; case 'p': prints(r); break;
    case 'e': environment(r); break; case 't': times(r); break; case 'b': breaks(r); break; case 'm': maps(r); break; case 'g': maths(r); break;
    case 's': if (!child) opens(r); break;
    }
}
static void* work(void* n) { Random r { (uintptr_t)n * 0x9E3779B97F4A7C15u + 1 }; while (!stop) one(r, false); return 0; }

int main(int c, char** v) {
    int seconds = c > 1 ? atoi(v[1]) : 5, threads = c > 2 ? atoi(v[2]) : 6; if (c > 3) parts = v[3];
    UErrorCode e = U_ZERO_ERROR; common = ucol_open("de", &e); if (U_FAILURE(e)) bad("ucol_open", e, 0);
    pthread_t t[64]; for (long i = 0; i < threads; i++) pthread_create(&t[i], 0, work, (void*)(i + 1));
    time_t end = time(0) + seconds; long children = 0, stood = 0;
    while (time(0) < end) {
        pid_t p = children % 3 == 2 ? (pid_t)syscall(57 /* fork */) : fork();
        if (!p) {
            alarm(20); Random r { (uint64_t)children * 77 + 5 }; for (int i = 0; i < 60; i++) one(r, true);
            if (children % 8 == 0) { const char* a[] = { "true", 0 }; execvp("true", (char* const*)a); _exit(3); }
            if (children % 8 == 1) exit(0);
            _exit(0);
        }
        int s = 0; waitpid(p, &s, 0); children++;
        if (WIFSIGNALED(s) && WTERMSIG(s) == SIGALRM) { if (++stood > 2) break; } else if (s) bad("a child", s, children);
    }
    stop = true; for (int i = 0; i < threads; i++) pthread_join(t[i], 0);
    ucol_close(common);
    fprintf(stderr, "%ld children, %ld stood still\n", children, stood); printf("seams: %s\n", stood ? "children stood still" : "right"); return stood != 0;
}
