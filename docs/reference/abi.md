# ABI: calling conventions

**Normative source:** `spec/01-abi/mlxcc-x86_64.xml`, `spec/01-abi/foreign-abi.xml`

**Source tests:** `121_slice_parameter_abi_runtime.mlx`,
`122_slice_return_abi_runtime.mlx`, `123_slice_stack_argument_abi_runtime.mlx`,
`124_struct_register_return_runtime.mlx`, `125_array_memory_return_runtime.mlx`,
`126_struct_argument_return_runtime.mlx`, `127_syscall_getpid_runtime.mlx`,
`128_syscall_six_args_runtime.mlx`, `136_six_register_parameters_runtime.mlx`,
`115_multi_return_runtime.mlx`, `116_multi_return_two_registers_runtime.mlx`,
`117_multi_return_memory_runtime.mlx`, `46_error_union_abi_runtime.mlx`,
`58_error_union_slice_abi_runtime.mlx`, `59_error_union_float_abi_runtime.mlx`,
`61_error_union_memory_abi_runtime.mlx`, `62_error_union_multi_register_abi_runtime.mlx`,
`323_error_union_payload_words_runtime.mlx`,
`177_float_sse_runtime.mlx`, `178_float_cast_abi_runtime.mlx`,
`186_threadlocal_runtime.mlx`, `198_direct_and_indirect_call_runtime.mlx`,
`130_function_pointer_runtime.mlx`, `229_aggregate_field_assignment_runtime.mlx`

This chapter covers two distinct ABIs that Mlx defines:

- **mlxcc** — the internal calling convention every ordinary `fn` uses, defined
  in `spec/01-abi/mlxcc-x86_64.xml`. It is close to (but not identical to) the
  x86_64 System V ABI.
- The **foreign ABI**, defined in `spec/01-abi/foreign-abi.xml`, used by
  `extern("sysv")`, `extern("win64")`, and `extern("syscall")` declarations
  when Mlx code calls (or is called by) non-Mlx code, including the Linux
  kernel directly.

This is not a guide chapter; it documents implementation-level contracts.
Where the guide's [Functions](../guide/04-functions.md) chapter says a value
"crosses the call boundary," this chapter says exactly how.

## Registers and stack

mlxcc's integer/pointer argument registers, stack discipline, and
caller/callee-saved sets are fixed by `spec/01-abi/mlxcc-x86_64.xml`:

```xml
<Stack grows="down" alignmentBeforeCall="16" redZone="false"/>
<IntegerArgumentRegisters>rdi rsi rdx rcx r8 r9</IntegerArgumentRegisters>
<FloatArgumentRegisters>xmm0 xmm1 xmm2 xmm3 xmm4 xmm5 xmm6 xmm7</FloatArgumentRegisters>
<CallerSaved>rax rcx rdx rsi rdi r8 r9 r10 r11 xmm0-xmm15</CallerSaved>
<CalleeSaved>rbx rbp r12 r13 r14 r15 rsp</CalleeSaved>
```

A function begins at a multiple of 16 bytes (the bytes before it, after
the function above, are never run), so a function's address is even and
its low bits are free: a word that is a function's address or an odd
number tells the two apart
(`tests/442_function_alignment_runtime.mlx`). A function's address as an
integer is `@intFromPtr(name)`, and `@ptrFromInt(fn(...) -> T, word)`
makes the function of it again; `&name` is the address of a copy of the
function value, not the function's.

That is the same register order and stack-growth direction as the x86_64
System V ABI, with no red zone. `136_six_register_parameters_runtime.mlx`
exercises all six integer argument registers directly:

```mlx
fn combine(a: u8, b: u8, c: u8, d: u8, e: u8, f: u8) -> u8 {
    return a + b * 2 + c * 3 + d * 4 + e * 5 + f * 6
}

pub fn main() -> u8 {
    return combine(1, 2, 3, 4, 5, 6)
}
```

(`tests/136_six_register_parameters_runtime.mlx`)

A seventh integer argument spills to the stack. `123_slice_stack_argument_abi_runtime.mlx`
passes five `u8` values (`a`..`e`, filling five of the six integer argument
registers) and then a slice; since the slice needs two eightbytes and only
one integer register remains, `ArgumentAssignment`'s atomic-aggregate rule
sends the whole slice to the stack instead of splitting it — the fixture's
own comment states the slice's length ends up as "the seventh stack
argument":

```mlx
// The slice consumes two physical slots; its length is the seventh stack argument.
fn select(a: u8, b: u8, c: u8, d: u8, e: u8, values: []const u8) -> u8 {
    var result: u8 = a + b + c + d + e
    for item in values {
        result = result + item
    }
    return result
}

pub fn main() -> u8 {
    const values = [_]u8{1, 8}
    return select(1, 1, 1, 1, 1, values[0..])
}
```

(`tests/123_slice_stack_argument_abi_runtime.mlx`)

`ArgumentAssignment` in the spec makes this precise: stack arguments use
"naturally aligned slots of at least 8 bytes," final pre-call `rsp` alignment
is 16 bytes, and a multi-eightbyte aggregate (such as a slice) is assigned
registers atomically — if it cannot fully fit in the remaining registers, the
*whole* aggregate goes to the stack rather than being split across the
register/stack boundary.

