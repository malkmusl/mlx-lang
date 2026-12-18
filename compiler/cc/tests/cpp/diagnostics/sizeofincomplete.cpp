// sizeof of a call whose result holds a class declared only: the call is
// not evaluated, but sizeof needs its result, std::pair<Later, char>,
// whole, and the pair cannot be laid out without Later (g++: "has
// incomplete type"). Laid out at 1 byte it stayed so after Later's
// definition (a call then took the 40-byte pair in registers). A pointer
// to the class needs nothing of it: the sizeof of a unique_ptr and of a
// pair of a pointer before it are taken, as is decltype of the call.
#include <memory>
#include <utility>
class Later;
std::pair<Later, char> make();
int pointer = sizeof(std::unique_ptr<Later>);
int pointers = sizeof(std::pair<Later*, char>);
using Made = decltype(make());
int held = sizeof(make());
class Later {
    long words[4];
};
