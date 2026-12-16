# Live observation, part 1: the std runtime — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every MLX program can be switched to live observation at run time: its frames, a main-thread profile and its memory (blocks, places, fragmentation, allocations) go into a shared memory segment, and the same data are written per program to disk as a backup.

**Architecture:** A new runtime module `std.live` owns the segment (memfd on Linux, memory_object on brixOS) with rings for frames, samples and allocations, two snapshot buffers and a names table; `std.live_read` reads it (for synapse, Observatory and the checks). Existing producers feed it: std.diagnostics' frame recording, a new main-thread sampler (timer_create/SIGPROF on Linux), std.leaks' snapshots and allocation notes. Check points that already run (frame end, event-loop turn, allocator slow path) create the segment after one second alive and turn producers on and off from the segment's control word. Registration with synapse and the wake-up are part 2.

**Tech Stack:** Mlx (mlx4), std runtime modules in the compiler's import closure (std.crash, std.leaks, std.heap, std.diagnostics), Linux syscalls through std/bootstrap/os/linux.mlx, brixOS through std/bootstrap/os/brix.mlx; tests as `tests/run_*.sh` scripts with programs under `tests/support/`.

**Spec:** docs/superpowers/specs/2026-12-16-live-observation-design.md

The spec's four subsystems are four plans, each shippable alone:
1. **this plan** — std runtime (segment, producers, backup files);
2. synapse `org.mlx.Live` (Register/List/Watch, policy same user + `live.watch`, wake-up event/signal) and the registration call from the check point;
3. Observatory (Live list, galaxy overlay, frame strip, memory panel, past runs);
4. brixOS kernel timer event (spec, kernel, std.os.brix) and the brixOS sampler.
Plans 2–4 are written when this one has landed, against its real interfaces.

## Global Constraints

- Own toolchain only (mlx4, mlx-cc …); no third-party code. No std.thread: the sampler is a signal on the main thread.
- `std.live`, `std.leaks`, `std.heap`, `std.diagnostics`, `std.crash` are in the compiler's import closure: no `@import("std")` root in them; mlx0 must still analyze them (`tools/check_bootstrap.sh` passes).
- Async-safe sampling: the signal handler only reads registers and stack words and writes words into the segment; no allocation, no lock, no naming.
- Nobody watching costs: no segment, no timer, no signal before a program has lived 1 s; after that one segment mapping and nothing else until a control bit is set; heap alloc/free get at most one load and a predictable branch.
- Rates from the spec: sampling 200 Hz (5 ms) on Linux; memory snapshots every 1 s; backup written every 1 s and at the end/crash; the last 10 runs per program kept.
- Backup path: `$XDG_STATE_HOME/mlx/live/PROGRAM/PID-SECONDS.{frames,memory,profile}` (`$HOME/.local/state/mlx/live/...` without it), file formats as today's `.frames`, `.memory` and mlx-profile's `.profile`.
- Flags start watching from the start: `MLX_FRAMES` (frames), `MLX_LEAK_CHECK` (memory, full history), new `MLX_PROFILE=1` (profile).
- Native first: every OS-specific piece has a brixOS file beside the Linux one (`*.brixos.mlx`), even where brixOS still says "not yet" (the sampler until plan 4).

## Review Focus

