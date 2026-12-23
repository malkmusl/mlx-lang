// The port's versions of Skia's glyph masks, row blends and fills
// (SkiaRoutinesMlx.cpp) and of its pipeline's stages (SkiaPipelineMlx.cpp),
// installed once, before anything is painted (MlxPlatformStrategies).
#pragma once

namespace WebCore {

void installMlxSkiaRoutines();

} // namespace WebCore
