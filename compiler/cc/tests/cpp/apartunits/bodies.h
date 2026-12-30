#pragma once
#include "declared.h"
inline int scaled(int x) { return x * 3; }
template<class T> T doubled(T x) { return x + x; }
inline int Box::half() const { return value / 2; }
template<class T> T Box::plus(T x) const { return value + x; }
inline int Box::made = 6;
// Declared and defined here: a file that calls it makes its own.
inline int hidden(int);
inline int hidden(int x) { return x - 1; }
