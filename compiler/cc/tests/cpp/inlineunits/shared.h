// Included by both units: each object below is one for the program,
// constructed once, whichever unit's start comes to it first
// ([basic.def.odr], [basic.start.dynamic]).
#include <stdio.h>

void a_adds();
void b_adds();
int next(const char *what);

struct Registry {
    const char *name;
    int entries = 0;
    Registry(const char *name) : name(name) { next(name); }
};
struct Entry { int id; const Registry &registry; int last; };

inline Registry inlineRegistry("inline variable");
inline int inlineNumber = next("inline scalar");
inline Registry inlineArray[2] = {Registry("array, first"), Registry("array, second")};
inline Entry inlineEntry = {next("aggregate, first member"), Registry("aggregate, bound temporary"), next("aggregate, last member")};
namespace space { inline Registry inner{"namespace's inline variable"}; }

struct Holder {
    static inline Registry member{"static inline member"};
    static inline int number = next("static inline scalar");
};
template <class T> struct Per {
    static Registry instance;
    static int number;
};
template <class T> Registry Per<T>::instance("template's static member");
template <class T> int Per<T>::number = next("template's static scalar");
template <class T> inline Registry of{"variable template"};

// (One per unit, static.)
static Registry own("each unit's own");

inline Registry &local() { static Registry made("static local"); return made; }

inline void add() {
    inlineRegistry.entries++;
    inlineNumber++;
    inlineArray[1].entries++;
    inlineEntry.last++;
    space::inner.entries++;
    Holder::member.entries++;
    Holder::number++;
    Per<int>::instance.entries++;
    Per<int>::number++;
    of<char>.entries++;
    local().entries++;
}
