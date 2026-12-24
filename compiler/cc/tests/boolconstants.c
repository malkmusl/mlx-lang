/* A constant converted to _Bool is 1 when it is not zero (C11 6.3.1.2),
   whatever its low byte: in the initializer of an object with static
   storage, its elements, members and bit-fields, and in a cast. */
#include <stdbool.h>
#include <stdio.h>
enum Flags { Small = 1, Big = 0x100, Huge = 0x10000, All = Small | Big | Huge };
struct Entry { bool wide; int id; bool narrow : 1; bool other : 1; };
union Either { bool yes; int number; };
int object;
int function(void) { return 1; }
const bool hasBig = All & Big;
static const bool nonZero = 256;
bool global = All & Huge;
const bool half = 0.5;
const bool minusZero = -0.0;
const bool farAway = 0x100000000;
bool address = &object;
bool named = function;
bool nothing = (void *)0;
static bool list[] = { 256, 0x10000, 2, 0, 1, 0.001f };
static const struct Entry entries[] = { { All & Big, 1, Big, Small }, { All & Huge, 2, 0, Huge }, { .id = 3, .other = 2 } };
static union Either either = { 0x4000 };
static const int casts[] = { (bool)Big, (bool)0.25 + 1, !(bool)Huge, (bool)&object };
char room[(bool)Big + 1];
static bool local(void) { static const bool b = 0x200; return b; }
static bool computed(int flags) { const bool b = flags & Big; return b; }
int main(void) {
    volatile int all = All;
    printf("%d %d %d %d %d %d\n", hasBig, nonZero, global, half, minusZero, farAway);
    printf("%d %d %d %d\n", address, named, nothing, either.yes);
    printf("%d %d %d %d %d %d\n", list[0], list[1], list[2], list[3], list[4], list[5]);
    for (int i = 0; i < 3; i++) printf("%d %d %d %d\n", entries[i].wide, entries[i].id, entries[i].narrow, entries[i].other);
    printf("%d %d %d %d %d\n", casts[0], casts[1], casts[2], casts[3], (int)sizeof room);
    printf("%d %d\n", local(), computed(all));
    return 0;
}
