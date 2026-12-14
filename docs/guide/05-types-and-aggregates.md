# Types and aggregates

**Source tests:** `15_aggregate_builtins.mlx`, `16_enum_union_builtins.mlx`,
`20_vector_type_builtin.mlx`, `23_tagged_union_layout.mlx`,
`60_array_layout_runtime.mlx`, `65_index_slice_runtime.mlx`,
`67_optional_unwrap_runtime.mlx`, `85_struct_literal_runtime.mlx`,
`86_struct_literal_missing_field.mlx`, `87_field_builtin_runtime.mlx`,
`88_lvalue_assignment_runtime.mlx`, `95_enum_value_runtime.mlx`,
`97_tagged_union_runtime.mlx`, `98_nonexhaustive_enum_requires_else.mlx`,
`99_enum_duplicate_value.mlx`, `100_union_explicit_tag_mismatch.mlx`,
`104_optional_pointer_null_runtime.mlx`, `174_aggregate_functions_runtime.mlx`,
`176_pointer_struct_fields_runtime.mlx`, `212_aggregate_index_runtime.mlx`,
`319_array_pointer_runtime.mlx`, `320_array_pointer_const_mismatch.mlx`,
`321_slice_pointer_runtime.mlx`, `443_constant_slices_runtime.mlx`

## Structs

A struct is a list of named, typed fields. A struct literal is
`TypeName.{ .field = value, ... }`; every field must be initialized:

```mlx
const Point = struct {
    x: u8
    y: u8
}

fn main() u8 {
    const point: Point = Point.{
        .x = 19,
        .y = 23,
    }
    return point.x + point.y
}
```

(`tests/85_struct_literal_runtime.mlx` → 42)

Omitting a field in the literal is a compile-time error
(`tests/86_struct_literal_missing_field.mlx`).

A field can also be read through the `@field(value, "name")` builtin instead
of `value.name` — useful when the field name itself is comptime-computed
(see [Comptime and generics](08-comptime-and-generics.md) for a generic
example that does exactly that):

```mlx
const Point = struct {
    x: u8
    y: u8
}

fn main() u8 {
    const point: Point = Point.{ .x = 19, .y = 23 }
    return @field(point, "y")
}
```

(`tests/87_field_builtin_runtime.mlx`)

Any lvalue — a struct field, an array element, or a pointer dereference —
supports compound assignment directly, not just plain variables:

```mlx
const Pair = struct {
    left: u8
    right: u8
}

fn main() u8 {
    var pair: Pair = Pair.{ .left = 3, .right = 4 }
    pair.left += 2
    var values: [2]u8 = [2]u8{ 5, 6 }
    values[1] *= 2
    var extra: u8 = 7
    const pointer = &extra
    pointer.* += 1
    return pair.left + values[1] + pointer.*
}
```

(`tests/88_lvalue_assignment_runtime.mlx`)

Structs and arrays are values. A `var` or `const` initialized from another
value and a value assigned to a variable are copies, so changing them, or
later changing what they were made from, leaves the other alone, whether
it came from a local, a call, a field reached through a pointer or an
array element:

```mlx
var s = S.{ .p = P.{ .x = 1, .y = 2 }, .n = 0 }
var field = s.p
field.x = 3          // s.p.x is still 1
var h = make(7)
h = a
h.x = 1              // a.x is unchanged
const copy = slots.*[index]
slots.*[index] = P.{ .x = 0, .y = 0 }   // copy still holds the old element
```

(`tests/265_aggregate_value_copy_runtime.mlx`; sizes that are not a
multiple of 8 in `tests/266_mem_copy_sizes_runtime.mlx`). A literal is not copied
again: it is built in the variable's own storage, and an array literal
holds its elements' bytes, so `[3]P{ make(1), make(2), make(3) }` copies each
call's result into the array. A `const` local's copy lives in the
function's frame; returning it, a field or element of it, a slice into it,
or what a call given it returns, copies the value out of the frame first.

Struct layout/reflection builtins:

```mlx
const Header = struct {
    byte: u8
    word: u32
}

pub fn main() u8 {
    const layout = @fieldCount(Header) + @offsetOf(Header, "word")
        + @sizeOf(Header) + @sizeOf(@fieldType(Header, "word"))
    const traits = @hasField(Header, "byte") + @isStruct(Header) + @isCopyable(Header)
    return layout + traits
}
```

