from ed import Doc
d = Doc('SMART-INTERFACE.md')

d.block("**For SMART-RUNTIME.md's next reviser** (what the language side's round", "Still open on both sides:",
"""**Taken by the runtime side in its round 3.** The eleven points this
section held for SMART-RUNTIME.md's reviser are in that document now:
`@shared` declarations for std's self-synchronized state outside the
closure (its 5.1, 5.3); a declared kind on every std function that waits
(2.2); T3 as E7004; three homes and `pub unsafe fn` between them, with
`Thread(T).adopt` in `std/src/thread.mlx` (2.3); examples that bind
their guards and move by `deinit`; module-level channels in a `Lazy`
(3.3); the reset a run of an each body (2.3, and IF 9.6); S3 after L7
(7.1); the tag check against std's Wayland code (5.3); the two new lists
of `mlx-codemap threads` (6.3); frames above 32 KiB against the worker's
stack (2.3, 7.3).

**For SMART-LANG.md's next reviser** (what the runtime side's round 3
changed under that document, which it did not edit; each is decided in
this file or in SMART-RUNTIME.md as cited):

1. **L6's serial std.task runs a task at its spawn** (IF 5.1, IF 10).
   SMART-LANG 8 (L6) says "a task runs at its join, or at the scope's
   end": with that order a scope body that waits for its task in a
   `sibling` wait (a channel `receive` on the main thread, which a
   thread may make) hangs, and the fixture both sides share for it
   (`task_one_processor`) fails on the serial implementation. At the
   spawn is always right: a task cannot wait for the body (E7018).
2. **Step names**: `X0` is mlxlibc's pthreads on the native calls (after
   K2), `X1` the kernel's Linux layer; `K2d` hands placed addresses out
   again. SMART-LANG 6.1 and 9 say "X1" for mlxlibc's `thread_create`.
3. **The closure's 86 written globals are not all wrapped**: 69 are made
   safe and their accesses put inside `unsafe`; 17 are left unwrapped on
   purpose (std.turns' 3, the frame timeline's 9 in `diagnostics.mlx`,
   `upcalls.mlx`'s 5), so that R5 refuses a thread entry that reaches
   them (SMART-RUNTIME 5.2). The rule of SMART-LANG 4.8 (an access of a
   closure module's global inside `unsafe`) is unchanged; its text and
   2.5 say "the closure's 86". A fixture each: a `@Thread` body that
   reaches a frame-timeline function, and one that registers an upcall
   handler, are E7008.
4. **How `thread_check` levels an untyped `Lock`.** `Scope.spawn`, a
   scope's open and close, `Handle.join` and `Channel.trySend` take inner
   words of std.task and std.sync (untyped `Lock`, `blocking(bounded)`,
   no level; the pool's is held over one `thread_create`, the scope
   tree's nest top-down, SMART-RUNTIME 2.3, 2.6). IF 6 gives levels to
   typed locks and exempts the closure's. Decide: either such inner
   words are exempt like the closure's (they are held across no call
   out), or they count as `bounded` below every level, which makes a
   `spawn` under a `Mutex(T, LEAF)` guard E7017. Both can be built.
5. **A cancel is delivered once** (IF 5.1, IF 9.7): SMART-LANG 5.9's
   "cleanup is the normal error path" now includes cleanup that waits in
   the kernel; `checkpoint()` keeps answering `Cancelled`.
6. **An unjoined Safe Thread's error** has the task rule, and an error
   returned after the scope's end asked the thread to stop is dropped
   (IF 5.1). SMART-LANG 5.8 and 5.11 state the task rule only.
7. **`SharedAllocator.allocator()`** (IF 5.3): a plain, LOCAL `Allocator`
   over the shared heap, made by a class cast inside std's `unsafe`. It
   is what lets a `std.ArrayList` in a task body use the heap's cache a
   thread. Check it against the class rules; the result must not be
   capturable or sendable (it is LOCAL by its `*anyopaque`).
8. **The discard has no flag** (IF 8, IF 9.6): SMART-LANG 7.2 and 11 name
   "the discard of IF 9.6", which stands; nothing to change but any
   mention of a flag.
9. **Costs for SMART-LANG 11**: per item of a `parallel_*` one store (the
   reset a run); a spawn may be a `thread_create` (no worker parked, the
   pool below its target) or run inline; per heap allocation through
   `std.mem.shared` no lock, through `std.heap`'s plain allocator one
   lock for all threads (SMART-RUNTIME 8.2).
10. **`std.thread.id()` is a load**; `thread_get`'s "compatibility id" is
    gone (IF 8).
11. **SMART-LANG 1.1's fact "every page-allocator block above the tiny
    limit is a mapping of its own"** stays true of the page allocator;
    the heap keeps its large blocks' mappings in a process with threads
    and hands them out again as their last user left them (SMART-RUNTIME
    3.5), which is O2 (a)'s reuse and nothing new.

""")

