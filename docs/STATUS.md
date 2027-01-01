# Status notes (2026-11-02)

Where the work stands, what was not tested on real hardware, and what
comes next. Kept short; the details are in the commits, PORT.md and
ROADMAP.md.

## Video and media (Voyager)

Done, tested here (4-core cloud container, lavapipe: no video GPU):

- H.264 on the CPU (std.h264.decode): CAVLC/CABAC, I/P/B, High,
  conformance-verified, frame-threaded (`Pool`); the player's fallback
  when no device decodes video (`MLX_VIDEO_DECODER=cpu|gpu`).
- H.265 parser (std.h265) and Vulkan H.265 decode (std.gpu.video,
  `decodeH265`), MP4 `hvc1`/`hev1`.
- H.265 on the CPU (std.h265.decode, commit 6aef29a): Main and Main 10,
  all 143 Main/Main 10 streams of the ITU HEVC_v1 suite bit-exact,
  frame-threaded; 1080p about 7 pictures a second on one thread, 12 on
  three. The player uses it whenever the GPU's decoder does not take a
  stream. tests/424, check_voyager scenario "hevc".
- YouTube's videos play in Voyager (2026-12-23): seen with the CPU's
  decoder in YouTube's embedded player, from an hour into a video on for
  three minutes (H.264 854x480, AAC). The watch page itself was not seen:
  YouTube asked this machine to prove that it is no robot, and its stream
  server sends this address some videos and others not (another browser
  here gets the same). Seeks, another quality, the end, the next video and
  a second tab are checked on our own media source pages. What was wrong:
  a script's play() did nothing (the page had no identity, so no media
  session: ebd0fd770); a picture that came late was thrown away, and
  from then on every one (a black or frozen box beside running sound);
  a second initialization segment was not read, a new size not decoded.
  See PORT.md "Media"; check_voyager scenarios 26c (mse.html) and 26d
  (msepages.html).
- Many videos on a page, or one after another: only the three that stood
  still last keep threads and a decoder; memory stays flat with one element
  and many videos, and comes back when a page is left. A sound server that
  does not answer no longer stops the browser. Tabs behind know that they
  are (document.hidden), and of their videos a picture a second is read. A
  fragmented MP4 given as a file plays (it ended at once). Scenario 26e
  (mseplayers.html).
- Known limits: a plain MP4 is loaded whole before its first picture;
  video elements a page drops stay in memory (about twice what they were
  given) until the page is left, and `tools/check_voyager_players.sh
  collected` fails for it, until mlx-cc destroys the members after a
  `return;` in a destructor (CODEGEN_EPOCH 189, a whole build of WebKit);
  pages are told that no pointer can hover (`(hover: hover)` is false:
  WebKit's EmptyChromeClient, whose answer an embedder cannot change
  without a chrome client all its own).
- Every option a page gave its `fetch` or XMLHttpRequest was the default
  until CODEGEN_EPOCH 200 (2027-01-01, a whole build of WebKit): mlx-cc
  copied an object from a derived one through the wrong constructor. Seen
  first as `fetch("data:...")`, which YouTube's page asks for, refused.
- VP9, AV1 and Opus are not decoded, and every question of a page about
  them says so: YouTube then sends H.264, 1080p at most.
- Voyager's Backspace crash on YouTube's search box (commit d76b100):
  the page settings' generic font families were empty, so
  `-webkit-body` was a null family. Scenario 27 covers it.

