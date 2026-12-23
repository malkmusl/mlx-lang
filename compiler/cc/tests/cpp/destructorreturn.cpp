// `return;` in a destructor's body: the members and the bases are
// destroyed all the same ([class.dtor]). They were not, and what they held
// stayed: WebCore's AttributeChangeInvalidation keeps a Ref<Element>, so
// every element a script gave an attribute before it was in the page lived
// for ever, a video's player with its threads among them.
#include <cstdio>
#include <initializer_list>

static int live;
struct Hold {
    Hold() { ++live; }
    Hold(const Hold &) { ++live; }
    ~Hold() { --live; }
};
static int ran;

struct Inside {
    bool on;
    Hold held;
    Inside(bool on) : on(on) {}
    ~Inside() { if (!on) return; ++ran; }
};
struct Outside {
    bool on;
    Hold held;
    Outside(bool on) : on(on) {}
    ~Outside();
};
Outside::~Outside()
{
    if (!on)
        return;
    ++ran;
}
struct Derived : Hold {
    bool on;
    Derived(bool on) : on(on) {}
    ~Derived() { if (!on) return; ++ran; }
};
struct Virtual {
    bool on;
    Hold held;
    Virtual(bool on) : on(on) {}
    virtual ~Virtual() { if (!on) return; ++ran; }
};
struct Below : Virtual {
    Hold second;
    Below(bool on) : Virtual(on) {}
    ~Below() override { if (on) return; ++ran; }
};
struct Shared : virtual Hold {
    bool on;
    Hold held;
    Shared(bool on) : on(on) {}
    ~Shared() { if (!on) return; ++ran; }
};
// The body's own objects, from inside loops and a switch.
struct Deep {
    bool on;
    Hold held;
    Deep(bool on) : on(on) {}
    ~Deep()
    {
        Hold outer;
        for (int i = 0; i < 3; ++i) {
            Hold inner;
            switch (i) {
            case 1: {
                Hold innermost;
                if (!on)
                    return;
                break;
            }
            default:
                break;
            }
            while (true) {
                if (on && i == 2)
                    return;
                break;
            }
            ++ran;
        }
        ++ran;
    }
};
// A lambda's return and a local class's destructor's are their own.
struct Nested {
    bool on;
    Hold held;
    Nested(bool on) : on(on) {}
    ~Nested()
    {
        struct Local {
            Hold held;
            bool on;
            ~Local() { if (on) return; ++ran; }
        };
        Local local { {}, on };
        auto early = [&] { if (on) return; ++ran; };
        early();
        if (!on)
            return;
        ++ran;
    }
};
// A template's, read when it is used in another destructor.
template<class T> struct Generic {
    T on;
    Hold held;
    Generic(T on) : on(on) {}
    ~Generic() { if (!on) return; ++ran; }
};
struct User {
    bool on;
    Generic<bool> held;
    User(bool on) : on(on), held(on) {}
    ~User() { if (on) return; { Generic<int> more(1); } ++ran; }
};
struct Last {
    bool on;
    Hold held;
    Last(bool on) : on(on) {}
    ~Last() { ++ran; return; }
};

// The constant evaluator goes on past the body too.
struct Count {
    int *at;
    constexpr ~Count() { *at += 100; }
};
struct Counted {
    int *at;
    Count count;
    constexpr Counted(int *at) : at(at), count { at } {}
    constexpr ~Counted()
    {
        for (int i = 0; i < 5; ++i) {
            while (true) {
                if (i == 2)
                    return;
                break;
            }
            *at += 1;
        }
        *at += 1000;
    }
};
constexpr int counted()
{
    int n = 0;
    { Counted c(&n); }
    n *= 2;
    return n;
}
static_assert(counted() == 204);

template<class T> void test(const char *name)
{
    printf("%s", name);
    for (bool on : { false, true }) {
        live = ran = 0;
        { T object(on); }
        printf(" %d %d", live, ran);
        T *made = new T(on);
        delete made;
        printf(" %d %d", live, ran);
    }
    printf("\n");
}

int main()
{
    test<Inside>("inside");
    test<Outside>("outside");
    test<Derived>("derived");
    test<Virtual>("virtual");
    test<Below>("below");
    test<Shared>("shared");
    test<Deep>("deep");
    test<Nested>("nested");
    test<Generic<bool>>("generic");
    test<User>("user");
    test<Last>("last");
    int (*volatile call)() = counted;
    printf("counted %d %d\n", counted(), call());
}
