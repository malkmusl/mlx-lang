from ed import Doc
d = Doc('SMART-INTERFACE.md')

# --- status
d.rep("""it and changed it where the language decides a shared fact (IF 13,
"Changed by the language side, round 3"). IF 12 says what is open
between the sides now.""",
"""it and changed it where the language decides a shared fact (IF 13,
"Changed by the language side, round 3"). SMART-RUNTIME.md round 3
conforms to that and corrected the calls, the kernel's mechanisms and
std's implementation where its own critic showed them wrong (IF 13,
"Changed by the runtime side, round 3"). IF 12 says what is open
between the sides now.""")

# --- IF 1
d.rep("""- **Steps** are named as in IF 10: K (kernel), S (std), C0 and L
  (compiler), O (Observatory), N (Nebula), X (Linux compatibility).""",
"""- **Steps** are named as in IF 10: K (kernel), S (std), C0 and L
  (compiler), O (Observatory), N (Nebula), X0 (raw threads for C and
  C++: mlxlibc on the native calls), X1 (Linux compatibility).""")

# --- IF 5.1 semantics
d.rep("""- `spawn` never fails: a job record that cannot be allocated makes the
  task run inline at the spawn.""",
"""- `spawn` never fails. **A task that cannot be queued runs inline, at
  the spawn**: when no job record can be had; when the spawning thread
  has no deque (no outside slot left, a foreign thread, aarch64 before
  L11); and when no worker can be had for it and none is running a task
  (SMART-RUNTIME 2.3). Never "at its join" as the only chance: the
  scope's body may wait for the task in a `sibling` wait first, and a
  task cannot wait for the body (E7018). L6's serial implementation runs
  every task this way. A cancelled scope's task is dropped at the spawn.
- **A Safe Thread's error that nobody joined follows the task rule** when
  the thread returned it before its scope's end asked it to stop: it is
  the scope's first error (fail fast cancels the scope), or is counted by
  `scopeAll`. What a thread returns after the scope's end cancelled it
  (usually `Cancelled`) is dropped: stopping its long-lived threads does
  not turn a scope's value into an error.""")

d.rep("""- Check points: `checkpoint()`; between `parallel_*` chunks; before a
  queued task starts (`__drop` runs instead); a `kernel` wait of a task
  (std's wrapper returns `Error.Cancelled`). **A `bounded` wait is not a
  check point.**""",
"""- Check points: `checkpoint()`; between `parallel_*` chunks; before a
  queued task starts (`__drop` runs instead); a `kernel` wait of a task
  (std's wrapper returns `Error.Cancelled`). **A `bounded` wait is not a
  check point.**
- **A cancel is delivered to a task once.** Where std hands `Cancelled`
  to code under a cancelled scope (a check point, a `kernel` wait, a
  thread's `sibling` wait, a `join`, `parallel_try`, a nested scope's
  result) the running task is *told*; `Scope.cancel` tells its caller.
  A told task's later `kernel` and `sibling` waits are plain waits, and
  a scope it opens is not cancelled by the cancel it was told of: what
  runs after the error is cleanup (`defer`, `errdefer`, `deinit`; Mlx has
  no `catch`), and cleanup may flush, write and send. `checkpoint()`
  keeps answering `Cancelled`. A task's cleanup is not bounded by the
  runtime; a Safe Thread's is, by `stopMs` (SMART-RUNTIME 2.6).""")

# --- IF 5.2
d.rep("""pub fn id() -> u32                              // the native id (call 90)""",
"""pub fn id() -> u32                              // the native id: a load from the thread block; a foreign thread asks call 90""")

# --- IF 5.3
d.rep("""pub const shared: SharedAllocator       // the process heap; a constant (its functions find the heap themselves), usable in a module-level initializer""",
"""pub const shared: SharedAllocator       // the process heap; a constant (its functions find the heap themselves), usable in a module-level initializer
// SharedAllocator.allocator(self: SharedAllocator) -> Allocator : the same heap as a plain `Allocator` (its context LOCAL, made in std's
// `unsafe`), for today's containers. Both go through the calling thread's cache from S3 (SMART-RUNTIME 3.5); `std.heap`'s own
// plain allocator does not, so that a single-threaded program's allocation path keeps its instructions.""")

# --- IF 6
d.rep("""| `kernel` | std's wrappers of calls that wait in the kernel (file and socket I/O, `sleep`, `wait` on handles) | allowed: the worker counts as blocked and a spare runs (SMART-RUNTIME 2.5); a check point |""",
"""| `kernel` | std's wrappers of calls that wait in the kernel (file and socket I/O, `sleep`, `wait` on handles) | allowed: the worker counts as blocked and a spare runs (SMART-RUNTIME 2.5); a check point until the task was told of its cancel (IF 5.1) |""")
d.save()
