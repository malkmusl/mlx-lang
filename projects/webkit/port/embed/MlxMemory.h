// The browser's own memory (PORT.md, "Memory"): how much it is, what it is
// made of, and when some of it is given back.
#pragma once

#include <wtf/text/ASCIILiteral.h>

namespace WebCore {

namespace MlxMemory {

// Bounds the caches and starts the watch (once; on the main thread, before
// the first page).
void watch();

// A page is gone: another is in its place, or its tab is closed. What it
// leaves is given back when it had the time to go.
void pageGone();

// What the process's memory is made of, on standard error, a line a part
// (MLX_TRACE_MEMORY=SECONDS writes it that often; the main thread's).
void report(ASCIILiteral when);

} // namespace MlxMemory

} // namespace WebCore
