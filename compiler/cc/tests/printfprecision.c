// printf's floating conversions at precisions past 399 digits, as glibc
// prints them: every exact digit, then zeros. mlxlibc stopped (%g of
// 1/3 at .500 died on an index out of range in scientificDigits), cut
// %f and %e to 399 decimals, kept %a at 13 hex digits, and put zeros in
// place of the true digits of %e for values with 300 leading zeros.
// Each line: the pattern, snprintf's count, an FNV-1a hash of the text,
// its first and last 24 bytes.
#include <stdio.h>
#include <string.h>

static char out[6000];

static void show(const char *pattern, int n, const char *label) {
    unsigned long long hash = 1469598103934665603ULL;
    size_t length = strlen(out);
    for (size_t i = 0; i < length; i++) hash = (hash ^ (unsigned char)out[i]) * 1099511628211ULL;
    printf("%-12s %-8s %5d %016llx %.24s ... %s\n", pattern, label, n, hash, out, length > 24 ? out + length - 24 : out);
}

int main(void) {
    static const struct { const char *pattern; double value; const char *label; } cases[] = {
        {"%.500g", 1.0 / 3, "third"}, {"%.600g", 1e300, "1e300"}, {"%.401g", 1.0, "one"},
        {"%.421g", 0.3333, "0.3333"}, {"%.420f", 1.0, "one"}, {"%.450e", 0.1, "0.1"},
        {"%.1000e", 1e300, "1e300"}, {"%.120e", 1e-300, "1e-300"}, {"%.200e", 0, "min"},
        {"%.150e", 2.2250738585072014e-308, "normal"}, {"%#.500g", 1.0, "one"}, {"%.800f", 0, "min"},
        {"%.1100f", 0, "min"}, {"%.1200f", 0, "min"},
        {"%.1300e", 0, "min"}, {"%.1200g", 0.1, "0.1"}, {"%#.1200g", 0.1, "0.1"},
        {"%1300.1200e", -2.5, "-2.5"}, {"%-1300.1100f", 2.5, "2.5"}, {"%01300.1100f", -2.5, "-2.5"},
        {"%.3000f", 1.0, "one"}, {"%.767e", 2.2250738585072009e-308, "subnorm"}, {"%.766e", 2.2250738585072009e-308, "subnorm"},
        {"%.15a", 1.0, "one"}, {"%.20A", -0.1, "-0.1"}, {"%040.15a", 1.0, "one"}, {"%-40.16a", 1.0, "one"},
        {"%#.0e", 1e-310, "tiny"}, {"%.0f", 0.5, "half"}, {"%.6g", 999999.5, "carry"}, {"%#.6g", 999999.5, "carry"},
        {0, 0, 0},
    };
    // The smallest subnormal from its bits ("min" above).
    unsigned long long one = 1;
    double min;
    memcpy(&min, &one, sizeof min);
    for (int i = 0; cases[i].pattern; i++) {
        double value = strcmp(cases[i].label, "min") == 0 ? min : cases[i].value;
        int n = snprintf(out, sizeof out, cases[i].pattern, value);
        show(cases[i].pattern, n, cases[i].label);
    }
    // A precision from the arguments.
    for (int p = 398; p <= 402; p++) {
        int n = snprintf(out, sizeof out, "%.*g", p, 1.0 / 3);
        show("%.*g", n, "third");
    }
    int n = snprintf(out, sizeof out, "%.900Le", (long double)min);
    show("%.900Le", n, "min");
    n = snprintf(out, sizeof out, "%.1100Lf", (long double)1e-300 * (1.0L / 3));
    show("%.1100Lf", n, "third");
    return 0;
}
