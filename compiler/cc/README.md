# mlx-cc

A C compiler written in Mlx, for MLX/Linux without GNU (see
[docs/ROADMAP.md](../../docs/ROADMAP.md), phase 1). It reads C from C89
to C23 (`-std=`, GNU variants included), preprocesses it, and writes
x86_64 ELF itself through the Mlx compiler's own encoder, object writer
and linker (`compiler/selfhost/backend/x86_64/encoder.mlx`,
`compiler/selfhost/object/relocatable.mlx`, `link.mlx`,
`elf64_dynamic.mlx`): there is no assembler and no GNU linker in
between. The linker is a program of its own, `mlx-ld`
(`compiler/ld/main.mlx`), which mlx-cc runs for every link as cc runs
ld (below). The programs link against mlxlibc (`compiler/libc`) by
default: its loader, `libmlxc.so.1`, is the program's interpreter and
its C library (the `libc.so.6` a program needs is the loader itself, and
`libm.so.6` the one beside it), and mlxlibc's headers made by
mlx-cheaders (`mlx-out/include/mlxlibc`: `iconv.h`, `libintl.h`, the
`pthread.h` overlay) come before mlx-cc's own. mlx-cc finds the loader
in `$MLX_CC_LIBC` (a directory, made absolute: the loader's path is
the program's interpreter), else in `libc/` next to itself or beside
its directory (`mlx-out/bin/mlx-cc`: `mlx-out/libc`, which `mlx build
cc` builds first), else in `/usr/local/lib/mlx-cc/libc`; where there is
none it refuses to link rather than fall back on the host's C library.
The headers are those of the same mlxlibc, `include/mlxlibc` beside its
`libc/` directory (or in it): a loader found without them is refused,
compiling too. The interpreter is an absolute path into that mlxlibc,
so a program linked in a build tree starts on that tree's mlxlibc
(std.build keys a link step by it, `MLX_CC_LIBC` and the checkout,
so one checkout's cached program is never another's). `--host-libc` links against the host's C library instead (the
system's loader and `libc.so.6`, mlx-cc's headers alone): for foreign
software that needs it and for comparing with it, as the checks do.

    ./mlx build cc                            # mlx-cc, mlx-ld, mlx-ar, mlxlibc
    mlx-out/bin/mlx-cc -o hello hello.c       # on mlxlibc (mlx-out/libc)
    ./hello
    mlx-out/bin/mlx-cc --host-libc -o hello hello.c   # on the system's loader
    mlx-out/bin/mlx-cc --dynamic-linker /system/programs/libmlxc.so.1 -o hello hello.c
    mlx-out/bin/mlx-cc -c lib1.c lib2.c       # lib1.o, lib2.o
    mlx-out/bin/mlx-ar rcs libmine.a lib1.o lib2.o
    mlx-out/bin/mlx-cc -o hello hello.c -L. -lmine   # or hello.o libmine.a

    mlx-cc [-o OUT] [-std=VARIANT] [-E] [-c] [-I DIR] [-D NAME[=VALUE]] [-U NAME]
           [-L DIR] [-lNAME] [--dynamic-linker PATH] [--host-libc]
           [-MD|-MMD] [-MF DEP] [-MT TARGET]
           [-s] [-Wl,-Map=FILE] [-Wl,-rpath,DIR] FILE.c... [FILE.o...] [LIB.a...]
    mlx-ar rcs LIB.a FILE.o...  |  mlx-ar t LIB.a  |  mlx-ar x LIB.a
    mlx-ld [-o OUT] [--dynamic-linker PATH] [-rpath DIR] [-s] [-Map FILE]
           [--no-gc-sections] [--print-gc-sections] [--why-live=NAME] [-L DIR]
           [-lNAME] [-l:FILE] FILE.o... LIB.a... LIB.so...

