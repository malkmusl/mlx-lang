# Mlx 1.0 normative conflicts

## Open normative gaps

These are omissions rather than contradictions, but they prevent a conforming
implementation from choosing behavior without designing new language rules.

### Atomic builtin call shapes (resolved)

`spec/00-language/atomics-tls.xml` now fixes the call shapes
(`<CallShapes>`): `@atomicLoad(T, pointer, order)`,
`@atomicStore(T, pointer, value, order)`, `@atomicRmw(T, pointer, op,
value, order)` answering the old value, `@cmpxchgStrong` and
`@cmpxchgWeak(T, pointer, expected, new, success, failure)` answering
`(bool, T)`, `@fence(order)`; the orders and operations are bare names; the
valid order combinations are the C11 ones. The canonical compiler implements
them on x86_64 and aarch64 (`tests/295_atomics_runtime.mlx`); Stage 0
(mlx0) still reports MLX-E9001.

### Vector builtin call shapes

`spec/00-language/vectors.xml` names `@splat`, `@shuffle`, `@reduce`, and
`@select`, but does not define their arguments, reduction-operation encoding,
shuffle-mask representation, or exact result typing. Stage 0 recognizes every
name and reports a structured lowering error until those contracts are
normative.

### Reflection metadata schemas

`spec/00-language/comptime.xml` requires `@typeInfo`, `@hasDecl`, and `@decl`,
but does not define the value schema returned by `@typeInfo` or declaration
metadata/lookup behavior. Stage 0 implements reflection operations whose result
is unambiguous from the specification and emits MLX-E5005 for these unresolved
metadata operations.

### Language-version value

`spec/00-language/modules.xml` requires `@languageVersion`, but does not define
its result type or value format. Stage 0 recognizes the zero-argument builtin
and emits MLX-E5005 rather than selecting a private representation.

### Conversion builtin signatures

`spec/00-language/types.xml` names the conversion builtins without defining
their call shapes. The only concrete example is target-first
`@ptrFromInt(*volatile u32, address)` in `spec/00-language/unsafe.xml`. Stage 0
provisionally applies that target-first, two-argument shape consistently to the
other conversion builtins; this must not be treated as a finalized normative
contract.

### Non-pointer optional layout

`spec/00-language/types.xml` fixes the null niche representation for `?*T`, but
does not define the size, alignment, tag placement, or ABI representation of a
general non-pointer `?T`. Stage 0 therefore implements null-niche optional
pointers and preserves the existing present-value path for other optionals,
without exposing an invented general optional layout through reflection.

### Thread-local storage ABI (resolved on x86_64)

