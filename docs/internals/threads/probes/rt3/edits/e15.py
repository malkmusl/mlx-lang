from ed import Doc
d = Doc('SMART-RUNTIME.md')

# --- 5.1 table
d.rep("""| O | 28 | a once flag | `std.sync.Once` or `Lazy` |
| L | 18 | a lock word of its own (spinning) | `std.sync.Lock` |
| A | 9 | written with atomics already | `@shared` with its atomics (after L3) |
| K | 47 | a cache filled while running | under its lock (most have one) or per thread |
| M | 190 | other written state | by hand: the runtime's own (5.2, 5.3); per-call scratch becomes locals; a loop's or UI's state belongs to its thread, and R5 refuses a task that reaches it |""",
"""| O | 28 | a once flag | outside the closure `std.sync.Once` or `Lazy` (from L3 the flag and what it guards are one `Lazy(T)`); in the closure a state word of its own (3.4) |
| L | 18 | a lock word of its own (spinning) | outside the closure `std.sync.Lock`, and from L3 **what it guards is declared `@shared(T)`** and accessed inside `unsafe` under it; in the closure its own lock on the seam (3.4) |
| A | 9 | written with atomics already | `@shared` with its atomics (after L3) |
| K | 47 | a cache filled while running | under its lock (most have one), declared `@shared(T)` from L3, or per thread |
| M | 190 | other written state | by hand: the runtime's own (5.2, 5.3); per-call scratch becomes locals; a loop's or UI's state belongs to its thread, and R5 refuses a task that reaches it |

**`unsafe` exempts a global from R5 in the closure modules only**
(SMART-LANG 4.8). Everywhere else in std a global that trusted code
synchronizes itself must say so in its type: declared `@shared(T)`,
accessed directly inside `unsafe` under its lock. A plain global wrapped
in `unsafe` is E7008 for a task that reaches it. So the L, K and O rows
above have two stages outside the closure: S1 gives them real locks
(they spin on brixOS today), and at L3 their declarations change; both
are done before L7 makes R5 strict for tasks, and before L6 for what a
Safe Thread's body reaches.""")

# --- 5.2
d.block("So step S1 does two things for each: it makes the global actually safe", "Until strict R5 exists, `mlx-codemap reach` from each spawn site lists the",
"""So step S1 decides for each of the 86, and the table says which:

- **made safe and wrapped (68):** the global is made safe under threads
  (the column says how, in today's syntax), and its accesses go inside
  `unsafe { }`, R5's exception for the closure, a function at a time (the
  compiler carries the unsafe ranges into the LIR at block granularity
  from L1, SMART-LANG 8). A task or a Safe Thread may reach it.
- **left unwrapped (18):** the global belongs to one thread, and nothing
  is done to it. A thread entry that reaches it is refused (E7008; for
  `std.turns` E7015 first). Wrapping these would turn a refusal into a
  race.

S1's edits keep the names tables T2 and T3 list (IF 4: `fillWord`, `used`,
`left`, `beginAt`, `moveFill`, `heap.pointer`, the types `Heap` and
`Turns`). The wrapping changes no code: the probe
`rt/plain.mlx`/`rt/wrapped.mlx` gives byte-identical `.text` at `-O0` and
`-O2` (0.2). The locks and once flags named below are the closure's own
(3.4), never `std.sync`'s.

| Module | Globals (use sites) | S1 | Made safe under threads by |
|---|---|---|---|
| `heap.mlx` | `heap`, `words`, `own`, `ownState`, `ownWatch` (18) | wrapped | `make` (`heap.mlx:69-86`, already a compare-exchange on a state word) publishes `heap`/`words` with a release store and reads them with an acquire load (old builtins, closure-safe); the loser's `linux.thread.yield()` becomes `pages.yield()` (native `thread_yield`) |
| `general_purpose_allocator.mlx` (the heap's lock) | none (the lock word is in the heap) | — | its own lock, waiting through `pages.sleepOn`/`wakeOne` (native words on brixOS) instead of Linux's futex called directly (`:100-115`, a busy spin on brixOS today); the large path outside it (3.5) |
| `tinypage_allocator.mlx` | `region` (8) | wrapped | set once by compare-exchange; its header's lock word already waits through `pages.sleepOn` |
| `page_allocator.mlx`, `debug_allocator.mlx` | `watchAlloc`, `watchFree`, `pageWatcher` (16) | wrapped | kept as words: written with a release store by `watch`/`unwatch` (std.leaks' start), read with an acquire load at every block |
| `leaks.mlx` | 14 globals (97) | wrapped | only with `MLX_LEAK_CHECK=1`: its recording under one lock word of its own, the snapshot writer one at a time |
| `crash.mlx`, `crash_os.brixos.mlx` | 40 globals (131) | wrapped | the report's state under the existing `reportingThread` gate (`crash.mlx:159,285`), whose id becomes the native id (`threadId()` answers 1 on brixOS today, `crash_os.brixos.mlx:38`); `arenaBase`/`arenaRoom` and the context per thread, from the block through the hook (3.2); the symbol caches under the gate |
| `host.brixos.mlx` | `remembered`, `cookies`, `primed`, `infoScratch`, `selfUser` (22) | wrapped | the descriptor tables under a lock word of the module's own; `primed` a state word with a compare-exchange; `infoScratch` a local |
| `turns.mlx` | `located`, `releasedTurns`, `residency` (10) | **left** | nothing: the module is the main thread's (IF 4, T4). E7015 keeps every thread entry out of it; threads and tasks use `std.thread.Turns` (2.6) |
| `diagnostics.mlx` | 10 frame-timeline globals (62) | **left** | nothing: the timeline belongs to the thread that draws. A task or a Safe Thread that reaches `diagnostics`' frame functions is E7008; a renderer on a Safe Thread waits for a timeline a thread (not planned) |
| `upcalls.mlx` | `handlers`, `handled`, `queued`, `installed`, `takenRecords` (15) | **left** | nothing: handlers are registered by the main thread, and the rest is used inside the upcall, which the kernel runs one at a time per process and which is no thread entry (SMART-LANG O3). A thread entry that registers a handler is E7008 |

""")

