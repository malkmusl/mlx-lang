from ed import Doc
d = Doc('SMART-RUNTIME.md')

# --- 3.1
d.rep("""  a pair from the cache before it maps one. An ending thread gives back
  what it touched beyond 64 KiB of each mapping with a waiting discard
  (1.7; at most two calls, and for a retiring worker few processors still
  run the process), puts its pair into the cache, and calls
  `thread_exit(value, 0, 0)`; the pair is taken again only once its exit
  word reads 0 (the thread is off the stack).""",
"""  a pair from the cache before it maps one. An ending thread gives back
  what it touched beyond 64 KiB of each mapping with a waiting discard
  (1.7; at most two calls, and for a retiring worker few processors still
  run the process), **marks its node ended under its scope's word when it
  is a Safe Thread** (2.6: from then on no canceller touches its block),
  takes its arena out of the registry, puts its pair into the cache, and
  calls `thread_exit(value, 0, 0)`; the pair is taken again only once its
  exit word reads 0 (the thread is off the stack).""")

d.rep("""`Thread(T).join` is a `sibling` wait on the parking
  lot (cancellable: the thread grants it when its body returned), then the
  short wait for the exit word. The result is in the start block, which
  the scope frees after the join. A second `join` traps, as a
  `Handle`'s does (IF 7).""",
"""`Thread(T).join` is a `sibling` wait on the parking
  lot (cancellable: the thread grants it when its body returned), then the
  short wait for the exit word. The result and the thread's node are in
  the start block, which the scope frees after the join. A second `join`
  traps, as a `Handle`'s does (IF 7). A result or an error nobody joined:
  2.6.""")

# --- 3.2 block layout
d.rep("""| 1-2 | +64 | registry key (r14), stack bounds, native id; held lock levels and count; `taskDepth`, `liveTasks`; `currentScope` and current job; outside slot; the mark of `std.thread.Turns`; crash context; the debug heap's freed list; heap cache (S4) | the owner only |""",
"""| 1-2 | +64 | registry key (r14), stack bounds, native id (asked of the kernel once, at the thread's start: `std.thread.id()` is a load); held lock levels and count; `taskDepth`, `liveTasks`; `currentScope`, the current job and the **told** byte (2.6), saved and restored together where tasks nest; outside slot; the mark of `std.thread.Turns`; crash context; the debug heap's freed list | the owner only |""")

d.rep("""| 4 | +256 | exit state; the current job's id for Observatory's sampler | the owner; read by others |""",
"""| 4 | +256 | exit state; the current job's id for Observatory's sampler | the owner; read by others |
| 5-10 | +320 | the heap cache (3.5, S3): a list head and a count for each of the heap's 22 classes | the owner only |

The block is a sealed type of `std.thread`'s home (2.3); what std.task
and std.sync keep in it they reach through its `pub unsafe fn`s.""")

d.rep("""an arena allocation; on a heap allocation only with the later thread cache
(S4, under 8.1's budget) and in debug runs. The probe `rt/identity.mlx`
(0.2) builds exactly these pieces in today's language.""",
"""an arena allocation, and never on a heap allocation through the plain
`Allocator`; on one through `std.mem.shared` (3.5, S3) and in debug
runs. The probe `rt/identity.mlx`
(0.2) builds exactly these pieces in today's language.""")

d.rep("""**A foreign thread** takes std's global, locked paths: the heap without a
thread cache, no lock levels (its locks still lock), the crash context of
the process; `task.scope` runs its tasks inline with no reset (2.3);
`task.checkpoint` never cancels. Two threads never use one block.""",
"""**A foreign thread** takes std's global, locked paths: the heap without a
thread cache, no lock levels (its locks still lock), the crash context of
the process, its id from the kernel (`thread_self`) at each ask;
`task.scope` runs its tasks inline at their spawn with no reset (2.3);
`task.checkpoint` never cancels. Two threads never use one block.""")

# --- 3.3 Lazy
d.rep("""contents or a `Box` kept in a struct field leaks its memory when the
struct goes, as in sequential Mlx. What must not leak cannot be put
there: a `Guard` is never a field (E7011), and a thread belongs to a
scope.""",
"""contents or a `Box` kept in a struct field leaks its memory when the
struct goes, as in sequential Mlx. What must not leak cannot be put
there: a `Guard` is never a field (E7011), and a thread belongs to a
scope. At module level a `Channel` or a `Shared` lives in a `Lazy` (its
`init` allocates and can fail, which no module-level initializer can; IF
5.3, `Lazy.tryGet`); std's own module-level channels (the reporter's,
6.2) are written so.""")
d.save()