Not tested on real hardware (to do at home, RX 580 with RADV's UVD):

- Vulkan H.264 and H.265 decode after the refactor that added H.265
  (`examples/vulkan-decode`, see PORT.md "On a machine with a video
  decoder").
- Main 10 on the GPU (10-bit session, G10X6_B10X6R10X6_2PLANE_420, rounded
  to 8 bits on read-back; UVD6 may refuse it, the player then falls back
  to the CPU).
- YouTube in Voyager with the GPU's decoder. Its first pictures of every
  size are compared with the CPU's; if they differ, or a call fails, the
  CPU's goes on and the trace says why:

      MLX_TRACE_MEDIA=1 ./mlx-out/webkit/mlx/bin/voyager 'https://www.youtube.com/watch?v=bCYbR48EsSM&t=3607s' 2> voyager.log
      grep -a "^media:" voyager.log | grep -v "codec\|capabilities"

Commands:

    RADV_EXPERIMENTAL=video_decode mlx-out/bin/vulkan-decode --trace test.mp4 out.png 50
    ffmpeg -i some.mp4 -c:v libx265 -pix_fmt yuv420p10le -tag:v hvc1 hevc10.mp4
    RADV_EXPERIMENTAL=video_decode mlx-out/bin/vulkan-decode --trace hevc10.mp4 hevc10.png 50
    ./mlx build webkit-mlx-voyager && tools/check_voyager.sh

## Video: what comes next

1. VP9 (task 91): std.vp9 reads the uncompressed header, superframes and
   reference slots (commit 39131eb, tests/425). Next is std.vp9.decode:
   bool decoder, compressed header (probability updates), partitions and
   modes, motion vectors, the 8-tap filters with scaling, DCT/ADST to
   32x32, loop filter, backward probability adaptation; then a Pool like
   H.265's. Verify against libvpx's test vectors (per-frame MD5s,
   https://storage.googleapis.com/downloads.webmproject.org/test_data/libvpx/).
   The tables can be generated from the standard's data (default
   probabilities, coefficient probabilities, scans, quantizers).
2. WebM/Matroska: an EBML reader feeding std.mp4's Movie/Track/Sample
   shapes (std.mp4.parse could dispatch on the EBML magic), so that the
   player and MSE take WebM unchanged; `video/webm` with `vp09`.
3. Vulkan VP9 decode: std/registry/vulkan/video.xml has the VP9 std
   headers, but they are not materialized into std.vulkan.video yet.
4. AV1 (task 92): CPU decoder, Vulkan AV1 decode, `av01` in MP4/WebM.
5. Opus (YouTube's WebM audio): std.mp4 knows the codec, no decoder yet.

## Voyager without a graphics card: loading and painting (2026-12-23)

The starting point: a page of Adobe's in brixOS, 3840x1080, painted by
the processor: 300 % processor time and 4 to 10 pictures a second. What
was done, on the branch wt-voyager-load, with wt-voyager-fast merged:

- The network off the main thread: requests side by side for the whole
  browser, HTTP/2, TLS sessions taken up again, compressed answers undone
  while they come (std.http.engine), and cryptography in the processor's
  own instructions (std.crypto.machine). PORT.md "Network".
- Pictures decoded when they are painted and by helpers, at the size they
  are shown, those on the screen now first; PNG, JPEG and WebP decoders
  three to twelve times as fast. PORT.md "Images".
- Skia's painting on the CPU: a picture scaled four times as fast, empty
  and covered areas passed over, large areas shared by several threads.
- std.shaping passes over the lookups of a font that have nothing for a
  word's glyphs: a word in 8 to 20 microseconds instead of 17 to 105.
- A frosted bar's surface keeps its memory from frame to frame: a fifth less
  for each frame while the page under the bar stands still.

Measured in the cloud container (4 processors shared with a dozen other
programs, so Voyager had about a third of one; processor time counts, not
the clock), 3840x1080, `--no-gpu-compositing`, wt-voyager-fast's build of
commit d65c51f25 before, this branch after:

| Page | Before | After |
|---|---|---|
| 300 small files (241 pictures, an animated WebP), ours | loaded after 23.6 s, 9.4 s of processor time, 80 pauses over 50 ms | 1.0 s, 2.2 s, 5 pauses |
| News page with 100 large pictures, ours | loaded after 38.7 s, main thread silent for 30.6 s | 0.5 s, no such pause |
| Adobe's page, first 14 s | empty, main thread silent for 8.0 s | shown, 22 frames, at most 2.2 s |
| The Guardian, first 9 s | empty to the end, silent for 21.3 s | shown, 122 frames, 4.1 s |
| IKEA | the header alone, no picture | all pictures |
| GitHub, a repository | empty after 9 s, 3.4 s of processor time | shown, 2.9 s |
| Wikipedia, "Deutschland" | empty after 23 s | shown and loaded within 30 s |
| YouTube's front page | 3.4 s of processor time, silent for 8.8 s | 3.1 s, 7.6 s |
| One frame of a moving page with pictures | 83 ms of processor time | 21 ms |
| One frame with transparent layers moving | 46 ms | 10 ms |

Not done, by weight:

1. Video on the CPU is now the largest cost: half of what Adobe's page
   and the Guardian's take. The graphics card's decoder is the way out.
2. Pages' own scripts and WebKit's layout (YouTube, a very long article)
   still hold the main thread for seconds on a slow machine. A page that
   listens to the wheel itself (IKEA's, the Guardian's) moves only when
   that thread is free: two to five seconds after the wheel here, while
   the page still loads.
3. A frosted bar over the page is painted from what lies under it, for
   every frame, and Adobe's frames always damage the whole window.
4. An animation that shows nothing (off the screen, transparent) still
   makes the compositor walk the page's layers for every frame: 3 ms each
   on IKEA's page, for no changed pixel.
5. A character no font of the page has costs a search through all fonts,
   each time (std.fontconfig; 3 % of the long Wikipedia article).

Not known: frames a second and processor load in brixOS. Only the machine
itself says that; no QEMU was run for this.

## Other open tasks (from the task list)

- ELF writer: versioned dynamic symbol references (verneed).
- Itanium ABI: reuse tail padding of non-POD base classes.
- mlx4 gaps: i128 if-expression upper half and literal sign; narrow
  integer shifts and `~`; `f(x.?)` as a call argument; u128 constants
  above 2^64; `extern("c") var`.
- mlx-cc: `std::vector<std::tuple<long, Str>>::push_back` corruption.
- Running jsc on scripts, WebKit's build steps and code generators in Mlx,
  the WPE configuration, libpas back as WebKit's allocator.
- Convert the repository to std's containers, std.heap and `@noncopy`.
- mlx0 (the Zig bootstrap compiler) no longer parses
  compiler/selfhost/main.mlx's closure: `MLX0=zig-out/bin/mlx0
  tools/check_bootstrap.sh` fails at its step 3 ("[mlx0 3/7]" is never
  reached). The Zig sources are of 2026-10-11. With the mlx0 built
  2026-12-02, run on 2026-12-03 at f5a157fd3, at 3b8693b5a and at
  threads/m0's 2cc0dd6be alike: 101 errors (it stops after 100), the
  first in its log std/src/diagnostics.mlx:397:38 MLX-E2007
  "Unexpected token in expression", then std/bootstrap/os/brix.mlx from
  102:9 on (MLX-E2001 "Expected aggregate member name" at a `pub
  const` inside a struct, Status's first; "Expected top-level
  declaration" after them).
  Without mlx0 the step says skip and the check passes, so a run
  without mlx0 says nothing of it.
- tools/check_crash_report.sh passes the host crash fixtures, then stops
  before its later mlx-cc checks: projects/brix/tools/display, gpucheck
  and vkinfo do not install the crash report (std.crash install() first
  in main).

## Smart Threads, phase A: steps 1 and 2 (branch threads/m0)

docs/internals/threads/SMART-THREADS.md 4.0 and 4.2. The kernel counts
its own work (projects/brix/kernel/counters.mlx; system_info's words
273 to 297, no word before them moved), and three checks say what a
single-threaded program sees:

- (P) tools/check_brix_passes.sh: the kernel's passes, its lock's holds
  and the user cycles, five runs at five phases at `-smp 1` and `-smp 4`
  under `-icount shift=0,sleep=off`, the medians against
  tools/brix_passes.expected (each at the recorded median and 1%; at
  `-smp 4` a system call's and a fault's holds and the two passes each
  kernel entry runs there too, with the QEMU they were recorded under).
  Before it runs it checks on the code graph that each pass and lookup
  reads the process table at one place, in its loop, which counts its
  rounds. Every run is the same run after run, under any load.
- (S) tools/check_single_thread_speed.sh: tests/threads/single_speed.mlx
  operation by operation in user instructions on the host (mlx-profile
  --count) and in user cycles on brixOS (34 operations, the heap's carve
  and slab path and a clock read among them), and on brixOS
  single_speed as a whole, mlx4 building a compiler of fixed sources and
  `nebula --script`, against tools/single_thread_speed.expected.
- (I) tools/check_threads_identity.sh: Ic (one tree, two compilers,
  whole files) and Is (two trees, one compiler, what is loaded) over
  701 items: the toolchain, every numbered test, the desktop session,
  Nebula, Observatory, the libraries in Mlx that the WebKit port and
  mlxlibc's programs load, and brixOS's kernel, brix-image, tools and
  coreutils. Is of f5a157fd3 and the branch finds the eight programs
  steps 1 and 2 change: the kernel, brix-image, sysinfo, the native
  test tool, smp-spin, mlx-profile, and logserve and
  tests/461_logserve_runtime (only the literals of report.mlx's
  functions they do not call). Its limit, said in its report: mlx4
  keeps the string literals of functions it does not emit, so an unused
  function's literal shows as a difference (a compiler change, not
  made).
- tools/check_brix_all.sh: every tools/check_brix*.sh once, against
  tools/brix_checks.expected (35 checks). tools/check_brix_smp.sh types
  each line once the one before has answered (it failed under load with
  fixed sleeps). tools/check_brix_shape.sh failed once inside it
  beside other agents' runs (on the screen the letters' spread 2465
  thousandths against 3127 drawn for the mode's shape: not about half)
  and passed its second run; run ten times more beside other QEMU runs
  it failed once at the same figure another way ("no letters on the
  screen to measure": twenty screen dumps held none) and passed nine.
  The cause is not found (seven of the ten kept the screens of a
  failing run, and none of them failed): the figure depends on when the
  screen is dumped. It is the boot screen's check (ignition and the
  display), not the counters'.

What the counters cost, under `-icount` (instructions; not measured on a
real processor; decision 5.1): at `-smp 1` 164 more a system call
(+7.4% of a `clock_read` call), 207 more a fault, 386 more a tick; at
`-smp 4`, where every kernel entry also runs two counted passes, 385
more a `clock_read` call (+5.1%), 413 a Linux `getpid`, 409 a wait, 372
a fault, 514 a tick. The boot blob takes the clock and processor-id
operations first, so each of its other operations tests two more (4
instructions): the boot to the first program is 1.66% longer at `-smp 1`
(27,643,993 to 28,102,077 instructions) and 0.38% at `-smp 4`. The
kernel's code grew 4,320 bytes and its data 35,024 (32,768 of them the
processors' user clocks, two cache lines each for 256 processors), the
boot image 40,960.

## Smart Threads, phase A: step 4, K1 (branch threads/k1)

docs/internals/threads/SMART-THREADS.md 4.2, step 4 (its "As built"
says what was settled on the way). A refactor of the kernel, one thread
a process, with no change of behaviour meant: a `Process` keeps what a
program has, a `Thread` what it does.

- projects/brix/kernel/thread.mlx: `Thread` (its wait, its registers,
  SSE registers and FS base while it does not run, the processor it ran
  on last, its processor time, and step 1's user cycles, now a
  thread's), `Brief` (16 bytes: whether it is ready, runs, waits or is
  stopped, its wait's kind and deadline, its process: all the
  scheduler's passes read of a thread) and `Threads`, the table with the
  bounds of decision 5.2 (256 slots and 15 a further processor, a
  process at most max(256, 2 x processors + 64) and half the table, as
  many slots kept for first threads as the process table has entries),
  a process's first thread in its process's slot when that is free,
  else the lowest free slot (any other thread: the lowest free), `top`,
  and ids (slot + 1) | generation << 12; a brief marks a first thread
  (`Brief.FIRST`), so the count of the others comes down when one ends.
- process.mlx: `ProcessState` (free, alive, stopped, zombie; a zombie
  holds its process slot and no thread), `threadCount`, `mainThread`,
  `eventThread`; the upcall's thread is `Events.upcallThread`.
- scheduler.mlx: the process records, thread records, briefs and Linux
  views made once in contiguous frames; `current` holds a processor's
  thread slot; the five passes go over the briefs up to `top`, round the
  thread slots, and open a thread's process, record and view only for
  the thread of their round.
- linux/threads.mlx: `LinuxThread`, the Linux layer's view of a thread
  (the mask, the pending set, the alternate stack), out of
  linux/signals.mlx's `Signals`, which keeps what a process does with
  each signal.
- The bounds are shown by a host model, tests/threads/thread_table.mlx
  (thread.mlx built for the host; exit 13, and five planted faults each
  fail it): a kernel with one thread a process cannot reach them. No
  script runs it yet.
- (P), tools/brix_passes.expected recorded at edits 3, 4 and 5 (each
  commit says what moved): the entries a pass reads about halved
  (`-smp 1` scan 17.18 to 9.27, deadline and tell 16.00 to 4.61 and
  3.93; `-smp 4` runnable and quiet 37.18 and 37.21 to 20.63 and
  20.66); a system call's hold 4,089 to 4,137 cycles at `-smp 1` (+1.2%:
  the thread's slot and record on the way in and out of the kernel, the
  Linux view on the way out) and 12,749 to 12,288 at `-smp 4`; a fault's
  9,185 to 9,230 and 15,214 to 14,544; `floats`' user cycles 950,274,668
  to 950,274,542 (edit 4: within the bound, the timing the programs
  between the two `sysinfo` runs see). The code-graph rule of
  check_brix_passes.sh is over the briefs now.
- Run on the step's last kernel (3d19120c9): tools/check_brix_all.sh,
  34 of the 35 checks of tools/brix_checks.expected passed in one run
  (check_brix_passes.sh among them, on the record above);
  check_brix_libc failed there twice because that checkout's mlx-out
  had no mlx-cc headers and no mlx-ld ("mlx-cc: cannot find stdio.h"),
  and passed alone once the cc group's header link was there and mlx-ld
  built (`./mlx build mlx-ld`). (A TMPDIR with a long path made the
  QEMU monitor's socket path longer than 108 bytes, and check_brix_apps
  failed on it; a short one fixed that.) (S)'s brixOS half within its
  bounds, and the same as with the base kernel to the measure's spread
  (single_speed 339,360,362 against 339,360,229, mlx4's build 217 fewer,
  nebula's script 84 fewer; mlx4's build is 0.14% above d20f05e10's
  record with either kernel: the compiler it runs changed since);
  tests/run_std_modules.sh, tools/check_bootstrap.sh (mlx0 not built:
  skipped), tools/ensure_compiler.sh (the installed compiler, nothing
  rebuilt), mlx-codemap layers (0 against the rules), cycles (as at the
  base) and unresolved (in the touched files only the generic
  PerProcessor's members); `mlx-codemap diff f1f49e04d`: 140 added, 88
  changed, 32 removed in 13 files. Not run: (I) (the step's entry names
  (P); no compiler or std file changes), the host half of (S) (host
  programs, no kernel), `./mlx build android` and the aarch64 checks
  (step 3's, not on this branch).

## Smart Threads, phase A: step 6, S1a (branch threads/s1a)

std made safe under threads before it has a thread API
(docs/internals/threads/SMART-THREADS.md 4.2, step 6, "As built"):

- The seam std/bootstrap/os/wait.mlx (Linux: a private futex;
  wait.brixos.mlx empty until step 8): pages.mlx's sleepOn, wakeOne and
  yield, std.sql's and fontconfig's locks, the video decoders' pools and
  std.crash's gate wait through it. Left on Linux's futex: the decoders'
  joins (a thread's id word, a shared futex), the splash's bands, the
  PulseAudio and PipeWire shims, and the tests that test the call.
- The heap's lock spins 40 looks, then sleeps through the seam; its
  large path takes no lock (its count and bytes words of their own). A
  process that calls std.heap.noteThreadStarted() (std.thread will; a
  program that clones by hand does) keeps freed large mappings (32 page
  counts of 8, max(64 MiB, 2 MiB a thread), handed out zeroed, none
  under MLX_LEAK_CHECK) and up to 4,096 empty tiny pages; one that never
  calls it maps and unmaps as before.
- Of SMART-RUNTIME.md 5.2's 86 written globals of the closure, 73 made
  safe in their code (no unsafe { } yet: steps 22 and 23) and 13 left to
  the main thread (std.turns' 3, the frame timeline's 5, upcalls.mlx's
  5; the timeline's four setup globals were made safe in the review,
  69 and 17 in the first count), each named in the plan. host.brixos.mlx
  takes no lock (3.6 #18), and its tables need no setting up (their
  initial values are zeros). The heap keeps freed mappings of at most
  2 MiB once a thread started (a kept block is cleared whole).
  std.turns.begin releases nothing on a thread other than the one that
  located the arena; std.crash reads the faulting thread's arena and
  stack from its registers, and a second thread's crash waits at the
  gate.
- tools/check_std_threads.sh: four fixtures of tests/threads on threads
  started by hand (crash_two_threads, heap_large_threads,
  tinypage_threads, thread_turns_raw), each run five times.
- (S): no operation costs more, on the host or on brixOS; the small
  classes are 14 instructions fewer, a large block 77, carve-32768 595,
  a brixOS file call 18 cycles. Recorded again at 795380a24. (Is): 328
  of 704 items change, each through a changed function or the page
  allocator's watcher words; the kernel and 8 libraries and tools and
  367 tests stay. The runtime tests, check_bootstrap.sh (mlx0 as at
  f1f49e04d) and the 35 brixOS checks (tools/check_brix_all.sh, (P)
  among them) pass.

Open: brixOS's threadId() is 1 until step 8; a clone child has no
alternate signal stack (its stack overflow is not reported); the crash
handler's per-frame fill moves can give back values other threads put
in a shared arena meanwhile (as before); std.leaks reads only the first
8 KiB of the environment (as before); MLX_HEAP_KEEP is not built.

## Smart Threads, phase A: steps 3, 4 and 6 on one branch (branch threads/a346)

docs/internals/threads/SMART-THREADS.md 4.2, the entry "Steps 3, 4 and
6 on one branch" (after step 6). Step 3's branch (threads/c0), step 6's
merged into it, then step 4's. Step 3 has no section of its own here,
so first in short:

- Step 3, C0 (SMART-THREADS.md 4.2, step 3, "As built"): the builtins
  @arena(), @arenaSwitch(base, end), @pause() and @cycles() in sema, LIR,
  the lowering and both backends (@arenaSwitch is a barrier: nothing
  forwarded across it, never removed, never inlined; refused on aarch64
  with MLX-E9001 until L11); the frame probe (frames above 32 KiB
  entered a page at a time, only in programs with an @arenaSwitch left
  once unreachable code is removed); `mlx4 --report=frames`, which marks
  each probed frame; tools/ensure_compiler.sh's probe switches_arenas;
  tests/run_threads.sh and the fixtures of tests/threads (the review's
  second round added arena_switch_inline and arena_switch_refused); spec/00-language/atomics-tls.xml's <Arenas>, MLX-E9001
  in the diagnostics, the arena builtins in memory-and-concurrency.md.
  No program changes ((Ic): 704 the same), and the compiler builds
  itself under brixOS 1.5% faster than the base (escape's answer kept
  per opcode, dead instructions skipped by the emitters).
- The merges: step 6 into step 3 without conflict, the compiler rebuilt
  to its fixed point (std/bootstrap changed under it); step 4 with one
  conflict, in this file (step 4's and step 6's sections, both kept). No
  file of code is changed by two steps.
- (P), tools/brix_passes.expected recorded again at 7d3f688a8: the
  `-smp 1` system call 4,137 to 4,144 cycles and `floats`' user cycles
  950,274,542 to 950,273,622, both step 6's (its larger std, which the
  kernel copies inside the call that starts a program; the same +7 and
  -920 on the base kernel); every other figure the same or within the
  five phases' spread.
- (S): the host as step 6 recorded it (795380a24); brixOS's half
  recorded again at 7d3f688a8: on 795380a24's input step 3's compiler
  builds in 1.49% fewer cycles, and the fixed input is now this
  branch's sources (mlx4-build 4,899,687,174, +0.96% for them);
  single-speed and nebula-script within the kernel's spread.
- (I): (Ic) 704 items the same; (Is) 329 of 704 differ, exactly step
  6's 328 (step 3's 20 among them: mlx4, mlx-cc and 17 compiler tests)
  and step 4's kernel.
- Run on the branch: tests/run_threads.sh, tools/check_std_threads.sh
  (four fixtures, five runs each), tests/threads/thread_table.mlx (exit
  13), the 442 runtime tests (`tests/*_runtime.mlx`; as at f1f49e04d
  but 153, which exits 13 now), tests/run_std_modules.sh (139),
  tools/check_bootstrap.sh (its
  mlx0 step fails as at f1f49e04d, the others pass),
  tools/ensure_compiler.sh (nothing rebuilt), ./mlx build android,
  tools/check_aarch64_encoder.py (139 of 139),
  tools/check_script_pipes.sh on the four changed scripts,
  tools/check_brix_all.sh (34 of 35 pass; check_brix_session fails,
  below), mlx-codemap layers (0), cycles and unresolved (as at
  f1f49e04d).

A finding: tools/check_brix_session.sh fails on this branch in 6 of 8
runs (in check_brix_all.sh's run and alone, at low load too), always
where root's `powerask poweroff` is refused: sentinel's line, which the
init relays to the console, comes after powerask's own line and the
shell's prompt, and the check's `^login: power off refused` is not
found. It passes 4 of 4 at f1f49e04d, 3 of 3 with step 6 alone and 2 of
3 with step 4 alone: step 4's scheduler goes round thread slots, which
can order the woken programs otherwise. Not fixed at the merge (step
4's to decide); settled in the review's first round, below: the
scheduler keeps the order of before.

The review's first round, settled (77235fa06 the compiler, 0409646cb
std, c8e34c1d3 the kernel, 2c5fd6bbd two checks, 2f57c30fd (P)'s
bounds, and the docs commit;
SMART-THREADS.md, each step's entry and the merged branch's entry,
say what was wrong, how it was shown and what holds now):

- Step 3: no export is inlined where arenas switch (at -O2 and -O3 one
  was), a plugin's export unmaps its own arena (it unmapped the one
  switched to), an export's `--stack-arena` frame is probed, MLX-E9001
  only for switches that survive, ensure_compiler.sh's switches_arenas
  probe asks for the frame probe too, an unknown `--report=` prints no
  stray line and @arenaSwitch takes addresses (usize) alone;
  tests/run_threads.sh finds @cycles' join in the program's bytes.
  Fixed point 1,923,376 bytes.
- Step 4: one thread a process runs in its process's order again (the
  finding above: check_brix_session passes), system_info's switches
  count a change of process (the probe's 100 short children at -smp 2:
  100 switches, where 274bf6c9d's kernel counted 1 or 0), and an entry
  reads its process and thread from the processor's record: (P)
  recorded again, the `-smp 1` system call 4,120 cycles (4,144 at the
  merge; step 1's bound 4,130). A record of (P) lowers a bound and
  never raises it now (each record had written its own median and 1%,
  the call's bound up to 4,186), and the file holds step 1's bounds of
  the `-smp 1` call and fault again (2f57c30fd).
- Step 6: a thread that fills its own arena and fails is reported;
  std.turns' main frame is the main thread's; framesOn from two threads
  answers both; the GPU record is written under gpuLock; host.brixos
  writes a handle by compare-exchange and makes a call that answers
  invalid_handle again with the descriptor's new handle (a brixOS file
  call 9.00 cycles fewer); the gate wakes only a sleeper. mlxlibc's
  sigaction on brixOS: RT 5.2 says it, step 10 takes a lock word.
- Outside the steps: check_brix_lock.sh ends the compositor's line
  before its end mark, (S)'s verdict names both halves; the doc
  figures the tree does not give (448 runtime tests, Nebula's frames)
  say which they are.
- (S)'s brixOS half recorded again at 274bf6c9d: file 1,268.41 to
  1,259.41 cycles a pass, mlx4-build +0.0117% (the settle's compiler
  and std in the mlx4 that builds; not the descriptor calls),
  single-speed and nebula-script -0.0005% and -0.0001%.
- Run again after the settle: (Ic) 704 items the same; (Is) the same
  329 items differ as before it; (P) every figure the record's, and
  the same again when recorded with the bound rule, then checked; (S)
  both halves as recorded, twice; tests/run_threads.sh,
  tools/check_std_threads.sh (six fixtures, five runs each),
  thread_table.mlx (exit 13), the 442 runtime tests (each as before the
  settle), tests/run_std_modules.sh (139), tools/check_bootstrap.sh
  (the mlx0 step as at f1f49e04d, the others pass),
  tools/ensure_compiler.sh (nothing rebuilt), ./mlx build cc,
  tools/check_brix_all.sh (35 of 35, each on its first run;
  check_brix_session alone 3 of 3 more), ./mlx build android,
  tools/check_aarch64_encoder.py (139 of 139),
  tools/check_script_pipes.sh on the six changed scripts, mlx-codemap
  layers (0), cycles (39, as before) and unresolved (nothing of a kind
  not named at the merge).

Open: what each step left open (SMART-THREADS.md's entries); no script
runs thread_table.mlx yet; mlxlibc's sigaction on brixOS (step 10);
check_bootstrap.sh's mlx0 step, red as at f1f49e04d (mlx0's own parse,
outside the plan).

## Smart Threads, phase A: step 5, K2a (branch threads/k2a)

docs/internals/threads/SMART-THREADS.md 4.2, step 5 (its "As built"
says what was settled on the way). The kernel's groundwork for a second
thread a process, none of it observable with one thread but through
(P) and the new checks; a commit an item, on 00960717d.

- The loaded set (memory.mlx, process.mlx): `Space.activate` takes the
  set of the space it loads and keeps `Process.loaded`; a process with
  one thread found with other processors in its set is said once
  ("brixOS: the loaded set ...", which check_brix_passes, smp,
  smp_many and regions fail on), made right, and the kernel goes on.
  (Since step 27's part (2) the audit of the threads looks at the sets
  instead, and its line is what those checks fail on.)
- `Process.prepare(address, length, write)`: one walk of the tables a
  page; a call's write to a copy-on-write page copies it first, and a
  page read-only to the program is the call's bad address (the kernel
  stopped on a kernel-mode page fault before). No kernel entry inside a
  hold is left in (P)'s workload (238 before); floats' user cycles
  950,267,790 to 950,267,706 (-84; said since review round 1). Since
  round 1 a read makes only the pages it writes the process's own
  (`Process.prepareRead`: a 16-byte read into 256 pages shared after a
  branch copied 256), and poll, readv and events_take bound a count
  before multiplying it (poll and readv with a wrapping count stopped
  the kernel).
- Fetch once: bytes.mlx's `User` is the call layers' one way to a
  program's memory; paths, argv and envp, and every record the kernel
  acts on are read once into the kernel. tools/check_brix_fetch.sh
  (new) holds it through the code graph against tools/brix_fetch.audit
  (106 sites, a verdict each, 109 since round 1); it fails on a planted
  second read (since round 1 also through User.once, User.fetch and a
  read helper; what it does not see is in its header).
- `Process.fault` answers true for a page that is present and allows
  the access (another thread made it first): not observable before
  step 7.
- regions.mlx (new): a process's regions in leaf frames of 128 under a
  directory frame, 32,768 a process (256 before), binary searches; an
  exact-address map inside one anonymous mapping keeps it whole.
  memoryobjects.mlx: 4,096 objects (32 before), their records and frame
  lists in frames of their own, a serial number each. At either limit
  the call answers no_memory. projects/brix/tools/regions and
  tools/check_brix_regions.sh (new) are the stress. Since round 1 the
  table refuses only at 32,768 (a map into a full table's middle was
  refused from 32,641 on, after a pack of the whole table), takes its
  frames unzeroed and maps at its end without a search; and
  tools/check_brix_costs.sh (new) holds map, unmap, a fault, a branch
  and a spawn call by call.
- The bound: mappings whose place the kernel chooses end a page below
  the start stack (no_memory beyond); a length beyond the program's
  half is no_memory. Found on the way and fixed: an unmap walked the
  tables a page, so unmapping 64 TiB held the kernel without end
  (`Space.dropRange` walks only the tables that are there).
- The clock (the step's extra item): `Cpu.timestamp` is `@cycles()`;
  it went through the boot blob's SYSCALL only because mlx4 could not
  emit RDTSC before step 3. About 11 instructions fewer a read (counted
  from the code; 22 user cycles fewer an entry of the kernel, measured).
- (P), tools/brix_passes.expected recorded again at the step's last
  kernel (9cfc207a9; every commit says what it moved): `-smp 1` a
  system call 4,119 to 3,981 cycles, a fault 9,203 to 9,155, an
  interrupt 10,671 to 10,597, an idle take 5,469 to 5,408; `-smp 4` a
  system call 12,258 to 12,072, a fault 14,507 to 14,427; the kernel
  entries inside a hold 238 to 0. The cycles' bounds fell to the new
  medians and 1%; no bound rose.
- Run on the step's last kernel (9cfc207a9, with these docs):
  tools/check_brix_all.sh, all 37 checks passed in one run (the 35 of
  tools/brix_checks.expected and the two new ones, recorded there now;
  check_brix_nettile on its second run: in the first another program's
  line ran into the one it waits for on the serial line, "canvas:
  layer: horizon ..."), check_brix_passes.sh among them with every
  figure the record's. (I) Is against 00960717d: 701 of the 704 items
  the same; the three that differ are the step's (the kernel,
  brix-image for the boot blob's chain, the kinds tool for item 2's
  read into a read-only mapping), and with them excepted it passes.
  (S): the host half's 34 operations as recorded; the brixOS half
  within its bounds and below them (single_speed 338,421,458 user
  cycles against 338,578,018, mlx4's build -0.0037%, nebula's script
  -0.0009%; an operation that enters the kernel 22 cycles fewer an
  entry, the clock's). tests/run_std_modules.sh, tests/run_threads.sh,
  tools/check_std_threads.sh, tools/check_bootstrap.sh (mlx0 not
  built: skipped), tools/ensure_compiler.sh (the installed compiler),
  tools/check_script_pipes.sh on the six scripts the step changed;
  mlx-codemap layers (0 against the rules), cycles (as at the base),
  unresolved (in the touched files only names the base has too);
  `mlx-codemap diff 00960717d`: 166 added, 142 changed, 13 removed in
  36 files.

## Smart Threads, phase A: step 9, L2 (branch threads/l2)

`threadlocal var` on x86_64 (docs/internals/threads/SMART-THREADS.md
4.2, step 9, "As built"; spec/00-language/atomics-tls.xml's <TLS>):

- Each thread's threadlocals lie in a thread-local area right after its
  arena's end: the LIR's `tls_address` is `[r15 + offset]`, fused into
  the next load or store. They are laid out in declaration order at
  each type's alignment (8 + offset a multiple of it, r15 - 8 being
  page-aligned), the size rounded up to 8, at most 65536 bytes and an
  alignment of at most 4096 (MLX-E9001 otherwise).
- Initial values are written at compile time into the read-only
  `__mlx_tls_image`, every byte, zeros included, with `__mlx_tls_size`
  beside it; the image holds what constant images hold (numbers,
  enums, optionals, structs and arrays of them, and the addresses of
  functions, string literals and constant tables). A call's result and
  a variable's address are refused with MLX-E5001 (since review round 1
  its message says what the image holds: a named constant aggregate,
  float arithmetic and a comptime call are refused too, as they were).
  `@tlsImage()` is the image as a `[]const u8`, empty without a
  threadlocal.
- Since round 1: `threadlocal` is followed by `var` alone (MLX-E2001;
  `threadlocal const` was a variable), and a threadlocal of an untyped
  number with no type is MLX-E9001 (it was 0 bytes). The area comes
  with a threadlocal in any module of the import closure, used or not
  (said in the spec; step 8 weighs it before std has one).
- `_start` of a program that declares a threadlocal maps 1 GiB + 8 +
  the area (mmap on Linux, memory_map on brixOS) and copies the image
  to r15 up to its last byte that is not zero or the end of its last
  address word (a first build copied an image ending in an address word
  short; a fixture holds it). A program without one is built byte for
  byte as before ((Ic): 703 of 704 items the same; the one that differs
  is tests/186, which the base compiler refuses).
- MLX-E9001 where no area is, at the first `tls_address` left after
  optimizing: a plugin (also `--stack-arena`), a shared object, a
  freestanding program, and aarch64 until step L11; on every target a
  threadlocal in a function and an `export` or `extern` one.
- Step 8's part (std.thread does not exist yet) is written into step
  8's entry: `spawnRaw` maps the area after each thread's arena and
  copies the whole image there.
- tests/186_threadlocal_runtime.mlx (was 186_threadlocal_abi_gap):
  two threads started by hand with @spawnThread on Linux count a
  million times each in the same threadlocal and each ends with its
  own count. tests/threads: threadlocal_main_runtime (an image of 4272
  bytes), threadlocal_address_tail_runtime, threadlocal_dead, and seven
  refused fixtures, ten refusals (threadlocal_plugin with `--plugin`,
  `--plugin --stack-arena` and `--shared`). tests/run_threads.sh
  checks them with `_start`'s bytes for Linux and brixOS: 69 checks, 32
  of them new. tools/ensure_compiler.sh's probe lowers_threadlocals.
- Run: the compiler's fixed point (1,941,456 bytes); (Ic) item by item
  (the disk had too little room for the script's two whole builds);
  the 443 numbered runtime tests with the base's statuses and 186;
  run_threads.sh 69, run_std_modules.sh 139, check_std_threads.sh;
  check_bootstrap.sh (the base compiler builds the closure; mlx0 as at
  the base); ensure_compiler.sh; `./mlx build android`;
  check_aarch64_encoder.py 139 of 139; check_script_pipes.sh on the two
  scripts; (S)'s host half (every operation as recorded at ba5ac68fe);
  mlx-codemap layers 0, cycles 39.

Open: tools/check_brix_all.sh, (P) and (S)'s brixOS half not run (the
disk had 0.2 GB free, too little for QEMU's images): every brixOS
program and the kernel are the same bytes by (Ic), but what (S)'s
`mlx4-build` measures (this compiler's own speed under brixOS) is not
covered and is for the step's merge; the brixOS `_start` is checked in
its bytes, not run; step 5's bound in mmapAt must leave room for
1 GiB + 68 KiB; stage 0 (mlx0) refuses `threadlocal var` (MLX-E2001).

## Smart Threads, phase A: steps 5 and 9 on one branch (branch threads/a59)

docs/internals/threads/SMART-THREADS.md 4.2, "Steps 5 and 9 on one
branch". Step 9's branch (threads/l2) with step 5's (threads/k2a)
merged into it (365ad1cb0): no file of code changed by both; the one
conflict was this file, where each had added its section (both kept,
step 5's first). The compiler is step 9's fixed point (the merge
changes nothing of compiler/, std/ or spec/; 1,941,456 bytes at the
merge, 1,946,000 after review round 1 and 1,946,576 after round 2,
which change it), the kernel step 5's.

- Where they meet: step 5's bound on the mappings the kernel places
  leaves room for step 9's area. A probe (not in the tree) ran five
  brixOS programs with threadlocals on the merged kernel at -smp 4 and
  -smp 1, one with an area at the limit (65,536 bytes; `_start` maps
  1 GiB + 8 + 65,536 by memory_map): each exits 13. Step 9's brixOS
  `_start` had been checked only in its bytes.
- (I): (Ic) 705 items, 704 the same, one differs (tests/186, refused by
  the base compiler); (Is) 26 of 706 differ, each a step's own (step
  9: mlx4 for the host and brixOS, mlx-cc, 17 selfhost tests, the two
  186s; step 5: the kernel, brix-image, the kinds tool, the new region
  tool); with them excepted both pass. tools/check_threads_identity.sh
  now lists the region tool, and `--except` reaches an item only the
  second tree has (a test added), which it did not.
- (P): every figure the record's of step 5 (9cfc207a9), each median and
  each phase's least and most at -smp 1 and -smp 4: the kernel and the
  workload are step 5's bytes, and no step moves a figure. Not recorded
  again.
- (S): the host's 34 operations as recorded. brixOS against ba5ac68fe:
  step 5's clock takes 22 cycles off a kernel entry (single-speed
  -0.0462%, nebula-script -0.0009%, six operations that enter the
  kernel), and step 9's compiler builds the fixed input in 238,710
  cycles more (0.0048%; mlx4-build +0.0011% in all). Recorded again at
  90f805609 with this branch's compiler sources as the fixed input:
  mlx4-build 4,972,789,403 (+0.77% for the larger input), single-speed
  338,422,280, nebula-script 3,731,524,443. The check again after it,
  both halves: all 71 figures as recorded.
- Run: the 443 numbered runtime tests (each as on step 9's branch),
  tests/run_threads.sh (69), tools/check_std_threads.sh (seven
  fixtures), tests/run_std_modules.sh (139), tools/check_bootstrap.sh
  with 00960717d's compiler (the closure builds; mlx0's 101 errors as
  at the base), tools/ensure_compiler.sh (nothing rebuilt), `./mlx
  build android --force` (the same bytes as on step 9's branch),
  tools/check_aarch64_encoder.py (139 of 139),
  tools/check_script_pipes.sh on the nine changed scripts,
  tools/check_brix_all.sh (37 of 37, check_brix_libc on its own once
  mlx-cc was built here); mlx-codemap layers 0, cycles 39, unresolved
  as at the base, `diff 00960717d` the sum of the two steps'.

Open: what each step left open, but for what this branch ran (step
9's check_brix_all, (P) and (S)'s brixOS half, its brixOS `_start`;
step 5's bound against step 9's area). The brixOS threadlocal probe is
not a check of the tree; step 8's threads are the first to need one.

Review round 1, settled (SMART-THREADS.md, the same entry): 19
findings, 17 fixed and 2 left open.

- Fixed in the compiler (22eca6386): `threadlocal` takes `var` alone,
  an untyped number without a type is refused, E5001 says what the
  image holds, the image's symbol is checked, check_bootstrap.sh's
  step 2 refuses a threadlocal or a newer builtin in the compiler's
  closure, SPEC_CONFLICTS.md and the spec say what runs and that the
  area is the closure's.
- Fixed in the kernel: a read makes only the pages it writes and poll,
  readv and events_take bound a count before multiplying it
  (6aa8e430f); the region table refuses only at 32,768, takes its
  frames unzeroed and maps at its end without a search (f0b2143a0).
- Fixed in the checks: check_brix_fetch.sh finds a second read through
  User.once, User.fetch and a read helper (bbd7fceee);
  tools/check_brix_costs.sh (new, eb4d74d7a) holds map, unmap, a fault,
  memory_region, a branch and a spawn call by call at 1 to 30,000
  regions; the speed check's header says what a tick (153), a system
  call (164) and a fault (152) add to the user counter (617f773d9).
- Recorded again: (P) (7e0c8aad4: 19 faults more in its workload where
  a program writes pages a read left alone, a fault 37 cycles more on
  the mean, a system call 6 fewer at -smp 1; no bound raised), (S)'s
  brixOS half (274c8aa2d: mlx4-build 608 cycles more on the old input,
  four faults; the fixed input now round 1's compiler sources) and the
  cost record's header (d249917b5).
- Left open: a module-level `const IMG = @tlsImage()` is the backend's
  unresolved symbol, not a diagnostic, as `const C = @cycles()` is
  under 00960717d's compiler (the compiler's constants at module level,
  no step's of the plan); check_bootstrap.sh's step 3, where mlx0 does
  not parse the closure: 93 errors in std/bootstrap/os/brix.mlx (a
  `pub const` inside a struct, which mlx0 does not know) and 8 in
  std/src/diagnostics.mlx. The same 101 come at f5a157fd3, before
  step 1, and at 8747520da, master before #34, so they are no step's of
  the plan.
- Run: (I) ((Ic) 706 of 707 the same, tests/186 excepted; (Is) against
  3bcd219ed 21 differ, each round 1's, against 00960717d 34, the merge's
  26 and eight more; both pass with those excepted); the 443 numbered
  runtime tests (the base compiler's statuses), tests/run_threads.sh
  (75), tests/run_std_modules.sh (139), tools/check_std_threads.sh
  (seven fixtures, five runs each), tools/check_bootstrap.sh (as above),
  tools/ensure_compiler.sh (nothing rebuilt), `./mlx build android
  --force` (the main checkout's bytes), tools/check_aarch64_encoder.py
  (139 of 139), tools/check_script_pipes.sh (12 scripts),
  tools/check_brix_all.sh (38 of 38; check_brix_shape, which failed
  twice at a load average of 28, alone: it fails now and then at any
  load and on 00960717d's tree too, as review round 2 found, not for
  the load); mlx-codemap layers 0, cycles
  39, nothing unresolved in the files round 1 changes.

Review round 2, settled (SMART-THREADS.md, the same entry): 25
findings, 23 fixed and 2 left open.

- Fixed in the compiler (dc8e5cdfb): a threadlocal no code uses, with
  a function's or a string's address as its value, builds in a plugin,
  a shared object and a freestanding program; a global that starts as
  a threadlocal's address is MLX-E5001; check_bootstrap.sh's step 2
  and ensure_compiler.sh's probe see the forms and the symbol they
  missed; test 153 lists tlsImage; memory-and-concurrency.md says what
  the image holds. The fixed point is 1,946,576 bytes.
- Fixed in the kernel: a read's tail is looked at by what is mapped, a
  page table at a time (0178746be, b83d3b8af: a native read of nothing
  into 256 GiB 9.4 s under QEMU, now 25 us; a read into 256
  copy-on-write pages 18,911 cycles), and seven calls that write less
  than they are given make only what they write (0178746be). Outside
  the two steps, older than both (366a13315): a branch or a spawn with
  no descriptor free made a process its parent could not reach; a
  Linux MAP_FIXED_NOREPLACE map replaced what was there; accept with
  an address it cannot write kept the descriptor it opened.
- Fixed in the checks: check_brix_fetch.sh (5e7c6b747) sees what the
  review's ten plants and five more hid; (P) holds the entries inside a
  hold at 0 at both counts (35b272db9); check_brix_costs.sh (a4a31ef07)
  measures reads, the faults that make 16 pages or copy one, maps and
  unmaps among the regions and a full directory, 78 figures, least and
  median held; the objects tool's wait for a child that should not be
  there is one call, not 129,000 clock reads (e446e93ae).
- Fixed in the documents: step 5's item 2 (what the 238 entries, the 9
  faults and the -84 were), item 5 (4,096 objects take 66 processes),
  "A single-threaded program sees" (the image and the boot's hold as
  they reproduce, the read figures), round 1's +19 split, this
  section's compiler size.
- Recorded again: (P) (61bd6bf02: the objects tool's new phase and
  its 300 ms wait in the workload, 138 calls and 31 ticks more, a system
  call and a fault the same; floats' user cycles +42, one digit more
  printed by the sysinfo that opens its window; no bound raised), (S)'s
  brixOS half (18a5774fa: mlx4-build 328 cycles more on the old input,
  24 the compiler's and two faults; the fixed input now round 2's
  compiler sources, 4,982,461,222; checked against the new record at
  the end, the 71 figures the same).
- Left open: a program's text is writable (Process.loadSegments; a
  branch wrote a byte of its text and ran on, on 00960717d's kernel and
  this one): step 7's, before threads share text, said in its entry;
  check_brix_shape.sh's failures now and then, the boot screen's
  (65034126f), no step's, whose cause is found: the splash's first
  frame is black (its fade-in), the next comes about 0.9 s later at one
  processor, and when it is told to quit before that the black frame
  stays. Each failing run's screen was black and the splash had drawn
  one frame, each passing run two; taken in turn, 7 of 10 runs passed
  on each of 00960717d's tree, 7e42be17b's and this one.
- Run: (I) ((Ic) 706 of 707 the same, tests/186 excepted; (Is) against
  7e42be17b 6 differ, each round 2's: mlx4 twice, test 153, the kernel,
  the objects and cost tools; both pass with those excepted); the 443
  numbered runtime tests (round 1's statuses), tests/run_threads.sh
  (85), tests/run_std_modules.sh (139), tools/check_std_threads.sh
  (seven fixtures, five runs each), tools/check_bootstrap.sh (as in
  round 1), tools/ensure_compiler.sh (nothing rebuilt), `./mlx build
  android --force` (the main checkout's bytes),
  tools/check_aarch64_encoder.py (139 of 139),
  tools/check_script_pipes.sh (7 scripts), tools/check_brix_all.sh (37
  of 38: check_brix_shape failed both tries, the race above);
  mlx-codemap layers 0, cycles 39, nothing unresolved in the 19 files
  round 2 changes.

## Smart Threads, phase A: step 7, K2 (branch redesigned-spoon)

docs/internals/threads/SMART-THREADS.md 4.2, step 7 (its "As built"
says what was settled on the way). The step with which a second thread
exists: a process runs several threads on several processors, they wait
on words of memory, and a change of a space reaches every processor
that has it loaded before a frame, or a page, is used again.

- The calls are 88 to 94 (thread_create, thread_exit, memory_wait,
  memory_wake, thread_self, thread_yield, thread_info), each two above
  what the designs write: 86 and 87 were taken on master since
  (system_note, system_graphics; the plan's 3.6 #27, its 3.1 and
  SMART-INTERFACE.md 8 have the numbers as built). native/threads.mlx
  (new), the handle kind thread (12), spec/04-stdlib/os/brix.xml (the
  calls, `<Threads>`, the rules of events and processes),
  std/bootstrap/os/brix.mlx (the bindings).
- Flushes (smp.mlx, memory.mlx, process.mlx, trap.mlx): Vector.FLUSH
  (0xF4), an epoch and each processor's answer (on the interrupt before
  the lock is asked for, in the wait for the kernel and once after it
  has it, in a hold, in a flush wait); held entries (a dropped entry
  keeps its frame with the present bit off, and the slot of its
  change); a process's changes (`Change`, eight: held pages, a
  narrowing, a copy-on-write break whose copy gets its write bit when
  the change is complete); the thread held on its way out without the
  kernel (trap.mlx's `held`), passed over by the scheduler when it was
  switched away meanwhile; a write of the kernel's own completes a
  change in place; a call on memory that must wait first is made again
  (wait.AGAIN). Nothing gives up after a time.
- Threads (thread.mlx, scheduler.mlx): createThread, endThread,
  endOthers (process_replace and execve end the other threads first and
  wait until none is on a processor); a process's end with threads on
  other processors (they are sent an interrupt and leave; its memory
  goes with the last processor that has its space loaded); a stop
  passes every thread over; the waits on words (256 buckets by space
  and address, the outcome decided once); an event sent decides the
  word wait of the thread the process's events go to.
- A program's text is not writable (the open point of review round 2 of
  steps 5 and 9): the pages of a segment without PF_W are mapped
  without the write bit.
- Found by the step's own test and fixed: an idle processor remembered
  the slot of the thread it ran last; when that slot was another
  thread's by then, ended from a third processor while it ran, the idle
  one freed it at its next look for work, and process_replace freed the
  space under the processor that still ran on it (at -smp 16: "the
  loaded set of process ..." and a fault of the kernel's own). A
  processor now knows whether it is on its thread (Current.on).
- projects/brix/tools/threadtest (new, raw std.os.brix calls) and
  tools/check_brix_threads.sh (new), 36 lines a run at -smp 1, 4, 16
  and 64: threads until too_many (127, 149, 239, 255: the table's
  bounds) and a process that still starts there, 1,000 threads made and
  joined, a word handed back and forth, a deadline, a thread with a
  handle; a page unmapped under a reader (it faults, and never reads a
  frame handed out again), 100,000 drops in place under a writer (no
  write lost), a copy-on-write page written by two threads beside a
  reader, an exit word on a shared page, two threads on the same fresh
  pages; kill, an interrupt and a claimed event to a process whose
  first thread joins; calls beside a thread that flips what they read;
  process_exit from a thread while eight spin, process_replace by the
  first thread and by another, a stop and its end. At -smp 1: 0 flush
  interrupts, 0 changes; at 4, 16 and 64 about 100,000 changes each, 0
  waiting at the end. 1 min 42 s for the four on two host processors.
- (P), tools/check_brix_passes.sh, against the record as it stands
  (nothing recorded again): -smp 1 a system call 3,975 to 4,004 cycles
  (bound 4,015), a fault 9,191 to 9,041, an interrupt 10,417 to 10,385,
  an idle take 5,326 to 5,127; -smp 4 a system call 12,055 to 12,109
  (bound 12,176), a fault 14,456 to 14,328. A fault walks the tables
  once where it walked them up to three times, and the waits that end
  without another process are a set, not eleven compares.
- **tools/brix_costs.expected is recorded again and bounds rose**, the
  first step to raise one: an entry of the kernel pays 34 instructions
  for threads (umask 2,249 to 2,283, memory_region 2,572 to 2,606, a
  map 2,384 to 2,419, an unmap 3,211 to 3,304), 1.5% of the cheapest
  call and above the 1% each was held to; a fault, fault-cow, the
  reads, a branch and a spawn are at or below their old bounds. The
  plan's "one load where it takes the lock; nothing else" did not hold
  (its "As built" says what the 34 are). The owner accepted it
  (2026-12-15, decision 5.1): 1.5% is fine to begin with, and the
  entry is made cheaper later.
- tools/brix_fetch.audit: the seven places the thread calls prepare the
  program's memory, and their dispatcher. tools/check_brix_smp.sh holds
  the flush counters at 0 for programs with one thread.
  system_info has three more words (28): tools/check_brix.sh's count
  is 301. Two places held 87 to be the last call and say now what
  follows it: tools/check_brix_vulkan.sh's probe of "the number after
  the last" (95) and tests/540's look at the spec.
- Run, on this step's last kernel (QEMU 8.2.2, TCG, two host
  processors): tools/check_brix_all.sh, 38 of its 40 checks pass: the
  39 of tools/brix_checks.expected and check_brix_threads, recorded
  there now, but two. check_brix_build fails as it does on 09152beb
  without this step (`brix/gpucheck` built from the archive's files:
  "tests/497_gcn_compiler_runtime.mlx: module graph could not be
  loaded"), and check_brixfs_fuse did not run (no /dev/fuse on the
  machine). In the full pass check_brix_fetch passed on its second run
  (the audit lacked the dispatcher's line, added meanwhile); eight ran
  by name afterwards: check_brix_libc once mlx-cc was built,
  check_brix_vulkan once its probe was moved, and apps, console,
  desktop, choice, displays and efi once the machine had the fonts and
  OVMF they need. tests/run_threads.sh; tools/check_bootstrap.sh (mlx0
  not built: that part skipped); tests/run_std_modules.sh: 145 pass
  and three fail as on 09152beb (tests/487: check 130, tests/502: check
  4, tests/517 does not compile). The compiler built from this tree is
  byte for byte the one built from 09152beb with the same version
  module, and mlx4 for brixOS has the same loaded segments.
  mlx-codemap layers 0 against the rules, cycles 39 as at the base,
  unresolved in the touched files only names of the kinds the base has
  (members reached through PerProcessor, the atomics' words); `diff
  HEAD`: 377 added, 136 changed, 0 removed in 25 files.
- Moved onto e533e75b7 (2026-12-15). Master's 51 files since 09152beb
  are none of this step's; its compiler folds constant shifts and
  divisions, and mlxlibc, mlx-cc and std.crash changed. With the
  compiler built from there (its fixed point, 1,951,968 bytes) these
  ran again and pass: check_brix_costs (the same figures: umask 2,283),
  (P) (-smp 1 a system call 4,004 cycles and a fault 9,039; -smp 4
  12,110 and 14,334), check_brix_threads at 1, 4, 16 and 64,
  check_brix_smp, check_brix, check_brix_crash, check_brix_libc and
  check_brix_fetch. The rest of the list was not run again there.

Open: (I) and (S) were not run (the list's 700 programs and the
user-mode counts take hours on this machine); neither were the numbered
runtime tests, `./mlx build android` and the aarch64 encoder's check
(the step changes nothing of the compiler). The 34 instructions an
entry pays are to be taken down again (the owner accepted the raised
bounds of tools/brix_costs.expected until then). A processor that
never answers is not named by system_info (it counts what waits).
thread_yield(id) gives the named thread no preference yet. The kernel's
Linux layer has no threads (step 34), so a program of the Linux view
has one thread; mlxlibc's come with step 10.

## Smart Threads, phase A: step 10, X0 (implemented; limitations remain)

mlxlibc's brixOS futex wait and wake use native `memory_wait` and
`memory_wake`. Relative wait timeouts become monotonic deadlines; native
statuses become errno values. Private and process-local non-private
waiters share the same key. `FUTEX_REQUEUE` and `FUTEX_CMP_REQUEUE`
use native `memory_requeue`; compare, wake and move happen in one kernel
entry, and the oldest waiters are woken before subsequent ones move.
Shared futexes and other futex operations remain unsupported.
`pthread_create` starts a native thread with its TCB as thread pointer,
its ID word cleared and woken at exit, and an address-space reservation
immediately below its usable stack (above the alternate signal stack).
The reserved page cannot be lazily faulted in or covered by
`MAP_FIXED_NOREPLACE`; an explicit `MAP_FIXED` may replace it. On brixOS
the stack also allows room for mlxlibc's stack arenas in the entry and an
export called from C, including when a 16 KiB stack was requested.
`exit` ends the calling thread, `exit_group` the process;
`gettid` and `sched_yield` use the native thread calls. The four-thread
C fixture in `check_brix_libc.sh` exercises errno, mutexes, heap and
files without the kernel's Linux layer; it also runs the pthread section
of `tools/mlxlibc_check.c` unchanged, a C++ pthread ABI fixture, and
`pthread_exit` versus process-wide `_exit`. Thread names are kept in the
TCB and the affinity query reports every running processor until K4a
supplies thread control. A thread CPU-clock query reads process CPU time
until then. Detach and thread exit atomically choose one stack cleanup
owner. Concurrent C signal registrations are serialized,
and a SIGSEGV handler receives the fault address from the brixOS upcall.
The guard test overflows a pthread's stack and checks both the fault's
address and the byte immediately below the guard, and the pthread test
checks that another mapping cannot take the reserved guard. The
`pthread_mutexattr_setprotocol` declaration and `PTHREAD_PRIO_INHERIT`
constant come from the generated `compiler/libc/api/pthread.mlx` header;
the protocol selected a plain mutex until step 18 (below: it is a mutex
the kernel knows the holder of and hands over now).
K2d must preserve reserved regions when it later reuses addresses.

## Smart Threads, phase A: step 8, S1b (branch smart-threads-step8, in progress)

docs/internals/threads/SMART-THREADS.md 4.2, step 8 ("As built so far"
there). Step 7 is on master (#47).

In: the brixOS seam (wait.brixos.mlx on memory_wait, memory_wake,
thread_yield; pages.brixos.mlx delegates, `release` one call);
`std.sync` (`std/src/sync.mlx`: the word layer, `Lock`, `Once`;
the four lock copies of sql, fontconfig, shaping and collation call it
through one-`return` wrappers, so the inliner keeps a lock one call;
sql's `threadId()` on brixOS is thread_self, asked once per thread and
kept in a threadlocal); `std.thread`
(`std/src/thread.mlx`, `thread_os.mlx`, `thread_os.brixos.mlx`:
`spawnRaw`/`spawnRawInto` on an arena of the thread's own, the sizes of
`Options.arenaSize`, kept pairs, the registry, the block, `current()`,
`id()`, `RawThread.join`/`joinUntil`/`detach`, `Turns`,
`parkRecord()`). Neither is imported by
std.mlx (`@import("std.sync")`, `@import("std.thread")`): the export
guard is not rekeyed yet. The closure's hook
(`std/bootstrap/thread_block.mlx`: the header's layout and
`threadBlock`, null until the first spawn): std.crash's `context` and
`contextAt` are the calling thread's, and the handler finds the
faulting thread's block from r14/r15 without the hook, and names the
thread (`  on thread ID "NAME"`, `Options.name`); brixOS's crash gate
names `thread_self`. std.sync's parking lot (`Parked`,
`WaitList`, `park`, `unpark`, `cancel`). Step 6's fixtures start their
threads with `spawnRawInto` on brixOS (tests/threads/raw_threads.mlx);
stack_hole_runtime and threadlocal_main_runtime run on brixOS,
threadlocal_threads is tests/186 through `spawnRaw`. The kernel: a
fault of a thread while another's upcall runs no longer restarts that
upcall over its stack (two threads failing at once); the thread yields
and faults again after it (trap.mlx).

Runs: tools/check_brix, check_brix_smp and check_brix_threads with the
seam; check_brix_threads -smp 4 with std's two thread tests in brixOS;
tools/check_std_threads.sh (5 runs, the two new fixtures included);
tests/345, 372, 375 (and 372 built for brixOS); tools/check_harfbuzz.sh;
tools/check_brix_threads.sh at -smp 1, 16 and 64; tools/check_profile.sh
(the two-thread fixture samples both workers).
(S): the host half passes (lock 50 instructions a pass, 5 fewer than
recorded; sql-mutex 119, 5 fewer). The brix half was recorded again,
with the owner's leave (2026-12-15, "später optimieren"): every system
call costs 7 user cycles more since step 7's kernel (clock 264 to 271,
wait 231 to 238, large-65536 +14, file and carve-32768 +21), and
sql-mutex 105 to 290 since its `threadId()` asked thread_self where it
answered 1 (a recursive lock's owner must be the thread's); with the id
kept in a threadlocal after the first ask, 114 (recorded).

New tests: sync_park, thread_identity_foreign, files_threads (brixOS),
thread_churn (200,000 threads twice; 8 s on the host), and the
worker's own context in crash_full_arena_size's report; host
(tools/check_std_threads.sh) and brixOS at -smp 1, 4, 16, 64
(tools/check_brix_threads.sh), tools/check_brix_crash.sh.

Open in step 8: `Options`' other fields; (I). The parser-wide export
guard remains conservative for programs importing `std.thread`, as the
language requires; `std.mlx` deliberately imports neither thread module,
so programs without threads keep export inlining.

## Smart Threads, phase A: step 13, K2d (a mapping's addresses handed out again)

docs/internals/threads/SMART-THREADS.md 4.2, step 13 (its "K2d as
built" says when a range may be handed out again and where the plan and
the code differ; where they do, the code wins).

- A process that has had a second thread gets the addresses of a
  mapping the kernel placed again, once the whole of it is unmapped
  (projects/brix/kernel/process.mlx: `reuses`, set at the first
  thread_create by native/threads.mlx; the tables `placed` and `freed`,
  both `Regions`; `place`, `fromFreed`, `giveBackPlaced`). A placement
  takes the lowest range given back that holds the mapping and the page
  after it, then the addresses above the last one, as before. A range
  is passed by while a change of step 7 lies over it, and an extent is
  not given back while a region is left in it: a hole a program cut out
  of a mapping and a reservation with no pages (mlxlibc's guard under a
  pthread's stack, std's under a thread's) stay the mapping's until all
  of it is gone, and only a map at the exact address replaces a
  reservation (step 10's open point). With the addresses used up to the
  start stack, a change over the range that fits is completed in place.
- A process with one thread runs one branch more in a placement and in
  an unmap and gets the addresses it got before. The mark goes with the
  program (process_replace, execve); the child of a branch starts
  without it and with none of its parent's ranges.
- system_info's 29th counter (word 301: native/system.mlx,
  std/bootstrap/os/brix.mlx `KernelCounters.placedAgain`, the spec's
  call 52 and a rule on placement in its `<Threads>`): the mappings
  placed at an address given back. `sysinfo` says "mappings placed at
  addresses given back: N".
- Tests: projects/brix/tools/placetest with tools/check_brix_places.sh
  (listed in tools/brix_checks.expected);
  tests/threads/libc_guard_reuse_brixos.c in tools/check_brix_libc.sh;
  a line of tools/check_brix_smp.sh. threadtest's `unmap` case of step
  7 keeps its reader's page a hole (the change step 11's branch made
  too, word for word).

Runs (2026-12-15, on cbdabcc2f with step 11 merged, QEMU 8.2.2 with
TCG on four host processors; all exit 0): `./mlx build brix`, `./mlx
build kepler`; tools/check_brix_places.sh at -smp 1, 4, 16 and 64
(`placetest single`: 300 mappings each a page above the one before,
111 TiB until no_memory, the count 0; `placetest`'s 27 lines: 200 TiB
mapped and unmapped by threads in 2.5 to 4 TiB of addresses, 13,776 to
15,184 mappings placed at an address given back, a page unmapped and a
memory object placed after it 1,500 times with 1,072 to 1,410 of the
rounds passing the page's addresses by first and no frame lost, 400
stacks, 33 children with a thread each whose memory comes back, the
addresses used up and one range given back and taken 300 times; "0
waiting" at each, 0 flush interrupts at one processor);
tools/check_brix_libc.sh at 1, 4 and 8 processors (after 4,500
mappings and 200 pthreads, 3,676 and 199 of them where one had been at
one processor, 1,705 and 37 at four, 1,760 and 26 at eight, a stack
overflow faults in its guard, the byte below it and the stack of the
thread beside it are what they were, `MAP_FIXED_NOREPLACE` at a guard
answers `EEXIST` and `MAP_FIXED` replaces it);
tools/check_brix_threads.sh at -smp 1, 4, 16 and 64;
tools/check_brix_costs.sh (a map 2,403 guest instructions, 4 more than
on ecbcc770a before the step, an unmap 3,310, 6 more, a branch 57 more
of 333,754, a spawn 71 more of 104,988: within the recorded bounds,
nothing recorded again); (P), tools/check_brix_passes.sh, within
tools/brix_passes.expected: a system call holds the kernel 4,010
cycles at -smp 1 and 12,148 at -smp 4, as before the step;
tools/check_brix_smp.sh, tools/check_brix.sh,
tools/check_brix_regions.sh, tools/check_brix_fetch.sh. mlx-codemap:
layers 0 against the rules, no import added, unresolved in the touched
files only the atomics' words. Five copies of the kernel with one rule
taken out each fail tools/check_brix_places.sh: an extent given back
with a region left in it (the hole and the reservation cases), a range
handed out under a change (4,227 frames lost at -smp 4), every process
marked (`placetest single`), no completing in place (the last case), a
process's tables kept at its end (347 frames after the children).

Remains: a range is handed out lowest first, with no regard for the
processor its threads run on (step 31 may want that). What a process
placed before its first thread_create is never handed out again. A
process's tables hold 32,768 ranges each; one that is full, or has no
frame for a leaf, forgets a range, whose addresses are then used once.
The reading thread of placetest's stale case never saw an old byte in
QEMU even with the rule taken out (its processor answers the flush
first), so that rule is held by the count of frames; free memory is
compared with 64 frames to spare for the test program's own stack and
arena. A program of the Linux view has one thread until step 34 and
gets every address once. (I) and (S) and tools/check_brix_all.sh as a
whole were not run.

## Smart Threads, phase A: step 11, K4a (thread control and the thread list)

docs/internals/threads/SMART-THREADS.md 4.2, step 11 (its "As built"
says the calls as they are; where it and the designs differ, it wins).

- The calls are 96 `thread_set`, 97 `thread_get` and 99 `thread_list`
  (98, `system_topology`, answers `unsupported` until step 31):
  native/threads.mlx, native/calls.mlx, spec/04-stdlib/os/brix.xml,
  std/bootstrap/os/brix.mlx (`ThreadControl`, `ProcessorSet`,
  `ThreadName`, `ThreadTimes`, `ThreadRecord` and the functions). A
  thread is named by a handle, by its id with `what | 0x100` (a thread
  of the caller's own process; std's and mlxlibc's threads have no
  handle), or by 0 for the caller. thread_set: the set of processors
  (32 bytes; `invalid` when none of them runs), the name (15 bytes of
  printable ASCII), the thread the process's events go to, suspend
  (synchronous: the thread is on no processor when the call returns)
  and resume; thread_create's flag 2 makes a thread suspended; a kill
  resumes the thread that takes a process's events. thread_get: the
  same read, the 128-byte record, and the times as one 32-byte record
  (processor time, cycles in user mode, when it was made, the processor
  it is on and the last one). thread_list: a record a thread of one
  process, or of every process the caller may see. Priority, energy,
  domain, counted and why answer `unsupported`.
- The scheduler (scheduler.mlx, thread.mlx, smp.mlx, processors.mlx):
  `Brief.PINNED` for a thread whose set leaves out a running processor
  and the table's count of them (no pass reads a set while it is 0),
  `Brief.SUSPENDED`, `Notice.AWAY` for a thread that must leave its
  processor from another one; scan takes a held thread only on a
  processor of its set, an idle processor of the set is woken for it,
  and a time slice's end on one of the set takes it where none idles.
- `sysinfo threads [PID]` (projects/brix/tools/sysinfo): a line a
  thread with its name, state, what it waits for, processor, times,
  the set it is held to, and whether it is suspended, the first thread
  or the one that takes the events.
- std.thread (`std/src/thread.mlx`, `thread_os.mlx`,
  `thread_os.brixos.mlx`): `CpuSet`, `setAffinity`, `affinity`,
  `setName`, `name`, `times` (one `Times`: run time, user cycles, the
  processor); on Linux through sched_setaffinity, prctl and the
  thread's clock. A thread started with `Options.name` has the name in
  the system's list.
- mlxlibc on brixOS (`compiler/libc/sys_calls.brixos.mlx`,
  `pthread.mlx`): sched_setaffinity, sched_getaffinity,
  pthread_setaffinity_np, pthread_getaffinity_np, sched_getcpu,
  pthread_setname_np, pthread_getname_np, prctl's PR_SET_NAME and
  PR_GET_NAME and CLOCK_THREAD_CPUTIME_ID ask the kernel, where step 10
  answered from the TCB and the process. `pthread_getcpuclockid` is new
  on both systems. `sched.h` and `pthread.h` declare `cpu_set_t`, the
  CPU_ macros and the functions through mlx-cheaders
  (`compiler/libc/api/sched.mlx`, `pthread.mlx`); mlx-cc's `sched.h` is
  `sched-base.h` under a wrapper.

Runs (2026-12-15, all exit 0): `./mlx build brix`, `./mlx build
kepler`; tools/check_brix_threads.sh at -smp 1, 4, 16 and 64
(threadtest's 19 new lines of pin, name, suspend, events and times;
`threadtest shown` with `sysinfo threads PID` and `sysinfo threads`
saying the three named threads, one held to the last processor and
suspended; tests/threads/thread_control.mlx; "0 waiting" at each, 0
flush interrupts at one processor); tools/check_brix_libc.sh at 1, 4
and 8 processors (tests/threads/libc_thread_control_brixos.c prints
sets, threads, names, clocks; `threadtest clist` lists a C program's
"c-main", "c-worker-0" and "c-worker-1"; no call of the Linux layer);
tools/check_std_threads.sh (5 runs); tools/check_mlxlibc.sh (15,826
ctypes comparisons, the thread clock's number and the set against
glibc's); tools/check_cc.sh; tools/check_brix.sh,
tools/check_brix_smp.sh, tools/check_brix_costs.sh;
tools/check_brix_fetch.sh (the three calls' reads listed, and
memory_requeue's two, which step 10 had left out);
tests/threads/thread_table.mlx (13). (P), tools/check_brix_passes.sh,
within tools/brix_passes.expected, not recorded again: a system call
holds the kernel 4,010 cycles at -smp 1 with the step and without it
(measured on a98d5cce4 the same day; the recorded 3,975 is older than
step 10), 12,153 against 12,115 at -smp 4 (bound 12,176); the code
graph's audit holds with goesOn and goesNoted among what the passes
reach.

Remains: priority, energy, domain, counted, why, `system_topology`
and the record's accounting beyond the times (step 31); the times a
processor (one sum a thread until then); a name is ASCII only;
mlxlibc names or holds another thread only when it started it or it is
the first thread. (projects/brix/tools/gpucalls probed call 95 as "the
number after the last" when this was written; since 5e6157d72 it
probes a number far past the table, 1000.)

## Smart Threads, phase A: step 12, K2c (the ready queue, the waits' lines, the deadline heap)

docs/internals/threads/SMART-THREADS.md 4.2, steps 12 and 13 (its "K2c
as built" says the queue as it is; where it and the plan differ, it
wins).

- The thread table (projects/brix/kernel/thread.mlx) keeps a ready
  queue (one FIFO through the thread records), a line of the polled
  waits and one of the restless waits, a heap of the deadlines, and the
  counts the passes answer from; its writers are the only code that
  links a thread, under the kernel's lock. The rules are the comment at
  the head of the file and `Threads.check`, one function that holds
  them against the whole table (tests/threads/thread_table.mlx calls it
  after every step of a model's random runs; `system_info` gives its
  answer for a running kernel). A thread whose processors change while
  it is queued keeps its place; a suspend takes it off, a resume puts
  it at the tail (step 11's rules, unchanged).
- The scheduler (scheduler.mlx, wait.mlx, trap.mlx, display.mlx,
  native/calls.mlx, native/objects.mlx): `scan` takes the queue's
  head; the deadline pass reads the heap's top; the polled waits are
  asked only when a count of what could have changed them moved, and
  only by a look that has no other thread at hand, or two ticks after
  the last whole walk; the thread that gave way goes behind the
  threads the same look roused.
- `system_info` (native/system.mlx, std/bootstrap/os/brix.mlx,
  spec/04-stdlib/os/brix.xml, projects/brix/tools/sysinfo): 37
  counters, 310 words; the eight new ones are the table's slots and
  threads, the lines' and the heap's counts, the threads waiting on
  words and the audit's answer. `sysinfo` prints them as "thread
  table: ...".
- The plan's test is threadtest's `parked` case
  (projects/brix/tools/threadtest, tools/check_brix_threads.sh): every
  free thread slot parked on a word, by the program and up to 12
  branched processes; the passes' entries a kernel entry are held to
  twice those with none parked and one entry, and the audit to 0.
- Found by the step: the file tree's path walk called itself for each
  link and ran off the kernel's stack; it follows links in a loop
  (projects/brix/kernel/vfs.mlx, a commit of its own).

Runs (2026-12-16, all exit 0): `./mlx build brix`, `./mlx build
kepler`; tests/threads/thread_table.mlx (exit 13);
tools/check_brix_threads.sh at -smp 1, 4, 16 and 64 (62 lines each, "0
waiting"); tools/check_brix.sh ("system info words, with the counters
310"); tools/check_brix_passes.sh --record on 981c8156a, then the check
against the file. (P), recorded again: at -smp 1 `scan` visits 7.58
entries a pass (9.68), the deadline pass 0.13 (4.56), the to-tell pass
0.00 (3.79), a fault holds the kernel 9,031 cycles (9,191), a system
call 4,009 (bound 4,015); at -smp 4 a system call 8,416 (12,055), a
fault 9,716 (14,456), the quiet tick's pass 0.04 entries (20.66).

Remains: at -smp 1 an interrupt holds the kernel 11,287 cycles where
10,417 were recorded, and its bound in tools/brix_passes.expected was
raised by hand from 10,522 to 11,400 (a tick's switch keeps the queue
and asks about half a polled wait more than the round did; the plan's
"(P) with K2c" has the measurement): the one figure that went up, and
the owner's to accept or to send back. The figures `parked` prints
(entries a kernel entry with none and with every slot parked) are in
no kept log: the check deletes its serial log, and only its verdict
at the four processor counts is known. One queue under the kernel's
lock until steps 27 and 31; a polled wait is still asked at a look,
not told.

## Smart Threads: phase A closed

docs/internals/threads/SMART-THREADS.md 4.1 and 4.2: steps 1 to 13 are
built and on one branch, and steps 11, 12 and 13, built in one night by
several hands, were read and run once together on 441e7bc21
(2026-12-16). No fault was found and no code was changed for the
closing. Where the plan's text and the code as built disagree, the code
and the steps' "As built" paragraphs win: the calls are 96, 97 and 99
where step 11's "Delivers" writes 94, 95 and 97; K2c's test holds the
passes' entries with every slot parked to twice those with none and one
entry, not to the same number, and one bound of (P) went up where the
plan says "fewer"; K2d notes a range at the unmap and passes it by
while a change lies over it, where the designs list it "with its item
complete".

What the system has, in the words of the plan's table "What exists
after which step" (its rows for this phase ended at 11; the row for 13
is new there):

- after 2: the numbers of HEAD and the three checks;
- after 8 (with 3 to 7): native kernel threads, raw threads, an arena
  per thread, real locks in std; crash reports name the thread, the
  profiler samples every thread;
- after 11: thread-local variables; C and C++ threads (WebKit's);
  affinity, names, times and a list of any process's threads;
- after 13: a ready queue and counts, so that no pass visits every
  thread and none visits a thread parked on a word; placed addresses
  handed out again in a process that has had a second thread.

Promised to safe code: nothing yet; raw threads are `unsafe` territory.
There are no priority classes, no placement by topology, no hand-over
and no lock but the kernel's one: phases B to D.

What was read (the kernel's thread.mlx, scheduler.mlx, wait.mlx,
process.mlx, processors.mlx, smp.mlx, trap.mlx and native/threads.mlx,
calls.mlx, objects.mlx and system.mlx as a98d5cce4..441e7bc21 changed
them), hazard by hazard, and what holds each:

- A thread made ready twice or lost from the ready queue. A brief's
  state, deadline and its marks HELD, PAUSED, PINNED and SUSPENDED are
  written by `Threads`' own functions alone (the scheduler writes only
  FIRST, GONE and REMOTE), every one under the kernel's lock. A wake
  and a timeout: whoever is first writes the outcome and takes the
  thread out of its bucket and the heap in one hold, and the other
  finds no bucket (`decide`) or no place in the heap (`expire`). A
  suspend and a wake: a wait that ends on a suspended thread leaves it
  ready and off the queue, and the resume queues it once. An end while
  queued: `become` ended and `release` unlink before the state changes.
  A change of processors while queued keeps the place and moves only
  `marked`; one made to a thread that runs elsewhere reaches it at its
  next entry from user mode (`Notice.AWAY`, set under the lock and
  read once the entry has the lock: a processor that waited for the
  lock meanwhile reads it in that same entry, and any other is brought
  in by the interrupt sent to it).
- A set of processors that leaves a thread nowhere to run: thread_set
  answers `invalid` unless the set has a processor that runs the
  kernel, and a thread held to busy processors is found by a time
  slice's end on one of them (`pinnedWaits`, and `noteQuiet` and the
  idle loop keep the ticks taken in full while such a thread waits).
- Suspend of oneself, or of a thread inside the kernel: the caller
  marks itself and yields, off the queue until the resume; no other
  thread is inside the kernel while the caller holds its lock, and one
  that waits for the lock or for a change of its space gives way at
  that entry or its next one.
- thread_get and thread_list against a record being freed, or another
  identity's threads: both run under the lock; a process's slot is
  never another's while a thread slot names it (`dropThreads` frees
  the ended threads kept for handles too), so the user a listed
  thread is shown by is its own process's; an id names only the
  caller's process, a handle any thread it was given for.
- The deadline heap after a deadline moved or a thread died: a
  deadline is set by `block` alone, on the thread its processor
  leaves, and cleared by `become`; every way out of the blocked state
  (`become`, `block`, `release`) goes through `takeOut`, which takes
  the thread out of the heap first.
- The polled waits not walked when they must be: every entry that can
  change what one waits for moves the count (a system call that is not
  calm, a device's interrupt, the first processor's tick, which is
  never a quiet one, the scheduler's own changes), a walk cut short is
  made again, and two ticks after the last whole walk every wait is
  asked whatever the look needs. With every processor busy a wait that
  is over is found up to two ticks late: the step's own decision,
  listed below.
- An address handed out again before every processor dropped it, or
  over a reserved guard: `fromFreed` passes by a range a change lies
  over and any region in it, and an extent is given back only when no
  region is left in it, a reservation among them.
- Steps 11 and 13 with the queue: a thread held for a change of its
  space, held to a set or suspended is on or off the queue by the same
  functions as every other, and `Threads.check` counts them.

What was run (2026-12-16, on 441e7bc21; QEMU 8.2.2, TCG, four host
processors; each once, all exit 0):

- `./mlx build brix`, `./mlx build kepler`.
- tools/check_brix.sh: PASS, its 35 lines, system_info's 310 words
  among them.
- tools/check_brix_smp.sh (-smp 4): PASS; no flush asked for and no
  mapping placed at an address given back where every program has one
  thread.
- tools/check_brix_threads.sh at -smp 1, 4, 16 and 64: threadtest at
  100% at each (62 lines, `parked`'s five and step 11's 19 among
  them), `sysinfo threads`, std.thread and std.sync; 0 flush
  interrupts at one processor, 100,672, 100,705 and 101,095 at 4, 16
  and 64; "0 waiting" at each.
- tools/check_brix_libc.sh at one processor, the script's own count
  (3,140 of 4,500 mappings and 199 of 200 stacks where one had been),
  and once at four (`BRIX_LIBC_SMP=4`: 1,735 and 29): the C library's
  thread control, the list with a C program's threads, the guards
  after heavy reuse of addresses, no call of the Linux layer.
- tools/check_brix_places.sh at -smp 1, 4, 16 and 64: `placetest
  single` and `placetest` at 100% at each; 13,776, 14,709, 15,131 and
  15,133 mappings placed at addresses given back; 0 frames fewer free
  after the 33 children; "0 waiting" at each.
- (P), tools/check_brix_passes.sh: every bounded figure at the value
  step 12 recorded. -smp 1: a system call holds the kernel 4,009
  cycles (bound 4,015), a fault 9,031 (9,122), an interrupt 11,287
  (11,400, the bound step 12 raised by hand), an idle take 5,181;
  `scan` visits 7.58 entries a pass (7.66), the deadline pass 0.13.
  -smp 4: a system call 8,416 (8,501), a fault 9,716 (9,814), the pass
  for an idle processor 18.84 entries (19.03), the quiet tick's 0.04
  (0.05). Its audit on the code graph and
  tests/threads/thread_table.mlx are part of it.
- tools/check_brix_costs.sh: a map 2,403 guest instructions, an unmap
  3,310, a branch 333,956, a spawn 105,204, each at or below its bound.
- The host tests the three steps added or changed:
  tests/threads/thread_table.mlx (exit 13) and
  tests/threads/thread_control.mlx built for the host (exit 13); the
  two C fixtures run in tools/check_brix_libc.sh above.
- `mlx-codemap layers`: 0 imports against the rules.

What the three steps still leave (their "Remains" and "Remaining"
paragraphs, as they stand after the closing):

- Step 11. Priority, energy, domain, counted, why, `system_topology`
  and the record's accounting beyond the times answer `unsupported` or
  0 until step 31.
- Step 11. A thread's times are one sum, not a pair a processor.
- Step 11. A name is ASCII: any other byte reads back "?".
- Step 11. mlxlibc names or holds another thread only when it started
  it, or it is the first thread.
- Step 12. At -smp 1 an interrupt holds the kernel 11,287 cycles where
  10,417 were recorded before the step; the bound in
  tools/brix_passes.expected was raised by hand from 10,522 to 11,400.
  The owner has neither accepted it nor sent it back.
- Step 12. "A switch O(1)" holds in the entries visited, not in a
  shorter switch: a tick's switch at one processor is about 1,000 to
  1,200 instructions longer than with the round over the table. The
  kernels with counters built in that gave those figures were never
  committed.
- Step 12. With every processor busy, a polled wait that is over (a
  pipe, a channel, a socket, the keyboard, a timer's handle) is found
  up to two ticks and the queue's turns later than before the step.
  Measured since 2026-12-17 by threadtest's `latency` case, whose
  figures tools/check_brix_threads.sh prints at 1 and 4 processors:
  from a write to a channel, and to a pipe, until the thread waiting
  on it runs, the median and the worst of 300 rounds each, the writer
  and every other thread busy in user mode with no call of their own
  (QEMU on TCG, four host processors with other work on them; a tick
  is 10 ms; the check's run on a31714f23, and after "before" the worst
  of the run before it where that was more):
  - a busy thread a processor and none queued, where the write's own
    entry finds the wait over and the thread runs when a slice ends:
    -smp 1 a channel 9.8 ms and 11.4 ms (before 13.8), a pipe 9.8 ms
    and 11.7 ms (before 49.7: one late round, the host's); -smp 4 a
    channel 2.3 ms and 9.8 ms, a pipe 2.0 ms and 9.6 ms;
  - two busy threads a processor, one queued for each, which is the
    case of the two ticks: -smp 1 a channel 19.7 ms and 22.1 ms (before
    27.6), a pipe 29.8 ms and 32.9 ms; -smp 4 a channel 19.8 ms and
    38.8 ms (before 49.2), a pipe 19.9 ms and 38.5 ms (before 43.2).
    The medians are two ticks, or three where the one queued thread
    has its turn first. The worst at -smp 4 is about four ticks: two
    until a processor with a thread at hand asks the polled waits,
    then the queue's turns (four threads are queued) and what is left
    of a slice. How much of the 49.2 ms of the run before is the
    kernel's and how much the host's was not taken apart: the case
    says a median and a worst, no more. No fault was found and the
    scheduler is as it was.
  Not measured: a socket, the keyboard and a timer's handle; more than
  two busy threads a processor; 16 and 64 processors (the case runs by
  itself at up to 8, and anywhere as `threadtest 100 latency`); any of
  it on a machine.
- Step 12. The `parked` test holds the passes' entries with every slot
  parked to twice those with none and one entry, not to the same
  number. Its two figures are in tools/check_brix_threads.sh's output
  since 2026-12-17, a line a count beside sysinfo's line of the thread
  table, and the check keeps each count's serial log where
  `BRIX_THREADS_LOG` names a directory (entries a kernel entry with
  no thread parked and with every slot parked, on a31714f23: 2.001 and
  2.000 at -smp 1, 2.006 and 2.004 at 4, 2.016 and 2.017 at 16, 2.080
  and 2.129 at 64).
- Step 12. One queue and one heap under the kernel's one lock (steps
  27 and 31); a polled wait is asked at a look, not told by its object
  (step 27).
- Step 13. A range is handed out lowest first, with no regard for the
  processor its threads run on (step 31).
- Step 13. What a process placed before its first thread_create is
  never handed out again.
- Step 13. A process's two tables hold 32,768 ranges each; one that is
  full, or has no frame for a leaf, forgets a range, whose addresses
  are then used once. How many ranges a process holds is not said,
  only the system's count of placements.
- Step 13. The rule against a range handed out under a change is held
  by a count of frames: the reading thread never saw an old byte in
  QEMU even with the rule taken out.
- Step 13. A program of the Linux view has one thread until step 34
  and gets every address once.
- Seen at the closing, in none of the three paragraphs: a thread handle
  another process holds names nothing once the thread's process is
  let go, and after 262,144 starts in that slot it would name the
  thread that has the id then (3.6 #14, step 7's).
- system_info's audit of the thread table (word 309). Seen at the
  closing: every call that asked for the counters ran `Threads.check`
  over every slot under the kernel's lock. Since 2026-12-17 the walk
  is made at most once a second and a call within a second of the last
  one is given what that one found (the scheduler's `tableWords`; the
  spec's call 52 says so). The record is 310 words as before, a caller
  of 273 words or fewer is answered as before, and `sysinfo` and
  `parked` show the audit's answer. What is left: that answer may be a
  second old, and a test that must have the table as it is now waits a
  second first (`parked` waits 1.1 s before it asks).
- Run on 2026-12-17 for the three changes dated so above (the audit
  once a second, the check's figures and log, `latency`), on
  a31714f23, QEMU on TCG, each once, all exit 0: `./mlx build brix`;
  tests/threads/thread_table.mlx (exit 13);
  tools/check_brix_threads.sh at -smp 1, 4, 16 and 64 (threadtest's 66
  lines at 1 and 4, 62 at 16 and 64; "its rules hold" at each);
  tools/check_brix.sh (its 35 lines); tools/check_brix_passes.sh, no
  bound changed: -smp 1 a system call holds the kernel 4,009 cycles
  (bound 4,015), a fault 9,031 (9,122), an interrupt 11,287 (11,400, the bound raised
  by hand, as it was); -smp 4 a system call 8,415 (8,501), a fault 9,719 (9,814).
  Not run for them: the closing's other checks (smp, libc, places,
  costs) and `./mlx build kepler`.
- Not run for the closing: (I) and (S), tools/check_bootstrap.sh,
  `./mlx build android`, tools/check_std_threads.sh,
  tools/check_mlxlibc.sh, tools/check_cc.sh, tools/check_brix_fetch.sh,
  tools/check_brix_regions.sh and tools/check_brix_all.sh as a whole
  (4.0's base set beyond the seven checks above).

**None of steps 11 to 13 has run on real hardware.** Every figure
above is QEMU's, on TCG; the machine's last boot whose logs are at hand
(2026-12-14) is older than the three steps. On the
machine: `sysinfo` prints "thread table: N threads in M slots; ...
its rules hold" (where it says "its rules are broken" instead, what
follows is `Threads.check`'s answer, system_info's word 309, at most a
second old) and
"mappings placed at addresses given back: N"; `sysinfo threads` lists
every thread the caller may see, a line a thread; `threadtest` and
`placetest` are the checks' programs.

## Smart Threads, phase B: step 14, L0, parts 1 to 3 (branch wt-threads-lang)

The warning channel and the ownership rules as warnings
(docs/internals/threads/SMART-THREADS.md 4.3, step 14, "As built";
spec/00-language/ownership.xml: the copy rule, the drop rule, a move
state per path; spec/02-compiler/diagnostics.xml's <WarningChannel>).
Part 3, the migration of the sources, is done after the owner's go at
gate G1 (below).

- A warning does not refuse a program: it is rendered as an error is
  (`--quiet`: its first line), counted in one line after the last
  (`warnings: N (W6002: n)`), and the exit status stays. Every warning
  is recorded with its rule and the function it lies in;
  `mlx4 --report=ownership FILE` prints them.
- `mlx build` shows an Mlx step's warnings when its job ends, keeps
  them in the step's entry of the result cache and shows the same lines
  again when the step comes from the cache; `--verbose` shows a current
  step's. A dry run with `--verbose` prints each Mlx step's compiler
  line (docs/reference/build-system.md).
- MLX-W6002 is what the rules newly refuse for the types that exist:
  a non-copyable place passed, assigned, put into a literal, read
  through `p.*`, `a[i]` or `o.?`, a by-value receiver, `for o in`; a
  fresh value with a `deinit` that is not bound; an explicit `deinit`
  that is no move of a whole local; an assignment over a binding that
  still holds a value; a `try` after a moved argument; a move a `defer`
  forbids; a move in a loop; a use of what one path moved; `@bitCast`
  of a non-copyable type outside `unsafe`. What was refused before is
  an error as before (MLX-E6001, MLX-E6002).
- **One change of what programs do**: an explicit `x.deinit()` on a
  whole local is a move of `x`: the automatic drop no longer follows it
  (it ran `deinit` a second time). 8 places: settings/colours.mlx:247,
  nebula/actions/file.mlx:452, nebula/io/formats.mlx:580,
  std/src/git.mlx:1175 and 1178, tests/387, 388 and 389. The programs:
  nebula and control (host and brixOS), mlx-build-number, tests 387,
  388, 389, 413. Every other program of the identity list is byte for
  byte what the base compiler builds ((Ic): 736 of 744 the same, the 8
  excepted), and so are the 168 other Mlx steps of build.mlx.
- The counts for G1 (`tools/check_copies.sh`, every Mlx step of
  build.mlx, 351 programs): 110 places in 30 files, all explicit
  `deinit` calls (64 in a `defer`, 43 on a field outside its owner's
  `deinit`, 2 through a pointer, 1 on no local binding): nebula 63,
  libvoyager.so 39, comet 18, control 17, libmlxwebport.so 7,
  nebula-icon 6; projects/nebula 63, std/src 29 (ui/chooser.mlx 17,
  xdg/open.mlx 12), projects/voyager 10, the WebKit port 7, comet 1.
  With the numbered tests 132 places, one a copy (tests/387).
- tests/run_ownership.sh (39 checks), 19 fixtures in tests/threads,
  tools/ensure_compiler.sh's probe `warns_of_ownership`,
  tools/check_build.sh's dry-run lines.
- Reviewed independently (step 14's "Review"): a `@move` of a binding
  first met in a loop read twice was refused (MLX-E6001) although the
  base compiler accepts it; a use after a loop, and after a `defer`,
  that moved the binding was only warned of (MLX-E6001 before, and
  again now); a function merely named `deinit` passed for a type's own;
  a field dropped in each arm of a `deinit` was warned of; an explicit
  `deinit` at two places of a loop changed the program; the walk's
  limit was silent. Each is corrected with a fixture
  (tests/run_ownership.sh: 49 checks, 26 fixtures); the counts for G1
  are unchanged.
- **Part 3, the migration** (decision 5.9 as recommended: std first,
  then program by program; a commit a part of the tree):
  `tools/check_copies.sh` 110 places before, **0 after** (351
  programs); with the numbered tests 132 before, 1 after (tests/387's
  `var clone = cloned.?`: no form takes an optional's payload by move
  yet; left for the owner). The 85 `defer x.deinit()` (64 in programs,
  21 in tests 411, 412, 525) went: the binding's own drop runs there,
  once. The 46 `deinit` calls on a field of a struct in heap memory, on
  a value behind a pointer or on a module's variable became
  `clearAndFree()` (the port's Saved and Parts got one of their own,
  which their `deinit` calls). Nothing a program does changed but the
  second, empty `clearAndFree`. Built: nebula, nebula-icon, control,
  comet, libvoyager.so, libmlxwebport.so (host and brixOS; the WebKit
  link not run); nebula's 63 tests; tests 411, 412, 525, 546.
  Its review (SMART-THREADS.md, "Review of part 3") found each place
  dropped once on every exit and nothing silenced, and 107 more places
  the counts did not see: projects/nebula/test.sh's programs are in
  neither of check_copies.sh's lists. They went the same way; the
  report on every module of std, projects and tools now names none.

Open: the body of a generic function is not read; arrays, optionals
and error unions of non-copyable types are copyable to the type store
(a whole value of one passed twice is not spoken of) and are not
dropped automatically; a function's walk tracks 96 bindings (and says
so beyond them, MLX-W6002 `limit`); a
module's variable keeps the order of the text; (S), (P) and
tools/check_brix_all.sh as a whole were not run (of the brixOS checks:
check_brix.sh, check_brix_selfhost.sh and check_brix_nebula.sh).

## Smart Threads, phase B: step 18, K3 (a word's holder, the hand-over, alerts)

docs/internals/threads/SMART-THREADS.md 4.3, step 18 (its "As built"
says the calls as they are; where it and the designs differ, it wins).
Built on 988ffb08b, merged with steps 14 to 17, K6 and the audited
kernel files and checked there; branch wt-threads-kernel, 2026-12-22.
QEMU only.

- The calls: `memory_wait` (90) has the flags owner 2, wide 4 and
  alertable 16; `memory_wake` (91) wakes by priority and has the flag
  hand over 2; `memory_requeue` (95; the plan's `memory_move`, the name
  and the result as step 10 built them) wakes in the same order;
  `thread_alert` is call 101; status 28 is `owner_gone`. Files:
  projects/brix/kernel/thread.mlx (the order in a bucket, what is
  lent, the audit), scheduler.mlx (`wordWait`, `wordWake`, `wordHand`,
  `wordRequeue`, `alert`, `disown`), native/threads.mlx and
  native/calls.mlx, status.mlx; spec/04-stdlib/os/brix.xml;
  std/bootstrap/os/brix.mlx and host.brixos.mlx.
- Owner: the word's low 30 bits name the thread that holds what the
  word guards, bit 31 says that threads wait, bit 30 is the program's.
  A waiter lends the holder what it is served by, along a chain of
  holders 8 threads on at most. `invalid` for no id or the caller's
  own, `not_found` for another process's thread, `owner_gone` when the
  thread ended, at once or at its end for every thread that lends to
  it. A thread that is lent to has flag 16 in its record (`sysinfo
  threads`: "threads wait for a word it holds").
- Hand over: the word gets the first woken thread's id (with bit 31
  while others wait) before any of them runs, and 0 with no waiter;
  the woken thread's wait answers 0 whatever comes after; the others
  that wait with owner lend to the new holder.
- `thread_alert(id, word*, ticket)`: nothing when the word holds
  another value than the ticket; else it ends a `memory_wait` with the
  flag alertable and the waits of the native `wait`, `read` and
  `write` as `interrupted`, or is kept for the thread (one a thread)
  and compared again where it next begins such a wait. No upcall runs.
- mlxlibc on brixOS: a `PTHREAD_PRIO_INHERIT` mutex is on these calls
  (compiler/libc/pthread.mlx); `PTHREAD_PRIO_PROTECT` is `ENOTSUP`.
- What is lent is found in one look: a holder's lenders are in the
  order of their ranks. The host test holds the lending against a model
  of the ranks alone (60,000 steps, most of its waits lend).
- Found by the step's review: a holder more than 8 threads down a row
  of lenders kept a rank with the last of its lenders gone, for good
  (thread.mlx, `unlend`; no program could meet it while every rank is
  8). Fixed, with rows of up to 15 lenders and a random run with rings
  in the host test (`rows`, `ringRun`), which fails without the fix.
- tools/check_brix_waits.sh (new, the step's review; no QEMU): the
  kernel's own scheduler, call layer and event delivery on the host
  with 1 to 8 processors, their entries in random orders and in chosen
  ones (tests/threads/kernel_waits.mlx, tools/brix_host_kernel.py). It
  found, and holds fixed: a hand-over that a wait of an upcall was given
  when the event came as the thread stood before its SYSCALL, or after a
  stop (trap.mlx, thread.mlx `stopCall`); an alert lost when a handler
  made the `memory_wait` it had ended again (scheduler.mlx, `alert`);
  and, older than the step, a kill lost behind a queued stop, in a full
  event queue, or with the thread that ended before it took it
  (events.mlx `add`, scheduler.mlx `setEventThread`). By reading:
  mlxlibc's timed lock of an inheriting mutex overflowed for a deadline
  beyond the clock's end (pthread.mlx `deadlineIn`; its case in
  libc_pthreads_brixos.c is compiled, not run). None of the brixOS
  checks in QEMU ran with these fixes.
- `read` and `write` of a stream take the position `STREAM_NOW` (all
  ones less one): `would_block` where they would wait. mlxlibc's
  non-blocking reads and writes are that one call: asked in two, a
  write of up to 4,096 bytes into a pipe with less room waited for ever
  on the merged tree (tools/check_brix_libc.sh's non-blocking case).
- Checks run on the merged tree: tests/threads/thread_table.mlx (exit
  13), `tools/check_brix_threads.sh 1 2 4` (85 lines a count, part 2's
  19 among them; the qemu64 run), tools/check_brix_libc.sh at one
  processor, tools/check_brix.sh (37 lines), tools/check_brix_costs.sh,
  tools/check_brix_fetch.sh, tools/check_bootstrap.sh and `./mlx build
  bootstrap` pass. 14 mutants of the host test and 16 of the kernel on
  part 2 are all found. The owner then ended the QEMU runs: nothing else
  ran on this tree (not 16 and 64 processors, not the other checks of
  tools/check_brix_all.sh), and nothing of it ran on a real machine.

**What is not there, and what the owner has to see.**

- **`BRIX_LIBC_SMP=4 tools/check_brix_libc.sh` fails**: the pthread test
  does not end in the check's 30 seconds. On this step's tree before the
  merge it was slow: traced on a loaded host, five of six runs were seen
  to end (the sixth ran when the machine was stopped), the part that is
  this step's was through in all six, and the four workers, whose 800
  `madvise` calls wait for every processor, had taken 8 to 17 s of
  processor time each. The failing run on the merged tree was not traced
  before the QEMU runs ended: that it is the same there is likely, not
  shown.
- **No thread has a priority before step 31** (every rank is 8): on
  brixOS a wake's order is the waits' order as before, and what is
  lent changes nothing a program can time. The order by rank and the
  lending are proven on the host only (thread_table.mlx sets ranks).
- **`tools/check_brix_passes.sh` fails, and fails without this step, on
  the same five figures**: its record is 80af14b30's, older than the
  kernel's XSAVE state (855b6a0b7), `thread_event` (814a56977), K6's
  handle table and the audit's kernel files. The merged tree without
  this step (ebc6634bf) and with it (a3397ff0b), one compiler, medians
  of five: `-smp 1` a call 4,625 and 4,634 cycles (bound 3,631), a fault
  8,972 and 8,973 (8,811), an interrupt 11,539 and 11,548 (10,277), an
  idle take 4,417 both; `-smp 4` a call 8,058 and 8,066 (7,387), a fault
  9,549 and 9,563 (9,386). tools/brix_checks.expected still says the
  check passes. Nothing was recorded: a record would raise bounds, which
  is the owner's word.
- A mutex that inherits is handed from waiter to waiter, each woken
  for its turn: under contention every lock is a switch. A mutex whose
  holder ended stays held (robust mutexes: step 34). The Linux layer's
  `FUTEX_*_PI` stay `ENOSYS` (step 34).
- A waiter a requeue moves onto a word does not lend to that word's
  holder; a cycle of holders is not looked for (the chain stops at 8).

## Smart Threads, phase B: step 19, S2 (std.sync's typed layer)

docs/internals/threads/SMART-THREADS.md 4.3, step 19 ("Step 19 as
built"); spec/04-stdlib/sync.xml is the text. Branch wt-threads-s2,
2026-12-22, on steps 15 to 18. **Run on the host only**: the check for
brixOS (`tools/check_brix_sync.sh`, eleven fixtures) builds and has never
run, since runs in QEMU were stopped before its turn; the real machine is the
first place the native side (memory_wait's owner and hand over,
memory_requeue, regions over a channel, the main thread's record) runs.
(The kernel's half of the waits runs on the host:
tools/check_brix_waits.sh.)

- `std.sync`: `Mutex(T, level)` with `LEAF`, `Guard`, `TryGuard`,
  `RwLock`, `Condition`, `Latch`, `Event`, `Semaphore`, `Atomic`,
  `AtomicOwner`, `Once`, `Lazy`, `Channel`, `Shared`, `Frozen`,
  `FrozenSlice`, `Region`, `FrozenRegion`, `Ref`; outside the safe API
  `PiMutex`, `PiCondition`, `wait`, `wake` and `move`. The types are
  sealed owners over `@shared` places, the guards `@local`.
- The run-time checks: levels rise, and no wait for another thread
  under a typed lock; each mistake is one crash report and status 1
  (std/src/sync/held.mlx, decision 5.12 (a)).
- A region of memory objects goes to another process
  (`Region.initShared`, `sendTo`, `receiveFrom`): memory objects over a
  native channel, on Linux memfds over a SOCK_SEQPACKET socket.
- std's own globals: 150 variables in 39 files are `@shared(T)`; 47
  functions that call a waiting call of the kernel are
  `blocking(kernel)` (`tools/count_std_sync.py`).
- mlx4: a cast between an address's classes makes no instruction; a
  value made by reading stands for itself; a borrow does not leave the
  scope whose end drops what it was made through (E6007); `@bitCast`
  between bytes in memory and a float, a bool, an enum, an address or an
  optional gives the value (it gave the bytes' address), and is refused
  across sizes (E4001).
- Two races of std found on the way: std.unicode's table of the Han
  characters' places was read before it was filled (wrong collation
  primaries for the threads that came second), std.fontconfig's destroy
  cleared the current configuration with no lock. Eight locks of
  std.unicode wait instead of spinning.
- Reviewed 2026-12-23 (SMART-THREADS.md, "Step 19, review"): two holes of
  safe code closed (a `Ref` that made an address out of a number, a
  channel whose size wrapped), `@bitCast` out of memory put right, a
  broadcast that had no end, a false report past 16 held locks, a loop
  without end over a cycle of PiMutexes on Linux.

**What is not there.** The wrapping of the calls of `unsafe fn`s waits
for gate G1. The two traps' compile-time forms are step 25's, blocks for
`Once` and `Lazy` came with step 20, a wait's place in its scope is step
24's. 25 of std's once flags and caches in 18 files stayed plain here;
step 23 went through them.
`Region.receiveFrom` and `PiMutex` are `unsafe fn`s.

## Smart Threads, phase C: step 27, K5b, part (1) (wake lists on the objects)

docs/internals/threads/SMART-THREADS.md 4.3, step 27 (its "As built,
part (1)" says what differs from the plan). Branch wt-pc-kernel,
2026-12-29. Host only: there was no QEMU, and nothing of it has booted.

- projects/brix/kernel/waiters.mlx (new): the list in an object's record
  and the links of a thread slot. A pipe, a channel's end, a socket, a
  process, a thread, a process's waits for its children, a sound output
  and the boot archive's jobs keep one; a change notes it, and
  `Scheduler.wakeNoted` readies whoever's wait is over before a pass and
  before the kernel is let go. The polled list keeps the terminal, its
  control side, the keyboard, the mouse, `poll` and a `wait` that names a
  node or a group. No call changes; `system_info`'s words of the polled
  and the restless waits count less than before, and its audit has two
  answers more (14: a thread not in the list it should be in, or in one
  it should have left; 15: a wait was over and nobody had said so, which
  the kernel's log says too).
- Fixed with it, and older: a process whose `process_replace` waits for
  its other threads could have its memory freed while another processor
  still ran in it, when an event came first (`Process.checkLoaded`,
  which part (2) took out).
- Tests on the host, the kernel's own modules on a machine of one to eight
  processors (tests/support/kernel_machine.mlx):
  930_kernel_wait_list_cases_runtime.mlx,
  930_kernel_wait_lists_runtime.mlx,
  931_kernel_wait_lists_processors_runtime.mlx. Each statement that notes
  a list, or looks at the noted ones, was taken out in turn (some 60): the
  tests fail for all but 19. For 18 of those the reading says why nothing
  is missed: the object is noted again in the same entry, the noted lists
  are looked at again right after, or nobody can wait for it there any
  more. The last one is in tcp.mlx's `finishedNow`
  (the far end resets a connection, or it times out): the tests' machine
  has no network, so a thread that waits for such a socket is not tested.
- With eight processors in place of four (the constant CPUS changed in a
  copy) the random runs pass too.
- threadtest's case `waits` (19 lines; tools/check_brix_threads.sh asks
  for 104 a count now, 100 above 8 processors) builds and has not run.

**What is not there.**

- **Nothing of it ran on brixOS**: not threadtest's new case, not one of
  the brixOS checks. The first boot is the first run of the trap path's
  two new calls of `wakeNoted` on a processor.
- (P) was not recorded: tools/check_brix_passes.sh's part on the code
  graph passes with the seventh walk, its counts need QEMU.
- The terminal, the keyboard, the mouse and `poll` are asked as before:
  mlxlibc's `poll` and `select`, and a program of ours that waits for a
  terminal and a channel in one `wait`, are still found by a pass.
- What a machine has and the host tests do not: the sound drivers' and
  the network card's interrupts (their functions are called by the test,
  not from an interrupt), a graphics card's fence.

## Smart Threads, phase C: step 27, K5b, part (2) and the idle loop of part (4)

docs/internals/threads/SMART-THREADS.md 4.3, step 27 (its two "As built"
say what differs from the plan). Branch wt-pc-kernel, 2026-12-30. Host
tests only here.

- memory_wait, memory_wake, memory_requeue and thread_yield, and the
  switch to the next thread they make, take the kernel's one lock no
  more (projects/brix/kernel/words.mlx, new): under a lock a bucket of
  words, one of the deadline heap and one of the ready queue
  (kernel/spin.mlx, new; the head of thread.mlx says what each keeps). A
  call goes the old way, under the one lock, when its page is not there or
  may not be written as it is, for the flags `owner` and `alertable`, for
  a word whose bucket has an owner's wait, and when its thread has an
  event to take. No call's meaning changes.
- An idle processor that is woken takes a ready thread, runs it and halts
  again without the one lock (`Scheduler.idles`; kernel/idlers.mlx, new:
  who idles and who is on the way, by single locked instructions).
- A processor joins a process's loaded set before it loads its tables and
  leaves the old one after; an ended process's memory goes when the last
  processor has left its set; a space that its holder changes is barred to
  switches until the lock is let go (`memory.bar`).
- `system_info` has 40 counters (the calls on words that took the lock,
  their cycles, those that did not), sysinfo shows them; its audit of the
  threads also looks at the processor each thread is on (16) and at the
  loaded sets (17), and the kernel's log says once what it found.
- Fixed on the way, in this step's own code: a waiter that was moved to
  another word said for a moment that it waited on none; an event or a
  deadline then readied it and left it linked in the bucket. Only test
  932 found it.
- Fixed as well, and older: a handler of a Linux signal turned a -4 in rax
  into -12 on a thread that waited in no call, and its first sleep was
  over at once when the call it interrupted had run out of time
  (`deliverLinux`).
- The review of both parts (G4-MODELS.md, "The rules in the code": every
  rule of the models with its place in the code, the locks taken together,
  what can come while one is held) found five faults, each fixed with a
  test (934_kernel_*.mlx, four files): a fault of the kernel's own on a
  processor without its lock had no report; what an interrupt in the idle
  halt changed waited when a thread came at the same moment; the deadline
  pass could end a thread's next wait, timed out early; a thread made
  while its process was being stopped ran on; and a process whose stopped
  thread was ended by a process_replace went on twice.
- Tests on the host: 932_kernel_word_calls_runtime.mlx (new: eight host
  threads as processors, the kernel's own code from its trap path on,
  more than a million entries in a minute and a half; which rules it fails without is
  in SMART-THREADS.md), 933_kernel_late_deadline_runtime.mlx (new: a
  deadline left to a sooner one's processor), 930 and 931 on the same
  machine, tests/threads/thread_table.mlx. threadtest's case `words` (12 lines) is
  built and has not run; tools/check_brix_threads.sh asks for 116 lines
  a count now (112 above 8 processors).

**What is not there.**

- What the host tests have not: interrupts anywhere but between two steps
  of a program and in the halt.
- No figure: what the calls cost now, and what (P) says, needs a machine.

## Smart Threads, phase C: step 27, K5b, all parts together (flushes of a range, tags, one interrupt)

docs/internals/threads/SMART-THREADS.md 4.3, step 27 ("As built: (3), and
the one interrupt of (4)" and "As built, the parts together"). Branch
wt-pc-kjoin, 2026-12-30. Run in QEMU with 1, 4 and 16 processors and as
the lean desktop image, the tags off; not yet on a real machine.

- A processor that is asked to forget translations drops the pages of the
  change one by one, up to 32, and everything of the space above that
  (projects/brix/kernel/flushes.mlx, new). More than half of the running
  processors are asked by one interrupt command, idle ones among them:
  they answer and halt again without the kernel's one lock.
- With `/system/settings/translation-tags` a processor with PCID keeps the
  translations of the last six spaces it ran under a tag (memory.mlx,
  `Tags`). Off without the file; README, "Translations kept under tags".
- Loads and leaves of a space happen without the one lock now, beside its
  changes, its end and the giving of its tag. What each of these rests on
  instead is in SMART-THREADS.md; where in the code, in G4-MODELS.md, "The
  rules in the code". A process's memory goes when the last processor has
  left its loaded set, whichever threads it had.
- The audit of the loaded sets judges no processor in the middle of a
  switch (`memory.switchesOf`); before, one that the host had stopped there
  for more than 50 ms was called wrong.
- `system_info` has 45 counters (the tags' four and the interrupts to all
  others at once); sysinfo shows them.
- Tests on the host: 932 has processors that remember translations and
  forget by the kernel's own instructions alone, the last third of its
  rounds with tags; 931's memory threads run with tags too, as many rounds
  without as before (24); 935 (tags) loads and
  leaves without the lock as well, with one step of a processor put into
  every place of another's (243 cases); 936 (ranges, the one interrupt, the
  setting); 934 has a flush's interrupt meet the idle halt. Which rule
  each was seen to fail without is in SMART-THREADS.md, with those that
  932 does not see and which test sees them.

**What is not there.**

- **The tags have not run.** `BRIX_THREADS_TAGS=1` before
  tools/check_brix_threads.sh boots its image with them on. QEMU's
  own processor (TCG, 8.2.2) has no PCID, so that needs KVM
  (`BRIX_THREADS_ACCEL=kvm`) or a machine: the tags stay off until they
  ran on one.
- threadtest has no cases of its own for the flushes and the tags (the
  plan's part 4).
- No figure of what a kept translation or a page's flush saves.

## Smart Threads, phase C: step 20, L5 (blocks; errors in `!T`)

docs/internals/threads/SMART-THREADS.md 4.4, step 20 ("As built");
spec/00-language/blocks.xml is the text, docs/guide/04-functions.md the
introduction. 2026-12-29.

- `@Block(fn(A...) -> R)` is the type of a parameter that takes a block;
  `|x| { ... }`, `{ ... }` and the block after a call are what it is
  given. A block uses its function's locals by reference, lives as long
  as the call (MLX-E4016), gives nothing away that it captured
  (MLX-E6009), and is held to the borrows of the call it stands in
  (MLX-E6008, MLX-E6007). No allocation: two words, and a record in the
  frame.
- A call leaves out a `comptime T: type` its arguments say.
- `return Failure.Broken` in a function typed `!T`, and a `match` on an
  open error union against the members of several sets.
- std: `owned.List.each` and `eachMut`; `Once.call`, `Lazy.get` and
  `Lazy.tryGet` take blocks.
- mlx-codemap, mlx-lsp and the editor's colours read them.
- An `errdefer` in a block or a task's body runs when the body fails, as
  in a function (`tests/run_errdefer.sh`).

## Smart Threads, phase C: step 21, L6a (tasks and scopes)

docs/internals/threads/SMART-THREADS.md, step 21 ("As built");
spec/00-language/threads.xml, "Tasks", and spec/04-stdlib/task.xml are the
text, docs/reference/stdlib.md the introduction. 2026-12-29.

- `std.task`: `scope`, `scopeAll`, `scopeWith`, `spawn`, `Handle`,
  `parallel_for`, `parallel_for_at`, `parallel_try`, `parallel_range`,
  `parallel_reduce`, `parallel_chunks`, `parallel_map`, `checkpoint`,
  cancelling, deadlines, `configure`, `workerIndex`. On x86_64 tasks run
  **at the same time**, on the pool of step 26 (below); on aarch64 one
  after another on the thread that spawns them (`std/src/task/run.mlx`).
- The compiler holds a task's body to a table: what crosses by copy, by
  move, by reference (MLX-E7006, MLX-E6009, MLX-W7001), and what stands
  still while tasks read it (MLX-E6008, MLX-E6007). A `const` view into an
  owner of the parent's (`list.items()`, `box.get()`) crosses as the view:
  many tasks read one `std.owned.List` where it lies. A task's captures and
  a result nobody took are dropped once.
- What a function returns does not lead into its own frame, in any
  program (`return &local`, a slice or a struct that leads there):
  MLX-E6011. An address into the frame that is stored in a module's
  variable is not seen.
- What a task reaches through calls is read in the lowered program: a
  written plain variable is MLX-E7008, a foreign function outside `unsafe`
  MLX-E7012, `std.turns` MLX-E7015. In a program
  with tasks MLX-W6002 and MLX-W7005 are errors in every function left,
  and a member of a tagged union that holds an address is read behind a
  look at its tag. A program without tasks compiles to the same bytes.
- `mlx4 --report=threads FILE` lists what tasks reach, std's too.
- `tests/run_tasks.sh` holds the fixtures.

**What is not there.** A handle that leaves its scope is refused at
the user's line, and once more in std's file.

## Smart Threads, phase C: step 25, L8 (the rules against deadlocks)

docs/internals/threads/SMART-THREADS.md 4.4, step 25 ("Step 25 as
built"); spec/00-language/threads.xml, "Deadlocks", is the text,
docs/reference/memory-and-concurrency.md, "Locks and waits", the
introduction. 2026-12-30. **Run on the Linux host only.**

- The compiler refuses, over the whole program: a wait for tasks or for
  another thread, or a call of a block that was handed in, while a
  guard is live (MLX-E7016); a lock whose level is not above a live
  guard's (MLX-E7017); a task that comes to a wait for another task or
  thread, and a `blocking(K)` that says less than its function does
  (MLX-E7018). A guard given to a function by value is live in it. The
  rules put nothing into a program's code.
- std: every function that waits declares how (`blocking(K)`);
  `tools/check_std_waits.sh` finds one that does not.
- When the program runs, std.sync and std.task check the same for what
  stands in `unsafe`: new are a wait for tasks under a lock, and a wait
  for another thread in a task of the serial runner.
- `tests/run_tasks.sh` (`e7016_*`, `e7017_*`, `e7018_*`, 16 tasks that
  count to 1,600,000 under one Mutex, loops in tasks three deep, two
  traps).

**What is not there.** Rings of waits among threads, and loops over
`trySend`, are not prevented. A helper that takes a guard's address and
calls `Condition.wait` is refused though it is right; so is a call
through a function pointer under a guard where some function of that
type waits.

## Smart Threads, phase C: step 22, L6b with S2b (Safe Threads)

docs/internals/threads/SMART-THREADS.md, step 22 ("As built");
spec/04-stdlib/thread.xml, "SafeThreads", and spec/00-language/threads.xml,
"Tasks", are the text, docs/guide/09-unsafe-and-safety.md, "Several
threads", the introduction. 2026-12-30. **Run on the Linux host only**: it
compiles for brixOS and has not run there.

- `Scope.thread(T, options) { ... }` starts a thread that belongs to a
  scope; `std.thread.Thread(T)` is its handle (`join`, `cancel`, `state`).
  The scope's end asks what still runs to stop and joins it; a thread that
  runs `Options.stopMs` longer ends the program with status 70 and a
  report. A cancel ends its waits for other threads and those in the
  kernel made through std.task's raw layer (`raw.wait`, `raw.onWord`).
- The block takes copies and owners, nothing by reference. What it reaches
  is refused as what a task reaches is: a written plain variable, std's
  too, is MLX-E7008, a foreign function outside `unsafe` MLX-E7012.
- std's allocation path, std.fs, std.io, std.net and std.http with TLS,
  std.spawn, std.leaks, std.live and the crash report no longer hold a
  plain variable in a thread's reach without a word: `unsafe` around each
  use, with what keeps it for one thread, or `@shared` outside the
  closure, in the same code; the functions std keeps by their address are
  `@shared` words. `mlx4 --report=threads` finds no place for a thread
  that uses all of these (`tests/threads/thread_std_reach.mlx`), on Linux
  and on brixOS.
- A function gives back a `@local` handle it may have failed to get
  (`!Thread(T)`); a scope whose body hands on a cancel answers with the
  error that caused it.
- `tests/run_tasks.sh` holds the fixtures, in its last part.

**What is not there.** Threads on aarch64 (the call is refused at compile
time). Waits in the kernel that std makes without the raw layer are not
ended by a cancel, and run into `stopMs`; std.net's are ended.

## Smart Threads, phase C: step 23, L7 (R5 strict for tasks)

docs/internals/threads/SMART-THREADS.md, step 23 ("As built", with the
list of the defects); spec/00-language/threads.xml, "Globals", is the
text. 2026-12-30. **Run on the Linux host only**: it compiles for brixOS
and has not run there.

- A written plain variable in a task's or a Safe Thread's reach is an
  error (MLX-E7008), in the program and in std, and so is a foreign
  function outside `unsafe` (MLX-E7012). MLX-W7002 is gone. An address is
  followed through what holds it: another variable, a table, a struct, a
  number, `@asm`.
- What tasks may call of std is what is not refused: all of it but the
  main thread's own (frames, the crash handler's installation, the end of
  the heap and of the live view, std.events on brixOS) and std.android.
  `tools/check_std_reach.sh` holds std to it, against
  `tools/std_reach.baseline`; `tests/threads/task_std_libraries.mlx` calls
  the libraries from tasks.
- Two threads that used std.unicode, std.sql, std.fontconfig, std.shaping
  or std.truetype at once could mix their results or read an unfinished
  table; that is repaired, not wrapped (`std_libraries_runtime`).
- `mlx-codemap threads PROGRAM [PATH | PATH:LINE] [--target=TARGET]`: what
  each task and thread comes to, by file (projects/observatory/README.md);
  `mlx4 --report=thread-reach` is its source.

**What is not there.** An address that `unsafe` code makes from a number
gets past the check: the command lists where. compiler/libc's C libraries
(glib, libxml2, FreeType and others) are not held to the rule.

## Smart Threads, phase C: step 26, S3, the pool and `std.task` on it

docs/internals/threads/SMART-THREADS.md 4.4, step 26 ("Step 26 as built"),
SMART-INTERFACE.md 5.1 and 5.1a, 2026-12-29 and 2026-12-30.
**Run on the Linux host only**: it builds for brixOS and has not run
there. Nebula's filters, its projection and its transforms, the H.264 and
H.265 decoders and the splash screen use it. Nebula's 4096 x 4096 blur is
3.99 times as fast with 4 workers as the serial program before it
(decision 5.14 asks for 3; measured in the real-time class on a machine
with other work, 3.37 beside that work).

- `std/src/task/`: workers started on demand and retired after a second
  parked, a deque of jobs each, the park protocol, joins that help,
  scopes with cancellation, `parallel_*` cut while somebody looks for
  work. On aarch64 there is no pool.
- `std/src/task/crew.mlx`: work that goes on after the call that began it,
  in pieces that may wait for earlier ones (the decoders' pictures).
- `std.shared.heap` keeps free blocks for each thread.
- `MLX_THREAD_CHECK=1`: debug runs (spec/04-stdlib/thread.xml).
- A program ends when `main` returns, whatever threads it has (mlx4's
  start code calls `exit_group`).
- A scope's cancel and its deadline end std.net's waits, and
  `task.sleep` and `task.ready`; another worker runs meanwhile
  (`std/src/sync/kernel.mlx`; spec/04-stdlib/task.xml, Waiting).
- `tools/check_std_task.sh` (tests 955 to 970,
  `tests/threads/task_checks.mlx`), `tests/run_tasks.sh` (the language's
  fixtures on pools of every kind); `tests/threads/task_costs.mlx`
  measures.

**What is not there.** Priorities and groups (step 32). std.io, std.fs
and `std.time.sleepNanoseconds` in a task do not end with its scope. The
frozen objects' read-only pages of the debug runs.

## Smart Threads, phase C: step 29, O1 + L9, the Thread Inspector

docs/internals/threads/SMART-THREADS.md 4.4, step 29 ("Step 29 as
built"), SMART-RUNTIME.md 6.4, 2026-12-30. **Run on the Linux host only**:
std's part, `mlx-codemap` and Observatory compile for brixOS and have not
run there.

- `MLX_TASKS=1 PROGRAM` shows its threads, scopes, tasks, waits and typed
  locks to its user's other processes while it runs, in shared memory
  (brixOS: a memory object behind `/temporary/mlx/tasks/PROGRAM-PID`;
  Linux: a file below `$XDG_RUNTIME_DIR/mlx/tasks`). `std.taskwatch` reads
  it and stops nobody.
- `mlx-codemap tasks [PROGRAM|PID]`; Observatory's *Threads*, *Watch
  threads*, *Color by Task time* and *Lock waits*, and the threads of any
  process. `mlx-codemap crashes` counts by the task.
- mlx4 writes `.mlx_tasks`: a program's block literals with their
  captures (docs/reference/formats.md).
- Tests 990 to 994, `tools/check_codemap_tasks.sh`,
  `tools/check_crash_report.sh`, `tools/check_observatory.sh`.

**What is not there.** Per-processor lanes (the kernel's trace of its
switches, O2), priorities, energy, domains and why a task ran where it ran
(steps 31 to 33), what `mlx-codemap threads` says of a task's body (step
23) beside the place it is spawned at. `.mlx_tasks` in programs mlx-ld links and in those for aarch64.

## brixOS kernel: the graphics card's power (stage 8, RX 580)

The stage itself has run on the real card: the engine clock is at
1300 MHz there (its owner's word, 30 December 2026). THE MEMORY CLOCK'S
SWITCH HAS NOT, nor has 'gpuclock memory show' been read there. All of it
is held by host tests against a model of the card's controller (the SMC)
and a ROM made up in the test (tests/543_gpu_engines_power_runtime.mlx,
tests/544_gpu_power_memory_runtime.mlx), and read against Linux v6.6
(smu7_hwmgr.c, polaris10_smumgr.c, smu7_thermal.c, ppatomctrl.c,
smu7_ppsmc.h, smu74_discrete.h, pptable_v1_0.h, atombios.h). The code:
projects/brix/kernel/gpu_power.mlx and beside it gpu_power_stretch.mlx,
gpu_power_fan.mlx, gpu_power_memory.mlx, gpu_power_mode.mlx,
gpu_power_boot.mlx; the call is system_graphics' what 2 to 13 (spec/04-stdlib/os/brix.xml, call 87;
kernel/native/gpuclock.mlx); the tool is projects/brix/tools/gpuclock.

What a default boot does (stage 8, as before this work): P1 reads the
card's own PowerPlay tables from its ROM, every offset and value held
against bounds; P2 switches the SMC's power management on as Linux does
with engine levels and SMC voltage control alone, enables the boot level
alone and reads its clock back; P3 enables the highest level alone and
reads its clock back (a card within 10 C of the guard's limit waits at
the boot level). Any refusal or failure changes nothing more, goes the
way back (Linux's disable order) and says the step in one line.

New at a default boot:

- The guard on the engine clock (from the timer's tick, never waiting)
  goes by the clock it reads back, not by the SMC's yes: at 80 C (or 5 C
  under the card's own target where that is lower) the boot level alone
  is asked for, 10 C below that the mode's level again; a level that is
  not taken is said (the first three times) and asked for again while
  the reading calls for it. The watch's marks at 85 C (no new work) and
  95 C (every ring stopped) hold as before, and the temperature is read
  on after the 95 C mark.
- A start that finds the SMC's power management on (a start before that
  did not come down) asks for the boot level of the table the SMC holds,
  each value of it checked first, then switches off as the stage's way
  back does, and goes up from there.
- The clock stretcher is set up as Linux sets it up
  (polaris10_populate_clock_stretcher_data_table) for the levels the
  card's table marks as stretched; a fuse or a range that is not
  Linux's leaves the stretcher off, and says so.
- One line reads the fan and changes nothing ("gpu: the fan, read and
  not changed: ..."): its mode, duty, speed and the card's fan table.

- After P3 the fan is given to the SMC's own control (what `gpuclock fan
  smc` does, below). In the firmware's mode the fan of the RX 580 turned
  at 10 % with the card at 78 C (read on the card on 2027-01-01; the SMC
  took the start there).

By request only (never at a boot, but for the fan, above, and the memory
clock where a file asks for it, below), with `gpuclock` from the first
process or a process of user 0; every other processor is held still for
a change, about a second, and each request has one line in the kernel's
log, which gpuclock prints too:

    gpuclock show            read only: mode, level, clock read back,
                             the memory clock and how it stands,
                             temperature, the guard's counts, the fan
    gpuclock boot|top|auto   the boot level alone; the highest level
                             alone (the boot's mode); every level, the
                             SMC choosing by the card's activity. A
                             change is the stage's own way back, then
                             up again; a way up that does not pass
                             leaves the card as the firmware left it
    gpuclock fan smc         the SMC's own fan control by the card's fan
                             table (polaris10_thermal_setup_fan_table,
                             PPSMC_StartFanControl by the table), within
                             bounds; the guard gives the fan back to the
                             firmware's mode where it finds it standing
                             5 C or more over the table's target
    gpuclock fan firmware    the fan back in the firmware's mode (mode
                             and lowest duty's temperature first, then
                             PPSMC_StopFanControl, then the SMC's table)
    gpuclock memory show     the card's memory levels, what the SMC
                             holds for them, the timings the ROM's own
                             table (DynamicMemorySettings) gives, run
                             with hands that record and write nothing,
                             and what a switch goes by; nothing of the
                             card changes
    gpuclock memory top      the memory clock switched to the highest
                             level of the card's table: every bound held
                             first and the ROM's timings against those
                             in the SMC's RAM (refused with nothing
                             written), then in Linux's order the memory's
                             own timings, the display's gap and marks,
                             PPSMC_MSG_MCLKDPM_Enable, the boot level
                             alone, each level above it alone in turn;
                             after each the clock read back from the
                             SMC, the frames, the underflow bit, the
                             sequencer and a part of the card's memory
                             looked at. Anything else than expected takes
                             all of it back at once
    gpuclock memory keep     it stays. Without it the timer's tick takes
                             the clock back 30 seconds after the switch;
                             for that time the tick looks at the frames
                             and the underflow bit, and takes it back at
                             once when one of them says no
    gpuclock memory boot     back: the boot level's mask, its clock read
                             back, the levels off, every word as it was
    gpuclock order one       no matter of the clock: the order of the
                             programs' work on compute ring 0 while the
                             display's process works on the card
                             (kernel/gpu_work.mlx, THE RING'S ORDER):
                             the other programs' submits one at a time,
                             as before the budget
    gpuclock order budget    a boot's order: up to three of the others'
                             submits in flight while their contexts'
                             last submits ran 4 ms together at the most;
                             a context not yet measured or above the
                             budget goes alone. Nothing of the card is
                             written for either; one line in the log
                             ("gpu: the ring's order: ..."); `show`
                             says the order (tests/517's order cases,
                             tests/543 for the request)

Read afterwards, without a word typed: while the card works the kernel's
log has a line every ten seconds ("gpu: work, 10 s to 734 s: ... submits
seen done (the display's ...), ..."), the display's and the others' waits
and runs, the order in force, the clocks and the temperature
(kernel/gpu_work.mlx, THE LOG'S PERIODS; tests/517's period cases; one a
minute after half an hour of work, one in ten minutes after an hour more;
none while the card is idle), and Pulsar's GPU tab has the last minute in
two lines under its cards (tests/541). Both have run on the models only.

Every way back gives the fan back first and takes the memory clock down
before anything of the stage's own: a mode's change, a display's mode
about to be set, the machine going down, and the guard at its limit (a
step a turn of the tick, the engine clock with the same reading after
it). None of them raises it again. Where the clock does not come down, or
the SMC stops answering with its memory levels on, nothing it runs by is
taken from under it (the timings, the gap, the SMC's power management),
the engine clock alone goes to its boot level and waits there, and the line
says so. An SMC that owes an answer is sent nothing; when the answer comes
the tick goes on with the way back by itself. The memory arbiter's set in
use is found by the arbiter's own word on every way down: the SMC changes
it with every level.

A boot switches the memory clock by itself only where
/system/settings/gpu-memory-clock has the word `top` in it
(gpu_power_boot.mlx): once the stages ran, without the confirmation and
with the same half minute's watch. It writes gpu-memory-clock-began beside
the file, committed, before it begins, and takes it away when the switch
came to a good end; a boot that finds it does not try, and one whose
settings are on no disk does not either.

What remains:

- The memory clock on the real card: 'gpuclock memory show' first (its
  lines say whether the card is within the bounds, whether the ROM's
  timings are those in the SMC's RAM, which own timings the card already
  holds), then 'memory top' with the log open and work saved. What only
  the card can say: whether its memory, its sequencer's microcode (the
  firmware's; Linux loads its own before anything uses the memory, this
  kernel does not) and the SMC's firmware make the change in the display's
  blank. A hang there is not undone by any register: power off.
- Whether the memory clock follows without the SMC's estimate of the
  card's power (PPSMC_MSG_EnableCac, not sent here; its counters are
  switched on). Nothing at hand says either way.
- A card of the revision 0xC7 whose highest memory level names less than
  1000 mV is refused: Linux raises that voltage on three boards of it
  (smu7_patch_voltage_workaround), which this kernel does not tell apart.
- The display's marks for the higher memory clock are the safe ones Linux
  writes before a change, not worked out for the clock that then runs;
  the memory clock does not go up and down with the card's work (the
  highest level alone, as the mode 'top' does with the engine's), and the
  card's idle draw is higher for it.
- The modes `boot` and `auto` on the real card, and how the fan's duty
  follows the heat there under the SMC's control.
- The fan under the SMC's control does not stop when the card is cool
  (Linux's PPSMC_MSG_EnableZeroRpm is not sent), and the control is
  started by the table (FAN_CONTROL_TABLE); Linux starts its fuzzy
  control instead on a card whose table and settings ask for that, so
  this is Linux's less-used branch.
- A start that finds the fan's mode register in the SMC's static mode
  from a start that did not come down only says so in the fan's line; it
  is not handled (nor is it under Linux).
- "User 0" is every process that was not given another identity
  (identity_set): the rule keeps out a process with an identity of its
  own, not a program started from the console's shell.

## kepler on the graphics card: the limits (RX 580)

Nothing of this section has run on the real card, and QEMU has no such
card: the card's renderer is held by a host test against the card's
model, tests/523_compositor_card_runtime.mlx, which composes every case
with the card's renderer and with the processor's, compares the two
pixel for pixel and counts the kernel's objects before and after. The
code: projects/desktop/compositor (vulkan.mlx the renderer, scene.mlx
the damage and what the card keeps, drm.brixos.mlx the frames' way to
the screen, buffers.mlx, windows.mlx, settings.mlx), std/src/gpu.mlx and
projects/brix/vulkan; the settings and the `perf:` line are in
projects/desktop/compositor/README.md.

What was built:

- A raise puts the window and its popups at the top of their band
  (background and bottom layers, windows, the top layer, fullscreen,
  overlay, lock) and damages them alone. Before, a raise under a dock or
  bar sorted the stack and drew all of the output anew, every kept blur
  and title bar dropped, for each click that raises a window. A surface
  that opens (a window, a popup, a menu) takes its place the same way
  (scene.enter).
- What a damage reaches is followed by marks of the surfaces' own
  (Surface.followed), not in arrays of 16 blurred surfaces and 32 stack
  entries: a scene beyond either dropped everything kept on each damage.
- A frame's descriptor sets come out of pools that grow by need
  (std.gpu: a further pool twice the size, kept for the frames after
  it). Before, the dispatch after the 512th failed the frame, and the
  processor composed for the rest of the session.
- A frame's blurs have no count either: the records of a frame's blur
  regions go on into further buffers (64 in the first, twice as many in
  each after it). Before, the 65th blur of a frame (a blurred surface's
  region or a translucent title bar, each one) was left out without a
  word and its bar kept unblurred.
- A change below a kept blur blurs only the part within the blur's reach
  of the change again, into what the card keeps; the damage takes in
  that part and its reach, not all the blur reads.
- Every title bar is kept on the card, and with it the frame's three
  thin pieces (the band below the content and the two sides); a frame
  that draws any of a dropped bar draws all of its piece and keeps it.
  The thin pieces are kept by the pieces and corners they were made of,
  not by the window's box alone.
- A title is not in what the card keeps of its bar: it is drawn over the
  bar in every frame that shows it. A title that changes, and the
  counter's numbers once a second, damage the box of the text alone, when
  its glyphs are other ones, and the bar stays kept; frames the counter
  alone asked for are not counted in the numbers it shows. Before, the
  counter dropped and drew every title bar once a second and counted its
  own frame: a program that drew once a second read "2 fps". Now, by the
  model, one title's frame is 3 dispatches over the box of the text
  (tests/523, `counted`) and one frame a second (tests/703). On the
  machine: Pulsar alone reads "1 fps | desktop 1 fps on the card", and
  the `perf:` line's frames of the counter have `bars 0 drawn`.
- A window that wobbles (dragged) is drawn flat once and then bent out of
  that picture frame after frame, while nothing in it changes; moved
  sideways, the rows down to the prism line on its bar are drawn again.
  Before, every frame of a drag cleared the buffer and drew all of the
  window into it. By the model (tests/523, `swinging`) a drag's frame
  with one other window goes from 37 dispatches to 11 sideways and 8
  while only the springs move, each frame pixel for pixel the one of
  `card-kept-flat = off`. On the machine: `GPU` in the `perf:` line
  during a drag, with `flat pictures N drawn M kept` beside it.
- What changed is a list of up to eight rectangles that do not touch, and
  the card composes and writes into the display's picture each of them,
  not the one rectangle around all. By the model (tests/523, `apart`) two
  windows of 400x300 that draw 3000 pixels apart are 240000 pixels a
  frame, 1020000 before. The processor's renderer, copies out of the
  card's memory, captures and further displays keep the one rectangle.
  On the machine: `composed N of 1000 pixels` in the `perf:` line falls
  while two programs draw, with `frames in parts N of M parts` beside it.
- A surface wholly under the opaque pixels of one above it is not
  uploaded, blurred or drawn, where nothing between reads those pixels
  with a blur (stacks of up to 96 entries are looked at; a longer one is
  drawn whole).
- A frame is handed to the card without waiting and shown when the card
  is done with it (the fence's handle in the loop's wait set); input and
  the clients are served meanwhile. At most one frame is with the card,
  and what is damaged meanwhile gathers for the next. What a frame in
  flight reads (upload buffers, kept blurs and bars, scaled copies, a
  client's pool taken as card memory, a buffer read in place) is given
  up, and a client's buffer released, only when the card is done with
  the frame.
- A minimized window's popups are damaged with it (either renderer: a
  popup lying outside its window stayed on the screen).
- A line changed in /system/settings/desktop.conf is taken while the
  compositor runs, as one in the user's file was (both files' marks are
  looked at twice a second; this is looked at only where the session has
  a user's settings path).
- tests/523 has, beside its cases for each of these, a shaken case: a
  desktop with a blurred top-layer surface, windows and a popup, moved,
  raised, minimized, maximized, retitled, committed and pointed at by a
  seeded dice, each frame compared with the processor's, some with a
  frame in flight. The test's run has one seed of 48 steps; `PROGRAM x
  shaken` runs eight seeds of 150 steps alone, `PROGRAM x rectangle` the
  same with card-damage-list off.

The switches. A line in /system/settings/desktop.conf (every session,
the greeter's too) or in the user's ~/.config/mlx/compositor.conf, which
decides where both name a setting; read again while the compositor runs,
and everything is drawn anew after a change. The log says "card: off by
the settings: ..." at the start and after each change. Off, a part works
as before it was built:

    card-part-blurs = off       a kept blur is made anew whole when
                                anything changed within its reach
    card-kept-blurs = off       every blur is made anew out of each
                                frame that draws it
    card-kept-bars = off        every title bar and the frame's thin
                                pieces are drawn piece by piece
    card-part-frames = off      every frame composes all of the output
    card-damage-list = off      a frame composes the one rectangle around
                                everything that changed
    card-hidden-surfaces = off  surfaces under an opaque one are drawn
    card-kept-flat = off        a window that wobbles is drawn flat anew
                                in every frame before it is bent
    card-opaque-rows = off      an opaque window is one dispatch
    card-static-copies = off    background, palette and cursors are read
                                from the processor's memory (off at the
                                start; on again waits for the next
                                start)
    frames = wait               every frame is waited for where it is
                                handed in (frames = ahead or no line:
                                handed in and shown at its end)
    renderer = cpu              the card is not looked for, the
                                processor composes (read at the start)

For a wrong picture the order is: card-part-blurs, card-kept-blurs,
card-kept-bars and, while a window is dragged, card-kept-flat first (they
are the ones that can show something stale),
then card-damage-list, card-part-frames and card-hidden-surfaces; frames = wait where a
picture is wrong only while things move or a client's buffer shows
another frame's pixels; renderer = cpu takes the card out.

What remains:

- Nothing of it is seen on the card. The first thing to read there is
  the compositor's log: the card's line at the first frame ("card:
  frames are handed in and shown when the card is done with them ..."),
  no line "renderer: ...; composing on the processor from now on" (the
  card left, with its reason, in the kernel's log too), and the `perf:`
  line's `composed N of 1000 pixels`, `blurs N made M kept`, `bars N
  drawn M kept`, `blurs in part N` and `stall N`. The line's end says
  what the loop did and who asked for the frames (`turns N (M for
  nothing, ...)`, `processor A ms of B ms`, `dispatches N a frame`,
  `buffers imported N uploaded M`, `asked by: ...`; the compositor's
  README says how to read them), and the loop says a spin and a wait
  that fails by itself (`loop: ...`), whether frames come or not.
- Frame callbacks and presentation feedback of a commit that arrives
  while a frame is with the card go out at that frame's end, one frame
  early (not lost and not twice).
- Counts that are still fixed: 16 bent (wobbling) windows a frame, more
  are drawn flat; hidden surfaces are looked for in stacks of up to 96
  entries; 48 releases and 32 client buffers are held back for a frame
  in flight, one more waits for the card; 16 descriptor pools; 32704
  blur regions a frame, beyond which the frame fails with its reason in
  the log.
- A layer surface and the lock's surface that open still append and
  sort (rare; the overlay and lock bands are the top anyway).
- Not held by a host test: an output that changes while a frame is in
  flight; a client's pool taken as card memory and destroyed in flight;
  the settings file's change taken at run time. The static copies, the
  display's picture, a frame read back and the card left wait for the
  card instead of deferring.
- The frames follow the card's end, not the display's refresh: there is
  no frame clock by the display yet.
- One dispatch for a frame's three thin pieces needs a kernel that folds
  a strip around the window; they are a dispatch each.

## brixOS kernel

On the branch `brix-kernel` (projects/brix/README.md there): mlx4 has an
`x86_64-freestanding` target (`--target=x86_64-freestanding`) for the
kernel and an `x86_64-brixos` one for its programs (`@import("builtin")`
tells a program its target at compile time, `if comptime builtin.os ==
builtin.Os.brixos` prunes the other branch), brix-image
makes a Multiboot image (boot blob, kernel, file archive with flux and
the coreutils), and the kernel boots in QEMU to the serial console and
runs flux in user mode with Linux's system call numbers; programs run
as processes (fork, execve, wait4, pipes, Ctrl-C), scheduled when they
wait and by the timer (the PIT's interrupt ends a time slice in user
mode, the serial line's brings input and Ctrl-C, each process keeps its
SSE registers), with signals as Linux's programs expect them (handlers
on rt_sigframes, masks, sigsuspend, EINTR and SA_RESTART, the alternate
stack) and job control (Ctrl-Z, fg, bg, SIGTTIN, wait4's WUNTRACED), on
a VFS with a tmpfs in brixOS's own layout
(/system/programs, /devices, /users, /temporary; Linux's paths mapped by
the system call layer), with copy on write for fork and for files
(copy_file_range, FICLONE; std.fs.copy uses copy_file_range), snapshots
of trees (the snapshot tool), symbolic links and FIFOs, all 73
coreutils (each checked against the host's run), a virtio disk as
/devices/disk0, and
brixfs on it, a copy-on-write format of brixOS's own (A/B superblocks,
commits of the changed blocks when idle or at sync with the device
flushed, inode numbers reused, snapshots as kept roots, directories
leaving memory when nodes run short) mounted at
/volumes/disk0 (`./mlx build brix`, `tools/check_brix.sh`). The first
process is impulse (projects/init/brixos.mlx, on brixOS's own
interface: the services of /system/settings/init/services, impulsectl
over a FIFO, system_power), which shows the boot with ignition on the
display (projects/desktop/splash/brixos.mlx, the framebuffer) and then
hands out all of the machine's memory (mapped beyond the boot tables'
first GiB), says its figures and counts through system_info (the build
runner sizes its jobs by them in brixOS; sysinfo prints them), and
runs the desktop on it: kepler with std.wayland's transport over
channels and listener nodes, its backend on the framebuffer, the keyboard
and the mouse, its clients' keymap from the image, the launcher, the dock
and the top bar started with process_spawn on channels, vector as a
client (tools/check_brix_desktop.sh; mlx-console instead with
tools/check_brix_init.sh). The mouse is the kernel's own records
(/devices/mouse: std.os.brix's `PointerRecord`, the buttons held, the
movement, the wheel and the wheel sideways in 120ths of a notch),
decoded in the kernel from the PS/2 mouse (asked for its wheel by the
IntelliMouse knock) and from every USB mouse's report descriptor
(`570_kernel_pointer_records_runtime.mlx`,
`571_kernel_ps2_mouse_runtime.mlx`, `572_kernel_hid_mouse_runtime.mlx`,
`573_kernel_ps2_port_runtime.mlx`,
`725_kernel_ps2_mouse_flick_runtime.mlx` on the host; tools/check_brix_usb.sh
in QEMU), and a notch of the wheel
scrolls the window under the pointer (wl_pointer.axis; the desktop
check turns it over the terminal), several notches in one event as many
steps in a std.ui program (`726_ui_wheel_steps_runtime.mlx`), and a
window that opened under a resting pointer has the wheel and the clicks
(`727_compositor_still_pointer_runtime.mlx`); the Settings' rows go under
their header (`728_ui_glass_over_runtime.mlx`). The login runs on it too,
all native: the
system bus (synapse on a listener node), sentinel (the greeter branched
to an unprivileged identity, a password of /system/settings, then the
person's session in their home) and the greeter (aurora), with the
kernel naming each bus client's program (channel_peer) and the new
identity_set and node_own calls (tools/check_brix_login.sh), and the
session's lock (umbra on Super+L, asking sentinel over the bus in the
native format; sentinel unlocks only for the user the kernel names as
the caller: tools/check_brix_lock.sh). An EFI boot
sees all of RAM: the loader passes the UEFI memory map through
(tools/check_brix_efi.sh). Note:
ROADMAP.md is written for a Linux kernel ("replacing it is not the
goal"); brixOS is the Stage 4 target of AGENT_IMPLEMENTATION.md and
spec/04-stdlib/os/brix.xml.

To try at home:

    ./mlx build brix
    qemu-system-x86_64 -m 1G -cpu max -display none -serial stdio \
        -kernel mlx-out/bin/brix/brix.img

brix.img (and esp/EFI/BOOT/BOOTX64.EFI) carries Voyager.app whole where
WebKit's tree is, so brixOS boots to a desktop with a web browser from
one file: Super, "voyager", Enter (tools/brix_voyager_shots.sh). Give
QEMU a few GiB for that: Voyager took 1.4 GiB by its start page, and the
shots run with -m 6G. mlx-out/bin/brix/brix-lean.img is the image
without it. mlx-out/bin/brix/brixos.iso (brixos-lean.iso without
Voyager) is the same system as a live medium that starts from UEFI:
written to a USB stick with dd, or as a CD in a virtual machine
(projects/brix/README.md, "The live medium"; tools/check_brix_iso.sh).
