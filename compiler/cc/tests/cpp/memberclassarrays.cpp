// A member class of a class template's instance named in an extern
// declaration, alone or as the element of an array of unknown bound
// (decl.heldArgumentsIncomplete), is made at its first use, after the
// definition of the class it holds (`extern Box<Later>::Cell cells[];`
// with Later declared only: the previous mlx-cc read Cell there and
// refused to lay it out). The arrays whose element is such a class and
// whose size an initializer gives, a flexible array member of one, a
// static member array defined out of its class and a typedef of an array
// of unknown bound still make it whole where they need it.
#include <stddef.h>
#include <stdio.h>

class Later;

template <class T> struct Box {
    struct Cell {
        T value;
        int tag;
    };
    struct Row {
        int count;
        Cell cells[];
    };
};

template <class T> struct Table {
    struct Entry {
        T value;
        int tag;
    };
    static const Entry defaults[];
    static int defaultCount();
};

extern Box<Later>::Cell cells[];
extern Box<Later>::Cell single;

class Later {
public:
    long a, b;
};

Box<Later>::Cell cells[] = { { { 1, 2 }, 3 }, { { 4, 5 }, 6 } };
Box<Later>::Cell single = { { 7, 8 }, 9 };

template <class T> const typename Table<T>::Entry Table<T>::defaults[] = { { 10, 11 }, { 12, 13 }, { 14, 15 } };
template <class T> int Table<T>::defaultCount() { return sizeof(defaults) / sizeof(defaults[0]); }

struct Flexible {
    int count;
    Box<double>::Cell cells[];
};

typedef Box<short>::Cell Shorts[];
Shorts shorts = { { 1, 2 }, { 3, 4 }, { 5, 6 } };

int main()
{
    Box<char>::Cell local[] = { { 'a', 1 }, { 'b', 2 }, { 'c', 3 }, { 'd', 4 } };
    printf("%zu %ld %d %ld %d\n", sizeof(cells), cells[1].value.b, cells[1].tag, single.value.a, single.tag);
    printf("%d %d %zu\n", Table<long>::defaultCount(), Table<long>::defaults[2].tag, sizeof(Table<long>::defaults[0]));
    printf("%zu %zu %zu %zu\n", sizeof(Flexible), offsetof(Flexible, cells), sizeof(Box<double>::Row), offsetof(Box<double>::Row, cells));
    printf("%zu %d %zu %c\n", sizeof(shorts), shorts[2].tag, sizeof(local), local[3].value);
    return 0;
}
