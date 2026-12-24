// What Skia's raster pipelines cost, by the stages they are made of
// (MLX_TRACE_PIPELINES=SECONDS): every so many seconds, and where the
// program ends, a table on standard error: of each pipeline the pixels, the
// time they took and how many of them were not the port's (its integers,
// SkiaPipelineMlx.cpp) but Skia's floats. So what a page still has painted
// in floats, a call a pixel and a stage, is seen with its share.
#include "config.h"
#include "MlxSkiaPipeline.h"

#if USE(SKIA)
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_BEGIN
#include "src/core/SkOpts.h"
#include "src/core/SkRasterPipeline.h"
#include "src/core/SkRasterPipelineOpList.h"
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_END
#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <map>
#include <mutex>
#include <string>
#include <vector>

namespace WebCore {

namespace {

static const char* const names[] = {
#define M(op) #op,
    SK_RASTER_PIPELINE_OPS_ALL(M)
#undef M
};

struct Cost {
    uint64_t runs { 0 };
    uint64_t pixels { 0 };
    uint64_t inFloats { 0 };
    double seconds { 0 };
};

struct Trace {
    decltype(SkOpts::start_pipeline_highp) start;
    double every;
    std::mutex lock;
    // By the stages' functions: what says which they are.
    std::map<std::vector<const void*>, Cost> costs;
    double printed { 0 };
};
static Trace* s_trace;
static double now()
{
    return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();
}

static std::string stagesOf(const std::vector<const void*>& functions)
{
    std::string stages;
    for (const void* function : functions) {
        int op = 0;
        while (op < kNumRasterPipelineHighpOps && reinterpret_cast<const void*>(SkOpts::ops_highp[op]) != function)
            ++op;
        stages += stages.empty() ? "" : " ";
        stages += op < kNumRasterPipelineHighpOps ? names[op] : "?";
    }
    return stages;
}

static void print(Trace& trace)
{
    struct Line {
        const std::vector<const void*>* functions;
        const Cost* cost;
    };
    std::vector<Line> lines;
    double all = 0, floats = 0;
    for (const auto& [functions, cost] : trace.costs) {
        lines.push_back({ &functions, &cost });
        all += cost.seconds;
        if (cost.inFloats)
            floats += cost.seconds;
    }
    std::ranges::sort(lines, [](const Line& a, const Line& b) { return a.cost->seconds > b.cost->seconds; });
    fprintf(stderr, "skia pipelines: %.1f ms, those with pixels in floats %.1f ms\n", all * 1000, floats * 1000);
    if (lines.size() > 24)
        lines.resize(24);
    for (const auto& line : lines) {
        fprintf(stderr, "skia pipeline %4.1f %% %8.1f ms %9.3f Mpx %6.1f ns/px %8llu runs, %3.0f %% in floats: %s\n", line.cost->seconds / all * 100, line.cost->seconds * 1000, line.cost->pixels / 1e6,
            line.cost->seconds * 1e9 / line.cost->pixels, static_cast<unsigned long long>(line.cost->runs), line.cost->inFloats * 100.0 / line.cost->pixels, stagesOf(*line.functions).c_str());
    }
}

static void run(size_t left, size_t top, size_t right, size_t bottom, SkRasterPipelineStage* program, SkSpan<SkRasterPipelineContexts::MemoryCtxPatch> patches, uint8_t* tail)
{
    auto& trace = *s_trace;
    if (left >= right || top >= bottom)
        return;
    const auto* const end = reinterpret_cast<const void*>(SkOpts::just_return_highp);
    std::vector<const void*> functions;
    for (const auto* stage = program; reinterpret_cast<const void*>(stage->fn) != end; ++stage)
        functions.push_back(reinterpret_cast<const void*>(stage->fn));
    const uint64_t inFloats = mlxSkiaPixelsInFloats();
    const double before = now();
    trace.start(left, top, right, bottom, program, patches, tail);
    const double after = now();
    std::lock_guard locked(trace.lock);
    auto& cost = trace.costs[std::move(functions)];
    ++cost.runs;
    cost.pixels += (right - left) * (bottom - top);
    cost.inFloats += mlxSkiaPixelsInFloats() - inFloats;
    cost.seconds += after - before;
    if (!trace.printed)
        trace.printed = after;
    if (after - trace.printed < trace.every)
        return;
    trace.printed = after;
    print(trace);
}

} // namespace

void traceMlxSkiaPipelines()
{
    const char* seconds = getenv("MLX_TRACE_PIPELINES");
    if (!seconds || s_trace)
        return;
    s_trace = new Trace { SkOpts::start_pipeline_highp, std::max(1.0, atof(seconds)), { }, { } };
    // (Both are the port's by now, and so are the stages in both tables.)
    SkOpts::start_pipeline_lowp = SkOpts::start_pipeline_highp = run;
    atexit([] {
        std::lock_guard locked(s_trace->lock);
        print(*s_trace);
    });
}

} // namespace WebCore

#endif // USE(SKIA)
