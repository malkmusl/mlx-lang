# Live observation of every MLX program — design

Date: 2026-12-16. Status: approved in conversation; builder check below.

## Intent

MLX Observatory shows, **while a program runs**, where it spends its time
(profile), what it holds and where that grows (memory, leaks), how scattered
its heap is (fragmentation) and how long its frames take (frame timer). For
**every MLX program** — every program built from this repository, whether
Observatory started it or it was already running (compositor, desktop
services, Voyager, command-line tools). The data are also **kept per program
on disk** as a backup and to look at runs after they ended.

Why: today three of the four sources exist but arrive late and only for
programs started with flags (`MLX_LEAK_CHECK`, `MLX_FRAMES`), as files polled
about once a second; the profile exists only after the program ends
(mlx-profile under ptrace). A spike in a frame cannot be tied to what ran in
it, and a running service cannot be looked at without restarting it.

## Goals

1. Every MLX program can be watched at any time without restarting it.
2. Live in Observatory: frame times (each frame, CPU and GPU), the profile
   (a sliding window of the last seconds), memory (held, mapped, peak,
   resident), fragmentation (per size class, the address-space strip) and
   leak candidates (places that only grow).
3. A frame of the frame strip can be clicked: the functions sampled during
   that frame light up on the galaxy, and the allocations made in it are
   listed.
4. Every watched run is written per program to disk as it goes (backup):
   it survives a crash of the program, of Observatory and a reboot, and can
   be opened in Observatory like a live one.
5. Native first: the transport is MLXIPC (std.ipc, synapse); on brixOS the
   native primitives (memory_object, timer events through the upcall).
   Linux uses the same design with memfd, timer_create/SIGPROF and synapse's
   Linux socket.

## Non-goals

- Programs not built from this repository (foreign software under the
  Linux compatibility surface). No ptrace-based attach.
- Sampling threads other than the main thread (as mlx-profile: the main
  thread; `--thread` stays mlx-profile's).
- Remote machines.
- Replacing mlx-profile, `MLX_LEAK_CHECK` or the existing files: they keep
  working and read the same format.

## Anti-goals (a failure even if it works)

- A cost for programs nobody watches: no bus traffic, no timer or signal,
  nothing beyond one load and a predictable branch in the heap's alloc and
  free, nothing measurable in a build that runs thousands of short
  compiler processes.
- Observatory's frame rate suffering while it watches (the data are drawn
  as colors on the galaxy: no position uploads; see the 2 fps fix).
- Data passing through the bus socket at sample rate: the bus carries only
  the registry and the descriptor; the data are in shared memory.
- Anyone being able to watch anyone: the policy decides.

## Constraints

- Own toolchain only; no third-party libraries. No std.thread (the sampler
  is a timer signal / timer upcall on the main thread).
- `std.leaks` and `std.crash` are in the compiler's own import closure: no
  import of the std root from them, mlx0 must still analyze them
  (tools/check_bootstrap.sh).
- The data written from a signal handler / upcall must be async-safe: the
  sampler only writes words into a ring in shared memory.
- WebKit is never modified (its programs get this through our std as all
  others).

## Approaches considered

- **A. Register at start, stream on demand, over our own socket.** Every
  program opens `$XDG_RUNTIME_DIR/mlx/live/PROGRAM-PID.sock`. Works, but
  invents a registry beside the bus and is a Linux convention.
- **B. Stream only for programs started with the flags.** Least work; does
  not meet "every program" (a running compositor stays invisible).
- **C. Attach from outside (ptrace, /proc), like mlx-profile.** Any
  process, but no allocator data (no leaks, no fragmentation), Linux only.