# --- 5.3
d.block("### 5.3 The rest of std's mutable state", "---\n\n## 6. Observatory",
"""### 5.3 The rest of std's mutable state

| Global | Where | Under threads |
|---|---|---|
| sql: `lock`/`threadId` that spin and say 1 | `std/src/sql/os.brixos.mlx:27-38` | `std.sync.Lock`; `threadId` is `std.thread.id()`, a load from the thread block (3.2), not a kernel entry (on Linux it is a `gettid` call an `enter` today, `sql/os.mlx:35`, and becomes the same load) |
| fontconfig, shaping, unicode, sql: private heaps and locks (`fontconfig/mem.mlx` futex direct; `shaping/memory.mlx` spin; `unicode/collation.mlx:516-523` spin) | | one `std.sync.Lock` for all of them in S1; from L3 the heaps and tables they guard are `@shared(T)` (5.1) |
| per-call scratch kept in globals (`unicode/breaks.mlx`, `unicode/format/number/skeleton.mlx` `scratch`, `sql/query.mlx` `decimalBuffer`) | | locals, or the thread block's slots: a data race today the moment two threads format numbers |
| ui: `scheme.current/known/fallback` | `std/src/ui/scheme.mlx:34-55` | the UI thread's (documented); a `Frozen` snapshot for tasks |
| wayland backend: `loops`, `knownEnvironment` | `std/src/wayland/transport/backend.brixos.mlx` | the event loop's thread |
| build: `arenaBase`, `arenaPoison`, `cache.memo` | `std/src/build.mlx`, `build/cache.mlx` | the runner's main thread |

Lock code exists in eight places today, and on brixOS every one of them
spins: the kernel's Linux layer has no futex and `pages.brixos.mlx`'s
`sleepOn` returns at once. **Four are in the closure** (the heap, the
tiny pages, the debug allocator, diagnostics' log): they keep their own
code and wait through the seam (3.4). **Four are outside** (fontconfig,
sql, shaping, unicode): they become `std.sync.Lock` in S1.

One more thing reaches std's own code with the safe-thread regime (IF 7,
IF 9.9): a by-value read of a member of a tagged union that holds an
address is checked against the tag. std's tagged unions are the
generated Wayland modules', read by value at their decode sites
(SMART-LANG 1.4), so nothing there changes; new std code that takes the
address of a payload or stores into one does it on a bound copy or
inside `unsafe`.

""")
d.save()