1. A program that forks/branches after the segment exists: the child must not write into the parent's segment (it gets its own at its next check point: compare the pid in the header).
2. A block allocated before memory watching began and freed after: no "invalid free" report, counted as "from before watching".
3. An `Allocator` value captured before watching (a service's long-lived list) must still be seen after watching starts.
4. A reader attaching to a segment whose writer laps the ring (reader slower than 1 s): it skips to the oldest valid entry, never returns a torn entry.
5. A program that crashes while watched: its backup files are complete up to the crash (written from std.crash's handler path), and the segment's state says crashed.

---

### Task 1: The segment and its reader

**Files:**
- Create: `std/src/live.mlx` (layout, creation, writers, control word)
- Create: `std/src/live_os.mlx` (Linux: memfd_create + ftruncate + mmap MAP_SHARED) and `std/src/live_os.brixos.mlx` (memoryObject + mapObject)
- Create: `std/src/live_read.mlx` (reader, no import of std.live's writers' state)
- Create: `tests/support/live_program.mlx`, `tests/run_live.sh`
- Modify: `docs/reference/stdlib.md` (std.live, std.live_read, the layout)

**Interfaces:**
- Produces (std.live):
  - `pub const VERSION: u32 = 1`, `pub const MAGIC: u32 = 0x4C584C4D` ("MLXL")
  - control bits `pub const FRAMES: u32 = 1`, `PROFILE: u32 = 2`, `MEMORY: u32 = 4`
  - states `pub const RUNNING: u32 = 1`, `ENDED: u32 = 2`, `CRASHED: u32 = 3`
  - `pub fn create(program: []const u8) -> bool` (idempotent per pid; a pid other than the header's makes a new one)
  - `pub fn address() -> usize`, `pub fn size() -> usize`, `pub fn descriptor() -> isize` (0 / -1 when none)
  - `pub fn wanted() -> u32` (the control word, acquire load), `pub fn setState(state: u32) -> void`
  - `pub fn putFrame(number: usize, start_ns: usize, cpu_ns: usize, gpu_ns: usize) -> void`
  - `pub fn putSample(time_ns: usize, frame: usize, returns: [*]const usize, depth: usize) -> void` (async-safe)
  - `pub fn putAllocation(time_ns: usize, frame: usize, place: usize, bytes: usize, freed: bool) -> void`
  - `pub fn putSnapshot(bytes: [*]const u8, length: usize) -> void` (the other buffer, then its sequence word)
  - `pub fn putName(address: usize, name: []const u8) -> void`, `pub fn named(address: usize) -> bool`
- Produces (std.live_read):
  - `pub const Reader = struct { base: usize, size: usize, frameAt: u64, sampleAt: u64, allocationAt: u64 }`
  - `pub fn attach(reader: *Reader, base: usize, size: usize) -> bool` (magic and version checked)
  - `pub fn nextFrame(reader: *Reader, frame: *Frame) -> bool`, `pub fn nextSample(reader: *Reader, sample: *Sample) -> bool`, `pub fn nextAllocation(reader: *Reader, allocation: *Allocation) -> bool`
  - `pub fn snapshot(reader: *Reader) -> []const u8` (the newest complete one, by sequence words)
  - `pub fn nameOf(reader: *Reader, address: usize) -> []const u8`
  - `pub fn setWanted(reader: *Reader, bits: u32) -> void`, `pub fn heartbeat(reader: *Reader) -> void`, `pub fn state(reader: *Reader) -> u32`, `pub fn pid(reader: *Reader) -> u32`, `pub fn program(reader: *Reader) -> []const u8`

Layout (all little-endian, 8-byte words; the builder fixes the offsets as constants shared by both modules): header (magic, version, pid, start seconds, state, control, heartbeat, program name 64 bytes, ring heads); frame ring 7200 × 32 bytes (a minute at 120 Hz); sample ring 2000 × (32 + 32 × 8) bytes (10 s at 200 Hz, 32 returns); allocation ring 65536 × 40 bytes; two snapshot buffers of leaks' `BUFFERS_SIZE` each with a sequence word; names: an open-addressed table of 16384 addresses → offsets into 1 MiB of text. Each ring entry carries its own sequence number (head value when written), written last with a release store; a reader accepts an entry only when its sequence equals the index it expects, and on a mismatch beyond the head jumps to `head - capacity`.

- [ ] **Step 1: Write the failing test** — `tests/support/live_program.mlx`: creates the segment (`live.create("live_program")`), attaches a `live_read.Reader` to `live.address()`, writes 3 frames, 2 samples (depth 3), 2 allocations, a snapshot "memory\t1", names two addresses; reads all back and checks every field; then writes 7300 frames and checks a fresh reader starts at frame 100 (7300 − 7200) with no torn entry; `setWanted(PROFILE)` is seen by `live.wanted()`. Exits 13 on success, the failing check's number otherwise. `tests/run_live.sh` builds and runs it: `ok   live: segment written and read back, ring lapped` on exit 13.
- [ ] **Step 2: Run it to see it fail** — `tests/run_live.sh` → fails to build (no `std.live`).
- [ ] **Step 3: Implement** std.live, live_os (Linux and brixOS), std.live_read as in Interfaces.
- [ ] **Step 4: Run** — `tests/run_live.sh` → `ok   live: …`; `tools/check_bootstrap.sh` still passes.
- [ ] **Step 5: Commit** — `std.live: the live segment and its reader`.

### Task 2: Check points, creation after 1 s, flags

**Files:**
- Modify: `std/src/live.mlx` (`pub fn checkPoint() -> void`, `pub fn startedBy(flags: u32) -> void`)
- Modify: `std/src/diagnostics.mlx` (`frameEnd` calls `live.checkPoint()`), `std/src/events.mlx` (each loop turn), `std/src/heap.mlx` / the page allocator's map path (slow path), `std/src/crash.mlx` (`install` reads the flags: `MLX_FRAMES`, `MLX_LEAK_CHECK`, `MLX_PROFILE`; the crash handler calls `live.setState(CRASHED)` and the backup flush of task 6)
- Test: `tests/support/live_program.mlx` gains a mode `checkpoints`, `tests/run_live.sh`

**Interfaces:**
- Consumes: task 1's `create`, `wanted`, `setState`.
- Produces: `live.checkPoint()` (cheap: one clock read compared with the next due time, 100 ms apart, before anything else); `live.on(bit: u32) -> bool` (a producer asks whether it runs); producers register a toggle: `pub fn onChange(bit: u32, turn: fn(bool) -> void) -> void`.

Rules: before 1 s alive `checkPoint` does nothing but the clock compare. At the first check point after 1 s: `create(programName)`. Then each check point compares `wanted() | flags` with the last seen bits and calls each changed bit's toggle. The heartbeat: a bit set by a watcher (not by a flag) is dropped when the header's heartbeat has not changed for 10 s.

- [ ] **Step 1: Failing test** — mode `checkpoints`: calls `live.checkPoint()` in a loop for 0.5 s → `live.address() == 0`; for 1.2 s → `!= 0`; sets FRAMES via a reader → the registered toggle ran once with true; stops the heartbeat for 10.5 s (`MLX_LIVE_TEST_CLOCK` scales the clock ×100 for the test) → toggle ran with false. Run with `MLX_PROFILE=1` → PROFILE is on from the first check point, without a heartbeat. After a fork (`std.os` fork/branch) the child's next check point makes its own segment (header pid = the child's), and the parent's segment's frame head does not move while the child writes frames.
- [ ] **Step 2: Run it to see it fail.**
- [ ] **Step 3: Implement** checkPoint, onChange, on, the flags in install, the calls from frameEnd, events and the allocator slow path, the crash handler's state.
- [ ] **Step 4: Run** `tests/run_live.sh` → `ok   live: created after a second, toggled by the control word and the flags`; `tests/run_debug_allocator.sh` still all ok; `tools/check_bootstrap.sh` passes.
- [ ] **Step 5: Commit** — `std.live: check points, the control word, the flags`.

### Task 3: Frames into the segment

**Files:**
- Modify: `std/src/diagnostics.mlx` (frame recording turns on through `live.onChange(FRAMES, …)` as well as `MLX_FRAMES`; `frameEnd`/`frameGpu` call `live.putFrame`)
- Test: `tests/support/live_program.mlx` mode `frames` (drives `frameBegin`/`frameEnd` 50 times with 2 ms of work), `tests/run_live.sh`

**Interfaces:**
- Consumes: `live.onChange`, `live.putFrame`, `live_read.nextFrame`.
- Produces: `diagnostics.framesWanted(on: bool) -> void` (the toggle).

The GPU time of a frame arrives later (`frameGpu(serial, ns)`): `putFrame` is called again for that frame number with the GPU time; the reader keeps the latest entry per frame number.

- [ ] **Step 1: Failing test** — mode `frames`: FRAMES set through a reader; 50 frames; the reader sees 50 entries, numbers increasing, cpu ≥ 2 ms each; with FRAMES off, 10 more frames add nothing to the ring.
- [ ] **Step 2: Run it to see it fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `tests/run_live.sh` → `ok   live: frames`.
- [ ] **Step 5: Commit** — `std.diagnostics: frames into the live segment`.

### Task 4: The main-thread sampler (Linux), names, the live profile

**Files:**
- Create: `std/src/live_sampler.mlx` (Linux) and `std/src/live_sampler.brixos.mlx` (`start` returns false until plan 4)
- Modify: `std/bootstrap/os/linux.mlx` (`SYS_timer_create = 222`, `SYS_timer_settime = 223`, `SYS_timer_delete = 226`, `SIGPROF = 27`, `SIGEV_THREAD_ID = 4`)
- Modify: `std/src/live.mlx` (`onChange(PROFILE, sampler.turn)`; at each check point, new return addresses of the samples since the last get names through `crash`'s describer — given to std.live by `crash.install` with `live.describeWith(describe)`, as leaks gets it)
- Test: `tests/support/live_program.mlx` mode `profile` (a 300 ms loop in a function `spin`, then 300 ms in `rest`), `tests/run_live.sh`

**Interfaces:**
- Produces: `sampler.start(every_ns: usize) -> bool`, `sampler.stop() -> void`; samples via `live.putSample` with the current frame number (`diagnostics.frameCurrent()`); `live.describeWith(describe: debug.Describe) -> void`.

Handler (SA_SIGINFO | SA_RESTART, without SA_ONSTACK: it runs on the main thread's own stack; the alternate stack stays std.crash's): from the ucontext take rip and rbp; walk rbp → [rbp+8] up to 32 frames, stopping at 0, at a non-increasing rbp, or beyond the main thread's stack bounds (`turns.mainFrame()` + 64 MiB, as leaks' afterNote checks). Timer: `timer_create(CLOCK_MONOTONIC, {SIGEV_THREAD_ID, SIGPROF, tid = gettid of the main thread})`, interval 5 ms.

- [ ] **Step 1: Failing test** — mode `profile`, PROFILE set: after the 600 ms, ≥ 80 samples; ≥ 40 % of them have `spin` among their names and ≥ 40 % `rest` (`live_read.nameOf` gives `tests/support/live_program.mlx:LINE:spin`); with PROFILE off, no samples are added within 200 ms; an `nanosleep` of 100 ms in the program still sleeps ≥ 100 ms (SA_RESTART / restart loop).
- [ ] **Step 2: Run it to see it fail.**
- [ ] **Step 3: Implement** sampler, the constants, the naming at check points.
- [ ] **Step 4: Run** `tests/run_live.sh` → `ok   live: profile`; `tools/check_std_threads.sh` still passes (samples only the main thread).
- [ ] **Step 5: Commit** — `std.live: the main thread sampled (Linux)`.

### Task 5: Memory from the moment of watching

**Files:**
- Modify: `std/src/heap.mlx` (the zeroed interface's alloc/resize/remap/free check the watch word and hand the call to the debug allocator when set; the debug allocator's child becomes an unwatched interface `rawUnwatched()` so it does not loop back)
- Modify: `std/src/debug_allocator.mlx` (`passUnknown: bool` — a free/resize of a block it never saw goes to the child and is counted in `fromBefore` instead of reported as invalid)
- Modify: `std/src/leaks.mlx` (`pub fn watchFromNow() -> bool` with passUnknown; snapshots also `live.putSnapshot`; `afterNote` also `live.putAllocation(...)` while MEMORY is on; `onChange(MEMORY, …)`: on → watchFromNow, off → stop recording places, the debug allocator stays)
- Test: `tests/support/live_program.mlx` mode `memory`, `tests/run_live.sh`

**Interfaces:**
- Consumes: `live.onChange`, `live.putSnapshot`, `live.putAllocation`, `live_read.snapshot`, `live_read.nextAllocation`.
- Produces: `leaks.watchFromNow() -> bool`, `leaks.fromBeforeCount() -> usize`, `heap.rawUnwatched() -> Allocator`.

- [ ] **Step 1: Failing test** — mode `memory`: keeps `const kept = std.heap.allocator()` before anything; allocates 100 blocks of 48 bytes; sets MEMORY; frees the 100 (no "invalid free" on stderr, `fromBeforeCount() == 100`); allocates 30 blocks of 200 bytes through `kept` in a function `grow` and keeps them; after 1.1 s the reader's snapshot names `grow` with 30 blocks; the allocation ring has ≥ 30 entries with place of `grow`. Unwatched run (no bit): stderr empty, no snapshot.
- [ ] **Step 2: Run it to see it fail.**
- [ ] **Step 3: Implement.** Measure the unwatched heap: `tests/390_heap_runtime.mlx`'s timing (or a loop of 10⁷ alloc/free of 32 bytes) before and after: within 2 %.
- [ ] **Step 4: Run** `tests/run_live.sh` → `ok   live: memory from the moment of watching`; `tests/run_debug_allocator.sh` all ok; `tools/check_bootstrap.sh` passes.
- [ ] **Step 5: Commit** — `std.leaks, std.heap: memory watched from the moment it is asked for`.

### Task 6: Backup files per program, retention, the readers

**Files:**
- Modify: `std/src/diagnostics.mlx` (`pub fn liveDirectory(path: [*]u8, program: []const u8) -> usize` → `$XDG_STATE_HOME/mlx/live/PROGRAM`; the frames file goes there while anything is watched or `MLX_FRAMES` is set; `pub fn pruneRuns(program: []const u8, keep: usize) -> void`)
- Modify: `std/src/leaks.mlx` (the `.memory` snapshot file there too), `std/src/live.mlx` (each second while PROFILE is on: the counts so far, self and total per named function, written as `.profile` through `diagnostics.openProfile/profileLine/closeProfile`, renamed into place; at the end and in the crash handler path: frames, memory, profile flushed, state ENDED/CRASHED)
- Modify: `tools/codemap/memory.mlx`, `tools/codemap/frames.mlx`, `tools/codemap/profiles.mlx` (list `$XDG_STATE_HOME/mlx/live/*/` beside today's directories), `tools/profile/README.md`, `docs/reference/stdlib.md`
- Test: `tests/run_live.sh`

**Interfaces:**
- Consumes: everything above.
- Produces: the backup files (formats unchanged), `diagnostics.liveDirectory`, `diagnostics.pruneRuns`.

- [ ] **Step 1: Failing test** — in `tests/run_live.sh` with `XDG_STATE_HOME=$work/state`: run mode `frames` with `MLX_FRAMES=1` 12 times → `$work/state/mlx/live/live_program/` holds exactly 10 `.frames` files, the newest 10; mode `profile` with `MLX_PROFILE=1` → a `.profile` naming `spin`; `mlx-codemap frames live_program` and `MLX_PROFILES` unset `mlx-codemap hot` list it; a mode `crash` (watched, then a null write) leaves `.frames` and `.profile` with the samples up to the crash.
- [ ] **Step 2: Run it to see it fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `tests/run_live.sh` all ok, `tests/run_debug_allocator.sh` all ok, `tools/check_observatory.sh mlx-out/bin/compiler/mlx4 /opt/lavapipe/lvp_icd.json` 33 ok (Observatory still reads the memory and frames it read before).
- [ ] **Step 5: Commit** — `std.live: backup files per program, the last 10 runs`.
