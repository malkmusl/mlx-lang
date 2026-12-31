# mlxlibc (libmlxc)

The C library and dynamic loader, written in Mlx on system calls alone:
what C programs and our own shared objects need from libc (`malloc`,
`printf`, `fopen`, `pthread_create`, `strtod`, `qsort`, `dlopen`, ...),
as one shared object that needs no other and loads programs itself. It is
the library under a GNU-free system: glibc and musl are what it stands in
for, and a program built for glibc runs on it unchanged:

```sh
tools/build_mlxlibc.sh             # into mlx-out/libc
tools/check_mlxlibc.sh             # against glibc: ctypes, a C program, the loader
mlx-out/libc/libmlxc.so.1 /bin/echo hello     # a glibc-linked program, no glibc in the process
gcc program.c -Wl,--dynamic-linker=$PWD/mlx-out/libc/libmlxc.so.1  # a program that starts on it
gcc program.c -L mlx-out/libc -lmlxc -Wl,-rpath,$PWD/mlx-out/libc  # next to glibc, calls bound here
mlx-out/bin/mlx-cc program.c       # mlx-cc's programs start on it by default
```

| Library | What it is | Built from |
| --- | --- | --- |
| `libmlxc.so.1` (`libmlxc.so`) | 848 exported C names: memory, strings, ctype, stdlib, errno, environment, process, time, the system call wrappers, signals, stdio (glibc's FILE layout, `popen`/`pclose`), the printf and scanf families (`open_memstream`), pthread with thread-local storage and C11's `threads.h` on it, `tsearch`, getopt, dirent, err/warn/error, syslog, locale stubs, gettext, iconv, POSIX regular expressions, dlfcn, `inet_pton`, `inet_ntop`, `getaddrinfo` and `getnameinfo` (`netdb.mlx`: names looked up by std.net.dns, the resolver of our own programs: the hosts file, then resolv.conf's servers; services by the services file; glibc's flags, AI_ADDRCONFIG by the machine's addresses, AI_V4MAPPED, AI_ALL and AI_CANONNAME included; no reverse lookups, a link-local scope by its interface's name; `compiler/cc/tests/netdb.c` holds them to glibc's); and the dynamic loader behind `__mlx_start` | `libc.mlx` |
| `libm.so.6` (`libm.so`) | the math functions of `<math.h>`: exponentials, logarithms, powers, sines (huge arguments reduced with the bits of 2/pi), the arc functions and the cube root by tables and short polynomials, within 0.7 ulp (see Math functions below), the hyperbolic functions, `fmod`, `remainder` and `remquo` exact, `fma` rounded once, the rounding functions, `frexp`/`ldexp`, `hypot`, `nextafter`, `erf`/`erfc`, `tgamma`/`lgamma`, `sincos` and `exp10`, the classification, and the `f` variants; `tools/libm_check.py` compares it with glibc's libm call by call; the 41 `l` (long double) variants (`sinl` to `lgammal`) are x87 code of their own, `tools/libc/x87_long.s`, generated into `x87_long.mlx` by `tools/libc/gen_x87.py` and bound by the loader from a page of its own. Not yet: the Bessel functions, errno | `libm.mlx`, `elementary.mlx`, `hyperbolic.mlx`, `gamma.mlx`, `libm_tables.mlx`, `x87_long.mlx` |

It is a `--plugin` shared object on a stack arena with no C library under
it, with an entry point and an initializer (`mlx4 --plugin --stack-arena
--no-libc --soname=libmlxc.so.1 --entry=__mlx_start --init=__mlx_init`,
see [Shared objects](../../docs/reference/formats.md#shared-objects)): each
exported function takes its aggregates from its own stack, so a call costs
no system call; the image has no `DT_NEEDED` entry at all and no
interpreter, so the kernel enters it directly. It runs programs three ways:

- **As their dynamic loader** (`PT_INTERP`, the way of a GNU-free
  system): `libmlxc.so.1 PROGRAM ARGS` runs any program, whatever its
  `PT_INTERP` names, and a program linked with `--dynamic-linker` set to
  it starts on it by itself. mlx-cc links every program so unless it is
  told `--host-libc` (`compiler/cc/README.md`): the loader in
  `mlx-out/libc`, which `./mlx build cc` builds with it, and the headers
  of `mlx-out/include/mlxlibc`. The names of glibc's pieces a program asks for
  (`libc.so.6`, `libpthread.so.0`, `libdl.so.2`, `librt.so.1`,
  `libutil.so.1`, `ld-linux-x86-64.so.2`) are this library; the system's
  `/bin/echo`, `/usr/bin/env`, `/bin/cat`, `/bin/true` and `/bin/sh`
  (dash) run on it, and `tools/check_mlxlibc.sh` runs them.
- **Next to glibc**: a program linked against `-lmlxc` before glibc, or
  Python's ctypes loading it, binds the calls it makes to this library
  while glibc's `ld.so` still starts the process. `dlopen` is not
  available that way (the other loader owns the process), and the
  standard stream variables stay the other library's.
- **From Mlx**: `std` programs are static and need no libc; our `--plugin`
  objects (libpulse, libpipewire) can be loaded by either loader.

## The C API shims beside it

The subdirectories of compiler/libc other than `api/` and `tests/` are the C
APIs of other libraries written in Mlx for the C and C++ code still
compiled here (WebKit through mlx-cc; third-party clients of MLX Audio and
MLX Capture), each a `--plugin` shared object: `glib`, `soup`, `icu`
(`./mlx build unicode`), `freetype`, `harfbuzz`, `zlib`, `png`, `jpeg`,
`webp`, `sqlite3`, `xml2`, `lcms2`, `gcrypt`, `tasn1`, `pulse` and
`pipewire`, each with its README. They are shims: the functionality is
std's (`std.unicode`, `std.http`, `std.flate`, `std.png`...) and a shim
converts C's types and conventions to std's calls; `api/` in each declares
the interface mlx-cheaders makes the headers of, `tests/` holds the C
programs `tools/check_LIB.sh` compares with the system's library.
[AUDIT.md](AUDIT.md) says, library by library, what logic each still holds
and where it goes.

## The modules

- **`sys.mlx`**: the system calls (`syscall0..6`, the `SYS_*` numbers, the
  errno values, `mmap`, futexes, a Drepper mutex), raw memory access by
  address (`get8`/`put8` .. `get64`/`put64`, `copy`, `fill`), C strings
  (`length`, `slice`, `literal`). Every C pointer is a `usize` here.
- **`tcb.mlx`**, **`errno.mlx`**: the thread block behind the thread
  pointer of threads this library started (its id, result, keys, errno),
  a shadow block per foreign thread (glibc's, found by its thread pointer),
  and `__errno_location` on it.
- **`heap.mlx`**: `malloc`, `free`, `calloc`, `realloc`, `posix_memalign`,
  `aligned_alloc`, `malloc_usable_size`, `malloc_trim`, on the next two.
  The usual way of `malloc` and `free` is a few instructions on the calling
  thread's own store; what that does not do goes on in an export of its own
  (`__mlxlibc_malloc` ..), so that the usual way sets up nothing for it. A
  pointer that is no block's, one inside a block and one freed already end
  the program with a message (classes.mlx says how each is seen, and what
  is not). `malloc_stats`
  (in `stdio.mlx`) prints what the heap has and what of it is out. With
  `MLX_LEAK_CHECK` set (or watched by MLX Observatory) the blocks come
  from std's heap instead, with a 16-byte header each, which std.leaks
  watches: each is named by the functions that asked, in the program's
  memory file (`mlx-codemap memory`). `mmap`, `munmap` and `mremap`
  (`unistd.mlx`) note anonymous mappings there by their caller, and a
  program says what else it holds with `mlx_memory_note(purpose, bytes,
  reserved, own)` and `mlx_memory_change`; `mlx_memory_watched`,
  `mlx_memory_mark` and `mlx_memory_snapshot` are the rest of it
  (tools/check_leaks_cpp.sh).
- **`classes.mlx`**: blocks up to 32 KiB, in 40 sizes (every 16 bytes to
  128, then four per doubling), without a header. A run of 64 KiB units
  holds blocks of one size; each size has a list of its runs with free
  blocks, under a lock of its own. A thread keeps chains of free blocks in
  its thread block (`tcb.mlx`) and fetches or gives back many at once; it
  gives them all back when it ends. The second word of a free block says
  that it is free, and its first, the next one's address, is mixed with its
  own: a block freed twice or written to after its free ends the program
  before two parts of it share one. `fork` holds every lock of the heap
  where there are other threads, so the child's is whole.
- **`chunks.mlx`**: the memory under them: chunks of 4 MiB at multiples of
  4 MiB, cut into units of 64 KiB, with a record in the first page that says
  what each unit is. A block's address alone leads to its size. Runs of
  units up to 63 for blocks to 4 MiB; larger blocks have mappings of their
  own, and one that `realloc` lets grow gets double the room, which costs
  addresses, not memory. Freed units stay for the next, up to 64 MiB or half
  of what is out; beyond that a quarter goes back to the system. What the
  system does not take back (the program locked it in memory) is not
  counted as empty for `calloc`. The memory
  comes from `std.bootstrap.os.pages`: natively on brixOS.
- **`blocks.mlx`**: moving, filling, comparing and searching bytes and
  C strings, 16 or 32 at a time, in `@asm`. Every loop is written once and
  assembled for both widths; which one runs is a word `askMachine` fills at
  the start from `cpuid` and `xgetbv` (AVX2 only where the system saves its
  registers), and `MLXLIBC_VECTORS=16` in the environment takes the narrow
  ones. A code that never asks (a plugin built from these files alone) runs
  the narrow ones. No byte is read past a page a text does not reach into.
- **`search.mlx`**: a sequence in a longer one, for `memmem` and `strstr`:
  places where its first and last byte stand are found by vectors and
  compared; when the compares waste more than the way made, the two-way
  search takes over, so no input takes quadratic time.
- **`string.mlx`**, **`ctype.mlx`**: the `mem*`/`str*` set on those two,
  `strerror` (glibc's texts), `strsignal`, the
  `__ctype_*_loc` tables.
- **`stdlib.mlx`**: `strtol`/`strtod`, `rand` (glibc's TYPE_3
  sequence), `getenv`/`setenv`, `exit` and `atexit`, `system`.
- **`decimal.mlx`**, **`decimal_tables.mlx`** (written by
  `tools/decimal_tables.py`): numbers between decimal text and doubles by
  one multiplication with 128 bits of a power of ten, which says itself
  whether its result is certain. What is not (the middles between two
  doubles, more than 19 digits next to one) is decided in whole numbers of
  4096 bits (**`bignum.mlx`**): `strtod` and `%g` are exact always.
- **`sort.mlx`**: `qsort` and `qsort_r`, a merge sort (elements that
  compare equal keep their order, as on glibc; a sorted array costs one
  comparison an element), in place when there is no memory; `bsearch`.
- **`format.mlx`**: the printf engine: integers, strings, `%p`, `%n`,
  `%m`, and doubles formatted exactly (`%f`, `%e`, `%g`, `%a`), rounded as
  glibc rounds; a sink into a buffer or a stream; a `va_list` source.
  `formatCall` does the usual conversions, each in a few steps, and gives
  the pattern to `formatEnd` at the first other one, which knows them all.
  A variadic export builds its `va_list` from the registers of its call
  and `@frameAddress()` in the call's one block (`Call`, `begin`), so any
  number of arguments reaches it.
- **`stdio.mlx`**: `FILE` records on descriptors in glibc's `struct
  _IO_FILE` layout (216 bytes: `_flags`, the read and write pointers and
  `_fileno` where glibc's headers inline `getc_unlocked`, `putc_unlocked`,
  `feof_unlocked` and `ferror_unlocked`, and `putchar`/`getchar` when
  optimizing, calling `__overflow` and `__uflow` here only when a buffer
  runs out), buffered, line-buffered on a terminal, a recursive lock each;
  `stdin`/`stdout`/`stderr` as data symbols holding the three records'
  addresses; `fopen` .. `fclose`, `fgets`, `getline`, `fread`/`fwrite`,
  `fseek`/`ftell`, `ungetc` into the buffer, the printf and scanf families
  with their `__isoc99_`, `__isoc23_` and `_chk` names, `perror`,
  `tmpfile`, `popen`/`pclose` (`/bin/sh -c`, the child waited for by its
  stream), `%Lf` (a long double printed exactly, to its last digit; beyond
  double's range with a block of the heap), glibc's `stdio_ext.h`
  (`__fpending`, `__freading`, ...).
- **`unistd.mlx`**, **`misc.mlx`**: the system call wrappers (`open`,
  `read`, `write`, `stat`, `mmap`, `ioctl`, `poll`, `epoll`, sockets,
  `fork`/`exec`/`wait`, ...), `getopt`/`getopt_long`, `dirent`, `uname`,
  `sysconf`, `err`/`warn`, `syslog`, `getpwnam`/`getgrnam` from the files,
  locale stubs, gettext (no message catalogs: a message is its own
  translation, as with GNU gettext when no catalog has it; the text
  domain and each domain's directory and codeset are kept and answered).
- **`iconv.mlx`**: `iconv_open`, `iconv`, `iconv_close` as glibc's: the
  Unicode forms (UTF-8; UTF-16 and UTF-32 with their byte order marks,
  read and written, and their LE and BE forms; UCS-2, UCS-4, `WCHAR_T`),
  ISO-8859-1 and US-ASCII by rule, and the single-byte charsets of
  `std.unicode.charmaps` (ISO-8859-2 to -16, the Windows code pages,
  KOI8-R and -U, IBM866, the Mac OS ones) by any of glibc's, ICU's or the
  Encoding Standard's names; `//TRANSLIT` (a few look-alikes, else `?`)
  and `//IGNORE`. Where glibc leaves a byte of a Windows code page
  undefined, it reads as the C1 control of that value (the Encoding
  Standard's tables, as browsers read them); UTF-8 past U+10FFFF is
  invalid; the East Asian multi-byte charsets are not here (`iconv_open`
  fails with EINVAL, as for any charset it does not know).
- **`regex.mlx`**: `regcomp`, `regexec`, `regerror`, `regfree` as
  glibc's (its `regex_t` and `regmatch_t` layout, its error codes and
  messages), basic and extended expressions with GNU's operators
  (`\| \+ \? \w \s \b \< \>`), bracket expressions with the C locale's
  classes, back-references, `REG_ICASE`, `REG_NEWLINE`, `REG_NOSUB`,
  `REG_NOTBOL`, `REG_NOTEOL`, `REG_STARTEND`: a tree compiled into a
  program for a backtracking machine that finds the leftmost match and
  of those the longest, as POSIX asks, remembering the states it has
  tried so a search costs the program's length times the text's (but
  with back-references); a character is a byte.
- **`time.mlx`**: `clock_gettime`, `gmtime`/`localtime` (`std.timezone`),
  `mktime`/`timegm`, `strftime`, `asctime`.
- **`signal.mlx`**: `sigaction` with a restorer of its own, `signal`,
  `raise`, `kill`, sigsets, `sigprocmask`. On brixOS the calls behind
  them are sys_calls.brixos.mlx's: a signal is a native event of the
  kind the kernel's Linux layer gives it (std.os.brix `Event.ofSignal`:
  SIGILL, SIGFPE, SIGBUS and SIGTRAP faults, SIGUSR1 and SIGUSR2 user
  events) with its number in the detail (0x80000000 | number, as that
  layer says a signal; kill: event_send, tgkill and pthread_kill:
  thread_event, run on the target thread's own stack; wait4 says the
  signal a child ended by from it), and the masks
  (one a thread), sa_mask, SA_RESTART (a futex wait and wait4's wait
  made anew) and the handler's `ucontext_t` (Linux's layout) are this
  library's. A user event that is no signal (std.live's wake by the
  bus) goes to the Mlx module that registered for it, not to a SIGUSR1
  handler (and in standalone programs is taken beneath the program's
  `user` handler via `std.live_bus`); a processor's fault whose own
  signal has no handler (a C handler of SIGFPE or SIGBUS takes the
  fault event, SIGSEGV's kind too) goes to a plugin's std.crash, else
  to this library's own (upcalls.toBefore): the crash report Linux
  would give (projects/brix/README.md).
- **`pthread.mlx`**: threads on `@spawnThread` (clone) with their own
  blocks and stacks, the loaded modules' static TLS below the block
  (next to glibc, the program's TLS adopted from `/proc/self/auxv`), and
  an alternate signal stack installed at the thread's entry (so
  `std.crash` can report a worker's fault through `SA_ONSTACK`),
  `pthread_join`/`detach` (a registry of the live threads: a handle
  already joined answers ESRCH), mutexes (normal, recursive,
  error-checking), condition variables, rwlocks, spin locks, barriers,
  semaphores, keys with destructors, `pthread_once`, names, and C11's
  `threads.h` (`call_once`, `mtx_*`, `cnd_*`, `thrd_*`, `tss_*`) on them;
  a lock waits on a private futex unless its attribute says that other
  processes use it, one nobody waits for is given back with no system
  call, and the stacks of up to five joined threads are kept for the next
  (`compiler/libc/tests/locks.c`). What a program may destroy the moment
  its use is over is not touched after it: a read-write lock and a
  semaphore are given back by one exchange, which says too whether somebody
  waits, and `pthread_cond_destroy` and `pthread_barrier_destroy` wait for
  the threads that are still on their way out;
  `pthread_getattr_np` of the main thread describes the kernel's stack
  as glibc does (the mapping holding the first stack pointer in
  `/proc/self/maps`, as deep as `RLIMIT_STACK` allows), since
  JavaScriptCore's stack limits are taken from it.
- **`fork.mlx`**: `fork`, `vfork` (the same), `_Fork`, and `syscall`, which
  can be one. Beside other threads `fork` holds the open streams' list, the
  time zone, the text domains, the environment, `exit`'s handlers and the
  heaps meanwhile (`malloc`'s, and std's, where the libraries in Mlx have
  theirs), and in the child the words another thread may have held besides
  (streams, threads, keys, the loader's, an unfinished `pthread_once`)
  begin anew. A stream is not waited for (its holder may be in a read for
  ever): where another thread was in the middle of changing one, the
  child's has nothing to write or to read. The only thread of a process holds nothing, so that it may
  fork in a signal's handler whatever that interrupted, as with glibc;
  `_Fork` never does.
- **`loader.mlx`**: the dynamic loader: the list of loaded objects (the
  first five words of a record are glibc's `struct link_map`, and
  `_r_debug` through the program's `DT_DEBUG`, so gdb lists the libraries),
  mapping an ELF file's segments, the search for a library (the requester's
  runpath with `$ORIGIN`, `LD_LIBRARY_PATH`, the loader's own directory
  (where its `libm.so.6` is), the system directories, `/lib/mlx` first), symbol lookup through `DT_GNU_HASH` or `DT_HASH` in
  load order (symbol versions are not compared), relocations (`RELATIVE`,
  `RELR`, `64`, `GLOB_DAT`, `JUMP_SLOT`, `COPY`, `IRELATIVE`, `DTPMOD64`,
  `DTPOFF64`, `TPOFF64`, `TLSDESC` with a static resolver, as Mesa's
  drivers use), static TLS laid out below each thread's control
  block (the executable's block right under the thread pointer, as its
  code assumes; `__tls_get_addr`; a thread that started before a dlopen
  gets the new module's image on first use), RELRO, constructors and
  destructors, `setjmp`/`longjmp` and `strtold` (which returns on the x87
  stack the 64-bit significand `stdlib.mlx` reads with `extended.mlx`,
  decimal and hexadecimal, rounded once, `ERANGE` as glibc's) as machine
  code in a page of their own, the long double functions of libm in another,
  and the names glibc gives twice (`__environ`, `__progname`, `error`,
  `__timezone`, `__tzname`, a large-file `foo64` as `foo`). A `dlopen`
  without `RTLD_NOW` binds a function nobody defines to a stub that says
  which and whose when it is called (glibc's lazy binding fails then); a
  `dlopen` that fails takes the modules it added away again.
- **`gnu.mlx`**: what libraries built for glibc call besides the C
  library (lavapipe, LLVM and the system's libstdc++, which WebGL's
  Vulkan driver brings): the C locale as glibc's `struct __locale_struct`
  with `__newlocale` and the `_l` functions, the wide-character stream
  functions, `_FORTIFY_SOURCE`'s `__*_chk`, `__cxa_thread_atexit_impl`,
  `arc4random`, termios, `<mntent.h>`, System V shared memory.
- **`start.mlx`**: `__mlx_start`, the entry: the main thread's control
  block and thread pointer (the stack protector's guard at `fs:0x28`), the
  aux vector, this library relocated against itself, the standard streams,
  the program's libraries, then the program's own `_start` entered with
  the stack as the kernel left it; `__libc_start_main` (what crt1.o
  calls): the program's constructors, `main`, `exit`; `__mlx_init`, the
  `DT_INIT` for the other loader's processes.
- **`dl.mlx`**: `dlopen`, `dlsym` (`RTLD_DEFAULT`, `RTLD_NEXT`), `dlclose`
  (the mapping stays; on brixOS the last handle of a module a dlopen
  named takes its handlers out of the upcall's table, a dlopen again
  puts them back), `dlerror`, `dladdr`, `dlinfo`, `dl_iterate_phdr`
  on the loader's list.

## Headers

mlx-cc's headers (compiler/cc/include) are mlxlibc's for what they
declare. What mlxlibc added after them has its headers made of Mlx
modules, as the C API shims beside it have theirs: `api/` declares
the types and functions C sees, and `mlx-cheaders` writes the headers
into `mlx-out/include/mlxlibc` (`./mlx build libc-headers`; `-I` that
directory): `iconv.h` and `libintl.h`.

## Checks

`tools/check_regex.sh` runs `tests/regex.c` (extended and basic
expressions, brackets, case, back-references, GNU's operators, the
execution flags, the errors and their messages: 104 lines) linked by gcc
against libmlxc and against glibc, and built by mlx-cc (whose `<regex.h>`
has glibc's layout) under libmlxc.so.1 as its loader: all print the same.

`tools/check_iconv.sh` runs `tests/iconv.c` (the Unicode forms, byte
order marks, invalid and incomplete input, a full output, `//TRANSLIT`
and `//IGNORE`, the names, input in pieces, every byte of the single-byte
charsets there and back, and gettext's functions) linked against libmlxc
and against glibc, and built by mlx-cc on the generated headers: all print
the same, but for the bytes where the Encoding Standard's tables are not
glibc's (the test names them).


`tools/mlxlibc_check.py` calls the same functions through ctypes in
libmlxc and in glibc and compares the answers (23 600 comparisons: strings,
ctype, malloc, stdlib, unistd, signals, printf with every conversion and
flag, stdio on files, time, pthread). Threads mlxlibc starts have mlxlibc's
block behind the thread pointer, not glibc's, so Python never runs in them:
their bodies are the library's own exports, while Python's threads (glibc
threads, foreign to mlxlibc) take its mutexes and condition variables.
`tools/mlxlibc_check.c` is the C side: linked against libmlxc and against
glibc, the two programs print the same 159 lines; the glibc-linked one run
under `libmlxc.so.1` as loader (no glibc in the process) prints the same
168 lines as under glibc, the dlfcn section on an Mlx plugin and the
program's `__thread` variables included; linked with libmlxc as its
`PT_INTERP` it runs on its own; the system's echo, env, cat and sh run
under the loader; and a C program crashing under it (a store through
address 8, `abort()`) is reported with its functions and kept in
`crashes.log`.

## Math functions

`elementary.mlx` has the functions programs call in inner loops, their
usual paths as `@asm` with no call and no branch but the one that sends
odd arguments elsewhere; `tools/libm_tables.py` writes their tables and
polynomials (`libm_tables.mlx`) with 80 digits. Everything is SSE2 (and
SSE4.1's rounding, as mlx4 takes for `@floor`), and the logarithms, `pow`,
the sines, the arc tangents, `hypot` and `fma` have a second text with
FMA, taken where the processor and the system have it (asked once;
`__mlxlibm_fuse(0)` turns it off for a test).

| function | how | largest error found, ulp | glibc 2.39's |
|---|---|---|---|
| `exp`, `exp2`, `expm1` | 2^(k/128) from a table, a polynomial | 0.51, 0.51, 0.62 | 0.51, 0.51, 0.79 |
| `log`, `log2`, `log1p` | 1/c and ln c for 128 intervals, r exact | 0.51 (`log2` without FMA 0.52) | 0.52, 0.54, 0.79 |
| `log10` | fdlibm's formula on `log` | 1.6 | 1.6 |
| `pow` | ln x in two doubles, then e^ | 0.51 | 0.51 |
| `sin`, `cos`, `tan` | 128 steps a turn, the rest in two doubles; from 2^20 on and beside multiples of a step with 190 bits of 2/pi | 0.59, 0.59, 0.61 | 0.52, 0.56, 0.55 |
| `atan`, `atan2` | atan(k/64) for each quadrant, one division | 0.52, 0.54 | 0.52, 0.52 |
| `asin`, `acos` | a polynomial, a root above 1/2 | 0.68 | 0.51, 0.52 |
| `sinh`, `cosh`, `tanh`, `asinh`, `acosh`, `atanh` | fdlibm's formulas on the functions above | 1.9, 1.9, 2.4, 1.8, 2.1, 1.7 | 1.9, 1.9, 2.1, 1.7, 2.0, 1.6 |
| `cbrt`, `hypot` | a correction step | 0.67, 0.78 (subnormals; else 0.51) | 3.1, 0.5 |
| `erf`, `erfc` | polynomials around k/16; e^(-x^2) times one in 2/(2 + x) | 0.84, 2.8 | 1.1, 3.5 |
| `tgamma`, `lgamma` | sixteen polynomials and a rising product in two doubles; (x - 1) (x - 2) times one, 64 more, Stirling's series; the reflection | 0.74, 4.5 | 5.0, 4.5 |
| the `f` variants | in doubles, short series, rounded once | 0.501 (`sinf`, `cosf`, `tanf` 0.54, `powf` 0.52) | 0.5 to 7 |

The hyperbolic functions and `log10` take the steps of Sun's fdlibm, as
glibc does and the browsers do, though tables of their own would come
within 0.75 ulp: those would give JavaScript another last digit than
WebKitGTK's in one result of twelve, these in one of fifty. Beside the
zeros of `lgamma` below -2 its error counts from the point (some 1e-17),
not in units of the result. With the processor set to round down, up or
toward zero the errors are 1 to 2 ulp (`expm1` and what is built on it 6);
`fma` by hand still rounds to the nearest then. The functions set no
`errno`, and what flags the processor's own steps leave.

`tests/math.c` measures the errors against 80-bit functions (random
arguments, near 1, near multiples of pi/2, all bit patterns, special values
alone and in pairs) and fails above a limit for each; `fmod`, `remainder`,
`remquo`, `fma`, `fmaf`, `ldexp` and the rounding functions must have
glibc's bits; NaNs come out quiet with what they carry; whole results
(10^n, 2^n, cubes, small powers) are exact.

## Numbers and text

`tests/text.c` holds them to glibc's, which are exact: `strtod` and
`strtof` (every bit, where the number ended, `errno`), `strtol` and
`strtoul`, `snprintf` with every flag, width and precision and with any
patterns at all, `sscanf` the same, `gmtime_r`, and calls on streams of
every buffering; the arguments are random, the
middles between two doubles written out in full, texts around the ends of
the range, whole numbers and short decimals (hexadecimal texts are held to
the processor's rounding: glibc's `strtod` loses a bit of some below the
normal numbers). `check_mlxlibc.sh` runs a few
million of them, `text LIBMLXC COUNT SEED` as many as one likes. Long
doubles are read by way of `sscanf` there; `tests/longs.c` calls `strtold`
itself, which only a program under the loader can. (A long double is
right also for the middle between two written out in full, to 800 digits
and from 10^-1200 to 10^400; beyond that a text of more than 57 digits
nearer to a middle than those tell may be rounded to its other side.)

Nanoseconds a call (`tests/bench.c`, and texts like those a page or a
table holds):

| | before | now | glibc |
|---|---|---|---|
| `strtod` of 17 digits | 1927 | 27 | 78 |
| `strtod` of 40 digits | 4421 | 38 | 132 |
| `strtod` of a subnormal number | 103289 | 38 | 123 |
| `strtold` of 15 digits, of `1e4000` | 5485, 564701 | 281, 9664 | 79, 5509 |
| `snprintf` `%Lg` of `1e4000`, of `1e-4000` | wrong | 173700, 1813000 | 9790, 6510 |
| `strtol`, `atoi` | 32, 23 | 12, 12 | 13, 14 |
| `snprintf` `%d` | 157 | 32 | 30 |
| `snprintf` `%g` | 1292 | 70 | 142 |
| `snprintf` `%.17g` | 1609 | 89 | 253 |
| `snprintf` `%.2f` | 670 | 68 | 151 |
| `snprintf` `%x`, `%08x` | 170 | 40, 59 | 29, 37 |
| `snprintf` `%.40f` | 2000 | 1340 | 648 |
| `fprintf` `%d %s\n` | 258 | 94 | 54 |
| `fputc`, `fwrite` of 10 bytes | 41, 42 | 25, 28 | 3, 9 |
| `gmtime_r` | 72 | 17 | 25 |

(`fputc` and `fwrite` take the stream's lock; glibc leaves it out while a
process has one thread, which this library cannot know: `std.thread` starts
threads without it. The `_unlocked` calls take none here either.)

## Speed

`tests/bench.c` times the functions one by one, from 1 byte to 1 MiB;
built once with `gcc -O2 -fno-builtin` it runs on glibc and, unchanged,
under `libmlxc.so.1 ./bench`, and `tests/bench_table.py OURS GLIBC LIMIT`
prints the rows of the two outputs that are more than LIMIT times slower.

The sizes at which `memcpy` and `memset` go over to `rep movsb` and
`rep stosb` are measured (Xeon with ERMS and FSRM, 2.1 GHz, nanoseconds,
best of two runs; "loop" is 32-byte vectors):

| bytes | move, loop | move, rep | fill, loop | fill, rep |
|---|---|---|---|---|
| 512 | 5.5 | 17.2 | 4.3 | 17.3 |
| 1024 | 8.8 | 18.9 | 6.2 | 16.9 |
| 2048 | 16.7 | 23.2 | 11.4 | 19.3 |
| 4096 | 39.9 | 33.4 | 27.7 | 24.4 |
| 8192 | 66.7 | 58.9 | 48.1 | 42.8 |
| 1 MiB | 42008 | 37182 | 19680 | 19723 |

malloc against glibc 2.39's on the same machine (tests/bench.c, nanoseconds
a row; "before" is the heap up to a1e925b0b, one lock and a 16-byte header
a block):

| | before | now | glibc |
|---|---|---|---|
| malloc + free, 16 bytes | 73.0 | 6.5 | 7.6 |
| malloc + free, 1 KiB | 168 | 5.7 | 7.9 |
| malloc + free, 100000 bytes | 3223 | 32.3 | 19.7 |
| calloc + free, 1 KiB | 191 | 10.5 | 20.0 |
| random sizes to 1 KiB, many live | 115 | 4.8 | 13.6 |
| the same on 4 threads | 469 | 10.5 | 13.1 |
| realloc in steps | 3243 | 461 | 261 |

## What a program on mlxlibc gets, and does not yet

- Under the loader the process has no glibc at all: `__libc_start_main`,
  `main`, `exit` with the destructors, `dlopen`, thread-local storage are
  all this library's. Symbol versions (`GLIBC_2.34` and the like) are not
  compared: a name is bound to the first object defining it in load order,
  as musl does; a program asking for something not here stops with
  "symbol lookup error: undefined symbol".
- The loader installs `std.crash`'s handler before the program's
  constructors run (`__libc_start_main` installs it when another loader
  started the process): a crash in the program, its libraries or this
  library says the signal, the function from the file's symbol table and
  the callers on stderr, exits with 128 plus the signal and is kept in
  `$XDG_STATE_HOME/mlx/crashes.log`, as the desktop programs' and the
  coreutils' crashes are. A handler the program sets with `sigaction`
  replaces it; a process glibc started (ctypes) gets none. Run as
  `libmlxc.so.1 PROGRAM`, the process is named after PROGRAM
  (`prctl(PR_SET_NAME)`), so the report and `ps` say its name.
- Next to glibc (a program linked with `-lmlxc`, or ctypes), glibc's
  `ld.so` starts the process and owns `dlopen`; a `main` that returns goes
  through glibc's `exit`, which knows nothing of mlxlibc's `atexit`
  handlers and stdout buffer: call `exit()` or `fflush(stdout)`. A C
  program linked that way binds `__libc_start_main` here, so its
  constructors and `main` run from here too.
- `error()` is exported as `__mlx_error` (`error` is a keyword of Mlx); the
  loader binds the name `error` to it, as it binds `__environ` to `environ`
  and `__progname` to `program_invocation_short_name`.
- Wide-character stdio and locales beyond "C" are absent
  (so /usr/bin/printf and /bin/ls do not run yet); `dlclose` keeps the
  mapping; a library with initial-exec TLS loaded by dlopen after threads
  started does not reach them.
- `errno` of a thread mlxlibc did not start lives in a shadow block found
  by the thread pointer (up to the table's size), as the C `errno` of a
  glibc thread calling into mlxlibc.