- **D. (chosen) Register with synapse over MLXIPC; data in shared memory.**
  The user's call ("über IPC regeln"). synapse already knows every
  connection, its app and its permissions (policy.mlx) and passes
  descriptors; a shared memory segment carries the data without copies and
  needs no event loop in the watched program. Plus: each program writes its
  data to files per program as a backup (the user's call).

## Design

### 1. In every program (std runtime, from `std.crash.install`)

- **Control segment.** At install, a shared memory object of fixed size
  (memory_object on brixOS, memfd on Linux) is created and mapped. Layout,
  all little-endian words, versioned:
  - header: magic `MLXL`, version, pid, program name, start time, the
    control word (bits: watch frames, watch profile, watch memory; written
    by the watcher), the program's state (running, ended, crashed);
  - **frame ring**: per frame start (ns), CPU time, GPU time, frame number;
  - **sample ring**: per sample time (ns), frame number, depth, up to 32
    return addresses;
  - **memory**: two snapshot buffers (double-buffered, a sequence word each)
    in the std.leaks snapshot format, plus a ring of allocation events
    (time, frame number, place, bytes, alloc/free) while memory is watched;
  - **names**: return address → `path:line:function`, appended as new
    addresses are first seen (so the watcher does not need the binary).
  Ring heads are written with release stores; the reader detects overrun
  by sequence numbers.
- **Registration.** No periodic timer while nobody watches (a timer signal
  would make waits in foreign C/C++ code under mlxlibc return EINTR). The
  program registers at the first of its existing check points after it has
  lived one second: the end of a frame (std.ui's panel), a turn of an event
  loop (std.events), the allocator's slow path (a new page). One MLXIPC
  message to synapse without a reply:
  `org.mlx.Live.Register(h segment, s program, u pid)`. No bus (no synapse
  running, no session address): nothing, silently; retried at those points
  every 10 s. Short-lived processes never register.
- **Switching on.** The watcher sets the control bits in the segment and
  then wakes the program once: synapse sends it a `user` event (brixOS,
  detail "live") or a real-time signal (Linux, SIGRTMIN+3, SA_RESTART) on
  the watcher's `Watch` call. The handler only reads the control word;
  the same check points read it too. When a bit turns on:
  - frames: std.diagnostics' frame recording turns on (it already exists
    behind `MLX_FRAMES`), writing into the ring as well;
  - profile: a sampling timer on the main thread; its handler walks the
    frame pointers and writes the sample. Linux: timer_create with
    SIGEV_THREAD_ID at 200 Hz (5 ms, as mlx-profile). brixOS: the kernel
    (projects/brix/kernel, ours) gains a native timer event: a new event
    kind `timer` that a timer handle can be bound to, delivered through the
    upcall to the event thread (the main thread) with its registers, as
    the fault is; spec/04-stdlib/os/brix.xml and std.os.brix get it. The
    kernel's tick is 100 Hz, so brixOS samples at 100 Hz. This kernel work
    comes first on the brixOS side; until it lands, brixOS programs are
    watched without a profile (frames, memory and leaks work).
    Signals and timer events only while the profile is watched: the
    interruption of waits is the price of watching, as under mlx-profile;
  - memory: std.leaks starts watching from now on. Since code that kept
    the heap's interface at its start would bypass a swapped allocator, the
    heap's own alloc and free check a watch word (one load and a
    predictable branch, as page_allocator already does) and hand over to
    the debug allocator when it is set. Blocks allocated before are unknown
    to it; their frees are passed through and counted as "from before
    watching".
    Snapshots go to the segment once a second.
  When the bit turns off again (or the watcher is gone for 10 s: the
  watcher bumps a heartbeat word), the sampler stops; the debug allocator
  stays (it cannot be removed under live blocks) but stops recording places.
- **Programs started with the flags** (`MLX_LEAK_CHECK`, `MLX_FRAMES`,
  `MLX_PROFILE=1`, new) are watched from their start, register at once and
  have the full history.

### 2. synapse (`org.mlx.Live`, projects/desktop/ipc)

- `Register(h, s, u)`: keeps the descriptor with the connection's app and
  identity; dropped when the process ends (its connection closes, or the
  pid is gone).
- `List() -> a(ussbt)`: pid, program, app id, still running, start time.
- `Watch(u pid) -> h`: the segment's descriptor, if the policy allows the
  caller. **Default: the same user** (the uid synapse records per
  connection; on brixOS the identity behind it): a user sees all of their
  own programs. Programs of another identity (the compositor or services
  running as the system) only with an explicit grant in ipc.conf, the
  permission `live.watch` for the watching app (e.g. Observatory), as the
  other permissions are granted.
- Signals `Registered(u, s)` and `Ended(u)` so Observatory's list updates
  without polling.
- The bus never reads the segment.

### 3. Backup files (in the watched program)

- While anything is watched (or a flag is set), the program writes once a
  second and at its end/crash (std.crash's handler, the frames' flush) to
  `$XDG_STATE_HOME/mlx/live/PROGRAM/PID-SECONDS.{frames,memory,profile}`
  (state, not runtime: it survives a reboot). `.frames` and `.memory` in
  today's formats; `.profile` in mlx-profile's format, rewritten with the
  counts so far (renamed into place).
- Retention: the last 10 runs per program; older ones deleted by the
  program when it starts writing a new one.
- The existing readers (`mlx-codemap hot|memory|frames`, Observatory's
  panels) read this directory too, beside today's.

### 4. Observatory

