// A virtual function overridden with a covariant result: a call through a
// base gets the base's result, moved to the base's place in the derived
// object (the Itanium ABI's covariant return thunks), a null one kept null.
#include <cstdio>
#include <string>

struct Other { long other = 0x7777; virtual ~Other() {} };
struct Base {
    int b = 1;
    virtual ~Base() {}
    virtual Base *clone() const { return new Base(*this); }
    virtual Base &self() { return *this; }
    virtual Base *none() { return this; }
    virtual const Base *with(std::string text, int n, double d, const std::string &more) const { return nullptr; }
};
struct Derived : Other, Base {
    int d = 2;
    Derived *clone() const override { return new Derived(*this); }
    Derived &self() override { return *this; }
    Derived *none() override { return nullptr; }
    const Derived *with(std::string text, int n, double d, const std::string &more) const override {
        std::printf("%s %d %.1f %s\n", text.c_str(), n, d, more.c_str());
        return this;
    }
};
struct More { long more = 9; virtual void nothing() {} };
struct Further : More, Derived {
    int f = 3;
    Further *clone() const override { return new Further(*this); }
    Further &self() override { return *this; }
};

// The results of classes that are not the functions' own; the base first
// (one slot for each result).
struct Left { int left = 10; };
struct Right { int right = 11; };
struct Both : Left, Right { int both = 12; };
struct Most : More, Both { int most = 13; };
struct Maker {
    virtual Right *make() = 0;
    virtual int number() { return 1; }
    virtual ~Maker() {}
};
static Both both;
static Most most;
struct BothMaker : Maker { Both *make() override { return &both; } int number() override { return 2; } };
struct MostMaker : BothMaker { Most *make() override { return &most; } virtual int extra() { return 4; } };
struct AbstractMaker : Maker { Both *make() override = 0; virtual int after() { return 5; } };
struct LastMaker : AbstractMaker { Both *make() override { return &both; } };

// Virtual bases.
struct Top { int top = 20; virtual Top *up() { return this; } virtual ~Top() {} };
struct Middle : virtual Top { int middle = 21; Middle *up() override { return this; } };
struct Side : virtual Top { int side = 22; };
struct Bottom : Side, Middle { int bottom = 23; Bottom *up() override { return this; } };

template <class T> struct Node : Other, Base {
    T value{};
    Node *clone() const override { return new Node(*this); }
};

static long between(const void *a, const void *b) { return (const char *)a - (const char *)b; }

int main() {
    Derived d;
    Base *base = &d;
    Base *copy = base->clone();
    std::printf("%d %d %d\n", &base->self() == base, base->none() == nullptr, copy->b);
    std::printf("%d %ld\n", static_cast<Derived *>(copy)->d, between(copy, dynamic_cast<Derived *>(copy)));
    std::printf("%d\n", base->with("text", 7, 2.5, "more") == base);
    delete copy;

    Further f;
    Derived *derived = &f;
    base = &f;
    std::printf("%d %d\n", &base->self() == base, &derived->self() == derived);
    Derived *second = derived->clone();
    copy = base->clone();
    std::printf("%d %d %d %d\n", second->d, static_cast<Further *>(second)->f, copy->b, static_cast<Further *>(copy)->f);
    delete second;
    delete copy;

    BothMaker bothMaker;
    MostMaker mostMaker;
    LastMaker lastMaker;
    Maker *makers[] = {&bothMaker, &mostMaker, &lastMaker};
    for (Maker *m : makers) std::printf("%d %d; ", m->make()->right, m->number());
    std::printf("\n");
    BothMaker *bothMakers[] = {&bothMaker, &mostMaker};
    for (BothMaker *m : bothMakers) std::printf("%d %d %d; ", m->make()->both, m->make()->right, m->number());
    AbstractMaker *abstract = &lastMaker;
    std::printf("%d %d %d\n", mostMaker.extra(), abstract->after(), abstract->make()->both);
    Right *(Maker::*pointer)() = &Maker::make;
    std::printf("%d\n", (makers[1]->*pointer)()->right);

    Bottom bottom;
    Middle middle;
    Top *top = &bottom;
    Middle *half = &bottom;
    std::printf("%d %d %d\n", top->up() == top, half->up() == half, half->up()->middle);
    top = &middle;
    std::printf("%d %d\n", top->up() == top, top->up()->top);

    Node<int> node;
    node.value = 5;
    base = &node;
    copy = base->clone();
    std::printf("%d %d\n", copy->b, static_cast<Node<int> *>(copy)->value);
    delete copy;
    return 0;
}