d.rep("""Still open on both sides: typed registration of upcall handlers
(SMART-LANG O3); contained traps (O1; SMART-RUNTIME 8.3), now also for a
failed tag check.""",
"""Still open on both sides: typed registration of upcall handlers
(SMART-LANG O3; until then `upcalls.mlx`'s globals are left unwrapped, so
a thread entry cannot register one); contained traps (O1; SMART-RUNTIME
8.3), now also for a failed tag check.""")

# --- IF 13: append the runtime side's round-3 list
d.s = d.s.rstrip("\n") + """

### Changed by the runtime side, round 3

By SMART-RUNTIME.md's reviser, answering the round-2 critic of that
document (its F1 to F11). Only the native calls, the kernel's
mechanisms, std's implementation and the plan's order were touched; the
language's decisions of round 3 were followed. Each with its reason, for
the language side's next reviser; what that document should change is
in IF 12.

1. **IF 8, call 16: the discard flag (4) is retired; one rule stands in
   its place.** A call that drops present pages and leaves their
   addresses usable returns only when every processor that runs the
   process has answered: flag 1 over mapped pages (what mlxlibc's
   `mmap(MAP_FIXED)` and `madvise` and the kernel's Linux layer send),
   and the break lowered. *Why:* the flag covered one such call; the
   other two lost a write the same way (the critic's F2,
   `crit2/fixedmap.mlx`). IF 9.6 names the discard by what it is.
2. **IF 8, call 88: `interrupted` is "an event the process can take,
   brought to its event thread where it is sent"**, and an outcome is
   handed out once. *Why:* nothing made a thread in a word wait ready
   for an event, so kill, Ctrl-C and every signal waited for a join or a
   lock to end by itself (F1); and an upcall handler's first wait could
   get the interrupted call's result.
3. **IF 8, calls 88, 91, 99: an id names a thread of the caller's
   process**; another's is `not_found`. *Why:* ids are unique in the
   whole system, and nothing said a program could not alert, yield to or
   boost another program's thread (F11).
4. **IF 8, call 95: no compatibility id.** *Why:* it put Linux's tid
   into the native table; the kernel's Linux layer keeps its tids in its
   own records and mlxlibc derives its own from the native id (F11).
5. **IF 8, call 101: the kernel alone writes the spare word**, with one
   atomic add; std writes the pool word alone. *Why:* the row had both
   sides writing one word (F11).
6. **IF 5.1: a task that cannot be queued runs inline at the spawn**,
   with the cases listed; L6's serial implementation the same (IF 10).
   *Why:* "at its spawn or its join" hangs a scope body that waits for
   the task in a `sibling` wait, and with a pool that has no worker to
   give that is every such program (F4).
7. **IF 5.1, IF 6, IF 9.7: a cancel is delivered to a task once**; the
   waits of a told task are plain waits. *Why:* the wrapper refused
   every kernel wait under a cancelled scope, so cleanup could not
   flush, write or send (F6). On Linux the thread that set the cancel
   confirms its signals: the thread round 2 named for it may be parked.
8. **IF 5.1: an unjoined Safe Thread's error** follows the task rule; an
   error returned after the scope's end stopped the thread is dropped.
   *Why:* unspecified before (F11); and without the second half every
   scope with a long-lived thread would return `Cancelled`.
9. **IF 5.2: `std.thread.id()` reads the thread block.** *Why:* a kernel
   entry a call where a load serves (sql's recursive mutex asks at every
   `enter`, F11).
10. **IF 5.3: `SharedAllocator.allocator()`**, and the note that the
    cache a thread is behind `std.mem.shared` only. *Why:* a cache on
    `std.heap`'s plain path costs every program a load and a branch an
    allocation, which the budget for single-threaded programs forbids;
    behind the shared allocator it costs them nothing, and today's
    containers reach it through this one function (F5).
11. **IF 9.1: the hole stays also when addresses are handed out again**
    (only a whole placed mapping is, K2d).
12. **IF 9.6: the fill word goes back after every run of an each body.**
    *Why:* once a chunk, a `parallel_for` took an arena that depended on
    the number of workers and trapped with none (F7); the language's 2.4
    already gives the argument a run.
13. **IF 10**: K2 says what it holds now (fetch once; drops in place;
    events against word waits); K2c polls only after a change; **K2d**
    (address reuse) is a step of its own before pools are measured wide,
    and K6 keeps the descriptor table only; S1 names the closure's own
    lock code and the 69/17 split; S2 brings `std.mem.shared`; S3 the
    park protocol and the cache; **X0** (mlxlibc's pthreads) is split
    from X1 and needs K2 only; K5 starts with wake lists on the objects.
    *Why:* S1 as written put a C0 builtin into closure modules (F8); C
    and C++ threads, the third native model, waited behind the Linux
    layer (F9); the costs of polled waits and of address use had no
    step (F5, F10).
14. **IF 1, IF 12**: the step names; IF 12 closes the eleven points for
    the runtime side and lists eleven for the language side.
"""
d.save()
