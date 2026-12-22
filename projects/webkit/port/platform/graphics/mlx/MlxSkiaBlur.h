// Skia's blur engine for the port (SkiaBlurMlx.cpp). Skia's own raster
// engine is compiled under the name SkiaRasterBlurEngine
// (projects/webkit/skia.mlx, sourceFlags()), and the port defines
// SkBlurEngine::GetRasterBlurEngine(), which Skia's image filters ask, in
// its place: the class is declared here with both.
#pragma once

#if USE(SKIA)
#ifdef SkBlurEngine_DEFINED
#error "MlxSkiaBlur.h comes before SkBlurEngine.h"
#endif

WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_BEGIN
// (In the class: `static const SkBlurEngine* GetRasterBlurEngine();`.)
#define GetRasterBlurEngine GetRasterBlurEngine(); static const SkBlurEngine* SkiaRasterBlurEngine
#include "src/core/SkBlurEngine.h"
#undef GetRasterBlurEngine
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_END

#endif // USE(SKIA)
