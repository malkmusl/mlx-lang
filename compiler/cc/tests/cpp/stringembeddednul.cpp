// std::string holding NUL bytes: == and compare with a C string, the
// find_*_of family (a NUL in the string is not in a C string's set), and
// insert, replace and find given a string (or n chars) with NULs in it.
#include <string>
#include <string_view>
#include <cstdio>
static void show(const char *what, const std::string &s) {
    printf("%s [%zu] ", what, s.size());
    for (char c : s) putchar(c ? c : '0');
    putchar('\n');
}
int main() {
    std::string z("ab\0cd", 5);
    printf("eq ab: %d %d\n", z == "ab", "ab" == z);
    printf("ne ab: %d\n", z != "ab");
    printf("lt ab: %d gt: %d\n", z < "ab", z.compare("ab") > 0);
    printf("compare pos: %d\n", z.compare(0, 5, "ab") > 0);
    printf("find_first_of x: %zu\n", z.find_first_of("x"));
    printf("find_first_not_of abcd: %zu\n", z.find_first_not_of("abcd"));
    printf("find_last_of x: %zu\n", z.find_last_of("x"));
    printf("find_last_not_of abcd: %zu\n", z.find_last_not_of("abcd"));
    std::string needle("b\0c", 3), other("b\0x", 3);
    printf("find b0c: %zu\n", z.find(needle));
    printf("find b0x npos: %d\n", z.find(other) == std::string::npos);
    std::string t("XY"); t.insert(1, z); show("insert", t);
    std::string r("0123"); r.replace(1, 2, z); show("replace", r);
    std::string u("XY"); u.insert(1, 2, '\0'); show("insert n nul", u);
    std::string v("XY"); v.insert(1, "a\0b", 3); show("insert ptr n", v);
    std::string w("XY"); w.insert(1, std::string_view("a\0b", 3)); show("insert view", w);
    std::string p("0123"); p.replace(1, 1, "a\0b", 3); show("replace ptr n", p);
    return 0;
}