(`tests/15_aggregate_builtins.mlx`)

### Packed structs

A `packed struct` has no padding: each field takes exactly the bits of
its type (`u9` nine, `i4` four, a `bool` its byte), one after the other
from bit 0, and the struct is the integer that holds them all, 1, 2, 4 or
8 bytes (a packed struct holds at most 64 bits; a wider one is refused).
It is how a register, a wire format or a C bit-field group is spelled:

```mlx
const Color = packed struct {
    r: u9
    g: u9
    b: u9
    e: u5
}

pub fn main() u8 {
    var c: Color = undefined
    c.r = 300
    c.e = 31
    c.e -= 1
    const word = @bitCast(u32, c) // 300 | 30 << 27
    const back = @bitCast(Color, word)
    return @intCast(u8, back.e)
}
```

A field is read and written with shifts and masks on the whole word; a
signed field comes back with its sign. A literal, a module-level
constant and `@bitCast` to and from an integer of the struct's width all
work; what a packed field has not got is an address: `&c.r` is not
allowed (`tests/434_packed_struct_runtime.mlx`).

## Methods

A struct can declare functions in its body. `Self` refers to the enclosing
type, and so does the name its `const` gives it, for a field pointing to
another of its kind too (`const Node = struct { next: ?*Node }`;
`tests/334_aggregate_own_name_runtime.mlx`). Types may also name each
other through pointers: two structs pointing at each other, or a struct
with a field of a function type that takes the struct, as C's interfaces
have them (`tests/342_mutually_recursive_types_runtime.mlx`); the type
being worked out is taken as it will be, its layout to come. (When such a
cycle starts at a function type, declare the struct first.) A method that takes `self` (by value or by pointer, `self: Self` /
`self: *Self`) is called on an instance with `.`; a function that doesn't
take `self` is called on the type itself, like an associated/"static"
function:

```mlx
pub const Parser = struct {
    value: u8

    fn rejectAggregateDeclaration(parser: *anyopaque) -> usize {
        return 17
    }

    pub fn current(self: Self) -> u8 {
        return self.value
    }
}

fn main() -> u8 {
    unsafe {
        if Parser.rejectAggregateDeclaration(@ptrFromInt(*anyopaque, 1)) != 17 { return 1 }
    }
    const parser = Parser.{ .value = 13 }
    return parser.current()
}
```

(`tests/174_aggregate_functions_runtime.mlx`; see
[Modules](10-modules.md) for the same pattern used with a struct imported
from another file)

A pointer-receiver method (`self: *Self`) can mutate the instance it's
called on, and an associated function can return `*Self` — for example, to
hand back a heap-allocated instance (see
[Standard library](../reference/stdlib.md) for the allocator interface used
here):

```mlx
const page_allocator = @import("../std/bootstrap/page_allocator.mlx")

const Box = struct {
    value: usize

    fn set(box: *Self, value: usize) -> void {
        box.*.value = value
    }

    fn create() -> *Self {
        const allocator = page_allocator.init()
        const memory = allocator.allocFn(allocator.context, @sizeOf(Self), @alignOf(Self)).?
        unsafe {
            const box = @ptrCast(*Self, memory)
            box.*.value = 13
            return box
        }
    }
}

pub fn main() -> u8 {
    var local = Box.{ .value = 1 }
    Box.set(&local, 7)
    if local.value != 7 { return 1 }
    const allocated = Box.create()
    if allocated.*.value != 13 { return 2 }
    return 13
}
```

(`tests/176_pointer_struct_fields_runtime.mlx`)

The call can also be written on the instance: `value.method(args)` is
`Type.method(value, args)`, and a method taking `*Self` gets the address of
an addressable value (a `var` local, a field of one, an array element), so
`local.set(7)` is `Box.set(&local, 7)`. A pointer calls the methods of
what it points to, `allocated.set(8)` included; a method taking `Self` by
value is called on what the pointer points to, `allocated.*.get()`. A
`const` instance cannot call a method taking `*Self`, as `&` of it gives a
`*const Self`; one taking `*const Self` is fine
(`tests/332_method_receivers_runtime.mlx`).

## Enums

An enum declares a mandatory backing integer type. Tags default to
sequential values starting at 0, but any tag can set an explicit value:

```mlx
const Mode = enum(u8) {
    idle,
    active = 7,
    done
}

fn main() u8 {
    return @intFromEnum(Mode.done)   // 8: continues after the explicit 7
}
```

(`tests/95_enum_value_runtime.mlx`)

Two tags cannot share the same explicit value
(`tests/99_enum_duplicate_value.mlx`).

By default an enum is exhaustive: a `match` over it is complete once every
tag is listed (see [Control flow](03-control-flow.md)). Marking it
`nonexhaustive` always requires an `else` arm in a `match`, since new tags
may be added later without an ABI/source break for existing matches:

```mlx
const Mode = enum(u8, nonexhaustive) {
    idle
}
```

(`tests/98_nonexhaustive_enum_requires_else.mlx`)

An enum is stored and loaded like its backing integer, so the members of an
enum with a signed backing type may be negative and keep their value through
struct fields, copies, parameters and `@enumFromInt` — including values a
non-exhaustive enum does not name (Vulkan's `VkResult` error codes are
negative `i32` values):

```mlx
const Result = enum(i32, nonexhaustive) { success = 0, timeout = 2, errorDeviceLost = -4, errorUnknown = -13, }

holder.result = Result.errorDeviceLost
if holder.result != Result.errorDeviceLost { return 1 }
```

(`tests/252_negative_enum_runtime.mlx`)

## Unions

An untagged `union` has no hidden discriminator — the caller is responsible
for knowing which field is active:

```mlx
const Value = union {
    byte: u8
    word: u32
}
```

(`tests/16_enum_union_builtins.mlx`)

A tagged union, `union(EnumOrEnumLiteral)`, carries an enum discriminator and
requires each payload-carrying variant to match a declared enum tag:

```mlx
const Event = union(enum(u8)) {
    none,
    number: u8
}

fn main() u8 {
    const event = Event.{ .number = 42 }
    const tag = @tagOf(event)
    return match event {
        .none => 1,
        .number => event.number + tag
    }
}
```

(`tests/97_tagged_union_runtime.mlx`)

A tagged union can also be declared against a separately-named enum type;
every payload field must correspond to a tag that the enum actually declares
— a payload naming a tag the enum doesn't have is rejected:

```mlx
const Tag = enum(u8) {
    first,
    second
}

const Broken = union(Tag) {
    first: u8
    // `second` has no matching payload declared, or an extra field names a
    // tag Tag doesn't have — both are rejected
}
```

(`tests/100_union_explicit_tag_mismatch.mlx`)

Reflection over a tagged union's layout works the same as for structs and
enums:

```mlx
const Event = union(enum(u8)) {
    none
    data: u32
}

pub fn main() u8 {
    return @sizeOf(Event) + @alignOf(Event) + @offsetOf(Event, "data") + @fieldCount(Event)
}
```

(`tests/23_tagged_union_layout.mlx`)

## Arrays and slices

A fixed-size array literal is `[_]T{...}` (size inferred) or `[N]T{...}`
(size explicit); its type is `[N]T`. The `N` of an array type may be any
value known at compile time, not only a number written out: a named
constant, another module's constant, an expression over them
(`[room.ROOM * 2 + 8]u8`); `tests/294_array_length_constant_runtime.mlx`
covers those, with the other module's constant in
`tests/support/array_room.mlx`.

A constant declared inside a function is such a value too, from its
declaration to the end of its block, when its initializer is known at
compile time; so is a comptime parameter, and a constant made of one:

```mlx
const OUTER: usize = 17

fn sizes(comptime N: usize) -> usize {
    const ROOM: usize = OUTER + 256      // 273
    const TWICE = N * 2
    const BYTES = @sizeOf([ROOM]u32)     // 1092
    var block: [ROOM]usize = undefined
    var twice: [TWICE]u8 = undefined
    var raw: [BYTES]u8 = undefined
    return block.length + twice.length + raw.length
}
```

