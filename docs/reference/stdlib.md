# Standard library

**Normative source:** `spec/04-stdlib/std.xml`, `spec/04-stdlib/mem.xml`,
`spec/04-stdlib/fmt.xml`, `spec/04-stdlib/io.xml`, `spec/04-stdlib/fs.xml`,
`spec/04-stdlib/posix.xml`, `spec/04-stdlib/meta.xml`,
`spec/04-stdlib/testing.xml`, `spec/04-stdlib/thread.xml`,
`spec/04-stdlib/task.xml`

**Implementation:** `std/bootstrap/` (Stage-1 Core), `std/src/` (Stage-1
Extensions)

**Source tests:** see the **Source tests** line under each module section
below; all cited fixtures live in [`tests/`](../../tests).

This chapter is descriptive, not normative. Where it disagrees with
`spec/04-stdlib/`, the specification wins, and where the specification names
a module or operation that has no implementation or runtime fixture yet, that
gap is called out explicitly rather than an invented signature being shown.
See [`SPEC_CONFLICTS.md`](../../SPEC_CONFLICTS.md) for the open normative
gaps this chapter references (`std.net`, the high-level `std.Thread` API).

## Two layers: Stage-1 Core vs. Stage-1 Extensions

The standard library is built in two layers, described in the root
[`README.md`](../../README.md)'s "Bootstrap chain" section, in
[`docs/BOOTSTRAP.md`](../BOOTSTRAP.md), and in `compiler/selfhost/README.md`:

```text
Zig on Linux
   -> mlx0
   -> Stage-1 compiler std foundation      (std/bootstrap/  = "Stage-1 Core")
   -> mlx1 (canonical compiler written in Mlx)
      +-> mlx2 (self-compiled compiler)
      +-> Stage-1 extensions: std.xml + std.json + broader std.posix/std.os
          +-> Stage-1 protocol extensions such as std.wayland
   -> full std + tools + brixOS
```

**Stage-1 Core** (`std/bootstrap/`) is the explicit-allocation foundation the
self-hosted compiler itself depends on. Per `std/bootstrap/README.md` and the
"bootstrap std" paragraph of `compiler/selfhost/README.md`, it "provides
growing byte and record vectors, string symbol maps, arena/fixed/page
allocators, Linux files and process arguments, and direct ELF64 executable
output" — the minimum needed to implement the Mlx1 lexer, parser, AST,
semantic pipeline, LIR, and backend. Every module in `std/bootstrap/` must
compile with `mlx0` and must not depend on Zig; it deliberately uses only
language features already covered by an end-to-end runtime test.

**Stage-1 Extensions** (`std/src/`) are the "non-blocking" layer built once
the compiler core works: `std.xml`, `std.json`, broader `std.posix`/`std.os`
coverage, and Wayland. Per `std/src/README.md`, `std.mlx` is currently a thin
public facade re-exporting the bootstrap foundation (raw streams, direct text
output, typed `std.fmt.print`/`std.io.printFmt`, files, allocation and
collections):

```mlx
pub const mem = @import("../bootstrap/mem.mlx")
pub const ascii = @import("../bootstrap/ascii.mlx")
pub const ranges = @import("../bootstrap/ranges.mlx")
pub const os = @import("./os.mlx")
pub const linux = @import("../bootstrap/os/linux.mlx")
pub const allocator = @import("../bootstrap/allocator.mlx")
...
```

(`std/src/std.mlx`)

Bootstrap format arguments use explicit constructors such as
`std.fmt.string`/`std.fmt.unsigned` rather than the normative `anytype` tuple
adapter — `std/src/README.md` notes this is a stand-in "until Mlx1 can
instantiate reflection-heavy generics itself." Tests that `@import("std")`
(e.g. `tests/163_standard_fmt_runtime.mlx`) exercise this Stage-1 Extensions
facade; tests that `@import("../std/bootstrap/root.mlx")` directly (e.g.
`tests/133_bootstrap_collections_elf_runtime.mlx`) exercise Stage-1 Core in
isolation.

`spec/04-stdlib/std.xml` additionally names the full target module surface —
`std.mem std.heap std.fmt std.io std.fs std.math std.meta std.atomic
std.Thread std.time std.process std.testing std.posix std.os std.json
std.xml std.wayland` — several of which (`std.heap`, `std.math`,
`std.atomic`) have no implementation under `std/` yet; those names are
spec-only until a bootstrap or extensions module exists.

A module may differ by platform: `std.X` is `std/src/X.<platform>.mlx`
when the standard library has one for the target's platform (`linux` for
`x86_64-linux` and `aarch64-linux`, `android` for `aarch64-android`), else
`std/src/X.mlx`; a relative import (`./os/host.mlx`) is chosen the same
way (`std/bootstrap/os/host.brixos.mlx` for `x86_64-brixos`), which keeps
the Linux file what the compiler itself is built from, by any compiler
that builds it. `std.platform` (`platform.linux.mlx`,
`platform.android.mlx`, `platform.brixos.mlx`) names the platform and
where its users, groups, programs, resolv.conf, hosts and trusted
certificates files are (`USERS`, `GROUPS`, `PROGRAMS`, `RESOLV_CONF`,
`HOSTS`, `CA_CERTIFICATES`: /etc's on Linux, /system/settings's on
brixOS), with `PROXY` the HTTP proxy's settings (std.http.proxy:
/system/settings/proxy on brixOS, none on Linux, where the environment
says them), and `std.ui.host` is how a
std.ui app runs on each (see [UI](ui.md)), so a program's own source is the
same for every target (`tests/290_platform_module_runtime.mlx`).

`std.fs` works on folders with everything in them too, as a file manager
does, by the kernel's calls alone: `copyTree` (files with their mode and
modification time, symbolic links as links), `moveTree` (a rename on the
same file system, else copied and then removed), `removeTree`, `exists`
and `freeName` (a name nothing in a folder has: "photo 2.png"). Nothing is
overwritten, and nothing is copied into itself
(`tests/291_fs_tree_runtime.mlx`), whichever way the target is written:
a target reached through a link into the source, or with `..` in its
path, is asked for by what its folders are, upwards to the root, and
refused (`tests/1000_fs_tree_steps_runtime.mlx`).

The same three run in steps for a program that shows how far a copy is
and lets it be stopped (a file manager, beside its window):
`copyTreeBegin`, `moveTreeBegin` or `removeTreeBegin` fill a `TreeWalk`,
each `treeStep` does one entry (a file with up to `TREE_PIECE`, 4 MiB, of
its bytes: a large file takes several steps) and `treeEnd` closes it and
says whether all of it was done. Between two steps the walk's `files`,
`bytes` and `failed` say what is done, and the caller may end it: a copy
ended early removes what it made at the target, so nothing half stays,
and a move to another file system removes at the source only once
everything is whole at the target (ended while it copies, the source is
as it was; a move on one file system is a rename, done when it begins).
The walk waits for the disk and for nothing else: it knows no task and no
thread, so the caller's check point between two steps is the way to
cancel it (`tests/1000_fs_tree_steps_runtime.mlx`).

`std.xml` (`std/src/xml.mlx`) and `std.wayland` (`std/src/wayland.mlx` and
`std/src/wayland/`) are implemented as Stage-1 extensions. They are imported
by their own names (`@import("std.xml")`, `@import("std.wayland")`) and are
deliberately not re-exported from `std.mlx`, so programs that only use the
compiler-core std do not load the generated protocol modules. See
[Wayland](wayland.md) for the pipeline, runtime and tests
(`tests/240_std_xml_tokenizer_runtime.mlx` covers `std.xml`).

`std.xml.sax` (`std/src/xml/sax.mlx`, `tests/374_xml_sax_runtime.mlx`) is the streaming parser
libxml2's C API is made of; `std.xml.text` beside it holds, for programs
writing XML, text escaped for character data, an attribute's value,
ASCII-only output and HTML (`writeEscaped(sink, text, mode)`, the escapes
of xmlEncodeEntitiesReentrant and xmlEncodeSpecialChars) and names
checked as Name, NCName, QName or Nmtoken (`validName`, `isName`,
`isNCName`, `isQName`, `isNmtoken`, `nameEnd`; test 383).

`std.json` (`std/src/json.mlx`), `std.vulkan` (`std/src/vulkan.mlx`,
materialized from the Vulkan registry, with `std.vulkan.loader`,
`std.vulkan.icd` and `std.vulkan.system` (the system's `dlopen` for
Mesa's drivers on Linux, the one exception our programs have; with
`std.android`'s NDK bindings the only std modules that declare C
functions; none on brixOS) in `std/src/vulkan/`) and `std.spirv.core`,
`std.spirv.builder`, `std.spirv.module` and `std.spirv.compute`
(`std/src/spirv/`) and `std.gpu` with `std.gpu.shaders`, `std.gpu.text`,
`std.gpu.swapchain` and `std.gpu.video` (H.264 on the GPU's video
decoder) (`std/src/gpu.mlx`, `std/src/gpu/`) are Stage-1
extensions of the same kind; see [Vulkan, SPIR-V and JSON](vulkan.md)
(`tests/248_json_runtime.mlx` covers `std.json`).

`std.truetype` (`std/src/truetype.mlx` and `std/src/truetype/`, see [Fonts](truetype.md))
and `std.ui` (`std/src/ui.mlx` and `std/src/ui/`: layout, a canvas on the
CPU or the GPU, and widgets for any platform, see
[User interfaces](ui.md)) are extensions for drawing text and building
pixel user interfaces.

Fonts come from web pages too, and two tests hold what a hostile one may do;
the rest of the font engine's tests are in [Fonts](truetype.md).
`tests/660_truetype_composite_limits_runtime.mlx` builds composite glyphs
nested deeper than any real font nests them, or whose components fan out past
1024 records in all, and wants `ERR_INVALID_COMPOSITE` before the stack or
the time runs out, while a shallow chain is still drawn; components whose
points add up past the outline's 16-bit count are refused and not cut short.
`tests/948_damaged_web_fonts_runtime.mlx` gives `std.truetype` and
`std.shaping` (`std/src/shaping.mlx`, text shaping after HarfBuzz) fonts
whose offsets, counts and scales leave an integer: CFF offsets below 0, a
variation store of 65535 regions of 65535 axes, `cmap` groups and `kern`
subtables counted as 2^32 - 1, 16 units an em at the largest sizes. Each is
refused, or drawn with positions that wrap as HarfBuzz's do, and a count with
nothing behind it is not walked to its end.

`std.terminal` (`std/src/terminal.mlx`) is a terminal emulator's screen for
any front end: `feed()` takes the bytes a program writes (UTF-8 with wide
characters, the C0 controls, ECMA-48 cursor movement, erasing, inserting
and deleting, scrolling regions, SGR with 16, 256 and direct colours and
the attributes, the DEC modes for application cursor keys, autowrap,
origin, the cursor, the alternate screen, bracketed paste and the mouse,
the title, the DSR and DA reports), the cells come out through
`visibleCell()` (with the history behind `scrollView()`), the replies the
program is owed through `takeResponses()`. `std.terminal.keys` encodes a
key (Linux key code, modifiers, the text it types and the text without
Control and Alt) as xterm does; `std.terminal.pty` runs a program on a
pseudo-terminal. `std.ui.terminal` draws a screen on a `std.ui` canvas with
the monospaced font of `std.ui.text` and handles its keys and wheel, for
`projects/desktop/terminal` and any app with a terminal pane, and draws
its selection (`selectionRange()`; lines counted from the history's
oldest through `lineCell()`). `std.ui.terminal_input` makes the
selection from the pointer (`press()`, `motion()`, `release()`: cells,
words, lines, Shift to extend; `follow()` after output keeps it on its
lines), gives its text (`selectedText()`), reports the pointer to
programs that asked (X10 or SGR, `wheel()` sends arrows on the alternate
screen), filters pastes (`filterPaste()`: no escape or other controls,
line ends as CR; `pasteBegin()`/`pasteEnd()` for bracketed paste) and
quotes dropped files' paths for a shell (`quotedPaths()`). A
`std.ui.host` app watches a descriptor (the pty) with `watchDescriptor()`
and gets `EVENT_WATCH`, and up to six more with `watch(host, number,
descriptor)`, each under the number the app chose (`EVENT_WATCH`'s `a`;
on Linux and brixOS alike, where a descriptor stands for a native
handle); `plainTyped()` is the key's text without Control and Alt. Without a compositor the same screen and drawing run on the
Linux framebuffer (`projects/console`, mlx-console): `std.ui.text`'s
`loadFontFile()` takes a font by path, and `std.ui.wayland.keyboard`
reads keys from evdev with a keymap of the program's own through
`useKeymap()` and `press()`. The emulation is checked by
`tests/301_terminal_core_runtime.mlx`, the drawing and the pty by
`tests/support/terminal_render.mlx` and `tests/support/terminal_pty.mlx`,
the selection, the mouse reports, the paste filter and dropped files by
`tests/support/terminal_input.mlx` (all three in `tools/check_terminal.sh`),
the console's picture against
`tests/support/console_expected.mlx` (`tools/check_console.sh`).