The `.c` files given together are compiled as one, each a translation
unit of its own (its own macros and scope), their names linked by name,
into one relocatable object. With `-c` the object is written (`FILE.o`
in the working directory, or `-o`'s name for a single file); otherwise
it is linked with the `.o` and `.a` files given (an archive's members
as the program needs them) into the executable. The objects are
ordinary ELF relocatable files and the archives `ar`'s: `mlx-ar`
(`ar.mlx`) makes and lists them, GNU `ar` reads them, and objects an
ordinary C compiler made with `-fPIE` link too, in either direction
(`tools/check_link.sh`). `-lNAME` takes `libNAME.a` from a `-L`
directory when there is one, else the shared `libNAME.so`; `-lm` is
`libm.so.6` (the one built next to mlxlibc, or with `--host-libc`
glibc's) and
`-lpthread`, `-ldl` and `-lrt` are part of the C library.

The link is mlx-ld's: mlx-cc compiles the `.c` files into the one
object, resolves `-L`/`-l` (and adds mlxlibcpp for C++), and then
runs `mlx-ld` in its own place (execve: the compiler's memory is gone
before the link starts), handing it the bytes `-c` would have written to
a file, in a memfd, followed
by the `.o` and `.a` files in order, `-l:SONAME` for each library the
program needs, `--dynamic-linker`, `-s`, `-Map` and the `-Wl,-rpath`
options as they were given (so are `-Wl,--no-gc-sections`,
`-Wl,--print-gc-sections` and `-Wl,--why-live=NAME`: what of the objects
the program goes without). `-rpath DIR` (`-Wl,-rpath,DIR` to mlx-cc;
`-rpath=DIR`, `--rpath`) writes DT_RUNPATH, where the dynamic linker
looks for the program's libraries first: the directories of each
`-rpath` after those before, `$ORIGIN` the program's own directory
(`-Wl,-rpath,'$ORIGIN/lib'` for a program with its libraries in `lib/`
beside it; mlxlibc's loader honours it, `tools/check_cc.sh`). mlx-ld is `$MLX_LD`,
else `mlx-ld` beside mlx-cc (`mlx build cc` puts both in mlx-out/bin).
`mlx-cc -c` never runs it. Being two programs is what lets `mlx build`
keep them apart: an object step's result depends on mlx-cc alone, a link
step names mlx-ld as an input, so a change to the linker relinks the
programs and compiles no object again. `-E` writes
the preprocessed tokens instead. `-MD` (or `-MMD`) writes make's rule of
the source and every file it included and embedded, at `-MF`'s path
(else the output's with `.d`) naming `-MT`'s target (else the output):
what `mlx build` reads to rebuild an object when a header changed. Options of other compilers that change
nothing here (`-O2`, `-g`, `-Wall`, `-fPIC`, `-pthread` ...) are
accepted silently.

## The code index

`--index=DIR` (or `MLX_CC_INDEX=DIR` in the environment, which leaves
the command line, and so `mlx build`'s cache keys, as they are) writes
what the compiler resolved while compiling into DIR, for MLX Codemap
(`mlx-codemap`, tools/codemap/cpp.mlx): every declaration (functions,
variables, classes and their data members, macros; with the class it is
in, its linker name, where its definition and body are) and every use
(calls, reads, writes, types, base classes, overrides, macro
expansions, definitions apart from their declaration, `#include`s),
each use naming the declaration it resolved to. The index is a shard
per file read, named by its path and contents (`index.mlx` describes
the text): a header indexed by one unit is not written again by the
next, so indexing a whole build costs each header once. A template's
instances are read from its tokens, so their uses are the template's.
The objects are byte for byte the same with and without `--index`
(tools/check_codemap_cpp.sh compares them; all of compiler/cc/tests
compile alike both ways). The cost: a WebCore unit whose headers are
indexed already takes about 3% more processor time (the walk over its
bodies and its own file's records; what is in a header with a shard is
not even kept), the first unit to read 2,000 headers about 13% (it
writes their shards); mlx-cc's tests together 1%. `MLX_CC_INDEX_MAP=
OLD=NEW` writes paths under OLD as under NEW (a tree compiled in one
checkout, indexed for another). tools/codemap_index.sh and `mlx build
codemap-cpp-index` make the index of the repository's C and C++
(projects/observatory/README.md, "C and C++").

## The code generation epoch

`mlx build` keys mlx-cc's objects not by mlx-cc's bytes but by
`CODEGEN_EPOCH` (`epoch.mlx`; `mlx-cc --codegen-epoch` prints it,
`--codegen-epoch=FILE` writes the stamp the `mlx-cc-epoch` step of
build.mlx makes; docs/reference/build-system.md, "Programs keyed by an
epoch"). A change to mlx-cc that keeps it keeps every object of every
checkout's cache valid; only units that failed before compile again.

**Bump `CODEGEN_EPOCH` in the commit of any change that can change an
object's bytes (or its `-MD` file) for a source that compiled before**:
code generation, the ABI and layouts, vtables, mangling, the symbols
and what an object holds or leaves out and their order, constant
evaluation and the choices it feeds (sizeof, constexpr results,
overloads, templates), the predefined macros, the object format, the
line-table symbols. **No bump** for a change that only makes failing
code compile, makes compiling faster or leaner with the same objects,
or touches diagnostics, warnings, the crash report's wiring, the
driver's options, `-E`, `MLX_CC_STATS` or the linker (mlx-ld is keyed by
its bytes). When in doubt, bump: a bump costs a rebuild, a missing one
stale objects in every cache.

A forgotten bump is caught by `mlx build --verify-epoch N` (N cached
objects compiled again and compared; `tools/check_codegen_epoch.sh`
runs it on 20 of WTF's units). A check that fails when codegen files
change without a bump is not there on purpose: which files decide the
bytes is most of compiler/cc (the parser's overload and template
choices, interp.mlx's constant evaluation, the headers' semantics), and
most changes to them (the speed and memory work, the features that made
WebKit compile) changed no object; such a check would cry wolf on nearly
every commit, and an alarm that is always on gets bumped through. The
comparison of real objects does not.

## The C variants

`-std=` names the C variant (`standard.mlx`), as gcc spells them: `c89`
(`c90`, `iso9899:1990`, `-ansi`), `c99`, `c11`, `c17` (`c18`), `c23`
(`c2x`), and `gnu89` to `gnu23` with GNU's extensions; the default is
gnu17, gcc's. The variant decides:

- the predefined macros: `__STDC_VERSION__` (none for C90, `199901L`,
  `201112L`, `201710L`, `202311L`), `__STRICT_ANSI__` in the strict
  variants, `linux` and `unix` in the GNU ones;
- the keywords: `inline` and `restrict` from C99 (`inline` in GNU C90
  too), `typeof` and `asm` in GNU C (`__typeof__`, `__asm__` always),
  and C23's `bool`, `true`, `false`, `nullptr`, `static_assert`,
  `alignas`, `alignof`, `thread_local`, `typeof_unqual` and `constexpr`
  (the headers follow: `stdbool.h`, `stdalign.h` and `assert.h` define
  nothing that is a keyword);
- C23's digit separators (`1'000'000`), `true` and `false` in `#if`;
- `//` comments, which ISO C90 refuses (as gcc does).

C23 as programs use it is there whatever the variant allows otherwise:
`[[attributes]]` (passed over) on declarations, parameters, members,
enumerators, labels and statements (`[[fallthrough]];`), `auto` with the
type taken from the initializer, `constexpr` integers (bound like
enumerators, with their type), `enum E : unsigned char` with a fixed
underlying type, empty initializers `{}`, unnamed parameters in
definitions, labels before declarations and at the end of a block,
`#elifdef` and `#elifndef`, `nullptr_t` and `unreachable()` in
`stddef.h`, `_BitInt(N)` for N up to `BITINT_MAXWIDTH` (4096: up to 64
the smallest standard size that holds it, canonical to N bits in
registers; above 64 limbs of 64 bits in memory, aligned to 8 as the
x86_64 ABI lays them out, computed through a C runtime,
`include/__mlxcc_wide.c`, that is compiled into every program using
such a type: every operator, the conversions to and from the other
integers and the floating types, `wb` and `uwb` constants of any width,
wide parameters and results, in registers up to 128 bits and in memory
beyond, globals with constant or computed initializers, constant
expressions computed in all their bits, C++'s constexpr functions too:
`tests/int128constants.c`, `tests/cpp/int128constants.cpp`; no
promotion),
`#embed` with `limit`, `prefix`, `suffix` and `if_empty` and
`__has_embed`. Not there: `switch` on a `_BitInt` wider than 64 bits
(its low 64 bits decide), `constexpr` objects of other types than
integers as constants.

## long double

`long double` is the x87 extended format, 80 bits in 16 as on gcc: a
value lives on the x87 stack while an expression holds it (`fld` and
`fstp` to memory, `faddp` and the like between two, `fucomip` for the
comparisons, `fild` and `fisttp` for the conversions, with 2^63 and 2^64
added or taken for the unsigned ones), is passed in memory and returned
in `st0` as the ABI says (`va_arg` reads it from the stack, 16-byte
aligned), and a struct holding one goes in memory too. A constant's
digits are turned into the format by the compiler itself
(`extended.mlx`: integers of any size, then one rounding to the 64
bits; float and double constants come from the same digits, rounded once
to their 24 and 53), and constant expressions of the type (`1.0L /
3.0L`) are computed there as the x87 computes them.
`float.h` has the real limits (`LDBL_MANT_DIG` 64, `LDBL_MAX`
1.19e4932L). `tests/ldouble.c` compares all of it with gcc, and SQLite's
conversion of doubles to text, which computes in `long double`, now
rounds as gcc's build does. A program
names mlxlibc's loader as its interpreter (above), or with `--host-libc`
the system's (`/lib64/ld-linux-x86-64.so.2`); `--dynamic-linker PATH`
(also `-Wl,--dynamic-linker=PATH`) names another, such as brixOS's
`/system/programs/libmlxc.so.1`.

## The LIR back end

By default (`-fbackend=lir`, or `MLX_CC_BACKEND=lir` in the
environment; `-fbackend=stack` or `MLX_CC_BACKEND=stack` is the stack
machine alone, and the environment leaves the command line, and so `mlx
build`'s cache keys, as they are) each function body is made not as the
stack machine of gen.mlx but as the Mlx compiler's own intermediate
representation, LIR (`compiler/selfhost/ir`),
which mlx4's optimizer (constants folded, loads of locals forwarded and
locals held as values, copies propagated, a load of what the block
loaded already a copy of it (in the same register class: a struct's word
and a double read from the same bytes stay two values,
`tests/classreads.c`), stores and dead values dropped,
blocks only fallen into joined to the block before them, the most used
locals and parameters of a function in rbx, r12, r13, r14 and r15,
`int`, `unsigned` and byte locals among them, each register kept
extended to the word, a parameter in its register from the function's
first instruction on, `tests/parameterentry.c`)
and its x86-64 back end (a block's intermediate values in rsi, rdi, r8,
r9 and r10 until a call or the block's end, an operand read last
operated on in its own register, loads and leas straight into theirs,
a call's arguments moved from wherever they are at once, `p[i]` one
indexed load, store or lea)
then turn into code, through the one encoder both share. The
lowering is `ir.mlx` (the syntax tree to LIR: the C semantics, the
System V classification of calls and parameters) and `irgen.mlx` (the
LIR through mlx4's passes and back end into the object, and the few
instructions the back end leaves to its client). A function the lowering
does not cover yet (`ir.unsupported` says which) is made by the stack
machine as before, in the same object: the two agree on the ABI, the
frame pointer, the data area, the symbols and the labels, so a program
may mix them freely. `MLX_CC_STATS` counts the functions each way and the
reasons; `MLX_CC_LIR_TRACE` prints every function's LIR as lowered and as
optimized, with its locals and its frame; `MLX_CC_LIR_LIMIT=N` lowers
only the first N functions of the run, the rest by the stack machine, to
find by bisection the function a lowering gets wrong.

What C needs that mlx4's LIR did not have, added to it with mlx4's own
output byte for byte as before (its lowering makes none of them):

- `extend` (arg0 made canonical for an integer of arg1 bits, sign- or
  zero-extended): C's narrow arithmetic. Every integer is 64 bits wide in
  the LIR and kept canonical for its C type, as the stack machine keeps
  rax; an `int` sum is a 64-bit `add` and an `extend 32`. The lowering
  remembers what each value is canonical for already (a narrow load, an
  extend, a comparison's 0 or 1, a local's value, a call's narrow result
  the back end extends) and extends no such value again; the optimizer
  folds an extend of a constant, and one of a load or an extend of the
  same width and sign.
- `frame_local` (arg0 the offset of a place of the frame, below rbp or,
  negative, the caller's arguments above it): a local whose address is
  taken, an aggregate, a parameter passed in memory, each where
  genstmt.assignOffsets put it; the back end reads and writes the place
  directly (`mov rax, [rbp - 24]`), and fuses a constant member offset
  into the access. A scalar local whose address is never taken (`p += 1`
  takes it as `tmp = &p; *tmp = *tmp + 1`; the lowering reads through
  such a temporary) is an 8-byte `alloca` holding its canonical value,
  what the optimizer promotes and the register pass may hold in a
  register. The back end's `State` in its client mode (`preciseSlots`)
  gives the slot of a value read for the last time to the next value
  (`releaseDead` after each instruction; a value made before a loop and
  read in it lives to the loop's back edge; a gep fused into the access
  after it keeps its operands until then), and sizes the frame by the
  most values live at once, not by the function's instructions: a
  thousand-case switch no longer takes eight bytes a case, and
  JavaScriptCore's DFG fits its 1 MB compiler threads. That is an
  estimate from above, for the prologue: once the function's code is
  there its frame is cut to the slots taken (`State.usedFrame`,
  `encoder.trimFrame`).
- `external` and `external_value` (arg0 the client's word, arg1 and arg2
  its operands in extraData): an instruction the back end leaves to the
  client, which runs the emission loop itself and emits these with the
  x86.mlx and gen.mlx it has: the address of a global (its definition in
  the data area, a name of another object, a thread-local variable's, an
  import's), a memzero, the bit builtins, `pause` and the fences, and an
  asm statement with operands (its assembled bytes between the loads of
  its register operands from their slots and the stores back, as
  gen.genAsmCode emits them). An
  `external` may read and write memory and is a barrier to the passes
  that keep values in or out of it; an `external_value` is an address
  computed, dropped when nothing reads it.
- `fence` in `ORDER_COMPILER`: a barrier over all memory without an
  instruction (an asm that says "memory", the signal fence). No load is
  taken from before it, a store before it is made, and a place of the
  frame whose address went out is memory too; the values in registers and
  slots stay. An `atomic_load` that acquires is such a barrier beside the
  load. `keep_alive` reads a value and does nothing: it is in a register
  or a slot until there. `opaque_value` is its operand as a new value
  nothing is known of. The passes: `operands.mlx` names the operands of
  the two (what finds a value's last reader, `block_order.mlx`,
  `split.mlx`, the registers), `escape.mlx` says that an `opaque_value`
  may be its operand's address, `optimize.mlx` (`isBarrier`) and
  `region_loads.mlx` forget what memory holds, a place used by either is
  not promoted.
- An operand an instruction computes with is never missing
  (`operands.needs`, `lacks`): an expression without a value where one is
  read (a call of a void function as a condition, a result type the front
  end did not find) is an error at its place, here and in gen.mlx's code;
  mlx4 checks its own LIR the same way (`pipeline.mlx`).
- `FLAG_C_CALL` on a call or a return: the C ABI's conventions. A call
  sets al to the number of vector registers its arguments take (a
  variadic callee reads it), so a call through a pointer goes through
  r11; a narrow result has its upper bits made canonical. A struct
  returned in registers is a tuple of its eightbytes (an integer one in
  rax then rdx, a floating one in xmm0 then xmm1, by class), returned as
  a `tuple_literal` and read from a call as `tuple_element`s; one over 16
  bytes goes through the hidden first parameter, as the stack machine
  passes it. A struct argument passed in registers is its eightbytes as
  separate arguments; one passed in memory is its words, after every
  argument passed in a register, the integer registers padded to six
  with zeros when any argument goes to the stack so that the back end's
  own counting puts no word of them in a register.
- `optimize.runLocal`: the passes within one function (no dead function
  removal, no escape analysis of the arena, which the C code never
  allocates from), for an LIR holding one function at a time; the back
  end's `State` takes the function's block labels from a base
  (`.block_N`, unique in the object), the C frame's size (the LIR's
  value slots lie below genstmt's locals) and a slot budget of 8 bytes
  per instruction (C values are one word).

Calls are inlined (`-fno-inline`, `MLX_CC_INLINE=0`: not): a direct
call of a function of the unit whose body is small (48 nodes of the
syntax tree; 600 for one declared `always_inline`; never one declared
`noinline`, variadic, or recursive into itself) is lowered as the body
in place of the call, to a depth of 4 and 20000 nodes a caller
(libpas's always_inline chains, which pass their configurations as
structs by value, fit). A *leaf* (a body with no call, no loop, no
switch and no jump to a label: member moves and arithmetic, skvx::join,
a lane's sum) of up to 96 nodes is inlined at any depth down to 24, as
the tiny bodies are: nothing of it is inlined further, and Skia's
operators reach their leaves seven and more calls down. `*&x`, how the
front end writes a reference bound to an object, counts for nothing.
The arguments are stored into the parameters,
which are locals of the caller from then on (slots, or places of its
frame below its own locals; a struct's bytes copied into its place), a
`return` stores the result into a slot (a struct is made into the
call's buffer; a reference is the object's address, which the call's
dereference reads through) and branches to the block after the body,
and the body's labels are salted per site. A pointer or reference parameter given a
local's address (`this`, `const T &`, through `&*p` or a cast) that the
body only reads through, or copies (`tmp = this`, a compound
assignment's temporary) or passes on to another body inlined, is an
alias of that local: no address is stored, `p->m` is the local's
member. A call that is a statement (`a += b;`) does not deliver its
result, so a `return *this` leaves `this` an alias. After the body, a
place of the frame that is only loaded and stored whole, one width
(such a local of one scalar member, LayoutUnit or RefPtr, a parameter
or temporary of such a type, a struct copied through) becomes an 8-byte
slot like a scalar local's, which the optimizer forwards loads of and
the register pass may keep in a register (`MLX_CC_PROMOTE=0`: not;
ir.promotePlaces). Before that a place of at most 64 bytes whose address
only plain loads, plain stores and zeroings of constant offsets use (a
rectangle, a layout unit beside its flag, a box of floats, a struct
passed or returned in registers, the pieces of a copy) is divided into
*atoms* at the boundaries of its accesses, and each atom becomes such a
slot (`compiler/cc/split.mlx`): a member's load is its slot's value, a
copy between two such places is one slot store per atom, a copy from or
to memory is one load or store of each atom's width, and a load wider
than an atom (the struct returned in rax) is composed of the atoms with
shifts, each cut to its width, so what one atom never held (an optional's
value beside its flag) cannot reach its neighbour. Floats move as bits
(no conversion; a NaN's payload and a zero's sign pass). What keeps a
place in memory: its address stored, passed to a call, compared, given to
inline assembly or a variable index; a volatile or atomic access (those
are other instructions than load and store); an access that reaches
outside it; a place nothing stores to; one over 64 bytes; another split
place whose accessed bytes overlap it; the values of the packed-vector
lowering. A word of the object that holds a pointer or a 64-bit integer
by its C type (or that an 8-byte access takes whole, in a char array
something is constructed in) is one atom, whatever else reaches into it:
the byte an empty optional stores beside the pointer it later holds is
masked into the word, a union's narrow member shifted out of it, and a
copy keeps the word whole on both its sides. JavaScriptCore's collector
scans registers and stack for pointers, and its other threads read
JSValues while they are copied: a pointer cut at that byte would be
found nowhere and freed (tests/cpp/pointerwords.cpp scans its own stack).
A place with an access from such a word into the next (a packed member)
stays in memory. A function that calls setjmp is the stack machine's and
has no LIR. A try (-fexceptions) is such a function, a throw a longjmp to it: there
are no landing pads, and none reads a place. A slot that
only ever holds one address into one place (a reference to a member
bound in an inlined body, `const V& a = v.lo`) is that address: its
loads are the member, and its stores go when the place is split; a slot
that holds one member or another, or a pointer that moves, is none. A
memcpy of a constant 1 to 64 bytes from or to a frame place whose result
nothing reads (a float's bits, a vector loaded unaligned) is made the
loads and stores of a struct copy before, so that its place may be
split. The trace
(`MLX_CC_LIR_TRACE=1`) names each place split with its atoms, and each
that stays with the reason; `MLX_CC_STATS=1` counts them. To bisect:
`MLX_CC_SPLIT=0` (off), `MLX_CC_SPLIT_FUNCTION=TEXT` (only functions
whose symbol contains TEXT), `MLX_CC_SPLIT_LIMIT=N` (only the first N
places of the run). `tools/cc_split_fuzz.py` compares random programs of
such structs with clang's builds and with the pass off. A place that is copied, passed on by value and read
in parts, but whose address nothing else takes (a struct passed by
value through inlined calls: libpas's heap configuration, a 1 KiB
compound literal handed down ten `always_inline` levels), has its
loads folded in the shared LIR (`compiler/selfhost/ir/region_loads.mlx`,
after single-store promotion and copy propagation): a load is the value
the last write of its bytes left there, followed through each copy back
to the store, the zeroing or the constant bytes it came from, and with
the load's register class (a double's bits read as a word are bitcast);
a place then read by nothing loses its writes, the copies into it with
them. The optimizer also folds constant left shifts and nonzero unsigned
divisions, including the page-size calculations exposed by those loads.
What is left of the frame's places is packed after the optimizer
(`compiler/selfhost/ir/frame.mlx`, a `frame_local` carrying its place's
size), so the frame is as big as what is still reached. To narrow a
miscompilation: `MLX_CC_NO_REGION_FOLD` and `MLX_CC_NO_REGION_DROP` turn
the folding or the dropping off, `MLX_CC_REGION_ONLY=TEXT` keeps both
to the units whose path holds TEXT, `MLX_CC_REGION_FUNCTION=TEXT` to the
functions whose symbol holds it, and `MLX_CC_REGION_LIMIT=N` folds at
most N loads of a function, to find the wrong one by bisection;
`MLX_CC_LIR_TRACE` prints each function's regions (loads folded, writes
and places dropped, why the others were not folded), each fold (the
load, the write followed, the value) and the frame before and after
packing. `tests/pasconfig.c` is libpas's shape; tools/check_cc.sh checks
that its `allocate` keeps no copy, no zeroing and no place of the
configuration. A load read by nothing but the branch after it is
compared in memory (`cmp BYTE PTR [rdi+5], 0x21`: the back end's
`State.compareLoads`, `MLX_CC_COMPARE_LOADS=0`: not;
`tests/compareloads.c`; `tests/compareloadslive.c` is the case of a value
whose last reader is the comparison), and a block that ends in a call of a function
that does not return (an assertion's crash) goes behind its function's
other code, so the code after the check follows its branch
(`compiler/selfhost/ir/block_order.mlx`, `MLX_CC_COLD_LAST=0`: not;
`tests/coldlast.c`). A function saves the callee-saved registers it
keeps values in where its blocks first use them, and restores them only
at the returns behind that, so a short way out (a cache's hit) pays for
neither, with `MLX_CC_SAVE_POINTS=1` (`compiler/selfhost/ir/save_points.mlx`,
`tests/savepoints.c`; not by default: JavaScriptCore's hot functions
gain 0.07 % by it, they lack registers, not ways out). The LIR trace counts all three per
function. An inline function of a header (a weak
symbol) is still made in a unit that inlines every call of it, as a
call would have it: another unit may call it with only its declaration
in sight (WebCore's `*Inlines.h`). `MLX_CC_STATS` counts the calls
inlined and the places promoted, `MLX_CC_LIR_TRACE` names them, the
parameters bound as aliases and why a local keeps none.

What stays the stack machine's, function by function: `long double`
(the x87 stack is not in the LIR), wide integers, variadic function
definitions and `va_arg`, `cpuid`, `rdtsc` and the other asm forms the
compiler knows by name, computed `goto`, `__builtin_alloca`, 16-byte
atomics, functions calling `setjmp`, whole copies of volatile structures,
and arguments passed in memory at an alignment beyond 16. File-scope
`asm` is the object's as before.

Measured (tools/check_cc_projects.sh's SQLite 3.46.1 amalgamation, this
machine): the shell compiles in 1.8 s against 1.3 s (2468 of its 2495
functions lowered), its program is 3.3 MB against 4.2 MB, and a workload
of 300,000 rows inserted, indexed, grouped, joined and updated runs in
1.4 to 1.8 s against 2.8 to 3.4 s. JavaScriptCore built so passes
check_jsc_mlxlibc.sh, bench.js in 0.75 s against 1.05 to 1.3 s.

## Headers

`include/` holds mlx-cc's own C headers (`stdio.h`, `stdlib.h`,
`string.h`, `stdint.h`, `stdarg.h`, `unistd.h`, `fcntl.h`, `sys/stat.h`,
`math.h`, `pthread.h`, `dlfcn.h`, `signal.h`, `sys/resource.h` and the
rest of what common programs include: what zlib, Lua and SQLite ask
for), written for the x86_64 Linux ABI that glibc and mlxlibc share.
glibc has no `atexit` of its own, so `stdlib.h` makes it `__cxa_atexit`
under a static function. They are found in
`$MLX_CC_INCLUDE`, else in `include/` next to the `mlx-cc` program, else
in `/usr/local/lib/mlx-cc/include`.

## How it works

| Stage | Files |
| --- | --- |
| Memory, names, files, messages | `base.mlx` (one arena, interned names) |
| Preprocessor | `lexer.mlx`, `tokens.mlx`, `macros.mlx`, `ppexpr.mlx`, `paths.mlx`, `preprocess.mlx` |
| Constants and strings | `literal.mlx`, `extended.mlx` (floating constants, long double arithmetic) |
| Types and syntax tree | `types.mlx`, `ast.mlx` |
| Parser | `cursor.mlx`, `state.mlx`, `scope.mlx`, `decl.mlx`, `initializer.mlx`, `expr.mlx`, `stmt.mlx`, `typing.mlx`, `eval.mlx` |
| Code | `ir.mlx`, `irgen.mlx` (function bodies through mlx4's LIR and back end, below), `x86.mlx` (instructions), `gen.mlx` (expressions, calls), `genstmt.mlx` (statements, functions: the stack machine) |
| Object and program | `parts.mlx` (the functions, variables and literals an object is made of, "Objects in parts", below), `program.mlx` (linking by name, the relocatable object; the program through mlx-ld), `compiler/ld/main.mlx` (mlx-ld: `compiler/selfhost/object/link.mlx` as a program, the link map), `ar.mlx` (mlx-ar) |
| The C variant | `standard.mlx` (`-std=`: the macros, the keywords) |
| Prefix snapshots | `snapshot.mlx` (below) |
| What the source says without effect | `passedover.mlx` ("Passed over", below) |
| Driver | `main.mlx` |

Function bodies go through mlx4's LIR ("The LIR back end", below); what
its lowering does not cover, and everything around the bodies, is the
stack machine's: a stack machine on rax (xmm0 for floating values),
with every integer kept canonical for its type in the whole register.
Calls follow the System V AMD64 ABI, structs passed and returned by value
included, and variadic functions set up the ABI's register save area so a
`va_list` can go on to `vprintf`. `va_arg` takes a struct of 16 bytes or
less from that area, each eightbyte from the general registers' part or
the SSE registers' by its class, when all of them still fit the
registers, and from the stack otherwise, as it takes larger ones
(`tests/varargstructs.c`, `tests/cpp/varargclasses.cpp`; with objects
g++ made, `tests/cpp/arglink`). Globals live in the object's `.data`,
those of zeros in `.bss`, what the program only reads in `.rodata`
("Objects in parts", below);
a name of another object is a relocation of the standard kinds
(`R_X86_64_PLT32` for a call, `PC32` for an address, `64` for one held
by data), and a unit's long double and wide integer initializers that
are not constants are computed by a function of its own listed in
`.init_array`. Thread-local variables (`_Thread_local`, `thread_local`,
`__thread`) live in `.tdata`, reached from the thread pointer
(`mov %fs:0` and `R_X86_64_TPOFF32`); the linker lays them out as the
program's TLS image (`PT_TLS`), which the dynamic loader copies for
each thread (`tests/threadlocal.c`; an address in an initializer is a
relocation there). A C++ one that needs code (a class's, a run-time
initializer, a destructor) is made by each thread: those of a file
together at the thread's first use of one of them, through a function
of the object's own (`_ZTW...`, as g++ calls it), an inline one, a
template's and a block's at its own first use; the C library's
`__cxa_thread_atexit_impl` destroys them as the thread ends, the last
made first (`tests/cpp/threadobjects.cpp`, `tests/cpp/threadunits`). The linker (`compiler/selfhost/object/link.mlx`) resolves
the references between the objects, makes a stub and a GOT slot for
every name no object defines (the libraries' functions and variables
such as `stdout` alike), and makes `_start` and `__mlxcc_init`, which
writes the addresses of the libraries' functions and variables that data
holds (the program's own are in its file) and runs the init functions
before `main(argc, argv, envp)`. Static functions nothing refers to are left
out.

A program carries its symbol table (`.symtab`, `.strtab`): every
function and variable of the objects linked, local and global, with
the objects' types, bindings and sizes (a function without a size gets
the distance to the next one), section symbols for `.text` and `.data`,
and the linker's own `_start`, `__mlxcc_init` and `NAME@plt` stubs, so
`nm`, `readelf`, `perf` and gdb name the functions, and the crash
report (std.crash) names a crash's frames with them (demangled for
C++). Each function's object marks where it was defined (a local
`@at PATH:LINE` symbol), and the linker makes the line table
`.mlx_lines` of those marks: the crash report says the file and line of
each frame's function. (A line table of every statement's line is not
written yet; the marks are where it would come from.) `-s` (or
`--strip-all`, `-Wl,-s`) leaves the tables out. `-Wl,-Map=FILE` writes
the functions by their offsets in the code.

### Objects in parts

Every function, variable, table (a virtual one, a `switch`'s, a floating
constant) and literal of an object is a part of its own (`parts.mlx`): a
symbol with its size and alignment, nameless for what has no name, and a
reference from one to another is a relocation by that symbol, with the
distance from its start (one past an array's end names the array, a
label's address its function). So the linker can leave out what the
program does not reach, take one of several weak definitions with all
that only it needs, and place equal literals once
(`compiler/selfhost/object/relocatable.mlx` says the form;
`parts_check.mlx` beside it holds an object to it, and
`tests/928_object_parts_runtime.mlx` that program to objects with one
mistake each). An object with file-level asm is not divided: that text
may count on what lies beside it.

What an object holds of all that a file names:

- functions and variables with external linkage; those with
  `__attribute__((used))` (or `retain`), `static` ones too, which the
  linker keeps as well; what an explicit instantiation names;
- anything else when something made refers to it: a static function or
  variable, an inline one, a literal, a vtable. An inline function whose
  every call was made in place is not made, and no `__func__` is text in
  the object unless the function reads it;
- but an inline function or variable whose declaration and body stand in
  two files is made wherever the body is seen, called or not: another
  file may have only the declaration and still use it
  (`tests/cpp/apartunits`). C++ calls that program wrong
  ([dcl.inline]), other compilers forgive it as long as one object holds
  the function, and WebKit's `FooInlines.h` lean on it.

`.rodata` holds literals, tables and the objects declared `const` whose
bytes are their value: no `mutable` or `volatile` member, no constructor
or initializer that runs (`tests/cpp/constantparts.cpp`). A const hidden
in a C typedef is not seen: such an object is in `.data`.

### Prefix snapshots

    mlx-cc --write-prefix-snapshot P.snap FLAGS -include P.h [-MD -MF P.snap.d]
    mlx-cc --prefix-snapshot P.snap FLAGS -include P.h -c unit.cpp -o unit.o

A unit's `-include` files (WebKit's `WebCorePrefix.h` and what it
includes: thousands of headers, the same in every unit of a target) are
read before the file, preprocessed and parsed, and the file is read
after them, always in these two parts. `--write-prefix-snapshot` writes
the compiler's whole state at that point: the arena's used pages (it
lies at a fixed address, `base.ARENA_BASE`, so every address in it is
valid in another run of the same binary; zero pages are holes in the
file) and every module-level variable of the compiler's modules (each
module's `keepState()`, which `tools/cc_snapshot_state.py` writes from
the declarations; a variable marked `// (per run)` is left out, as the
run's own memory is: the command line's texts, the link's inputs and the
object writer's buffers are in a side region after the arena). With
`--prefix-snapshot` a run maps the pages back where they were
(`MAP_PRIVATE`: the page cache's copy, shared by every unit built at the
same time until a unit writes to a page) and reads only its file. The
object is the one the run would have made without the snapshot, byte for
byte (tools/check_cpp.sh compares them), and so is the `-MD` file.

A snapshot is taken only when it is the state the run would have
reached; otherwise the run reads the prefix and says why: the key (a
hash of the compiler's binary and its path, the working directory, the
language, `MLX_CC_INCLUDE` and `MLX_CC_READ_ALL_BODIES`, and the options
that change the compilation in their order: all but `-o`, `-c`, `-MD`
and its kind, the link's and the files), the variables' layout, every
file the prefix read (its size and a hash of its contents; one written
again with the same contents keeps its `#pragma once` mark), and, for
every directory searched whose time changed since, that the search
would still find what it found (no name it missed there is there now).
Nothing of the prefix depends on the file that reads it: the file's
path is given to the compiler after the prefix, and the prefix's
lambdas and unnamed namespace are named after the prefix's identity (its
options) in every run, with a snapshot or without. The prefix's
warnings are said again by a run that takes the snapshot.

## What is there

C11 as programs use it, and C23 as above: all of the preprocessor (`#`,
`##`, variadic macros, `#include_next`, `__has_include`, `#pragma
once`), every integer
and floating type, pointers and arrays, structs, unions, bit-fields,
anonymous members, flexible array members, enums, typedefs, every
statement and operator, GNU case ranges and statement expressions,
`typeof`, `__attribute__((packed, aligned, transparent_union))`,
`__attribute__((cleanup(f)))` (f called with the variable's address
whatever leaves its scope; `tests/cleanupattribute.c`),
designated initializers
(GNU ranges too), compound literals, string literals of every kind (`L`,
`u`, `U`, `u8`, universal character names), `_Generic`,
`_Static_assert`, `_Alignas`, `_Alignof`, `__func__`, variadic functions,
static locals, tentative definitions, several files per program.

A structure or union converts to nothing and from nothing (C11
6.5.16.1): an argument for a prototype's parameter, an assigned or
returned value and an initializer of a structure type must be of a
compatible one, and a structure is no value for a scalar; mlx-cc refuses
the others with gcc's words (`incompatible type for argument 1 of 'f'
(expected 'struct S' but argument is of type 'int')`,
`tests/diagnostics`). A parameter that is a transparent union takes an
argument of any of its members' types too (glibc's `__SOCKADDR_ARG`).
In an initializer list with braces left out a structure is the value of
the member, or of its first member and so on, that has its type
(6.7.9p20: `struct Out o = { inner, 7 }`), and the initializer of a
structure itself is a braced list or one expression of its type
(`tests/structvalues.c`).

## C++

A `.cpp` (`.cc`, `.cxx`, `.C`, `-x c++`) file is read as C++ (`-std=c++11`
to `c++23` and `gnu++11` to `gnu++23`, gnu++17 by default, `__cplusplus`
set accordingly), with the C features of C23 under it and the system C
headers wrapped in `extern "C"` automatically. What is there
(`cpp.mlx`, `mangle.mlx`, and the C++ paths of `decl.mlx`, `expr.mlx`,
`stmt.mlx`): namespaces (nested, aliases, `using`, qualified names),
references, function overloading chosen by conversion rank, default
arguments, `bool`, `enum class`, `wchar_t` and the character types,
`extern "C"`, inline functions as weak symbols, `static_cast` and the
other casts, and classes: member functions with `this` (defined in the
class, read after it, or outside it as `T::f`), `const` members as
overloads of their own, constructors (initializer lists, member default
initializers, default arguments, converting constructors used
implicitly, the implicit default and copy constructors member by
member), destructors called when a scope ends (also on `return`,
`break`, `continue` and `goto`, out of a statement expression too: what
the expression around it has made ends there), for temporaries at the end of their
expression (one a reference is bound to, or whose member or element it
is bound to, a reference member set by braces too, lives as long as the
reference: `extendBound`, in a static object of its own for a static
one; the array behind an `initializer_list` as long as the list it
initializes), for parameters passed by value, by `delete` and `delete[]`, static data members and static member functions, nested
classes, enums and typedefs of a class, friends (declared in the class,
defined there too), operator functions as members or free functions
(argument-dependent lookup for the latter: `operator<<` of a stream's
namespace), `new`, `new[]`, placement new, `T(args)` temporaries,
single inheritance with the base as the first member (pointers and
references to a derived class convert to its base), virtual functions
(pure ones too, `override`), virtual destructors, through a vtable
(`_ZTV...`, weak) whose pointer is the object's first word. A returned
local is moved out, not copied; a class returned by value comes back
through the caller's buffer; a global object is constructed when the
program starts (`__mlxcc_init_unit`), an inline variable or a static
member several units define once, by the first of them (its guard
`_ZGV...` is one of the program's too). Templates (`template.mlx`): class
templates with type and integer parameters (`vector<int>`,
`Box<double, 2>`, nested `List<List<int> >`, the `>>` closing two),
their members defined inside or outside the class, function templates
deduced from the arguments or given them (`max<double>(a, b)`),
overloaded templates, templates in namespaces. A template is kept as
its tokens and read again per instance, with its parameters bound as
typedefs under the instance's prefix (`std::vector<i>`); an instance
made inside a function belongs to the file (the function's state and
scopes are put aside meanwhile); instances are weak, like inline
functions, and named by the arguments' codes (`_Z3maxIiEii`); the
member functions of an instance are read only when first called (so
`vector<T>::resize` needs T's default constructor only if used);
template parameters may have defaults. Also: conversion operators
(`operator bool()`, used in conditions, `!`, `&&`, casts and
arguments), the range-based `for` over arrays and anything with
`begin()` and `end()` (the range bound as `auto &&range = expression;`:
its other temporaries end before the loop, in C++23 after it), `auto`
(with `&` and `*`) from the initializer, and the orders of evaluation
C++17 fixes (a call's object and callee before its arguments, the right
side of an assignment before the left one, the left operand of `<<` and
`>>` and the array of a subscript first, an overloaded operator as the
built-in one, a braced list from the first to the last also as a
constructor's arguments; `ast.Node.order`, other arguments from the last
to the first as g++'s); the temporaries of a branch of `&&`, `||` or
`?:` live and die within it. A function and a function template of one
name are overloads of each other (`<string>`'s `operator==` next to
`<vector>`'s template), a function winning a tie. Explicit
specializations (`template <> struct X<bool> {...}`, `template <> R
f<int>(...)`, or `template <> R f(double)` with the arguments deduced)
are read as the instance they name. Lambdas (`lambda.mlx`): `[](int
x) { ... }` is an object of a closure class the compiler makes, whose
`operator()` is the body; captures by copy are members made from the
variables, by reference are reference members, `this` is captured as a
pointer (the enclosing class's members resolve through it), `[=]` and
`[&]` capture what the body uses; the result type is the `-> R` given
or the first return's; an empty class has size 1. Also: delegating
constructors (`Point() : Point(0, 0) {}`), static locals of a class
type made the first time their declaration runs (`static Point p(7)`),
once whatever the threads (a guard libmlxcpp's `__mlxcc_guard_acquire`
takes), and one object for the program when the function is inline or
a template's (weak `_ZZ<function>E<name>` symbols, the code reaching
them and inline variables by name; `tests/cpp/shared`), a class that
cannot move by its bytes (a copy or move constructor, a destructor of
its own) passed by value by its address, as the Itanium ABI passes it,
and a local returned made right in the caller's buffer when every
return returns it (else moved out by its move constructor;
`tests/cpp/wtfforms64.cpp`),
`using T = type;`, explicit template arguments for some of a function
template's parameters with the rest deduced from the call
(`make_shared<Resource>(name)`), deduction through a class template's
instance (`f(const vector<T> &)` from a `vector<int>`), a cast to a
reference type (`const_cast<T &>(x)`) yielding the object. `const` is
part of a type (`const char *` and `char *` are two overloads, a const
object or reference calls the const member functions only, an
enumerator is of its enum, nothing converts to an enum by itself, a
const-qualified class is a twin of the class kept up to date with it),
a const integer global or local with an initializer is a constant
expression (`static const int N = 4; char buf[N]`). Member templates
(`template <class T> T *make(Pool<N> &)`, declared in the class and
defined inside or after it, called as `obj.make<Node>(pool)` with the
rest deduced, an integer parameter deduced through a class template's
instance), member functions of local classes (read apart from their
function), a nested class is a type of its class's scope, a null
pointer constant (`0`) fits any pointer parameter, `(void(0))` and the
other functional casts in parentheses. Partial specializations
(`struct Kind<T *>`, `Same<A, A>`, `Describe<Box<T, N>, N>`, `Box<T,
0>`), the most specific pattern chosen (a const, a pointer, a
reference, a class template's instance or a value around a parameter
each count), explicit specializations declared before they are
defined, alias templates (`template <class T> using Vec =
vector<T>;`), class templates declared only (an alias or a pointer to
an instance before the definition completes it), template parameters
without names or typed by an earlier one (`template <typename Key,
typename, Key last>`), inline namespaces, `defined` made by a macro
in `#if`. Variadic templates: parameter packs of function and class
templates (`template <class... Args> int count(Args... args)`,
`Tuple<Ts...>`), `sizeof...`, a pack expanded in a call's arguments
(`f(args...)`, `g(h(args))...`, `forward<Args>(args)...`), in an
initializer list (`{ args... }`, `{ 0, (f(args), 0)... }`) and in
template arguments (`Pair<Args...>`), a partial specialization taking
the rest of the arguments (`Tuple<T, Rest...>`), fold expressions
(`(args + ...)`, `(... && f(args))`, `(x + ... + args)`, empty ones
for `&&`, `||` and `,`). An expansion is read once per element of
the pack, the pack's names standing for that element each time; an
instance's pack parameter becomes a parameter per element (`args#0`,
`args#1`), known together as the pack. `constexpr` functions
(`interp.mlx`): a call with constant arguments in a constant
expression (`static_assert`, an array's size, a template argument) is
computed by walking the function's body (integers only: locals,
`if`, loops, `switch`, `break`, `continue`, compound assignments,
recursion, static member functions); `static constexpr` data members
and `constexpr` variables are constants; variable templates
(`template <class T> constexpr bool v = ...;`, with explicit
specializations); `if constexpr` reads the branch taken only;
`noexcept(e)` is true. Rvalue references: `T &&` is a type of its
own (mangled `O`), binding rvalues only (temporaries, call results,
values, objects named through `static_cast<T &&>` or `std::move`)
and before `const T &` does, so move constructors and move
assignments are chosen for them; a forwarding reference (`T &&` with
T a parameter) deduces a reference from an lvalue (references
collapse), so `std::forward<T>(x)` passes the category on; a
non-const reference does not bind a const object; a dependent member
type in a signature (`typename remove_reference<T>::type &&`) is
resolved in the instance; `decltype(e)`, `sizeof e` and `noexcept(e)`
evaluate nothing, so `declval<T>()` (declared only) works in them.
The type trait builtins (`__is_class`, `__is_base_of`,
`__is_constructible`, `__is_same`, `__underlying_type` and the rest)
are what `<type_traits>` is written with; a name that does not exist
for an instance's arguments (`enable_if<false, int>::type`, a member
a requires expression names) makes the candidate not viable, not an
error (SFINAE); concepts (`concept C = ...`, `requires` clauses after
the parameters or after the function's parameters, `requires`
expressions, constrained parameters `template <std::integral T>`) are
constraints evaluated per instance; a pattern over a pack
(`decay<Ts>::type...`, `(Is * 2)...`) expands in template arguments
too; a template given some arguments and deducing the rest
(`make_shared<T>(args...)`); member class templates (`template <class
F> struct Held` inside a class, as `std::function` keeps its callable);
a partial specialization over a function type (`function<R(Args...)>`);
template template parameters (`template <template <class...> class L,
class... Ts> struct Count<L<Ts...>>`, `Apply<Box, int>`, deduced from
instances in function templates and partial specializations,
`tests/cpp/ttparams.cpp`); function templates of one name whose
parameters differ in kind (`f<size_t N>` and `f<typename T>`); `using
enum E;`. Files are compiled with `__GNUC__` defined (13.2: WebKit,
bmalloc and libpas insist on a GCC-compatible compiler), with GNU C's
labels as values (`&&label` a `void *`, `goto *p`, static tables of
them relocated against the code: Lua's interpreter dispatches so,
`tests/labelvalues.c`), with `__attribute` as
`__attribute__`, and with GCC's builtins: the bit builtins
(`__builtin_clz`, `ctz`, `popcount`, `bswap`, `ffs`, `builtins.mlx`,
as bsr, bsf, popcnt and bswap instructions, constant-folded in
constexpr code), `asm` statements (one without an instruction is what it
says to the optimizer, below; any other text assembled by `asm.mlx`), and the
builtins that are
plain C as predefined macros (`__builtin_memcpy`, `__builtin_expect`,
`__builtin_inf`, `__builtin_constant_p` as 0, ...;
`tests/builtins.c` against gcc; `__builtin_fabs`, `isnan`, `isinf`,
`isfinite` and `isinf_sign` name their operand more than once and are
made in `builtins.mlx` instead, which evaluates it once, a float's or a
double's by a mask: `tests/floatbuiltins.c`; `__builtin_frame_address(n)` and
`__builtin_return_address(n)` walk the rbp chain every function keeps).
A function declared `__attribute__((constructor(P)))` runs from the
unit's initializer before its C++ objects are made, by priority, those
without one last; one declared `destructor(P)` is registered there with
`__cxa_atexit`, so it runs after what is registered later, the lowest
priority last (the order holds within a unit; between units it is the
link's). `int f(void) asm("g");` names the symbol `g` for that and every
later declaration of `f`; a local `register long n asm("r10")` is in
r10 where it is an operand of an asm statement (rax, rbx, rcx, rdx, rsi,
rdi, r8 to r10; another register is an error there). `#pragma
push_macro("N")` and `pop_macro("N")` put a macro aside and back
(`tests/declared.c`, as gcc runs it).

**Passed over.** What a file says and mlx-cc does not do is counted
(`passedover.mlx`): with `MLX_CC_STATS=1` a unit's end has a line
`ignored: N attribute section, first at FILE:LINE` for every attribute
that is no mere hint (the list `HINTS` says which are), every pragma but
`once`, `pack`, `push_macro`, `pop_macro`, `GCC` and `clang`, and every
asm statement of another machine's instructions, which is a trap. Known
to have no effect: `section`, `alias`, `ifunc`, `naked`, `target`,
`optnone`, `mode`, `init_priority`, `tls_model`, `no_sanitize`
(there is no sanitizer), `[[no_unique_address]]`, `[[gnu::constructor]]`,
`#pragma weak`; an undefined `weak` symbol has to be defined when the
program starts; `__builtin_unreachable()` says nothing to the optimizer
and traps, `__builtin_assume(x)` neither evaluates nor assumes.

`<mmintrin.h>`, `<xmmintrin.h>` and `<emmintrin.h>` give all of
x86-64's baseline intrinsics, MMX's, SSE's and SSE2's, over an `__m64`
that is a union of lanes and `__m128`, `__m128d` and `__m128i` that are
GCC's vector types (of four floats, two doubles, two long longs; see
below; `.__f`, `.__q`, `.__i`, `.__b`, ... name such a vector's bytes
as lanes of another type); `__MMX__`, `__SSE__`, `__SSE2__`,
`__SSE_MATH__` and `__SSE2_MATH__` are predefined, as GCC's are; each
SSE one is its instruction: `__builtin_mlxcc_asm(text, a, b, c)` runs
the assembled text with a, b and c in rdi, rsi and rdx and rax its
result, so `_mm_add_epi8` is two `movdqu`, a `paddb` and a `movdqu`
back, and nothing else once inlined (the ones with an immediate are
macros of a statement expression over `__builtin_mlxcc_asmi(text, i,
...)`, which puts the constant in for `%i`; the lane sets and
extractions are plain stores and loads). `<pmmintrin.h>`,
`<tmmintrin.h>`, `<smmintrin.h>` and `<nmmintrin.h>` (`immintrin.h`
and `x86intrin.h` over them) add SSE3, SSSE3, SSE4.1 and SSE4.2 the
same way (x86-64-v2: `pshufb`, the blends, `ptest`, the widening
conversions, the roundings, `pcmpgtq`; the horizontal sums and dot
products lane by lane). `tests/ssebaseline.c` and `tests/sse4.c` print
what gcc's build does, `tests/fixedasm.c` the builtin alone,
`tests/cpp/ssebaseline.cpp` in C++. SIMDe's native x86 path compiles
on them (`SIMDE_X86_SSE2_NATIVE`, which WebKit's port defines). GCC's vector
types (`__attribute__((vector_size(N)))`, `vector.mlx`) are there: a
vector of integer or floating lanes is a value of N bytes (aligned to
N, 16 at most), with `+ - * / %`, `& | ^ ~`, `<< >>` (by a scalar or
a vector), unary `-` and (C++) `!`, the six comparisons (a vector of
0 and -1 lanes of the signed integer of the lanes' size), `++`/`--`,
the compound assignments, a scalar operand spread over the lanes,
`v[i]`, and casts between vectors and integers of one size. Where SSE2
has the instruction the operation is that instruction on 16 (8, 4)
bytes at a time (`paddd`, `mulps`, `pcmpgtw`, a shift by a count,
`cmpltps`; an unsigned comparison by turning the sign bits; a multiply
of 32-bit lanes by two `pmuludq`), else lane by lane (a divide or a
multiply of 8- and 64-bit integers, a shift by a vector, a compare of
64-bit lanes); `MLX_CC_VECTOR_LANES=1` does all lane by lane, to tell
a fault of the packed forms. A vector is a record to the rest of the
compiler: a volatile one is read and written whole, a union or
`memcpy` sees its bytes, it is passed as a struct of its lanes is
(two registers, where gcc passes one xmm register: objects of the two
compilers do not exchange vectors by value), and C++ mangles it
`Dv<lanes>_<element>`. In C++, as G++ has them: `V{a, b}`, `V()`,
`V(x)`, `a && b` and `a || b` lane by lane (both sides evaluated) and
`c ? a : b` on a vector condition, which selects lanes (C refuses
it). Signed against unsigned lanes compute in the unsigned type. What
an operator makes is a value, not an object (`decltype(a + b)` is the
vector type, `a += b` is `a`), and an object of a class becomes a vector
through its conversion function only. `vector_size` is read after a type,
a variable's, a member's or a parameter's name and an alias's; elsewhere,
and as `[[gnu::vector_size(N)]]`, it is an error, never passed over.
`__builtin_convertvector(v, V)` converts each lane (lane by lane).
A vector an instruction works on stays a place of the frame (the
instruction takes its address, which keeps `split.mlx` off it), so each
packed operation loads and stores its 16 bytes; a struct of lanes of
the same code is slots in registers. Measured after both were there,
Skia's SkVx is faster on its arrays than on the vector types
(`SkM44::setConcat` 49 ms against 128), which is why the WebKit port
keeps `-DSKVX_DISABLE_SIMD` (projects/webkit/skia.mlx) while the
intrinsics' paths are taken.
Not there: `__builtin_shuffle`, `__builtin_shufflevector`, an
alignment above 16; a vector as the condition of `if` or a loop is not
refused (nor is a struct).
`tests/vectors.c`, `tests/vectoredges.c` (NaN, signed zero, volatile,
puns, setjmp, every lane width), `tests/vectorsteps.c`,
`tests/vectorpacked.c` (the instructions, in the object) and
`tests/cpp/vectors.cpp` (Skia's SkVx pattern) print what gcc's build
does. C++20's three-way comparison `<=>`
(`tests/cpp/compare.cpp`) gives a class's operator function or, between
numbers and pointers, a `std::strong_ordering` (`partial_ordering` for
floating point) from `<compare>`; `a < b` of a class with only
`operator<=>` is rewritten to `(a <=> b) < 0`. `if (init; cond)` and
`switch (init; cond)` take an init statement; `T{a, b}` of an
aggregate sets its members in order (also as a local or a global, and
`int x{5}`, `long z{}` for scalars); `long long`, `signed char`,
`wchar_t`, `char16_t` and `char32_t` are types of their own (overloads,
specializations, mangled `x`, `a`, `w`, `Ds`, `Di`); a class template
named in a typedef or an alias (`using X = T<A>;`) is not instantiated
until something needs it whole (an object, a member, its size, pointer
arithmetic, a qualified name), as C++ says; `__PRETTY_FUNCTION__`,
`__VA_OPT__` and GNU's `, ## __VA_ARGS__` are there. User-defined
literals (`3_s`, `1.5_s`, `"text"_s`: a call of `operator""_s` with the
integer as unsigned long long, the floating value as long double, a
string with its length; `tests/cpp/literals.cpp`); `a != b` and
`b == a` rewritten from `operator==` (C++20); `__int128` and its
typedefs as `_BitInt(128)` aligned to 16 (GCC's); default template arguments of function
templates (`class = enable_if_t<...>`) taken in deduction, as SFINAE;
member operator templates (`template <class U> T &operator=(U &&)`);
friend functions read in their class (its own name is its instance
there); `if (T *p = f())` and `while (T *p = f())`; `std::variant`
in `<variant>` (`tests/cpp/variant.cpp`). Overloads gather from every
place a name may come from: a member function template and plain
member functions of one name are chosen among together, a qualified
call (`std::to_chars(...)`) weighs the namespace's templates too, and
an operator of a nested class (`thread::id`) is found in the
namespace around its class; of two templates fitting as well, the
more specialized one wins (`duration(const duration<R, P> &)` over
`duration(const R &)`). An object of a class is copied by a copy
constructor or member by member, never by a constructor template or
through its own conversion operator; a conversion operator may return
a reference (`operator const path &()`) and converts a class to
another class; a function binds to a reference to a function; a
range-based `for` takes `begin(x)` and `end(x)` of the class's
namespace too and keeps class iterators as objects (copied and
destroyed as such); `::name` reaches the global past a local of the
name, and a function hides a struct of its name (`::stat(...)`);
`char8_t` is a type of its own (mangled `Du`), and `u8""`, `u""`,
`U""` and `L""` are arrays of `char8_t` (C++20), `char16_t`,
`char32_t` and `wchar_t`, as their character constants are
(`tests/cpp/overloads.cpp`). The C headers under `include/sys` are
`extern "C"` as those above them are. A class's member aliases (`using
T = type;` in the class) are typedefs of its scope; an inline
namespace's names are its parent's from its opening brace (`lib::f`
inside `lib`'s inline namespace); a member `operator()` template makes
an object callable (a generic callable); a function template's
candidate instances are read whole only once chosen, so a
`static_assert` in an overload not taken stays silent; an alias
template whose arguments make it name nothing (`enable_if_t<false>`)
fails the candidate without being remembered, and a dependent value
argument is told apart by its tokens (`enable_if<!C>` is not
`enable_if<C>`); an explicit reference argument (`f<int &>(x)`) fits
a `T &` parameter; a constructor template's brace initializers
(`: value{ true }`) are passed over with it; a trailing return type
names the expanded parameter pack (`-> decltype(f(as...))`)
(`tests/cpp/members.cpp`). Pointers to members (`int P::*`, `int
(P::*)(int) const`, `&P::x`, `&P::f`, `obj.*pm`, `p->*pm`, calls
through them, `R T::*` deduced in templates; one of a base's member
converted to a derived class's, and back; `&P::f` of overloads the one
of the pointer's signature; a data member's pointer is
its offset plus one, a member function's its address (functions start
at 16), a virtual one's its vtable entry's offset plus one, odd, called
through the object's vtable as Itanium has it, either with what is
added to `this` for a base after the class's first in the high 16 bits:
8 bytes, where Itanium's pair takes 16, so a `sizeof` differs and no
such pointer is passed to code of another compiler;
`tests/cpp/memberptrs.cpp`, `tests/cpp/wtfforms48.cpp`,
`tests/cpp/memberconversions.cpp`, `tests/cpp/memberfunctionpointers.cpp`,
`tests/cpp/memberfunctionconstants.cpp`,
`tests/cpp/memberoverloads.cpp`). The detection idiom
(`struct has_size<T, void_t<decltype(declval<T>().size())>>`): a partial specialization's arguments that deduction
passes over are read again with the parameters deduced and must name
what was given (`tests/cpp/detection.cpp`); in a pattern a dependent
`decltype(...)` and a trailing return type are known per instance
only, so nothing is instantiated for them early. `auto` parameters
make abbreviated function templates (`int twice(auto x)`, `const
std::invocable<> auto &f`, `auto... xs`, in classes too: the
parameters are invented, the constraint dropped) and generic lambdas
(their `operator()` a member template, capturing what their body names
of the function's locals); `T x{a, b}` and `T x = {a, b}` call an
`initializer_list` constructor (`std::vector` has one, and one from an
iterator range); member alias templates, deleted function templates
(left out of overloads), `[[nodiscard]]` after a template header,
brace-initialized variable templates and `T::member` in a template's
signature are read (`tests/cpp/generic.cpp`). A lambda may have
template parameters of its own (`[]<size_t... N>(index_sequence<N...>)
{...}`); the rewrites behind `auto` parameters work on copies of the
tokens, so a template or concept holding them is read again as it was
written. A plain unqualified call that names nothing visible looks in
the namespaces of its arguments' classes and enums (`is_lt(ordering)`
is std's), and an operator in both operands' namespaces; an `auto`
global's initializer is read once (a lambda there is one closure);
`<ranges>` has `views::transform` and `views::reverse`, called or
piped (`tests/cpp/views.cpp`). Structured bindings (`auto [y, m, d] =
f();`, `auto &[k, v] : map`, `const auto &[a, b]`) bind each name as a
reference to a part of a hidden variable: an aggregate's data member,
`std::get<i>` of a `std::tuple` or `std::array`, an array's element
(copied element by element when bound by value). `return {a, b};`,
`x = {a, b}` and nested braces in an initializer list (`{ {1, 2}, {3,
4} }`) make the type wanted from the braces, and an array member takes
its elements without braces of its own (brace elision, SIMDe's vector
unions; `tests/cpp/bindings.cpp`). The forms WTF's headers use
(`tests/cpp/wtfforms.cpp`): `class X final`, `class [[nodiscard]] X`,
`consteval` (a call with an integer or floating result is that
constant; one returning an object is run by the program) and `if
consteval` (its first branch is the constant evaluator's, its second
the program's, as `std::is_constant_evaluated()` is true to the one and
false to the other; `tests/cpp/constantevaluated.cpp`), `constinit`, a constructor delegating to a defaulted one,
`X<U>::template f<T>()` and `x.template f<T>()`, friend classes named
with a qualifier or a template header, a parameter pack used in a
lambda (each element captured as a member of its own), constrained
`Concept auto` parameters (the concept kept as the invented
parameter's constraint), an explicit template header with `auto`
parameters too, a function template declared before its definition
(its instances wait for the body), an explicit specialization whose
parameter only the result names, `f<int>(...)` where functions named
f were declared after the template, a global whose value is no
constant (`int g = f();`, computed when the program starts), function
pointers as template arguments (`template <void (*f)(T *)>`, the
function bound by the parameter's name), class template argument
deduction through deduction guides (`Locker(Lock &) -> Locker<Lock>;`
becomes a hidden function whose result the declaration's initializer
picks), defaulted comparisons (`bool operator==(const X &) const =
default;`, a friend `operator<=>` that brings `==` with it: member by
member, bases first, `std::partial_ordering` over floating members),
nested namespace definitions (`namespace A::B { }`), placement new with
several arguments (the class's operator new, else the global one; a
class's operator new and delete are static), a constrained partial
specialization naming itself in its body, and a class assigned from
another type through any of its constructors (`span<T>` to `span<const
T>`). `<string_view>` (with `std::char_traits` and `""sv`; `std::string`
converts to a view and is made from one), and `<cmath>` with float,
long double and integer overloads and the classification functions as
calls (`std::isnan`; in C++ `math.h` declares them as functions, not
macros; `tests/cpp/cmath.cpp`). `extern "C++" { }` gives C++ linkage
back inside a C header, and a C function of another signature is
overloaded rather than redeclared. `__attribute__((weak))` and C++17
`inline` variables are weak symbols. `_Pragma("...")` is read and left
without effect, as an unknown `#pragma` is; `__builtin_sqrt`,
`__builtin_roundevenf` and the other math builtins call libm (roundeven
as rint); GCC's `__ATOMIC_*` orders are predefined; `vector_size`
(GCC's vector types) makes a vector type (see above). A braced list is
an argument too (`f({a, b})`: overloads take it as a conversion to a
class, or to a scalar when it has one element at most; a template
deduces nothing from it; the parameter's type is made from it once the
function is chosen); `T{a, {b}}` makes a class as `T x{a, {b}}` does;
class template argument deduction works in expressions (`std::span {
first, last }`) and the standard headers declare their guides (`span`,
`pair`, `array`, `tuple`, `optional`); `decltype(auto)` is deduced as
`auto`; an argument for a parameter whose type was given explicitly
converts to it (`f<unsigned char>('A')`); `is_integral` and
`make_signed`/`make_unsigned` know every integer and character type
and enums; a static member template keeps `static` when defined
outside its class (next to an overload of its name); what braces leave
out of a C++ aggregate is zero (`T x { }`, `int a[4]{9}`), and a
default member initializer may be any braced list
(`tests/cpp/deduction.cpp`).
A class may have several bases (`struct S : A, B`): each is a member of
its own, an empty one takes no room (the empty base optimization), a
pointer or reference converts to any base and back (`static_cast`,
null kept null); the first base may be polymorphic, a later one may not
(refused with a message). A base list expands packs (`struct X :
leaf<Is, Ts>...`), `using Base::Base;` inherits the constructors, and an
object of a class with conversion operators to pointers to functions is
called through the one the arguments fit best (a surrogate call:
mpark's `variant`, WTF's `Variant`, chooses its alternative so).
Class template argument deduction takes the implicit guides of the
constructors too (`R r{s}`, `Pair p(1, 2.5)`, with the defaults of the
parameters not deduced). `decltype` gives an lvalue `T&`, an xvalue
`T&&`, a name its declared type, `decltype(auto)` keeps a returned
reference, and `decltype(x)::member` names a member. SFINAE covers
`void_t<decltype(...)>` in partial specializations (of class and
variable templates), `typename U::rep` with `U` not a class, `sizeof` of
an incomplete type, a call of an object that is not callable;
`is_invocable` and `invoke_result` are SFINAE-friendly, and a braced
element that narrows (`{double}` for `int`, a pointer for `bool`) does
not convert. An object converts by a conversion function of its class
only where what that gives converts on: `operator const char *()` is no
`Exception *` and no `char *`, a scoped enum no `int`
(`tests/cpp/pointerconversion.cpp`). The first return, `return;` too,
says an `auto` function's result for the rest of its body, where a
lambda given to itself may call itself (`tests/cpp/firstreturn.cpp`);
before it that is an error. A lambda without captures is constexpr; a member
template's partial specialization, an alias with a pack of its class, a
member template declared in its class and defined outside with an
`auto` parameter, and an explicit specialization `template <> R
C::f<X>()` are read; a class template whose argument is a class not
complete yet is made when something needs it whole, and a function's
body is not made for a call in an unevaluated operand
(`tests/cpp/deduce2.cpp`, `sfinae.cpp`, `packs2.cpp`, `classes2.cpp`).
A layout that needs a class not complete there (a member holding one by
value, in C as well) is refused, naming both, where the class was
needed whole: `sizeof(make())` of a `std::pair<Later, char> make()`
with Later declared only would lay the pair out at 1 byte for good, as
g++ refuses it (`tests/cpp/diagnostics/sizeofincomplete.cpp`,
`heldincomplete.cpp`); a pointer or a reference to the class needs
nothing of it (`sizeof(std::unique_ptr<Later>)`), nor do an extern
declaration, an array of unknown bound and a conversion between
pointers to the same class or to void (`extern std::pair<Later, char>
global;`, `std::unique_ptr<std::pair<Later, char>[]>`,
`std::is_convertible_v<T *, T *>`: the instance is made at its first
use, `tests/cpp/declaredonlyinstances.cpp`). A member class of an
instance is made at its first use too, not where it is named as a
template's argument or as the element of an array of unknown bound
(`std::initializer_list<Pair>`, `std::unique_ptr<Slot[]>` of Skia's
THashMap over a class declared only, `tests/cpp/memberclassargument.cpp`),
nor in an extern declaration (`extern Box<Later>::Cell cells[];`,
`tests/cpp/memberclassarrays.cpp`).
An error inside a template instance names the instances being read and
where each was needed. WTF's `Assertions.cpp` compiles with what came
next (`tests/cpp/wtfforms2.cpp`, `wtfforms3.cpp`): GCC's
`__builtin_add_overflow`, `sub` and `mul` (the instruction and its
overflow flag when the operands and the result are one 4- or 8-byte
integer type, WTF's `Checked<T>`; computed exactly in a 130-bit
integer otherwise, `tests/overflowfast.c`); a member's default argument read when a call needs
it (it may name members declared later); a class nested in a class or
a class template defined outside it (`template <..> class Outer::Inner
{...}`); a constexpr function reading a string literal, taking a
constant by `const T &` or returning a reference (`std::max(a, b)` in
a constant); `{vs...}` in braces; base classes' enumerators and member
types; `x.f<N>()`; `static_assert` as a statement (`else
static_assert(...);`); `[[maybe_unused]]` on a parameter; `using
N::Class;` naming the class; `T(x).f();` and `M<T>(new (p) T);` as
expressions; the copy deduction candidate (`RefPtr r = makeRef();`
deduces `RefPtr`'s own arguments); a non-const `T &` binding no
temporary; forwarding references in packs (`Args &&...` keeps lvalues as
`T &`; `is_rvalue_reference<T &>` is false); overloaded member templates
of a class template each defined outside; and a constrained function
template declared only (`template <signed_integral S> S f(S, S);`)
kept apart from another constraint's definition. Then
(`tests/cpp/wtfforms4.cpp`): `typename X::template Alias<...>`; an
explicit specialization declared before a use (`template <> struct
DefaultHash<P>;`) waits for its definition; a class made while a
template's signature is read has its value arguments known; `Alias::E`
of a scoped enum's alias; braced default arguments (`Spec = { }`);
`unique_ptr<T[]>` and `make_unique<T[]>(n)`; a lambda expression is an
rvalue; overloaded member templates told apart by their parameters'
kinds and shapes; `const T *` deduced from a pointer to non-const and
`R (*)(Args...)` from a function's name (also as a constexpr argument);
a base's member types in qualified names (`V::ValueTraits::TraitType`);
a non-type template parameter of a dependent type (`typename
underlying_type<E>::type c = ...`); a free template's defaults kept
from its declaration; `x.f<T>(...)` beside a plain `f`; and at most
one user-defined conversion in an implicit conversion (a copy
constructor takes no value that would need its own class made).
`tests/cpp/wtfforms5.cpp` adds: a lambda without captures converting
to a pointer to a function (a static invoker read from its tokens); a
constructor template in an implicit conversion (not an `explicit`
one); a member template's own parameters found before its class's
members (`template <size_t length> C(const char (&)[length])` beside a
`length()`); `T (&&)[N]` and `initializer_list<T>` deduced from braces
(`toArray<uint16_t>({...})`, `std::max({3, 8, 2})`); `std::to_array`,
`lower_bound`, `binary_search`, `is_sorted`, `min_element`, `any_of`,
`copy_n`, `rotate`, `clamp` and the like, and `std::ranges::sort`,
`find`, `count`, `all_of`, ...; `static T x { ... }` of an aggregate;
`base::member` of a base by its typedef; const and non-const member
template overloads (mangled `_ZNK`, chosen by the object's constness);
`&N` of a constexpr variable; a class template's instance named before
its only partial specialization was defined. Polymorphic bases after
the first (`tests/cpp/polybases.cpp`): the vtable is ours, its first
word the offset from the subobject to the whole object, then per slot
the function and the adjustment of `this` it takes; a class has a
secondary vtable for each polymorphic subobject not at offset 0, whose
slots hold the class's final overriders, so a call through any base
reaches the override and `delete` through any base frees the whole
object; a polymorphic base goes first in the layout, and a class with
virtual functions over bases without any has its own vtable pointer
first. A virtual function of a base after the first called on the
derived object goes through that base's vtable pointer, a destructor
sets the vtable pointers back to its class's tables before its body (so
that what it calls is its class's, as the derived part is gone), and a
virtual destructor defaulted (`virtual ~A() = default;`), or the one a
class has implicitly when a base's is virtual, is made (when a vtable
holding it is used, or it is called: at the end of the unit, a member's
class complete by then), so `delete` through a base unmakes the whole
object (`tests/cpp/virtualdtors.cpp`, `tests/cpp/secondarycalls.cpp`).
A function whose covariant result is not the overridden one's as it is
(the base returned is not at the start of the derived class, or is a
virtual one) is in the base's slot by an entry that converts the result,
the ABI's covariant return thunk (`_ZTch0_h16_...`), and has a slot of
its own beside it (`tests/cpp/covariantreturns.cpp`); a variadic one is
refused.

Virtual bases (`cpp.mlx`'s section of that name) are laid out as the
Itanium ABI says, as g++ lays them out: the primary base (the first
non-virtual polymorphic base, else a nearly empty virtual base no other
base claims) or the class's own vtable pointer at 0, the other
non-virtual bases at their size without their virtual bases (a non-POD
base's tail padding reused), the members, then each virtual base once
(`tests/cpp/vbaselayout.cpp` prints the sizes and offsets g++'s build
does). A virtual base is reached through the offset its vtable holds
before the offset to the top, where the ABI puts the vbase offsets
(after the vcall offsets): a conversion to it, its members, its
functions (a null pointer stays null; the conversion back is refused,
as C++ has it). Every subobject with a vtable pointer has a table of
ours (the ABI's vcall and vbase offsets, offset to the top and a null
typeinfo before it); every base subobject with virtual bases has
construction vtables (its own functions, its virtual bases where the
whole object has them) and a VTT listing them, then its bases' VTTs. A
constructor of such a class reads its VTT from the object's first word,
which its caller sets: 0 for a complete object, whose virtual bases it
makes first (from the most derived class's initializers, an indirect
virtual base's too; the intermediate classes' are passed over), else
the VTT of the base subobject it makes; its symbol is the base-object
one (`C2`), and `C1` is an entry zeroing the word that complete objects
are made through (g++'s classes too). A destructor takes the VTT after
`this` (`D2`; `D1` its entry, which a virtual destructor's slot holds)
and unmakes the virtual bases, last, for a complete object
(`tests/cpp/vbasector.cpp` traces the constructions and destructions,
virtual calls in constructors and destructors among them). Final
overriders along virtual paths are taken per table (each slot's
adjustment of `this` is the table's own: no thunks, no vcall offsets
read; `tests/cpp/vbasecalls.cpp`). The implicit copy constructor and
assignment go member by member, the virtual base copied by the complete
object once, the vtable pointers left as they are
(`tests/cpp/vbasecopy.cpp`, `tests/cpp/vbaseforms.cpp`). Objects g++'s
code makes and ours share their layout, the vbase offsets and the
complete-object constructors and destructors (`tests/cpp/vbaselink`:
each side makes the other's objects and reads them through their
virtual bases); their vtables' slots, construction vtables and VTTs are
not g++'s, so a virtual call or a base subobject's construction across
the two does not work, and vtables nothing refers to are left out of an
object (so that g++'s of the name is the one linked). Constructors and destructors defaulted outside the class, and a
class template's friend functions made when used, followed; then
init-captures (`[f = std::move(f), &r = x, n{3}]`, a member made from
its initializer, `tests/cpp/lambdas2.cpp`), the implicit move
constructor moving the members of an rvalue, a base's scoped enum
named in a constructor's initializer (`Type::Serial`), C++20's
destroying `operator delete` (and a class's own `operator delete`
used by `delete`), `p->T::~T()`. 92 of WTF's 174 `.cpp`
files compile.
The rest of WTF followed, all 174 of its `.cpp` files compiling
(`tests/cpp/wtfforms*.cpp` hold the forms each step asked for, run
against g++'s results): `std::nullptr_t` a type of its own; lambdas in
lambdas capturing the outer one's captures; operator functions on
enums; `auto &` results; overload sets of lambdas (`using
A::operator()` across bases); implicit and defaulted assignment member
by member (moving from rvalues); class template argument deduction for
globals; designated initializers; partial specializations constrained
by `requires` and concepts with nested requirements; friend function
templates defined in their class; instances nested in their own
template named lazily (FastBitVector's `operator~`); `tuple_cat`,
`not_fn`, `<unordered_map>`, `<unordered_set>`, `midpoint`; bmalloc's
headers (libpas: empty `asm` with operands as an optimization barrier,
16-byte atomics through `cmpxchg16b`, and a second WebKit patch for
its x86 double-free check, `compiler/cc/webkit/`). The last one was a
conversion operator named in an expression (`p.operator int*()`)
whose result type a later declaration's `operator[]` took as its own.
Then all 168 of bmalloc's sources, 157 of them libpas's C
(`tests/gnuforms.c`, its expected output clang's, which libpas is
usually built with): compound literals initializing static objects
(`pas_lock x = PAS_LOCK_INITIALIZER;`) and their members read in
constant expressions (a heap configuration macro naming another's
fields, `(CONFIG).config_ptr` in a table); the typed overflow builtins
(`__builtin_usubll_overflow`); an instruction given inputs it does not
name (`int3` with the crash reason in `r11`); Valgrind's client request
(`rolq` by 3, 13, 61 and 51, then `xchgq %rbx,%rbx`: the default
answer when not run under Valgrind); default arguments given by a
declaration before the definition; `<linux/futex.h>`, and
`<string.h>` bringing `<strings.h>` as glibc's does.
An `asm` without an instruction makes no code and does what it says
(`builtins.emptyAsm`, `tests/barriers.c`): `"memory"` (or a memory
operand) is a barrier no load is taken over and no store is dropped at;
every operand is evaluated once; an input is alive until there, in a
register or the frame, where a collector that scans both finds it
(WebKit's `ensureStillAliveHere`); what `"+r"(x)` and `"=r"(y) : "0"(x)`
give back is a new value nothing is known of (`WTF::opaque`). The signal
fences are the barrier alone. The forms an operand can have are
`tests/cpp/asmoperands.cpp`. A function with an instruction in an `asm`
keeps nothing in a callee-saved register (`irgen.hasAssembledText`):
those hold its caller's values where the text reads them, and none of
them is saved below the function's locals, where a collector that scans
from one of these up would miss it (JavaScriptCore's
`callWithCurrentThreadState`; `current_state` in `tests/barriers.c`).
Inline assembly is assembled by mlx-cc itself (`asm.mlx`, an assembler
of AT&T x86-64 text): the operands are given registers by their
constraints (`a`, `b`, `c`, `d`, `S`, `D`, or any free one of rax to
r10 for `r`, `q`, `g`, `rm`; rbx, the only one of them the function has
to keep, last, so that text that reads the caller's rbx finds it:
JavaScriptCore's copy of the callee-saved registers for its collector),
only those an operand or a clobber names are touched, memory operands
(`m`) are addressed
through a register, constants (`i`, `n`) are put in as `$value`, and
`%0`, `%[name]`, the size modifiers (`%q0`, `%k[x]`, `%w0`, `%b0`,
`%h0`, `%c0`), `%%` and `%=` are replaced before the text is
assembled; the inputs are loaded from memory before the instructions
and the outputs stored after, each operand evaluated once (the
callee-saved registers the text clobbers kept around it). The assembler knows the integer, string, bit,
SSE and fence instructions with every addressing form, local labels
(`1:` with `1b` and `1f`, and named ones) for the jumps inside the
text, a call (or jump) of a symbol out of the text, a relocation as
GNU as makes it, the stack 16-byte aligned at a call (libpas's
double-free check), and the data directives (`tests/inlineasm.c`
against gcc's build;
`tests/asmencoding.c` prints each instruction's bytes, which are GNU
as's). For boot code (brixOS's boot blob, projects/brix/image) top-level
assembly also has `.code16`, `.code32` and `.code64`, `.org`, `.set`,
the system instructions (cli, sti, hlt, lgdt, lidt, ltr, invlpg,
swapgs, rdmsr, wrmsr, iretq, lretq, ljmp, in, out, fxsave, fxrstor,
xsave, xrstor, xsaveopt and xsavec (each with its `64` form), xsetbv,
the control and segment registers), segment overrides (`%gs:8`) and
relocations for `movabs $symbol, %reg` and `ljmp $sel, $symbol`
(`tests/bootasm.c`). The SSE instructions are SSE2's, SSSE3's and SSE4's over packed
values too (`paddb` to `pcmpgtq`, the shuffles, blends and roundings
with their immediates, `pmovmskb`, `ptest`): the legacy encodings of
the VEX.128 ones WebAssembly's interpreter uses, from the same table. JavaScriptCore's copy loops for the garbage collector
(`movups` through `xmm0`-`xmm3` with local labels), `rep stosq`, `divq`
and the register saves of its stack scan are written so.
JavaScriptCore came next (its build without JIT): its first unified
source compiles, and the rest is worked through from a pass over all
its 204 compile units, each form it asked for kept in
`tests/cpp/wtfforms16.cpp` to `wtfforms20.cpp`: copy elision (an
object initialized from a `T(args)` temporary of its class is made from
the arguments), functions as `template <auto f>` arguments
(`decltype(f)` their pointer type), members defined outside a partial
specialization, `template <> template <bool B> R C<X>::f` for one
instance, overloaded function templates told apart by a
specialization's parameters, class-type non-type parameters declared,
`new (arena) T` through the class's `operator new`, `if (constexpr T x
= e)`, empty braces to an `initializer_list` constructor, the
constant evaluator's opaque global addresses (`a.size()` of a
constexpr `std::array` in `static_assert`) and floating comparisons,
and inline assembly (above).
The atomic builtins (`__atomic_load_n`, `__atomic_fetch_add`,
`__atomic_compare_exchange_n`, the `__sync_*` family, `atomics.mlx`)
are locked x86 instructions (`xadd`, `xchg`, `cmpxchg`, `mfence`) on
integers and pointers of 1 to 8 bytes, in C and C++ alike
(`tests/atomics.c`): `<atomic>` and `<mutex>` (over mlxlibc's pthreads)
are written with them. `tests/cpp/headers.cpp` runs `<concepts>`,
`<bit>`, `<array>`, `<span>`, `<tuple>`, `<optional>`, `<iterator>`,
`<functional>`, `<atomic>`, `<mutex>`, `<expected>` and `<memory>`
(`unique_ptr` with a deleter, variadic `make_unique` and
`make_shared`) as g++ -std=c++23 does.
`tests/cpp/interp.cpp`
is a small interpreter (lexer, recursive descent parser, virtual nodes,
maps of variables and functions) that runs as g++ builds it;
`tests/cpp/library.cpp` is what tinyxml2 asked of the compiler:
tinyxml2 (its library and `xmltest.cpp`, 5900 lines) builds with
mlx-cc and its 528 tests pass with the output of g++'s build. Names are mangled as the Itanium
ABI says (`_ZN8geometry4areaEii`, `_ZN1SC1Ei`, `_ZNK6Matrix2atEii`),
so objects of several files link by name. `tests/cpp/*.cpp` run as g++
runs them (`tools/check_cpp.sh`, on mlxlibc and, with `--host-libc`,
on glibc).

C's `getline` and `std::getline` both apply where `using namespace std`
is in force: the functions a using-directive brings in join the
overloads of a name. Not there yet:
a pack in a lambda's explicit captures, a generic
lambda capturing `this` implicitly, a lambda with captures in a
constant expression, constant
evaluation of `<=>`, structured bindings in an
`if` or `switch` condition, `dynamic_cast` (a `static_cast` here,
refused from a virtual base) and `typeid`, a data
member of the class named in a declaration inside it (`auto get() ->
decltype(x)`; in a member template's signature it is seen), overloads
of a name joined across bases by `using B::f...;`,
exceptions (`try`, `throw` are refused),
`constexpr` over classes, pointers or floating-point values,
destruction of globals, static locals and the main thread's
thread-local objects at exit, `new`, `delete` and virtual functions in a
constant expression, a diagnosis
of writing through const (`const int x; x = 2` and `mutable` pass:
const chooses overloads and member functions only), a local class's member
functions naming the function's locals or the class itself,
a replaced or class-specific `operator new` for `new T` without
placement arguments (it calls `_Znwm`, which mlxlibcpp provides). The mangled names leave out the ABI's
substitutions (`S_`), so a name with a repeated parameter type
differs from g++'s; constructors have only their `C1` symbol (those of a
class with virtual bases `C2` and the entry `C1`, its destructor `D2`
and `D1`). Programs are linked to
glibc without symbol versions, so a symbol glibc keeps in two
versions binds the older one (`realpath` refusing a null buffer).
The C++
standard library is mlxlibcpp (`compiler/libcpp`: `<string>`,
`<iostream>`, `<sstream>`, `<vector>`, `<map>`, `<set>`, `<memory>`,
`<utility>`, `<algorithm>`, `<numeric>`, `<new>`, `<type_traits>`,
`<concepts>`, `<initializer_list>`, `<limits>`, `<bit>`, `<array>`,
`<span>`, `<tuple>`, `<optional>`, `<expected>`, `<iterator>`,
`<functional>`, `<atomic>`, `<mutex>`, `<exception>`, `<iosfwd>`,
`<numbers>`, `<variant>`, `<charconv>`, `<system_error>`, `<ratio>`,
`<chrono>`, `<thread>`, `<condition_variable>`, `<iomanip>`,
`<version>`, `<filesystem>` (over POSIX calls, with `std::u8string`
in `<string>`; `tests/cpp/filesystem.cpp`, `tests/cpp/threads.cpp`),
`<random>` (the standard's engines, and distributions and `shuffle`
drawing as libstdc++'s do: `tests/cpp/random.cpp`),
the `c*` headers, `<ranges>` with the range concepts and
the whole-range algorithms, and `<compare>` as a stub, under
`include/c++`), linked
into every C++ program by itself as `libmlxcpp.a` from `$MLX_CC_LIB`,
`lib/` next to the compiler or `/usr/local/lib/mlx-cc/lib`
(`-nostdlib++` leaves it out), together with the math library.

## Gaps

- No shared objects yet (`-shared`, roadmap phase 1 step 3); objects
  built without `-fPIE` by other compilers (absolute 32-bit addresses,
  copy relocations) are refused with a message.
- On mlxlibc, `printf("%Lf")` prints a long double exactly within
  double's exponent range and as the nearest double (infinity, zero)
  beyond it; `strtold` reads the full 64-bit significand and the `sinl`
  family is x87 code of mlxlibc's own (`tests/ldouble_math.c` compares
  both C libraries with gcc's output).
- No variable-length arrays, `_Atomic` qualifier (the `__atomic_*` and
  `__sync_*` builtins are there), `_Complex`. A
  thread-local variable is the program's own (local exec): one in a
  shared library is not supported. Inline
  `asm` has no floating-point register operands (`x`, `t`; the
  intrinsics headers get by with `__builtin_mlxcc_asm`), no `asm goto`,
  no data naming a symbol and no other sections; the x87 instructions,
  and of AVX only the VEX.128 ones the WebAssembly interpreter uses,
  are assembled. No `_Float16`. A vector type's value lives in
  memory (its operations load and store it), not in an xmm register
  across operations.
- Three kinds of arguments are not passed as the System V ABI passes
  them, though our caller and our callee agree (`va_arg` too): the
  second half of an `__int128` or of a `_BitInt` of 65 to 128 bits goes
  in an SSE register (and comes back in xmm0) where the ABI has the
  next general register (rdx); an eightbyte that is padding only (a
  struct of one `long` aligned to 16) takes an SSE register where the
  ABI gives it none; an empty struct or class takes a general register
  where gcc passes nothing. Such a value does not cross to an object
  gcc made.
- Of C's constraints on types only those above are checked. A
  structure as the operand of an arithmetic, comparison or logical
  operator, as a condition, in a cast (`(int)s`, `(struct S)1`) or with
  a scalar in `?:` is not refused yet, and neither is a conversion
  between a pointer and an integer or between pointers to different
  types without a cast, which gcc 14 refuses too. In C++ a class
  argument, initializer or returned value that no constructor or
  conversion makes from what is given is passed on as its bytes instead
  of refused (`void f(S); f(1);`).
- No optimization: the code is correct and slow.

## Check

`tools/check_cc.sh` builds mlx-cc, preprocesses the C11 standard's
macro examples (`tests/preprocess.c`), and compiles and runs every
program in `tests/` (with its second file `NAME2.c` when there is one,
and the options of `NAME.flags`: `c23.c`, `embed.c` and `bitint.c` with
`-std=c23`, `c89.c` with `-std=c89`; `ldouble.c` for the x87 long double)
against the output in `NAME.expected`, which gcc's build of the same
program printed when the test was written (clang's for `bitint.c`, gcc
13 having no `_BitInt`; `embed.c`'s follows from the standard): first on
mlxlibc, the default (each program names the loader built beside the
check's mlx-cc), with no GNU code in the process; then built with
`--host-libc` on the system's C library, and those programs on mlxlibc
as loader and C library too. Without mlxlibc beside it, mlx-cc refuses
to link. `tests/standards.c`, compiled with every variant, prints what
each predefines; `tests/netdb.c` holds mlxlibc's `inet_ntop`,
`getaddrinfo` and `getnameinfo` to glibc's on addresses (names depend on
the machine), and `tests/libc.c` its `strtod` of long hexadecimal
fractions and subnormals. Each program of `tests/diagnostics` is refused
with the message in its `NAME.error`. The programs' objects are held to
the form of an object in parts, and `objectparts.o`'s symbols to what an
object holds.

`tools/check_cc_projects.sh` builds real projects with it: zlib 1.3.1
(its `test/example.c` passes, on mlxlibc and, with `--host-libc`, on
glibc), Lua 5.4.7 on mlxlibc
as POSIX systems build it, whose official test suite (21 files in user
mode: strings, math, coroutines, the garbage collector, errors, the
debug library ...) passes as it does for gcc's build, and SQLite 3.46.1
(the amalgamation and its shell, single-threaded and thread-safe with
the math functions), whose shell runs `tests/sqlite.sql` (tables,
joins, window functions, recursive CTEs, JSON, dates, an index, a
rolled-back transaction, `PRAGMA integrity_check`) and prints what
gcc's build printed (`tests/sqlite.expected`), on mlxlibc with the
`libm.so.6` built next to it and, with `--host-libc`, on glibc. The tarballs are
downloaded, or taken from `--sources DIR`, and checked against their
SHA-256 sums.

## C headers made of Mlx: mlx-cheaders

A library written in Mlx for C and C++ programs (compiler/capi/icu) declares
its interface once, in Mlx modules, and `mlx-cheaders OUT MODULE.mlx...`
(compiler/cc/cheaders.mlx) writes the headers C includes. It reads the
modules with the Mlx compiler's own parser. Enums, structures (all
declared first, so that one may point to another), function types (a
value of one is a pointer in C), aliases, constants and `extern("c")`
functions become their C forms. A `pub fn` named in capitals becomes a
macro: of an expression when its body is one `return`, else of
statements, with its `*T` parameters the lvalues it writes and its
locals named apart. Other `pub fn`s become static inline functions. The
Mlx of the macros is real: it compiles and runs as Mlx, and
compiler/capi/icu/tests/api.mlx tests it so.