## Float/SSE arguments and returns

`f32`/`f64` values use the SSE class and are passed/returned in the
`xmm0`..`xmm7` float argument registers, banked independently from the
integer registers:

```mlx
fn arithmetic(left: f64, right: f64) -> f64 {
    return (left + right) * right / left - right
}

fn mixed(integer_a: u8, float_a: f64, integer_b: u16, float_b: f32) -> u8 {
    if integer_a != 7 { return 1 }
    if float_a != 1.5 { return 2 }
    if integer_b != 513 { return 3 }
    if float_b != @floatCast(f32, 3.5) { return 4 }
    return 13
}
```

(`tests/177_float_sse_runtime.mlx`; `mixed` shows an integer and a float
argument interleaved in source order while still drawing from separate
integer/SSE register banks)

What decides the bank is the value's type, not its operands': a comparison
of two floats (`x < y` with `x: f64`) is a `bool` and goes in an integer
register like any other `bool`, also when it is passed straight as an
argument (`check(x < y, ...)`). On both backends the call's argument
classification asks `State.isFloatValue`, which counts `icmp`/`fcmp`
results as integers even though the LIR types an `fcmp` by its operands
(`tests/456_float_comparison_values_runtime.mlx`; on aarch64 the same rule
picks `w`/`x` registers over `d`/`s` ones).

`178_float_cast_abi_runtime.mlx` pushes both banks to their limits in one
call — seven `u8` integer arguments (filling all six integer registers plus
one stack slot) and nine `f64` arguments (filling all eight `xmm` registers
plus one stack slot), then checks specific elements from each bank landed
correctly:

```mlx
fn overflowBanks(i0: u8, i1: u8, i2: u8, i3: u8, i4: u8, i5: u8, i6: u8, f0: f64, f1: f64, f2: f64, f3: f64, f4: f64, f5: f64, f6: f64, f7: f64, f8: f64) -> u8 {
    if i0 != 1 || i5 != 6 || i6 != 7 { return 1 }
    if f0 != 1.0 || f7 != 8.0 || f8 != 9.0 { return 2 }
    return 13
}
```

(`tests/178_float_cast_abi_runtime.mlx`)

`tests/312_float_arguments_runtime.mlx` mixes integer and float parameters
past the sixth integer register, and takes `@intFromFloat(T, value)`
without a declared result type.

Normal-return floating values use `xmm0` (and `xmm1` for a second
eightbyte), per `<NormalReturn><Floating first="xmm0" second="xmm1"/>`.

## Slices: pointer + length

A slice (`[]T`) is not a single scalar for ABI purposes — the spec's
`AggregateClassification` rules classify it as a two-eightbyte aggregate (a
pointer eightbyte and a length eightbyte), so it is passed and returned as a
`{pointer, length}` pair through whichever register/stack slots its position
resolves to:

```mlx
// A slice parameter is transported as pointer plus length and remains iterable.
fn second(values: []const u8) -> u8 {
    return values[1]
}

pub fn main() -> u8 {
    const values = [_]u8{4, 13}
    return second(values[0..])
}
```

(`tests/121_slice_parameter_abi_runtime.mlx`)

Returned, a plain slice fits the 16-byte register-return path and comes back
in `rax`/`rdx` (pointer in `rax`, length in `rdx`), per `NormalReturn`'s
two-eightbyte register rule:

```mlx
// A plain slice return transports both pointer and length through rax/rdx.
fn tail(values: []const u8) -> []const u8 {
    return values[1..]
}
```

(`tests/122_slice_return_abi_runtime.mlx`)

The [Unsafe and safety](../guide/09-unsafe-and-safety.md) chapter notes that
a slice "carries its length across a call boundary (part of its ABI)" — this
is exactly that mechanism: the length travels as a real ABI value, not
something recovered from the pointee, which is what lets a callee's
bounds check on a parameter slice be sound.

Stored, a slice is written whole as well: assigning to a slice local
(again, from a literal, a call, a sub-slice or inside a loop) writes both
of its components, and assigning to a field of slice type writes the
length 8 bytes after the pointer. An optional slice (`?[]const u8`) is the
slice itself, two words in registers and in memory, with null as pointer
0 and length 0; `null` passed, returned or assigned where one is wanted
becomes that pair, so the arguments after it keep their registers. Before,
assignment wrote the pointer only (a local kept its old length, a field had
none) and an optional slice was one word, so its length was lost on the way
(`tests/274_slice_assignment_runtime.mlx`). The nullable strings of the
generated Wayland requests (`wl_data_offer.accept`) are such optional
slices.

