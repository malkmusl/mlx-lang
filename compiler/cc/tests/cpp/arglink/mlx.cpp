// Our side, and what the two saw.
#include <cstdio>
#define OURS(name) mlx##name
#define THEIRS(name) gpp##name
#include "shared.h"

void gppCalls(unsigned long* seen);
void gppMoreCalls(unsigned long* seen);

int main()
{
    unsigned long theirs[CALLS], ours[CALLS];
    mlxCalls(theirs);
    mlxMoreCalls(theirs);
    gppCalls(ours);
    gppMoreCalls(ours);
    for (int i = 0; i < CALLS; i++) std::printf("%d: g++'s saw %lu, ours saw %lu\n", i, theirs[i], ours[i]);
    return 0;
}
