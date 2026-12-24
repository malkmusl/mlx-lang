// What Skia's raster pipelines cost, by the stages they are made of
// (MLX_TRACE_PIPELINES=SECONDS): every so many seconds, and where the
// program ends, a table on standard error: of each pipeline the pixels, the
// time they took and whether the port's integer stages ran it
// (SkiaPipelineMlx.cpp) or Skia's floats. So what a page still has painted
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
    double seconds { 0 };
};

struct Trace {
    decltype(SkOpts::start_pipeline_lowp) integers;
    decltype(SkOpts::start_pipeline_highp) floats;
    double every;
    std::mutex lock;
    // By the stages' functions: what says which they are.
    std::map<std::vector<const void*>, Cost> costs[2];
    double printed { 0 };
};
static Trace* s_trace;
// (The integers' pipelines hand to the floats what they do not cover: that
// time is theirs.)
static thread_local bool s_inside;

static double now()
{
    return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();
}

static std::string stagesOf(const std::vector<const void*>& functions, bool floats)
{
    std::string stages;
    for (const void* function : functions) {
        const int count = floats ? kNumRasterPipelineHighpOps : kNumRasterPipelineLowpOps;
        const auto* known = floats ? SkOpts::ops_highp : SkOpts::ops_lowp;
        int op = 0;
        while (op < count && reinterpret_cast<const void*>(known[op]) != function)
            ++op;
        stages += stages.empty() ? "" : " ";
        stages += op < count ? names[op] : "?";
    }
    return stages;
}

static void print(Trace& trace)
{
    struct Line {
        bool floats;
        const std::vector<const void*>* functions;
        const Cost* cost;
    };
    std::vector<Line> lines;
    double seconds[2] { };
    for (int floats = 0; floats < 2; ++floats) {
        for (const auto& [functions, cost] : trace.costs[floats]) {
            lines.push_back({ !!floats, &functions, &cost });
            seconds[floats] += cost.seconds;
        }
    }
    std::ranges::sort(lines, [](const Line& a, const Line& b) { return a.cost->seconds > b.cost->seconds; });
    const double all = seconds[0] + seconds[1];
    fprintf(stderr, "skia pipelines: %.1f ms, in floats %.1f ms\n", all * 1000, seconds[1] * 1000);
    if (lines.size() > 24)
        lines.resize(24);
    for (const auto& line : lines) {
        fprintf(stderr, "skia pipeline %4.1f %% %8.1f ms %9.3f Mpx %6.1f ns/px %8llu runs %s: %s\n", line.cost->seconds / all * 100, line.cost->seconds * 1000, line.cost->pixels / 1e6,
            line.cost->seconds * 1e9 / line.cost->pixels, static_cast<unsigned long long>(line.cost->runs), line.floats ? "floats" : "integers", stagesOf(*line.functions, line.floats).c_str());
    }
}

template<bool floats> static void run(size_t left, size_t top, size_t right, size_t bottom, SkRasterPipelineStage* program, SkSpan<SkRasterPipelineContexts::MemoryCtxPatch> patches, uint8_t* tail)
{
    auto& trace = *s_trace;
    const auto start = floats ? trace.floats : trace.integers;
    if (s_inside || left >= right || top >= bottom) {
        start(left, top, right, bottom, program, patches, tail);
        return;
    }
    const auto* const end = reinterpret_cast<const void*>(floats ? SkOpts::just_return_highp : SkOpts::just_return_lowp);
    std::vector<const void*> functions;
    for (const auto* stage = program; reinterpret_cast<const void*>(stage->fn) != end; ++stage)
        functions.push_back(reinterpret_cast<const void*>(stage->fn));
    s_inside = true;
    const double before = now();
    start(left, top, right, bottom, program, patches, tail);
    const double after = now();
    s_inside = false;
    std::lock_guard locked(trace.lock);
    auto& cost = trace.costs[floats][std::move(functions)];
    ++cost.runs;
    cost.pixels += (right - left) * (bottom - top);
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
    s_trace = new Trace { SkOpts::start_pipeline_lowp, SkOpts::start_pipeline_highp, std::max(1.0, atof(seconds)), { }, { } };
    SkOpts::start_pipeline_lowp = run<false>;
    SkOpts::start_pipeline_highp = run<true>;
    atexit([] {
        std::lock_guard locked(s_trace->lock);
        print(*s_trace);
    });
}

} // namespace WebCore

#endif // USE(SKIA)
