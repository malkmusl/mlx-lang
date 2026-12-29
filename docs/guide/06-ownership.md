# Ownership: `@nocopy`, `@move`, and automatic drop

**Source tests:** `02_nocopy_error.mlx`, `03_move.mlx`, `21_redundant_move_warning.mlx`,
`27_nocopy_representation_escape.mlx`, `213_noncopy_alias.mlx`,
`214_autodrop_runtime.mlx`, `215_autodrop_move_runtime.mlx`,
`216_autodrop_lifo_runtime.mlx`, `217_autodrop_signature_error.mlx`,
`218_autodrop_conditional_move_runtime.mlx`, `219_autodrop_reinitialize_runtime.mlx`,
`220_autodrop_parameter_runtime.mlx`, `221_autodrop_return_transfer_runtime.mlx`,
`222_autodrop_loop_exit_runtime.mlx`, `223_noncopy_local_copy_error.mlx`,
`224_noncopy_representation_copy_error.mlx`,
`399_generic_noncopy_autodrop_runtime.mlx`, `400_noncopy_field_drop_runtime.mlx`

Mlx has no garbage collector, reference counting, or implicit destructors.
Instead, it tracks ownership of values whose type is wrapped with
`@nocopy`/`@noncopy`, and enforces at compile time (with a residual runtime
flag where control flow is not statically decidable) that such a value is
used — copied, moved, or dropped — in exactly one way.

## `@nocopy(T)` / `@noncopy(T)`

`@nocopy(TypeHead)` makes a type non-copyable. `@noncopy` is the canonical
spelling; `@nocopy` remains an accepted alias:

```mlx
// @noncopy is the canonical ownership spelling; @nocopy remains compatible.
const Owned = @noncopy(struct) {
    value: u8
}
```

(`tests/213_noncopy_alias.mlx`)

Both wrap a "type head" — a primitive (`@nocopy(u8)`), or an aggregate
(`@nocopy(struct) { ... }`, `@nocopy(enum(u8)) { ... }`).

Copying a non-copyable value — including binding it to a second variable, or
passing it by value without `@move` — is rejected:

```mlx
const OwnedByte = @nocopy(u8)
var file: OwnedByte = @intCast(OwnedByte, 1)
var file2 = file // MLX-E6002: Cannot copy a non-copyable type
```

(`tests/02_nocopy_error.mlx`)

The same rule holds for a local aggregate value and for assigning it away
under its wrapped representation type — ownership can't be silently
discarded by "casting it away":

```mlx
const OwnedCounter = @noncopy(struct) {
    counter: *u8
    fn deinit(self: *Self) -> void { self.*.counter.* += 1 }
}

fn main() -> u8 {
    var drops: u8 = 0
    const source = OwnedCounter.{ .counter = &drops }
    const copy = source   // rejected: `source` can only be moved, not copied
    return drops
}
```

(`tests/223_noncopy_local_copy_error.mlx`)

```mlx
const OwnedByte = @noncopy(u8)

fn main() -> u8 {
    const owned: OwnedByte = 1
    const escaped: u8 = owned   // rejected: strips ownership metadata
    return escaped
}
```

(`tests/224_noncopy_representation_copy_error.mlx`; see also
`tests/27_nocopy_representation_escape.mlx`)

## `@move(value)`

`@move(value)` explicitly transfers a tracked value: the destination becomes
the owner, and the source binding is invalidated. Using the source after a
move is a compile-time error:

```mlx
const OwnedByte = @nocopy(u8)
var file: OwnedByte = @intCast(OwnedByte, 1)
var file2 = @move(file)
var file3 = file // MLX-E6001: Use of moved value
```

(`tests/03_move.mlx`)

`@move` also works on ordinary copyable values, where it is legal but
redundant (the compiler warns rather than errors):

```mlx
// Tests an explicit move of a copyable value by moving value into moved and returning 1.
```

(`tests/21_redundant_move_warning.mlx`)

## Automatic drop (`deinit`)

A `@noncopy` aggregate may declare a `fn deinit(self: *Self) -> void` method.
The compiler inserts a call to it automatically at the end of the owning
binding's scope, unless ownership was moved away first — there is no
implicit reference counting, so this is a purely lexical, statically-tracked
obligation.