An optional of anything but a pointer, a function or a slice is tagged:
the payload and then a tag, 1 when a value is present. In registers the
tag is the word after the payload's (`?u32`, `?usize` and `?f64` are two
words, returned in `rax` and `rdx`: a `?f64` is not in `xmm0`, its
payload's bits are the first word); in memory it is the byte after the
payload's bytes (`@sizeOf(?u32)` is 5, `@sizeOf(?u8)` 2, `@sizeOf(?f64)`
9, at the payload's alignment), so a `?usize` holding 0 is not null, nor
a `?f64` holding 0.0 or -0.0 (which keeps its sign), a `?bool` holding
false or an optional struct whose fields are all zero, and zeroed memory
is null. An optional struct, union or array is a memory value like its
payload: its address, the payload at offset 0 and the tag byte after it.
`null` becomes the absent value wherever one is wanted, `== null` reads
the tag, `.?` the payload (`tests/404_optional_zero_runtime.mlx`). That
includes an inline function's result, a generic function's `?T`
argument after its `T`, and the branches of an `if` or a `match` of
which one is a `T` and another a `?T`, which makes the whole a `?T`.
An optional pointer stays the pointer, null being 0; an optional slice
is null when its pointer is 0, so a slice of length 0 that points
somewhere (`""`, `buffer[2..2]`) is present. Before, an optional float
was its payload alone, null being the word 0: `fn give() -> ?f64 {
return 0.0 }` compared equal to null. And an inline function's `return
0` as a `?u8` was not made one (the caller read a tag word it did not
have), `if c { value } else { maybe }` was typed as its first branch,
`T`, so the else branch's null read as present, and `null` for a
generic `?T` after `T` was passed as one word
(`tests/526_optional_zero_values_runtime.mlx`, for each of `?u8`,
`?i64`, `?bool`, `?f32`, `?f64` 0.0 and -0.0, an optional struct and
`?[]const u8`: returned, passed, inlined, in locals, `if`s, `match`es,
fields, array elements and through pointers). A module-level optional
given a value is written into the data with its tag, a float's bits or a
struct literal's bytes too (refused before, MLX-E9001); one given `null`
or `undefined` stays zeroed, absent
(`tests/527_optional_zero_globals_runtime.mlx`).

A local of several words (a slice, an optional slice, an error union)
normally lives in one frame slot per word, which the optimizer forwards
and promotes to registers. When the module takes the local's address
(`&value`), its words share one block of the frame, pointer first and
length 8 bytes after it, so a store through that address (`into.* = text`
in a callee, `pointer.* = text` through a local pointer) changes every
word the local reads back; and `pointer.*` of a pointer to such a type
loads every word, so `into.*.length` is the length. Before, the words
were kept apart and the store reached the pointer alone, while the load
took one word (`tests/303_slice_address_runtime.mlx`, run by
`tests/run_literals.sh`). The block is laid out as memory has the type:
a tagged optional's tag is the byte after its payload's bytes (at 1 for a
`?u8`, at 4 for a `?f32`), stored and loaded as that byte by the local as
by the pointer; it was the word 8 bytes after the payload, so `at.*` of
`&local` read no tag and `at.* = null` left the local present. A local
optional struct, union or array is held by its storage's address as the
struct itself is, and `&local` is that address; it was the slot holding
the address, so `at.*` read past it and `at.* = null` overwrote the frame
(`tests/526_optional_zero_values_runtime.mlx`).

## Aggregate (struct/array) argument and return classification

`AggregateClassification` in `mlxcc-x86_64.xml` fixes the size threshold:
non-packed aggregates of 1..16 bytes are split into one or two eightbytes and
classified INTEGER/SSE/MEMORY recursively; anything larger than 16 bytes (or
whose eightbytes can't be satisfied by available registers) is passed/returned
via memory instead.

A struct, union or array result does not take that register path yet:
every one, the 16-byte struct of two `u64` fields below included, comes
back through storage its caller provides (see the hidden return storage
further down; `NormalReturn`'s registers for aggregates of at most 16
bytes are an open deviation, SPEC_CONFLICTS.md):

```mlx
// Even a 16-byte struct comes back through caller-provided storage.
const Pair = struct {
    first: u64
    second: u64
}

fn make_pair() -> Pair {
    return Pair.{ .first = 7, .second = 12 }
}
```

(`tests/124_struct_register_return_runtime.mlx`)

A struct argument is likewise copied into ABI-appropriate storage (registers
here, since `Pair` is two `u8` fields) before the call, and struct fields are
value-copied rather than referenced:

```mlx
// Struct arguments are copied into caller-owned ABI storage before the call.
const Pair = struct {
    first: u8
    second: u8
}

