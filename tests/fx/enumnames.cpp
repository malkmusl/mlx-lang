// An enumerator's name cut out of __PRETTY_FUNCTION__ while the program
// is compiled, as WTF's EnumTraits.h and magic_enum do it (the full text
// only with the fast back end, template.fullName): the names are data, no
// function that makes them is left (tools/check_fx.sh).
#include <stdio.h>
#include <stddef.h>
#include <string_view>
#include <array>
#include <utility>

namespace Tools {
struct Text {
    const char *start;
    size_t length;
    constexpr char operator[](size_t at) const { return start[at]; }
    constexpr Text from(size_t at) const { return { start + at, length - at }; }
};
template<class T, class U = int> struct Holder { T value; };

template<auto V>
constexpr Tools::Text nameImpl()
{
    const size_t before = sizeof("constexpr Tools::Text Tools::nameImpl() [with auto V = ") - 1;
    Text name { __PRETTY_FUNCTION__ + before, sizeof(__PRETTY_FUNCTION__) - before - 2 };
    if (name[0] == '(') return { nullptr, 0 };
    for (size_t i = name.length; i--;) {
        if (name[i] == ':') return name.from(i + 1);
    }
    return name;
}
template<typename E, size_t... Is>
constexpr auto makeNames(std::index_sequence<Is...>) { return std::array<Text, sizeof...(Is)> { nameImpl<static_cast<E>(Is)>()... }; }

template<typename E, size_t N>
Text name(E e)
{
    constexpr auto names = makeNames<E>(std::make_index_sequence<N> { });
    return static_cast<size_t>(e) < N ? names[static_cast<size_t>(e)] : Text { "?", 1 };
}

// The whole texts, as GCC has them.
template<auto V> constexpr const char *ofValue() { return __PRETTY_FUNCTION__; }
template<typename T> constexpr auto ofType() { return std::string_view(__PRETTY_FUNCTION__); }
template<typename T, int N, bool B> constexpr const char *ofThree() { return __PRETTY_FUNCTION__; }
}

enum class Colour : unsigned char { Red, Green, Blue = 5, Azure = 5, Last };
enum Plain { First, Second };
namespace Deep { struct Outer { enum Inner { X, Y }; enum class Scoped : long long { Low = -3, High }; }; }

template<typename E, size_t N>
__attribute__((noinline)) void show(int e)
{
    Tools::Text t = Tools::name<E, N>(static_cast<E>(e));
    printf("%d %.*s\n", e, (int)t.length, t.start ? t.start : "");
}

int main()
{
    for (int i = 0; i < 9; i++) show<Colour, 8>(i);
    for (int i = 0; i < 3; i++) show<Plain, 2>(i);
    for (int i = 0; i < 2; i++) show<Deep::Outer::Inner, 2>(i);
    puts(Tools::ofValue<Colour::Azure>());
    puts(Tools::ofValue<static_cast<Colour>(77)>());
    puts(Tools::ofValue<Second>());
    puts(Tools::ofValue<Deep::Outer::Y>());
    puts(Tools::ofValue<Deep::Outer::Scoped::Low>());
    puts(Tools::ofValue<static_cast<Deep::Outer::Scoped>(-9)>());
    puts(Tools::ofValue<-5>());
    puts(Tools::ofValue<5ul>());
    puts(Tools::ofValue<true>());
    puts(Tools::ofThree<unsigned char, 3, false>());
    puts(Tools::ofThree<Colour, -7, true>());
    printf("%s\n", Tools::ofType<Deep::Outer>().data());
    printf("%s\n", Tools::ofType<unsigned long>().data());
    return 0;
}
