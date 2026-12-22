// std::string_view and char_traits<char> order bytes of 0x80 and above
// as unsigned char, after ASCII, as memcmp and std::string do: UTF-8
// text sorts the same through a view and through a string.
#include <string_view>
#include <string>
#include <map>
#include <cstdio>
int main() {
    std::string_view hi("\xe9t\xe9"), lo("abc");
    printf("view: lo<hi %d, compare %d, hi>lo %d\n", (int)(lo < hi), lo.compare(hi) < 0, (int)(hi > lo));
    std::string s("\xe9t\xe9"), t("abc");
    printf("string: t<s %d, t.compare(view) %d\n", (int)(t < s), t.compare(hi) < 0);
    printf("traits: lt %d, compare %d\n", (int)std::char_traits<char>::lt('a', '\xe9'), std::char_traits<char>::compare("a", "\xe9", 1) < 0);
    std::map<std::string_view, int> m;
    m["\xc3\xa9"] = 1; m["z"] = 2; m["a"] = 3;
    for (auto &e : m) printf("%d ", e.second);
    printf("\n");
    return 0;
}