fn swap(value: Pair) -> Pair {
    return Pair.{ .first = value.second, .second = value.first }
}
```

(`tests/126_struct_argument_return_runtime.mlx`)

Aggregate field *assignment* (as opposed to argument passing) copies bytes
the same way — assigning one struct-typed field to another does not alias:

```mlx
// Aggregate field assignment copies the value bytes rather than its address.
holder.pair = replacement
```

(`tests/229_aggregate_field_assignment_runtime.mlx`)

Every such copy is one `mem_copy` LIR instruction: on aarch64 a call to the
runtime's `__mlx_mem_copy` (x0 = destination, x1 = source, x2 = byte count;
8 bytes at a time, then the rest), on x86_64 an inline `rep movsb`. Sizes
that are not a multiple of 8 copy exactly
(`tests/266_mem_copy_sizes_runtime.mlx`).

Where a copy lives depends on who owns it. Aggregate literals, `var` copies
and assignment copies come from the aggregate arena (an `alloca` with a
byte count), which is never freed. Those whose address cannot outlive the
function move into its
frame instead (`ir/escape.mlx`, after the other LIR passes): one whose
address is never returned, never stored outside the function's own
memory, and only handed to callees whose parameter lets nothing out (the
callee may read through it). A frame region is zeroed where the
allocation runs, as the arena's memory is, unless a copy of the whole
value fills it at once; one inside a loop moves only when its address is
kept nowhere but its own binding, so no older pass's value is still
reachable when the next pass reuses the bytes. The limits are 1 KiB an
allocation and 8 KiB a frame (a thread may run on a small stack). A
struct literal handed to a reading callee, or a `var` made in every pass
of a loop, then no longer grows the arena
(`tests/328_aggregates_in_frame_runtime.mlx`). Larger than the limit,
or handed to a callee as a slice (`digits[0..count]`, even to one that
only reads it), an array stays in the arena, and so does a struct
`var` given another value or a struct an `if` expression chooses: what
std runs every frame (text, images, widgets, a terminal's frame, an
app's look) and
`std.text`'s numbers keep clear of these, with their working memory in
the records they serve and digits written straight into the caller's
line (`tests/525_std_drawing_arena_runtime.mlx`). A `const` local's copy is a region of the function's frame
instead (the same `alloca` with `arg1 == 1`): the frame-size estimate adds
its bytes, and nothing of it may be handed back by address. So is the
value a `for` gives its body, a copy of the element. A struct,
union or array result is copied into its caller's storage anyway (below),
but a returned slice of an array held in such a local
(`copy.bytes[0..2]`) would point into the frame: `return` rebases it onto
an arena copy of the whole local
(`tests/265_aggregate_value_copy_runtime.mlx`). A local tuple or error union
that something points at lies in the frame as well, with the structs and
arrays it holds, and is copied out in the same way: the whole, an element, a
slice of one, or what is read through the pointer
(`tests/986_returned_parts_of_locals_runtime.mlx`). `return` does so only in
a function that has such a local; a slice the local merely holds (a field of
slice type) points elsewhere and comes back as it is
(`tests/273_const_return_paths_runtime.mlx`). Any other way to return an
address into the frame, the slice in a field or an optional, or `&copy`
itself, is the error `MLX-E6011`
(`spec/00-language/ownership.xml`, "Frames";
`tests/985_returned_addresses_runtime.mlx`).

A 20-byte array exceeds the 16-byte register-return threshold, so it returns
through caller-owned hidden memory instead:

```mlx
// An aggregate larger than 16 bytes uses caller-owned hidden return storage.
fn make_values() -> [20]u8 {
    return [_]u8{1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20}
}
```

(`tests/125_array_memory_return_runtime.mlx`)

Per `NormalReturn`'s rule for larger/MEMORY returns, this hidden-storage
pointer is passed as the *first* integer argument (ahead of the callee's own
declared parameters, per `ArgumentAssignment`'s "a hidden large-return
pointer, when present, consumes rdi before user integer arguments"), and
is returned unchanged in `rax`. On aarch64 it is the first integer argument
too (`x0`, not AAPCS64's `x8`), and comes back in `x0`.

In LIR the storage is a `param` before the declared ones, marked
`FLAG_RETURN_SLOT` like the function's label. Every `return` copies its
value there, before the function's defers run (so a defer changing a local
afterwards does not change what the caller gets), and hands back the
storage's address. A `return` whose value is itself such a call passes
the same storage on instead of copying. The caller makes the storage
where the call is, an `alloca` of the result's size passed as the call's
first argument, and the call's value is that storage's address: escape
analysis keeps it in the caller's frame unless the result's address
outlives the caller, so a struct returned and used by value costs no arena
memory. Whether a function takes the storage follows its declared result,
for direct, method, generic and indirect calls alike, and the optimizer
checks that each direct call agrees with its callee
(`tests/329_return_storage_runtime.mlx`).

## Packed structs

A `packed struct` (spec aggregates.xml, PackedLayout) is one integer:
its fields occupy their exact bit widths from bit 0 upwards, in
declaration order, with no padding, and the struct's size and alignment
are those of the smallest of u8, u16, u32 and u64 that holds the bits
(so a 27-bit struct is 4 bytes aligned to 4, as a C bit-field group in an
`unsigned int` is). A wider struct than 64 bits is refused. As an
argument or a result it is classified as that integer's size would be
(the aggregate classification above). Fields are never addressed: the
compiler loads the word, shifts and masks (`ir/lower.mlx`,
`packedFieldLoad`/`packedFieldStore`).

## Multiple returns

A source-level multiple return (`-> (T, U, ...)`) is classified exactly as
its concrete tuple layout under the same aggregate rules — small tuples use
the normal register-return path, larger ones use hidden memory storage:

```mlx
fn connect() -> (u8, u8) {
    return -> (7, 6)
}

