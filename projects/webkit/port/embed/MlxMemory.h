// The browser's own memory (PORT.md, "Memory"): how much it is, what it is
// made of, and when some of it is given back.
#pragma once

#include <wtf/Seconds.h>
#include <wtf/text/ASCIILiteral.h>

namespace WebCore {

namespace MlxMemory {

// Under the leak check (MLX_LEAK_CHECK, or watched by MLX Observatory):
// WebKit's own heap takes its blocks from the watched one, so that the
// memory file names who asked for each. First in main, before anything of
// WebKit is asked for memory; nothing without the check.
void watchBlocks();

// Bounds the caches and starts the watch (once; on the main thread, before
// the first page).
void watch();

// How often the watch looks, once it is started: every five seconds, for a
// test more often.
void setLengthOfLook(Seconds);

// A page is gone: another is in its place, or its tab is closed. What it
// leaves is given back when it had the time to go.
void pageGone();

// What the process's memory is made of, on standard error, a line a part
// (MLX_TRACE_MEMORY=SECONDS writes it that often; the main thread's).
void report(ASCIILiteral when);

} // namespace MlxMemory

} // namespace WebCore