`std.crash` (`std/src/crash.mlx`) is a program's crash report: `install()`
sets a signal handler on a stack of its own that names the signal, the
function and its callers (from the symbol table the compiler writes, see
[formats](formats.md); a frame in a module loaded from a memfd, as the
compositor's shell module is, is named through `/proc/self/fd`) and keeps
the crash in
`$XDG_STATE_HOME/mlx/crashes.log`. A C or C++ program mlx-cc linked is
named from the symbol table its linker writes (the file mapped once, its
functions sorted by address once, then a binary search per frame): a
C++ frame says the mangled name and, from `std.demangle` (an Itanium
demangler that allocates nothing, `demangle(name, out, capacity)`;
`tests/392_demangle_runtime.mlx`), the
name as it is written, then "defined at FILE:LINE" from the line table
the linker makes of mlx-cc's marks. `fail(reason)` ends the program the same
way for a failure it cannot go on after. The report goes to stderr. Every
program `build.mlx` declares installs it first thing in `main` (the
desktop, the services, the tools and examples, the toolchain: `mlx-cc`,
`mlx-ar`, `mlx-cheaders`, the Mlx compiler `mlx4` itself and the `mlx
build` runner, the generators; every coreutil), and mlxlibc for the
programs its loader starts; `tools/check_crash_report.sh` holds every
program to it (the Android packages are the exception: their entry is the
activity's, and the handler is x86-64's). `context(text)` and
`contextAt(what, path, line)` say what the program is doing, and the
report says it after the reason ("  while compiling src/foo.c:12", and
", while ..." with the reason in `crashes.log`): `mlx-cc` says the file
and the line of the declaration it reads, `mlx4` the phase and the module
it lowers, the build runner the step it checks, starts or finishes.
`std.wayland.crash.watch(display)`
(`std/src/wayland/crash.mlx`) makes a Wayland client's failed connection
such a failure (`tools/check_crash_report.sh` holds every client to it).
The handler's own values come from the compiler's value arena too: when a
program crashed because that arena is full, it takes room of its own and
says so ("the values' arena is full"). In brixOS, which has no
`/proc/self/maps` and no `/proc/self/comm` and maps no files through its
Linux layer, the report is the same: the program's own file (the one
`/proc/self/exe` links to) says where its segments are and what it is
called, and is read into memory for its tables; `std.turns` finds the
arena by asking the kernel of each page (`mincore`); and `fail` needs no
signal on any system, it calls the handler itself
(`tools/check_brix_crash.sh` runs the host's crashes there).
After its frames every report says the build id of its program, when it
has one (the GNU build-id note mlx-ld writes: `voyager build-id 8ecc...`),
and of each other file a frame was left unnamed in. It says which build
crashed, and `mlx-name-frames REPORT` (`tools/name-frames`) names
FILE+0xOFFSET frames from the twin with the symbols that says the same
id: a stripped program's, and any program's whose handler failed while
it named them. A handler that fails runs again and says what is left:
the frames from there as the file and the offset; the signal and the
address in place of a reason it had not said yet; after a second
failure the frames as their addresses; and without memory for a report
one line with the signal, the address and where the program stopped.
`MLX_CRASH_TEST_FAULT=1`...`5` in a program's environment makes the
handler fail at each of those places (the checks' own, as
`MLX_LIVE_TEST_CLOCK` is).

A thread whose stack ran out is reported too, also when the program put a
signal handler of its own in front of std.crash's.
`tests/support/crash_worker.mlx` installs the report, wraps its SIGSEGV
handler through mlxlibc's `sigaction` with one that asks for no alternate
stack, and lets a pthread recurse without end. `tools/check_mlxlibc.sh` runs
it: the wrapper must run on the alternate stack all the same, the report must
say that the stack ran out, name the function and say its recursion once, and
`crashes.log` must have the crash.

Of a thread that runs a task of std.task's pool the report says so ("in a
task, on a worker of the pool", or "in a parallel loop") and, after the
frames, where it was spawned; a full arena there names both sizes when a
worker's arena and that of the thread whose scope it is differ; a memory
fault in another thread's arena names the thread. `MLX_THREAD_CHECK=1`
makes a program with tasks a debug run (spec/04-stdlib/thread.xml): what an
ended task left and what a thread frees is overwritten (0xa5 in every
byte), a freed block that is written before the task ends, a turn under a
task that reads its values and a spawn on another thread's scope each end
the program with a report. `MLX_TASK_WORKERS=N` sets the pool's workers
(without it the processors the process may use, less one); `MLX_TASKS=1`
shows what the tasks do while the program runs ([Tasks](#tasks-stdtask)).
`tools/check_std_task.sh` holds the pool's tests to all of it, and
`tests/threads/task_costs.mlx` measures what a task costs.
`tests/support/crash_report_task.mlx` fails in a task's block, in a task that
a worker took and in a piece of a crew, and `tools/check_crash_report.sh`
reads what the report says of each: the block's frame is named after its
place (`path:line:task`), a piece's after its function.

A mutex of mlxlibc nobody waits for asks the kernel nothing, neither when it
is taken nor when it is given back: a normal one is its word alone, and a
recursive or an error-checking one compares the thread's id that the thread's
own block keeps (`compiler/libc/tcb.mlx`, `ownId`; the child of a fork asks
for its own). `compiler/libc/tests/mutexcalls.c`, run by the same script,
puts a seccomp filter under a thread and goes through every way of the three
kinds; it also checks that three threads exclude each other with a recursive
one, that only the holder may give one back, and that a fork's child is told
apart from the thread it copies, one made behind the library's back too:
`raise` and `pthread_kill` of the calling thread ask the kernel for its id.

`std.turns` (`std/src/turns.mlx`) gives back, at the start of each turn of an
event loop, what the turn before allocated in the compiler's value arena:
`begin` finds the arena and notes its fill, `turn` puts the fill back. An
export of a plugin runs on an arena of its own that is unmapped when the call
returns, so `locate` must find none there. `tests/support/plugin_locate.mlx`
is such an export; `tests/run_foreign.sh` calls it twice, with
`/proc/self/maps` and, where a mount namespace can hide `/proc`, without it
(`mincore` is asked then).

`std.diagnostics` (`std/src/diagnostics.mlx`) is the one closed interface
the runtime's diagnostics write through, for the processor and the GPU
(`Source.processor`, `Source.gpu`): `keepCrash(source, record)` appends a
crash to `crashes.log` as a `crash` or `gpu-crash` line, `openProfile`,
`profileLine` and `closeProfile` write a profile whose header names its
source (to a `.part` file renamed into place), and `runtimeDirectory`,
`programName` and `environmentValue` find where and for whom. `std.crash`,
`mlx-profile` and `std.gpu.diagnostics` use it. It also keeps the GPU's
memory for the memory snapshots: `gpuDevice`, `gpuHeap` and `gpuType`
note the device a context opened (its name, how many allocations it
allows, its heaps and memory types), `gpuAllocated` and `gpuFreed` each
block of device memory (the bytes asked, the bytes the device took, the
memory type, a kind: a buffer, exported, imported, host memory; and the
functions that asked, along the frame pointers). `std.gpu` writes them,
`std.leaks` reads them under `gpuLock`, in a mapping of its own made when
the first context opens. With `MLX_FRAMES` set (and not `0`) it keeps a
program's frames: `frameBegin` and `frameEnd` around each frame drawn
(the panels of `std.ui.wayland.panel` call them) note the processor's
time, `frameGpu` adds the GPU's (std.gpu, below), and the last 1024 are
written about once a second (and at the tenth frame) as the program's
backup file (below, Backup files), `PID-SECONDS.frames`: a header with
the frames drawn and the µs from the process's start to the end of its
first frame, then a line per frame (serial, start, processor and GPU
µs). `framesFlush` (a panel's end) writes them now, with the rest of the
backup (`live.end`). `mlx-codemap frames` and *Hot* in MLX Observatory
read them, and the files of before,
`$XDG_RUNTIME_DIR/mlx/frames/PROGRAM-PID.frames`.

`std.gpu.diagnostics` (`std/src/gpu/diagnostics.mlx`, used by `std.gpu`
only) watches the GPU work a program records. After each pass a barrier
and a fill write a breadcrumb (the frame and the passes done) into a
buffer the host can read, and the functions that recorded the pass are
kept. A frame not done in 5 s, or a lost device, is a GPU crash: said
like a processor's crash, in the pass that failed with the functions that
recorded it, and kept as a `gpu-crash` line. With `MLX_GPU_PROFILE` (`1`,
or a directory) timestamp queries time each pass and the time goes on
those functions, written as a profile with the source `gpu`
(`tools/check_gpu_diagnostics.sh`, on lavapipe, with
`tests/support/gpu_diagnostics_program.mlx`: a pass that faults, timed
passes, small and large buffers, slow frames). With `MLX_FRAMES` each
frame's command buffer gets a timestamp at its start and its end, and the
GPU's time goes on the frame the program was drawing when it began.

`std.timezone` (`std/src/timezone.mlx`) gives local time: `load` reads the
zone from `$TZ` (a zone name, a path or a POSIX rule) or `/etc/localtime`
(TZif, RFC 8536, with the POSIX rule past its last transition),
`loadSetting` takes such a setting itself, `offsetAt` gives the offset
from UTC at a moment and `abbreviationAt` the zone's name for it
("CEST"; `tests/358_timezone_names_runtime.mlx`), `civil` and
`daysFromCivil` convert between seconds and the proleptic Gregorian
calendar (`tests/279_timezone_runtime.mlx`).
`std.process.environmentFrom(entries, name)` looks a name up in any
NUL-terminated environment list, which `load` uses. `std.timezone.database`
is the whole IANA database built in, by zone ID, reckoned with the same
civil calendar; `std.unicode` is Unicode and CLDR's locale data
(collation, normalization, IDNA, calendars, formatting): see
[Unicode and locales](unicode.md).

`std.unicode`'s growing buffers survive running out of memory:
`tests/773_unicode_reserve_memory_runtime.mlx` lets the first, the second,
... allocation of `reserve`, `produce`, `transform` and `casing.toUpper`
fail, until none does, and wants every block freed once, with the length it
was given with, and a buffer that could not grow left as it was.

Decimal numbers in the text these modules read may have more digits than a
word holds. `tests/797_outside_digits_runtime.mlx` gives such numbers to a
POSIX time zone rule (hours, minutes, days, months), to the index after a
layout in an XKB rules file (`std.xkb.rules`) and to a commit's time
(`std.git`): each stops growing where it means nothing any more instead of
wrapping or ending the program, and the ordinary values beside them are read
as before.

`std.xkb` (`std/src/xkb.mlx`, with `std/src/xkb/`) is XKB without
libxkbcommon, behaving as libxkbcommon 1.6 does. `std.xkb.parse` reads
keyboard maps in the XKB text format (what a Wayland compositor sends in
`wl_keyboard.keymap`): key names, types, the compatibility map and the
symbols, with libxkbcommon's derived parts (automatic key types, actions
and virtual modifiers from the compatibility map, which keys repeat).
`std.xkb.compile` makes keymaps from the XKB data (`/usr/share/X11/xkb`,
or `$XKB_CONFIG_ROOT`, `~/.xkb`, `~/.config/xkb`) as
`xkb_keymap_new_from_names`: a model, layouts, variants and options go
through the rules (`std.xkb.rules`) to include strings, whose files are
read section by section and merged (`std.xkb.merge`: include, augment,
override, replace, layouts in other groups such as `ru:2`, defaults such
as `key.type`); `fromEnvironment` takes the names from `XKB_DEFAULT_*`.
`std.xkb.write` gives a keymap's text for clients (every key with its
types, actions, virtual modifiers and repeat, so readers need not work
them out). `std.xkb.state` keeps the modifiers and group: from a
compositor's serialization (`updateMask`), or following the keys
(`updateKey`: SetMods, LatchMods, LockMods and the group actions, as
`xkb_state_update_key`; `depressedMods`, `latchedMods`, `lockedMods`,
`effectiveGroup` for `wl_keyboard.modifiers`); and gives a key's group,
level, keysyms and text (`keyUtf8`, with the Caps Lock and Control rules
of `xkb_state_key_get_utf8`). `std.xkb.keysym` names keysyms, gives their
characters and cases; its table (`std/src/xkb/keysyms.mlx`) is generated
by `tools/materialize_xkb_keysyms.py` from the X11 keysym headers in
`std/registry/xkb/` (`--check` says whether it is current).
`tests/280_xkb_keymap_runtime.mlx` types with a German and Russian keymap
(`tests/support/xkb/de-ru.xkb`); `tests/283_xkb_compile_runtime.mlx`
compiles keymaps from a small data tree (`tests/support/xkb/data`),
follows keys through them and reads back what `std.xkb.write` gives.

`std.x11` (`std/src/x11.mlx`) speaks the X11 wire protocol on a connected
stream socket, without libc or libxcb: the connection setup, the requests
a window manager sends (InternAtom, CreateWindow, ChangeWindowAttributes,
MapWindow, ConfigureWindow, ChangeProperty, GetProperty, SendEvent,
SetInputFocus, SetSelectionOwner, KillClient, QueryExtension and
Composite's RedirectSubwindows), the selection requests (ConvertSelection,
SetSelectionOwner at a given time, GetProperty in parts
with delete, DeleteProperty, ChangeProperty of any size in appended parts,
GetAtomName, SelectionNotify, XFixes' SelectSelectionInput) and the
messages it reads back. It never
waits for the server: `fill` reads what arrived, `take` hands out one
complete message (the setup's answer, a reply, an error or an event) at a
time, and requests with a reply return their sequence number. The
compositor's X window manager (see [Wayland](wayland.md)) uses it.

`std.dbus` (`std/src/dbus.mlx`) is the D-Bus wire format without libc or
libdbus: marshalling (`Reader`, `Writer`, either byte order, D-Bus
alignment), message headers (`parseHeader`, `writeMessage`, `newHeader`),
a stream connection with Unix descriptor passing (std.wayland's
transport), and a client: `connectSession` (or `connectClient` with a
socket path) authenticates with EXTERNAL, negotiates descriptor passing
and says Hello; `send`, `call` and `reply` write messages, `next` waits
for the next one (its body at `bodyOf`, its descriptors at
`descriptorOf`) and `waitReply` for the reply to a call; after
`keepSignals` the signals that come while `waitReply` waits are kept, with
their descriptors, for `next` to return first (a logind client must not
lose a PauseDevice that arrived during a call). `addressPath` takes the
socket path out of a bus address list and `systemPath` is the system
bus's (DBUS_SYSTEM_BUS_ADDRESS, else `MLX_SYSTEM_BUS` or `SYSTEM_BUS`).
MLXIPC's bus (`projects/desktop/ipc`, synapse) and its tool mlx-ipc use
it, as do the compositor's logind session and the desktop's system bus
clients; `tools/check_ipc.sh` runs both against dbus-send, gdbus, busctl
and dbus-monitor, and `tests/361_dbus_keep_signals_runtime.mlx` keeps a
signal across a call against a bus played by a child.

`tests/680_dbus_bare_array_runtime.mlx` holds that a signature ending in `a`,
an array without an element type, is refused wherever a peer can put one (a
header field, a variant, `skipValue` itself). It used to be read past its
end, so a message of 32 bytes from any client could end the bus; an empty
`ay` is still skipped.

`std.ipc` (`std/src/ipc.mlx`) is MLXIPC's native wire format, what Mlx
programs speak to the bus and to each other over direct channels, next
to D-Bus on the same socket: the preamble that opens a connection (and
tells it from a D-Bus one by its first byte), messages of a 20-byte
little-endian header, fields and a body without padding (`Reader`,
`Writer`, `messageSize`, `parse`, `write`), the D-Bus signature alphabet
for its values (so a signature means the same on both sides of the bus),
`bodyToNative`/`bodyToDBus` and `fromDBus`/`toDBus`, which carry a body
or a whole message between the two formats without loss (the bus does
that for every message between a native and a D-Bus connection), and a
client with `std.dbus`'s client API (`connectSession`, `call`, `signal`,
`reply`, `replyError`, `next`, `waitReply`; `attach` for a direct
channel). Both formats are
checked as dbus-daemon checks D-Bus: `std.dbus`'s `validUtf8`,
`validPath`, `validMember`, `validInterface`, `validBusName`,
`validSignature`, `validBody` and `validMessage` (and `std.ipc`'s
`parse` and `validMessage`) refuse malformed names, strings that are not
UTF-8, booleans other than 0 or 1, descriptor indexes past a message's,
arrays past the body, padding that is not zero and anything nested too
deep, so a receiver never sees what would make it drop its connection.
The framing itself (values, messages, the preamble) is `std.ipc_wire`, which
imports no D-Bus and no std root so the runtime can write native messages;
`std.ipc` re-exports it under the same names, and
`tests/542_ipc_wire_bootstrap_runtime.mlx` frames and reads back messages
through it alone.

A window, a bar or a daemon does not wait for another program's answer:
`waitReply` is for a program that has nothing else to do. It sends its
`call`, remembers with `expect(calls, serial, purpose, asker, patience)`
what the call was for, goes back to its loop with the connection's
descriptor (`descriptorOfClient`) among what the loop waits on
(`std.ui.host.watch`), and when that is readable calls `take(client,
calls, message, call)` until it says `TAKEN_NOTHING`: `TAKEN_ANSWER` is
the reply or error to one of its calls, with the purpose and asker it
gave; `TAKEN_OTHER` a signal or a call made to it; a reply nobody waits
for is passed over. `overdue(calls, call)` hands out the calls nobody
answered within their patience (from the loop's tick, or after
`patience(calls)` milliseconds at most), and an asker that goes (a page
left, a popup closed) takes its calls with it (`pending.forget`). The
table is `std.ipc.pending` (`std/src/ipc/pending.mlx`: sixteen calls, no
wire and no clock of its own); `std.ipc` and `std.dbus` have the same
`expect`, `take`, `overdue` and `patience` on it, and `std.audio`'s
`askStatus`/`takeStatus` are the same shape for the sound server's
state. `tests/1010_ipc_pending_runtime.mlx` holds the table alone and
over a channel: answers in the service's order with each call's purpose,
a signal between them, a reply to a serial never asked, an asker gone, a
call never answered.
`tests/343_ipc_wire_runtime.mlx` writes and reads every kind of value,
frames, parses and refuses messages, carries a D-Bus body to the native
format and back byte for byte, checks what the validators refuse, and
runs thousands of mutated messages of either format through parsers,
validators and conversions; `tools/check_ipc.sh` runs `mlx-ipc --native`
against the bus next to dbus-send, gdbus and dbus-monitor, and
`tools/check_ipc_hostile.py` sends what each validator refuses. The
format, and what a round trip costs (about 85 µs through the bus for a
small message in either format, about 40 µs over a direct channel;
`mlx-ipc bench`), is described in `projects/desktop/ipc/README.md`.

The WebKit port's media player speaks this format
(`projects/webkit/port/mlx/mediasession.mlx`, which owns
`org.mpris.MediaPlayer2.voyager`). `tests/support/mpris_program.mlx` runs it
without WebKit on a bus of its own: it tells a track that plays, with a
cover, and writes each command it gets as a line, so `tools/check_mpris.sh`
can drive it as a desktop's media controls do, with dbus-send, gdbus and
dbus-monitor. PlayPause must change what a later Get answers, and a
SetPosition ends the program.

synapse also serves `org.mlx.Live` (`projects/desktop/ipc/live.mlx`):
programs register their live segments (`std.live`, below) with it, and
a watcher lists them (`List`), takes a segment's descriptor (`Watch`)
and wakes the program so the bits it set take effect (`Wake`); the bus
never maps a segment. Who may watch whom is `live.mayWatch`: the same
user, unsandboxed, by default; anyone else with `allow APP use
live.watch` in ipc.conf. `tests/543_live_policy_runtime.mlx` checks that
decision, and `tools/check_live_bus.sh` the rest against the bus with
real programs (`tests/support/live_program.mlx`);
`tools/check_brix_live.sh` the same on brixOS in QEMU, natively
(`tests/support/live_brix.mlx`: the segment a memory object handed over
in a channel message, the wake a USER event). Only the bus's USER
event is a wake (its sender the channel's peer, learnt at the connect
and again at the bus's reply): std.live_bus takes it beneath the
program's own USER handler (`upcalls.handleBeneath`: std.events', a C
program's SIGUSR1 handler on mlxlibc), which never sees a wake; anyone
else's goes to that handler, or keeps the program's default (`kill
-USR1` ends it, std.live_bus lets the claim go and sends the event
again). A program that takes USER itself (flux's `trap ... USR1`)
keeps it, handing each to `live.wakeFrom(sender)`: true and a look at
the next check point for the bus's, false for its own (which it then
acts on). `tools/check_brix_live.sh` holds this (a handler that sees
only the others' events, a trap that runs once for a wake and a
`kill -USR1`, a bus that restarts) on one processor and, with
`BRIX_LIVE_SMP=2`, on two.

The program watched there is `tests/support/live_serve.mlx`: it registers,
says `registered PID` once the bus's reply to its Register came, and then
idles in a wait that nothing but its `FRAMES` toggle ends. Only the bus's
wake makes it look, so the frames it draws while `FRAMES` is on (one each
10 ms) show that the wake arrived and the watcher's bit was seen.
`tests/support/live_brix.mlx` runs it as `serve`, and
`tests/threads/libc_live_plugin_brixos.mlx` runs it in a plugin of a C
program, beside that program's own signal handlers.

A Register is refused,
and its connection closed, unless its segment is a sealed memfd, the
program's name UTF-8 (kept to 64 bytes, cut on a character's boundary;
the app's name to 128, cut the same way) and the pid the connection's
own (on brixOS: a process it can open; a peer whose uid it cannot learn
is never anyone's same user). A Register taken is answered with an
empty reply, though it wants none: the program is registered once it
reads it. The refusal is said before the close, as an error answering
the Register: `org.mlx.Live.Error.Refused` when the program would send
the same again (its pid, segment or name), and it never tries again;
`org.mlx.Live.Error.Busy` for a limit, no memory or a descriptor the
kernel dropped on the way (the bus out of them), and it tries again
later. Connections that hold a registration count against
`org.mlx.Live`'s limits (4096, 512 per uid), not the bus's 512
connections or a user's 128 on the system bus: a connection the ordinary
limits would refuse is admitted provisionally (16 at a time per uid) and
counts as a registration's once it registers; one that sends anything
but Hello and a Register to the bus itself, or has not registered within
2 s, is dropped.
synapse raises its descriptor limit to the hard one for itself (the
services and the `--run` program it starts get the limit it was started
with), and when accept still runs out it stops watching the listener
until a descriptor is free. A connection over a limit is sent the `BUSY`
preamble before it is closed; one past every connection the bus can
hold, before anything is allocated for it. `List` answers in one message
of at most 60000 bytes; `ListFrom(u from) -> (a(ussbt), u remaining)`
pages it (from the `from`-th registration; how many are left after the
page; a registration that comes or goes between pages may be skipped or
repeated). Monitors (`BecomeMonitor`; any user on the system bus) see a
Register, `Registered` and `Ended` only for the programs they may watch,
as any other receiver, and nothing of a watcher's `List`, `ListFrom`,
`Watch` and `Wake`: neither the calls, nor the bus's answers, nor the
Wake it sends the program.

`std.live_watch` (`std/src/live_watch.mlx`; not in the compiler's closure)
is the watcher's side of that bus, on `std.ipc` and `std.live_read`:
`list(&client, into)` fills `[]Program` (pid, program, app, running,
registeredAt) from `ListFrom`, page by page until `into` is full or none
is left (from `List` on a bus without `ListFrom`); `watch(&client, pid, &watched)` asks for the
segment (`Watch`) and maps it writable; `want(&watched, bits)` stores the
control word (`live.FRAMES`, `PROFILE`, `MEMORY`) with a release store and
bumps the heartbeat; `beat` bumps the heartbeat (a watcher calls it at
least every 5 s, or the program stops recording); `wake(&client, pid)`
makes an idle program look; `release` clears the bits, unmaps and closes.
`lastError()` names the failure after any call that failed, `list`
included (`org.freedesktop.DBus.Error.AccessDenied` for a program that is
not registered or not the watcher's, the bus's error for a bus without
`org.mlx.Live`, `NO_REPLY` or `BAD_REPLY` when the bus gave none;
`UNSEALED`, `SHORT`, `NOT_MAPPED` or `NOT_SEGMENT` when the segment
handed over is not a memfd sealed at its size, is shorter than a
segment, cannot be mapped, or does not hold a segment: a program from
before the segments were sealed says `UNSEALED`), and `listedInAll()`
how many the bus has when `into` was shorter; `frameHead`,
`sampleHead` and `allocationHead` how far each ring has come, and
`attachOwn` maps the program's own segment for the same calls.
`mlx-ipc live` (`live`, `live watch PID [frames|profile|memory|nowake]...`,
`live wake PID`; `--system` for the system bus; `nowake` sets the bits
without waking the program) is built on it: a failed list is said with
its error and a status that is not 0, and it shows every registration
(a list it could not make room for says how many it left out).
`tests/run_live.sh` runs `attachOwn` and `tools/check_live_bus.sh` the
rest through synapse. A grant for it in ipc.conf is for the watching app:
`allow mlx-ipc use live.watch`.

`std.audio` (`std/src/audio.mlx`) is MLX Audio's protocol and client:
`connect` finds the sound server on the session bus and gets a direct
MLXIPC channel to it (starting it when needed; the bus is asked in
MLXIPC's own format, `std.ipc`, and in D-Bus's when it does not speak
that), `openStream` opens a
playing or recording stream (any rate, 1 to 8 channels, S16, S32 or
F32; `refusal` says when the app's MLXIPC permissions refused it),
`write` plays as fast as the server asks, `read` returns what was
recorded, `drain`, `setVolume`, `list` and `closeStream`;
`openStreamOn` names the sink to play to or the source to record from
(`input`, `monitor`, `monitor:SINK`), `status` and `set` read and change
the server's state (devices, volumes, sinks, each app's route). `std.wav`
(`std/src/wav.mlx`) reads WAVE headers (8 to 32-bit PCM, 32-bit float,
extensible files) and writes them. `projects/desktop/audio` (resonance,
mlx-audio) uses both; `tools/check_audio.sh` checks them end to end.
`std.appid` (`std/src/appid.mlx`) says which app a process is, as the
desktop names apps: `identify` gives a Flatpak app's id (from
`/proc/PID/root/.flatpak-info`, then sandboxed) or its program's name
(`/proc/PID/exe`, without a `-bin` at its end). MLXIPC's permissions and
MLX Audio's PulseAudio socket name apps with it.
`systemProgram` says whether a connection's holder is one of the desktop's
own programs: on brixOS the kernel's mark, on Linux a file beside the
asker's own (`beside`), and that very file (`sameFile`): a Flatpak app or a
program in a container with a file of the same name is never one.
`std.pulse` (`std/src/pulse.mlx`) has the numbers of PulseAudio's
native protocol (the version, the packet descriptor, the commands, the
errors, the subscription facilities) and `std.pulse.tagstruct` writes and
reads the tagstructs its commands are made of, into a buffer or (for a
client library) into memory that grows; MLX Audio's server
(`projects/desktop/audio`) and its libpulse (`compiler/libc/pulse`) are
the two ends that use them.
`std.pipewire` (`std/src/pipewire.mlx`) has the numbers of PipeWire's
native protocol (the core's, client's, registry's and client node's
methods and events, SPA's params, IO areas, commands, formats, buffer
data and struct pw_node_activation's layout) and `std.pipewire.pod`
writes and reads the SPA pods its messages are made of; MLX Capture's
server (`projects/desktop/capture`) and its libpipewire
(`compiler/libc/pipewire`) are the two ends that use them.

`std.jpeg` (`std/src/jpeg.mlx`) encodes premultiplied ARGB words as
baseline JPEG (4:2:0, standard tables scaled by a quality of 1 to 100,
each row of blocks a restart interval); `startVideo` and `encodeFrame`
code again only the rows a frame changed, by tasks when there are
several (a row each, with its own output; the frame's bytes are those
`encode` makes of the same pixels in one thread, which
`tests/1043_jpeg_video_rows_runtime.mlx` holds it to). `std.matroska`
(`std/src/matroska.mlx`) writes Matroska files: Motion JPEG and 16-bit
PCM tracks, blocks with their own times, clusters, Cues and a SeekHead
for seeking. mlx-capture's recordings use both
(`tools/check_capture_record.sh`). The decoders the WebKit port's images
go through are checked against the system's libraries' pixels:
`tests/365_png_decode_runtime.mlx` (std.png), `tests/366_jpeg_decode_runtime.mlx`
(std.jpeg's decoder, against libjpeg-turbo), `tests/367_webp_decode_runtime.mlx`
(std.webp: lossy, lossless, alpha, animation, against libwebp),
`tests/368_gif_decode_runtime.mlx` (std.gif: frames in any order, against a
plain compositor of browsers' rules) and
`tests/373_colorprofile_runtime.mlx` (std.colorprofile's transforms, against
Little CMS).

Files made to cost a decoder its time, or to leave its integers, have tests
of their own:

- `tests/661_jpeg_saved_markers_runtime.mlx`: 100000 APP1 segments of one
  byte each, 500 KB of a JPEG, are all kept, in order, without a walk through
  those kept so far for each new one; after a reset the list starts afresh.
- `tests/662_png_text_inflate_limit_runtime.mlx`: `std.png.read` inflates a
  zTXt chunk's text only up to the chunk memory limit (`CHUNK_MALLOC_MAX`,
  8000000 bytes, as in libpng). A text just below it is read; one just above
  gives the benign error `zTXt: truncated` once the limit is reached, not
  after the whole stream.
- `tests/930_webp_transform_ranges_runtime.mlx`: VP8's inverse transforms
  (`std.webp.blocks`) work on several samples in a word, and a sum that left
  its lane would spoil the sample beside it, or end the program in the word's
  last lane. For a block with only its first three coefficients the test wants
  the samples of libwebp's plain C transform, in luma for every size a file
  can ask for, in chroma for the smaller ones; the whole transform and the
  first coefficient alone must take any value without ending the program.

A program that shows pictures from the net asks `std.png`, `std.jpeg`,
`std.webp` and `std.gif` in the same way (`std.pixels`, `std/src/pixels.mlx`):

```mlx
const jpeg = @import("std.jpeg")
const raster = @import("std.pixels")

// Of as many bytes as have come: known, more (are needed) or refused.
var header: raster.Header = undefined
if jpeg.header(&header, data, length, allocator) == raster.Look.known {
    // header.width, header.height, header.orientation, header.animated,
    // header.opaque (the format has nothing see-through)
}

// The whole file, at half the size, as premultiplied words.
var target: raster.Target = undefined
target.width = header.width
target.height = header.height
target.shift = 1
target.partial = false
target.stride = raster.reduced(header.width, 1) * 4
target.pixels = pixels
const status = jpeg.decodeWords(&target, data, length, allocator)
```

`shift` is 0 (the picture as it is) to 3 (an eighth): JPEG's inverse DCT
makes the smaller picture itself, WebP averages luma and chroma before
they become colours, PNG and lossless WebP average the pixels. `rows`
tells how many rows of the target are there: all of them, or fewer for a
file that is damaged or cut short. With `partial` the file is still
coming: the rows are those its bytes hold (of a progressive JPEG all of
them as soon as the first scan is there). `webp.Animation` gives an animation's
frames as words one at a time, each decoded when `frameWords` asks for it.
`tests/841_image_words_runtime.mlx` checks all of it.

`std.gif` (`std/src/gif.mlx`) has the same: `gif.header`, `gif.decodeWords`
(the first frame) and `gif.Animation`. A GIF file does not say at its start
whether it is an animation: `header.animated` is always true, and
`gif.beginAnimation`, which wants the whole file, tells how many frames there
are, how long each stays (`gif.frameDuration`) and how often they are played
(`loops`, 0 for ever). `gif.frameWords` gives any frame: the next one costs
only its own rows, an earlier one is made anew from the last frame before it
that nothing shines through; the one it gave last costs nothing.
`gif.restAnimation` gives back what the animation is decoded with, until the
next frame is asked for.

`std.png` (`std/src/png.mlx`) decodes PNG images into premultiplied ARGB
words (`0xAARRGGBB`, the `wl_shm` and compositor convention), for icons
and the like:

```mlx
const png = @import("std.png")

var image: png.Image = undefined
if png.loadFile(&image, path, allocator) == png.Status.ok {
    var small: png.Image = undefined
    const status = png.scale(&small, &image, 48, 48, allocator)
    png.deinit(&image)
}
```

`loadFile(image, path, allocator)` and `decode(image, data, length,
allocator)` return a `Status` (`ok`, `unreadable`, `notPng`,
`unsupported`, `corrupt`, `noMemory`; `statusMessage` words it). Every
colour type at every bit depth PNG allows for it is read, with palette
transparency (`tRNS`), all five row filters and zlib streams of stored,
fixed and dynamic Huffman blocks; interlaced (Adam7) images are
`unsupported`. Malformed data gives `corrupt`, never a trap; chunk CRCs
and the zlib checksum are not checked. `scale(target, source, width,
height, allocator)` resizes by area averaging, which suits shrinking an
icon to the size it is shown at, and `deinit` frees the pixels. The dock
and the launcher of the compositor (see [Wayland](wayland.md)) draw app
icons with it. `tests/272_png_runtime.mlx` decodes the images in
`tests/support/png` (written by `tests/support/png/make_pngs.py`, one per
colour type and depth, every filter, all three block kinds) and compares
them with the pixels they must give, refuses an interlaced image and a
file that is not a PNG, finds a truncated one corrupt, and checks
`scale`.

`saveFile(path, pixels, width, height, stride, alpha, allocator)` writes
premultiplied ARGB words (rows `stride` words apart) as an 8-bit RGBA PNG,
or RGB with `alpha` false, and returns whether it was written: each row
with the filter that leaves the smallest differences, compressed by
`std.flate` (zlib's level 6), the chunk CRCs by `std.crc`. `mlx-capture`
saves captures with it. `tests/292_png_encode_runtime.mlx` writes an image
both ways and reads it back with `loadFile`. A picture whose filtered
rows are more than a block of `std.flate.blocks` (131072 bytes) is made
ready, filtered (32 rows at a time) and compressed by tasks: a 1920 x
1080 screen took 186 to 210 ms where it took 358 to 369 before, noise of
that size 330 to 353 ms against 803 to 1083 (four processors, a load of
2.6 from other work, three runs each); a smaller one is written in the
calling thread, by the bytes it had before. A program that calls
`saveFile` holds `std.task` (about 140 KiB of it where it held none).
`tests/1041_png_save_tasks_runtime.mlx` writes 803 x 517 pixels with a
stride of its own both ways, reads them back, and wants the same file
from one worker.

`std.flate` (`std/src/flate.mlx`, its parts in `std/src/flate/`) is the
repository's one DEFLATE implementation: raw deflate data (RFC 1951), zlib
streams (RFC 1950) and gzip members (RFC 1952), compressed and
decompressed. The compressor is zlib's (1.3.1) step for step, every level
(0 stored, 1 to 3 fast, 4 to 9 lazy matching) and strategy, so its bytes
are zlib's; the decompressor is zlib's state machine, taking input and
output in pieces of any size and checking the check values.

```mlx
const flate = @import("std.flate")

// All at once, into the caller's buffer (0: did not fit, or damaged):
const room = flate.compressBound(length, flate.Format.zlib)
const made = flate.compress(data, length, output, room, 6, flate.Format.zlib, allocator)
const size = flate.decompress(input, count, buffer, capacity, flate.Format.gzip)
// (decompressBetween is the same with a function called about every 16 KiB.)

// All at once, into an allocator's memory, growing as needed:
var result: flate.Buffer = undefined
if flate.decompressAlloc(allocator, input, count, flate.Format.detect, &result) == flate.Status.done {
    // result.bytes[0..result.length]
    flate.freeBuffer(allocator, &result)
}

// In pieces:
var deflater: flate.Deflater = undefined
if flate.deflaterInit(&deflater, allocator, flate.options(9, flate.Format.gzip)) == flate.Status.ok {
    var progress: flate.Progress = undefined
    const status = flate.deflaterRun(&deflater, piece, pieceLength, out, 4096, flate.Flush.finish, &progress)
    // progress.consumed taken, progress.produced written; again until Status.done
    flate.deflaterEnd(&deflater)
}
```

`Format` is `raw`, `zlib`, `gzip` or `detect` (decompression: zlib or
gzip, as the header says); `Status` is `ok`, `done`, `needDictionary`,
`damaged`, `noMemory`, `stuck` (no progress without more input or room)
or `misuse`; `Flush` and `Strategy` are zlib's flushes and strategies, and
`options(level, format)` gives a compressor's `Options` with zlib's
defaults for the rest (a 32 KiB window, memory level 8). The deflater
also takes a dictionary, a gzip `Header`, new parameters on the way and
`deflaterBound`; the inflater a dictionary and a place for the gzip
header it reads, and `message(&inflater.stream)` words what was wrong
("incorrect header check"...). `decompress` needs no allocator (its state
is 8 KiB of stack). `inflate` (raw data), `gunzip` and `gzipSize` are the
earlier one-call forms. The engine itself (`std.flate.deflate`,
`std.flate.inflate`, on a `Stream` with zlib's return codes) is what the
zlib C API, `compiler/libc/zlib` (`libmlxz.so`, `<zlib.h>` for C and C++
programs), is made of. `tests/343_flate_runtime.mlx` checks zlib's bytes,
round trips in every format and in pieces, and damaged data.

Three tests hold the engine's rarer calls to zlib's behaviour.
`tests/931_inflate_copy_runtime.mlx` copies an inflater (`copyStream`, zlib's
inflateCopy) at every byte of a stream that has a block of the fixed codes and
blocks with codes of their own: each copy, given the rest, must make the rest
of the text. `tests/932_deflate_tune_chain_runtime.mlx` sets a longest chain
of 0 to 3 (`tune`, deflateTune), which zlib counts down past 0, and wants
streams that inflate to the text again; it also wants `bound` to wrap for a
length of nearly 2^64 as deflateBound does.
`tests/933_inflate_prime_runtime.mlx` gives an inflater bits ahead of its
input (`prime`, inflatePrime), more than the first symbols take: whole bytes
that were not used go back to the input, but never those that `prime` put
before it.

`std.flate.gzip` (`std/src/flate/gzip.mlx`) is gzip files, what zlib's
gz* functions do, for Mlx programs: a `Reader` (`openRead` or
`readerInit` over a file, `read` in pieces of any size, `readToEnd`,
`readerClose`) gives the uncompressed bytes of a file's gzip members one
after another, reads a file that is not gzip as it is, leaves alone what
follows the last member and names what went wrong (`readerError`: a
damaged member, a truncated one, the file); a `Writer` (`openWrite` or
`writerInit` at a level, `write`, `flush`, `writerClose`, which finishes
the member) writes one member; `readFile` and `writeFile` do a whole
file at once. Each buffers 8 KiB in memory of the allocator.
`tests/385_flate_gzip_runtime.mlx` writes and reads files in odd pieces,
two members, a plain file, trailing data, damaged and truncated members.

`std.flate.blocks` (`std/src/flate/blocks.mlx`) is deflate by several
processors, for whoever writes gzip, zlib or PNG data of some size. The
data is cut into blocks of 131072 bytes (`BLOCK`); tasks compress each as
raw deflate data of its own, with the 32 KiB before it as its dictionary,
ending on a byte with an empty stored block, and compute the block's own
check value beside; the pieces in their order, a header before and the
check value of the whole behind (put together with `std.crc`'s
`crc32Join` and `adler32Join`), are one stream that any inflater reads
as it reads another.

```mlx
const blocks = @import("std.flate.blocks")

// A buffer, as std.flate.compress:
const made = blocks.compress(data, length, output, blocks.compressBound(length, flate.Format.zlib), 6, flate.Format.zlib, allocator)

// A stream in pieces, its bytes to a function of the caller's:
var writer: blocks.Writer = undefined
if blocks.open(&writer, allocator, 6, flate.Format.gzip, put, context) {
    _ = blocks.write(&writer, bytes, count)
    const whole = blocks.finish(&writer)        // the last blocks and the trailer
    blocks.close(&writer)
}
```

Where a block begins is decided by the data's length alone and each
block is compressed alone, so the bytes are the same on one processor
and on sixteen. Data of one block or less is compressed in the calling
thread without a task, and is what `std.flate.compress` gives, byte for
byte: a program that only ever compresses little keeps no pool. Nothing
of it is a value of the thread's arena (the compressors and the records
of a round are on the heap), so a program whose loop does not turn while
it writes a file loses no memory to it; `openFor(..., expected)` opens a
stream that is known to be short with room for that much input and no
more (it grows if the stream is longer; the bytes are the same). Sixteen
blocks (`ROUND`) are compressed at a time; a compressor for each (about
270 KiB) and room for their output are taken from the allocator in the
calling thread, and a stream holds a round of input besides (2 MiB and
the 32 KiB before it); `compress` reads the buffer where it lies. What
it costs in size: about 5 bytes a block and what the matcher loses at a
block's start: 48 MB of a noisy ramp came to 26,415,759 bytes against
26,402,469 in one piece (0.05 %); data that compresses very well grows
by more of itself, though by few bytes (a 1920 x 1080 screen-like
picture's PNG came to 25,778 bytes against 24,193, a chequered one of
4000 x 3000 to 61,668 against 53,306). What it gains depends on the processors that are
free: on four processors with a load of 4 to 5 from other work `tar
-czf` of 131 MiB took 3.5 to 5.7 s where it took 5.5 to 7.6 s, using 6.6
s of processor time against 5.5 s. Where every processor is taken by
other work nothing is gained in time, and nothing lost: with a load of
17 to 22 on four processors 48 MB took 11.9 to 14.1 s by blocks and 11.9
to 13.0 s in one piece, the calling thread doing 1.0 s of the 4.2 s of
work. `std.png`'s `saveFile`, `tar -z` and
Nebula's writers use it. `tests/1040_flate_blocks_runtime.mlx` compresses
every length around a block's and a round's edges in each format and
reads it back with `std.flate`'s inflater (which checks the joined
Adler-32 and CRC-32), compares the small ones with `std.flate.compress`,
a stream given in odd pieces with the buffer's bytes, the output with
one worker and with all against a CRC written in the test, and ends a
stream whose sink refuses.

`std.tar` (`std/src/tar.mlx`) is tar archives (POSIX ustar): `parseHeader`
reads a 512-byte header block into a `Header` (kind, name with the prefix
joined, size, mode, link target; GNU's long-name members are told by their
kind), `writeHeader` makes one (the name split around a slash into prefix
and name when longer than 100 bytes, the checksum), and `reader`/`next`
give the regular files of an archive held in memory. projects/tar is the
program over it (`tar -czf`, `-xzf`, `-tf`, on Linux and brixOS).
`tests/431_tar_runtime.mlx` writes headers and reads them back (a short name,
a split one, a directory's slash, a link's target), compares the checksum
with tar's, refuses a name that cannot be stored, and walks an archive in
memory.

`std.crc` (`std/src/crc.mlx`) has the check values: `crc32(crc, data,
length)` (the CRC-32 of gzip, zlib, PNG and ZIP, 0 to start),
`adler32(adler, data, length)` (1 to start), `crc32Join` and `adler32Join`
(the value of two pieces put together), and `cksum(data, length)` with
`cksumUpdate` and `cksumFinish` (the CRC of POSIX cksum).

## Core: allocators

**Normative source:** `spec/04-stdlib/mem.xml`
**Implementation:** `std/bootstrap/allocator.mlx`, `page_allocator.mlx`,
`tinypage_allocator.mlx`, `arena_allocator.mlx`,
`fixed_buffer_allocator.mlx`, `general_purpose_allocator.mlx`,
`debug_allocator.mlx`, `mem.mlx`; `std/src/leaks.mlx`
**Source tests:** `120_bootstrap_mem_runtime.mlx`,
`131_bootstrap_allocator_runtime.mlx`, `132_page_allocator_runtime.mlx`,
`137_bootstrap_arena_allocators_runtime.mlx`,
`296_general_purpose_allocator_runtime.mlx`,
`314_debug_allocator_runtime.mlx`, `315_tinypage_runtime.mlx`
(`tests/run_debug_allocator.sh`),
`775_page_allocator_alignment_runtime.mlx`,
`780_allocator_lengths_runtime.mlx` (`tests/run_std_modules.sh`)

`spec/04-stdlib/mem.xml` specifies an `Allocator` with `alloc`/`resize`/`free`
operations, four allocator kinds (`PageAllocator`, `ArenaAllocator`,
`FixedBufferAllocator`, `GeneralPurposeAllocator`), endian helpers
(`readInt`, `writeInt`, `byteSwap`, `nativeToLittle`/`nativeToBig`/
`littleToNative`/`bigToNative`), and memory ops (`copy`, `copyBackwards`,
`set`, `zero`, `eql`).

The bootstrap implementation matches the allocator contract exactly. The
interface is a struct of function-pointer fields plus an opaque context
pointer (function values are ordinary indirect-callable values in Mlx), as
Zig's `Allocator` with its vtable flattened into the struct:

```mlx
pub const AllocFn = fn(context: *anyopaque, length: usize, alignment: usize) -> ?[*]u8
pub const ResizeFn = fn(context: *anyopaque, memory: [*]u8, length: usize, alignment: usize, new_length: usize) -> bool
pub const RemapFn = fn(context: *anyopaque, memory: [*]u8, length: usize, alignment: usize, new_length: usize) -> ?[*]u8
pub const FreeFn = fn(context: *anyopaque, memory: [*]u8, length: usize, alignment: usize) -> void

pub const Allocator = struct {
    context: *anyopaque
    allocFn: AllocFn
    resizeFn: ResizeFn
    remapFn: RemapFn
    freeFn: FreeFn
    ...
}
```

(`std/bootstrap/allocator.mlx`)

All four spec'd allocators are implemented: `page_allocator.mlx` (backed
directly by `mmap`/`munmap` via `std.os.linux`, small blocks on tiny
pages, below; an alignment above a page is met by mapping more and giving
the rest back), `arena_allocator.mlx`
(bump-allocates out of one page-allocated block, with `reset`/`deinit`;
as Zig's, its last block grows and shrinks in place, so a list growing at
the arena's end is not copied and what it gives back is used again),
`fixed_buffer_allocator.mlx` (bump-allocates over a caller-owned buffer,
with `reset`), and `general_purpose_allocator.mlx`, the heap for blocks of
any size freed in any order, for every thread of a process at once. Each
refuses (null) a length that no address space holds, however it would
wrap with the alignment:

```mlx
var heap = std.general_purpose_allocator.init(std.page_allocator.init())
const allocator = std.general_purpose_allocator.interface(&heap)
const block = allocator.alloc(100, 8).?
allocator.free(block, 100, 8)
std.general_purpose_allocator.deinit(&heap)   // gives the slabs back
```

Blocks up to 32 KiB come from 22 size classes (16, 32, 48, 64, 96, ...,
32768 bytes, every one a multiple of 16), carved out of 256 KiB slabs from
the child allocator and kept on a free list per class when freed; a
power-of-two class in a page-aligned slab meets alignments above 16 up to a
page. Larger blocks are page mappings of their own (one aligned beyond a
page carries a header naming its mapping). Since the interface hands the
length and alignment back on `free`, no block needs a header; `resize`
succeeds in place while the new length stays in the block's class (or the
large block's pages). One lock, a futex word taken with `@cmpxchgWeak` and
slept on through the kernel when contended, covers the lists.
`liveBytes`, `slabCount` and `largeCount` report the heap's state;
`blockSize(length, alignment)` the class a block occupies.
`296_general_purpose_allocator_runtime.mlx` exercises every class, the
alignments, resizing, deinit and four threads allocating and freeing
through one heap. mlxlibc's `malloc`/`free`/`realloc` sit on it.

### The program's heap: `std.heap`

**Implementation:** `std/src/heap.mlx`
**Source tests:** `390_heap_runtime.mlx`, `929_heap_trim_runtime.mlx`
(`tests/run_std_modules.sh`)

A program takes its memory from one heap, `std.heap.allocator()`: a
`general_purpose_allocator` over the page allocator, made on first use,
and passed to what needs memory. `std.page_allocator.init()` is for
mappings and the backing of other allocators only (`mlx-codemap
workarounds` says where it is used otherwise; `rewrite pages` converts
such a site).

```mlx
const allocator = std.heap.allocator()
var names = std.StringHashMap(u32).init(allocator)
const block = allocator.alloc(100, 8).?   // zeroed, as the page allocator's blocks are
allocator.free(block, 100, 8)
```

There is one heap for the process, not one per image: its state lives
in the tiny-page region's header page (`std.tinypage_allocator.shared()`,
from `SHARED_AT` on), which the program and every shared object and
plugin it loads find at the same address, so a block taken in one image
is freed in another; where the region cannot be had, each image has a
heap of its own. Blocks come zeroed, as the page allocator's do (a block
the free list gives back again is cleared, and what a resize adds).
Under `MLX_LEAK_CHECK`, `std.leaks` puts the debug allocator over the
heap (`std.heap.watch`): `allocator()` hands it out from then on, every
block is seen with the functions that asked for it and the size class
it took (`general_purpose_allocator.footprint`), and the heap's slabs,
taken through `std.page_allocator.backing()`, are not blocks of the
program's. `liveBytes`, `slabCount`, `largeCount`, `owns(address)` and
`footprint(address, length, alignment)` report its state; `deinit()`
gives the slabs back where a program ends on purpose.

The heap keeps what it once took: a slab stays when its last block is
freed, and in a program with threads the last large mappings do. A
program that let go of much at once and will not soon take it again (a
browser's page that closed) calls `std.heap.trim()`: the slabs with no
block out, the kept mappings and the pages of free blocks of 8 KiB and
more go back to the system, and it says how many bytes. It walks the free
blocks, some 20 ns each, a size class at a time under the lock; other
threads allocate between two. `929_heap_trim_runtime.mlx` holds that what
is out stays as it is, with three threads at work meanwhile. The page allocator
maps a block of `RESERVE_FROM` (256 MiB) and more with `MAP_NORESERVE`,
so an arena's reservation of gigabytes costs the pages it touches (that
is how mlx-cc's 8 GiB arena is a `std.arena_allocator` over it).

Measured with four threads each allocating and freeing 200 000 blocks of
random sizes, the heap takes 288 ms where the page allocator (tiny
pages with their lock, `mmap` for the rest) takes 2053 ms for blocks up
to 2000 bytes, and 5238 ms against 10 636 ms for blocks up to 60 000
bytes ([docs/internals/allocators-and-containers.md](../internals/allocators-and-containers.md)).

### Leak checks: `std.debug_allocator` and `std.leaks`

`std.debug_allocator` is Zig's `DebugAllocator` (the `GeneralPurposeAllocator`
of older Zig with its safety checks): it wraps any allocator and keeps each
block it hands out with the functions that asked for it (12 return
addresses along the frame pointers every Mlx function keeps). What goes
wrong is said on stderr with where it happened:

- a **leak**: a block not freed by `deinit` (or `report`), the blocks of one
  place said once with their count and bytes, the largest places first;
- a **double free**: with where the block was allocated, first freed and
  freed again; the second free is not passed on;
- an **invalid free**: an address it never handed out (not passed on);
- a **wrong size**: a block freed with another length or alignment than it
  was allocated with (freed with the right ones).

Freed memory is overwritten with `0xAA` first (as Zig's `undefined`), so a
block used after it went shows; the last 4096 frees are remembered to tell
a double free from an invalid one. Its own tables are mappings of their
own, one futex lock covers them.

```mlx
var checked: std.debug_allocator.DebugAllocator = undefined
std.debug_allocator.init(&checked, std.page_allocator.init())
checked.describe = crash.describeReturn       // names: path:line:function
const allocator = std.debug_allocator.interface(&checked)
...
const leaked = std.debug_allocator.deinit(&checked)   // 0: none (Zig's .ok)
```

```
polaris[4211]: leak: 3 blocks, 12288 bytes
  allocated at projects/desktop/files/icons.mlx:88:load+0x4c at projects/desktop/files/icons.mlx:91
  from projects/desktop/files/main.mlx:310:redraw+0x2f3 at projects/desktop/files/main.mlx:322
polaris[4211]: 3 blocks leaked (12288 bytes) from 1 place; 940 allocations, 937 frees, 2097152 bytes out at most
```

Most programs take `std.page_allocator.init()` wherever they need memory
instead of passing one allocator around. `watchPages(state)` has the page
allocator tell a debug allocator every block it maps and unmaps (through
two function pointers, so the compiler, which takes its pages there too,
does not depend on it); the pages stay what they were, fresh zeroed
mappings, and frees of pages mapped before the watch go through unsaid.
`std.leaks` does that for a whole program when `MLX_LEAK_CHECK` is set:

```mlx
const watched = leaks.watch()   // first thing, or right before the loop
leaks.mark()                    // what came before is the program's to keep
...the loop...
defer leaks.finish()            // the blocks the loop kept, and the arena
```

It is part of the runtime: `std.crash.install()`, which every program
calls first, calls `leaks.watch()`, so with `MLX_LEAK_CHECK` set any
program is watched from its start (`tests/support/leaks_program.mlx`, in
`tests/run_debug_allocator.sh`). `MLX_LEAK_CHECK=1` reports on stderr,
`MLX_LEAK_CHECK=/a/path` appends to
that file (each line names the program and its process), `0` or nothing
watches nothing. While a watched program runs, its memory is written
about once a second (from the main thread, as blocks come and go, at
each mark and report, and at the end or a crash) as its backup file,
`PID-SECONDS.memory` (below, Backup files; the readers read the files of
before too, `$XDG_RUNTIME_DIR/mlx/memory/PROGRAM-PID.memory`):
the totals, how full the tiny pages are, each place with its functions
(as crashes name them), each block (address, bytes, place, since the mark
or kept, what it takes in pages) and the program's mappings; with a GPU
context open also the GPU's memory: the device, its heaps and memory
types, and each block of device memory `std.gpu` allocated with the bytes
asked, the bytes the device took and its place (the functions that asked,
`std.gpu`'s own left out). Every buffer is an allocation of its own, so
what the GPU's memory wastes is what the device rounds up, and many small
allocations against its limit. A loop calls `leaks.tick()` each turn (the
panels of `std.ui.wayland.panel` do) for a snapshot when only the GPU's
memory changed. `mlx-codemap memory [PROGRAM]` and Memory under Findings in MLX
Observatory read it: what the page blocks waste by size class, the holes
between them and how scattered they are, what the GPU holds by heap and
size class, and the places that hold the most or grow.

A program of several images (the program, the C library, plugins) has a
copy of std in each: the first that starts the watch leads, the others
send their pages to it, and there is one table and one file. A C or C++
program on mlxlibc is watched the same way: with `MLX_LEAK_CHECK` set,
`malloc` and `operator new` take their blocks from the watched heap, and
`mmap` notes each anonymous mapping by the functions that asked
(`leaks.noteMapped`, `noteUnmapped`; mapping lines). What is neither a
block nor such a mapping says what it is itself:

```mlx
leaks.note("frames of a film", in_use, reserved, leaks.OWN)     // pages of its own
leaks.note("live objects", in_use, capacity, leaks.INSIDE)      // a view of memory counted already
leaks.noteChange("tiles", more, less, leaks.OWN)                // counted as it goes
```

(from C: `mlx_memory_note`, `mlx_memory_change`, `mlx_memory_watched`,
`mlx_memory_mark`, and `mlx_memory_snapshot`, which writes the file now
and gives its path, for a copy to compare a later moment with.) The file
has a purpose line for each, the leak check's own tables and the heap's
free room among them, and the resident size of each of the system's
mappings, so that a reader adds the named parts up against what is in
memory and says the rest as not explained. It holds 32768 places; from
1024 on a function stands as `@ADDRESS` with one name line for each
address, and a cut line says what found no room (places, block lines
beyond 65536, names, mappings beyond 8192). A snapshot of a large
program takes a while (0.4 s for a browser with a hundred thousand
blocks): the next one comes after five times as long, between 1 and 15
seconds, and a took line says what the one before took.
`mlx-codemap memory PROGRAM` (or a `.memory` file) prints the account,
the areas (the places grouped by the first function that says what the
memory is for: an allocator's and a container's frames are passed over)
and the largest places, C++ names as they are written; `since FILE`
compares with a copy kept earlier, `area TEXT` shows one area's places, a
number that many (`tools/check_leaks_cpp.sh`: a C++ program with leaks
through malloc, new, an allocator of its own and mmap).

The report also says when the compiler's value arena
grew by more than 64 KiB since the mark: a loop whose turns do not give
their values back (`std.turns`) grows a program as a leak would (a loop on
`std.turns` is not said). A block a program keeps on purpose until it
ends, a cache's or state it replaces as it changes, is left out of the
reports with `leaks.keep(memory)` (`std.debug_allocator.keep`): the
symbols of the top bar and its popups, a terminal's grids. The
loops of `std.ui.wayland.panel` (the dock, launcher, top bar, files,
settings, terminal, notifications, the Observatory), the compositor,
synapse, resonance, nexus, mlx-console and ignition call these.
The compositor's modules are images of their own with their own page
allocator, and are not watched.

#### Live observation: `std.live` and `std.live_read`

`std.live` gives a program a live segment: one shared memory object
(memfd on Linux, a memory object on brixOS; `live_os.mlx` and
`live_os.brixos.mlx`) that a watcher maps to see the program as it runs.
`live.create(program)` makes it once per process (a branch, whose pid is
not the header's, lets its parent's go and makes its own);
`live.address()`, `live.size()` and `live.descriptor()` (the memfd, moved
to a descriptor of 512 or more out of the program's low ones, or the
handle; -1 without one) are what a watcher is given. The program writes
frames (`putFrame`), samples of its main thread (`putSample`, safe in a
signal handler), allocations and frees (`putAllocation`), std.leaks'
snapshot text (`putSnapshot`, into the older of two buffers) and the
names of return addresses (`putName`, `named`); it reads what the watcher
wants recorded with `live.wanted()` (`FRAMES`, `PROFILE`, `MEMORY`) and
says its state with `setState` (`RUNNING`, `ENDED`, `CRASHED`). Without a
segment each of these is nothing. Pages nobody wrote take no memory, so
the segment's 26 MiB cost one mapping until something is recorded.

`std.live_bus` (`live_bus.mlx`, `live_bus.brixos.mlx`; no std root, so
it is in the compiler's closure) registers the segment with synapse's
`org.mlx.Live`, at `std.live`'s first look after the segment is made
(after a second alive; at once for a program a flag started with the
segment, `MLX_FRAMES`, `MLX_LEAK_CHECK` or `MLX_PROFILE=1`, however short
it runs): one non-blocking connect and one write of the preamble, Hello
and `Register(h segment, s program, u pid)`, the connection kept for the
program's life. The name sent is the program's cut to a D-Bus string
(well-formed UTF-8 without a NUL, 255 bytes at most, cut on a
character's boundary); a program whose name has nothing of one never
registers. Nothing is waited for: the bus's answer is read by the look
its signal brings (a look never blocks on the bus), and the program is
registered (`registered()`) at the Register's reply, not at the bus's
preamble, which comes before a refusal too; a bus that sends neither
reply nor error (a synapse from before that reply) counts as having
taken it once 1 s of std.live's clock passed after its preamble with the
connection open (`live_bus_message.ACCEPT_WAIT_NS`; a look is asked for
then). No bus: a try each
10 s, and only while no bus answers (registered, it tries no more until
the bus ends the registration); one check point in 64 reading the clock
meanwhile, and each one when they come more than 10 ms apart. A full bus
(its preamble of version `BUSY`, `std.ipc_wire`), or a Register refused
for now (`org.mlx.Live.Error.Busy`, or the connection ended without a
word): tried again after 10 s, then a wait that doubles each time, up to
5 minutes. Refused for good (`org.mlx.Live.Error.Refused`), a bus that
answers with anything else but `MLXI`, or one that closes after the write
and before a byte three tries in a row: never tried again (`refuse()`
does that for synapse itself: no handler for 37 set, no `user` event
claimed, no connect). A registration the bus ends after it had lasted
10 s (a bus restart) is made again at once. On Linux the connection
raises SIGRTMIN+3 on the main thread when the bus writes to it or closes
it (`F_SETSIG` and `F_SETOWN_EX`, then `O_ASYNC`; SIGIO, which the kernel
raises when it cannot queue 37, ignored when it was the default, and put
back to the default for a program it executes, unless the program chose
SIGIO's disposition itself since: `process.execute`, `std.spawn`, and
every other exec of ours, the compiler driver's, mlx-cc's, mlx-profile's,
std.build's and mlxlibc's `execve`, `execvp`, `fexecve`, `system` and
`popen`; mlxlibc's `sigaction` and `signal` count as the program's
choice, and an exec that fails puts back only what it changed, so a C
program's own handler stays: `tests/support/live_sigio.c`, check 20 of
`tools/check_live_bus.sh`; on brixOS mlxlibc's exec changes no signal,
`compiler/libc/exec_state.brixos.mlx`), which is how synapse wakes the program and how a bus
restart makes it register again; a program with a handler of its own for
37 is left alone and never registers. A wake that comes while the look
is held (another thread's, or a toggle's check point inside the look) is
kept and looked for once the look is let go. A forked child looks at its
next check point and registers itself on a connection of its own (the
fork's hook, `host.onForked`, tells it even without the page a child sees
zeroed). On brixOS the bus's answer is read at each look for the first
2 s of a try, so `registered()` is true within a look of it. On brixOS
the wake is a `user` event. Waits a wake cuts short
run a check point first (`host.onInterrupted`: Linux's epoll, poll and
sleep; brixOS's sleep, stream transfers and std.wayland's transport's
waits). The segment is a memfd sealed at its size (`F_SEAL_SHRINK`,
`F_SEAL_GROW`, `F_SEAL_SEAL`), and only a sealed one is mapped by a
watcher (`live_read.map`) or taken by synapse: nobody holding the
descriptor can shrink it under another's mapping. `std.ipc_wire` is the
framing it writes with; `std.live_bus_message` (`live_bus_message.mlx`)
what both files share: the bus's path, the messages, `sendable`, the
backoff (`longer`) and what an answer says (`verdict`, `take`), which
`tests/544_live_bus_message_runtime.mlx` checks; `tests/run_live.sh` the
rest with `tests/support/fake_bus.mlx`.

`std.live_read` is the watcher's side: `map(descriptor, writable)` maps
a program's segment from what names it (its memfd's descriptor, handed
over or opened as `/proc/PID/fd/N`; its memory object's handle on brixOS:
`live_os.mapExisting`), read-only or writable for the control word and
the heartbeat, and `unmap` lets it go; `attach(&reader, base, size)`
checks the magic and the version; `nextFrame`, `nextSample` and
`nextAllocation` give the entries since the reader last looked;
`snapshot` the newest complete memory snapshot, `nameOf` a return
address's name; `setWanted` sets the control word, `heartbeat` bumps the
watcher's heartbeat, `state`, `pid` and `program` read the header.

The layout (little-endian 8-byte words; the offsets are `std.live`'s
constants, which `std.live_read` shares):

| Part | At | Contents |
| --- | --- | --- |
| header | 0 | magic `MLXL` (0x4C584C4D), version 1, pid, start (seconds since the epoch), state, control, heartbeat, the name's length; the program's name (64 bytes, at 64); the heads of the frame, sample and allocation rings (at 128, 136, 144), the names' text used (152) |
| frames | 256 | 7200 × 32 bytes (a minute at 120 Hz): sequence, number, start ns, CPU ns \| GPU ns << 32 (each held to 32 bits) |
| samples | `SAMPLES_AT` | 2000 × 288 bytes (10 s at 200 Hz): sequence, time ns, frame, depth, 32 return addresses |
| allocations | `ALLOCATIONS_AT` | 65536 × 40 bytes: sequence, time ns, frame, place, bytes \| freed << 63 |
| snapshots | `SNAPSHOTS_AT` | two buffers: a page with the sequence and length, then std.leaks' `BUFFERS_SIZE` bytes of text |
| names | `NAMES_AT` | 16384 addresses, 16384 values (offset << 16 \| length), 1 MiB of text |

A ring's head counts the entries ever claimed. A writer claims one by
adding to the head, clears its sequence word, writes its fields and then
its sequence (the index + 1) with a release store. A reader takes the
entry at the index it expects only when the sequence reads index + 1
before and after its fields, so it never returns a torn entry; when the
writer lapped it, it jumps to head − capacity, the oldest entry still
there. A snapshot is written into the buffer with the lower sequence,
cleared first and set last to one more than the other's.
`tests/run_live.sh` (`tests/support/live_program.mlx`) writes each kind,
reads it back, laps the frame ring and sets the control word.

Backup files. While anything is watched (a watcher's bit) or a flag asks
(`MLX_FRAMES`, `MLX_LEAK_CHECK`, `MLX_PROFILE=1`; `std.crash.install`
reads them, with `MLX_LIVE_TEST_CLOCK`, in one read of the environment,
`diagnostics.readStartFlags`, and with one the segment is made at once,
so the whole run is recorded; without, after a second alive), the
program writes what it records, about once a second and at its end and
its crash, to
`$XDG_STATE_HOME/mlx/live/PROGRAM/PID-SECONDS.frames`, `.memory` and
`.profile` (`$HOME/.local/state/mlx/live/...` without it), each in its
own format: the frames' and std.leaks' snapshot's above, a profile as
mlx-profile writes it. `diagnostics.liveDirectory(path, program)` is a
program's directory, `diagnostics.liveFile(path, extension)` this
process's file (SECONDS: when it asked for its first; a forked child has
files of its own), `diagnostics.pruneRuns(program, keep)` deletes the
runs but the newest `keep`: a process's first file keeps the last 10
(`LIVE_RUNS`). The profile is `std.live_profile`'s: at each look of
std.live's it counts the samples named since the last, per function
(path:line:function) in it and with what it called, from the run's
start (at most 4096 functions; the ring's 10 s are not the limit), and
rewrites the file each second of the live clock (written beside it,
renamed into place). `live.onFlush(writer)` (in `unsafe`: no check follows the writer to
the thread that is told) gives a writer of these files
(the frames', the memory's, the profile's); `live.end()` (a panel's
`framesFlush`, `leaks.finish()` at a service's or a loop's end, and,
after `main` returns, `mlxProgramEnds`, which the program's start calls
when the program has std.live) has each write now and says the state
`ENDED` (a program that goes on after a `finish` is `RUNNING` again at
its next look); a path longer than
`diagnostics.LIVE_PATH` (2000 bytes) has no file; std.crash's
handler, after its report, has them write what they have without an
allocation or a lock waited for (the memory only when no thread holds a
lock its snapshot takes; else its last, at most a second old, stays).
`mlx-codemap frames`, `memory` and `hot` (without `$MLX_PROFILES`) read
these directories beside the ones of before.

#### Tiny pages: `std.tinypage_allocator`

Most programs take `std.page_allocator.init()` for every block, and a
mapping of its own for a block of 40 bytes takes a page of 4 KiB: 99% of
it wasted, and a mapping more for the kernel to keep. So the page
allocator puts every block of up to 2 KiB (`LIMIT`) on tiny pages: a page
is split into 64 tiny pages of 64 bytes, and a block takes a run of them
in one page, the first run that fits. A small block so squeezes in where
one went before, between the blocks still there, and gives its tiny
pages back when it is freed. Two bitmaps per page say what is taken (the
tiny pages in use, and where each block starts), a byte per page its
longest free run and one per 64 pages theirs, so a search skips full
pages without looking at their bits. A free needs no length: one freed
with a wrong length still frees the block it names, and one freed twice
is seen and left be. Blocks come zeroed, as fresh pages do; alignments
up to 2 KiB are honoured, larger blocks and page alignments get whole
pages as before.

The pages lie in one region at a fixed address (`BASE`,
0x200000000000), reserved with `MAP_FIXED_NOREPLACE` and made writable a
megabyte at a time, which every image of a process shares: the program,
its shared objects and plugins. The first that needs the region maps it,
the others find it there (a header with a magic word and a futex lock),
so a block taken in one image can be freed in another, and whether an
address is a tiny block is a range check. When the region cannot be had
(a kernel without `MAP_FIXED_NOREPLACE`, a small address space) every
block gets whole pages. Empty pages keep their memory while there are
few (64); past that, an emptied page's memory goes back to the kernel
(`MADV_DONTNEED`).

```mlx
const pages = std.page_allocator.init()
const name = pages.alloc(40, 8).?      // 64 bytes of a shared page
pages.free(name, 40, 8)                // the run is free for the next one
var usage: std.tinypage_allocator.Usage = undefined
std.tinypage_allocator.usage(&usage)   // pages, blocks, bytes, empty pages
```

`std.page_allocator.footprint(address, length)` says what a block takes
from the address space: its tiny pages or its whole pages. The debug
allocator's watch still sees every block, and std.leaks' snapshots give
each block its footprint and say how full the tiny pages are (Memory in
MLX Observatory draws them as a strip of pages, each filled as far as it
is taken). In MLX Observatory reading this repository, the blocks below
4 KiB took 24 KiB of pages instead of 84 KiB (10% wasted instead of
74%), those below 256 bytes 640 bytes instead of 20 KiB.
`315_tinypage_runtime.mlx` takes and frees blocks of every size,
squeezes one into a freed run between two others, frees with a wrong
length and twice, and has four threads take and free at once.

A runtime fixture exercises fixed-buffer alignment/reset and arena
alignment/reset/deinit together:

```mlx
var fixed_state = bootstrap.fixed_buffer_allocator.init(@ptrCast([*]u8, storage[0..16]), 16)
const fixed = bootstrap.fixed_buffer_allocator.interface(&fixed_state)
const first = fixed.alloc(3, 1).?
const second = fixed.alloc(8, 8).?
if @intFromPtr(second) % 8 != 0 { return 1 }
...
const pages = bootstrap.page_allocator.init()
var arena = bootstrap.arena_allocator.init(pages, 4096)
const arena_interface = bootstrap.arena_allocator.interface(&arena)
```

(`tests/137_bootstrap_arena_allocators_runtime.mlx`)

`std/bootstrap/mem.mlx` implements the raw memory ops (`copy`,
`copyBackwards`, `set`, `zero`, `eql`, all over `[*]u8`/length pairs, 8-byte
unrolled) plus little- and big-endian read/write helpers specialized to
16/32/64 bits (`readU16Little`, `readU32Little`, `readU64Little`,
`writeU16Little`/`writeU32Little`/`writeU64Little`, and the network-order
`readU16Big`/`readU32Big`/`readU64Big`, `writeU16Big`/`writeU32Big`/
`writeU64Big`). This covers the `MemoryOps` half of `mem.xml` but is
narrower than its `EndianHelpers` surface: there is no generic
`readInt`/`writeInt`, `byteSwap`, or
`nativeToLittle`/`nativeToBig`/`littleToNative`/`bigToNative` — only the
concrete read/write pairs above. `132_page_allocator_runtime.mlx`
and `131_bootstrap_allocator_runtime.mlx` exercise the page allocator and a
custom `fakeAlloc` plugged into the `Allocator` interface directly;
`120_bootstrap_mem_runtime.mlx` exercises `copy`/`set`/`eql` over fixed byte
arrays.

## Collections

**Normative source:** none specific (collections are not separately named in
`spec/04-stdlib/`; they underlie the modules `std.xml` lists)
**Implementation:** `std/bootstrap/array_list.mlx`, `vector.mlx`,
`hash_map.mlx`, `string.mlx`
**Source tests:** `133_bootstrap_collections_elf_runtime.mlx`,
`138_bootstrap_core_runtime.mlx`, `143_bootstrap_vector_runtime.mlx`

Per `std/bootstrap/README.md`, these are "deliberately concrete bootstrap
specializations" the self-hosted compiler needs immediately — a growing byte
list, a type-erased growing record vector, and a `String -> usize` hash map —
rather than a generic `ArrayList(T)`, which awaits Mlx1's own comptime
pipeline.

`ArrayList` is a growing `u8` buffer (source/output buffers) with both a
pointer-based in-place API (`appendAt`, `initAt`) and a value-returning API
(`append`, `resize`, `appendSlice`, `pop`, `clear`):

```mlx
pub const ArrayList = struct {
    items: [*]u8
    length: usize
    capacity: usize
    allocatorContext: usize
    allocFn: AllocFn
    resizeFn: ResizeFn
    freeFn: FreeFn

    pub fn init(allocator: Allocator, initial_capacity: usize) -> Self { ... }
    pub fn append(list: Self, value: u8) -> Self { ... }
    pub inline fn asSlice(list: Self) -> []const u8 { ... }
}
```

(`std/bootstrap/array_list.mlx`)

`Vector` is the type-erased analogue used for Mlx1 token/AST records: it
tracks `elementSize`/`elementAlignment` and copies raw bytes in/out via
`[*]const u8`/`[*]u8` (`std/bootstrap/vector.mlx`). `143_bootstrap_vector_runtime.mlx`
instantiates it over a `Record` struct with `kind`/`flags` fields to show a
non-`u8` element type working through the byte-copying interface.

`HashMap` is open-addressing (linear probing) over parallel arrays of
hashes/key-pointers/key-lengths/values/occupied flags, doubling (`grow`) once
load exceeds 50%:

```mlx
pub fn put(map: HashMap, key: String, value: usize) -> HashMap {
    var result = map
    if result.length * 2 >= result.capacity { result = grow(result) }
    const hash_value = strings.hash(key)
    var index = hash_value % result.capacity
    while result.occupied[index] != 0 { ... }
    ...
}
```

(`std/bootstrap/hash_map.mlx`)

`get` returns a native multiple return `(bool, usize)` for found/value, e.g.
`const lookup = bootstrap.hash_map.get(map, right); if !lookup.0 { return 8 }`
(`tests/133_bootstrap_collections_elf_runtime.mlx`), which also round-trips a
`put`/`get` pair, checks the hash bucket layout directly, and chains into
`bootstrap.fmt.unsignedDecimal` and `bootstrap.elf.writeExecutableHeaders` to
show allocator-backed collections feeding the compiler's own ELF emission.
`138_bootstrap_core_runtime.mlx` is a broader smoke test over the same
`ArrayList`/allocator combination.

`string.mlx` provides a borrowed `String { pointer: [*]const u8, length:
usize }` with `eql`, `startsWith`, `endsWith`, `slice`, `compare`
(lexicographic), and `hash` (FNV-1a, seen above) — the key type `HashMap` is
specialized over.

### Generic containers: `std.HashMap`, `std.AutoHashMap`, `std.StringHashMap`, `std.AutoHashSet`, `std.ArrayList`

**Implementation:** `std/src/containers/hash_map.mlx`,
`std/src/containers/array_list.mlx`
**Source tests:** `387_hash_map_runtime.mlx`, `388_array_list_runtime.mlx`,
`389_hash_set_runtime.mlx`, `770_array_list_capacity_runtime.mlx`,
`771_hash_map_capacity_runtime.mlx`,
`777_zero_sized_elements_runtime.mlx`,
`779_array_list_owned_slice_runtime.mlx` (run by `tests/run_std_modules.sh`)

The containers of the standard library, generic over their key, value and
element types, in an allocator's memory, and freed by the language's drop
where they go out of scope: each is a `@noncopy(struct)` with `fn
deinit(self: *Self) -> void` ([Ownership](../guide/06-ownership.md)). The
bootstrap specializations above stay for the self-hosted compiler and
`std/bootstrap`, which the bootstrap compiler must build.

```mlx
const allocator = std.heap.allocator()
var names = std.StringHashMap(u32).init(allocator)
_ = names.put("one", 1)
const one = names.get("one")                      // ?u32
var entries = names.iterator()
while true {
    const entry = entries.next()                  // ?Entry: key and value by pointer
    if entry == null { break }
    entry.?.value.* += 1
}
var words = std.ArrayList([]const u8).init(allocator)
_ = words.append("one")
for word in words.items() { ... }
// names.deinit() and words.deinit() run where they go out of scope
```

`HashMap(K, V, Context)` is open addressing with linear probing over a
power-of-two number of slots: a metadata byte per slot (empty, tombstone,
or the hash's top seven bits with the high bit set, so that most keys
that do not match are told apart without touching the key), the keys
and the values in arrays of their own, growth by doubling and rehashing
at four fifths load (a table that is mostly tombstones is rehashed at the
same size). The `Context` is a type with `hash(self, key) -> u64` and
`eql(self, a, b) -> bool`: `std.hash.StringContext` for `[]const u8`,
`AutoContext(K)` (hash and equality derived from `K` by `std.hash`), or
the caller's own, carried as an instance when it has state
(`initContext`; a map over keys that are indexes into a table of the
caller's, as a code index keeps). `AutoHashMap(K, V)` and
`StringHashMap(V)` are `HashMap` over those contexts; `AutoHashSet(K)` is
an `AutoHashMap(K, Nothing)` with `insert`, `contains`, `remove`,
`count` and an iterator over the keys.

| `HashMap` | |
|---|---|
| `init(allocator)`, `initContext(allocator, context)`, `deinit` | the map's memory given back by `deinit`, or by the drop |
| `put(key, value) -> bool`, `putNoClobber(key, value) -> bool` | false without memory (`putNoClobber`: or with the key there) |
| `get(key) -> ?V`, `getPtr(key) -> ?*V`, `contains(key)` | |
| `getOrPut(key) -> (bool, ?*V)` | whether it was found, and the value's pointer (undefined when made; null without memory) |
| `remove(key) -> bool`, `fetchRemove(key) -> ?V` | |
| `count()`, `capacity()`, `ensureTotalCapacity(n) -> bool` | `capacity`: entries before the next rehash |
| `clearRetainingCapacity()`, `clearAndFree()`, `clone() -> ?Self` | |
| `iterator()`, `keyIterator()`, `valueIterator()` | `next()` answers `?Entry` (`key: *K, value: *V`), `?*K`, `?*V` |

| `ArrayList(T)` | |
|---|---|
| `init(allocator)`, `initCapacity(allocator, n)`, `fromOwnedSlice(allocator, slice)`, `deinit` | |
| `items() -> []T`, `count()`, `last() -> ?T` | the slice is valid until the list grows |
| `append(value)`, `appendSlice(values)`, `appendNTimes(value, n)`, `insert(index, value)` | false without memory |
| `orderedRemove(index) -> T`, `swapRemove(index) -> T`, `pop() -> ?T` | |
| `ensureTotalCapacity(n)`, `ensureUnusedCapacity(n)`, `resize(n)` | grown by half and a little more; `resize` leaves new elements undefined |
| `clearRetainingCapacity()`, `clearAndFree()`, `toOwnedSlice() -> ?[]T` | `toOwnedSlice`: the block at its size, the list's no more (null, and the list as it was, without memory to cut it) |

Out of memory is answered (false, null), not trapped, and at once for a
count no memory holds (`appendNTimes(value, n)` with an `n` near 2^64,
read from a file: false, the list as it was; tests 770 and 771).
Elements, keys and values of a type of no size (`struct {}`) are counted
and take no memory. Tests 387 to 389 put and take 100 000 entries each
under `MLX_LEAK_CHECK` and show every block given back
(`tests/run_std_modules.sh`).

## Hashing (`std.hash`)

**Implementation:** `std/src/hash.mlx`
**Source tests:** `386_hash_runtime.mlx`,
`772_hash_float_keys_runtime.mlx` (`tests/run_std_modules.sh`),
`391_hash_aggregates_runtime.mlx`

```mlx
const hash = @import("std.hash")
const h = hash.wyhash("message digest", 3)        // 0x786d1f1df3801df4
const w = hash.hashWord(42)
const both = hash.combine(hash.combine(0, hash.hashWord(1)), hash.hashWord(2))
const p = hash.autoHash(Point, Point.{ .x = 1, .y = -2 })
const same = hash.autoEql([]const u8, copied, "abc")
```

`wyhash(bytes, seed)` is wyhash, final version 4.3, with its default
secret, checked against the values the reference's `test_vector.cpp`
prints; `hashBytes` is it with seed 0, `hashWord` hashes one 64-bit
word, and `combine(seed, hash)` folds a hash into a running one, in
order. `autoHash(T, value)` and `autoEql(T, a, b)` derive a hash and an
equality from the type by reflection: integers (masked to their width and
sign-extended, so a value hashes alike at every width), bools, enums,
floats by their bits (0.0 and -0.0 are two keys, a NaN is equal to
itself), pointers by address, optionals (null apart from any value), slices and arrays (plain elements as bytes in one wyhash
call, others element by element), structs and tuples field by field.
`StringContext` is the context `std.StringHashMap` takes;
`AutoContext(K)` is in `std/src/containers/hash_map.mlx` until the
compiler takes a struct type in a function body. The arithmetic is
wrapping throughout (`*%`, `+%`, `<<%`); the 64 x 64 -> 128 multiply is
done in 32-bit halves.

## Filesystem & process

**Normative source:** `spec/04-stdlib/fs.xml`
**Implementation:** `std/bootstrap/fs.mlx`, `process.mlx`,
`os/linux/process.mlx`
**Source tests:** `134_bootstrap_fs_runtime.mlx`,
`142_bootstrap_process_arguments_runtime.mlx`,
`204_process_environment_runtime.mlx`, `205_bootstrap_fs_status_runtime.mlx`,
`139_bootstrap_elf_file_runtime.mlx`, `277_fs_entries_runtime.mlx`,
`353_fs_whole_files_runtime.mlx` (run by `tests/run_std_modules.sh`)

`fs.xml` names a portable filesystem API (`open create read write seek stat
iterateDirectory makeDir delete rename`) "over std.os/std.posix backends,"
with paths treated as byte strings at the OS boundary and directory
iteration/owned-path helpers using explicit allocators. `std/bootstrap/fs.mlx`
implements the Linux-syscall-backed core of this directly (not yet the
portable `std.fs` facade split by backend): `open`/`openAt`, `close`,
`read`/`pread`/`readToEnd`/`readToEndAlloc`, `write`/`pwrite`/`writeAll`/
`writeAllBytes`, `seek`, `status`/`statusAt`/`fileStatus`/`extendedStatus`
(`stat`/`statx`), `getWorkingDirectory`/`changeDirectory`, `delete`/
`deleteAt`, `rename`/`renameWithFlags`, `makeDir`/`removeDir`, `chmod`,
`changeOwner`, `hardLink`/`symbolicLink`/`readLink`, `makePipe`/`splice`,
`mapFile`/`unmapFile`/`releaseMapped` (a file read where it lies; the pages
of a part done with given back), `lock` (the file for one program alone
until it closes it or ends, not waited for: `flock`; `LOCKED` when another
one has it, an errno on brixOS, whose files take none) and `sync*`. `readDirectory` (`getdents64`)
is the raw primitive; `entries` and `nextEntry` iterate a directory through
a buffer the caller gives (`Entries`, each `Entry` a borrowed name, its
`ENTRY_*` kind and inode, `failed` set when a read or a record goes wrong),
and `isDotName` tells `.` and `..` apart
(`tests/277_fs_entries_runtime.mlx`):

```mlx
var reader = std.fs.entries(directory, buffer, 8192)
var entry: std.fs.Entry = undefined
while std.fs.nextEntry(&reader, &entry) {
    if std.fs.isDotName(entry.name) { continue }
    ...
}
if reader.failed { ... }
```

Whole files, by path, the way a program reads a setting or a /proc value
and writes a cache (`tests/353_fs_whole_files_runtime.mlx`):
`readFile(path, into, capacity)` reads all of a file or its first
`capacity` bytes and returns how many (0 when it could not be opened;
`readFileResult` returns -1 then), `readFileAlloc(path, allocator)` reads
one of any length into an `ArrayList` (null when it could not be opened),
`writeFile(path, bytes, length, mode)` writes one (made or emptied first),
and `replaceFile(path, bytes, length, mode)` writes one whole or not at
all: into `PATH.new`, made anew with `mode`, then renamed over `PATH`
(when the write or the renaming fails, `PATH.new` is removed and `PATH`
is as it was).
`makeDirectories(path, mode)` is `mkdir -p` (for a slice),
`makeParents(path, mode)` makes the folders a file goes in, `isDirectory`
follows links, and `executablePath(into, capacity)` is /proc/self/exe's
target, NUL-terminated. The desktop's settings files, the coreutils'
operands, impulse, nexus, flux, the generators under std/registry
and the compiler's own output use them.

```mlx
var line: [256]u8 = undefined
const bytes: [*]u8 = &line
const length = std.fs.readFile("/proc/sys/kernel/hostname".pointer, bytes, 256)
// `path` a slice, `c_path` the same path NUL-terminated.
if !std.fs.makeParents(path, 493) || !std.fs.replaceFile(c_path, text.pointer, text.length, 420) { ... }
```

A round-trip open/write/seek/read/close/delete over `/tmp`:

```mlx
const file = bootstrap.fs.open(path_pointer, bootstrap.fs.READ_WRITE | bootstrap.fs.CREATE | bootstrap.fs.TRUNCATE, 384)
if file.descriptor < 0 { return 1 }
if bootstrap.fs.write(file, @ptrCast([*]const u8, source[0..1]), 1) != 1 { return 2 }
if bootstrap.fs.seek(file, 0, 0) != 0 { return 3 }
...
if !bootstrap.fs.close(file) { return 7 }
if !bootstrap.fs.delete(path_pointer) { return 8 }
```

(`tests/134_bootstrap_fs_runtime.mlx`)

`205_bootstrap_fs_status_runtime.mlx` checks `std.fs.Stat`'s ABI size
(`@sizeOf(std.fs.Stat) != 144`) and calls `stat` on real paths through the
Stage-1 Extensions `std` facade rather than bootstrap directly.

Process arguments and environment are exposed as borrowed bootstrap
`String`s reconstructed from the raw `argv`/`envp` layout the Linux ABI hands
`main`:

```mlx
pub fn main(arguments: [][*]const u8) -> u8 {
    if process.count(arguments) != 3 { return 1 }
    if !string.eql(process.argument(arguments, 1), string.fromSlice("first")) { return 3 }
    ...
}
```

(`tests/142_bootstrap_process_arguments_runtime.mlx`)

`std.process.environment(arguments, name)` walks the `envp` block that
follows `argv` in memory (`environmentEntries` computes its address from
`argv`'s own count) and returns an `?String`:

```mlx
const path = std.process.environment(arguments, "PATH")
if path == null || path.?.length == 0 { return 1 }
if std.process.environment(arguments, "MLX_ENVIRONMENT_NAME_THAT_DOES_NOT_EXIST") != null { return 2 }
```

(`tests/204_process_environment_runtime.mlx`)

`std.process.optionValue(arguments, &index, attached)` takes a command-line
option's value: `attached` (the rest of its own argument, "5" of `-n5`)
when it is not empty, else the next argument (`-n 5`, moving `index` to
it), or null after the last one
(`tests/278_option_value_and_bases_runtime.mlx`).

`std/bootstrap/os/linux/process.mlx` adds the lower-level process primitives:
`execve`, signal disposition (`ignoreSignal`/`defaultSignal` via
`rt_sigaction`), `blockSignals`/`unblockSignals`, and a liveness check
(`isAlive` via `kill(pid, 0)`).

ELF64 executable emission — the "direct ELF64 executable output" the
`compiler/selfhost/README.md` bootstrap paragraph names as part of Stage-1
Core — lives in `std/bootstrap/elf.mlx`: `writeExecutableHeaders` writes a
complete ELF header plus one `PT_LOAD` program header into a caller-owned
buffer and returns the header length. `133_bootstrap_collections_elf_runtime.mlx`
checks its output byte-for-byte (`scratch[0] != 127` — the ELF magic byte —
and `scratch[18] != 62`, the `e_machine` field for x86_64);
`139_bootstrap_elf_file_runtime.mlx` writes a full in-memory image including
machine code and exercises the end-to-end on-disk executable path.

## I/O

**Normative source:** `spec/04-stdlib/io.xml`
**Implementation:** `std/bootstrap/io.mlx`, `std/src/io.mlx`
**Source tests:** `159_bootstrap_io_runtime.mlx`,
`160_bootstrap_io_read_runtime.mlx`, `161_standard_io_runtime.mlx`

`io.xml` specifies `Reader`/`Writer` as structural (comptime duck-typed)
interfaces — `read(destination []u8) !usize` and `write(source []const u8)
!usize` / `writeAll(source) !void` — plus target-provided `stdout`/`stderr`/
`stdin` stream objects requiring no libc, and a `print` that delegates to
`std.fmt`.

The bootstrap layer implements this over `std.os.linux` file descriptors
rather than yet exposing the generic structural `Reader`/`Writer` contract
itself:

```mlx
pub fn stdin() -> File { return File.{ .descriptor = 0 } }
pub fn stdout() -> File { return File.{ .descriptor = 1 } }
pub fn stderr() -> File { return File.{ .descriptor = 2 } }

pub fn read(file: File, destination: []u8) -> isize { ... }
pub fn write(file: File, source: []const u8) -> isize { ... }
pub fn writeAll(file: File, source: []const u8) -> bool { return fs.writeAll(file, source) }
```

(`std/bootstrap/io.mlx`)

It also provides allocation-free `writeUnsigned`/`writeHex` (via
`fmt.unsignedDecimal`/`fmt.unsignedHex` into a stack buffer),
`writeUnsignedBase` (any base from 2 to 36, lowercase digits;
`tests/278_option_value_and_bases_runtime.mlx`),
`writeLine`/`print`/`println`/`eprint`/`eprintln` convenience wrappers, and
the `formatArguments`/`format`/`printFmt`/`eprintFmt` entry points into
`std/bootstrap/fmt.mlx`. `std/src/io.mlx` re-exports this surface one-to-one
as the Stage-1 Extensions `std.io` facade (see excerpt in "Two layers"
above).

`159_bootstrap_io_runtime.mlx` writes to real stdout
(`bootstrap.io.write(output, "mlx") != 3`); `160_bootstrap_io_read_runtime.mlx`
opens a real `/tmp` file and reads it back; `161_standard_io_runtime.mlx`
exercises the same surface through the `std` facade:

```mlx
const io = @import("std.io")

pub fn main() -> u8 {
    if !io.print("standard ") { return 1 }
    if !io.writeUnsigned(io.stdout(), 13) { return 2 }
    if !io.println("") { return 3 }
    return 13
}
```

(`tests/161_standard_io_runtime.mlx`)

## math (`std.math`)

**Implementation:** `std/src/math.mlx`
**Source tests:** `325_standard_math_runtime.mlx`, `324_float_rounding_runtime.mlx`,
`350_math_helpers_runtime.mlx`, `447_math_inverse_runtime.mlx`,
`778_math_cbrt_range_runtime.mlx` (the last three run by
`tests/run_std_modules.sh`)

Floating-point math in Mlx on the doubles' bits, without libm. Import it as
`@import("std.math")`; it imports nothing itself, so a `--plugin` library
can use it too.

- Constants: `pi`, `tau`, `e`, `ln2`, `ln10`, `sqrt2` (`f64`), and
  `infinity()`, `negativeInfinity()`, `nan()`, `isNan(x)`, `abs(x)`.
- Whole numbers: `floor`, `ceil`, `trunc` are the builtins `@floor`,
  `@ceil`, `@trunc` (one instruction); `round(x)` rounds halves away from
  zero.
- `min(a, b)`, `max(a, b)`, `clamp(x, low, high)` and `absolute(x)` on
  `f64`, and `minOf`, `maxOf`, `clampOf`, `absoluteOf` for any number type
  named first (`math.minOf(u32, version, 4)`); an `anytype` parameter
  would take a literal's type from the literal, so the type is given.
  `sqrt(x)` is `@sqrt` but 0 from 0 down (NaN stays NaN), what lengths
  want; `smoothstep(from, to, x)` is 0 up to `from`, 1 from `to` on and
  3t² − 2t³ between. The splash, MLX Observatory, `std.ui.vector`, the
  compositor and the Android runtime use these instead of copies of
  their own.
- `sin(x)`, `cos(x)`: argument reduction by pi/2 in three parts, from
  about 2^20 on with the bits of 2/pi, then fdlibm's minimax kernels;
  within 1.5 ulps of the exact value up to the largest double (NaN for the
  infinities and NaN).
- `exp(x)`, `ln(x)`, `log2(x)`, `log10(x)`: fdlibm's reductions and
  polynomials, the first two within an ulp, the others within 2; `log2`
  and `log10` take the exponent exactly, so whole powers of two and of ten come out exact. `ln` of 0 is minus
  infinity, of a negative number NaN; `exp` overflows to infinity past
  709.78 and underflows to 0 below -745.13.
- `pow(x, y)` for `x > 0` (`exp(y ln x)`: a few ulps for results up to
  about 2^50), `cbrt(x)` for any sign, within an ulp over the whole range,
  the subnormals included. `tests/778_math_cbrt_range_runtime.mlx` holds it
  to that against roots made with integers; the cubes of the whole numbers up
  to 200000 must give the numbers themselves, and over a sweep of every
  exponent the root must never fall as its argument grows.
- `powr(x, y)` is `pow` with the whole exponents taken by squaring in
  pairs of doubles: the nearest double as a rule (`powr(2.0, 3.0)` is 8,
  `powr(10.0, -2.0)` is 0.01, which `exp(y ln x)` need not give; within
  2 ulps below 1e-290), down among the subnormals and up to the largest
  double, and for a negative base, whose power has its sign when `y` is
  odd (`powr(-2.0, 3.0)` is -8). A negative base with a fractional `y`
  is NaN; 1 and -1 to any whole power are 1 or -1, also to the infinite
  ones (as in C: `pow`'s `exp(y ln x)` would make infinity times 0); a
  fractional `y`, a `y` from 2^53 on and the powers of zero and the
  infinities are `pow`'s, with the base's sign for an odd `y`.
- `sign(x)` is -1, 0 or 1 (0 for either zero, NaN for NaN).
  `lerp(a, b, t)` is the straight line from `a` at 0 to `b` at 1 and on
  past both, the way C++'s `std::lerp` draws it: exactly `a` at 0 and
  `b` at 1 (which `a + (b - a) t` alone can miss), exactly `a` wherever
  the two are the same, between them for t in 0..1 and never turning
  back as t grows; ends of opposite signs are weighted, `(1 - t) a + t b`,
  so `lerp(-1e308, 1e308, 0.5)` is 0 where `b - a` would overflow.
- `fmod(x, y)` is C's remainder: the sign of `x`, smaller than `|y|`,
  and exact (the largest 2^k `|y|` that fits is taken away until less
  than `|y|` is left, each step without rounding), so
  `fmod(5.0 * 2^1000, 3.0)` is 2 and a zero remainder keeps `x`'s sign.
  NaN for `y` = 0, an infinite `x` and NaN; `x` for an infinite `y`.
- `hypot(x, y)` is the length sqrt(x² + y²) without the squares, so
  1e200 does not overflow and 1e-200 is not lost; within 2 ulps;
  infinite when either side is.
- `atan(x)`, `atan2(y, x)`, `asin(x)`, `acos(x)`: the arc tangent from a
  table of atan(k/8) in two parts and a short series, within 2 ulps
  (`atan2` 2.5);
  `atan2` is the angle of the point (x, y) in -pi..pi with C's cases for
  the axes, the two zeros (`atan2(0.0, -1.0)` is pi, `atan2(-0.0, -1.0)`
  is -pi) and the infinities; `asin` and `acos` are `atan2` of the
  triangle's sides, within 3 ulps, NaN outside -1..1.
- `sinh(x)`, `cosh(x)`, `tanh(x)` on e^x: `cosh` within 2.2 ulps, `sinh`
  within 3.5, `tanh` within 5.5; `sinh` and `cosh` reach infinity past
  710.47, `tanh` is ±1 from 22 on; `sinh` and `tanh` return a zero or a
  tiny `x` as it came.

The functions from `fmod` on are in std for the programs that have no C
library under them, in plain Mlx for every processor; the repository's C
library has faster ones of its own (`compiler/libc/elementary.mlx`), and
the two may differ in a last bit. None of them
takes from the value arena: they can be called for every pixel.

```mlx
const math = @import("std.math")

pub fn main() -> u8 {
    if @bitCast(u64, math.sin(1.0)) != 4605754516372524270 { return 1 }   // the correctly rounded sin(1)
    if math.log10(1000.0) != 3.0 || math.log2(1024.0) != 10.0 { return 6 }
    if math.round(-2.5) != -3.0 { return 8 }
    if !math.isNan(math.ln(-1.0)) { return 9 }
    return 13
}
```

(`tests/325_standard_math_runtime.mlx`)

```mlx
const math = @import("std.math")

pub fn main() -> u8 {
    if math.fmod(10.0, 3.0) != 1.0 || math.fmod(-10.0, 3.0) != -1.0 { return 20 }   // the sign of what is divided
    if math.hypot(3.0, 4.0) != 5.0 || math.hypot(-3.0, 4.0) != 5.0 { return 50 }
    if math.atan(1.0) != 0.7853981633974483 { return 62 }                           // pi/4, to the bit
    if math.atan2(5.0, -5.0) != 2.356194490192345 { return 71 }                     // the second quadrant: 3 pi/4
    if math.atan2(0.0, -5.0) != math.pi || math.atan2(-0.0, -5.0) != -math.pi { return 74 }
    if math.asin(1.0) != 1.5707963267948966 || !math.isNan(math.asin(-1.5)) { return 101 }
    if math.acos(1.0) != 0.0 || math.acos(-1.0) != math.pi { return 105 }
    if math.tanh(22.0) != 1.0 || math.cosh(0.0) != 1.0 { return 131 }
    if math.powr(-2.0, 3.0) != -8.0 || math.powr(10.0, -2.0) != 0.01 { return 140 }
    if math.lerp(2.0, 10.0, 0.25) != 4.0 || math.sign(-0.25) != -1.0 { return 7 }
    return 13
}
```

(`tests/447_math_inverse_runtime.mlx`: these and the cases with signed
zeros, infinities and NaN bit for bit, the functions against the
correctly rounded doubles at over 160 arguments, the identities that
tie them to `sin`, `cos`, `tan` and `exp` over sweeps of a few thousand,
`fmod`, `lerp` and `powr` against integer arithmetic, `lerp`'s bounds
and direction, and the rising functions across the seams of their
pieces)

## Encodings (`std.base64`)

**Implementation:** `std/src/base64.mlx`
**Source tests:** `347_base64_runtime.mlx` (run by `tests/run_std_modules.sh`)

The encodings of RFC 4648 — `Encoding.base64`, `base64url`, `base32`,
`base32hex` and `base16` — without allocating: the caller sizes the
output with `encodedLength(encoding, length, padded)` and
`decodedLength(encoding, length)`. `encode(encoding, bytes, out, padded)`
and `decode(encoding, text, out, ignoreGarbage)` work in one call; an
`Encoder` (`encoderInit`, `encodeUpdate`, `encodeFinal`) and a `Decoder`
(`decoderInit`, `decodeUpdate`) take the data in pieces and keep the bits
of an unfinished symbol or byte between them. Decoding skips line breaks,
spaces and tabs, stops at the padding, and refuses (or, with
`ignoreGarbage`, skips) bytes outside the alphabet. `hexEncode` writes
lower-case hex, the way digests are printed, and `hexDecode` reads hex
of either case. The coreutils `base64`, `base32` and `basenc` and GLib's
`g_base64_*` (`compiler/libc/glib/strings.mlx`) use it.

```mlx
const base64 = @import("std.base64")

pub fn main() -> u8 {
    var out: [8]u8 = undefined
    const bytes: [*]u8 = &out
    const count = base64.encode(base64.Encoding.base64, "foo", bytes, true)   // "Zm9v"
    const back = base64.decode(base64.Encoding.base64, bytes[0..count], bytes, false)
    return if back.ok && back.length == 3 { 13 } else { 1 }
}
```

## Digests (`std.md5`, `std.blake2`, `std.sha1`, `std.sha2`)

**Implementation:** `std/src/md5.mlx`, `std/src/blake2.mlx`,
`std/src/sha1.mlx`, `std/src/sha2.mlx`
**Source tests:** `348_md5_blake2_runtime.mlx`,
`1042_md5_blake2_paths_runtime.mlx`, `349_sha2_runtime.mlx`
(run by `tests/run_std_modules.sh`); `tools/check_wifi.sh` for SHA-1's
HMAC and PBKDF2

Each digest has a state that takes the message in pieces (`…Init`,
`…Update`, `…Final`, which wipes the state) and a one-call function;
`std.base64.hexEncode` prints a digest the way the `…sum` tools do.

- `std.md5`: `Md5`, `md5Init`, `md5Update`, `md5Final(&state, *[16]u8)`,
  `md5(bytes, *[16]u8)` and `md5Hex(bytes, *[32]u8)` (RFC 1321; for the
  formats that still use it, not for security). md5sum, the thumbnail
  cache's file names (`projects/desktop/shared/thumbs.mlx`) and GLib's
  `GChecksum` use it.
- `std.blake2`: BLAKE2b (RFC 7693) with digests of 1 to 64 bytes, keyed
  with up to 64 bytes or not: `Blake2b`, `blake2bInit(&state, length,
  key)`, `blake2bUpdate`, `blake2bFinal(&state, out)`, `blake2b(bytes,
  *[64]u8)` (512 bits, unkeyed, what b2sum prints) and
  `blake2bWith(bytes, key, out, length)`.
  On x86-64 both are compressed in the processor's own words
  (`std/src/crypto/x86_64/md5.mlx` in the general registers,
  `blake2.mlx` with SSSE3, two words to a register; the Mlx code beside
  them is what any other processor runs, and
  `1042_md5_blake2_paths_runtime.mlx` holds the two to the same
  answers), and whole blocks are hashed where they lie (`md5Absorb`,
  `blake2bAbsorb` take a pointer and a length): 64 MiB at about 360
  MB/s each where it was 40, and `md5sum` and `b2sum` of 200 MB in 0.7 s
  and 0.6 s where they took 4 to 7 s.
- `std.sha1`: SHA-1, HMAC-SHA1 and PBKDF2-HMAC-SHA1 (what WPA2 needs).
- `std.sha2`: SHA-256 and SHA-512 (`Sha256`, `Sha512`, `sha256Init`,
  `sha256Update`, `sha256Final`, `sha256`, and the same for 512), SHA-224
  and SHA-384 on the same states from their own initial words
  (`sha224Init` and `sha224Final(&state, *[28]u8)` on a `Sha256`,
  `sha384Init` and `sha384Final(&state, *[48]u8)` on a `Sha512`;
  `sha224`, `sha384` in one call), HMAC-SHA256 and PBKDF2-HMAC-SHA256.

```mlx
const md5 = @import("std.md5")
const blake2 = @import("std.blake2")

pub fn main() -> u8 {
    var text: [32]u8 = undefined
    md5.md5Hex("abc", &text)                  // 900150983cd24fb0d6963f7d28e17f72
    var digest: [64]u8 = undefined
    blake2.blake2b("abc", &digest)            // ba80a53f...
    return if text[0] == 57 && digest[0] == 186 { 13 } else { 1 }
}
```

## Random numbers (`std.random`)

**Implementation:** `std/src/random.mlx`
**Source tests:** `351_random_runtime.mlx` (run by `tests/run_std_modules.sh`)

- From the kernel (getrandom(2)): `fill(into, length)` (false only on a
  kernel without getrandom), `random64()` and `random32()` (mixed from the
  monotonic clock if the kernel gives nothing, so they never fail), and
  `getrandom(into, length, flags)` as the kernel answers it. Keys,
  nonces and ids come from these: nexus's DHCP transaction ids and
  WPA nonces, MLXIPC's bus id, libpipewire's `pw_getrandom`/`pw_random`
  and shuf without `--random-source`.
- Seeded, for numbers that repeat with their seed: `Xoshiro256`
  (xoshiro256**, its 256-bit state filled from the seed by splitmix64)
  with `seed(&g, value)`, `seedFromKernel(&g)`, `next(&g)`,
  `below(&g, bound)` (unbiased) and `unit(&g)` (a double in [0, 1));
  `splitmix64(&state)` itself; and `Xorshift64Star` (Marsaglia's
  xorshift64*) with `xorshift64StarNext` and `xorshift64StarUnit`, the
  sequence the boot splash draws its stars from. None of these is for
  secrets.

```mlx
const random = @import("std.random")

pub fn main() -> u8 {
    var generator: random.Xoshiro256 = undefined
    random.seed(&generator, 42)
    const roll = random.below(&generator, 6)       // 0 to 5, the same for seed 42
    var key: [16]u8 = undefined
    if !random.fill(&key, 16) { return 1 }
    return if roll < 6 { 13 } else { 2 }
}
```

## Terminals (`std.terminal.tty`)

**Implementation:** `std/src/terminal/tty.mlx`
**Source tests:** `352_terminal_tty_runtime.mlx` (run by `tests/run_std_modules.sh`)

The terminal a program runs on, on Linux: `isTerminal(descriptor)`;
`windowSize(descriptor, &size)`, `columns(descriptor)` and
`rows(descriptor)` (0 when unknown); the modes as a `Termios`
(`getAttributes`, `setAttributes`) and `makeRaw(&cooked, &raw)` for a line
editor (no echo, no canonical input, no signals from keys, no CR
translation or flow control, reads of one byte); and job control:
`foregroundGroup`, `setForegroundGroup`, `setProcessGroup` and
`processGroup`. flux's line editor and job control and ls's column
width use it; the test runs it on a pseudo-terminal of its own.

## Base directories (`std.xdg`)

**Implementation:** `std/src/xdg.mlx`
**Source tests:** `354_xdg_runtime.mlx`, and `411_xdg_open_runtime.mlx` for
`std.xdg.open` (a file opened with the desktop's application for its type)
(run by `tests/run_std_modules.sh`)

Where a program keeps its files, by the XDG Base Directory
Specification, from an environment list (`[*][*]const u8`, the program's
or a child's). `home(environment, kind, into, capacity)` writes the
user's directory of `kind` — `CONFIG` (`$XDG_CONFIG_HOME`, else
`~/.config`), `DATA` (`~/.local/share`), `CACHE` (`~/.cache`) or `STATE`
(`~/.local/state`) — NUL-terminated and returns its length, 0 when there
is no home or it does not fit; `path(environment, kind, rest, into,
capacity)` is the same with `rest` after it, all of it or nothing.
`runtimeDirectory` is `$XDG_RUNTIME_DIR`; `dataDirectories` and
`configDirectories` are the system's colon-separated lists (with the
specification's defaults), walked by `nextDirectory(list, &at,
&directory)`. As the specification asks, an empty or relative variable is
ignored, and so is a `$HOME` that is not absolute. The desktop's settings
and caches (the audio server, the compositor, the settings app, the dock's
pins, the clock, the top bar, the trash, the thumbnails, MLXIPC's policy,
service files and prompts, the greeter's sessions), std.ui's appearance,
std.xkb, std.vulkan's loader and the code map use it.

```mlx
const xdg = @import("std.xdg")

var path: [512]u8 = undefined
const bytes: [*]u8 = &path
const length = xdg.path(environment, xdg.CONFIG, "/mlx/audio.conf", bytes, 512)
if length == 0 { ... }                          // no home, or too long
```

## Accounts and groups (`std.passwd`)

**Implementation:** `std/src/passwd.mlx`
**Source tests:** `355_passwd_runtime.mlx` (run by `tests/run_std_modules.sh`)

The accounts of /etc/passwd (`User`: `name`, `password`, `id`, `group`,
`gecos`, `home`, `shell`) and the groups of /etc/group (`Group`: `name`,
`password`, `id`, `members`), their fields slices of the file's text.
`parseUser` and `parseGroup` read one line (false for a line with too
few or too many fields or a number that is not one); `findUserNamed`,
`findUserById`, `findGroupNamed` and `findGroupById` search a file's text;
`userById`, `userNamed`, `groupById` and `groupNamed` read the file into
the caller's buffer first. Nothing allocates. chown, chgrp and ls (the
coreutils), libpulse's user name and home and libpipewire's user name use
it.

## Settings files (`std.conf`)

**Implementation:** `std/src/conf.mlx`
**Source tests:** `356_conf_runtime.mlx` (run by `tests/run_std_modules.sh`)

The "key = value" files the desktop and its services keep: blanks around
keys and values, `#` comment lines, `[Group]` lines. `parseLine(line,
&entry)` says what a line is (`BLANK`, `ENTRY`, `GROUP` or `OTHER`, a line
without `=`); `lines(text)` and `next(&lines, &entry)` walk a file's
entries, each with the group it is in; `find(text, key)` is the first
value of a key; `parseSwitch(value, &on)` reads on/off, yes/no, true/false
and 1/0.

```mlx
const conf = @import("std.conf")

var lines = conf.lines(text)
var entry: conf.Entry = undefined
while conf.next(&lines, &entry) {
    if std.text.same(entry.key, "volume") { ... entry.value ... }
}
```

## Patterns (`std.glob`)

**Implementation:** `std/src/glob.mlx`
**Source tests:** `357_glob_runtime.mlx`, `774_glob_stars_runtime.mlx`,
`776_glob_quoted_sets_runtime.mlx` (run by `tests/run_std_modules.sh`)

The shell's patterns, as fnmatch has them: `*`, `?` and sets (`[a-z]`,
`[!...]` or `[^...]`, a `]` first a member, a `[` without its `]` itself),
over whole byte strings. `matches(pattern, text)` takes a backslash as
making the next byte stand for itself; `matchesQuoted(pattern, literal,
text)` takes the bytes a shell quoted instead (`literal[i] & 1`), in a set
too: a quoted `!`, `^` or `-` is one of its members. flux's pathname
expansion, `case` and `${...#...}`, and ls's `--ignore` and `--hide` use
it. A pattern of many stars takes no longer than its length times the
text's.

## Starting programs (`std.spawn`)

**Implementation:** `std/src/spawn.mlx`
**Source tests:** `360_spawn_runtime.mlx` (run by `tests/run_std_modules.sh`)

A child is described by `Options` (`options(program, arguments,
environment)` changes nothing else): `searchPath` looks a name without a
slash up in the environment's PATH (`defaultPath` when it has none),
`input`/`output`/`errors` become its standard descriptors, `extra` is
handed over at `extraAt`, `keep`/`keepAlso` stay open across execve and
`closing`/`closingAlso` are closed in it, `directory` is its working
directory, `newSession` gives it a session of its own, `unblockSignals`
clears the mask a parent with a signal descriptor left, `detach` starts
the program from an intermediate child reaped at once, and `shareMemory`
vforks (for large parents). `start` returns a `Child` (`started()`; its
`id` is -errno when it did not start): on Linux a pid, on brixOS a
process handle (process_spawn with exactly its input, output, errors and
the descriptors placed at their numbers, named as the input, output and
errors roles of its start block, with the parent's session passed on as
the session role; with `directory`, `newSession`, `detach` or
`unblockSignals` the Linux layer forks), and `child.pid()` for Linux's
own calls. A brixOS program reads its roles with `std.os.brix.startRoles`
or `handleFor(Role.SESSION)`. `startReading` hands back the read end of a pipe
the child writes to; `capture` runs it to its end with its output kept;
`wait` and `ended` give an `Ending` (`exited` and its `code`, or what
ended it: the signal's number on Linux, the event's kind on brixOS;
`status()` as a shell's $?); `terminate` and `kill` ask it to end and end
it. `execute` and `executeIn` are the PATH lookup for children that fork
themselves, and `find` is where a name would run from; without PATH,
`std.platform.PROGRAMS` (brixOS: /system/programs). A program that cannot
run exits with 127.

```mlx
const spawn = @import("std.spawn")

var options = spawn.options(program, argv, envp)
options.searchPath = true
var output: [4096]u8 = undefined
var ending = spawn.Ending.lost()
const length = spawn.capture(&options, true, &output, 4096, &ending)
if ending.status() != 0 { ... }
```

## Loading Mlx shared objects (`std.library`)

**Implementation:** `std/src/library.mlx` (with `pages.protect` in
`std/bootstrap/os/pages.mlx`)
**Source tests:** `540_native_library_runtime.mlx` with
`tests/support/native_library.mlx` (run by `tests/run_std_modules.sh`)

A program loads an Mlx shared object (`mlx4 --shared --no-libc`) itself,
without the system's dynamic linker, so the program stays static:
`open(path, &library, &why)` maps it into a `Library` the caller keeps,
`symbol(&library, name)` gives a symbol's address (0 when the object does
not define it; DT_HASH, a chain walked at most as many steps as there
are symbols), and `close` unmaps it. Two opens of one path are two
independent copies, each with its own variables; a `Library` is not for
two threads at once.

The loader takes what mlx4 writes and nothing more. An object that needs
a C library is refused first, by name, before its layout is checked, so
the system's `libc.so.6`, `libm.so.6` or `libz.so.1` is refused for
needing the C library and not for its segments: an interpreter that is a
C library's loader ("needs the C library (its interpreter is
/lib64/ld-linux-x86-64.so.2)"), a DT_NEEDED of a C library or C++
runtime (`libc.so*`, `libm.so*`, `libpthread.so*`, `libdl.so*`,
`librt.so*`, `libresolv.so*`, `libstdc++.so*`, `libc++.so*`,
`libgcc_s.so*`, `libunwind.so*`, mlxlibc's `libmlxc.so*`, `ld-linux*`,
`ld-musl*` and the like: "needs the C library (DT_NEEDED libc.so.6)"),
its own DT_SONAME being one, DT_VERNEED naming one, or an import of a C
function or variable ("needs the C library (imports strdup)"). A symbol
it only names that is no C function gives "imports NAME from another
object ...": nothing is looked up in the program or in another object.
Taken are a 64-bit little-endian x86_64
ET_DYN with PT_LOAD segments on whole pages that are R, RX or RW (never
writable and executable), PT_DYNAMIC, PT_PHDR, PT_NULL and a
non-executable PT_GNU_STACK; the tags HASH, STRTAB, SYMTAB, STRSZ,
SYMENT, RELA, RELASZ, RELAENT, FLAGS, FLAGS_1, SONAME, VERSYM, VERDEF,
VERDEFNUM and DEBUG; and the relocations R_X86_64_NONE and
R_X86_64_GLOB_DAT against a symbol the object defines. PT_INTERP,
PT_TLS, other DT_NEEDED, initialisers and finalisers (DT_INIT, DT_FINI,
their arrays, DT_PREINIT_ARRAY), DT_VERNEED, a GNU hash table without
DT_HASH, lazy binding (DT_JMPREL, DT_PLTGOT, DT_PLTREL), DT_REL, DT_RELR
and text relocations are refused by name, any other tag as "unknown tag
N", a file cut short as "truncated: ...", and one whose size or time
changed between the start and the end of the load as "changed while
loading" (`reason(&why)` has the text).

The span is reserved without access, each segment's pages are made
writable and its bytes read in (short reads read on), the relocations
are written, and only then does each segment get its own access
(`pages.protect`), so no page is ever writable and executable. Every
bound is checked without overflow, a span is at most 256 MiB, a
relocation may write only into a writable segment and not into the
object's own tables (dynamic section, hash table, symbols, names,
relocations: "a relocation writes into the object's own tables"),
`symbol` walks the hash table by the counts taken while loading and
answers only a symbol defined in a section of the object (not
`SHN_ABS`) whose value lies within it, whatever fails unmaps all that
was mapped, and the caller's `Library` is written
only when the object loaded. On brixOS `open` answers "not supported": a
program there links what it runs.

The compositor's modules are its first user
(`projects/desktop/compositor/modules.mlx`): kepler loads
`libmlx-shell.so` and `libmlx-render.so` with it, says the loader's
reason when one is refused and keeps what runs, and on brixOS runs its
built-in shell and renderer.

```mlx
const library_module = @import("std.library")

var library: library_module.Library = undefined
var why: library_module.Why = undefined
if !library_module.open(path, &library, &why) {
    say(library_module.reason(&why))
    return
}
const entry = library_module.symbol(&library, "mlx_compositor_module")
```

## Events on brixOS (`std.events`)

**Implementation:** `std/src/events.mlx`
**Source tests:** `projects/brix/tools/kinds` (compared by `tools/check_brix.sh`)

brixOS's events (spec/04-stdlib/os/brix.xml, `<Events>`) for a program
built with `--target=x86_64-brixos`: `handle(kind, handler)` runs
`handler(record)` for each event of that kind, from the program's one
upcall on a stack of its own; `release(kind)` gives the kind back its
default. A read or write through std's files that the upcall came in is
made again; a wait ends with `interrupted`. Halt and kill cannot be
handled. Built for another system, `handle` says false. (Underneath,
std/bootstrap/os/upcalls.mlx's `handleUnlessQueued` is a handler that
steps aside while the program takes the kind itself: std.live's wake.)

```mlx
const events = @import("std.events")

fn onUser(record: events.Record) -> void { ... }
_ = events.handle(events.Event.USER, onUser)
```

## Further displays on brixOS (`std.displays`)

**Implementation:** `std/src/displays.mlx`
**Source tests:** `477_displays_fit_runtime.mlx` (run by
`tests/run_std_modules.sh`); `tools/check_brix_displays.sh` (two display
adapters in QEMU)

A brixOS machine may have several displays (spec/04-stdlib/os/brix.xml:
/devices/framebuffer is the main one, /devices/framebuffer1 and on the
others). A program that draws on the screen itself (the boot screen, the
compositor, the virtual console) shows its picture on the others too:

- `begin(&further, width, height, shapeWidth, shapeHeight)` says the
  frame's size and the shape it was drawn for (0, 0: its own size, the
  pixels square, as the boot screen's, the compositor's and the virtual
  console's frames are; a program that draws a frame to be stretched
  says the shape it is meant to be seen in); `open(&further)`
  opens and maps every further display and says how many (none on most
  machines: every later call then returns at once).
- `fit(pictureWidth, pictureHeight, width, height, shapeWidth,
  shapeHeight)` is where a picture lies on a display: as large as it goes
  in its shape, in the middle, black bars beside it.
- `damage(&further, x, y, width, height)` names a part of the frame that
  changed (`damageAll`: all of it); `serve(&further, frame, stride,
  micros)` brings what waits from the frame's memory, a pixel the mean of
  the part of the frame it stands for, for about `micros` microseconds at
  most (`FRAME_SLICE` after a frame, `REST_SLICE` while the program is at
  rest; 0: everything), and says whether something still waits
  (`waiting`): the program's loop then comes back without sleeping.
- `close(&further)` lets the displays go; their pictures stay.

```mlx
const displays = @import("std.displays")

var further: displays.Further = undefined
displays.begin(&further, width, height, shapeWidth, shapeHeight)
_ = displays.open(&further)
// each frame, after the main display has it:
displays.damage(&further, x, y, w, h)
_ = displays.serve(&further, @intFromPtr(frame), width * 4, displays.FRAME_SLICE)
```

## Git repositories (`std.git`)

**Implementation:** `std/src/git.mlx`, `std/src/git/pack.mlx`
**Source tests:** `413_git_runtime.mlx` (run by `tests/run_std_modules.sh`,
and by `tools/check_git_reader.sh` against git itself)

A git repository read without the git program, for the build numbers of
the toolchain and of projects (`mlx-build-number`, build.mlx;
[build-system.md](build-system.md#versions-and-build-numbers)).

- `open(&repository, directory)` finds the repository as git does: the
  directory or the nearest one above it with a `.git` directory, a `.git`
  file (`gitdir: PATH`: a worktree's, or a submodule's, which leads into
  the superproject's `.git/modules/NAME` and is read on its own), or a
  bare repository. A worktree's `commondir` names where the objects,
  `refs/` and `packed-refs` are; HEAD and the worktree's own refs
  (`refs/bisect`, `refs/worktree`, `refs/rewritten`) are in its own
  directory. Alternates (`objects/info/alternates`) add object
  directories, and `shallow` the commits whose parents a shallow clone
  does not have. `Status.noRepository` when there is none (a program's
  version says `dev` then).
- `resolveReference(&repository, name, &id)` follows symbolic references
  (`ref: refs/heads/main`), a loose file before a line of `packed-refs`;
  `headCommit` is HEAD's commit (a tag peeled, `peelToCommit`).
- `readObject(&repository, id, &object)` reads an object into an
  `Object` (its `kind` and `bytes()`, kept across reads): from a pack
  when one has it (the index, version 2 or 1, looked up by binary search
  in its first byte's range of the fan-out table; the pack mapped whole;
  `OFS_DELTA` and `REF_DELTA` chains followed to their base, in any pack
  or loose, and applied from it up, the objects made on the way kept in a
  cache of 512 slots), else its loose file (zlib's data, `std.flate`).
- `parseCommit(bytes, &commit)` gives a `Commit`: `tree`, `parentCount`
  and `parent(&commit, index)`, `author` and `committer` (`Person`: name,
  email, time, zone), `message`; `treeEntry` and `treePath(&repository,
  tree, "projects/x/VERSION", &id)` look names up in trees.
- `commitCount(&repository, id, &count)` is `git rev-list --count ID`:
  the distinct commits reachable through all parents, each read once (a
  hash set of those seen); `commitCountExcluding(.., id, excluded, ..)`
  is `git rev-list --count ID ^EXCLUDED`. `Count.shallow` says the walk
  met a shallow clone's boundary and stopped there, as git does.
- `buildNumber(&repository, "VERSION", &number)` and
  `buildNumberOf(directory, "VERSION", &number)`: `number.version()`
  (the first line of VERSION in HEAD's tree, "0.0" without one),
  `number.build` (the commits since the commit that last changed
  VERSION's bytes, that commit counted as 1; every commit until it first
  changes), `number.commit` (HEAD), `number.versionCommit` when
  `number.changed`.

```mlx
const git = @import("std.git")

var number: git.BuildNumber = undefined
const status = git.buildNumberOf(".", "VERSION", &number)
if status == git.Status.noRepository { ... }   // "dev": number.version() alone

var repository = git.Repository.init()       // its deinit unmaps the packs
if git.open(&repository, ".") == git.Status.ok {
    var head: git.Id = undefined
    var count: git.Count = undefined
    if git.headCommit(&repository, &head) == git.Status.ok && git.commitCount(&repository, head, &count) == git.Status.ok {
        ... count.commits, count.shallow ...
    }
}
```

What it does not read is `Status.unsupported`: refs in the reftable
format and repositories of SHA-256 names. Counting this repository's
1210 commits takes about 50 ms; `tools/check_git_reader.sh` compares
HEADs, counts, build numbers and every object (kind, size, and the SHA-1
of its bytes) with git's on repositories it makes: loose objects, a pack
of `OFS_DELTA` deltas and one of `REF_DELTA` ones, a merge,
`packed-refs`, worktrees, a bare clone, alternates, a shallow clone, a
submodule, VERSION files changed directly and by a merge.

## Databases (`std.sql`)

**Implementation:** `std/src/sql.mlx` and `std/src/sql/`
**Source tests:** `372_sql_runtime.mlx`,
`947_sql_damaged_database_runtime.mlx` (run by `tests/run_std_modules.sh`);
`tools/check_sqlite.sh` for the C API

`std.sql` is a database engine compatible with SQLite: SQLite's file format
(B-tree pages, records, the rollback journal and its locks), the SQL that
WebKit and its tests use, and connections and statements that answer as
SQLite's C API does. A program gives it memory once (`sql.use(allocator)`)
and works through `sql.engine` (`open`, `prepare`, `step`, `finalize`,
`close`); mlx-sqlite3 (`compiler/libc/sqlite3`) is the C API over it.

`tests/372_sql_runtime.mlx` parses the statements of WebKit's databases, runs
statements on a database in memory, and writes a file of thousands of rows
that it reads back and checks. `tests/947_sql_damaged_database_runtime.mlx`
changes single numbers of a database file: a page's cell pointer or its count
of cells, two cells in the same bytes, a free block past the page, a payload
of 2^63 bytes, a freelist that begins at page 0 or counts more than a page
holds, pages with nearly half of their bytes kept back. Each statement must
get the error SQLite gives for such a file, and the WebKit port's cookie jar
(`projects/webkit/port/mlx/cookies.mlx`) must come up without cookies and go
on; neither may end the program.

## Media (`std.mp4`, `std.aac`, `std.h264`, `std.h265`, `std.vp9`)

**Normative source:** none yet (ISO/IEC 14496-12 for MP4, ISO/IEC 14496-3
for AAC, ITU-T H.264 and H.265, the VP9 bitstream specification)

**Implementation:** `std/src/mp4.mlx`, `std/src/aac.mlx`, `std/src/h264.mlx`,
`std/src/h265.mlx`, `std/src/vp9.mlx`, with `std/src/aac/`,
`std/src/h264/` and `std/src/h265/`
**Source tests:** cited below, all run by `tests/run_std_modules.sh`

These modules take a video apart without a C library. `std.mp4` finds the
tracks and samples of a file or a stream; `std.h264`, `std.h265` and
`std.vp9` read what a decoder of whole pictures needs to know of each one;
`std.h264.decode`, `std.h265.decode` and `std.aac` decode on the CPU, and
`std.gpu.video` (see [Vulkan, SPIR-V and JSON](vulkan.md)) decodes H.264 and
H.265 on the GPU. The bytes come from web pages, so a damaged stream is
`Status.corrupt` and one the module does not take `Status.unsupported`, never
the program's end: many of the tests below give a field a value near 2^31 or
2^32 that used to overflow a sum before its range was checked.

### MP4 files and streams (`std.mp4`)

`parse` reads a whole file, or the initialization segment and then the
fragments a Media Source player is given: the tracks with their codec
configuration (`parameterSet` gives H.264's and H.265's, `config` holds
AAC's) and the samples with their times. A box that is not complete is
`needMore`, and `used` says how many bytes were whole boxes. `nextSample` and
`seek` walk a plain file's track, `nextListed` and `seekListed` a fragmented
one's, and `annexB` turns length-prefixed NAL units into start-code form.

`tests/416_mp4_demux_runtime.mlx` reads a plain file and a fragmented one,
made by `tests/support/mp4_corpus.py`. The plain one has chunks, composition
offsets, sync samples and an edit list. The fragmented one has defaults from
`trex`, flags for each sample, and a fragment without a decode time, which
goes on where the last one ended. A fragment cut short consumes nothing and
is read once it is whole. Offsets that point outside the bytes, times past
their range and a run of empty samples without bound are refused, and a seek
in a track of 400000 samples finds the sample in force.

### AAC (`std.aac`)

`std.aac` decodes AAC-LC (`mp4a.40.2`): each raw data block gives 1024
samples a channel, interleaved `f32`. `configure` takes an MP4 track's
AudioSpecificConfig, `configureAdts` and `adtsFrame` an ADTS stream. The SBR
of HE-AAC is read past, so such a stream plays at its core's rate.

- `tests/417_aac_decode_runtime.mlx` decodes a short sound effect from its
  MP4 and from its ADTS stream and compares each with the WAV it was encoded
  from: the signal-to-noise ratio at the loudest place must be above 15 dB.
  Damaged blocks are refused, and `reset` starts the decoder afresh.
- `tests/670_aac_fill_element_runtime.mlx`: a fill element of 14 bytes, whose
  length is written with an extension of 0, is legal and is skipped.
- `tests/676_aac_mid_side_groups_runtime.mlx`: the mid/side flags of a
  channel pair with short windows are kept for each group of windows where
  the stereo decoding reads them; kept elsewhere, every group after the first
  would be decoded without them.
- `tests/935_aac_cut_sections_runtime.mlx`: a block that ends within its
  section data, cut at every length, is refused. The zeros read past its end
  look like sections of no band, which the decoder once followed for ever.

### H.264 (`std.h264`, `std.h264.decode`)

`std.h264` reads NAL units in either framing, parameter sets into the Vulkan
video registry's structures and slice headers, and keeps the decoded picture
buffer: `accessUnit` gives the next picture with its slot and references,
`finishPicture` marks it, `nextOutput` hands out slots in output order.
`std.h264.decode` decodes progressive 8-bit 4:2:0 pictures of the Baseline,
Main and High profiles into those slots, one at a time (`decodePicture`) or
several at once on a `Pool` of threads (`submit`, `nextReady`).

- `tests/418_h264_stream_runtime.mlx` reads WebKit's `test.mp4` (320x240, B
  frames, 182 access units): every picture's slot, references and slices, and
  an output order that matches the file's presentation times. Annex B framing
  is read as well, and a cut SPS refused.
- `tests/422_h264_cpu_decode_runtime.mlx` decodes the same file on the CPU,
  alone and on four threads. The planes of all pictures, in presentation
  order, must have the CRC-32 of a reference decoding, so a single wrong
  sample fails it.
- `tests/671_h264_sps_sizes_runtime.mlx` and
  `tests/672_h264_poc_range_runtime.mlx`: picture sizes and cropping, and
  picture order counts, that values from 2^30 up to 2^32 - 2 carry out of
  range are refused as corrupt; small ones beside them come out right.
- `tests/673_h264_slice_header_range_runtime.mlx` and
  `tests/674_h264_weight_range_runtime.mlx` hold what the decoder reads
  itself: QP deltas, deblocking offsets and list modifications, and the
  weights and offsets of explicit prediction. Values out of range are
  refused, those at the ends of the range decoded.
- `tests/934_h264_interlaced_runtime.mlx`: an interlaced stream, none of
  whose slices the CPU's decoder takes. Each picture is given out grey,
  decoded at once or on two threads, and the deblocking filter leaves it
  alone.
- `tests/937_h264_samples_runtime.mlx`: `std.h264.samples`, the arithmetic
  on samples, has each loop twice, in Mlx and with SSE2. Copies, prediction
  at every fraction and width, weights, the 4x4 transform and deblocking are
  run both ways on samples at random and must agree in every one.

### H.265 (`std.h265`, `std.h265.decode`)

`std.h265` does for H.265 what `std.h264` does for H.264, with the reference
picture sets and the pictures skipped after a random access.
`std.h265.decode` decodes the Main and Main 10 profiles into 16-bit planes
(`planes8` gives them rounded to 8 bits), alone or on a `Pool`.

- `tests/423_h265_stream_runtime.mlx` reads a stream of 24 pictures: the
  parameter sets, each picture's current reference lists as slots, the output
  order, and the same from the CRA picture on, as after a seek.
- `tests/424_h265_cpu_decode_runtime.mlx` decodes a Main 10 stream of 10
  pictures that uses weighted B frames, asymmetric partitions, transform
  skip, sample adaptive offset and wavefronts. The planes must have the
  CRC-32 of a reference decoding, alone and on three threads.
- `tests/675_h265_sps_range_runtime.mlx`: conformance windows, latency,
  scaling lists and reference picture sets near 2^31 in an SPS are refused or
  kept in range, and those in range are read right.
- `tests/677_h265_slice_header_range_runtime.mlx`: the same for the QP,
  chroma and deblocking offsets and the prediction weights of a slice header.
- `tests/936_video_header_limits_runtime.mlx` takes both codecs to the ends
  of what their headers allow: H.265 pictures that are not whole coding
  blocks, more tiles than coding tree blocks, a merge candidate field of
  2^32 - 2, order counts that go on past 2^30; H.264 coefficient levels of
  2^28 and vector differences of 2^31 - 1. Each once ended the program and is
  refused; the largest values in range are still taken.

### Several videos at once (`std.codec_share`)

A program that plays one video gives it a pool of its own (`createPool`). A
page of videos would then have as many threads and tables as videos, so its
decoders are made with `createPoolAmong(allocator, budget)` instead: together
they decode `budget` pictures at a time on `std.task`'s pool. The one that
goes first (`setWeight` with `WEIGHT_FIRST`: the one that is heard, or that
fills the window) has these seats, the others what it leaves; one without a
seat decodes on its own thread. The memory a picture is decoded with is
shared, and what waits decoded has one bound for all of them.

`tests/937_video_shared_workers_runtime.mlx` decodes two H.264 videos and an
H.265 one together (`tests/support/media/h265_main10_stream.mlx` holds that
one's stream): each comes out bit for bit as its reference, also when two of
them take the first place from each other between their pictures. None keeps
more pictures waiting or more frames than playing needs, and nothing is kept
when the last is gone. The same test holds `std.gpu.convert`, which turns
decoded pictures into the window's pixels, to its loops in Mlx.

### VP9 (`std.vp9`)

`std.vp9` splits a chunk into its frames (`superframe`), reads each frame's
uncompressed header (`frame`) and keeps the eight reference slots
(`finishFrame`). It reads no further: the compressed header and the tiles are
left to a decoder. `tests/425_vp9_header_runtime.mlx` reads a 48x32 stream of
six frames: sizes, frame types, the slots the references name and those a
frame refreshes, and where the compressed header lies. It also splits a
superframe by its index and refuses a broken frame marker.

## Finding fonts (`std.fontconfig`)

**Implementation:** `std/src/fontconfig.mlx` and `std/src/fontconfig/`
**Source tests:** `375_fontconfig_runtime.mlx` (run by `tests/run_std_modules.sh`);
`tools/check_fontconfig.sh` for the C API over it (compiler/libc/fontconfig)

Fontconfig 2.15's font matching without a C library: `load.current()`
reads fonts.conf and what it includes (or Fontconfig's fallback
configuration, its first directory std.platform's `FONTS`:
/usr/share/fonts on Linux, /system/fonts on brixOS, which has no
fonts.conf) and the fonts of its directories, each face read by
`std.truetype` into a pattern of Fontconfig's objects and kept in a
cache of the module's own under `$XDG_CACHE_HOME/mlx-fontconfig`.
`pattern.parseName` makes a pattern of a name ("sans-serif:bold"),
`config.substitute` and `config.defaultSubstitute` apply the rules and
the defaults, and `matching.fontMatch`, `matching.fontSort` and
`matching.fontList` match, sort and list as Fontconfig does. Patterns,
character sets, language sets and the configuration are records reached
by their addresses, as the C API hands them out; strings compare with
Fontconfig's case folding (`strings`, of CaseFolding.txt). The languages'
orthographies (`std/registry/fontconfig`, Fontconfig's fc-lang) and the
folding are made into `std/src/fontconfig/data.mlx` by
`std/registry/fontconfig/generate.mlx`.

```mlx
const fc = @import("std.fontconfig")

const config = fc.load.current()
const p = fc.pattern.parseName(name)
_ = fc.config.substitute(config, p, fc.config.MATCH_PATTERN)
fc.config.defaultSubstitute(p)
var result: i64 = 0
const font = fc.matching.fontMatch(config, p, &result)
const file = fc.pattern.firstString(font, fc.objects.FILE)
```

## fmt

**Normative source:** `spec/04-stdlib/fmt.xml`
**Implementation:** `std/bootstrap/fmt.mlx`, `fmt/argument.mlx`,
`fmt/integer.mlx`, `fmt/write.mlx`, `std/src/fmt.mlx`
**Source tests:** `162_bootstrap_fmt_runtime.mlx`,
`163_standard_fmt_runtime.mlx`, `164_standard_fmt_import_runtime.mlx`,
`165_bootstrap_fmt_file_runtime.mlx`, `166_bootstrap_fmt_error_runtime.mlx`,
`169_standard_fmt_generic_args_runtime.mlx`,
`170_standard_fmt_any_struct_runtime.mlx`,
`172_standard_fmt_many_args_runtime.mlx`,
`173_standard_fmt_nested_any_runtime.mlx`

`fmt.xml` fixes a `print(writer, comptime format, args) !void` signature,
specifiers (`{}` default, `{any}`, `{d}` decimal, `{x}`/`{X}` hex, `{b}`
binary, `{o}` octal, `{c}` char, `{s}` string, `{f}` float, `{e}` scientific,
`{p}` pointer), `{{`/`}}` escapes, width/zero-pad/precision syntax
(`{d:8}`, `{d:08}`, `{f:.2}`, `{f:8.2}`), comptime-validated arity/type
checking, `{any}` recursion to a maximum depth of 32 (ellipsis beyond that),
and a custom-formatting hook detected via `@hasDecl(T, "format")`.

The bootstrap writer (`std/bootstrap/fmt/write.mlx`) implements the integer
specifiers (`d`/`x`/`X`/`b`/`o`), `c`, `s`, `p`, `{any}` (including recursive
struct/tuple/slice/array formatting via `writeAggregateAny`/`writeSequenceAny`
with a hard `depth >= 32` `Error.RecursionLimit` check matching the spec's
maximum depth), width and zero-padding. `{f}`/`{e}` (float/scientific) are
recognized as specifier characters but return
`Error.UnsupportedSpecifier` — float formatting is not implemented. There is
no `@hasDecl(T, "format")` custom-formatting hook yet; `{any}` always uses
the built-in aggregate representation.

`std.text` (`std/bootstrap/text.mlx`) builds a line in a fixed buffer
without allocating: `append`, `appendByte`, `appendUnsigned`,
`appendSigned` and `appendHex` each add after `at` and return the new
length, leaving out what does not fit `capacity` (a number's leading
digits are kept). A number's digits are written straight into the line,
last first, so none of them takes the compiler's value arena either
(an array of digits of their own, handed to `append` as a slice, took
24 bytes of it a number; `tests/525_std_drawing_arena_runtime.mlx`
compares every length at every capacity with that code).

Two argument-passing surfaces coexist: an explicit `Argument` (tagged
two-word struct, `printArguments`) used directly in bootstrap code before
Mlx1's reflection is ready to specialize `anytype`,

```mlx
const values = [8]bootstrap.fmt.Argument{
    bootstrap.fmt.string("mlx"),
    bootstrap.fmt.unsigned(42),
    ...
}
```

(`tests/162_bootstrap_fmt_runtime.mlx`, header)

and the spec's `anytype` tuple form (`print(file, format, values: anytype)`),
which is what `std.io.printFmt`/`std.fmt.print` expose and what most `std.*`
runtime tests use:

```mlx
try std.io.printFmt("{s} {o:4} {p}\n", .{ "format", 15, @ptrFromInt(*u8, 255) })
```

(`tests/163_standard_fmt_runtime.mlx`)

`{any}` over a user struct, showing field names and declaration order
retained per spec:

```mlx
const Point = struct {
    x: u8
    y: i16
}

pub fn main() -> !void {
    const point = Point.{ .x = 7, .y = -2 }
    try std.io.printFmt("point={any}\n", .{point})
}
```

(`tests/170_standard_fmt_any_struct_runtime.mlx`)

`164_standard_fmt_import_runtime.mlx` imports `std.fmt`/`std.io` directly
(rather than the aggregate `std` facade) and formats a negative signed value
with zero-padding (`{d:04}`); `165_bootstrap_fmt_file_runtime.mlx` formats
into a real file rather than stdout; `166_bootstrap_fmt_error_runtime.mlx`
exercises the `Error` set (`InvalidFormat`, `MissingArgument`,
`ExtraArgument`, `TypeMismatch`, `UnsupportedSpecifier`, `WriteFailed`,
`RecursionLimit`) on malformed format strings; `169_standard_fmt_generic_args_runtime.mlx`
and `172_standard_fmt_many_args_runtime.mlx` cover the generic-tuple call
convention with named and multiple (8) positional arguments respectively;
`173_standard_fmt_nested_any_runtime.mlx` nests `{any}` structs inside each
other.

## POSIX / Linux (`std.os.linux`, `std.posix`)

**Normative source:** `spec/04-stdlib/posix.xml`
**Implementation:** `std/bootstrap/os/linux.mlx` and
`std/bootstrap/os/linux/{thread,socket,event,system,process}.mlx`,
`std/src/os.mlx`
**Source tests:** `118_bootstrap_std_runtime.mlx`,
`129_bootstrap_linux_runtime.mlx`, `180_linux_futex_runtime.mlx`,
`181_linux_socket_epoll_runtime.mlx`, `185_std_os_linux_runtime.mlx`,
`187_linux_io_uring_runtime.mlx`, `203_bootstrap_pipe_splice_runtime.mlx`

`posix.xml` specifies a "portable POSIX-compatible API surface implemented in
Mlx over target-native backends" (native Mlx programs need no libc), naming
`open close read write pread pwrite lseek fstat mmap munmap mprotect socket
bind listen accept connect send recv sendmsg recvmsg poll clock_gettime
nanosleep pipe dup fcntl ioctl memfd_create ftruncate shm_open getenv
process/thread primitives as supported`, a `WaylandMinimum` list (Unix
sockets, fd-passing, shared memory, pollable descriptors, clocks, page-aligned
mmap, close-on-exec), and per-backend notes for Linux (direct syscalls), BSD
(kqueue/poll), and Brix (native handles, POSIX facade optional).

What exists today is the **Linux raw syscall gateway** (Stage-1 Core), not
yet a portable `std.posix` facade abstracting over multiple backends.
`std/bootstrap/os/linux.mlx` defines the `syscall0`..`syscall6` extern
gateway (`extern("syscall")`, arguments loaded per the x86_64 Linux ABI) plus
the `SYS_*` numbers of every system call the repository makes (x86_64's;
the aarch64 backend translates them, so programs keep no table of their
own):

```mlx
pub extern("syscall") fn syscall3(number: usize, a1: usize, a2: usize, a3: usize) -> isize {}
...
pub const SYS_read: usize = 0
pub const SYS_write: usize = 1
pub const SYS_open: usize = 2
```

(`std/bootstrap/os/linux.mlx`)

Beside them it has the kernel's constants as the system calls take them:
errors negated (`EINTR`, `EAGAIN`, ... as `isize`), `O_*`, `AT_FDCWD`,
`F_*`, `S_IF*`, `PROT_*`/`MAP_*`/`MFD_*`, the signal numbers (`SIGHUP` ...
`SIGWINCH`), `SIG_BLOCK`..., `WNOHANG`..., `CLOCK_*`; and thin wrappers
over raw descriptors (`isize`, -errno on failure): `read`, `write`,
`writeAll` (again after `EINTR`), `close` (a negative descriptor is left
alone), `open`, `openAt`, `ioctl`, `fcntl`, `keepOnExec` (clears
`FD_CLOEXEC` for a child), `setNonBlocking`, `dup`, `dup2`, `pipe`,
`seek`, `truncate`, `getdents`, `unlink`, `makeDirectory`, `chmod`,
`chdir`, `mmap`, `mapShared`/`mapAnonymous`/`munmap`, `memfdCreate`, `getpid`,
`exitGroup`, `sleepMilliseconds`, and `failed` (whether a raw result is
an error rather than an address).

It re-exports nine sub-namespaces, each a thin syscall wrapper module or
the kernel's definitions for one kind of device:

- `os/linux/thread.mlx` — `clone`/`clone3`/`futex` numbers and `CLONE_*`
  flags, plus `futex`/`futexWait`/`futexWake`, `getTid`, `yield`, `exit`,
  `setRobustList`, `registerRestartableSequence`. It explicitly does **not**
  select a public thread handle: "This module intentionally does not select
  a public std.Thread handle, stack policy, or error-propagation model" — see
  the Thread API gap below.
- `os/linux/socket.mlx` — `AF_UNIX`/`AF_INET`/`AF_INET6`,
  `SOCK_STREAM`/`SOCK_DGRAM`, and syscall wrappers `open` (socket),
  `bind`/`listen`/`connect`/`accept`/`accept4`, `send`/`receive`/`sendTo`/
  `receiveFrom`/`sendMessage`/`receiveMessage`, `setOption`/`getOption`,
  `setNonBlocking` (via `fcntl`); Unix sockets by path or abstract name
  (`unixAddress`, `connectUnix`, `listenUnix`), `peerCredentials`
  (`SO_PEERCRED`), and descriptors passed along (`sendWithDescriptors`,
  `receiveWithDescriptors`: `SCM_RIGHTS`, `EINTR` retried, descriptors
  beyond the caller's room closed).
- `os/linux/event.mlx` — raw `poll`, `epollCreate`/`epollControl`/
  `epollWait`, and `io_uring` setup/enter/register wrappers; `poll` records
  in byte arrays (`pollSet`, `pollResult`, `waitReady`); the event loop the
  services share: an epoll set whose descriptors carry a token of the
  caller's (`createEventLoop`, `watch`/`rewatch`/`unwatch`, `waitEvents`
  into `Events`, `eventFlags`, `eventToken`; std.wayland's and std.dbus's
  loops are this one); signals as a descriptor (`signalDescriptor(mask)`
  blocks them, `readSignal`), timers (`createTimer`, `setTimer`), event
  counters (`createCounter`, `addToCounter`, `readCounter`) and inotify
  (`createWatcher`, `addWatch`).
- `os/linux/system.mlx` — `getSystemInfo` (`uname`, filling a `UtsName` of
  six 65-byte fields) and `availableProcessorCount` (via
  `sched_getaffinity`'s returned CPU mask, popcounted by hand).
- `os/linux/process.mlx` — `execve`, `ignoreSignal`/`defaultSignal`
  (`rt_sigaction`), `blockSignals`/`unblockSignals`, `isAlive` (`kill(pid,
  0)`); `fork`, `waitProcess` (`wait4`, `EINTR` retried) with `exitStatus`
  (the code, or 128 plus the signal), `succeeded`, `stopped`,
  `stopSignal`, `continued`; `kill`, `setSession`, `prctl`; signal sets as
  a word (`signalBit`, `changeSignalMask`, `unblockAllSignals`,
  `setSignalHandler`).
- `os/linux/tty.mlx`, `os/linux/fbdev.mlx`, `os/linux/evdev.mlx`,
  `os/linux/drm.mlx` — the kernel's definitions for terminals and virtual
  consoles (`TCGETS`, `TIOCSCTTY`, `KDSETMODE`, `VT_ACTIVATE`, ...), the
  framebuffer (`query` fills a `Screen`), input devices (event records,
  `EV_*`/`KEY_*`/`BTN_*`, the `EVIOCG*` request numbers, `isKeyboard`) and
  KMS (the mode-setting ioctls, PRIME flags, capabilities, formats), which
  mlx-console, ignition and the compositor share.

`tests/359_linux_descriptors_runtime.mlx` (run by
`tests/run_std_modules.sh`) takes a pipe, a timer, a signal and an event
counter through the event loop and poll, passes descriptors over a socket
pair, connects to a Unix socket by path and forks and waits for a child.

A socketpair + non-blocking + epoll round-trip:

```mlx
if socket.socketPair(socket.AF_UNIX, socket.SOCK_STREAM | socket.SOCK_CLOEXEC, 0, &descriptors) != 0 { return 1 }
if socket.setNonBlocking(first) != 0 { return 2 }
const epoll = event.epollCreate(event.EPOLL_CLOEXEC)
if event.epollControl(epoll, event.EPOLL_CTL_ADD, first, @intFromPtr(&registration)) != 0 { return 5 }
```

(`tests/181_linux_socket_epoll_runtime.mlx`)

A futex wait/wake pair (`futexWait` on a mismatched value returns `-11`,
`EAGAIN`, exercising the raw syscall's error path directly):

```mlx
var value: u32 = 7
const mismatch = thread.futexWait(&value, 8, 0, true)
if mismatch != -11 { return 3 }
if thread.futexWake(&value, 1, true) != 0 { return 4 }
```

(`tests/180_linux_futex_runtime.mlx`)

`118_bootstrap_std_runtime.mlx` and `129_bootstrap_linux_runtime.mlx` are
smoke tests over `bootstrap.ranges`/`bootstrap.ascii` and a raw `getpid`
syscall respectively; `185_std_os_linux_runtime.mlx` calls
`std.os.linux.thread.getTid`/`yield` through the Stage-1 Extensions `std`
facade (`std/src/os.mlx` re-exports `linux = @import("../bootstrap/os/linux.mlx")`
directly — there is no separate `std.posix` module file yet, so
`std.os.linux.*` is the only POSIX-shaped surface actually reachable from
`std`); `187_linux_io_uring_runtime.mlx` checks that an invalid
`io_uring_setup` call fails without needing a real ring;
`203_bootstrap_pipe_splice_runtime.mlx` exercises `std.fs`'s `makePipe`/
`splice`/`setPipeSize` wrappers.

## Threads (`std.Thread`) — not yet normative

**Normative source:** `spec/04-stdlib/thread.xml`; flagged as an open gap in
`SPEC_CONFLICTS.md` ("Standard thread API details")

`thread.xml` sketches a high-level lifecycle API — `var thread = try
std.Thread.spawn(allocator, worker, .{arg})`, `join` (waits for completion,
the handle owns target thread resources until joined/detached), `detach`
(transfers cleanup to the runtime/OS and invalidates `join`), explicit
allocation for stacks/control blocks, and ordinary error-union
spawn/join errors — but per `SPEC_CONFLICTS.md`:

> `spec/04-stdlib/thread.xml` fixes the `Thread.spawn(allocator, worker,
> args)` shape and ownership rules at a high level, but does not define the
> `Thread` handle layout, worker return/error propagation, `join` and
> `detach` signatures, stack-size policy, or allocator lifetime
> requirements. Raw target thread primitives may be exposed independently,
> but the high-level API cannot invent these observable contracts.

Consistent with that, there is no `std.Thread` type anywhere under `std/`.
What does exist and is exercised at runtime is the raw Linux thread/futex
syscall layer in `std/bootstrap/os/linux/thread.mlx` (`clone`/`clone3`
constants, `futex`/`futexWait`/`futexWake`, `getTid`, `yield`, `exit`), whose
own header comment says as much: "This module intentionally does not select
a public std.Thread handle, stack policy, or error-propagation model." See
`tests/180_linux_futex_runtime.mlx` and `tests/185_std_os_linux_runtime.mlx`
above for what's actually exercised — `getTid`/`yield`/`futexWait`/
`futexWake` through the raw syscall gateway, not a handle-based spawn/join
API. No fixture calls `clone`/`clone3` to actually spawn an OS thread.

## Tasks (`std.task`)

**Normative source:** `spec/04-stdlib/task.xml`; what the compiler holds a
task's body to: `spec/00-language/threads.xml`, "Tasks"

**Source tests:** `tests/run_tasks.sh` and its programs in
`tests/threads/`

`@import("std.task")` divides a program's work into tasks: blocks that may
run on several threads. A task belongs to a scope and has ended when the
scope has. On x86_64 they run on the threads of a pool and on the thread
that waits for them (`std/src/task/pool.mlx`); on aarch64, where std has
no threads, one after another on the thread that spawns them
(`std/src/task/run.mlx`), with the same promises. Nothing is promised of
the order of two tasks. What a task may capture is refused or allowed by
the compiler.

A scope with one task beside a loop, in the short form:

```mlx
fn render(tiles: []Tile, colours: *const [256]u32) -> !void {
    const table = colours.*
    try task.scope {
        task.spawn {
            try task.checkpoint()
        }
        task.parallel_for(tiles) |*tile| { paint(tile, &table) }
    }
}
```

Results, over bytes that are frozen for all to read:

```mlx
fn total(numbers: []const u64) -> !u64 {
    const frozen = try sync.freezeCopy(u64, shared.heap, numbers)
    const view = frozen.get()
    const middle = view.length / 2
    return try task.scope(u64) |s| {
        const low = s.spawn(u64) { return sum(view[0..middle]) }
        const high = s.spawn(u64) { return sum(view[middle..view.length]) }
        return try low.join() + try high.join()
    }
}
```

- `scope(T) |s| { ... } -> !T` runs its body here and returns when every
  task spawned in it has ended. The first error of a task or of the body
  cancels the others and is the scope's; an error whose handle was joined
  is the joiner's to handle. `scopeAll` cancels nobody, `scopeWith(options,
  T)` takes `Options`.
- `s.spawn(T) { ... } -> Handle(T)`: `join() -> !T` waits and takes the
  result, once (a second time ends the program), `wait()` and `state()`
  say how the task stands. A handle let go is joined by the scope. In a
  scope that names no parameter, `task.spawn` is that scope's.
- `s.cancel()`, or `Options.deadline`: tasks that have not begun do not
  begin, a running one ends where it asks, at `try task.checkpoint()`, at
  a join, at the end of a scope of its own (`Error.Cancelled`).
- `sleep(nanoseconds)` and `ready(descriptor, writable, timeoutMs)` wait
  until the scope is cancelled at the longest, and another thread runs
  meanwhile; so do `std.net`'s calls. `std.io`'s, `std.fs`'s and
  `std.time`'s know of no scope: `ready` before a read of a pipe.
- `parallel_for(items) |*x| { ... }`, `parallel_for_at` (with the index),
  `parallel_try` (whose first error ends the loop), `parallel_range(start,
  end) |i| { ... }`.
- `parallel_reduce(items, identity, map, combine)`: `combine` is
  associative; the result is that of a loop in the items' order.

```mlx
fn larger(a: u32, b: u32) -> u32 { return if a > b { a } else { b } }

fn brightest(tiles: []const Tile) -> u32 {
    return task.parallel_reduce(tiles, 0, |tile| { return tile.*.colour }, larger)
}
```

- `parallel_chunks(items, size) |at, piece| { ... }` hands out pieces of a
  buffer, `parallel_map(source, target, size) |at, source, target| { ... }`
  pieces of a target beside the whole source, for filters that read their
  neighbours. A size of 0, or a source that overlaps its target, ends the
  program with a message.
- `configure(Config)` before the first task: how many threads, how long an
  idle one stays; `workerIndex()`: which of them this is, for a table with
  a row a thread.

What a task's body allocates with the arena's allocator is gone when the
body ends, and after each run of a loop's body; what stays goes into its
result, into its item, or to `std.shared.heap`. The type parameters are
left out where the arguments and the bodies say them. What is refused, and
what to write instead: [`diagnostics-selfhost.md`](diagnostics-selfhost.md),
"Tasks".

### Work beside a loop (`Works`, `Work(T)`, `Port(T)`)

For a loop that takes events (a window's): it starts work, goes on, and
takes what the work made on its own thread.

| | |
|-|-|
| `Works.init()`, `close()` | The works of one loop. `close` cancels every work and joins it. |
| `Works.handle()`, `look()`, `wait(timeoutMs)` | What the loop waits on, whether something was posted since it last looked, and both for a loop that waits for nothing else. |
| `Works.wake()` | The works as another module's loop keeps them (`std.ui.work.attend`). |
| `Work(T).init()` | A place for work with values of type T. |
| `spawn(&works) { return value }` | A task whose value is the one the loop takes. Spawning again cancels what the place ran. |
| `spawnWith(&works) \|out\| { try out.post(value) }` | A task that posts values: parts, progress. |
| `has()`, `take()` | A value waits; the oldest of them, the caller's from there. |
| `takeEnd()` | True once, when the work has ended and its last value was taken: ask it after the values, not `state()`. |
| `state()`, `failure()` | `WorkState` idle, running, done, failed; a failed body's error. |
| `cancel()` | Ends the work; nothing of it is taken, and what was posted ends at once. |
| `task.waited(token)`, `task.posted(token)` | For a loop of another module (`Works.wake().token()`): what to wait on now (negative: nothing), and whether something was posted. |

The bodies are tasks: what they capture and reach is held to the rules
above, and they capture no view, because the function that spawns them
returns first. The example, the wake's cost and the limits:
[`memory-and-concurrency.md`](memory-and-concurrency.md), "Work beside a
loop"; in a window: [`ui.md`](ui.md), "Work beside the window".

### Safe Threads (`Scope.thread`, `std.thread.Thread`)

**Normative source:** `spec/04-stdlib/thread.xml`, "SafeThreads"

A task computes and ends. Work that waits, for a channel, a socket or a
device, gets a thread of its own, which still belongs to a scope:

```mlx
const total = try task.scope(u64) |s| {
    const writer = try s.thread(u64, thread.Options.named("writer")) { return try drain(&lines) }
    try read(&lines)
    return try writer.join()
}
```

(the whole program: `tests/threads/thread_two_ends_runtime.mlx`)

- `s.thread(T, options) { ... } -> SpawnError!Thread(T)`: `Options` has a
  name, the sizes of the stack (1 MiB) and of the value arena (1 GiB, of
  which only what is used is memory), and `stopMs`.
- `Thread(T)`: `join() -> !T` waits and takes the result, once; `cancel()`
  asks this thread alone to stop; `state()`. A handle let go is joined by
  the scope.
- The block takes copies and owners. What several threads use goes behind
  a `std.sync.Shared(...)`, a clone for each.
- When the scope's body and its tasks are done, what still runs is asked
  to stop: its waits for other threads end with `Error.Cancelled`, and so
  do those in the kernel that std makes for the code of a scope,
  `task.checkpoint()` says it, the scopes it opened are cancelled. A thread that has not ended `stopMs` milliseconds
  later (5,000 when none are given) ends the program: status 70 and a
  report with its name and the line it was started at.
- What it may not reach (`MLX-E7008`, `MLX-E7012`):
  [`diagnostics-selfhost.md`](diagnostics-selfhost.md), "Safe Threads".
- On x86_64, Linux and brixOS; elsewhere the call does not compile.

### Watching a program's tasks (`MLX_TASKS=1`, `std.taskwatch`)

**Normative source:** `spec/04-stdlib/task.xml`, "Watching"

A program that runs with `MLX_TASKS=1` shows what its threads and tasks do
to the other programs of its user: `mlx-codemap tasks` prints it,
Observatory's *Threads* draws it while the program runs. From its first
scope or loop on it keeps, in memory it shares, a record for each thread
(what it does now, since when, for which lock or task it waits, the typed
locks it holds), each live task (where it was spawned, by which task, on
which thread it ran and for how long), each open scope and each Safe Thread under
the scope it was started on (its name, how it goes, until it is joined); per
place of the source how often and how long; and what was lost (an item left
in a closed channel, a result nobody took). `std.taskwatch` reads it: it maps the
memory without the right to write, copies a record and takes the copy when
its sequence word did not change meanwhile, so the program waits for
nobody. The shared memory is brixOS's memory object behind the node
`/temporary/mlx/tasks/PROGRAM-PID`, on Linux a file in
`$XDG_RUNTIME_DIR/mlx/tasks` that only the user may read (the superuser
too, as every file). A handle on brixOS has no right to write; on Linux
the same user could change the file's mode and write into it, which spoils
the picture, and no number in it leads the program or a reader out of its
tables. `tests/990_task_watch_runtime.mlx` reads a known tree
of tasks, waits and locks from another process,
`tests/991_task_watch_readers_runtime.mlx` holds readers that come, go and
are killed to whole records of a busy program,
`tests/992_task_watch_ends_runtime.mlx` kills, crashes and forks the
program and writes over its picture,
`tests/993_task_watch_threads_runtime.mlx` reads its Safe Threads, and
`tests/994_task_watch_lasts_runtime.mlx` holds what the watch leaves in a
thread's arena to nothing and its reader to broken program files. What
they share, the test started again as a watched process and a word to it
and back, is `tests/support/task_watch.mlx`.

`tools/check_codemap_tasks.sh` holds the printed text to the same, on two
programs that stand still: `tests/support/task_watch_crew.mlx`, whose owner
sleeps until its crew's one piece is done, and
`tests/support/task_watch_ring.mlx`, whose main thread has a lock and joins
the task that wants it. The compiler refuses the second (`MLX-E7016`) and
std.sync ends a program that does it, so it goes past both in `unsafe`.

### What the pool's tests hold

`tests/run_std_modules.sh` runs each of them once. `tools/check_std_task.sh`
runs all but 971 and 972 several times, since a race shows in some runs
only: at `-O0` and `-O2`, held to one processor, and part of them under
`MLX_LEAK_CHECK=1`, `MLX_THREAD_CHECK=1` and `MLX_TASKS=1`.

The pool by its raw interface (`std/src/task/raw.mlx`; most of these tests
start their jobs with `tests/support/task_raw.mlx`):

- `tests/955_task_pool_jobs_runtime.mlx`: a million jobs, joined in the
  order of their spawns, the other way round and by the scope's end, and
  jobs in jobs 24 deep. Every result is exact, and at the end no record is
  in use.
- `tests/956_task_scopes_cancel_runtime.mlx`: scopes in scopes and their
  cancel. A job that never began is dropped once, one that was told of its
  cancel can still clean up, the scope's error is that of the job that
  failed first, and a wait in the kernel ends at the cancel whenever it
  comes.
- `tests/957_task_pool_workers_runtime.mlx`: workers retire when nothing is
  queued and come back when something is; those that wait in the kernel or
  in a join are replaced; a pool that may have no thread runs every job in
  the thread that spawned it.
- `tests/958_task_ranges_runtime.mlx`: the ranges behind the loops. Every
  item runs once, and what the parts gather is merged in the order of the
  items.
- `tests/959_shared_heap_cache_runtime.mlx`: `std.shared.heap`'s cache a
  thread. No two blocks that are out overlap, the count of live bytes is
  exact, and hundreds of threads one after another take no new slab.
- `tests/960_task_pool_process_runtime.mlx`: a worker takes none of the
  process's signals, and the child of a fork has a pool and scopes of its
  own, whatever the other threads were in the middle of.
- `tests/961_task_pool_straits_runtime.mlx`: a thief that stops in the
  middle of a steal, a joiner too deep in its stack to help, no memory for
  a thread or for a record: no job runs twice and none is lost.
- `tests/962_task_pool_storm_runtime.mlx`: all of it at once, from seven
  threads, and then the process ends in the middle of it.
- `tests/963_task_deque_runtime.mlx`: the deque alone, its owner against
  three thieves over two or three entries, and its buffer replaced under
  them.
- `tests/970_task_crew_runtime.mlx` and
  `tests/977_task_crew_in_tasks_runtime.mlx`: crews. The pieces begin in
  order, no more at once than there are seats and one for the owner, and
  each is done when `until` or `close` returns, also for crews that tasks
  open where no other worker is there to help.
- `tests/971_task_record_generations_runtime.mlx`: a record that has had
  all 2^32 generations is not used again, so an old entry never names a
  new job.

`std.task` as a program uses it:

- `tests/964_task_one_processor_runtime.mlx`: a task queued at any step of
  a worker's way to its sleep is run, on one processor, with workers that
  retire after a millisecond and with none.
- `tests/965_task_outcomes_runtime.mlx`: what a scope and a loop answer
  when several tasks fail, are cancelled or run past a deadline at the same
  time.
- `tests/966_task_cancel_waits_runtime.mlx`: the waits in the kernel that
  std makes (accept, receive, a pipe, a sleep, a name server that does not
  answer) end at the scope's cancel, and without one nothing is lost.
- `tests/967_task_join_recursion_runtime.mlx`: a scope in each level of a
  recursion, 200 levels straight down and 2^14 tasks at the bottom of a
  tree.
- `tests/968_task_typed_storm_runtime.mlx`: owners moved into tasks and
  back, failing siblings and cancels at any moment. Every owner is given up
  exactly once.
- `tests/969_task_arena_retires_runtime.mlx`: ten million runs of a loop
  that each make a value of 1 KiB hold no more than one run's for each
  thread, and after a burst of work the workers have ended within two
  seconds.
- `tests/972_scope_inside_turns_runtime.mlx`: a loop of turns begun before
  a scope turns in its body. What the arena held when the scope was opened
  stays, what the body made since is given back.
- `tests/975_task_grain_measured_runtime.mlx`: a loop without a grain
  measures it while it runs. One slow item at the start does not leave it
  with a grain of one, and slow items at the end are not held back by one
  thread.
- `tests/978_task_fork_at_first_scope_runtime.mlx`: a fork while another
  thread opens the program's first scope. The child opens scopes, loops and
  crews of its own.
- `tests/979_task_short_waits_runtime.mlx`: a sleep of 100 microseconds is
  over before a millisecond is, and none is over too soon.

## URIs (`std.uri`)

**Normative source:** none yet (RFC 3986)

`std/src/uri.mlx` splits a URI reference into its parts (`parse(text,
&uri)`: scheme, userinfo, host with an IPv6 literal's brackets, port,
path, query, fragment, each with whether it is there; a port that is not
digits, a space, a control character or a broken `%XX` is refused),
resolves a reference against a base (`resolve(&base, reference, out)`,
RFC 3986 5.2 with `removeDotSegments`; 0 when it does not fit), writes a
URI back (`write`, `writeNormalized` with the scheme and host in lower
case and a default port left out, `writeTarget` for a request's path and
query, `writeHostHeader`), knows the default ports (`portOf`,
`defaultPort`, `usesDefaultPort`, `hostName`, `sameOrigin`, `isHttp`,
`isHttps`), percent-codes (`decode` with `+` as a space when asked,
`encode` with what to keep, `PATH_ALLOWED`, `QUERY_ALLOWED`) and walks a
query's pairs (`nextPair`). It allocates nothing: a `Uri` borrows its
text. `tests/380_uri_message_runtime.mlx` checks RFC 3986 5.4's
examples among others.

## Public-key arithmetic (`std.crypto.mpi`, `std.crypto.rsa`)

**Source tests:** `384_crypto_mpi_rsa_runtime.mlx` and
`410_crypto_rsa_sizes_runtime.mlx` (keys of a few bits to 16384); the rest of
std.crypto against its standards' vectors in `362_crypto_symmetric_runtime.mlx`
(HMAC, HKDF, PBKDF2, AES, GCM, key wrap, ChaCha20-Poly1305) and
`363_crypto_public_key_runtime.mlx` (X25519, Ed25519, ECDSA and ECDH on P-256,
P-384 and P-521); its two implementations, the processor's and Mlx's,
against each other in `840_crypto_machine_runtime.mlx` ("What the processor
does itself" below); std.asn1 and std.x509 on a small PKI in
`364_x509_runtime.mlx`, and on chains as servers send them (a root's
cross-signed copy, expired, after the root's intermediate; two
intermediates of one name, the first leading nowhere; a root's
distrust-after date; authorities that all sign one another, whose
search stops after `x509.SIGNATURES_MAX` signatures; a root's own basic
constraints, key usage and path length; what `x509.explain` says of
each, control characters of a certificate's names written "?") in
`558_x509_paths_runtime.mlx`, and on chains whose server left an issuer
out, fetched from where the certificate names it (`x509.verifyFetching`,
std.http.issuers; "Issuers a server left out" below) in
`559_x509_aia_runtime.mlx` and `730_issuer_reach_runtime.mlx`; std.sql,
the SQLite-compatible engine under mlx-sqlite3, in
`372_sql_runtime.mlx`

**Normative source:** none yet (RFC 8017 for RSA; `tools/check_gcrypt.sh`
compares the libgcrypt shim, whose limb arithmetic is this module's, with
libgcrypt 1.10)

`std/src/crypto/mpi.mlx` is signed integers of any size, 64-bit limbs in
memory of an `Allocator` (`init`, `deinit`): read from and written as
hexadecimal (`fromHex`, `writeHex`) or big-endian bytes (`fromBytes`,
`toBytes`), `add`, `sub`, `mul` and their `U64` forms, `divRem`
(truncating) and `floorDivRem`, `mod`, `remainderU64`, `compare`,
bits (`bitLength`, `testBit`, `setBit`, `clearBit`, `clearHigh`,
`shiftLeft`, `shiftRight`), `powm` (an odd modulus goes through
std.crypto.bignum's constant-time ladder, so a secret exponent is safe;
`powmPublic` is faster for one that is not), `gcd`, `invm`,
`isProbablePrime` (trial division, then Miller-Rabin with random bases)
and `generatePrime(p, bits, e)` with gcd(p - 1, e) = 1. An operand may
be the result; every operation answers false when memory ran out. The
limb routines (`addLimbs`, `mulLimbs`, `divLimbs`...) are public for
code with limbs of its own.

`std/src/crypto/rsa.mlx` adds to its verification a `PrivateKey`
(`privateKeyInit` from n, e, d and optionally p and q, the CRT's values
worked out and p q = n checked; 6 KB, kept where it was initialized):
`signPkcs1`, `signPss` (a salt given) and `signPssRandom`,
`encryptPkcs1` (`encryptPkcs1With` a padding given) and `decryptPkcs1`,
`encryptOaep` (a seed given) and `encryptOaepRandom` and `decryptOaep`,
and `generateKey(key, allocator, bits, e)`. The private operation runs
by the CRT on std.crypto.bignum and its result is checked with e before
it is given out. Test 384 checks the arithmetic and signatures and
ciphers against values Python computed, and a generated key. A
`PublicKey`'s numbers are on the heap: `publicKeyDeinit` (and
`privateKeyDeinit`, for the public part too) gives them back.

### What the processor does itself (`std.crypto.machine`)

On x86-64 the products modulo P-256's and P-384's primes, 2^255 - 19 and
any odd number, AES, GHASH, ChaCha20, Poly1305 and SHA-1/2 are there in
the processor's own instructions as well as in Mlx. Which of them run is
asked of the processor once (`machine.has`): `WORDS` every x86-64 has,
`SHUFFLE` (SSSE3), `AES` (AES-NI and PCLMULQDQ) and `SHA` most; elsewhere,
and on other processors, the Mlx code runs, with the same results.
`machine.limit` turns features off, for tests.

The functions are in `std/src/crypto/x86_64/*.mlx`: Mlx functions whose
text is [`@asm`](assembly.md), one instruction after another as they were
worked out, with their macros and tables. They work on their caller's
numbers where these lie. The curves' computations, whose points and tables
are more than a function's frame holds, have them in memory of
std.crypto.machine's own (eight areas of 12 KiB, `take` and `give`, wiped
when they are given back), and a thread that finds none free yields until
one is.

What is done with a secret takes the same steps and reads the same memory
whatever the secret is, in both (AES without the processor's instructions
is bitsliced). The curves' functions look at a secret only to refuse it: a
scalar or nonce of 0 or not below the order, a product at infinity, r or s
of 0. What verifies public values may look at them.

`tools/check_crypto.sh` asks tests/support/crypto_answers.mlx thousands of
questions, with the processor's instructions and without, and compares
with OpenSSL (Python's cryptography) and, with `--wycheproof DIRECTORY`,
with Project Wycheproof's vectors. It also runs
tests/support/crypto_secrets.mlx under valgrind, which takes the secrets
for undefined memory and so reports every branch and every address made of
one: only the refusals above may be found.

Two tests hold what these functions leave behind and where their counters
end. `tests/929_crypto_residue_runtime.mlx` (on x86-64) looks through the
stack below its caller for eight bytes in a row of a secret: the last bytes
of a text after ChaCha20-Poly1305, AES-GCM, SHA-256 or HMAC, an HMAC's key,
and an RSA private operation's result modulo q, which would give the key away
beside the signature. None may be there, and `privateKeyDeinit` must leave a
key all zeros. `tests/941_crypto_counters_runtime.mlx` runs ChaCha20's
keystream over the end of a 32-bit counter and of a 64-bit one: it goes on at
0, the same in the processor's instructions and in Mlx. It also wants a PSS
signature said to have a salt of nearly 2^64 bytes refused.

## HTTP (`std.http.*`)

**Normative source:** none yet (the modules follow libsoup's behaviour,
which WebKit's network code expects; `tools/check_soup.sh` compares the C
shim over them with libsoup 3.4)

`std/src/http/` holds HTTP's pieces that do not depend on how bytes move:
`std.http.headers` (header lists, q-values, parameters, the names libsoup
knows), `std.http.date`, `std.http.status`, `std.http.form`,
`std.http.chunked`, `std.http.sniff`, `std.http.psl` (the Public Suffix
List), `std.http.cookie` and `std.http.websocket` (see `std/src/README.md`
for each). `tests/370_http_headers_runtime.mlx` and
`tests/371_http_protocol_runtime.mlx` cover them; `std.http.mime` and
`std.xml.text`'s writing side are `tests/383_mime_xml_text_runtime.mlx`'s.
`std.http.mime` is the other
side of sniffing: the media type of a local file, guessed from the
name's extension (the web's common types, as GIO answers from the
shared-mime-info database, with whether it calls the answer uncertain;
`byName`), from the first bytes (`byData`: signatures, tags, text) or
both (`guess`, g_content_type_guess's rule); test 383.

### Message heads (`std.http.message`)

`std/src/http/message.mlx` reads and writes HTTP/1.1 heads as libsoup
does: `parseRequestLine` (the status a bad one deserves: 400, 505),
`parseStatusLine` (HTTP/1.x and Shoutcast's ICY, the version said even
when the code is bad), `headerLines`/`headerLinesFrom` with `nextHeader`
(continuation lines folded to one space, trailing spaces off, carriage
returns made spaces, lines that are not headers passed over, a head cut
short told by `truncated`), `headEnd` (past the blank line);
`writeRequestLine`, `writeStatusLine`, `writeHeader`, `writeHeadEnd`;
`framingOf` (chunked, Content-Length, to the connection's end, or no
body), `responseHasNoBody`; and the rules of redirects as libsoup
follows them (`redirectOf`: 303, and 302 of an unsafe method, and 301 of
a POST as a GET; 301, 302, 307 and 308 of a safe method as they are;
`isSafeMethod`, `MAX_REDIRECTS`). mlx-soup's soup_headers_parse,
soup_headers_parse_request, soup_headers_parse_status_line and the
session's redirect handler are over it; test 380 checks it.

### The client (`std.http.client`)

`std/src/http/client.mlx` is an HTTP/1.1 client for Mlx programs (the
browser Voyager's), on std.net, std.tls and the modules above. A
`Session` (`init`, `deinit`) keeps up to eight connections by scheme,
host and port and reuses them while they stay open; `request(&session,
&req, &response)` (`get`, `post`) sends a `Request` (method, URL, extra
header lines, a body) and gives a `Response`: the status, version and
phrase, the head as it came (`header(&response, name, folded, &value)`
finds one), the body with gzip or deflate undone (`body`), the URL it
came from and how many redirects were followed (`freeResponse` gives the
memory back). It follows redirects as libsoup does (`std.http.message`,
up to `maxRedirects`), answers a 401's Basic or Digest challenge once
with what the `setCredentials` callback gives for the host and realm and
keeps the credentials for the host's later requests, sends the cookies
of a jar and takes the ones set (`setCookieJar`), rewrites http:// to
https:// for hosts an enforcer knows (`setHsts`), reads bodies framed by
Content-Length, chunks (trailers passed over) or the connection's end,
passes over informational responses, and reads no body for HEAD, 1xx,
204 and 304. https:// runs on std.tls with ALPN http/1.1, the server's
chain verified against the system's CA bundle (std.platform's
`CA_CERTIFICATES`: `/etc/ssl/certs/ca-certificates.crt` on Linux,
`/system/settings/certificates` on brixOS, loaded when first needed) or a
trust store given (`setTrustStore`), and refused otherwise unless
`insecure` is set (why in `tlsFailure` and `certificateFlags`, in words
in `tlsReason`: "certificate: unknown authority (GTS Root R1)"). An
intermediate certificate the server left out is fetched from the http://
address its certificate names (`fetchIssuers`, on unless a program sets
it false; never for an `insecure` session; `std.http.issuers` below),
and the reason says when it could not be ("certificate: unknown
authority (WR2); the issuer could not be fetched from pki.goog (status
404)"). https://
goes through an HTTP proxy by CONNECT when the session is given one
(`setProxy`, `clearProxy`; `std.http.proxy` below): the TLS handshake,
its server name the origin's, runs in the tunnel, and the connection is
kept by the origin as any other. A session reads no proxy settings by
itself: a program opts in. Each wait on the network takes at most
`timeoutMs` (30 s); a body past `maxBody` (64 MiB) is `Error.tooLarge`.
The errors name what went wrong: `badUrl`, `resolve`, `connect`, `tls`,
`send`, `receive`, `malformed`, `tooManyRedirects`, `noMemory`,
`stopped`, and `proxy` (the proxy did not open the tunnel: its status in
`proxyStatus`, 407 when it wants credentials, 0 when its answer was not
HTTP). Everything is synchronous. `tests/382_http_client_runtime.mlx`
runs a session against a server of its own in a child process on the
loopback.

`tests/681_http_client_limits_runtime.mlx` sets a server against it that
breaks the limits an answer is read under. A head past 64 KiB, a
Content-Length of 2^64 or of more than 64 bytes, two that differ, and a
Transfer-Encoding whose `chunked` comes too late to be seen are `malformed`,
so no byte of one answer is taken for the head of the next; a gzip body of a
few KiB that inflates past `maxBody` is `tooLarge`, and one of exactly
`maxBody` is read. On a kept connection that the server closes instead of
answering, a GET is asked again on a new one, a POST and a PUT are not.

### Many requests at once (`std.http.engine`)

`std/src/http/engine.mlx` is the client of a program with many requests on
their way (the browser's port of WebKit: `projects/webkit/PORT.md`,
"Network"): one engine for the process, requests started from any thread,
their answers told in callbacks (`Handler`: `head`, `data` as often as it
takes, `done` once). HTTP/2 where the server agrees on it by ALPN, HTTP/1.1
elsewhere. Redirects, cookies and caches are its caller's.

- *Connections* belong to an origin: scheme, host, port, proxy and the
  partition the caller names (a browser: the site of the page). HTTP/2 has
  one of an origin, HTTP/1.1 six (`SIX`), all together `CONNECTIONS` at
  most; idle ones are closed after a while. A connection the server closed
  meanwhile is replaced, and the request on it sent again when repeating it
  does no harm (RFC 9110 9.2.2: a GET, never a POST that may have
  arrived). A certificate that names other hosts too does not make one
  host's connection another's.
- *Threads*: one (`run`) moves the bytes of every connection and calls the
  handlers, which must not wait; up to 32 (`serve`), as many as are needed,
  open connections (names, handshakes, a proxy's CONNECT) and do what the
  program gives them (`work`). A request that waits for its answer holds
  none. The program makes the threads when `Threads.spawn` asks.
- *What is not read* does not come: `consumed(x, count)` says that bytes
  were used, and a stream's window (HTTP/1.1: the socket) waits for that.
- `cancel` frees the stream at once (HTTP/2) or closes the connection
  (HTTP/1.1); `prioritize` changes the urgency (RFC 9218's, 0 to 7) of a
  request on its way; `preconnect` opens a connection for one to come.

Under it, each without a socket and usable alone: `std.http.http2` (RFC
9113: streams, flow control with a window of 6 MiB for a stream and 16 MiB
for a connection, priorities; limits on what a server may cost: header
blocks and CONTINUATION frames, and a budget for frames that bring
nothing, resets, settings and pings among them), `std.http.hpack` (RFC
7541, the decoded list bounded), `std.http.http1` (answers read as their
bytes come), `std.http.coding` (gzip and deflate undone in pieces),
`std.http.buffer`, and `std.http.secure` (the TLS handshake, which
std.http.client uses too). A body whose Content-Length has arrived is
whole, also when the server resets the stream then instead of ending it.

Tests: `820_http_hpack_runtime.mlx` (RFC 7541's examples),
`821_http_http2_runtime.mlx` (frames made by hand, hostile ones among
them), `823_http_http1_runtime.mlx`, `824_http_engine_runtime.mlx` and
`833_http_engine_resumed_runtime.mlx` (against `tests/support/http_server.mlx`,
a server of both protocols in processes of its own),
`825_http_coding_runtime.mlx`.

`tests/843_http_http2_hostile_runtime.mlx` runs `std.http.http2` under a
server that means harm. On hundreds of connections requests are opened, read,
reprioritized and cancelled, also from within a head, while right and wrong
frames come in pieces of any size, bits are turned and memory runs out. No
request may hear anything before its head or after its end, or end twice, nor,
where no bit was turned, get another's bytes; no byte is read or written
outside its memory, and nothing is left when the connection is freed. A seed
and a number of rounds as arguments run more of it.

The WebKit port's layer over the engine (`projects/webkit/port/mlx/http.mlx`
and its cache on disk, `httpcache.mlx`; "Network" in
[PORT.md](../../projects/webkit/PORT.md)) is tested without WebKit.
`tests/842_webkit_port_requests_runtime.mlx` asks for one URL a thousand
times at once while the first answers go to the cache's files, and every
request must be answered: one that waits for an answer to be stored may hold
no worker, since storing it takes one.
`tests/794_http_cache_wide_numbers_runtime.mlx` holds the cache to numbers at
the ends of 64 bits: an `Age` of 26 digits is older than any lifetime, and an
entry whose file says lengths that add up only modulo 2^64, or a request time
of -2^63, is no entry; a fresh one beside them stays one.

### Proxies (`std.http.proxy`)

`std/src/http/proxy.mlx` is the HTTP proxy that connections to TLS
origins (https:, wss:) go through by CONNECT (RFC 9110, 9.3.6). `parse`
reads curl's `https_proxy` form, `http://[user:password@]host[:port]`
(the scheme may be left out, the port is then 1080, the user and
password are percent-decoded into a Basic token sent as
Proxy-Authorization; https:// and SOCKS proxies are refused).
`setBypass` takes no_proxy's list as curl and GLib's
GSimpleProxyResolver read it (`compiler/libc/glib/proxyresolver.mlx`):
entries apart by commas or blanks; `*` alone is every host; a name is
that host and its subdomains (a leading `.` or `*.` changes nothing),
with `:PORT` only on that port; an IPv4 or IPv6 address (with or without
brackets) is that address, with `/BITS` a CIDR range; names are compared
without regard to case and never looked up. `bypasses` and `appliesTo`
answer for a host and port. `fromEnvironment` reads `https_proxy` (else
`HTTPS_PROXY`) and `no_proxy` (else `NO_PROXY`) from an environment;
`fromSystem` is the system's settings: on brixOS its own file first,
std.platform's `PROXY` (`/system/settings/proxy`, lines `https URL` and
`none LIST`, `#` a comment; `readSettings`), then the environment over
it; on Linux the environment alone. `open(p, host, port, timeoutMs,
&opened)` makes a connection: to the host itself when `p` is null or
does not apply, else to the proxy with the tunnel asked for (`CONNECT
host:port`, a `Host` of the same, the credentials) and its answer read
to its blank line and no further; the `Outcome` is `connected` (with
`tunnelled`), `resolve`, `connect` or `proxy` (the answer's status in
`status`). std.http.client, the WebKit port's https and wss
(`projects/webkit/port/mlx/proxy.mlx`) and brixOS's wget use it.
`tests/547_http_proxy_runtime.mlx` checks the parsing, the lists, the
environment and the settings file, then a session through a CONNECT
relay of its own (credentials, 407, 405, an answer that is not HTTP,
hosts that go direct, a TLS server that asks for P-384 by a
HelloRetryRequest).

### Certificates verified before (`std.x509`, `std.x509.verified`)

`x509.verifyServer(store, chain, &count, room, host, moment, issuers)` is
what std.tls verifies a server's chain with: `verifyPath`, or
`verifyFetching` with `issuers`, and the same flags; but what verified a
short while ago is answered from memory. Two things are remembered, for
all of the process's threads:

- that a chain verified with nothing wrong. The key is the SHA-256 of
  everything that goes into the verification but the time: the
  certificates the server sent, exactly and in their order, the host,
  the store's anchors with their distrust-after dates
  (`TrustStore.identity`), the rules' version, whether issuers may be
  fetched. It holds for 30 minutes at most, never outside the time in
  which every certificate of its path is valid (the anchor among them),
  and not when the clock was set back; 256 chains, the one used longest
  ago goes first;
- that a CA certificate was signed by its issuer's key, 128 of them. A
  chain never seen under an intermediate seen before costs one signature.

What did not verify is verified anew every time, and the signature a
server makes in the handshake is not among these: it is checked in every
full handshake. `x509.forgetVerified()` forgets all of it, the issuers
fetched too; `x509.signaturesChecked()` counts the signatures the process
has checked. `verifyPath`, `verifyChain` and `verifyFetching` ask no
chain from memory (a CA's signature they do). Test
`830_x509_remembered_runtime.mlx`.

### Sessions taken up again (`std.tls`, `std.tls.sessions`)

`tls.setResumption(client, owner, partition, port)`, before `tls.start`,
lets a connection offer a session the server gave an earlier one, and
keeps those this one gets. A server that takes it up sends no
certificate and no signature; in TLS 1.2 a round trip goes, too.
`tls.wasResumed` says so, `tls.peerCertificate` gives the certificates of
the handshake the session goes back to. It is off unless asked for, and
without a trust store and a server name.

- *Whose a session is.* It is found by the host, the port, the owner, the
  partition, the trust store (`TrustStore.identity`) and whether issuers
  are fetched. `owner` is a number of the caller's (a private window, a
  profile; 0 for none), `partition` the site a request is made for: a
  ticket is a name the server gave this client, and must not tie its
  visits from two sites together.
- *Which are kept.* Those of a connection whose chain verified with
  nothing wrong; not of one the caller accepted against its flags; in TLS
  1.2 only with the extended master secret.
- *How long.* What the server says, at most seven days (TLS 1.2: a day),
  and never more than seven days after the server last showed its
  certificate, however often it was resumed since; by the clock and by
  the monotonic clock, and not when the clock was set back. Before one is
  offered its chain must be good still (`x509.stillVerified`: from
  memory, or verified again). A server that comes with another
  certificate, and a handshake that fails, drop the host's sessions.
- *TLS 1.3* uses a ticket once, with a new key exchange each time
  (psk_dhe_ke); nothing is sent before the server answers (no 0-RTT). TLS
  1.2's tickets and session ids are used until a newer one comes.
- 256 are kept, eight of a key, in memory only, wiped when they go.
  `tls.forgetSessions(owner)` lets go of an owner's,
  `tls.forgetEverything()` of all of them, the verified chains and the
  fetched issuers. A connection open at that moment keeps none after it.

It also remembers which group a server asked for with a
HelloRetryRequest, so that the next hello has that key share and the round
trip is saved.

A whole handshake of TLS 1.2 takes two round trips; `tls.setFalseStart`
saves the second (RFC 7918). The connection is `connected` once the
server's certificate and signature were checked, and what is written goes
with our Finished; `tls.isEarly` says that the server's is still to come.
Nothing received is given out before it came and was right. Only with a
server that chose a protocol by ALPN. std.http's connections ask for it.

Tests `831_tls_sessions_runtime.mlx` (the table) and
`832_tls_resumed_runtime.mlx` (against std.tls.server and answers made by
hand); `833_http_engine_resumed_runtime.mlx` (std.http.engine's
connections, for one partition and another); `tools/check_tls.sh` against
OpenSSL.

### Handshakes the client refuses (`std.tls`)

`tests/683_tls_key_change_runtime.mlx` answers std.tls's client with
handshakes made by hand. A message that changes the keys ends its record (RFC
8446 5.1), so an EncryptedExtensions that follows the ServerHello in the same
plaintext record is `unexpected_message`; accepted, it would be a part of the
handshake that was never encrypted. After a HelloRetryRequest the ServerHello
must keep to it (4.1.4): another suite or another group is
`illegal_parameter`, and so is a key share of group 0, which was never
offered. The answers beside them that are right still move the handshake on,
and a message in records of a byte each costs what its bytes cost, not their
square.

### Issuers a server left out (`std.x509`, `std.tls`, `std.http.issuers`)

A server is to send every certificate between its own and a root; some
leave an intermediate out, and its certificate then says where the
issuer's is offered (the authorityInfoAccess extension's caIssuers, an
http:// address; `x509.caIssuers(&certificate, n, &range)` reads the
n-th). `x509.verifyPath` and `verifyChain` search with what the server
sent and the trust store alone. `x509.verifyFetching(store, chain,
&count, room, host, moment, &issuers)` is the same search for a chain
with room for more: when it found no path to an anchor, it asks the
fetcher of `issuers` (`issuersInit(&issuers, allocator, fetcher)`,
`issuersFree`) for the issuer of the certificate the path stopped at,
lets what came join the chain's candidates (`count` grows) and searches
again. std.x509 imports no HTTP: the fetcher is an interface,
`x509.IssuerFetcher` (a context and `fetch(context, url, &answer) ->
Fetched`: `answer` with the bytes in the room given, `redirect` with the
new address there, or `noConnection`, `timeout`, `noAnswer`, `status`,
`tooLarge`, `refused`, `tooNear`), which the layer above fills. The
rules are std.x509's, whatever the fetcher:

- nothing is fetched when a path to an anchor was found, also one with
  something wrong (expired, the wrong name), nor for a certificate that
  names itself as its issuer, nor after the search gave up or met an
  anchor that distrusts the chain;
- only an http:// address (`issuerAddressAllowed`): never https or
  another scheme, whether the certificate or a redirect names it, no
  user or password, at most `ISSUER_URL_MAX` (512) bytes, printable
  ASCII without blanks or backslashes;
- at most `FETCHES_MAX` (4) fetches for one chain, a redirect counting
  as one and held to the same rules; no address is asked twice, so a
  certificate that names its own address, two that name each other and
  a redirect in a circle end the fetching. The time of one is the
  fetcher's to bound; none begins later than `FETCH_TIME_MS` (ten
  seconds) after the chain's first;
- an answer of at most `FETCH_BYTES_MAX` (64 KiB): a certificate in DER,
  several, or a certs-only PKCS #7 (application/pkix-cert,
  application/pkcs7-mime), PEM of either tolerated
  (`x509.certificatesIn`). Of it only what may have issued the
  certificate asked for is taken (and, of a PKCS #7, what may have
  issued those), and nothing the chain has already;
- a fetched certificate is trusted for nothing: it is a candidate like
  one the server sent, and the path must still end at an anchor of the
  store and pass every check (dates, constraints, key usages, the
  anchor's distrust). The `SIGNATURES_MAX` signatures of a search are
  for all the searches of one chain together.

An issuer that was fetched and then stood on a path with nothing wrong
is kept for the life of the process (16 certificates, 32 KiB;
`keptIssuers`, `forgetIssuers`) and tried before the network the next
time, a candidate like any other. `x509.explainFetching` says what `explain`
says and, when no authority was found, what became of the fetching:
"unknown authority (WR2); the issuer could not be fetched from pki.goog
(no connection)" (or "no answer in time", "status 404", "more than 64
KiB", "no answer that is HTTP"), "; what pki.goog sent for the issuer is
not a certificate", "; the certificate fetched from pki.goog is not the
issuer", "; the issuer's address is not http://", "; the issuer's
address has a user or password in it", "; the issuer's address redirects
to one asked already", "; no more than 4 issuers are fetched for a
chain", "; fetching its issuers took too long", "; the issuer is not
fetched from 192.168.1.1 (an address nearer to this machine than the
server's)"; the host's name with control characters written "?", as the
certificates' names are.

std.tls checks the server's chain with it once the client has a fetcher
(`tls.setIssuerFetcher(&client, fetcher)`; `issuerCount` says how many
issuers joined, `explainCertificate` the words above); without one
nothing is fetched. `std/src/http/issuers.mlx` is the fetcher over HTTP
(`issuers.fetcher()`, or `fetcherOf(&f)` for a `Fetcher` with a time and
a `server` of its own): one GET on std.net (brixOS's own sockets there)
with `Accept: application/pkix-cert, application/pkcs7-mime` and nothing
of a session's state (no cookies, no credentials, no proxy), the connection
closed after the answer; a redirect is handed back to std.x509 and not
followed; the head at most 8 KiB, the body at most the room (a longer
one given up at its Content-Length, unread); five seconds
(`TIMEOUT_MS`) for the lookup, the connection and the answer together (a
lookup gives each name server half of that, so only one that several
servers leave without an answer takes longer, and nothing is asked
after it).

**Where it asks.** The host is the certificate's choice, and a
certificate that does not verify is anybody's: whoever answers a client's
handshake could have it send a request to a place only the client
reaches. So `issuers.fetch` asks no address nearer to the machine than
the server's: `reachOf(&address)` tells an address out on the network
(`Reach.public`) from a network's own (`network`: 10/8, 172.16/12,
192.168/16, 169.254/16 with a cloud's metadata service, 100.64/10,
multicast; fc00::/7, fe80::/10) and this machine's (`machine`: 127/8,
0/8, ::1), an IPv6 address that carries an IPv4 one (mapped, NAT64,
6to4) counted as that. A server out on the network names only addresses
out there; one on a network of its own may name addresses there too (a
company's authority), one on this machine any. The addresses a name was
looked up to are judged, each before a connection to it, not the name.
`Fetcher.server` says where the server is: std.http.client sets it from
the address it connected to, as the port's WebSockets do; through a
proxy's tunnel the server's address is not known, and the default holds
(`Reach.public`). And no port below 1024 but 80 is asked, so no other
service's.

std.http.client's sessions use it (`fetchIssuers`), and so do wget and
the WebKit port's loader with no change of their own; the port's
WebSockets set it on their std.tls client. What is left is what a
browser does: a server can make its client send this one GET, without a
body or credentials, to an http:// address as far away as itself, and
learns nothing of the answer. A program for which that is too much sets
`fetchIssuers` false (brixOS's logpush does) or no fetcher.

`tests/559_x509_aia_runtime.mlx` checks the rules with a fetcher of its
own, std.http.issuers against a server in a child process (lengths,
chunks, the connection's end, 404, too large, slow, cut short,
redirects) and a session against a TLS server that sends only its own
certificate; `tests/730_issuer_reach_runtime.mlx` checks which addresses
are near, and that a listener on 127.0.0.1 gets no connection for a
server that is not on this machine;
`tests/731_x509_answer_hostile_runtime.mlx` reads answers with hostile
bytes in them, nothing mapped past them; `tools/check_tls.sh` runs
std.tls against `openssl s_server` with the leaf alone and `tools/tls-test/issuers.mlx` on
127.0.0.1 offering the issuer (found as DER, PEM and PKCS #7 and behind
a redirect, missing, too large, slow, another certificate, a
certificate that names its own address, a redirect in a circle, https
and credentials not asked, nor an address nearer than the server's), and
wget against the same.

### Authentication (`std.http.auth`)

`std/src/http/auth.mlx` is HTTP authentication (RFC 7235) as libsoup does
it, allocating nothing:

- `challenges(header)` and `nextChallenge(&it, &challenge)` tell the
  challenges of a `WWW-Authenticate` or `Proxy-Authenticate` value apart
  (an item that is a scheme alone, or a scheme and its first parameter,
  starts one); `schemeIs(challenge, "Digest")`, `paramsOf(challenge,
  scheme)`, and `findParam(params, name, out, &length)` (the first of
  that name, unquoted; `Found.bare` for a name alone).
- Basic (RFC 7617): `basicToken(user, password, out)` (the base64 of
  `user:password`, in ISO-8859-1 when every character has a code there,
  as libsoup's `g_convert` makes it; `basicTokenRoom` sizes `out`),
  `writeBasic(sink, token)`, `basicSpace(path)` (the directory a Basic
  realm covers).
- Digest (RFC 7616, MD5 and MD5-sess, `qop=auth`): `digestChallenge(params,
  &d)` reads a `DigestChallenge` (realm, nonce, opaque, domain, algorithm,
  the qop options, stale; false when it cannot be answered), `hexUrp`,
  `hexA1`, `digestResponse(method, uri, &a1, qopAuth, nonce, cnonce, nc,
  &out)` (RFC 2617's request-digest), `clientNonce`, `nonceCountHex` and
  `nonceCountOf`, `writeDigest(sink, &credentials)` (the Authorization
  value as libsoup writes it: `username`, `realm`, `nonce`, `uri`,
  `algorithm`, `response`, `opaque`, `cnonce`, `nc`, `qop`),
  `nextDomainItem` and `withoutTrailingSlash` for a challenge's `domain`.
  A server checks a response with the same `digestResponse`.

`tests/376_http_auth_runtime.mlx` checks RFC 2617's example (Mufasa's
response `6629fae49393a05397450978507c4ef1`), RFC 7617's token, the
challenge splitting and the written values; mlx-soup's `SoupAuthBasic`,
`SoupAuthDigest`, auth manager and auth domains (compiler/libc/soup) are
over it.

### Cookies (`std.http.cookie`, `std.http.cookiejar`)

`std/src/http/cookie.mlx` is a cookie (RFC 6265) as libsoup reads,
writes and matches one. A `Cookie` has a name, value, domain and path
(the last two may be absent), an expiry in seconds since the Unix epoch
(none for a session cookie), Secure, HttpOnly and `SameSite` (none, lax,
strict, or unset when the cookie does not say); it owns its texts (one block of an allocator, `cookieFree`) or
borrows them (`view`). `parseSetCookie(allocator, text, hasOrigin, host,
path, now, &out)` reads a Set-Cookie value with libsoup's rules: Max-Age
and Expires in order, the last one winning; a domain needing a dot past
its first character and getting one before it unless it is an address;
the origin's host having to be in the domain; the default path from the
request's. `write`/`writeSetCookie`/`writeCookieHeader` write it back
(`expires=` in the cookie date form, `path=`, `domain=`, `SameSite=`,
`secure`, `HttpOnly`). `hostMatches`, `pathMatches`, `defaultPath`,
`appliesTo(cookie, https, path, now)`, `equal` (name, value, path),
`isExpired`, `setMaxAge`, `isIpAddress`; `nameAndValue`, `nextAttribute`
and `value` are the syntax alone.

`std/src/http/cookiejar.mlx` is the jar: `init(&jar, allocator)`,
`setCookie(&jar, header, &origin, hasFirstParty, firstPartyHost, now)`
and `addCookie` take a cookie by the jar's `policy` (`Policy.always`,
`never`, `noThirdParty`, `grandfatheredThirdParty`: a third party is one
whose registrable domain, by the Public Suffix List, is not the first
party's; `baseDomain`) and libsoup's rules (no public suffixes, no
Secure cookie from http, SameSite=None only with Secure, the `__Secure-`
and `__Host-` prefixes, no control characters, 4096 bytes), replacing
one of the same name and path or dropping an expired one; `cookiesFor(&jar,
&request, now, &found)` gives those that go with a `Request` (host,
normalized path, https, for HTTP or a script, a safe method, a top-level
navigation, the top-level site and the site for cookies for SameSite, which
compares registrable domains),
longest paths first then the oldest, as `writeCookieHeader` lists them;
`deleteCookie`, `next` with an `Iterator`, `count`; `onChanged(&jar,
callback, context)` is told of each change with the cookie before and
after. The Mozilla cookies.txt form (`#HttpOnly_` lines, `TRUE`/`FALSE`
flags, expiry, SameSite last): `loadText`, `writeText`, `parseTextLine`,
`writeTextLine`, and `rewriteText` (what SoupCookieJarText writes after a
change).

`tests/377_http_cookies_runtime.mlx` feeds a jar what mlx-soup's
`tests/cookies.c` feeds one and expects the headers libsoup gives;
mlx-soup's SoupCookie, SoupCookieJar, SoupCookieJarText and
SoupCookieJarDB are over these modules.

### Strict Transport Security (`std.http.hsts`)

`std/src/http/hsts.mlx` is HSTS (RFC 6797) as libsoup's enforcer keeps
it. A `Policy` is a domain, its max-age, its expiry (none for a session
policy) and whether it covers subdomains (`policy(domain, maxAge,
includeSubdomains, now)`, `sessionPolicy`, `policyWithExpiry`,
`isSession`, `isExpired`, `equal`, `own`/`policyFree`);
`parseHeader(value, host, now, &out)` reads a Strict-Transport-Security
value strictly (max-age in digits, quoted or not; includeSubDomains
without a value; no parameter twice). An `Enforcer` (`init`, `deinit`,
`onChanged`) keeps host and session policies: `setPolicy` (an expired
one removes the domain's; a changed one is told), `setSessionPolicy`,
`hasValidPolicy`, `includesSubdomains`, `superDomain`, `mustEnforce`
(the host or a domain above it with a policy covering subdomains),
`policyAt`; its file is a line per host policy (`writeText`, `loadText`,
`parseTextLine`). `tests/378_http_hsts_runtime.mlx` checks the headers
of mlx-soup's `tests/hsts.c` and the enforcer's answers; mlx-soup's
SoupHSTSPolicy, SoupHSTSEnforcer and SoupHSTSEnforcerDB are over it.

### Multipart bodies (`std.http.multipart`)

`std/src/http/multipart.mlx` cuts and writes multipart bodies (RFC 2046)
as libsoup does, allocating nothing: `boundaryOf(contentType, out)` (the
boundary of a `multipart/...` Content-Type), `mediaType`, `paramOf`;
`parts(body, boundary)` and `nextPart(&it, &part)` give each part's
header lines (`headers`, and `raw` from the boundary line on) and bytes,
the preamble skipped, `findBoundary` looking as libsoup looks (a body
without a closing boundary is not `wellFormed`); `writePartStart`,
`writeHeader`, `writeHeadersEnd`, `writeClose`, `writeFormDisposition`
(`form-data; name="..."; filename="..."`), `writeContentType` and
`makeBoundary` (the SHA-256 of 8 random bytes, in hex) write one.
mlx-soup's SoupMultipart is over it (its part stream stays GIO's).

### WebSockets (`std.http.websocket`, `std.http.websocket.deflate`)

`std/src/http/websocket.mlx` has RFC 6455's pieces that do not depend on
how bytes move: `makeKey` (16 random bytes to a Sec-WebSocket-Key),
`validKey`, `acceptKey` and `acceptMatches` (the server's
Sec-WebSocket-Accept, compared case aside), `protocolAsked` and
`anyProtocolAsked` (a Sec-WebSocket-Protocol value split at commas and
spaces, as libsoup splits it), `nextExtension` (the elements of a
Sec-WebSocket-Extensions value: name and parameters), frame headers
(`parseHeader`, `writeHeader`), `applyMask` and `validUtf8`.

`std/src/http/websocket/deflate.mlx` is the permessage-deflate extension
(RFC 7692) as libsoup's: an `Extension` (`init`, `deinit`) configured
for a client or a server from an element's parameters
(`server_no_context_takeover`, `client_no_context_takeover`,
`server_max_window_bits`, `client_max_window_bits`; `parseParams`,
`configure`, the `Error` naming what was wrong and `badName` which
parameter), `REQUEST_PARAMS` and `writeResponseParams`; `outgoing`
compresses a message (a sync flush, its 00 00 ff ff taken off, RSV1 set
on the frame's first byte; control frames and empty payloads pass) and
`incoming` inflates a frame (the tail put back at the message's end,
fragments carried, context takeover or not), into `Bytes` of the
extension's allocator (`freeBytes`).

`tests/379_http_multipart_websocket_runtime.mlx` checks the bodies,
keys (RFC 6455's example), headers and compressed messages; mlx-soup's
SoupMultipart, handshake and SoupWebsocketExtensionDeflate are over
them (SoupWebsocketConnection itself stays GIO's).

A few KiB of a compressed message can inflate to several MiB, so an
`Extension` has a limit, `maxMessage` (64 MiB unless it is set).
`tests/682_websocket_deflate_limit_runtime.mlx` holds it: 4 MiB to a receiver
that takes 1 MiB is `tooLarge`, a message of exactly the limit inflates whole,
and so do 8 MiB under the default one, in a buffer that does not grow by a few
KiB at a time.

### Values longer than their reader's room

What a server, a file or the environment says may have more digits than a
word holds, or more bytes than its reader keeps. In these modules such a
value is refused, taken as none, or held at the largest there is; it never
wraps into another valid one and never ends the program.

- `tests/940_net_numbers_of_any_length_runtime.mlx` is about numbers: a host
  that is all digits, as an address of `std.x509`'s and as a TLS server name;
  an IPv6 scope past 32 bits (`std.net`); the ports and ranges of `no_proxy`
  and a proxy URL's port; `max-age` and a cookie's moments under a clock that
  failed (-1); the policies' file written and read again.
- `tests/942_http_parameters_of_any_length_runtime.mlx` is about parameters:
  a challenge's realm and nonce, RFC 5987's coded values, a Content-Type's
  boundary (one cut off would be another boundary), the quoted numbers of
  Strict-Transport-Security and permessage-deflate, a line of the policies'
  file cut off anywhere, and `std.http.client` against a Basic realm of 300
  bytes, which its callback sees as an empty one.
- `tests/794_outside_numbers_runtime.mlx` is about `std.http.hsts` alone: a
  `max-age` of more digits than a word holds is the largest number, as
  libsoup reads it, and a policy that would outlast the last moment there is
  ends at that moment and not at a wrapped one in the past.

## Networking (`std.net`, `std.net.dns`)

**Normative source:** none yet (see the gap below)

`std/src/net.mlx` is TCP over IPv4 and IPv6 on std.linux's socket calls:
an `Address` (family, bytes, port, an IPv6 scope) read from a literal
(`parseAddress`, `parseIpv4`, `parseIpv6` with brackets, an IPv4 tail
and a `%scope`) and written back as inet_ntop writes it
(`writeAddress`), `ipv4(a, b, c, d, port)`, the `sockaddr` both ways;
`connect(&address, timeoutMs)` (non-blocking until connected, then
blocking, TCP_NODELAY set), `listen`, `accept`, `localAddress` (the port
the system picked), `send` (all of it), `receive`, `readable` (with a
timeout), `shutdownWrite`, `shutdown` (both ways, waking a reader
blocked on Linux; brixOS has no such call, so a reader to be stopped
waits in slices and looks at a flag of its own), `close`. `resolve(name, port, found, max,
timeoutMs)` is `std/src/net/dns.mlx`'s (mlxlibc's `getaddrinfo` too):
an address literal and "localhost" answered at once (127.0.0.1, and ::1
only where there are IPv6 sockets), then `/etc/hosts`, then the name servers
of `/etc/resolv.conf` asked over UDP for A and AAAA records (RFC 1035
messages written and read, compression pointers and CNAMEs followed),
IPv4 addresses first. A name written with the root's dot at its end is
the name without it; a query is sent a second time within its timeout
(a datagram may be lost); a server that answers that it cannot look
names up (a server failure, the query refused) is passed over for the
next. `lookup(name, port, found, max, timeoutMs, &why)` is `resolve`
that also says what became of it (`Lookup`: `found`, `no_server`,
`no_answer`, `no_name`, `unable`: the servers that answered cannot look
names up, `bad_name`: the text is no name, and no server was asked,
`cancelled`: below). In a task of `std.task` the scope's cancel and its
deadline end every one of these waits: `connect`, `accept` and `receive`
answer `ECANCELED`, `send` and `readable` false, a lookup `cancelled`.
`tests/381_net_runtime.mlx` checks the addresses, a connection on the
loopback, the DNS messages and the lookups that need no server.

Three modules stand on it, for programs with many connections
(`tests/822_net_names_race_runtime.mlx`):

- `std.net.names` keeps the addresses of names for the time their records
  say (between 5 seconds and an hour), one table for the process, and asks
  once for a name that several threads want at the same moment; `forget`
  is for a caller that could reach none of them.
- `std.net.race` connects to the first of a host's addresses that answers
  (RFC 8305): the two families in turn, each a quarter of a second after
  the one before it or at once when that one failed.
- `std.net.poll` waits for many sockets at once, and another thread can end
  the wait (`wakeUp`): poll(2) and an eventfd on Linux, the system's one
  wait and a pipe on brixOS.

`spec/04-stdlib/posix.xml` requires the raw syscalls a network stack would
sit on (`socket bind listen accept connect send recv sendmsg recvmsg poll`),
and those are implemented and tested — see "POSIX / Linux" above,
particularly `os/linux/socket.mlx` and
`tests/181_linux_socket_epoll_runtime.mlx`. But per `SPEC_CONFLICTS.md`
("Networking API surface"):

> `spec/04-stdlib/posix.xml` requires socket operations by name and the
> Linux backend requires direct syscalls, but no normative `std.net` module
> or socket address, endpoint, TCP/UDP, resolver, or event-loop API is
> specified. Raw `std.os.linux`/`std.posix` wrappers can follow the platform
> ABI; a portable `std.net` interface requires an added normative contract.

`std.net` above is the first such module, without a normative contract
yet (no event-loop API, no UDP beyond the resolver's own). Programs
needing more go directly through `std.os.linux.socket`/`std.os.linux.event`
(Unix-domain sockets, raw `AF_INET`/`AF_INET6` constants, `epoll`, and a
raw `io_uring` setup/enter/register gateway), as
`tests/181_linux_socket_epoll_runtime.mlx` and
`tests/187_linux_io_uring_runtime.mlx` do.

## meta

**Normative source:** `spec/04-stdlib/meta.xml`

`meta.xml` describes `std.meta` as a thin convenience layer — "Convenience
wrappers over language comptime reflection; no runtime reflection registry
is required" — naming `fields`, `declarations`, `enumValues`, `tagType`,
`hasMethod`, and trait-style comptime assertions as its expected helpers.
There is no `std/bootstrap/meta.mlx` or `std/src/meta.mlx` yet, and no
runtime fixture under `tests/` exercises a `std.meta` module by name; the
underlying comptime reflection builtins it would wrap (`@fieldCount`,
`@fieldName`, `@field`, `@isStruct`, `@isTuple`, `@tagOf`, etc.) are already
used directly inside `std/bootstrap/fmt/write.mlx`'s `{any}` formatter (see
the fmt section above), which is the closest thing to `std.meta` coverage
that currently exists at runtime.

## testing (`std.testing` and the `test` declaration)

**Normative source:** `spec/04-stdlib/testing.xml`;
`spec/00-language/grammar.ebnf` (`test_decl`)

`testing.xml` specifies `std.testing.expect`, `expectEqual`, `expectError`,
`expectPanic`, and allocator leak checks "where supported," and separately
notes the compiler harness supports expected-diagnostic-code tests
independently of runtime `std.testing`. The grammar admits a `test`
declaration form at the top level:

```ebnf
declaration      = const_decl | var_decl | fn_decl | test_decl ;
test_decl        = "test", STRING, block ;
```

(`spec/00-language/grammar.ebnf`)

Neither surface has a runtime fixture: no file under `tests/` contains a
`test "..."` declaration, and there is no `std/bootstrap/testing.mlx` or
`std/src/testing.mlx` implementing `expect`/`expectEqual`/`expectError`/
`expectPanic`. The conformance suite's actual mechanism is the ordinary
`fn main() -> u8` return-code convention shown throughout this chapter (and
`tests/run_error.sh` for compile-error fixtures, per
[`docs/guide/README.md`](../guide/README.md)), not the `test` declaration or
a `std.testing` module. Some library checks compare an Mlx program
with a system reference instead: `tools/check_crypt.sh` feeds settings
to `tests/support/crypt_hashes.mlx` and compares its hashes with
crypt(3)'s. This chapter does not describe an `expect*` API
surface beyond the four names `testing.xml` gives, since none of them is
grounded in source or a runtime fixture.

A test that is about two modules keeps the second one beside it. Two of these
belong to the language and not to the library:
`tests/support/constant_address.mlx` holds the constants whose addresses
`tests/445_constant_address_runtime.mlx` takes from another module (see
[ABI](abi.md)), and `tests/modules/late_cells.mlx` a constant whose
initializer names a type of its own module, which a method of a generic type
in `tests/574_generic_body_late_types_runtime.mlx` reads (see
[Selfhost diagnostics](diagnostics-selfhost.md)).
