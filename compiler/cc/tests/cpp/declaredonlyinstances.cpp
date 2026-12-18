// What needs no complete type does not make a class template's instance
// over a class declared only: an extern declaration of an object of it,
// an array of it of unknown bound (`std::unique_ptr<T[]>`), a conversion
// between pointers to it or to void (`is_convertible_v<T *, T *>`). The
// instance is made at its first use, after the class's definition. Made
// at the declaration it would hold a class that cannot be laid out yet
// (it was laid out without it, the pair at 1 byte, and stayed so).
#include <memory>
#include <optional>
#include <stdio.h>
#include <type_traits>
#include <utility>

class Later;
extern std::pair<Later, char> global;
extern std::optional<Later> maybe;
extern const std::pair<Later, int> constant;
extern std::pair<Later, char> several[];
std::unique_ptr<std::pair<Later, char>[]> owned;
static_assert(std::is_convertible_v<std::pair<Later, char>*, std::pair<Later, char>*>);
static_assert(std::is_convertible_v<std::pair<Later, short>*, const void*>);

class Later {
public:
    long words[4];
};

std::pair<Later, char> global = { Later { { 1, 2, 3, 4 } }, 'x' };
std::optional<Later> maybe = Later { { 5, 6, 7, 8 } };
const std::pair<Later, int> constant = { Later { { 9, 10, 11, 12 } }, 13 };
std::pair<Later, char> several[2] = { { Later { { 14, 15, 16, 17 } }, 'y' }, { Later { { 18, 19, 20, 21 } }, 'z' } };

std::pair<Later, char> copy() { return global; }

int main()
{
    std::pair<Later, char> made = copy();
    owned.reset(new std::pair<Later, char>[3]);
    owned[2] = several[1];
    printf("%zu %zu %zu %zu\n", sizeof(global), sizeof(maybe), sizeof(constant), sizeof(several));
    printf("%ld %ld %c\n", made.first.words[0], made.first.words[3], made.second);
    printf("%ld %ld %d\n", maybe->words[1], constant.first.words[2], constant.second);
    printf("%ld %c\n", owned[2].first.words[3], owned[2].second);
    return 0;
}
