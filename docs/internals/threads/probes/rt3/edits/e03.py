from ed import Doc
d = Doc('SMART-RUNTIME.md')

# --- 1.1 Thread record: outcome comment, event thread
d.rep("""    outcome: Outcome          // 1.3: none, woken, handed, timed_out, interrupted; decided once""",
"""    outcome: Outcome          // 1.3: none, woken, handed, timed_out, interrupted; decided once, `none` again where it is handed out""")

d.rep("""- **process_exit (23)** ends every thread. **thread_exit (87)** ends one;
  the last thread's end ends the process with its value.
- **terminate** (`scheduler.mlx:194`) marks every thread `ended`; one that
  runs on another processor gets `Vector.WAKE`, enters the kernel, sees its
  state and switches away.""",
"""- **process_exit (23)** ends every thread. **thread_exit (87)** ends one;
  the last thread's end ends the process with its value.
- **terminate** (`scheduler.mlx:194`) marks every thread `ended` and takes
  those that wait on a word out of their buckets; one that
  runs on another processor gets `Vector.WAKE`, enters the kernel, sees its
  state and switches away.""")

d.rep("""- **Faults** are the faulting thread's: it runs the process's upcall (one
  at a time per process, `Process.upcallThread`); process events go to the
  process's *event thread* (the first, unless `thread_set` says another).""",
"""- **Faults** are the faulting thread's: it runs the process's upcall (one
  at a time per process, `Process.upcallThread`); process events go to the
  process's *event thread*: the first, unless `thread_set` says another,
  and when that one ends the live thread in the lowest slot. An event is
  brought to it where it is sent, whatever it waits in (1.3); a thread
  that becomes the event thread is given what is queued the same way.
- **A stop** (the default action of suspend and its kin, taken by the
  event thread in `deliver`) sets the process `stopped`: `scan` passes
  its threads over, those running elsewhere get `Vector.WAKE` and stop on
  their way out; threads in word waits stay in their buckets. Resume
  makes the process `alive`; kill does too, and is then brought to the
  event thread like any event.""")

# --- 1.2: 95 without the compatibility id; 101
d.rep("""  domain 4, affinity 5, preempting 6, queued 7), reserved u8, reserved
  u32, at ns u64; compatibility id 16: a u32 (4.3).""",
"""  domain 4, affinity 5, preempting 6, queued 7), reserved u8, reserved
  u32, at ns u64. (Round 2's "compatibility id" is gone from the native
  table: a Linux tid is each adapter's own business, 4.3, 4.4.)""")

d.rep("""- **101 `pool_watch`**: the 32-byte pool block (2.5): the pool word u64
  (four u16: active, blocked, target, flags), the spare word u32, grant
  u32, kernel blocked u32, reserved [12]u8. The block lies in one page,
  which the kernel holds while it is watched and writes through with no
  address space switch; a copy-on-write break of the page moves the watch,
  a branch's child has none, and unmapping the page, or address 0, ends
  it.""",
"""- **101 `pool_watch`**: the 32-byte pool block (2.5): the pool word u64
  (four u16: active, blocked, target, flags), which **std alone writes**
  (atomics); then three words **the kernel alone writes**: the spare word
  u32 (a count; the kernel adds to it with one atomic add, std reads it
  and parks on it), grant u32, kernel blocked u32; reserved [12]u8. The
  block lies in one page,
  which the kernel holds while it is watched and writes through with no
  address space switch; a copy-on-write break of the page moves the watch,
  a branch's child has none, and unmapping the page, or address 0, ends
  it.""")

d.rep("""- **Native ids.** A thread's id is `(slot + 1) | generation << 12`: 12 bits
  of slot, 18 of generation, 30 in all, never 0, unique among live threads
  in the whole system. The generation tells a dead owner from a new thread
  in the same slot: `owner_gone`, never a boost to the wrong thread.""",
"""- **Native ids.** A thread's id is `(slot + 1) | generation << 12`: 12 bits
  of slot, 18 of generation, 30 in all, never 0, unique among live threads
  in the whole system. The generation tells a dead owner from a new thread
  in the same slot: `owner_gone`, never a boost to the wrong thread.
  **An id names a thread of the caller's process only**: `thread_alert`,
  `thread_yield(id)` and the owner named in a private word answer
  `not_found` for a live thread of another process (no alert, no yield, no
  boost). Only a `shared` word (X1) may name another process's thread.""")
d.save()