fn main() -> u8 {
    const result = connect()
    return result.0 + result.1
}
```

(`tests/115_multi_return_runtime.mlx`; two `u64` fields still fit in
`rax`/`rdx` — `tests/116_multi_return_two_registers_runtime.mlx`)

Three `u64` values (24 bytes) exceed the 16-byte threshold and fall back to
memory return:

```mlx
fn triple() -> (u64, u64, u64) {
    return -> (4, 5, 6)
}
```

(`tests/117_multi_return_memory_runtime.mlx`)

The self-hosted compiler returns a tuple between Mlx functions in
registers instead, a word per register (`rax`, `rdx`, `rcx`, `r8`, `r9`,
`r10`, `r11`, `rsi`, `rdi`; `x0` to `x7` on aarch64), so a tuple holding a
slice and two integers comes back whole
(`tests/311_wide_tuple_runtime.mlx`). Exported functions keep the C ABI.
A result that is a tuple or an error union and has more words than there
are registers (nine on x86_64, eight on aarch64) is refused with MLX-E9001:
return a struct, which goes through the caller's storage.

In memory a tuple has the layout of a struct with its elements as fields,
and an error union is its tag word and then the payload at the payload's
alignment, eight at least (`tests/981_tuple_and_error_union_places_runtime.mlx`).

## Error unions (`!T`) across the call boundary

`ErrorUnionReturn` defines a dedicated transport shape for `!T`: the error
tag always occupies `rax` (zero on success, non-zero on failure), and the
payload — since `rax` is taken — uses a *separate* payload register bank
rather than the normal-return registers:

```xml
<ErrorUnionReturn errorRegister="rax" successValue="0" failure="non-zero">
  <IntegerPayloadRegisters>rdx rcx r8 r9</IntegerPayloadRegisters>
  <FloatPayloadRegisters>xmm0 xmm1 xmm2 xmm3</FloatPayloadRegisters>
</ErrorUnionReturn>
```

A small scalar payload (`!u8`) rides in the payload bank and survives being
forwarded through an intermediate function unchanged:

```mlx
// Tests forwarding and unwrapping a !u8 result across calls; the ABI path must deliver payload 7.
fn source() !u8 {
    return 7
}

fn forward() !u8 {
    return source()
}
```

(`tests/46_error_union_abi_runtime.mlx`)

The same forwarding pattern is exercised for a slice payload (pointer+length
riding two payload registers):

```mlx
fn source() ![]const u8 {
    return "abc"
}
```

(`tests/58_error_union_slice_abi_runtime.mlx`)

An optional slice and a tuple holding a slice take as many payload
registers as they have words (`rdx` and on), and an `!f32` returns its
payload as an f32 in `xmm0` even when the function returns a float
literal (`tests/323_error_union_payload_words_runtime.mlx`).

...and for a float payload, which uses the float payload bank (`xmm0`) while
`rax` still carries the error tag:

```mlx
fn source() !f64 {
    return 1.5
}
```

(`tests/59_error_union_float_abi_runtime.mlx`)

A payload that fits within four INTEGER and four SSE payload registers uses
that bank in layout order — a two-element `[2]u64` array payload (16 bytes,
two INTEGER payload registers) still returns by register:

```mlx
fn source() ![2]u64 {
    return [_]u64{6, 7}
}
```

(`tests/62_error_union_multi_register_abi_runtime.mlx`)

A larger payload (a five-element `[5]u64`, 40 bytes) exceeds the payload
register bank and instead uses caller-provided payload storage, passed as the
first integer argument, exactly as for an oversized plain return — `rax`
still carries only the error tag:

```mlx
fn source() ![5]u64 {
    return [_]u64{1, 2, 3, 4, 5}
}
```

(`tests/61_error_union_memory_abi_runtime.mlx`)

## Function pointers and indirect calls

A function value assigned to a variable of function-pointer type (`fn(...) ->
T`) can be called indirectly, and both the direct and indirect calls to the
same underlying function go through the same mlxcc argument/return
convention:

```mlx
fn increment(value: u8) -> u8 {
    return value + 1
}

fn invoke(callback: fn(u8) -> u8, value: u8) -> u8 {
    return callback(value)
}

pub fn main() -> u8 {
    const direct = increment(5)
    const callback: fn(value: u8) -> u8 = increment
    return direct + invoke(callback, 6)
}
```

(`tests/198_direct_and_indirect_call_runtime.mlx`; a simpler version of the
same pattern is `tests/130_function_pointer_runtime.mlx`)

## The foreign ABI: `extern` and raw syscalls

`spec/01-abi/foreign-abi.xml` defines three supported foreign conventions —
`extern("sysv")` (the standard x86_64 System V ABI, for calling/being called
by C-family code), `extern("win64")` (the Windows x64 ABI, with its 32-byte
shadow space), and `extern("syscall")` (a target-defined raw syscall ABI).
`mlxcc` itself is a fourth, internal convention distinct from all three.

For Linux x86_64, `extern("syscall")` is explicit about register placement:

```xml
<Rule>extern("syscall") is target-defined raw syscall ABI; on Linux x86_64 syscall number is rax and arg4 uses r10 instead of rcx.</Rule>
```

A zero-argument-beyond-the-number syscall (`getpid`, syscall number 39) shows
the minimal shape — the syscall number is the function's own first
parameter:

```mlx
// extern("syscall") lowers directly to the Linux x86_64 raw syscall ABI.
pub extern("syscall") fn raw0(number: usize) -> isize {}