That holds wherever a length is written: a declaration, a nested array
(`[ROWS][COLUMNS]u8`), a pointer to an array (`*[ROOM]u8`), a field of a
struct declared in the function, an array literal (`[ROOM]u8{ ... }`,
which then has `ROOM` elements), a builtin's type argument
(`@sizeOf([ROOM]u32)`, `@ptrCast(*[ROOM]u8, raw)`), a type alias declared
in the function (`const Row = [ROOM]u8`), a tuple or a function type. A
local constant hides a module's constant of the same name, and the length
is the local one's. `[_]T` written as a binding's type takes the
initializer's length (`var block: [_]u8 = [_]u8{ 4, 4, 5 }`).
`tests/529_array_length_local_constant_runtime.mlx` covers all of it
(`tests/run_array_lengths.sh` runs it with tests 294 and 426).

A length that is not known at compile time is refused with `MLX-E5001`,
and each name in it that has no value yet is said: a `var`, a parameter, a
constant whose initializer runs when the program does
(`const count: usize = four()`). No array is ever given a length by
default. The programs in `tests/support/array_lengths_invalid` are each
refused with the message that names the mistake; see
[the diagnostics reference](../reference/diagnostics-selfhost.md).

A slice, `[]T`, is a pointer+length view and supports Python-style range
indexing:

```mlx
pub fn main() u8 {
    const items = [_]u8{5, 7, 9}
    const tail = items[1..]   // slice: [7, 9]
    return tail[1]            // 9
}
```

(`tests/65_index_slice_runtime.mlx`)

The slice of an array is as writable as the array is. Of a `var`, of a
field or an element of one and of what a `*T` points to it is a `[]T`,
and what is written through it is written in the array. Of a constant (a
module's or a local `const`: `tail` above), of a parameter, of a field or
an element of one, of what a `*const T` points to, of a call's result and
of an optional's payload (`held.?[0..]`: bind the payload to a `var`
first to change it) it is a `[]const T`: it reads the array, no element
is assigned through it, and it does not go where a `[]T` is taken. An array parameter is
taken by value, but its bytes are the caller's (aggregates are passed by
address): a callee that wants to change them makes its own copy first.

```mlx
fn fill(into: []u8, value: u8) -> void {
    var k: usize = 0
    while k < into.length {
        into[k] = value
        k += 1
    }
}

fn scrubbed(values: [6]u8) -> usize {
    var own = values            // a copy, the callee's to change
    fill(own[0..], 1)           // own[0..] is a []u8
    return sum(own[0..]) * 1000 + sum(values[0..])   // values[0..] is a []const u8
}
```

