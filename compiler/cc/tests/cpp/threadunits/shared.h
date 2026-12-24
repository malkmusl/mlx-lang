// What two files see of each other's thread_local objects.
#pragma once
#include <cstdio>
#include <cstdlib>
#include <pthread.h>

// (When a file makes its own is open to a compiler, so only the balance is
// told.)
inline int live;
struct T {
    T* self = this;
    int v;
    T(int v) : v(v) { ++live; }
    ~T() { if (self == this) --live; self = nullptr; }
};
inline int by(int v) {
    static int runs;
    return ++runs ? v : 0;
}

// One object for each thread, whichever file uses it.
inline thread_local T shared(by(100));
template <class X> struct S {
    static thread_local X m;
};
template <class X> thread_local X S<X>::m { by(200) };
inline T* local() {
    static thread_local T l(by(300));
    return &l;
}

// b.cpp's, known here by their declarations only.
extern thread_local int plain, dynamic;
extern thread_local T object;
extern thread_local const T& bound;
extern "C" thread_local int named;
extern thread_local int numbers[];
struct C {
    static thread_local int number;
    static thread_local T member;
};
void other();

// A variable template's instance is one object too.
template <class X> X variable = X(by(12));
template <class X> thread_local X threaded = X(by(13));
template <class X> int zero;
void* variableOfB();
void* threadedOfB();
void* zeroOfB();
