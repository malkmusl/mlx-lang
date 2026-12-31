// The short ways of std.unicode against the long ones, on random texts:
//
//   - ucol_strcoll (leaves out the shared beginning, walks letters without
//     buffers: std/src/unicode/collation/quick.mlx) against the order of
//     ucol_getSortKey's keys, which are made of the whole text: several
//     locales, every attribute, texts that differ in a letter, a mark, a
//     contraction's second letter, the length; numbers in the digits of
//     five scripts, against their values too; collators of random rules
//     (contractions, prefixes, expansions of any letter), and four
//     threads that need one's table at the same moment;
//   - unorm2_getDecomposition against the quick check, every code point;
//   - unorm2_normalize, isNormalized and quickCheck (piece by piece)
//     against unorm2_normalizeSecondAndAppend to nothing (the whole at
//     once), every form, every room;
//   - u_strToLower, u_strToUpper and u_strFoldCase (as they read) against
//     themselves with rules of their own that do not concern the text (the
//     long way), every code point and random texts; into the text itself;
//   - usearch over a text of 100,000 characters (it filled the call's arena
//     at some 450), and its matches against each place looked at by
//     ucol_strcoll.
//
// Texts end, and rooms, where memory does: a unit read or written behind
// them is a crash.
//
// Prints how many comparisons agreed; exits 1 at the first that does not.
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unicode/ucol.h>
#include <unicode/unorm2.h>
#include <unicode/usearch.h>
#include <unicode/ustring.h>

static uint64_t seed = 88172645463325252ull;
static unsigned next(unsigned below) {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return (unsigned)((seed >> 20) % below);
}

static long agreed;

static void print(const char *name, const UChar *s, int n) {
    printf("%s", name);
    for (int i = 0; i < n; i++) printf(" %04X", s[i]);
    printf("\n");
}

static void fail(const char *what, const UChar *a, int na, const UChar *b, int nb) {
    printf("FAIL %s\n", what);
    print("  a:", a, na);
    print("  b:", b, nb);
    exit(1);
}

