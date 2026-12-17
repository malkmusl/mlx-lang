# mlx-profile

Where a program spends its time, without libc and without a kernel
profiler: `mlx-profile` starts the program under `ptrace` and stops it
every few milliseconds. At each stop it notes where the program is and
which functions called it, following the frame pointers that every Mlx
function keeps. The compiler's symbol table names each function
`path:line:name`; C libraries are named by their own symbols.

```
mlx-profile [-o DIRECTORY] [--every MILLISECONDS] [--after MILLISECONDS] [--wall] [--thread NAME] PROGRAM [ARGUMENT...]
```

- `--every`: how often to stop the program (default 5 ms).
- `--after`: count only the stops from that many milliseconds after the
  start on, to see where a program's frames go rather than its start
  (`tools/measure/measure.py --profile-after`).
- `--wall`: count the samples where the program waits in the kernel too.
  By default only samples where it runs count.
- The main thread is sampled; the program's other threads run on. The
  program is seized (`PTRACE_SEIZE`) and each stop is a
  `PTRACE_INTERRUPT` of the main thread alone: a stop signal would halt
  every thread, and a program waiting on a thread of its own (a Vulkan
  driver's) would stand still.
- `--thread`: the thread of that name is sampled instead (its
  `/proc/PID/task/TID/comm`, as `pthread_setname_np` set it: WebKit's
  threads have their names, a compositor's "MlxCompositor", 15 bytes at
  most), seized once it is there; the main thread runs on, its signals
  passed on. The thread runs on while a sample's addresses are named
  (the symbol tables of a large program take a while the first time an
  address is seen): `mlx-profile --thread MlxCompositor voyager PAGE`.

At the end it prints the functions most of the time went to, then what the
program took as its main thread ended: processor time of every thread
(the samples see the main one) and memory at most and at the end:

```
mlx-profile: 512 samples (38 more while it waited)
  100% with calls, 0% itself: tools/codemap/main.mlx:1388:run
  57% with calls, 3% itself: tools/codemap/index.mlx:469:parseFile
  39% with calls, 0% itself: compiler/selfhost/parser/syntax.mlx:371:parseSource
mlx-profile: 2870 ms of processor time (330 ms in the kernel), every thread; memory 470 MiB at most, 311 MiB at the end
```

For memory kept by mistake, `MLX_LEAK_CHECK` (std.leaks, see
[the standard library](../../docs/reference/stdlib.md)) says which blocks a
program's loop kept and where they were allocated.

It writes the profile to DIRECTORY, by default
`$XDG_STATE_HOME/mlx/profiles` (`~/.local/state/mlx/profiles`), as
`PROGRAM-SECONDS.profile`:

```
profile <TAB> program <TAB> seconds since 1970 <TAB> samples <TAB> interval in µs <TAB> processor | gpu
self <TAB> total <TAB> function
```

The program's GPU is profiled beside it: `mlx-profile` sets
`MLX_GPU_PROFILE` for the program, and std.gpu (through
`std.gpu.diagnostics`) times each pass with timestamp queries and puts
the time on the functions that recorded the pass. That profile is written
next to the processor's as `PROGRAM-gpu-SECONDS.profile`, its header
ending in `gpu` and its times in µs. A program can be run with
`MLX_GPU_PROFILE=1` (or a directory) without `mlx-profile` too. Both are
written through `std.diagnostics`, as the crash reports are.

`mlx-profile` also sets `MLX_FRAMES=1`: the frames the program draws
(the panels of std.ui mark them) are written as a timeline, the
program's backup file
`$XDG_STATE_HOME/mlx/live/PROGRAM/PID-SECONDS.frames` (the last 10 runs
of a program kept; before, `$XDG_RUNTIME_DIR/mlx/frames/PROGRAM-PID.frames`,
which the readers still read), each frame with the
processor's and the GPU's time on it (two timestamps on the queue a
frame) and how long the program took from its start to its first frame.
*Hot* in MLX Observatory draws it, `mlx-codemap frames [PROGRAM]` prints
the usual frame, the frames over a 60 Hz frame's 16.7 ms, the spikes
(four times the usual frame, and 4 ms at least) and the slowest.

A program needs no `mlx-profile` to be profiled: run with `MLX_PROFILE=1`
(or watched), its main thread is sampled from within (std.live's sampler,
every 5 ms; with the flag from its start) and the counts so far are
written each second, and at its end (when main returns, or a panel's or
service's end) and crash, in the same format as its backup file,
`$XDG_STATE_HOME/mlx/live/PROGRAM/PID-SECONDS.profile`.
`mlx-codemap hot` and Observatory read those too (unless `MLX_PROFILES`
names the profiles to read).

[MLX Observatory](../../projects/observatory/README.md) reads the newest
profile of each program. It shows them in two places: the *Hot* finding
lists them, and *Color by → Run time* colors the galaxy by them. The
codemap notices new profiles while it is open. `mlx-codemap hot` lists
them too, `mlx-codemap gpu` the GPU's.

`tools/check_profile.sh` profiles `tests/support/profile_busy.mlx` and
checks that the time goes to `spin`, and to `work` and `main` through
it. `tools/check_gpu_diagnostics.sh` profiles the GPU of
`tests/support/gpu_diagnostics_program.mlx` on lavapipe.

## Counting instructions

```
mlx-profile --count [--fixed-addresses] PROGRAM [ARGUMENT...]
```

counts the instructions a program runs in user mode, not where its time
goes: what a change costs a program, in a number that does not depend on
the machine's load (`tools/check_single_thread_speed.sh`, the single-thread
speed check of [Smart Threads](../../docs/internals/threads/SMART-THREADS.md)).
It runs the program with the environment as it is, prints

```
mlx-profile: 301037 instructions in user mode, by single steps (201027 in the program's first thread, 100010 in the 2 threads and processes it started)
```

after it ended, and exits with its status.

- Where the host has a processor's counter (`perf_event_open`'s
  instructions, in user mode), it counts with it: one counter set on the
  program before its exec, its threads' and children's counts added as
  they end.
