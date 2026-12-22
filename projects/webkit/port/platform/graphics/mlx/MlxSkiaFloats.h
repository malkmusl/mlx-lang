// Included first in Skia's SkOpts.cpp, the raster pipeline's stages in
// floats (projects/webkit/skia.mlx's sourceFlags(), -include). Built for no
// vector registers they take the least and the greatest of two floats from
// the C library, several times a stage; these are its results without the
// call.
#pragma once

#include <math.h>

// Of a number and a NaN it is the number; of the two zeros, the second.
static inline float mlxSkiaLeast(float first, float second)
{
    return first < second || second != second ? first : second;
}

static inline float mlxSkiaGreatest(float first, float second)
{
    return first > second || second != second ? first : second;
}

#define fminf mlxSkiaLeast
#define fmaxf mlxSkiaGreatest