(`tests/443_constant_slices_runtime.mlx`. `fill(values[0..], 1)` there, and
`fill(TABLE[0..4], 1)` or `TABLE[0..4][1] = 9` on a `const TABLE`, are
refused: "expected `[]u8`, found `[]const u8`", "this place cannot be
written". Such programs are in `tests/support/constant_slices_invalid`,
and `tests/run_constant_slices.sh` runs both. Older compilers made every
array's slice a `[]T`: the callee wrote into its caller's variable, and
writes through a constant's slice went into a copy.)

A slice has two fields: `.length`, a `usize`, and `.pointer`, its first
word, a many-item pointer to the elements (`[*]T`, or `[*]const T` for a
`[]const T`). `.pointer` is how a slice reaches a function that takes a
`[*]const u8`, with no `unsafe` cast:

```mlx
fn first(bytes: [*]const u8) -> u8 {
    return bytes[0]
}

pub fn main() -> u8 {
    const text: []const u8 = "hello"
    if first(text.pointer) != 104 { return 1 }
    const tail = text[2..]
    if tail.pointer[0] != 108 { return 2 }
    return 13
}
```

(`tests/321_slice_pointer_runtime.mlx`)

```mlx
noinline fn readAt(index: usize) -> u8 {
    var values: [2]u8 = [2]u8{ 17, 29 }
    return values[index]
}
```

(`tests/225_runtime_bounds_safety.mlx`/`tests/226_runtime_bounds_in_range.mlx`
— see [Unsafe and safety](09-unsafe-and-safety.md) for what happens on an
out-of-range index)

Array element layout follows normal row-major/sequential order
(`tests/60_array_layout_runtime.mlx`), which holds just as well for a
heap-allocated run of structs addressed through a raw pointer: indexing a
`[*]Entry` and then a field on the result addresses exactly the expected
byte offset (`entries[0]` and `entries[1]` sit `@sizeOf(Entry)` bytes apart):

```mlx
const page_allocator = @import("../std/bootstrap/page_allocator.mlx")

const Entry = struct {
    value: usize
    marker: u8
}

pub fn main() -> u8 {
    const allocator = page_allocator.init()
    unsafe {
        const memory = allocator.allocFn(allocator.context, 2 * @sizeOf(Entry), @alignOf(Entry)).?
        const entries = @ptrCast([*]Entry, memory)
        entries[0].value = 11
        entries[0].marker = 3
        entries[1].value = 29
        entries[1].marker = 13

        if entries[0].value != 11 || entries[0].marker != 3 { return 1 }
        if entries[1].value != 29 { return 2 }
        return entries[1].marker
    }
}
```

(`tests/212_aggregate_index_runtime.mlx`; see
[Unsafe and safety](09-unsafe-and-safety.md) for the `unsafe {}` boundary
this raw-pointer indexing requires)

## Optionals

`?T` is an optional `T`. `?*T` (an optional pointer) has a null-niche layout
— no extra tag byte is needed, since a null pointer bit pattern is
unambiguous. `.?` unwraps an optional; unwrapping a present value yields its
payload, and unwrapping `null` traps at runtime (see
[Unsafe and safety](09-unsafe-and-safety.md)).

```mlx
pub fn main() u8 {
    const value: ?u8 = 13
    return value.?
}
```

(`tests/67_optional_unwrap_runtime.mlx`)

```mlx
fn main() u8 {
    const value: ?*u8 = null
    if value == null {
        return 7
    } else {
        return 1
    }
}
```

(`tests/104_optional_pointer_null_runtime.mlx`)

> Only the `?*T` layout is normative so far; the general non-pointer `?T`
> ABI/reflection layout is an open gap (see `SPEC_CONFLICTS.md`,
> "Non-pointer optional layout").

## Pointers

`*T` is a pointer to `T`; `&value` takes a pointer, `pointer.*` dereferences
it. Pointer type modifiers include alignment (`*align(N) T`) and `volatile`.
See [Unsafe and safety](09-unsafe-and-safety.md) for the rules around
constructing raw pointers.

A single-item pointer converts implicitly to `*anyopaque`, C's `void *`
(and to `*const anyopaque` or `?*const anyopaque`), keeping its address; a
`*const T` only converts to a const opaque pointer. This is what C
extension chains such as Vulkan's `pNext` need
(`info.pNext = &external`). Going back takes an explicit `@ptrCast`.
(`tests/259_anyopaque_coercion_runtime.mlx`)

A pointer to an array, `*[N]T`, converts implicitly to a many-item pointer
to its elements, `[*]T`: the same address, the length left behind. So
`&buffer` goes straight to a `[*]u8` parameter, field, binding or return
value, with no `unsafe` and no `@ptrCast`. A `*const [N]T` (the address of
a constant array) converts only to `[*]const T`
(`tests/320_array_pointer_const_mismatch.mlx` is rejected for that).

A many-item pointer steps by whole elements: `p + n` and `p - n` are the
addresses of `p[n]` and `p[-n]`, `p += n` and `p -= n` move `p`, `n` any
integer. Only `[*]T` steps; a single-item pointer and `n + p` do not:

```mlx
fn steppedBack(end: [*]u32, count: u32) -> [*]u32 {
    return end - count
}

pub fn main() -> u8 {
    var words: [6]u32 = [6]u32{ 1, 2, 3, 4, 5, 6 }
    var cursor: [*]u32 = &words      // *[6]u32 to [*]u32
    const third = cursor + 2         // &words[2]
    if third[0] != 3 { return 5 }
    cursor += 4
    if cursor[1] != 6 { return 6 }
    const start: [*]u32 = &words
    if steppedBack(start + 5, 2)[0] != 4 { return 8 }
    return 13
}
```

(`tests/319_array_pointer_runtime.mlx`, which also steps through structs
with padding and runs under the AArch64 emulator)

## Vectors

`@Vector(len, ElemType)` (or the equivalent vector type syntax) constructs a
fixed-width SIMD vector type; its size/layout are reflectable the same way as
other types:

```mlx
// Tests vector type construction and layout reflection; main returns the vector size plus its bit size.
```

(`tests/20_vector_type_builtin.mlx`)

> Vector *operation* builtins (`@splat`, `@shuffle`, `@reduce`, `@select`)
> name is normative but their call shapes are not yet — see
> `SPEC_CONFLICTS.md`, "Vector builtin call shapes".
