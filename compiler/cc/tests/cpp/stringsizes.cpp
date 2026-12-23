// std::string with counts next to npos: "as many as there are from here",
// which a sum of the place and the count would take for a few.
#include <iostream>
#include <string>

using std::string;

int main() {
    const string text("0123456789");
    const size_t counts[] = {string::npos, string::npos - 1, string::npos - 4, string::npos / 2 + 1, 6, 5};
    for (size_t n : counts) {
        string cut(text);
        cut.erase(5, n);
        string replaced(text);
        replaced.replace(8, n, "abc");
        std::cout << cut << ' ' << text.substr(5, n) << ' ' << text.substr(10, n).size() << ' ' << replaced << ' ' << text.compare(5, n, "56789") << '\n';
    }
    string grown;
    for (int i = 0; i < 40; i++) grown.append(string(i, 'x'));
    grown.reserve(3);
    grown.resize(17, 'y');
    grown.resize(33, 'z');
    std::cout << grown << ' ' << grown.size() << ' ' << (grown.capacity() >= 33) << '\n';
    return 0;
}