`spec/00-language/atomics-tls.xml` now defines the model (`<TLS>`): a
thread's threadlocals lie in the thread-local area at its arena's end
(r15 on x86_64, `[r15 + offset]`, no relocation and no thread pointer),
laid out in declaration order at each type's alignment and at most 65536
bytes; every area starts as a copy of the program's thread-local image
(`__mlx_tls_image`, `@tlsImage()`), which `_start` copies for the main
thread and whoever starts a thread copies for it. The canonical compiler
implements it on x86_64 Linux, and for brixOS the same `_start` maps and
starts the area through memory_map (checked in its bytes by
`tests/run_threads.sh`; run on brixOS only by a probe outside the tree,
on the branch of steps 5 and 9: five programs with threadlocals, one at
the 65536-byte limit, each exited 13 at `-smp 1` and `-smp 4`; no check
in the tree runs it yet, step 8's threads are the first to need one)
(`tests/186_threadlocal_runtime.mlx`,
`tests/threads/threadlocal_main_runtime.mlx`) and refuses a threadlocal
that is left in a plugin, a shared object, a freestanding program or an
aarch64 one with MLX-E9001, since none of them has such an area (aarch64
until every thread there has an arena of its own). Stage 0 (mlx0) does not
parse a `threadlocal` declaration (MLX-E2001, "Expected top-level
declaration").

### Standard thread API details

`spec/04-stdlib/thread.xml` fixes the `Thread.spawn(allocator, worker, args)`
shape and ownership rules at a high level, but does not define the `Thread`
handle layout, worker return/error propagation, `join` and `detach`
signatures, stack-size policy, or allocator lifetime requirements. Raw target
thread primitives may be exposed independently, but the high-level API cannot
invent these observable contracts.

### Networking API surface

`spec/04-stdlib/posix.xml` requires socket operations by name and the Linux
backend requires direct syscalls, but no normative `std.net` module or socket
address, endpoint, TCP/UDP, resolver, or event-loop API is specified. Raw
`std.os.linux`/`std.posix` wrappers can follow the platform ABI; a portable
`std.net` interface requires an added normative contract.

### Materialized Wayland declaration names

`spec/06-wayland/wayland.xml` requires typed client/server declarations
generated from protocol XML but does not define how XML names become Mlx
identifiers. XML names may start with a digit (`wl_output.transform` entry
`90`) or collide with Mlx keywords (the `wl_display.error` event). The
materializer keeps XML spelling, prefixes a leading digit with `_`, appends
`_` to keywords, uses PascalCase for enum and payload types, camelCase for
request methods and `send` + PascalCase for event methods. This is a
provisional std convention, not a normative mapping.

### Wayland public runtime API shape

`spec/06-wayland/wayland.xml` lists what `std.wayland.client` and
`std.wayland.server` provide but not their signatures, the event delivery
model, or how nullability of object and string arguments is expressed in Mlx
types. `std.wayland` provides per-object handler functions with typed
`decodeEvent`/`decodeRequest` unions, libwayland-style sticky request
failures, `?*const Proxy` parameters for nullable objects, `?[]const u8` for
nullable request strings, and `std.string.String` (null as a zero pointer)
for decoded strings. fd arguments are duplicated when sent, so callers keep
ownership, and received handles are owned by the handler.

### Function inline modifier strength

`spec/00-language/grammar.ebnf` admits `inline` and `noinline` declaration
modifiers, but no normative rule says whether `inline` is mandatory, a strong
request, or an ordinary optimization hint, nor what happens when a requested
function cannot be inlined. The canonical compiler therefore treats `inline`
as a conservative best-effort request and `noinline` as a veto; failure to
inline does not change program semantics or produce an invented diagnostic.

### Foreign C functions on x86_64 Linux

`spec/03-formats/elf64.xml` allows dynamic linking "after the static/bootstrap
path" without fixing its shape, and `spec/01-abi/foreign-abi.xml` listed only
`sysv`, `win64` and `syscall`. The compiler now accepts `extern("c")` (and
`extern` without a string) as the target's C ABI, as on the aarch64-android
branch, and writes a program that imports or exports functions as an
`ET_EXEC` loaded by the system dynamic linker with `DT_NEEDED libc.so.6` plus
each `--library NAME`. The `--library` option and always linking libc are
provisional choices; `spec/01-abi/foreign-abi.xml` records the rules.

### Vulkan in the standard library

`spec/04-stdlib/std.xml` does not mention Vulkan. `std.vulkan` follows the
Wayland precedent: the canonical registry (`vk.xml`) is materialized while
the standard library is bootstrapped, by Mlx code, into a normal module. The
naming (enum members in camelCase without their prefix, `VK_`-less constants,
wrappers taking their dispatch table first), the selected extensions and the
loader's behavior (one driver per `Driver`, no device merging or layers)
are provisional std conventions, not normative mappings.

### Aggregate returns of at most 16 bytes

`spec/01-abi/mlxcc-x86_64.xml` `<NormalReturn>` returns register-compatible
values of at most 16 bytes in `rax`/`rdx` (or `xmm0`/`xmm1`) and only larger
or MEMORY-class ones through caller-provided storage. The canonical compiler
returns every struct, union and array through caller-provided storage (the
hidden pointer first, as the spec's rule for larger returns has it), small
ones included; scalars, slices, tuples and error unions use the registers
(`docs/reference/abi.md`, `tests/329_return_storage_runtime.mlx`).