```mlx
// A non-copyable local with a valid deinitializer is dropped at block exit.
const OwnedCounter = @noncopy(struct) {
    counter: *u8

    fn deinit(self: *Self) -> void {
        self.*.counter.* += 1
    }
}

fn main() -> u8 {
    var drops: u8 = 0
    {
        const owned = OwnedCounter.{ .counter = &drops }
    }   // `owned` goes out of scope here: deinit runs, drops becomes 1
    return drops
}
```

(`tests/214_autodrop_runtime.mlx` → 1)

`deinit` must take `self: *Self` and return `void`; any other signature is
rejected:

```mlx
const Broken = @noncopy(struct) {
    value: u8
    fn deinit(self: Self) -> u8 {   // MLX-E6006: wrong signature
        return self.value
    }
}
```

(`tests/217_autodrop_signature_error.mlx`)

### Moving cancels the obligation

Moving a value out of a binding transfers its pending `deinit` obligation to
the new owner — the old binding no longer runs `deinit`:

```mlx
fn main() -> u8 {
    var drops: u8 = 0
    {
        const source = OwnedCounter.{ .counter = &drops }
        const destination = @move(source)
    }   // only `destination` is dropped, once
    return drops   // 1, not 2
}
```

(`tests/215_autodrop_move_runtime.mlx`)

### LIFO ordering

Multiple pending drops in the same scope run in reverse declaration order
(last declared, first dropped) — the same lexical LIFO order as `defer`:

```mlx
fn main() -> u8 {
    var result: u8 = 0
    {
        const first = OwnedDigit.{ .result = &result, .digit = 1 }
        const second = OwnedDigit.{ .result = &result, .digit = 2 }
    }   // second.deinit() runs, then first.deinit()
    return result   // 21: second's digit then first's digit
}
```

(`tests/216_autodrop_lifo_runtime.mlx`)

### Conditional moves stay exactly-once

When whether a value is moved depends on runtime control flow, the compiler
maintains a hidden runtime "is this still owned here" flag so the drop still
runs exactly once — never zero times (a leak) and never twice (a
double-free):

```mlx
fn conditionalMove(counter: *u8, take: bool) -> void {
    const source = OwnedCounter.{ .counter = counter }
    if take {
        const destination = @move(source)
    }
    // if `take` was false, `source` is still owned here and drops normally;
    // if `take` was true, ownership (and the drop obligation) moved to
    // `destination`, which drops at the end of the `if` block instead
}
```

(`tests/218_autodrop_conditional_move_runtime.mlx`)

### Reinitialization restores the obligation

Assigning a brand-new value into a `var` binding that was previously moved
from restores its drop obligation:

```mlx
fn main() -> u8 {
    var drops: u8 = 0
    {
        var source = OwnedCounter.{ .counter = &drops }
        const destination = @move(source)   // source's obligation moves away
        source = OwnedCounter.{ .counter = &drops }   // source owns again
    }   // both destination and the reinitialized source drop: drops == 2
    return drops
}
```

(`tests/219_autodrop_reinitialize_runtime.mlx`)

### Parameters and returns

A moved-in by-value parameter owns its drop obligation for the duration of
the callee:

```mlx
fn consume(value: OwnedCounter) -> u8 {
    return 7
}   // `value` drops here, at the end of consume's body

fn main() -> u8 {
    var drops: u8 = 0
    const source = OwnedCounter.{ .counter = &drops }
    const ignored = consume(@move(source))
    return drops   // 1
}
```

(`tests/220_autodrop_parameter_runtime.mlx`)

Returning a value through `@move` transfers the obligation from the callee's
local storage to the caller's:

```mlx
fn create(counter: *u8) -> OwnedCounter {
    const local = OwnedCounter.{ .counter = counter }
    return @move(local)   // no drop here; ownership moves to the caller
}

fn main() -> u8 {
    var drops: u8 = 0
    {
        const received = create(&drops)
    }   // `received` drops here
    return drops   // 1
}
```

(`tests/221_autodrop_return_transfer_runtime.mlx`)

### Loop exits run pending cleanups

Both `continue` and `break` run the automatic cleanups owed by the scope
they exit, exactly like leaving that scope normally:

```mlx
fn main() -> u8 {
    var drops: u8 = 0
    var index: u8 = 0
    while index < 3 {
        const iteration = OwnedCounter.{ .counter = &drops }
        index += 1
        if index == 1 { continue }   // `iteration` still drops
        if index == 2 { break }      // `iteration` still drops
    }
    return drops
}
```

(`tests/222_autodrop_loop_exit_runtime.mlx`)

### Generic @noncopy types

A `@noncopy(struct)` returned by a function returning `type` (see
"Generic aggregate types" in the [comptime chapter](08-comptime-and-generics.md))
is dropped exactly as a non-generic one: at scope exit, in LIFO order,
not after a move, once after a conditional move, on return through
`@move`, as a moved-in parameter, and at `continue` and `break`:

```mlx
fn Owned(comptime T: type) -> type {
    return @noncopy(struct) {
        value: T
        drops: *u8

        pub fn init(drops: *u8, value: T) -> Self {
            return Self.{ .value = value, .drops = drops }
        }

        fn deinit(self: *Self) -> void {
            self.*.drops.* += 1
        }
    }
}

fn main() -> u8 {
    var drops: u8 = 0
    {
        var owned = Owned(u32).init(&drops, 40)
        const other = Owned(u8).init(&drops, 2)
    }   // both drop: drops == 2
    ...
}
```

(`tests/399_generic_noncopy_autodrop_runtime.mlx`)

Inside a `@noncopy(struct)`, generic or not, `Self` is the non-copyable
type itself: a method taking `self: *Self` is called on a value of the
binding's type, and `init() -> Self` returns one that is dropped.

### A @noncopy field is its parent's to drop

The compiler drops the *bindings* that go out of scope. It never drops
the fields of what it drops: there is no implicit destructor chain, as
there is no implicit destructor. A `@noncopy` field of a `@noncopy` parent
is dropped when, and only when, the parent's `deinit` calls the field's:

```mlx
const Parent = @noncopy(struct) {
    child: Child
    drops: *u8

    fn deinit(self: *Self) -> void {
        self.*.drops.* += 10
        self.*.child.deinit()   // the field's drop is the parent's doing
    }
}

const Careless = @noncopy(struct) {
    child: Child

    fn deinit(self: *Self) -> void {}   // the field is never dropped
}
```

(`tests/400_noncopy_field_drop_runtime.mlx`, with `Child` counting its
drops and a generic `Holder(T)` whose `deinit` calls `self.*.inner.deinit()`)

So a container holding non-copyable elements owns them: its `deinit`
drops the elements it still holds, and an element handed out through
`@move` is no longer its to drop.

## The rules the compiler holds a program to

The sections above say what a move and a drop do. Three rules say where
a non-copyable value may go at all (spec/00-language/ownership.xml: the
copy rule, the drop rule, a move state per path). For the types that
exist, what these rules newly refuse is a **warning**, `MLX-W6002`: the
program is still built, and one line counts the warnings
(`warnings: 3 (W6002: 3)`); `tools/check_copies.sh` counts them over
every program of `build.mlx`. Once a program's sources are free of them
the warning becomes the error it stands for (`MLX-E6002`, `MLX-E6001`).
What the compiler refused before is an error as before.

### The copy rule

A place of a non-copyable type is never read as a value that is then
kept. Each of these is a copy, and is warned of at its place:

```mlx
_ = keep(o)                 // a binding passed by value: non-copyable value requires @move
other = o                   // assigned
const pair = Pair.{ .a = o, .b = 1 }   // made a member of a literal
_ = keep(p.*)               // read through a pointer
_ = keep(owners[1])         // an element
_ = keep(maybe.?)           // an optional's payload
o.consume()                 // a receiver taken by value
for o in owners { ... }     // each element bound by value
```

Written instead: `@move(o)` where the value is given on (also
`@move(o).consume()`), a pointer where it is only looked at (`&o`,
`for *o in owners`), and a fresh value (a call's result, a literal, an
`if` or `match` whose arms are fresh) anywhere.

(`tests/threads/e6002_argument.mlx`, `e6002_assign_literal.mlx`,
`e6002_deref.mlx`, `e6002_index.mlx`, `e6002_optional_payload.mlx`,
`e6002_receiver_by_value.mlx`, `e6002_for_by_value.mlx`)

### The drop rule

For a type with an automatic drop (a non-copyable type that declares
`deinit`, and a struct or tuple that holds one by value):