// Room for `n` units with nothing behind it: the next page is not there.
// (`which` of four such places, 64 KiB each.)
static UChar *room(int which, int n) {
    static char *places[4];
    if (places[which] == NULL) {
        places[which] = mmap(NULL, 69632, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (places[which] == MAP_FAILED || mprotect(places[which] + 65536, 4096, PROT_NONE) != 0) { printf("FAIL no memory\n"); exit(1); }
    }
    return (UChar *)(places[which] + 65536) - n;
}

static const UChar *atEnd(int which, const UChar *s, int n) { return memcpy(room(which, n), s, sizeof(UChar) * (size_t)n); }

// Letters that marks, contractions, prefixes and tailorings are about.
static const uint32_t FEW[] = {
    'a', 'a', 'b', 'c', 'c', 'h', 'h', 'e', 'i', 'I', 'j', 'l', 'L', 'n', 's', 'z', 'A', 'C', 'H', 'k', 'K', ' ', ' ', '-', '.', '1', '2', '0', '9', '$', 0, 1, 0xAD,
    0xB7, 0xDF, 0xE0, 0xE5, 0xC5, 0xE6, 0xE9, 0xC9, 0xF1, 0xF6, 0xD6, 0xFC, 0x130, 0x131, 0x149, 0x17F, 0x180, 0x1C6,
    0x300, 0x301, 0x302, 0x307, 0x308, 0x30A, 0x30C, 0x323, 0x327, 0x338, 0x345, 0x34F, 0x3A3, 0x3C3, 0x3C2, 0x391, 0x3AC, 0x390,
    0x410, 0x418, 0x419, 0x438, 0x439, 0x5D0, 0x5B8, 0x5BC, 0x627, 0x644, 0x64E, 0x651, 0x653, 0x661,
    0x9A1, 0x9BC, 0x9BE, 0x9C7, 0x9CB, 0xE01, 0xE40, 0xE48, 0xE50, 0xF40, 0xF71, 0xF72, 0xF73, 0xF75, 0xF80, 0xF81, 0xFB2, 0xFB3, 0xFC6,
    0x1100, 0x1161, 0x11A8, 0x1112, 0x1175, 0x11C2, 0xAC00, 0xAC01, 0xD55C, 0xD7A3, 0x1E9E, 0x1E69, 0x1F80, 0x1FB3, 0x1FFC, 0x2009, 0x212B, 0x2126, 0x20D2,
    0x3042, 0x304B, 0x304C, 0x3099, 0x309D, 0x309E, 0x30A2, 0x30AB, 0x30AC, 0x30FC, 0xFF76, 0xFF9E, 0x4E00, 0x4E01, 0x9FA5, 0x3400, 0xF900, 0xFA0E, 0xFB01, 0xFB1D, 0xFDD1, 0xFFFD,
    0x10400, 0x10428, 0x1D15E, 0x1D165, 0x1D16D, 0x1D7CE, 0x1F600, 0x20000, 0x2F800, 0x1E900, 0x1E943,
};

static int put(UChar *s, int n, uint32_t c) {
    if (c < 0x10000) { s[n] = (UChar)c; return n + 1; }
    s[n] = (UChar)(0xD7C0 + (c >> 10));
    s[n + 1] = (UChar)(0xDC00 | (c & 0x3FF));
    return n + 2;
}

static int text(UChar *s, int most, int kind) {
    int count = (int)next((unsigned)most + 1), n = 0;
    for (int i = 0; i < count; i++) {
        unsigned r = next(100);
        if (kind == 0) n = put(s, n, FEW[next(40)]);
        else if (kind == 1 || r < 90) n = put(s, n, FEW[next(sizeof FEW / sizeof *FEW)]);
        else if (r < 97) n = put(s, n, next(0x3000));
        else n = put(s, n, next(100) < 5 ? 0xD800 + next(0x800) : next(0x30000) + 0x20);
    }
    return n;
}

static int sign(int x) { return x < 0 ? -1 : x > 0; }

static UCollator *opened(const char *locale, int attribute, int value, int second, int secondValue) {
    UErrorCode status = U_ZERO_ERROR;
    UCollator *c = ucol_open(locale, &status);
    if (attribute >= 0) ucol_setAttribute(c, (UColAttribute)attribute, (UColAttributeValue)value, &status);
    if (second >= 0) ucol_setAttribute(c, (UColAttribute)second, (UColAttributeValue)secondValue, &status);
    if (U_FAILURE(status)) { printf("FAIL %s: %s\n", locale, u_errorName(status)); exit(1); }
    return c;
}

static void compare(UCollator *c, const char *name, int identical, UChar *a, int na, UChar *b, int nb) {
    static uint8_t ka[20000], kb[20000];
    int la = ucol_getSortKey(c, a, na, ka, sizeof ka), lb = ucol_getSortKey(c, b, nb, kb, sizeof kb);
    int keys = sign(memcmp(ka, kb, (size_t)(la < lb ? la : lb)));
    int direct = ucol_strcoll(c, atEnd(0, a, na), na, atEnd(1, b, nb), nb), turned = ucol_strcoll(c, b, nb, a, na);
    if (direct != -turned) fail("ucol_strcoll turned around", a, na, b, nb);
    // (Texts of one NFD are told apart by the identical level alone.)
    if (keys != direct && !(identical && keys == 0)) {
        printf("%s: strcoll %d, keys %d\n", name, direct, keys);
        fail("ucol_strcoll", a, na, b, nb);
    }
    a[na] = 0;
    b[nb] = 0;
    if (u_strlen(a) == na && u_strlen(b) == nb && ucol_strcoll(c, a, -1, b, -1) != direct) fail("ucol_strcoll of terminated texts", a, na, b, nb);
    agreed++;
}

// Another form of a letter that has several: the primaries stay the same.
static UChar other(UChar c) {
    static const UChar forms[][6] = { { 'a', 'A', 0xE0, 0xE1, 0xC0, 0xE2 }, { 'e', 'E', 0xE9, 0xC9, 0xE8, 0xEA }, { 'o', 'O', 0xF6, 0xF3, 0xF4, 0xD6 } };
    for (int i = 0; i < 3; i++) for (int k = 0; k < 6; k++) if (forms[i][k] == c) return forms[i][next(6)];
    return c;
}

static void collate(const char *locale, int attribute, int value, int second, int secondValue) {
    UCollator *c = opened(locale, attribute, value, second, secondValue);
    static UChar a[400], b[400];
    int identical = value == UCOL_IDENTICAL || secondValue == UCOL_IDENTICAL;
    for (int round = 0; round < 1500; round++) {
        int kind = (int)next(4), na = text(a, 12, kind % 3), nb;
        if (kind == 3) {
            // Letters and accents, no more.
            for (int i = 0; i < na; i++) a[i] = other((UChar)"aeobx"[next(5)]);
            for (int i = 0; i < na; i++) b[i] = other(a[i]);
            nb = na;
        } else if (next(8) == 0) {
            nb = text(b, 12, kind);
        } else {
            // The same but for one place (or its end).
            int at = (int)next((unsigned)na + 1), rest = (int)next((unsigned)(na - at) + 1);
            memcpy(b, a, sizeof(UChar) * (size_t)at);
            nb = at + text(b + at, 2, kind);
            memcpy(b + nb, a + at + rest, sizeof(UChar) * (size_t)(na - at - rest));
            nb += na - at - rest;
        }
        compare(c, locale, identical, a, na, b, nb);
    }
    ucol_close(c);
}

// Every two texts of one beginning and two of a few characters after it
// that are nothing by themselves (after a variable one, alternate shifted,
// a mark counts no more, whatever ignorable stands between).
static void ignorable(const char *locale, int alternate) {
    static const UChar few[] = { 0, 1, 2, 0xAD, 0x301, 0x302, 0x345, 'a', '-' };
    static const UChar before[][2] = { { '.', 0 }, { 'a', 0 }, { 'a', '-' }, { '-', 0x301 } };
    enum { N = sizeof few / sizeof *few };
    UCollator *c = opened(locale, UCOL_ALTERNATE_HANDLING, alternate, UCOL_STRENGTH, UCOL_QUATERNARY);
    for (int p = 0; p < 4; p++) for (int x = 0; x < N * N; x++) for (int y = 0; y < N * N; y++) {
        UChar a[8] = { before[p][0] }, b[8] = { before[p][0] };
        int n = 1;
        if (before[p][1]) { a[1] = b[1] = before[p][1]; n = 2; }
        a[n] = few[x / N]; a[n + 1] = few[x % N];
        b[n] = few[y / N]; b[n + 1] = few[y % N];
        compare(c, locale, 0, a, n + 2, b, n + 2);
    }
    ucol_close(c);
}

static void normal(const UNormalizer2 *form, const char *name) {
    static UChar a[2000], whole[8000], pieces[8000];
    for (int round = 0; round < 6000; round++) {
        UErrorCode status = U_ZERO_ERROR;
        int n = text(a, round % 50 == 0 ? 200 : 12, 1 + (int)next(2));
        int nw = unorm2_normalizeSecondAndAppend(form, whole, 0, 8000, a, n, &status);
        int np = unorm2_normalize(form, a, n, pieces, 8000, &status);
        if (U_FAILURE(status) || nw != np || memcmp(whole, pieces, sizeof(UChar) * (size_t)nw) != 0) {
            print("  whole:", whole, nw);
            fail(name, a, n, pieces, np);
        }
        // Begun a few units before the text, over it.
        int before = 1 + (int)next(4);
        memcpy(pieces + before, a, sizeof(UChar) * (size_t)n);
        if (unorm2_normalize(form, pieces + before, n, pieces, 8000 - before, &status) != nw || memcmp(whole, pieces, sizeof(UChar) * (size_t)nw) != 0) fail("normalized over the text", a, n, pieces, nw);
        int same = nw == n && memcmp(whole, a, sizeof(UChar) * (size_t)n) == 0;
        const UChar *there = atEnd(0, a, n);
        if (unorm2_isNormalized(form, there, n, &status) != same || unorm2_quickCheck(form, there, n, &status) != (same ? UNORM_YES : UNORM_NO)) fail("unorm2_isNormalized", a, n, whole, nw);
        // Every room: the length all the same, what fits as it is, and
        // nothing behind the room.
        int some = (int)next((unsigned)nw + 1), most = some;
        UChar *out = room(1, some);
        if (some > 0 && some < nw && whole[some - 1] >= 0xD800 && whole[some - 1] < 0xDC00) most--;
        status = U_ZERO_ERROR;
        int length = unorm2_normalize(form, there, n, out, some, &status);
        if (length != nw || (some < nw) != (status == U_BUFFER_OVERFLOW_ERROR) || memcmp(out, whole, sizeof(UChar) * (size_t)most) != 0) fail("a short room", a, n, whole, nw);
        agreed++;
    }
}

// Numbers in digits that are no Latin letters: their value counts, not
// their digits one by one.
static int number(UChar *s, int value, uint32_t zero, uint32_t behind) {
    int n = 0;
    if (value >= 100) n = put(s, n, zero + (uint32_t)(value / 100));
    if (value >= 10) n = put(s, n, zero + (uint32_t)(value / 10 % 10));
    n = put(s, n, zero + (uint32_t)(value % 10));
    return behind ? put(s, n, behind) : n;
}

static void numbers(const char *locale) {
    static const uint32_t zeros[] = { '0', 0x660, 0x966, 0xFF10, 0x1D7CE };
    static const int values[] = { 0, 1, 2, 3, 9, 10, 11, 12, 19, 20, 21, 100, 101, 110, 200 };
    UChar a[16], b[16];
    UCollator *c = opened(locale, UCOL_NUMERIC_COLLATION, UCOL_ON, -1, 0);
    for (unsigned z = 0; z < 25; z++)
        for (unsigned i = 0; i < 225; i++)
            for (unsigned k = 0; k < 4; k++) {
                int va = values[i / 15], vb = values[i % 15];
                int na = number(a, va, zeros[z / 5], k & 1 ? 'x' : 0), nb = number(b, vb, zeros[z % 5], k & 2 ? 'x' : 0);
                if (va != vb && ucol_strcoll(c, a, na, b, nb) != (va < vb ? -1 : 1)) fail("a number's value", a, na, b, nb);
                compare(c, locale, 0, a, na, b, nb);
            }
    ucol_close(c);
}

// Tailorings made of rules: letters that go on from what is before them, or
// into what is behind, in ways no locale's do.
static UCollator *ruled(const UChar *rules, int n, int strength, int shifted) {
    UErrorCode status = U_ZERO_ERROR;
    UParseError at;
    UCollator *c = ucol_openRules(rules, n, UCOL_DEFAULT, (UCollationStrength)strength, &at, &status);
    if (shifted) ucol_setAttribute(c, UCOL_ALTERNATE_HANDLING, UCOL_SHIFTED, &status);
    return U_FAILURE(status) ? NULL : c;
}

static int plain(UChar *s, const char *text) {
    int n = 0;
    for (; *text; text++) s[n++] = *text == '~' ? 0x301 : *text == '%' ? 0xE9 : (UChar)*text;
    return n;
}

static int letters(UChar *s, int n, const uint32_t *few, int most) {
    for (int count = 1 + (int)next((unsigned)most); count > 0; count--) n = put(s, n, few[next(10)]);
    return n;
}

static void tailored(void) {
    static const struct { const char *rules; int strength, shifted; const char *a, *b; int order; } cases[] = {
        // A prefix of two letters, the first of them shared.
        { "&x=ab|c", UCOL_TERTIARY, 0, "abc", "abx", 0 },
        { "&x=ab|c", UCOL_TERTIARY, 0, "abc", "abd", 1 },
        { "&x=ab|c", UCOL_TERTIARY, 0, "yabc", "yabd", 1 },
        { "&x=abd|c", UCOL_TERTIARY, 0, "yabdc", "yabdd", 1 },
        // A contraction with no primary weight, after a variable character,
        // that begins with a letter that has one.
        { "&~'-'=zy", UCOL_TERTIARY, 1, "-zy", "-", 0 },
        { "&~'-'=zy", UCOL_TERTIARY, 1, "a-zy", "a-", 0 },
        { "&~'-'=zy", UCOL_TERTIARY, 1, "a-zyb", "a-b", 0 },
        { "&~'-'=zy", UCOL_TERTIARY, 0, "a-zy", "a-", 1 },
        // A prefix of the mark a letter is taken apart into.
        { "&x=ae|~", UCOL_TERTIARY, 0, "a%", "aex", 0 },
        { "&x=ae|~", UCOL_TERTIARY, 0, "ba%", "ba%c", -1 },
        { "&x=ae|~", UCOL_TERTIARY, 0, "b%", "bex", -1 },
        // More elements than a letter's word can count.
        { "&abcdefghijklmnopqrst=z", UCOL_TERTIARY, 0, "z", "abcdefghijklmnopqrst", 0 },
        { "&abcdefghijklmnopqrst=z", UCOL_TERTIARY, 0, "zb", "abcdefghijklmnopqrsta", 1 },
    };
    static UChar rules[1000], a[64], b[64];
    UErrorCode none = U_ZERO_ERROR;
    for (unsigned i = 0; i < sizeof cases / sizeof *cases; i++) {
        UCollator *c = ruled(rules, plain(rules, cases[i].rules), cases[i].strength, cases[i].shifted);
        int na = plain(a, cases[i].a), nb = plain(b, cases[i].b);
        if (c == NULL || ucol_strcoll(c, a, na, b, nb) != cases[i].order) fail("a tailoring's letters", a, na, b, nb);
        compare(c, cases[i].rules, 0, a, na, b, nb);
        ucol_close(c);
    }
    // More elements, of all letters together, than the table has room for.
    int all = plain(rules, "&abcdefghijkl");
    for (UChar c = 0x180; c < 0x250; c++) rules[all++] = '=', rules[all++] = c;
    for (UChar c = 0xC0; c < 0x180; c++) if (unorm2_quickCheck(unorm2_getNFDInstance(&none), &c, 1, &none) == UNORM_YES) rules[all++] = '=', rules[all++] = c;
    UCollator *many = ruled(rules, all, UCOL_TERTIARY, 0);
    int whole = plain(b, "abcdefghijkl");
    for (UChar c = 0xC0; c < 0x250; c++) {
        if (many == NULL || (c < 0x180 && unorm2_quickCheck(unorm2_getNFDInstance(&none), &c, 1, &none) != UNORM_YES)) continue;
        a[0] = c;
        if (ucol_strcoll(many, a, 1, b, whole) != 0) fail("a letter of twelve elements", a, 1, b, whole);
        agreed++;
    }
    ucol_close(many);
    int made = 0;
    while (made < 400) {
        // Ten letters, rules of them, texts of them.
        uint32_t few[10];
        int n = 0;
        for (int i = 0; i < 10; i++) do few[i] = FEW[next(i < 5 ? 25 : sizeof FEW / sizeof *FEW)]; while (few[i] < 'A' || few[i] == 0xAD || few[i] == 0xB7);
        few[9] = 0x2009;
        for (int resets = 1 + (int)next(4); resets > 0; resets--) {
            rules[n++] = '&';
            n = letters(rules, n, few, 2);
            for (int relations = 1 + (int)next(4); relations > 0; relations--) {
                unsigned kind = next(4);
                if (kind == 3) rules[n++] = '=';
                else for (unsigned k = 0; k <= kind; k++) rules[n++] = '<';
                if (next(4) == 0) { n = letters(rules, n, few, 3); rules[n++] = '|'; }
                n = letters(rules, n, few, 3);
                if (next(5) == 0) { rules[n++] = '/'; n = letters(rules, n, few, 2); }
            }
        }
        UCollator *c = ruled(rules, n, (int)next(4), (int)next(2));
        if (c == NULL) continue;
        made++;
        for (int round = 0; round < 200; round++) {
            int na = letters(a, 0, few, 7), at = (int)next((unsigned)na + 1), rest = (int)next(2);
            memcpy(b, a, sizeof(UChar) * (size_t)at);
            int nb = letters(b, at, few, 2);
            if (rest > na - at) rest = na - at;
            memcpy(b + nb, a + at + rest, sizeof(UChar) * (size_t)(na - at - rest));
            compare(c, "random rules", 0, a, na, b, nb + na - at - rest);
        }
        ucol_close(c);
    }
}

// A collator's table is made at its first comparison: four threads that
// come to it at the same moment, and all of them take the one that stays;
// a collator each has of its own takes none of its memory.
static pthread_barrier_t gate;
static UCollator *common;
static int wrong;

static void *first(void *unused) {
    (void)unused;
    UChar a[8], b[8], rules[16];
    int n = plain(rules, "&d=c");
    int na = plain(a, "yabcz"), nb = plain(b, "yabdz");
    for (int round = 0; round < 500; round++) {
        pthread_barrier_wait(&gate);
        int bad = ucol_strcoll(common, a, na, b, nb) != 1;
        UCollator *own = ruled(rules, n, UCOL_TERTIARY, 0);
        for (int i = 0; i < 10; i++) bad += (ucol_strcoll(own, a, na, b, nb) != 0) + (ucol_strcoll(common, a, na, b, nb) != 1);
        ucol_close(own);
        if (bad) __atomic_add_fetch(&wrong, bad, __ATOMIC_RELAXED);
        pthread_barrier_wait(&gate);
    }
    return NULL;
}

static void together(void) {
    UChar rules[16];
    int n = plain(rules, "&x=ab|c");
    pthread_t threads[4];
    pthread_barrier_init(&gate, NULL, 5);
    for (int i = 0; i < 4; i++) if (pthread_create(&threads[i], NULL, first, NULL) != 0) { printf("FAIL no thread\n"); exit(1); }
    for (int round = 0; round < 500; round++) {
        common = ruled(rules, n, UCOL_TERTIARY, 0);
        pthread_barrier_wait(&gate);
        pthread_barrier_wait(&gate);
        ucol_close(common);
    }
    for (int i = 0; i < 4; i++) pthread_join(threads[i], NULL);
    if (wrong != 0) { printf("FAIL %d comparisons of four threads\n", wrong); exit(1); }
    agreed += 500;
}

// A code point has a decomposition where the quick check says that it does
// not stay as it is, and nowhere else.
static void decompositions(const UNormalizer2 *form, const char *name) {
    for (int32_t code = 0; code < 0x110000; code++) {
        UErrorCode status = U_ZERO_ERROR;
        UChar one[2], out[64];
        if (code >= 0xD800 && code < 0xE000) continue;
        int n = put(one, 0, (uint32_t)code), length = unorm2_getDecomposition(form, code, out, 64, &status);
        if (U_FAILURE(status) || (length >= 0) != (unorm2_quickCheck(form, one, n, &status) == UNORM_NO)) fail(name, one, n, out, length < 0 ? 0 : length);
        agreed++;
    }
}

typedef int (*Map)(UChar *, int32_t, const UChar *, int32_t, int longWay, UErrorCode *);
static int lower(UChar *d, int32_t room, const UChar *s, int32_t n, int longWay, UErrorCode *e) { return u_strToLower(d, room, s, n, longWay ? "lt" : "en", e); }
static int upper(UChar *d, int32_t room, const UChar *s, int32_t n, int longWay, UErrorCode *e) { return u_strToUpper(d, room, s, n, longWay ? "lt" : "nl", e); }
static int fold(UChar *d, int32_t room, const UChar *s, int32_t n, int longWay, UErrorCode *e) { return u_strFoldCase(d, room, s, n, longWay ? U_FOLD_CASE_EXCLUDE_SPECIAL_I : U_FOLD_CASE_DEFAULT, e); }

// Lithuanian's and Turkish's own.
static int special(uint32_t c) { return c == 'I' || c == 'J' || c == 0xCC || c == 0xCD || c == 0x128 || c == 0x12E || c == 0x130 || c == 0x307; }

static void map(Map one, const char *name, const UChar *s, int n) {
    static UChar quick[3000], slow[3000];
    UErrorCode status = U_ZERO_ERROR;
    int nq = one(quick, 3000, s, n, 0, &status), ns = one(slow, 3000, s, n, 1, &status);
    if (U_FAILURE(status) || nq != ns || memcmp(quick, slow, sizeof(UChar) * (size_t)nq) != 0) {
        print("  slow:", slow, ns);
        fail(name, s, n, quick, nq);
    }
    int some = (int)next((unsigned)nq + 1), most = some;
    UChar *out = room(1, some);
    if (some > 0 && some < nq && slow[some - 1] >= 0xD800 && slow[some - 1] < 0xDC00) most--;
    status = U_ZERO_ERROR;
    if (one(out, some, atEnd(0, s, n), n, 0, &status) != nq || (some < nq) != (status == U_BUFFER_OVERFLOW_ERROR) || memcmp(out, slow, sizeof(UChar) * (size_t)most) != 0) fail("a short room", s, n, slow, ns);
    agreed++;
}

// The result over the text it is made of, begun before it or in it: as if
// it were made elsewhere.
static void inPlace(Map one, const char *name, const UChar *s, int n) {
    static UChar apart[3000], over[3100];
    UErrorCode status = U_ZERO_ERROR;
    int length = one(apart, 3000, s, n, 0, &status), from = (int)next(8), to = next(3) == 0 ? from : (int)next(8);
    memcpy(over + from, s, sizeof(UChar) * (size_t)n);
    if (one(over + to, 3000, over + from, n, 0, &status) != length || U_FAILURE(status) || memcmp(apart, over + to, sizeof(UChar) * (size_t)length) != 0) fail(name, s, n, over + to, length);
    agreed++;
}

static void casing(Map one, const char *name) {
    static UChar s[600];
    for (uint32_t c = 0; c < 0x110000; c += c >= 0x30000 && c < 0xE0000 ? 257 : 1) {
        if (special(c)) continue;
        map(one, name, s, put(s, 0, c));
    }
    for (int round = 0; round < 4000; round++) {
        int n = text(s, 100, 1 + (int)next(2));
        for (int i = 0; i < n; i++) if (special(s[i])) s[i] = 'x';
        map(one, name, s, n);
        inPlace(one, name, s, n);
    }
}

static void search(void) {
    static UChar s[100001];
    UChar pattern[] = { 'q', 'q' };
    for (int i = 0; i < 100000; i++) s[i] = (UChar)('a' + i % 7);
    UErrorCode status = U_ZERO_ERROR;
    UStringSearch *found = usearch_open(pattern, 2, s, 100000, "en", NULL, &status);
    if (U_FAILURE(status) || usearch_first(found, &status) != USEARCH_DONE || usearch_last(found, &status) != USEARCH_DONE) { printf("FAIL usearch: a match that is none\n"); exit(1); }
    s[99990] = 'q';
    s[99991] = 'Q';
    usearch_setText(found, s, 100000, &status);
    if (usearch_first(found, &status) != USEARCH_DONE) { printf("FAIL usearch: a capital at the tertiary level\n"); exit(1); }
    ucol_setStrength(usearch_getCollator(found), UCOL_PRIMARY);
    usearch_reset(found);
    if (usearch_first(found, &status) != 99990 || usearch_getMatchedLength(found) != 2 || usearch_last(found, &status) != 99990) { printf("FAIL usearch: the match at 99990\n"); exit(1); }
    usearch_close(found);
    agreed += 5;
    // Places where what comes after the first letter makes it another one.
    static const struct { const char *locale; UCollationStrength strength; UChar pattern[4], text[12]; int at; } joined[] = {
        { "sk", UCOL_TERTIARY, { 'c', 'h' }, { 'a', 'c', 'x', 'c', 'h' }, 3 },
        { "sk", UCOL_PRIMARY, { 'c', 'h' }, { 'c', 'x', 'h', 'C', 'H', 'c' }, 3 },
        { "da", UCOL_PRIMARY, { 0xE5 }, { 'a', 'b', 'a', 'a', 'b' }, 2 },
        { "da", UCOL_TERTIARY, { 0xE5 }, { 'a', 'b', 'a', 0x30A, 'b' }, 2 },
        { "sv", UCOL_PRIMARY, { 0xE5 }, { 'a', 'b', 'a', 0x30A, 'b' }, 2 },
        { "en", UCOL_TERTIARY, { 0xE9 }, { 'e', 'x', 'e', 0x301 }, 2 },
        { "en", UCOL_PRIMARY, { 'e' }, { 'x', 0xE9, 'e' }, 1 },
        { "en", UCOL_TERTIARY, { 0xE9 }, { 'e', 'x', 'e' }, -1 },
        { "und-u-co-ducet", UCOL_TERTIARY, { 0x4E00 }, { 'a', 0x4E01, 0x4E00 }, 2 },
        { "ko", UCOL_TERTIARY, { 0xD55C }, { 0xAC00, 0xD558, 0x1112, 0x1161, 0x11AB }, 2 },
    };
    for (unsigned i = 0; i < sizeof joined / sizeof *joined; i++) {
        UCollator *c = ucol_open(joined[i].locale, &status);
        ucol_setStrength(c, joined[i].strength);
        found = usearch_openFromCollator(joined[i].pattern, -1, joined[i].text, -1, c, NULL, &status);
        int at = usearch_first(found, &status);
        if (U_FAILURE(status) || at != joined[i].at) { printf("FAIL usearch, joined letters %u (%s): %d, not %d\n", i, joined[i].locale, at, joined[i].at); exit(1); }
        usearch_close(found);
        ucol_close(c);
        agreed++;
    }
    // One letter looked for among letters: where the collator says so.
    for (int strength = UCOL_PRIMARY; strength <= UCOL_TERTIARY; strength++) {
        UCollator *c = ucol_open("sk", &status);
        ucol_setStrength(c, (UCollationStrength)strength);
        for (int i = 0; i < 2000; i++) s[i] = (UChar)("abcdxyzABCDXYZ .-"[next(17)]);
        for (int k = 0; k < 14; k++) {
            UChar one = (UChar)"abcdxyzABCDXYZ"[k];
            found = usearch_openFromCollator(&one, 1, s, 2000, c, NULL, &status);
            int at = usearch_first(found, &status);
            for (int i = 0; i < 2000; i++) {
                if (ucol_strcoll(c, s + i, 1, &one, 1) != 0) continue;
                if (at != i) { printf("FAIL usearch: %c at %d, found at %d\n", one, i, at); exit(1); }
                at = usearch_next(found, &status);
                agreed++;
            }
            if (at != USEARCH_DONE) { printf("FAIL usearch: %c found at %d\n", one, at); exit(1); }
            usearch_close(found);
        }
        ucol_close(c);
    }
}

int main(void) {
    static const char *const locales[] = { "en", "de", "de@collation=phonebook", "sv", "da", "sk", "cs", "es@collation=traditional", "hr", "hu", "lt", "vi", "ja", "zh", "ko", "th", "fr_CA", "ar", "he", "ru", "und-u-co-ducet", "cy" };
    for (unsigned i = 0; i < sizeof locales / sizeof *locales; i++) {
        collate(locales[i], -1, 0, -1, 0);
        for (int strength = UCOL_PRIMARY; strength <= UCOL_QUATERNARY; strength++) {
            collate(locales[i], UCOL_STRENGTH, strength, -1, 0);
            collate(locales[i], UCOL_STRENGTH, strength, UCOL_ALTERNATE_HANDLING, UCOL_SHIFTED);
        }
        collate(locales[i], UCOL_STRENGTH, UCOL_IDENTICAL, -1, 0);
        collate(locales[i], UCOL_FRENCH_COLLATION, UCOL_ON, -1, 0);
        collate(locales[i], UCOL_CASE_FIRST, UCOL_UPPER_FIRST, -1, 0);
        collate(locales[i], UCOL_CASE_FIRST, UCOL_LOWER_FIRST, UCOL_CASE_LEVEL, UCOL_ON);
        collate(locales[i], UCOL_NUMERIC_COLLATION, UCOL_ON, -1, 0);
        collate(locales[i], UCOL_NUMERIC_COLLATION, UCOL_ON, UCOL_ALTERNATE_HANDLING, UCOL_SHIFTED);
    }
    ignorable("en", UCOL_SHIFTED);
    ignorable("en", UCOL_NON_IGNORABLE);
    printf("ucol_strcoll against sort keys: %ld\n", agreed);
    agreed = 0;
    numbers("en");
    numbers("ar");
    printf("numbers in the digits of five scripts: %ld\n", agreed);
    agreed = 0;
    tailored();
    together();
    printf("tailorings of random rules: %ld\n", agreed);
    agreed = 0;
    UErrorCode status = U_ZERO_ERROR;
    decompositions(unorm2_getNFDInstance(&status), "unorm2_getDecomposition, NFD");
    decompositions(unorm2_getNFKDInstance(&status), "unorm2_getDecomposition, NFKD");
    printf("decompositions against the quick check: %ld\n", agreed);
    agreed = 0;
    normal(unorm2_getNFCInstance(&status), "NFC");
    normal(unorm2_getNFDInstance(&status), "NFD");
    normal(unorm2_getNFKCInstance(&status), "NFKC");
    normal(unorm2_getNFKDInstance(&status), "NFKD");
    normal(unorm2_getNFKCCasefoldInstance(&status), "NFKC_Casefold");
    printf("normalizing by pieces: %ld\n", agreed);
    agreed = 0;
    casing(lower, "u_strToLower");
    casing(upper, "u_strToUpper");
    casing(fold, "u_strFoldCase");
    printf("case mapping: %ld\n", agreed);
    agreed = 0;
    search();
    printf("usearch: %ld\n", agreed);
    return 0;
}
