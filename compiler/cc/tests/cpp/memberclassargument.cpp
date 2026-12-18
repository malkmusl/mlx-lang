// A member class of a class template's instance is made when something
// needs it whole, not where it is only named: as an argument of another
// template (`std::initializer_list<Pair>` in a member's declaration, a
// function template's instance), or as the element of an array of
// unknown bound (`std::unique_ptr<Slot[]>`). Skia's THashMap<K, V> has
// both (its Pair a std::pair<K, V>, its THashTable's Slot a union of
// Pair), and SkPDFStrike holds a THashMap<SkGlyphID, SkPDFFont> before
// SkPDFFont's definition: asking whether such an argument was a class
// not complete read Pair and Slot there, without SkPDFFont (laid out
// without it, which mlx-cc refuses since epoch 130). They are made at
// their first use, after SkPDFFont's definition.
#include <initializer_list>
#include <memory>
#include <stdio.h>
#include <utility>

template <typename T> class Table {
public:
    class Slot {
    public:
        Slot() { }
        ~Slot() { if (fFull) fVal.fStorage.~T(); }
        void put(const T& value)
        {
            if (fFull) fVal.fStorage.~T();
            new (&fVal.fStorage) T(value);
            fFull = true;
        }
        bool fFull = false;
        union Storage {
            T fStorage;
            Storage() { }
            ~Storage() { }
        } fVal;
    };

    T* add(const T& value)
    {
        if (!fSlots) fSlots.reset(new Slot[8]);
        fSlots[fCount].put(value);
        return &fSlots[fCount++].fVal.fStorage;
    }
    T* at(int index) { return index < fCount ? &fSlots[index].fVal.fStorage : nullptr; }
    int count() const { return fCount; }

private:
    int fCount = 0;
    std::unique_ptr<Slot[]> fSlots;
};

template <typename T> struct Pointer {
    T* to = nullptr;
};

template <typename T> int countOf(Pointer<T> pointer) { return pointer.to ? 1 : 0; }

template <typename K, typename V> class Map {
public:
    Map() = default;
    struct Pair : public std::pair<K, V> {
        using std::pair<K, V>::pair;
    };
    struct Plain {
        V value;
    };

    Map(std::initializer_list<Pair> pairs)
    {
        for (const Pair& pair : pairs)
            set(pair.first, pair.second);
    }
    void take(Pointer<Plain> plain) { fPlain = plain; }
    int plainCount() const { return countOf(fPlain); }

    V* set(K key, V value) { return &fTable.add(Pair(key, value))->second; }
    V* find(K key)
    {
        for (int i = 0; i < fTable.count(); i++) {
            if (fTable.at(i)->first == key)
                return &fTable.at(i)->second;
        }
        return nullptr;
    }

private:
    Table<Pair> fTable;
    Pointer<Plain> fPlain;
};

class Font;

struct Strike {
    Map<unsigned short, Font> fonts;
    Font* font(unsigned short glyph);
};

class Font {
public:
    long words[4];
};

Font* Strike::font(unsigned short glyph)
{
    if (Font* known = fonts.find(glyph))
        return known;
    return fonts.set(glyph, Font { { glyph, glyph * 2L, glyph * 3L, glyph * 4L } });
}

int main()
{
    Strike strike;
    strike.font(7);
    strike.font(9);
    Font* again = strike.font(7);
    Map<unsigned short, Font> listed = { { 3, Font { { 30, 31, 32, 33 } } }, { 5, Font { { 50, 51, 52, 53 } } } };
    Map<unsigned short, Font>::Plain plain { Font { { 60, 61, 62, 63 } } };
    listed.take(Pointer<Map<unsigned short, Font>::Plain> { &plain });
    printf("%zu %zu %zu\n", sizeof(Map<unsigned short, Font>::Pair), sizeof(Table<Map<unsigned short, Font>::Pair>::Slot), sizeof(Map<unsigned short, Font>::Plain));
    printf("%ld %ld %ld\n", again->words[3], strike.font(9)->words[2], strike.fonts.find(9)->words[1]);
    printf("%ld %ld %d\n", listed.find(5)->words[3], listed.find(3)->words[0], listed.plainCount());
    return 0;
}