- **A fresh value is bound.** `_ = lock()`, a bare `make(4)` and
  `@discardError(open())` would never run the value's `deinit`: "the
  result of `lock` has a `deinit`: bind it". An error union of such a
  value is taken with `try`.
- **An explicit `x.deinit()` is a move of `x`.** On a whole local it
  drops the value early: `x` holds nothing afterwards, and the automatic
  drop at the end of its scope does not follow. (It did before: the one
  value was deinitialized twice. This is the one place where the rules
  change what a program does; `mlx4 --report=ownership` lists each such
  call as `deinit-move`.) Besides that `deinit` is called explicitly
  only on a field of `self` in the type's own `deinit` (the section
  above; once on each path, so each arm of an `if` or a `match` may
  drop it) and inside `unsafe`, where `x.deinit()` is an ordinary call.
  The type's own `deinit` is the method the automatic drop runs: a
  function that is only named `deinit`, or another type's `deinit`,
  drops no field of a value it is given. Through a pointer, on a field
  outside its owner's `deinit`, on an element, on a module's variable,
  as `Owner.deinit(&o)`, in a `defer`, or in a loop on a binding
  declared outside it, the owner still holds the value and `deinit`
  runs again.
- **Assignment needs an empty target.** `o = value` over a binding that
  still holds a value would lose it without a drop: "`o` still holds a
  value: call `o.deinit()` or move it first". The compiler inserts no
  `deinit` of its own there.
- **No `try` after a moved argument** in the same argument list or
  literal: when the `try` returns, the value moved before it is neither
  passed nor dropped.
- **A `defer` sees the same states**: its body moves nothing declared
  outside it, and what it uses is not moved after it. (A binding a
  `defer` body does move is moved for everything after that `defer`: a
  use there is `MLX-E6001`, as it was.)

(`tests/threads/e6002_unbound_result.mlx`, `e6002_explicit_deinit.mlx`,
`e6002_deinit_not_own.mlx`, `e6002_field_by_path.mlx`,
`e6002_deinit_twice_in_loop.mlx`, `e6002_assign_over_live.mlx`,
`e6001_try_after_move.mlx`, `e6001_defer_uses_moved.mlx`,
`e6001_after_defer_move.mlx`; `drop_once_runtime.mlx` runs what the
rule accepts, one `deinit` a value)

### A move state per path

Whether a local binding still holds its value is worked out for every
path through its function, not by the order of the text:

```mlx
if c { consume(@move(o)) } else { consume(@move(o)) }   // moved on both paths: fine
if c { consume(@move(o)); return 1 }
use(&o)                                 // the path that moved has ended: fine

if c { consume(@move(o)) }
use(&o)                                 // `o` is moved on one path only

while more() { consume(@move(o)) }      // `o` is moved inside a loop:
                                        // the next iteration would move it again
```

The right operand of `&&` and `||` is a path of its own. A move in a
loop is fine when every path from it leaves the loop (`break`,
`return`) or gives the binding a value again before the next iteration;
after a loop that moved it the binding is moved on one path only, and a
use there is an error. A module's variable keeps the order of the text.

(`tests/threads/move_branches_runtime.mlx`,
`move_first_met_runtime.mlx`, `e6001_move_in_loop.mlx`,
`e6001_after_loop_move.mlx`, `e6001_conditional_reinit.mlx`,
`e6001_move_in_and.mlx`)

`@bitCast` from or to a non-copyable type makes a second owner of a
value or takes one apart, and belongs in `unsafe`
(`tests/threads/e6002_bitcast_outside_unsafe.mlx`).

The body of a generic function is read once for each instance, with that
instance's types: `fn twice(comptime T: type, one: T)` that moves `one`
twice is refused when T has one owner and accepted when T is a `u64`
(`tests/threads/e6001_generic_double_move.mlx`).

What the rules do not read yet: arrays, optionals and error unions of
non-copyable types without a class qualifier, which the type store still
calls copyable (one of `std.owned`'s lists or boxes is moved as a whole,
`tests/threads/e6002_container_of_owners.mlx`). They follow 96
non-copyable bindings of a function at once and loops nested 32 deep; a
function beyond that is told so (`MLX-W6002` at the first binding that is
not followed, `tests/threads/e6002_binding_limit.mlx`) and is split.