pub fn main() -> u8 {
    const pid = raw0(39)
    if pid > 0 {
        return 0
    } else {
        return 1
    }
}
```

(`tests/127_syscall_getpid_runtime.mlx`)

A six-kernel-argument syscall (`mmap`, number 9) exercises every argument
register the raw syscall ABI defines, including the `r10`-for-arg4 override
called out above — a normal mlxcc/sysv call would have used `rcx` for the
fourth integer argument, but the kernel calling convention reserves `rcx` for
the `syscall` instruction's own use and substitutes `r10`:

```mlx
// mmap exercises all six kernel argument registers, including arg4 in r10.
pub extern("syscall") fn raw6(number: usize, a1: usize, a2: usize, a3: usize, a4: usize, a5: isize, a6: usize) -> isize {}
pub extern("syscall") fn raw2(number: usize, a1: isize, a2: usize) -> isize {}

pub fn main() -> u8 {
    const address = raw6(9, 0, 4096, 3, 34, -1, 0)
    if address < 0 {
        return 1
    }
    const result = raw2(11, address, 4096)
    if result != 0 {
        return 2
    }
    return 0
}
```

(`tests/128_syscall_six_args_runtime.mlx`; `raw2` here is `munmap`, syscall
number 11)

The foreign-ABI spec also fixes the C-compatible scalar type aliases
(`c_char`, `c_int`, `c_long`, `c_size`, ...) and the opaque-pointer type
(`*anyopaque`) used at an `extern("sysv")`/`extern("win64")` boundary, and is
explicit that conformance never requires a C preprocessor, C parser, Clang,
libclang, or header translator (`NoRequiredCParser`).

## C functions: `extern("c")` and `export fn`

`extern("c")` (or `extern` without an ABI string) declares a bodiless
function with the target's C ABI, imported from a shared library at load
time under its source name; `export fn` defines an Mlx function the dynamic
linker (and so C code) can see under its plain name, and `export const`
(an integer type, a compile-time value) a data symbol it can see (see
[Formats](formats.md#shared-objects)):

```mlx
extern("c") fn dlopen(name: [*]const u8, flags: i32) -> usize
extern("c") fn dlsym(handle: usize, name: [*]const u8) -> usize
extern("c") fn qsort(base: usize, count: usize, size: usize, compare: usize) -> void

