// The port's integer stages of Skia's raster pipeline (SkiaPipelineMlx.cpp).
#pragma once

#if USE(SKIA)

namespace WebCore {

// Sets them in SkOpts; Skia's pipelines of those stages alone run in them
// from then on. (Part of installMlxSkiaRoutines().)
void installMlxSkiaPipeline();

} // namespace WebCore

#endif // USE(SKIA)
