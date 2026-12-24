// The port's integer stages of Skia's raster pipeline (SkiaPipelineMlx.cpp).
#pragma once

#if USE(SKIA)
#include <cstddef>

namespace WebCore {

// Sets them in SkOpts; Skia's pipelines of those stages alone run in them
// from then on. (Part of installMlxSkiaRoutines().)
void installMlxSkiaPipeline();

// Something that calls WORK with CONTEXT and each part below COUNT once, on
// this thread and others, and returns when all of it is done. Large areas
// are painted with it, their rows in parts: the same pixels, sooner. None (as
// it is until one is set): each thread paints its own alone.
using MlxSkiaWorkSharer = void (*)(size_t count, void (*work)(void* context, size_t part), void* context);
void setMlxSkiaWorkSharer(MlxSkiaWorkSharer);

// Sets one that has the machine's other processors help
// (SkiaPipelineWorkersMlx.cpp).
void startMlxSkiaPipelineWorkers();

// MLX_TRACE_PIPELINES=SECONDS: what the pipelines cost, by their stages, on
// standard error (SkiaPipelineTraceMlx.cpp).
void traceMlxSkiaPipelines();

} // namespace WebCore

#endif // USE(SKIA)