- Where it has none (a virtual machine whose
  `/sys/bus/event_source/devices` lists no `cpu`), it steps the program
  under ptrace, one instruction a step, and every thread and process it
  starts (they are attached as they are made): exact for a program whose
  instructions do not depend on time, and slow, about 45 µs a step on
  such a machine (a million instructions in 45 s).
- The two do not count alike: stepped, each iteration of a repeated
  string instruction is a step (the processor traps after each), so std's
  block moves (`rep movsb`) count a byte at a time; the counter counts the
  instruction once. Compare counts of one method only.
- Stepped, each stop's `SIGTRAP` is told apart by its siginfo
  (`PTRACE_GETSIGINFO`): a step (`TRAP_TRACE`; `TRAP_BRKPT` for the step
  over a system call) is counted; the stop that reports a signal's
  delivery to a handler (its code is `SIGTRAP` itself) is no instruction
  and is not counted; a `SIGTRAP` the program raises (an `int3`,
  `SI_KERNEL`: counted, as the instruction it is; a `kill`) is passed on
  to the program, so std.crash's handler runs as it would without the
  tool. Other signals are passed on and not counted.
- `--fixed-addresses` starts the program without randomized addresses
  (`ADDR_NO_RANDOMIZE`): a program whose instructions depend on where its
  memory is (std.turns finds its arena by reading `/proc/self/maps` a
  character at a time) counts alike in every run.
- `tests/threads/known_count.mlx` writes a program whose instructions are
  known one by one (a loop, a `rep movsb`, a child, a thread), and the
  speed check holds `--count` against it first.
- On brixOS the speed check does not step a program: under QEMU's
  `-icount shift=0` the kernel's clock counts the guest's instructions,
  and the check reads the kernel's word of user cycles with `sysinfo`
  before and after each workload (projects/brix/README.md, system_info).