// Runs on a thread the C library created.
export fn mlx_foreign_worker(argument: usize) -> usize { ... }
```

(`tests/247_foreign_c_runtime.mlx`)

This is the language's door to foreign software; the repository's own
programs do not go through it. An Mlx shared object is loaded by the
program itself with `std.library` (see
[the standard library](stdlib.md#loading-mlx-shared-objects-stdlibrary)),
which refuses one that needs a C library. std declares C functions in
two modules: `std.vulkan.system`, the one exception our programs have
(glibc's `dlopen` of the system's Vulkan drivers, Mesa, on Linux, linked
only by programs that use the GPU, and none on brixOS), and
`std.android`, the NDK's bindings (a foreign platform whose only
interface is C). `tools/check_c_declarations.sh` lists
the few other files that declare C functions, each with its reason (the
tests of this section among them), and `tools/check_program_linking.sh`
checks that every other program is static.

Integer and pointer arguments already follow System V (mlxcc passes them in
`rdi rsi rdx rcx r8 r9` and float scalars in `xmm0..7`). What the C boundary
adds on x86_64:

- a call to an import is `call qword [rip + GOT slot]`, with `AL` holding
  the number of vector registers used (variadic callees such as `snprintf`
  read it);
- System V leaves the bits above a narrow result or argument unspecified, so
  integers, `bool`s and enums narrower than 64 bits are sign- or
  zero-extended (by their backing type, for enums) after every call to an
  import or through a function pointer, and on entry to every function;
- mlxcc keeps the aggregate arena in `r14`/`r15`; an exported function may
  be entered from a C thread where they hold C's values, so it saves them,
  reloads the arena registers `_start` recorded, and restores them on
  return. Ordinary Mlx functions handed to C as callbacks (`qsort`'s
  comparator) work when C calls them on the calling thread. In a shared
  object (`--shared`, see [Formats](formats.md#shared-objects)) there is no
  `_start`: exported functions keep the caller's `r14`/`r15`, so they run on
  the arena of the Mlx program that loaded the object. So do the exports
  of a program without imports (a static executable, where no C code
  runs: the kernel calls them, as signal handlers, with the interrupted
  thread's registers). In a plugin
  (`--plugin`) each exported function maps an arena of its own after
  storing its parameters, and unmaps it before it returns (its results,
  `rax` and `rdx`, kept in two more frame words meanwhile): Linux `mmap`
  and `munmap`, for brixOS (`--target=x86_64-brixos`) its own
  `memory_map` and `memory_unmap`, not its Linux layer; with
  `--stack-arena[=BYTES]` it reserves the arena below its frame instead
  (`sub rsp`, `r14`/`r15` at the reservation) and `leave` gives it back,
  no system call either way (see [Formats](formats.md#shared-objects));
- a program with imports is a dynamically linked executable (see
  [Formats](formats.md#dynamically-linked-executables)) that exits through
  libc's `exit`, so stdio is flushed and library destructors run. An
  import counts when the program calls it or takes its address: an
  `extern("c")` some imported module declares but the program never uses
  leaves it static.

`tests/247_foreign_c_runtime.mlx` covers direct imports, a variadic import,
`dlopen`/`dlsym` and calls through the result, a `qsort` callback, an export
on a `pthread_create` thread (with aggregate allocation), `dlsym` of the
export, and narrow results and arguments with garbage upper bits produced by
machine-code stubs — including an `enum(i32)` result.

Struct arguments and returns by value are not classified for C yet; C APIs
that take structures by pointer (Vulkan, Wayland's C libraries) are fully
usable.

## Globals

A module-level `var` (`var counter: u32 = 0`, `pub var` for other modules,
`export var` for C) lives in the image's data area, not in any frame: one
slot per global after the area's fixed words, aligned to its type and at
least 8 bytes long, with the initial value of an integer, bool, float,
array or struct literal initializer written into the image byte by byte
(`undefined` and `null` zero it). A word of the initializer that is an
address (a function, a string literal's bytes, another global or its
element) is zero in the image; the function `__mlx_init_globals`, which
the lowering makes when a program has such words, stores each one, and
`_start` calls it before `main`. A `--shared` object or `--plugin` has no
start of its own: such an initializer is reported there. Code takes a slot's address RIP-relative
on x86_64 (`lea reg, [rip + disp32]` with a fixup the pipeline resolves
against where the area lands) and with `adrp`/`add` on aarch64; reads,
writes, `&global`, field and index access then work on that address
exactly as on a local's. Nothing is relocated at load time: the area moves
with the code, so the same code serves a static executable (where the area
is the `.data` segment on the page after the code), a dynamic one, a
`--shared` object and a `--plugin`. An `export var` is also an `STT_OBJECT`
symbol of `T`'s size, so a C host and the Mlx code share one word
([Formats](formats.md#globals)). In a `--shared` or `--plugin` object the
code reaches an `export var` through a GOT slot the dynamic linker fills
(`mov reg, [rip + slot]`, `R_X86_64_GLOB_DAT` against the symbol itself)
rather than RIP-relative: a C program linked against the object takes its
own copy of such a variable (`R_X86_64_COPY`, as gcc does for `optind` or
`stdout`), the dynamic linker binds the symbol to that copy, and the slot
makes the Mlx code read and write the copy too.

A module-level `const` that is a table has an image too (`ir/lower.mlx`,
`constantImageFor`): an array or struct literal, every element given, of
values known at compile time. It is made the first time the constant is
used, as a read-only global (`lir.Global.readOnly`): its bytes are not in
the data area but in the code, after the functions and before the string
literals, each at its alignment under its label (`.__mlx_global_N`),
reached RIP-relative on x86_64 and by `adrp`/`add` on aarch64 as a
string literal is; the executable's symbol table names the block
`__mlx_constant_tables`. `TABLE[i]`, `TABLE.field`, an element of an
element, `&TABLE[i]` (a pointer to a constant), `TABLE.length`, a slice
`TABLE[a..b]` (a `[]const T`) and the elements `for` walks work on the
image's address: two slices of it are the same storage, and none of these
builds the table. Any other use of the constant is its value: an `alloca`
of the type and one `mem_copy` from the image, so a callee that is handed
it by value writes into storage of that use's own, as when the value was
built there element by element. Nothing that sema checks writes through
a slice of the table or a pointer to it (`sema/declarations.mlx`, the
slice expression; `tests/443_constant_slices_runtime.mlx`); the body of a
generic function (an `anytype` or `comptime` parameter) is not checked,
and a store there through such a slice faults (the code is not writable),
as a store into a string literal's bytes does, where a copy used to take
it and the table could not change (`ir/lower.mlx`, `lowerSlice`).

The image holds addresses too where the program is loaded at the
addresses it is linked for (`lower.setStaticAddresses`: an executable for
x86_64-linux, x86_64-brixos or aarch64-linux, static or dynamically
linked): a `[]const u8` that is a string literal or a constant whose value
is one (its pointer and length), a function or an optional one (`null`
the zero word), and a slice of another constant table that has an image,
with bounds known at compile time (`A[0..]`, `B[1..3]`,
`module.TABLE[2..]`: that image's address plus the lower bound's offset,
and the length), in nested structs and arrays. Each such word is a
`lir.GlobalAddress` (a string literal, a function's symbol or another
global, and an addend); the backend notes its place in the code
(`Emitter.emitReadOnlyGlobals`, `encoder.addCodeAddress`) and the image
writer puts the address there once it knows where code and data are
loaded (`encoder.fillCodeAddresses`: `elf64` at `TEXT_VADDR`,
`elf64_dynamic`'s executable at its base, `elf64_aarch64`). A function
named only by an image is kept by `ir/function_dce.mlx`. A shared object
(`--shared`, `--plugin`, aarch64-android's `libmain.so`) is loaded
anywhere and its writers emit no relocation the loader would apply to
such a word; a kernel (`x86_64-freestanding`: brixOS's is linked at
0x400000 and runs in the higher half) runs elsewhere than it is linked.
There, as for a table holding a pointer (`&x`), a function of a C library
(an `extern` one, bound when the program is loaded), or a value not known
until the program runs, and for a member of an aggregate or a constant
whose initializer is no literal, the constant is lowered as before: its
initializer, where it is used (`tests/442_constant_table_static_runtime.mlx`,
`tests/523_constant_table_addresses_runtime.mlx`,
`tests/333_module_slices_runtime.mlx`).

The address of a module-level constant, `&NAME` (a pointer to a
constant), is the image's for a table that has one, so `&TABLE` and
`&TABLE[0]` are the same address and stay it (`lowerAddressOf`,
`tests/444_constant_address_runtime.mlx`); for every other constant it
is the address of a copy of its value in a slot of the function
(`constantAddress`, `tests/445_constant_address_runtime.mlx`). Before,
such an expression lowered to no address at all, and a read through it
faulted.

## Atomics

The atomic builtins (`spec/00-language/atomics-tls.xml`, `<CallShapes>`;
[Memory model and concurrency](memory-and-concurrency.md#the-atomic-builtins))
lower to the LIR's `atomic_load`, `atomic_store`, `atomic_rmw`, `cmpxchg`
and `fence`, and on x86_64 to `mov`/`xchg`, `lock xadd`, `lock cmpxchg`
(in a loop for the operations the processor has no single instruction for)
and `mfence`; on aarch64 to `LDAR`/`STLR`, `LDAXR`/`STLXR` loops and `DMB`.
A compare-exchange's two result words follow the two-word return convention
(the flag first, then the value seen). Narrow results come back extended by
the type's signedness.

## Thread-local storage

A module-level `threadlocal var` has one variable per thread
(`spec/00-language/atomics-tls.xml`, `<TLS>`). Its storage is the
thread's *thread-local area*, which starts at the end of the thread's
arena, so on x86_64 its address is `[r15 + offset]`: no relocation, no
thread pointer, no call. The LIR's `tls_address` carries the offset; a
load or a store through it is one instruction (`mov rsi, [r15 + 8]` reads
the threadlocal at offset 8). Because the address is read from r15 where
it stands, a threadlocal is one per arena: after an `@arenaSwitch` to an
arena with an area of its own, the names are that area's.

**Layout.** The program's threadlocals in the order its modules are
loaded and, in each, as declared, each at its type's alignment counted
from `r15 - 8`, which is page-aligned (the main thread's arena is
1 GiB + 8 bytes from a page-aligned base). The area's size is rounded up
to 8 bytes, at most 65536; an alignment above 4096 cannot be kept and is
refused.

**The image.** The compiler writes every threadlocal's initial value into
the program's *thread-local image*: the read-only global
`__mlx_tls_image`, as long as the area (zeros included), with its size in
the 8-byte read-only global `__mlx_tls_size`. The addresses of functions,
string literals and constant tables in it are address words, which the
image writer fills in as it does for a constant table. `@tlsImage()`
gives the image as a `[]const u8` (empty in a program without a
threadlocal).

**The main thread.** `_start` of a program that declares a threadlocal
maps the arena 1 GiB + 8 + the area's size long (Linux `mmap`, brixOS
`memory_map`), leaves r15 at base + 1 GiB + 8, and copies the image to
r15 with `rep movsb`, up to its last byte that is not zero or the end of
its last address word, whichever is later (a fresh mapping is zero). In
`tests/threads/threadlocal_main_runtime.mlx`'s program, whose area is
4272 bytes:

```text
be b8 10 00 40          mov esi, 0x400010b8     ; 1 GiB + 8 + 4272
...
48 8d 35 .. .. .. ..    lea rsi, [rip + __mlx_tls_image]
4c 89 ff                mov rdi, r15
b9 ab 10 00 00          mov ecx, 0x10ab         ; the image up to its last byte that is not zero
f3 a4                   rep movsb
```

A program without a threadlocal maps 1 GiB + 8 and has no image: its
bytes are what they were before threadlocals had a lowering.

**Other threads.** Whoever gives a thread an arena of its own maps the
area after the arena's end (`@tlsImage().length` bytes, the end 8 bytes
past a page boundary) and copies `@tlsImage()` to it after
`@arenaSwitch`, before the thread's code runs.
`tests/186_threadlocal_runtime.mlx` does this by hand for two threads
started with `@spawnThread`, each of which counts a million times in its
own variable; std's threads will do it for every thread (step 8 of
`docs/internals/threads/SMART-THREADS.md`).

**Where there is no area.** A plugin's exports run on arenas of their
own, a shared object's on their caller's (whose area is laid out for the
caller), a freestanding program's on the one its loader gives, and on
aarch64 every thread allocates from one global arena; there a threadlocal
left once unreachable code is removed is refused with `MLX-E9001`
([the diagnostics reference](diagnostics-selfhost.md) has the messages).
An `export` or `extern` threadlocal is refused on every target: each
thread's is at an address of its own, which no data symbol can name.
An export of a program linked with C code reloads the main thread's arena
on entry (as `_start` left it), so its threadlocals are the main
thread's, whichever thread calls it; a static program's exports (signal
handlers) keep the interrupted thread's.