- **Live list** (a section under Findings, or the sidebar): every running
  MLX program from `org.mlx.Live.List` and the signals, and under each its
  earlier runs from the backup directory. Choosing one maps its segment
  (`Watch`) and sets the control bits; a past run opens from its files.
- **Galaxy overlay** (Color by → Live): per function, a glow for the CPU
  share in the last 2 s (decaying), a halo for bytes held now, a red pulse
  for places that only grew over the last N snapshots. Updated at most
  every 250 ms as a color upload only.
- **Frame strip** along the bottom: one bar per frame, CPU and GPU, the
  16.7 ms line, spikes red, median/p95/fps of the last seconds. A click on
  a frame: the overlay shows only that frame's samples, the detail lists
  its allocations.
- **Memory panel**: curves over the last minutes (held, mapped, peak,
  resident), fragmentation per size class, the live address-space strip,
  leak candidates (click → fly to the function).
- Observatory can watch itself (it registers like any program).

## Decided by the user

- Every MLX program, including already running ones.
- Transport over MLXIPC (synapse).
- The data kept per program on disk as a backup.
- Frame timer live, beside profile, leaks, memory, fragmentation.
- Who may watch whom: the same user by default; other identities only with
  `live.watch` granted in ipc.conf.

## Calls made here (to check)

- Registration at existing check points after one second alive; switching
  on by one wake-up from synapse; 200 Hz sampling on Linux, 100 Hz on
  brixOS; 1 s memory snapshots; 250 ms overlay refresh.
- A native timer event in the brixOS kernel (builder check Q1).
- One watch-word branch in the heap's alloc/free (builder check Q3).
- No periodic signal in unwatched programs (builder check Q4).
- Backup under `$XDG_STATE_HOME/mlx/live`, last 10 runs per program.
- Leak tracking from the moment of watching; full history only when started
  with the flag.
- Main thread only for samples.
- The bus (`org.mlx.Live`, plan 2): Register's body stays `(h s u)`; List's
  `t` is when synapse took the registration, `b` is false for one ended
  within the last 60 s (kept that long, then dropped, and given up first
  when a limit would refuse a running one).
- synapse trusts the connection, not the body: Register's pid must be the
  connection's peer pid (SO_PEERCRED; `channel_peer` on brixOS), its
  segment a memfd sealed at its size (F_SEAL_SHRINK and F_SEAL_GROW; a
  memory object on brixOS), its program name UTF-8 (kept to 64 bytes, cut
  on a character's boundary), else it is refused, counted in `denied`, and
  the connection closed; a Linux Register without a pidfd (SO_PEERPIDFD,
  else pidfd_open where the kernel lacks SO_PEERPIDFD) is refused too.
  Exit is the connection closing or the pidfd becoming readable.
- Limits: 4096 registrations, 512 per uid, one per connection (a second
  Register replaces the first); the oldest ended registration makes room
  before a running one is refused. Registration connections count against
  these, not the bus's 512 connections or a user's 128 on the system bus.
  A connection closed for capacity is first sent a preamble of version 0
  (`BUSY`): the program tries again later. Test-only synapse options
  `--live-max`, `--live-per-uid`, `--live-linger`, `--max-per-user`.
- Watch and Wake are separate calls with one policy (same uid, not
  sandboxed; anything else needs `allow APP use live.watch`); both answer
  one AccessDenied for "not registered or not yours". Wake is limited to
  once per 100 ms per registration.
- The wake is not a signal sent by synapse: the program's registration
  connection has O_ASYNC, F_SETSIG=37 and F_SETOWN_EX (main thread), so the
  kernel raises SIGRTMIN+3 whenever the bus writes to it or closes it.
  Wake sends a no-reply `org.mlx.Live.Program.Wake` there (brixOS: also a
  `user` event). The pidfd only detects exit. A bus restart (EOF) wakes the
  program, which registers again (brixOS: at its next look only).
- `bus.route` refuses any unicast to a registering connection unless the
  bus sends it: it is `std.live_bus`'s private link.
- The program never waits for the bus: it connects, sends, and reads the
  answer at the look the bus's signal brings. It refuses the bus for good
  after 3 consecutive closes after its write and before a byte (a
  D-Bus-only bus) or any answer but `MLXI` or `BUSY`; synapse itself calls
  `live_bus.refuse()`. While no bus answers, a check point reads the clock
  only every 64th time, and a try is made each 10 s.
- Which bus: the session bus, else the system bus; the environment is read
  at the first try, not in `crash.install`.

## Left to the builder

- Ring sizes (frames: a minute at 120 Hz; samples: 10 s at 200 Hz).
- Where the Live list sits in the sidebar.
- The exact segment layout and its version handling.
