#include "shared.h"
#include <string.h>

// (What was made, sorted at the end: the order of a template's static
// members among the others is the compiler's.)
static const char *names[64];
static int made;
int next(const char *what) {
    names[made] = what;
    return ++made * 100;
}

void a_adds() { add(); own.entries++; }

int main() {
    a_adds();
    b_adds();
    for (int i = 0; i < made; i++) {
        for (int j = i + 1; j < made; j++) {
            if (strcmp(names[i], names[j]) > 0) { const char *t = names[i]; names[i] = names[j]; names[j] = t; }
        }
        printf("%s\n", names[i]);
    }
    printf("entries %d %d %d %d %d %d %d\n", inlineRegistry.entries, inlineArray[0].entries, inlineArray[1].entries, space::inner.entries, Holder::member.entries, Per<int>::instance.entries, of<char>.entries);
    printf("numbers %d %d %d, local %d, own %d\n", inlineNumber % 100, Holder::number % 100, Per<int>::number % 100, local().entries, own.entries);
    printf("aggregate %d %d %s\n", inlineEntry.last % 100, inlineEntry.last - inlineEntry.id, inlineEntry.registry.name);
    return 0;
}
