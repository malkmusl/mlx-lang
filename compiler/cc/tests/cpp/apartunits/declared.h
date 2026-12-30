// Inline functions declared here and defined in bodies.h, as WebCore's
// headers and their *Inlines.h are: a file that includes this one alone
// calls the definitions of a file that has both.
#pragma once
inline int scaled(int);
template<class T> T doubled(T);
struct Box {
    int value;
    int half() const;
    template<class T> T plus(T) const;
    static int made;
    int whole() const { return value; }
};
int fromA();
