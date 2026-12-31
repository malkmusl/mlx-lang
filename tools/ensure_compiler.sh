#!/usr/bin/env bash
# Prints the path of an Mlx compiler that builds this checkout, building one
# when needed.
#
# The canonical compiler is mlx-out/bin/compiler/mlx4, the self-hosted
# compiler's fixed point (it builds the same binary from the same sources on
# every machine, so a crash address from one machine finds its place on
# another). When only the bootstrap-built zig-out/bin/mlx1 is there (or
# nothing: then zig builds mlx0, which builds it), mlx4 is built from it in two stages
# (mlx1 builds the compiler, which builds itself); an mlx1 too old for the
# sources is built anew the same way first. When mlx4 is older than
# the compiler's sources and
# lacks something they added since (each feature below has a probe), it is
# rebuilt in two stages (mlx4 builds the new compiler, which builds itself;
# one or two more when that is not yet the fixed point) and installed once
# it has every feature; the message names what was
# missing. A rebuild that does not help (the old compiler cannot build the
# sources, or the result still lacks a feature) falls back to the bootstrap
# chain, and failing that leaves the old compiler in place and exits 1
# with the reason, so a check does not rebuild on every run in silence.
# Progress and messages go to stderr; stdout is the path alone.
#
#   compiler=$(tools/ensure_compiler.sh)
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
mkdir -p mlx-out/bin/compiler
canonical=mlx-out/bin/compiler/mlx4

# The probes: each returns 0 when the compiler ($1) has the feature. They
# build and run small programs in a directory under mlx-out (a /tmp mounted
# noexec would fail every one of them, and the compiler would be rebuilt
# on every run).

# Whether $1 writes shared objects (ET_DYN) with --shared.
writes_shared_objects() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet --shared tests/support/shared_object_library.mlx -o "$probe/probe.so" > /dev/null 2>&1 \
        && [[ "$(od -An -tx1 -j16 -N2 "$probe/probe.so" | tr -d ' ')" == "0300" ]]; then
        ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether a program $1 builds for brixOS that names a C function leaves by
# brixOS's own process_exit when main returns (no import of the C
# library's exit, which nothing there would fill).
leaves_brixos_by_process_exit() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet --target=x86_64-brixos tests/support/brixos_linked_exit/main.mlx -o "$probe/probe" > /dev/null 2>&1 \
        && tr '\0' '\n' < "$probe/probe" > "$probe/words" \
        && grep -qx 'getpid' "$probe/words" && ! grep -qx 'exit' "$probe/words"; then
        ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# A brixOS program's value arena from memory_map (NATIVE_BASE + 16), not
# the Linux layer's mmap: its start stub holds mov eax, 0x4010.
maps_brixos_arena_natively() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet --target=x86_64-brixos tests/support/brixos_linked_exit/main.mlx -o "$probe/probe" > /dev/null 2>&1 \
        && od -An -tx1 -v "$probe/probe" | tr -d ' \n' | to_end grep -q 'b810400000'; then
        ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# A brixOS plugin's exports map and unmap their arenas by memory_map and
# memory_unmap (NATIVE_BASE + 16 and + 17), not the Linux layer's mmap and
# munmap: an export holds mov eax, 0x4010 and mov eax, 0x4011, and no
# MAP_NORESERVE flags (mov r10d, 0x4022).
maps_brixos_plugin_arenas_natively() {
    local probe bytes
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    printf 'export fn probe_plugin_arena(target: usize, value: u64) -> u64 {\n    var call: fn(u64) -> u64 = unsafe { @ptrFromInt(fn(u64) -> u64, target) }\n    return call(value)\n}\n' > "$probe/probe.mlx"
    local ok=1
    if "$1" --quiet --target=x86_64-brixos --plugin "$probe/probe.mlx" -o "$probe/probe.so" > /dev/null 2>&1; then
        bytes=$(od -An -v -tx1 "$probe/probe.so" | tr -s ' \n' ' ')
        if [[ "$bytes" == *" b8 10 40 00 00 "* && "$bytes" == *" b8 11 40 00 00 "* && "$bytes" != *" 41 ba 22 40 00 00 "* ]]; then ok=0; fi
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 gives a plugin's export no arena it does not need: mlxlibc's
# short functions (malloc, memcpy) are called too often for one.
spares_needless_plugin_arenas() {
    local probe bytes
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    printf 'export fn probe_plugin_arena(value: u64) -> u64 { return value + 1 }\n' > "$probe/probe.mlx"
    local ok=1
    if "$1" --quiet --target=x86_64-brixos --plugin "$probe/probe.mlx" -o "$probe/probe.so" > /dev/null 2>&1; then
        bytes=$(od -An -v -tx1 "$probe/probe.so" | tr -s ' \n' ' ')
        if [[ "$bytes" != *" b8 10 40 00 00 "* && "$bytes" != *" b8 11 40 00 00 "* ]]; then ok=0; fi
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 names the functions in a symbol table (.symtab), which the
# crash reports of the desktop programs read.
writes_symbol_tables() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/support/crash_report.mlx -o "$probe/probe" > /dev/null 2>&1 \
        && grep -q 'crash_report.mlx:[0-9]*:middle' "$probe/probe"; then
        ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 accepts `_ = value` (dropping a value).
accepts_discards() {
    "$1" --quiet tests/support/discard.mlx > /dev/null 2>&1
}

# Whether $1 analyzes an import cycle reached through a module that uses it
# (tests/275_import_cycle_order_runtime.mlx compiles; the programs split
# into parts need it).
orders_import_cycles() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/275_import_cycle_order_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether programs $1 builds have the 1 GiB aggregate arena
# (tests/281_arena_capacity_runtime.mlx exits 13); older compilers mapped
# 256 MiB, too little for the compiler to build the largest programs.
has_large_arena() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/281_arena_capacity_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether programs $1 builds store a match's arms at the match's width
# (tests/282_match_result_width_runtime.mlx exits 13); older compilers
# stored a narrower arm's value in part and loaded the whole slot.
keeps_match_widths() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/282_match_result_width_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether programs $1 builds load a narrow signed value an `if` or `match`
# made (or a `for` took from an array) sign-extended
# (tests/293_signed_result_runtime.mlx exits 13); older compilers loaded
# it as an unsigned word, so a negative i32 came back large and positive.
extends_signed_results() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/293_signed_result_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether programs $1 builds give the wrapping operators on a narrow
# signed type a sign-extended result (tests/359_signed_wrapping_runtime.mlx
# exits 13); older compilers only masked it to the type's width, so a
# negative i32 from `a -% b` compared as large and positive.
extends_signed_wrapping() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/359_signed_wrapping_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether programs $1 builds trap on an overflow of a type narrower than
# 64 bits and hold its values in range (tests/524_narrow_overflow_runtime.mlx
# exits 13: its overflowing cases end children by the trap); older
# compilers checked the unsigned types only, so the sum of two i32 kept
# its 33rd bit and compared greater than the i32 maximum.
traps_narrow_overflow() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/524_narrow_overflow_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 makes checked + - * and unary - of 64-bit integers trap on
# overflow with no option (tests/684_wide_checked_traps_runtime.mlx exits
# 13: each of its overflowing cases ends a child by the trap); older
# compilers wrapped there, or checked only with --wide-overflow=trap.
traps_wide_overflow() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/684_wide_checked_traps_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 gives a plugin a soname and its exports a symbol version
# (--soname, --symbol-version; compiler/libc/pulse needs them).
writes_symbol_versions() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet --plugin --soname=libmlxprobe.so.1 --symbol-version=MLXPROBE_1 tests/support/plugin_library.mlx -o "$probe/probe.so" > /dev/null 2>&1 \
        && grep -qa MLXPROBE_1 "$probe/probe.so" && grep -qa libmlxprobe.so.1 "$probe/probe.so"; then
        ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 gives an array whose length is a named constant that many
# elements (tests/294_array_length_constant_runtime.mlx exits 13); older
# compilers took a written-out number only and left such a binding with
# no size, so writing into it went over the frame.
resolves_named_array_lengths() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/294_array_length_constant_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 keeps a slice's length when it is assigned again, stored in a
# field or held in an optional (tests/274_slice_assignment_runtime.mlx
# exits 13); older compilers stored the pointer only.
keeps_slice_lengths() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/274_slice_assignment_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 makes an `export const` a data symbol of a plugin
# (tests/support/plugin_library.mlx's mlx_plugin_level, read as a C global
# from python3; compiler/libc/pipewire needs it for pw_log_level).
exports_data() {
    command -v python3 > /dev/null || return 0
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet --plugin tests/support/plugin_library.mlx -o "$probe/probe.so" > /dev/null 2>&1 \
        && python3 -c 'import ctypes, sys; sys.exit(0 if ctypes.c_uint32.in_dll(ctypes.CDLL(sys.argv[1]), "mlx_plugin_level").value == 7 else 1)' "$probe/probe.so" > /dev/null 2>&1; then
        ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether the compiler lowers the atomic builtins (spec atomics-tls.xml,
# CallShapes): @atomicRmw, which std's general-purpose allocator and every
# lock use.
lowers_atomics() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    printf 'pub fn main() -> u8 {\n    var word: u32 = 1\n    if @atomicRmw(u32, &word, add, 2, seq_cst) != 1 || word != 3 { return 1 }\n    return 0\n}\n' > "$probe/probe.mlx"
    local ok=1
    if "$1" --quiet "$probe/probe.mlx" -o "$probe/probe" > /dev/null 2>&1 && "$probe/probe"; then ok=0; fi
    rm -rf -- "$probe"
    return $ok
}

# Whether the compiler lowers module-level `var` globals (slots of the
# image's data area), which mlxlibc and every stateful library need.
# Whether $1's program start calls mlxProgramEnds (std.live's end of a
# watched program) after main, with main's result, and exits with what
# it gives back.
calls_program_ends() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    printf 'export fn mlxProgramEnds(status: usize) -> usize { return status + 7 }\n\npub fn main() -> u8 { return 0 }\n' > "$probe/probe.mlx"
    local ok=1
    if "$1" --quiet "$probe/probe.mlx" -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" || status=$?
        [[ $status -eq 7 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 orders a record naming a generic container through an alias
# (its module and the container's import one another: the import rings,
# strongly connected components, found right). A compiler whose
# optimizer left out a store a loop's back edge still read
# (threadStoredBranches: `var done = false; while !done` in the
# components' walk) could not resolve the field's type.
resolves_aliased_generic_fields() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    printf 'const list_module = @import("std.containers.array_list")\nconst Bytes = list_module.ArrayList(u8)\n\nconst Record = struct {\n    id: i32\n    bytes: Bytes\n}\n\npub fn main() -> u8 {\n    var record: Record = undefined\n    record.id = 3\n    if record.id != 3 { return 1 }\n    return 0\n}\n' > "$probe/probe.mlx"
    local ok=1
    if "$1" --quiet "$probe/probe.mlx" -o "$probe/probe" > /dev/null 2>&1 && "$probe/probe"; then ok=0; fi
    rm -rf -- "$probe"
    return $ok
}

lowers_globals() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    printf 'var counter: u32 = 5\n\nfn bump() -> u32 {\n    counter += 1\n    return counter\n}\n\npub fn main() -> u8 {\n    if bump() != 6 || counter != 6 { return 1 }\n    return 0\n}\n' > "$probe/probe.mlx"
    local ok=1
    if "$1" --quiet "$probe/probe.mlx" -o "$probe/probe" > /dev/null 2>&1 && "$probe/probe"; then ok=0; fi
    rm -rf -- "$probe"
    return $ok
}

# Whether the compiler builds a plugin without a C library whose exports
# run on stack arenas (--plugin --stack-arena --no-libc), what mlxlibc is.
builds_freestanding_plugins() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    printf 'const Pair = struct { a: i64, b: i64 }\n\nfn pair(v: i64) -> Pair { return Pair.{ .a = v, .b = v } }\n\nexport fn probe_twice(v: i64) -> i64 {\n    const made = pair(v)\n    return made.a + made.b\n}\n' > "$probe/probe.mlx"
    local ok=1
    # (An older compiler takes the options and still names libc.so.6.)
    if "$1" --quiet --plugin --stack-arena --no-libc "$probe/probe.mlx" -o "$probe/probe.so" > /dev/null 2>&1 && ! grep -q "libc.so.6" "$probe/probe.so"; then ok=0; fi
    rm -rf -- "$probe"
    return $ok
}

# Whether the compiler has the thread builtins (spec atomics-tls.xml,
# <Threads>): @threadPointer and @spawnThread, which mlxlibc's threads need.
lowers_thread_builtins() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    printf 'fn entry(argument: usize) -> usize { return argument }\n\npub fn main() -> u8 {\n    var stack: [512]usize = undefined\n    const started = unsafe { @spawnThread(0, @intFromPtr(&stack), 0, 0, 0, entry, 1) }\n    if started == 1 || @threadPointer() == 1 { return 1 }\n    return 0\n}\n' > "$probe/probe.mlx"
    local ok=1
    if "$1" --quiet "$probe/probe.mlx" -o "$probe/probe" > /dev/null 2>&1; then ok=0; fi
    rm -rf -- "$probe"
    return $ok
}

# What mlxlibc (compiler/libc) needs: @frameAddress, a narrow signed value
# read through a pointer kept signed, a module var with an array
# initializer, and a plugin with --entry and --init that runs as a program.
builds_mlxlibc() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    printf 'var table: [3]u16 = [3]u16{ 7, 8, 9 }\n\nfn load(address: usize) -> i32 {\n    unsafe { return @ptrFromInt(*i32, address).* }\n}\n\npub fn main() -> u8 {\n    var value: i32 = -1\n    if load(@intFromPtr(&value)) >= 0 { return 1 }\n    if table[2] != 9 { return 2 }\n    if @frameAddress() <= @intFromPtr(&value) { return 3 }\n    return 0\n}\n' > "$probe/probe.mlx"
    printf 'extern("syscall") fn syscall1(number: usize, a1: usize) -> isize {}\n\nexport fn start() -> void {\n    const exited = unsafe { syscall1(231, 7) }\n}\n\nexport fn init() -> void {}\n' > "$probe/entry.mlx"
    local ok=1
    if "$1" --quiet "$probe/probe.mlx" -o "$probe/probe" > /dev/null 2>&1 && "$probe/probe" && "$1" --quiet --plugin --stack-arena --no-libc --entry=start --init=init "$probe/entry.mlx" -o "$probe/entry.so" > /dev/null 2>&1; then
        chmod +x "$probe/entry.so"
        local status=0
        "$probe/entry.so" || status=$?
        if [[ $status -eq 7 ]]; then ok=0; fi
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 decodes \xHH and \u{H..H} in string and character literals
# (tests/302_string_escapes_runtime.mlx exits 13); older compilers took
# "\x1b" as the bytes 'x', '1', 'b', and std.terminal needs ESC.
decodes_escapes() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/302_string_escapes_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether a slice stored through its address (`into.* = text` in a callee,
# `&local` passed on) keeps its length when the local reads it again
# (tests/303_slice_address_runtime.mlx exits 13); older compilers kept
# the words of such a local apart, so the store reached the pointer only,
# and loaded one word of a slice through a pointer.
stores_through_slice_addresses() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/303_slice_address_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether tuples of more than three words come back from a call whole and
# a part taken out of one keeps its type (tests/311_wide_tuple_runtime.mlx
# exits 13); older compilers returned three words at most and lost a
# slice's length taken out of a tuple. The same round of fixes typed field
# addresses by their place, resolved module declarations in any order and
# lowered module constants of floats and structs.
returns_wide_tuples() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/311_wide_tuple_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 takes a pointer to an array as a many-item pointer and steps
# a many-item pointer by elements (tests/319_array_pointer_runtime.mlx
# exits 13); std and the programs write `&buffer` and `p + n` for what
# took an unsafe @ptrCast before. The compiler's own sources and
# std/bootstrap do not use them, so an older compiler still builds them.
steps_many_pointers() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/319_array_pointer_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 gives a slice's first word as `.pointer`, a [*]T
# (tests/321_slice_pointer_runtime.mlx exits 13); std and the programs
# pass `text.pointer` where they cast the slice before.
reads_slice_pointers() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/321_slice_pointer_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 works out arithmetic on float literals alone as floats
# (tests/322_float_literal_arithmetic_runtime.mlx exits 13); older
# compilers added and divided the literals' bit patterns as integers,
# so `1.0 / 255.0` came out 0.
folds_float_literals() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/322_float_literal_arithmetic_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 returns every word of an error union's payload
# (tests/323_error_union_payload_words_runtime.mlx exits 0); older
# compilers returned the tag and one word, so a slice payload lost its
# length and the test loops.
returns_wide_error_payloads() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/323_error_union_payload_words_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        timeout 5 "$probe/probe" > /dev/null 2>&1 && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 has @floor, @ceil and @trunc
# (tests/324_float_rounding_runtime.mlx exits 13); std.math rounds with
# them.
rounds_floats() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/324_float_rounding_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 names an unknown name (MLX-E3001) where a statement fails
# (tests/326_unknown_name.mlx); older compilers gave only the statement's
# own type error.
reports_unknown_names() {
    local output
    output=$("$1" --quiet tests/326_unknown_name.mlx -o /dev/null 2>&1) || true
    grep -q "MLX-E3001: unknown name" <<< "$output"
}

# Whether $1 says which call takes another number of arguments where a
# statement fails (tests/331_call_mistakes.mlx); older compilers gave only
# the statement's own type error.
explains_call_mistakes() {
    local output
    output=$("$1" --quiet tests/331_call_mistakes.mlx -o /dev/null 2>&1) || true
    grep -q "MLX-E4001: \`scale\` takes 2 arguments, 1 given" <<< "$output"
}

# Whether $1 calls methods on pointers and takes the address of a value for
# a method taking a pointer (tests/332_method_receivers_runtime.mlx exits
# 13).
calls_methods_on_pointers() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/332_method_receivers_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 resolves a struct's own name inside its body
# (tests/334_aggregate_own_name_runtime.mlx exits 13); older compilers
# stopped at "declaration type could not be resolved".
names_aggregates_in_their_bodies() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/334_aggregate_own_name_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 resolves types that name each other through pointers
# (tests/342_mutually_recursive_types_runtime.mlx exits 42); older
# compilers could not resolve the first while the second was worked out.
resolves_recursive_types() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/342_mutually_recursive_types_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 42 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 lays a packed struct out in bits (spec aggregates.xml
# PackedLayout: tests/434_packed_struct_runtime.mlx exits 13); older
# compilers read `packed` and laid the fields out byte by byte.
lays_out_packed_structs() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/434_packed_struct_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 negates a float by its sign bit (tests/435_float_negative_zero_runtime.mlx
# exits 13); older compilers computed 0 - x, which makes -(0.0) a +0.0.
negates_floats_by_sign() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/435_float_negative_zero_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 passes a comparison of floats as a bool
# (tests/456_float_comparison_values_runtime.mlx exits 13); older
# compilers passed it in a float register, where the callee did not look.
passes_float_comparisons_as_values() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/456_float_comparison_values_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 types a function named in a module-level initializer above
# its declaration (tests/439_function_before_declaration_runtime.mlx
# exits 13).
types_functions_named_ahead() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/439_function_before_declaration_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 lets a function end with a `while true` no `break` ends
# (tests/440_endless_loop_ends_function_runtime.mlx exits 13).
ends_functions_with_endless_loops() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/440_endless_loop_ends_function_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 keeps a function type's parameters when one of them is a
# function type itself (tests/443_function_type_parameters_runtime.mlx
# exits 13).
nests_function_types() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/443_function_type_parameters_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 ends a statement at a line's last `.*` or `.?`
# (tests/444_statement_after_postfix_runtime.mlx exits 13).
ends_statements_after_postfix() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/444_statement_after_postfix_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 gives a module-level constant an address (a copy of its
# value in the function; tests/445_constant_address_runtime.mlx exits 13).
addresses_constants() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/445_constant_address_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether functions $1 builds begin at multiples of 16
# (tests/442_function_alignment_runtime.mlx exits 13).
aligns_functions() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/442_function_alignment_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 resolves the records of modules that import one another and
# name one another (tests/441_types_across_import_ring_runtime.mlx exits
# 13).
resolves_types_across_import_rings() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/441_types_across_import_ring_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 gives a module-level var its floats and addresses
# (tests/438_global_address_initializers_runtime.mlx exits 13).
initializes_globals_with_addresses() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/438_global_address_initializers_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 reads a module-level const table from static data
# (tests/442_constant_table_static_runtime.mlx exits 13: an element or the
# length of a large table takes nothing from the aggregate arena, and the
# table's value is still a value).
reads_constant_tables_from_static_data() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/442_constant_table_static_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 takes an optional pointer as an atomic's type
# (tests/437_atomic_optional_pointer_runtime.mlx exits 13).
atomics_take_optional_pointers() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/437_atomic_optional_pointer_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 reads a function type where a builtin takes a type
# (tests/436_function_type_in_builtin_runtime.mlx exits 13): `@ptrCast(
# fn(u8) -> u8, raw)`, `?fn(...)`, `[*]?fn(...)`.
parses_function_types_in_builtins() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/436_function_type_in_builtin_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 rejects an integer written out that its type cannot hold
# (tests/335_type_mismatches.mlx); older compilers kept its low bits.
checks_literal_ranges() {
    local output
    output=$("$1" --quiet tests/335_type_mismatches.mlx -o /dev/null 2>&1) || true
    grep -q "MLX-E4001: \`300\` does not fit in \`u8\` (0 to 255)" <<< "$output"
}

# Whether $1 says why a statement fails where it used to say only that its
# function did (tests/338_statement_failures.mlx).
explains_silent_failures() {
    local output
    output=$("$1" --quiet tests/338_statement_failures.mlx -o /dev/null 2>&1) || true
    grep -q "MLX-E4001: \`break\` and \`continue\` belong in a loop" <<< "$output"
}

# Whether $1 keeps locals in callee-saved registers
# (tests/339_register_locals_runtime.mlx exits 13 and reports some).
keeps_locals_in_registers() {
    local probe output
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    output=$("$1" tests/339_register_locals_runtime.mlx -o "$probe/probe" 2>&1) || true
    if grep -q "locals kept in registers: [1-9]" <<< "$output"; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 lets usize and u64 take each other
# (tests/340_platform_integers_runtime.mlx exits 13).
mixes_platform_integers() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/340_platform_integers_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 keeps constants and loads of register locals out of their
# frame slots (x86_64 codegen/state.mlx), and the program still runs right.
keeps_values_out_of_the_frame() {
    local probe output
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    # (The count is the old code generator's: the fast one does it in its passes.)
    output=$(MLX_FX=0 "$1" tests/341_values_out_of_frame_runtime.mlx -o "$probe/probe" 2>&1) || true
    if grep -q "values kept out of the frame: [1-9]" <<< "$output"; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 reads locals stored once as the stored value where the store
# dominates the load (ir/single_store.mlx), and the program still runs
# right.
promotes_single_stores() {
    local probe output
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    output=$("$1" tests/342_single_store_runtime.mlx -o "$probe/probe" 2>&1) || true
    if grep -q "loads of locals stored once: [1-9]" <<< "$output"; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 rejects @ptrFromInt and @ptrCast outside unsafe (MLX-E7004,
# tests/14_unsafe_ptr_builtin.mlx); older compilers took them anywhere.
enforces_unsafe() {
    local output
    output=$("$1" --quiet tests/14_unsafe_ptr_builtin.mlx -o /dev/null 2>&1) || true
    grep -q "MLX-E7004: \`@ptrFromInt\` outside unsafe" <<< "$output"
}

# Whether $1 takes `unsafe { expression }` where a value is wanted
# (tests/327_unsafe_expression_runtime.mlx exits 13).
has_unsafe_expressions() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/327_unsafe_expression_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 keeps aggregates that stay in their function in its frame
# (tests/328_aggregates_in_frame_runtime.mlx exits 13).
keeps_aggregates_in_frame() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/328_aggregates_in_frame_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 has callers provide the storage for struct, union and array
# results (tests/329_return_storage_runtime.mlx exits 13).
returns_into_caller_storage() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/329_return_storage_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 tests a chain of equality comparisons as one bit mask (the
# metric tests/330_conditions_runtime.mlx reports).
tests_equality_chains() {
    local probe output
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    output=$("$1" tests/330_conditions_runtime.mlx -o "$probe/probe" 2>&1) || true
    rm -rf -- "$probe"
    grep -q "equality chains tested as one bit mask: [1-9]" <<< "$output"
}

# Whether $1's arena has room for the largest programs here: 8 GiB of
# address space asked for, less where the system gives less
# (projects/observatory took 252 MiB of the former 256 MiB, ANGLE
# translated to one Mlx program filled the 1 GiB after it; the arena
# running full showed as a symbol never defined, later as an analysis
# cut short).
holds_large_programs() {
    local probe output
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    output=$("$1" tests/01_basic.mlx -o "$probe/probe" 2>&1) || true
    rm -rf -- "$probe"
    grep -q "compiler arena request: 8589934592" <<< "$output"
}

# Whether $1 writes the files it read with --depfile (what `mlx build`
# decides rebuilds by).
writes_depfiles() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet --depfile="$probe/deps" tests/support/discard.mlx > /dev/null 2>&1 \
        && grep -qx 'tests/support/discard.mlx' "$probe/deps" 2> /dev/null; then
        ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 has the build command (`mlx build`; outside a project it says
# there is no build.mlx).
runs_build() {
    local probe compiler=$1 status=0
    [[ "$compiler" == /* ]] || compiler="$repo_root/$compiler"
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    (cd "$probe" && "$compiler" build > /dev/null 2>&1) || status=$?
    rm -rf -- "$probe"
    [[ $status -eq 2 ]]
}

# Whether $1 says its version (mlx4 --version: "mlx4 MAJOR.MINOR.BUILD",
# from mlx-out/version.mlx).
says_its_version() {
    "$1" --version 2> /dev/null | to_end grep -q '^mlx4 [0-9]'
}

# Whether $1's inliner keeps an inlined function's names its own: a
# module variable it reads is not the caller's local of the same name
# (tests/393_inline_own_names_runtime.mlx exits 13).
inlines_with_own_names() {
    local probe status=0
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    if "$1" --quiet tests/393_inline_own_names_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        "$probe/probe" > /dev/null 2>&1 || status=$?
    else
        status=1
    fi
    rm -rf -- "$probe"
    [[ $status -eq 13 ]]
}

# Whether $1 builds kernels (--target=x86_64-freestanding: a _start that
# takes its arena in rdi and rsi and never makes a system call; brixOS's,
# projects/brix).
builds_freestanding_kernels() {
    local probe ok=1
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    printf 'pub fn main() -> u8 { return 0 }\n' > "$probe/kernel.mlx"
    if "$1" --quiet --target=x86_64-freestanding "$probe/kernel.mlx" -o "$probe/kernel" > /dev/null 2>&1 \
        && [[ "$(od -An -tx1 -j "$(( 0x1000 ))" -N3 "$probe/kernel" | tr -d ' ')" == "4989fe" ]]; then
        ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 lets a struct's own constants name its array fields' lengths
# (`entries: [MAX]Entry`, `[Self.MAX]`; tests/426 exits 13).
resolves_aggregate_constant_lengths() {
    local probe status=0
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    if "$1" --quiet tests/426_aggregate_constant_lengths_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        "$probe/probe" > /dev/null 2>&1 || status=$?
    else
        status=1
    fi
    rm -rf -- "$probe"
    [[ $status -eq 13 ]]
}

# Whether $1 lets a method's locals shadow its struct's members and the
# module's declarations (tests/427 exits 13).
lets_locals_shadow_members() {
    local probe status=0
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    if "$1" --quiet tests/427_local_shadows_member_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        "$probe/probe" > /dev/null 2>&1 || status=$?
    else
        status=1
    fi
    rm -rf -- "$probe"
    [[ $status -eq 13 ]]
}

# Whether $1 names the symbol its backend cannot resolve (MLX-E3004 with
# "unresolved backend symbol: main" for a module without main).
names_unresolved_symbols() {
    local probe status=0 output
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    output=$("$1" --quiet tests/support/no_main.mlx -o "$probe/probe" 2>&1) || status=$?
    rm -rf -- "$probe"
    [[ $status -ne 0 ]] && grep -q "unresolved backend symbol: main" <<< "$output"
}

# Whether $1 reaches a module's declarations through a local bound to it
# (`const io = std.io` in a body: calls and types; tests/432 exits 13).
resolves_local_module_aliases() {
    local probe status=0
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    if "$1" --quiet tests/432_local_module_alias_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        "$probe/probe" > /dev/null 2>&1 || status=$?
    else
        status=1
    fi
    rm -rf -- "$probe"
    [[ $status -eq 13 ]]
}

# Whether $1 gives the slice of an array that cannot be written (a
# constant, a parameter taken by value) the type `[]const T`: the slice
# of an array parameter is refused where a `[]u8` is taken
# (tests/support/constant_slices_invalid/parameter_to_callee.mlx). Older
# compilers made it a `[]u8`, through which the callee wrote into its
# caller's array.
types_slices_of_constants() {
    local probe status=0 output
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    output=$("$1" --quiet tests/support/constant_slices_invalid/parameter_to_callee.mlx -o "$probe/probe" 2>&1) || status=$?
    rm -rf -- "$probe"
    [[ $status -ne 0 ]] && grep -qF 'expected `[]u8`, found `[]const u8`' <<< "$output"
}

# Whether $1 gives the address of a module-level constant
# (tests/444_constant_address_runtime.mlx exits 13: `&TABLE` is the
# table's image, `&WORD` a slot holding it; earlier compilers lowered
# either to no address, and a read through it faulted).
takes_addresses_of_constants() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/444_constant_address_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 takes a place with a `try` among its parts for as writable
# as it is without one (tests/445_tried_places_runtime.mlx compiles and
# ends with 0; earlier compilers typed such a place's parts without the
# function's return type and refused its slice where a `[]T` was wanted).
writes_places_through_try() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/445_tried_places_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        "$probe/probe" > /dev/null 2>&1 && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 shifts and masks where a divisor or a factor is a constant
# power of two instead of dividing or multiplying (x86_64
# codegen/arithmetic.mlx), and the program still runs right
# (tests/448_power_of_two_division_runtime.mlx exits 13).
shifts_powers_of_two() {
    local probe output
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    # (The count is the old code generator's: the fast one does it in its passes.)
    output=$(MLX_FX=0 "$1" tests/448_power_of_two_division_runtime.mlx -o "$probe/probe" 2>&1) || true
    if grep -q "divisions and products by a power of two shifted: [1-9]" <<< "$output"; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 gives a module-level const table whose rows hold strings,
# functions and slices of other tables one read-only image holding their
# addresses (tests/523_constant_table_addresses_runtime.mlx exits 13: a
# row, a field, the length, a slice of the table and a walk over it take
# nothing from the aggregate arena, two slices of it are the same storage,
# a row's slice is the other table's image).
reads_constant_tables_with_addresses() {
    local probe
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=1
    if "$1" --quiet tests/523_constant_table_addresses_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        local status=0
        "$probe/probe" > /dev/null 2>&1 || status=$?
        [[ $status -eq 13 ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 keeps an optional holding its payload's zero apart from null
# and an absent one null (tests/526_optional_zero_values_runtime.mlx exits
# 13): an optional float tagged as the integers are (it was its payload
# alone, so a `?f64` holding 0.0 was null), an inline function's result and
# an `if`'s or a `match`'s branches made the optional, a local's tag where
# a pointer to it finds it, `null` for a generic `?T` passed whole; and
# whether it writes module-level optionals given a float or a struct with
# their tag (tests/527_optional_zero_globals_runtime.mlx compiles and exits
# 13; older compilers refused them, MLX-E9001).
tags_optional_zeros() {
    local probe test
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    local ok=0
    for test in tests/526_optional_zero_values_runtime.mlx tests/527_optional_zero_globals_runtime.mlx; do
        local status=1
        if "$1" --quiet "$test" -o "$probe/probe" > /dev/null 2>&1; then
            status=0
            "$probe/probe" > /dev/null 2>&1 || status=$?
        fi
        [[ $status -eq 13 ]] || ok=1
    done
    rm -rf -- "$probe"
    return $ok
}

# Whether programs $1 builds keep their globals that start zero out of the
# file, in a .bss in memory only (tests/support/zero_data_static.mlx, test
# 512's program static, exits 13); earlier compilers wrote every global's
# bytes into the file, and the Vulkan driver's working arrays made the
# brixOS image too large for its place below the kernel's arena.
keeps_zero_data_out_of_files() {
    local probe status=0
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    if "$1" --quiet tests/support/zero_data_static.mlx -o "$probe/probe" > /dev/null 2>&1; then
        "$probe/probe" > /dev/null 2>&1 || status=$?
    else
        status=1
    fi
    rm -rf -- "$probe"
    [[ $status -eq 13 ]]
}

# Whether $1 gives an array whose length names a constant declared inside
# the function that many elements (tests/529_array_length_local_constant_runtime.mlx
# exits 13) and refuses a length that is not known at compile time
# (tests/support/array_lengths_invalid/variable.mlx, MLX-E5001). Earlier
# compilers knew such a constant only while they checked the function:
# where the code was generated the array had no type, its binding was one
# word, and what was written through its address went over the frame; a
# local that hides a module's constant was read as that constant.
resolves_local_constant_lengths() {
    local probe status=0 output
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    if "$1" --quiet tests/529_array_length_local_constant_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        "$probe/probe" > /dev/null 2>&1 || status=$?
    else
        status=1
    fi
    output=$("$1" --quiet tests/support/array_lengths_invalid/variable.mlx -o "$probe/refused" 2>&1) || true
    rm -rf -- "$probe"
    [[ $status -eq 13 ]] && grep -q "MLX-E5001: the length of an array must be a compile-time-known integer" <<< "$output"
}

# Whether $1 works out compile-time values where it generates the code as
# the program has them (tests/530_comptime_values_runtime.mlx exits 13:
# integers at their type's width, a defer's and a generic signature's own
# scope, structs of generic bodies, generic methods called on a value) and
# refuses one that is wrong (tests/support/array_lengths_invalid/
# typed_constant.mlx: a u8 constant of 300, MLX-E4001). Earlier compilers
# decided `~N == 254` for a u8 N the other way, wrapped overflows to 0 and
# could crash on a shift count of 64.
works_out_typed_values() {
    local probe status=0 output
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    if "$1" --quiet tests/530_comptime_values_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        "$probe/probe" > /dev/null 2>&1 || status=$?
    else
        status=1
    fi
    output=$("$1" --quiet tests/support/array_lengths_invalid/typed_constant.mlx -o "$probe/refused" 2>&1) || true
    rm -rf -- "$probe"
    [[ $status -eq 13 ]] && grep -q 'MLX-E4001: the value of this expression does not fit in `u8` (0 to 255)' <<< "$output"
}

# tests/531 runs (a defer's block as a scope, every operator, enums of
# 2^63 and up, integers wider than 64 bits, types written with builtins)
# and a literal of 2^64 or more is refused. Earlier compilers took such a
# literal modulo 2^64 and the operators of 531 as no value.
works_out_exact_values() {
    local probe status=0 output
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    if "$1" --quiet tests/531_comptime_values_exact_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        "$probe/probe" > /dev/null 2>&1 || status=$?
    else
        status=1
    fi
    output=$("$1" --quiet tests/support/array_lengths_invalid/literal_range.mlx -o "$probe/refused" 2>&1) || true
    rm -rf -- "$probe"
    [[ $status -eq 13 ]] && grep -q 'MLX-E4001: this integer is larger than the compiler holds' <<< "$output"
}

# Whether $1 decides every condition known at compile time where the code
# is generated (tests/532_comptime_pruning_runtime.mlx exits 13: a match
# over a known subject, an `if` over a function's constant, `&&` and `||`
# a known left side decides, a loop never entered; a plain function's
# branch not selected reaches no @compileError). Earlier compilers
# generated what such a condition removes and refused it there.
prunes_known_conditions() {
    local probe status=0
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    if "$1" --quiet tests/532_comptime_pruning_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        "$probe/probe" > /dev/null 2>&1 || status=$?
    else
        status=1
    fi
    rm -rf -- "$probe"
    [[ $status -eq 13 ]]
}

# Whether programs $1 builds give a global of a type wider than 64 bits
# its value at its width (tests/534_wide_global_initializers_runtime.mlx
# exits 13: a negative one, one outside what the compiler holds at compile
# time computed when the program starts). Earlier compilers kept the low
# word or refused the initializer (MLX-E9001).
initializes_wide_globals() {
    local probe status=0
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    if "$1" --quiet tests/534_wide_global_initializers_runtime.mlx -o "$probe/probe" > /dev/null 2>&1; then
        "$probe/probe" > /dev/null 2>&1 || status=$?
    else
        status=1
    fi
    rm -rf -- "$probe"
    [[ $status -eq 13 ]]
}

# Whether $1 has the arena builtins of Smart Threads step C0, each
# fixture of tests/threads exiting 13 (each run judged by its own status):
# arena_switch_runtime (@arena, @arenaSwitch as a barrier),
# cycles_pause_runtime (@pause, @cycles), stack_hole_runtime (the frame
# probe: without it the thread steps over its stack's hole and exits 11)
# and arena_switch_export_runtime (no export inlined in a program that
# switches arenas: inlined, it exits 2); the instructions' bytes, @pause's
# pause (f3 90) and the probe's loop (48 81 ec 00 10 00 00 48 83 0c 24 00
# 4c 39 dc 75) on x86_64, yield (d503203f) on aarch64; --report=frames
# marking the wide frame probed, and naming arena_switch_inline's `enter`
# at -O3 (a function that switches arenas is not inlined); a plugin's
# stack arena probed (plugin_arena_switch --plugin --stack-arena: "frames
# probed on entry: 1"); and whether it refuses @arenaSwitch on aarch64
# (MLX-E9001) only where one is left (arena_switch_aarch64_dead, whose
# switches are in functions never called or after a return, builds
# there, and none of its frames is probed); arena_switch_refused refused
# with its messages (a negative address, a wrong number of arguments).
# Not covered here: the barrier's forwarding (no program shows it)
# and the plugin's unmapping (tests/run_threads.sh loads it in python3).
# Earlier compilers refused the builtins as unknown names (MLX-E3001).
switches_arenas() {
    local probe status name output works=1
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    for name in arena_switch_runtime cycles_pause_runtime stack_hole_runtime arena_switch_export_runtime; do
        status=0
        if "$1" --quiet "tests/threads/$name.mlx" -o "$probe/$name" > /dev/null 2>&1; then
            "$probe/$name" > /dev/null 2>&1 || status=$?
        else
            status=1
        fi
        [[ $status -eq 13 ]] || { works=0; break; }
    done
    if [[ $works == 1 ]]; then
        [[ "$(od -An -v -tx1 "$probe/cycles_pause_runtime" | tr -s ' \n' ' ')" == *" f3 90 "* ]] || works=0
        [[ "$(od -An -v -tx1 "$probe/stack_hole_runtime" | tr -s ' \n' ' ')" == *" 48 81 ec 00 10 00 00 48 83 0c 24 00 4c 39 dc 75 "* ]] || works=0
        output=$("$1" --quiet --report=frames tests/threads/stack_hole_runtime.mlx 2>&1) || works=0
        [[ "$output" == *":wide  probed on entry"* && "$output" == *"1 of them probed on entry"* ]] || works=0
        output=$("$1" --quiet -O3 --report=frames enter main tests/threads/arena_switch_inline.mlx 2>&1) || works=0
        [[ "$output" == *":enter"* ]] || works=0
        output=$("$1" --plugin --stack-arena tests/threads/plugin_arena_switch.mlx -o "$probe/plugin.so" 2>&1) || works=0
        [[ "$output" == *"frames probed on entry: 1"* ]] || works=0
        if "$1" --quiet --target=aarch64-linux tests/threads/builtins_aarch64_runtime.mlx -o "$probe/builtins_aarch64" > /dev/null 2>&1; then
            [[ "$(od -An -v -tx1 "$probe/builtins_aarch64" | tr -s ' \n' ' ')" == *" 3f 20 03 d5 "* ]] || works=0
        else
            works=0
        fi
        "$1" --quiet --target=aarch64-linux tests/threads/arena_switch_aarch64_dead.mlx -o "$probe/dead" > /dev/null 2>&1 || works=0
        output=$("$1" --quiet --report=frames tests/threads/arena_switch_aarch64_dead.mlx 2>&1) || works=0
        [[ "$output" == *"not probed: no @arenaSwitch is left"* ]] || works=0
        output=$("$1" --quiet tests/threads/arena_switch_refused.mlx -o "$probe/refused" 2>&1) && works=0
        [[ "$output" == *'`-1` does not fit in `usize`'* && "$output" == *"@arenaSwitch takes 2 arguments, not 1"* ]] || works=0
        output=$("$1" --quiet --target=aarch64-linux tests/threads/arena_switch_aarch64.mlx -o "$probe/refused" 2>&1) || true
        grep -q 'MLX-E9001: @arenaSwitch has no lowering on aarch64' <<< "$output" || works=0
    fi
    rm -rf -- "$probe"
    [[ $works == 1 ]]
}

# Whether $1 lowers `threadlocal` (Smart Threads step L2; spec
# atomics-tls.xml, <TLS>), each part of it: tests/186_threadlocal_runtime
# (two threads count in their own areas), tests/threads/
# threadlocal_main_runtime (each kind of initial value, the layout,
# @tlsImage(), one area per arena) and threadlocal_address_tail_runtime
# (an image that ends with an address word) exit 13 at -O2; in
# threadlocal_main_runtime's program `_start` maps the area (mov esi,
# 0x400010b8; memory_map's length the same for brixOS) and copies the
# image to r15 (mov rdi, r15; mov ecx, 0x10ab; rep movsb), a threadlocal
# is read at [r15 + 8], and the symbols __mlx_tls_image and __mlx_tls_size
# are named, the image's (readelf -sW) as long as the image, 4272 bytes,
# with no constant-table symbol over it (a compiler that leaves the image
# out of the symbol table's exception names it with 0 bytes); each
# refusal with its place and code (a threadlocal left in a plugin, a
# shared object, a freestanding program or on aarch64; one in a function,
# an exported one, the area's limit: MLX-E9001; an initial value from a
# call or a variable's address, and a global whose initial value is a
# threadlocal's address: MLX-E5001); and threadlocal_dead.mlx and
# threadlocal_dead_address.mlx (an address as the initial value), whose
# threadlocals are left in no code, built as a plugin. Earlier compilers
# refused every threadlocal (MLX-E9001: construct has no specified
# executable lowering).
lowers_threadlocals() {
    local probe status name output bytes symbols image_at image_size tables_at tables_size refusal options file expected works=1
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    for name in tests/186_threadlocal_runtime tests/threads/threadlocal_main_runtime tests/threads/threadlocal_address_tail_runtime; do
        status=0
        if "$1" --quiet -O2 "$name.mlx" -o "$probe/${name##*/}" > /dev/null 2>&1; then
            "$probe/${name##*/}" > /dev/null 2>&1 || status=$?
        else
            status=1
        fi
        [[ $status -eq 13 ]] || { works=0; break; }
    done
    if [[ $works == 1 ]]; then
        bytes=$(od -An -v -tx1 "$probe/threadlocal_main_runtime" | tr -s ' \n' ' ')
        [[ "$bytes" == *" be b8 10 00 40 "* && "$bytes" == *" 4c 89 ff b9 ab 10 00 00 f3 a4 "* ]] || works=0
        [[ "$bytes" =~ \ 4[9d]\ 8b\ [4-7][7f]\ 08\  ]] || works=0
        [[ "$bytes" == *" 00 5f 5f 6d 6c 78 5f 74 6c 73 5f 69 6d 61 67 65 00 "* && "$bytes" == *" 00 5f 5f 6d 6c 78 5f 74 6c 73 5f 73 69 7a 65 00 "* ]] || works=0
        if command -v readelf > /dev/null; then
            symbols=$(readelf -sW "$probe/threadlocal_main_runtime" 2> /dev/null || true)
            read -r image_at image_size <<< "$(awk '$8 == "__mlx_tls_image" { print $2, $3 }' <<< "$symbols")"
            read -r tables_at tables_size <<< "$(awk '$8 == "__mlx_constant_tables" { print $2, $3 }' <<< "$symbols")"
            [[ $image_size == 4272 ]] || works=0
            if [[ $works == 1 && -n $tables_at ]]; then
                (( 16#$tables_at + tables_size <= 16#$image_at || 16#$tables_at >= 16#$image_at + image_size )) || works=0
            fi
        fi
        if "$1" --quiet -O2 --target=x86_64-brixos tests/threads/threadlocal_main_runtime.mlx -o "$probe/brixos" > /dev/null 2>&1; then
            [[ "$(od -An -v -tx1 "$probe/brixos" | tr -s ' \n' ' ')" == *" b8 10 40 00 00 31 ff be b8 10 00 40 31 d2 0f 05 "* ]] || works=0
        else
            works=0
        fi
        for refusal in \
            "--plugin|threadlocal_plugin|:10:5: error: MLX-E9001: threadlocal has no lowering in a plugin" \
            "--shared|threadlocal_plugin|:10:5: error: MLX-E9001: threadlocal has no lowering in a shared object" \
            "--target=x86_64-freestanding|threadlocal_freestanding|:10:12: error: MLX-E9001: threadlocal has no lowering in a freestanding program" \
            "--target=aarch64-linux|threadlocal_freestanding|:10:12: error: MLX-E9001: threadlocal has no lowering on aarch64" \
            "-O0|threadlocal_local|:5:21: error: MLX-E9001: threadlocal declares a module-level variable" \
            "-O0|threadlocal_export|:5:24: error: MLX-E9001: a threadlocal cannot be export or extern" \
            "-O0|threadlocal_limit|:6:17: error: MLX-E9001: the program's threadlocals take more than 65536 bytes" \
            "-O0|threadlocal_runtime_init|:8:34: error: MLX-E5001: a threadlocal's initial value must be one the thread-local image holds" \
            "-O0|threadlocal_variable_address|:9:31: error: MLX-E5001: a threadlocal's initial value must be one the thread-local image holds" \
            "-O0|threadlocal_const|:6:13: error: MLX-E2001: threadlocal is followed by var" \
            "-O0|threadlocal_untyped|:7:17: error: MLX-E9001: a threadlocal of an untyped number needs its type written" \
            "-O0|threadlocal_global_address|:12:21: error: MLX-E5001: a global's initial value cannot be a threadlocal's address"; do
            IFS='|' read -r options file expected <<< "$refusal"
            output=$("$1" --quiet "$options" "tests/threads/$file.mlx" -o "$probe/refused" 2>&1) && works=0
            [[ "$output" == *"tests/threads/$file.mlx$expected"* ]] || works=0
        done
        "$1" --quiet --plugin tests/threads/threadlocal_dead.mlx -o "$probe/dead.so" > /dev/null 2>&1 || works=0
        "$1" --quiet --plugin tests/threads/threadlocal_dead_address.mlx -o "$probe/dead.so" > /dev/null 2>&1 || works=0
    fi
    rm -rf -- "$probe"
    [[ $works == 1 ]]
}

# Whether $1's `builtin` module has thread_locals (true where a
# threadlocal has a lowering): tests/threads/threadlocal_builtin.mlx builds
# as a plugin (its threadlocal pruned with the branch that is not taken)
# and exits 13 as a program (where it is kept). A compiler without it
# refuses the unknown name.
tells_thread_locals() {
    local probe status=0
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    if "$1" --quiet --plugin tests/threads/threadlocal_builtin.mlx -o "$probe/probe.so" > /dev/null 2>&1 \
        && "$1" --quiet -O2 tests/threads/threadlocal_builtin.mlx -o "$probe/probe" > /dev/null 2>&1; then
        "$probe/probe" > /dev/null 2>&1 || status=$?
    else
        status=1
    fi
    rm -rf -- "$probe"
    [[ $status -eq 13 ]]
}

# Whether $1 has the memory classes (Smart Threads step L3;
# spec/00-language/threads.xml): the class constructors as types,
# `@threadClass` and `@isSendable`, the sealed home, std.shared (std
# imports std/src/shared.mlx, which an earlier compiler does not read: it
# took `@sealed(` for a builtin it does not know), and the placement
# rules, of which one fixture stands for all. The programs exit 13;
# tests/run_classes.sh holds every fixture.
types_memory_classes() {
    local probe status name output works=1
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    for name in thread_class_runtime sealed_home_runtime shared_heap_runtime shared_atomic_runtime global_init_runtime; do
        status=0
        if "$1" --quiet -O2 "tests/threads/$name.mlx" -o "$probe/$name" > /dev/null 2>&1; then
            "$probe/$name" > /dev/null 2>&1 || status=$?
        else
            status=1
        fi
        [[ $status -eq 13 ]] || { works=0; break; }
    done
    if [[ $works == 1 ]]; then
        output=$("$1" --quiet tests/threads/e7011_shared_holds_local.mlx -o "$probe/refused" 2>&1) && works=0
        [[ "$output" == *"tests/threads/e7011_shared_holds_local.mlx:20:11: error: MLX-E7011: a \`@shared\` place holds a LOCAL address"* ]] || works=0
    fi
    # (The rules a generic function's body is held to by the lowering.)
    if [[ $works == 1 ]]; then
        output=$("$1" --quiet tests/threads/e7010_generic.mlx -o "$probe/refused" 2>&1) && works=0
        [[ "$output" == *"tests/threads/e7010_generic.mlx:14:10: error: MLX-E7010: an \`@immutable\` address does not become writable"* ]] || works=0
    fi
    rm -rf -- "$probe"
    [[ $works == 1 ]]
}

# Whether $1 follows the borrows (Smart Threads step L4;
# spec/00-language/ownership.xml, Borrows): the walk over a typed body,
# over a generic function's instance, and the rule of a call that keeps
# what it is given, each by one place it refuses; std.owned, a program
# whose borrows are all in order, and one whose generic instances take
# part exit 13. tests/run_borrows.sh holds every fixture.
follows_borrows() {
    local probe fixture place output works=1
    passes_tests "$1" threads/owned_box_runtime threads/borrow_binding_runtime threads/borrow_generic_runtime || return 1
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    for place in \
        "e6008_mutate_while_borrowed.mlx:30:14: error: MLX-E6008: \`list\` is changed while \`v\`" \
        "e6007_assign_borrow.mlx:22:10: error: MLX-E6007: a borrow of \`list\` cannot be assigned" \
        "e6007_borrow_escapes_call.mlx:36:11: error: MLX-E6007: a borrow of \`list\` cannot be kept by \`stash\`" \
        "e6008_module_value.mlx:16:11: error: MLX-E6008: \`cell\` is moved" \
        "e6007_return_byvalue_param.mlx:19:16: error: MLX-E6007: a borrow of \`box\` cannot be returned" \
        "e6008_operand_changed.mlx:44:19: error: MLX-E6008: \`list\` is changed by one operand" \
        "e6008_for_operand_changed.mlx:13:20: error: MLX-E6008: \`list\` is changed while a \`for\` goes over a view into it" \
        "e6008_plain_context.mlx:33:10: error: MLX-E6008: \`context\` is changed while \`view\`" \
        "e6002_container_of_owners.mlx:16:18: error: MLX-E6002: non-copyable value requires @move"; do
        fixture=${place%%:*}
        output=$("$1" --quiet "tests/threads/$fixture" -o "$probe/refused" 2>&1) && works=0
        [[ "$output" == *"tests/threads/$place"* ]] || works=0
        [[ $works == 1 ]] || break
    done
    rm -rf -- "$probe"
    [[ $works == 1 ]]
}

# Whether $1 reads blocks (Smart Threads step L5; spec/00-language/
# blocks.xml), which std.owned's List takes in `each`: a literal and a
# trailing block, the type parameters a call leaves out, a match of an open
# error union against several error sets, and each of the two codes by one
# place it refuses. tests/run_blocks.sh holds every fixture.
reads_blocks() {
    local probe fixture place output works=1
    passes_tests "$1" threads/block_trailing_runtime threads/block_infer_runtime threads/error_match_open_runtime threads/owned_list_each_runtime || return 1
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    for place in \
        "e4016_block_type.mlx:5:4: error: MLX-E4016: a block cannot be returned" \
        "e6009_block_moves_capture.mlx:15:17: error: MLX-E6009: \`b\` cannot be moved"; do
        fixture=${place%%:*}
        output=$("$1" --quiet "tests/threads/$fixture" -o "$probe/refused" 2>&1) && works=0
        [[ "$output" == *"tests/threads/$place"* ]] || works=0
        [[ $works == 1 ]] || break
    done
    rm -rf -- "$probe"
    [[ $works == 1 ]]
}

# Whether $1 compiles tasks (Smart Threads step L6a; spec/00-language/
# threads.xml, Tasks): the program that std.task is made of, a task's
# captures by the table, and the codes of what may not cross and of what
# its code reaches, each by one place. tests/run_tasks.sh holds every
# fixture.
runs_tasks() {
    local probe fixture place output works=1
    passes_tests "$1" threads/task_captures_runtime threads/task_owns_moved_capture_runtime threads/task_local_mutex_runtime threads/tagged_union_check_runtime threads/globals_never_written_runtime threads/read_through_address_runtime threads/task_generic_runtime || return 1
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    "$1" --quiet --target=x86_64-brixos tests/threads/task_allocates_runtime.mlx -o "$probe/allocates" > /dev/null 2>&1 || works=0
    rm -rf -- "$probe"
    [[ $works == 1 ]] || return 1
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    for place in \
        "e7006_capture_slice.mlx:15:37: error: MLX-E7006: \`name\` is a LOCAL" \
        "e6008_capture_inner_block.mlx:23:16: error: MLX-E6008: \`frozen\` is dropped while tasks spawned in this scope use it" \
        "e7006_view_with_scope.mlx:42:25: error: MLX-E7006: a view of \`frozen\` cannot be given to a function along with the scope" \
        "e6007_handle_escapes.mlx:7:29: error: MLX-E6007: a scope does not give back" \
        "e6002_regime.mlx:12:18: error: MLX-E6002: this program runs tasks" \
        "e7008_address_ways.mlx:36:35: error: MLX-E7008: task \`tests/threads/e7008_address_ways.mlx:36:task\` reaches global \`places\`, which holds the address of \`listed\`" \
        "e7008_shared_parts.mlx:23:21: error: MLX-E7008: task \`tests/threads/e7008_shared_parts.mlx:32:task\` reaches global \`slots\`" \
        "e7008_threadlocal_address.mlx:37:10: error: MLX-E7008: task \`tests/threads/e7008_threadlocal_address.mlx:65:task\` leaves an address in the threadlocal \`last\`" \
        "e7008_threadlocal_address.mlx:91:21: error: MLX-E7008: task \`tests/threads/e7008_threadlocal_address.mlx:85:task\` leaves an address in the threadlocal \`seat\`" \
        "e7008_threadlocal_address.mlx:95:33: error: MLX-E7008: task \`tests/threads/e7008_threadlocal_address.mlx:85:task\` leaves an address in the threadlocal \`last\`" \
        "e7008_written_through_address.mlx:56:34: error: MLX-E7008: task \`tests/threads/e7008_written_through_address.mlx:56:task\` reaches global \`pair\`" \
        "e7008_written_through_address.mlx:78:65: error: MLX-E7008: task \`tests/threads/e7008_written_through_address.mlx:78:task\` reaches global \`behind\`" \
        "e7008_written_through_address.mlx:79:38: error: MLX-E7008: task \`tests/threads/e7008_written_through_address.mlx:79:task\` reaches global \`whole\`" \
        "e7008_atomic_const_view.mlx:15:35: error: MLX-E7008: task \`tests/threads/e7008_atomic_const_view.mlx:15:task\` reaches global \`counted\`" \
        "e7008_hook_variable.mlx:11:29: error: MLX-E7008: task \`tests/threads/e7008_hook_variable.mlx:14:task\` reaches global \`count\`" \
        "e7012_foreign_call.mlx:10:45: error: MLX-E7012: task \`tests/threads/e7012_foreign_call.mlx:15:task\` reaches the extern \`abs\`" \
        "e7015_turn_in_scope.mlx:21:19: error: MLX-E7015: \`std.turns.turn\` releases this thread's arena"; do
        fixture=${place%%:*}
        output=$("$1" --quiet "tests/threads/$fixture" -o "$probe/refused" 2>&1) && works=0
        [[ "$output" == *"tests/threads/$place"* ]] || works=0
        [[ $works == 1 ]] || break
    done
    rm -rf -- "$probe"
    [[ $works == 1 ]]
}

# Whether $1 compiles Safe Threads (Smart Threads step L6b; spec/00-
# language/threads.xml, Threads): what a thread takes with it, and the
# codes of what it reaches, each by one place. tests/run_tasks.sh holds
# every fixture.
runs_safe_threads() {
    local probe fixture place output works=1
    passes_tests "$1" threads/thread_captures_runtime threads/thread_allocates_runtime threads/turn_beside_threads_runtime threads/callbacks_beside_threads_runtime || return 1
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    for place in \
        "e7006_thread_handle.mlx:10:78: error: MLX-E7006: \`one\` holds a LOCAL address" \
        "e7008_drop_entry.mlx:13:46: error: MLX-E7008: thread \`tests/threads/e7008_drop_entry.mlx:20:thread\` reaches global \`dropped\`" \
        "e7012_thread_foreign.mlx:28:24: error: MLX-E7012: thread \`tests/threads/e7012_thread_foreign.mlx:27:thread\` reaches the extern \`rand\`"; do
        fixture=${place%%:*}
        output=$("$1" --quiet "tests/threads/$fixture" -o "$probe/refused" 2>&1) && works=0
        [[ "$output" == *"tests/threads/$place"* ]] || works=0
    done
    rm -rf "$probe"
    [[ $works == 1 ]]
}

# Whether $1 refuses what may stop a program for good (Smart Threads step
# L8; spec/00-language/threads.xml, Deadlocks): a wait under a guard, a
# lock against the levels, a task's wait for another, through an `extern`
# that the program exports itself as well; and lets a guard that ended be.
# tests/run_tasks.sh holds every fixture.
refuses_deadlocks() {
    local probe fixture place output works=1
    passes_tests "$1" threads/mutex_early_unlock_runtime || return 1
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    for place in \
        "e7016_drop_under_guard.mlx:21:11: error: MLX-E7016: \`deinit\` of \`waits\` waits for another thread" \
        "e7017_bounded_under_leaf.mlx:18:30: error: MLX-E7017: locking level 9" \
        "e7018_mark_hides_wait.mlx:14:10: error: MLX-E7018: \`bounded\` is declared" \
        "e7016_extern_export.mlx:19:15: error: MLX-E7016: \`wait\` waits for another thread"; do
        fixture=${place%%:*}
        output=$("$1" --quiet "tests/threads/$fixture" -o "$probe/refused" 2>&1) && works=0
        [[ "$output" == *"tests/threads/$place"* ]] || works=0
        [[ $works == 1 ]] || break
    done
    rm -rf -- "$probe"
    [[ $works == 1 ]]
}

# Whether $1 comes to an end over `()` where a value stands (tests/support/
# literal_values_invalid/empty_tuple.mlx, which it refuses); older ones
# counted its elements for ever.
reads_empty_tuples() {
    local output
    output=$(timeout 20 "$1" --quiet tests/support/literal_values_invalid/empty_tuple.mlx -o /dev/null 2>&1) && return 1
    [[ "$output" == *"empty_tuple.mlx:9:17: error: MLX-E4001: expected \`u8\`, found \`()\`"* ]]
}

# Whether $1 gives a task a view into an owner of its parent's and holds the
# owner still for it (Smart Threads step L12a; spec/00-language/threads.xml,
# Views): sixteen tasks that read one list, and a list changed while a task
# has a view of it, refused.
captures_views() {
    local output
    passes_tests "$1" threads/task_reads_list_runtime || return 1
    output=$("$1" --quiet tests/threads/e6008_capture_view.mlx 2>&1) && return 1
    [[ "$output" == *"tests/threads/e6008_capture_view.mlx:36:14: error: MLX-E6008: \`list\` is changed while tasks spawned in this scope use it"* ]]
}

# Whether $1 refuses a returned address that leads into the function's own
# frame (MLX-E6011; spec/00-language/ownership.xml, Frames), and copies a
# struct a `for` gives out of the frame when a tuple or an error union
# takes it back (tests/985_returned_addresses_runtime.mlx exits 13).
keeps_the_frame() {
    local output
    passes_tests "$1" 985_returned_addresses_runtime || return 1
    output=$("$1" --quiet tests/threads/e6011_frame_returned.mlx 2>&1) && return 1
    [[ "$output" == *"tests/threads/e6011_frame_returned.mlx:15:5: error: MLX-E6011: what is returned leads to \`x\`"* ]]
}

# Whether the programs $1 builds of tests/NAME.mlx, for each NAME after
# it, all exit 13: the probes of the lowering's faults below, each a test
# that a compiler with the fault refuses or runs wrong.
passes_tests() {
    local compiler=$1 probe name status ok=0
    shift
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    for name in "$@"; do
        status=0
        if "$compiler" --quiet "tests/$name.mlx" -o "$probe/${name##*/}" > /dev/null 2>&1; then
            "$probe/${name##*/}" > /dev/null 2>&1 || status=$?
        else
            status=1
        fi
        if [[ $status -ne 13 ]]; then ok=1; break; fi
    done
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 reads the words of a value out of the bytes `@bitCast` is
# given, and stores them where it makes bytes (tests/threads/
# bitcast_words_runtime.mlx exits 13); older compilers gave the bytes'
# ADDRESS for a float, a bool, an enum, a function, an address, a slice, an
# optional and a wide integer, and with it what std moves out of memory
# (std/src/owned/block.mlx, moveOut: a channel's item, a mutex's value).
casts_bytes_to_words() {
    passes_tests "$1" threads/bitcast_words_runtime
}

# Whether $1 lowers @intFromEnum as a number of the enum's tag type, as
# sema types it (tests/548_int_from_enum_signed_runtime.mlx exits 13);
# older compilers lowered it as a usize, so an enum(i8)'s -2 compared
# greater than 0.
lowers_enum_tags_at_their_type() {
    passes_tests "$1" 548_int_from_enum_signed_runtime
}

# Whether $1 types a loop used as a value where its breaks are and checks
# it as a loop (tests/549_break_value_body_local_runtime.mlx and
# tests/554_loop_value_two_words_runtime.mlx exit 13, and
# tests/support/loop_value_invalid/unknown_name.mlx is refused for its
# unknown name); older compilers refused a break naming a local of the
# body, kept one word of a value of two (a ?u32 of 0 read as null) and
# compiled a body they never checked.
types_loop_values() {
    passes_tests "$1" 549_break_value_body_local_runtime 554_loop_value_two_words_runtime || return 1
    local probe output="" ok=1
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    if ! output=$("$1" --quiet tests/support/loop_value_invalid/unknown_name.mlx -o "$probe/refused" 2>&1); then
        [[ "$output" == *'MLX-E3001: unknown name `missing`'* ]] && ok=0
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether the struct, union, array or tuple a `return` or a `break` of
# $1's programs gives is what it was before the defers on the way out ran
# (tests/550_return_before_defers_runtime.mlx and
# tests/555_return_tuple_before_defers_runtime.mlx exit 13); older
# compilers read it after them: `defer p.x = 50` then `return p` gave 50.
returns_values_before_defers() {
    passes_tests "$1" 550_return_before_defers_runtime 555_return_tuple_before_defers_runtime
}

# Whether $1 lowers an aggregate's constant that names the aggregate's
# other constants, and a module's optional constant as that optional,
# null or not (tests/551_namespace_constant_siblings_runtime.mlx and
# tests/552_optional_constants_runtime.mlx exit 13); older compilers left
# an unresolved backend symbol (MLX-E3004) for both, and a ?u32 constant
# of 0 without its tag, so it read as null.
lowers_constants_naming_constants() {
    passes_tests "$1" 551_namespace_constant_siblings_runtime 552_optional_constants_runtime
}

# Whether $1 reads and writes an integer whose size is not a whole number
# of words as its own bytes: 3, 5, 6 or 7 of them, or the top word's part
# of an i72 or a u96 (tests/553_odd_width_integer_memory_runtime.mlx and
# tests/556_wide_odd_size_memory_runtime.mlx exit 13); older compilers
# loaded and stored the whole word around it, over the next field or
# element.
stores_integers_at_their_size() {
    passes_tests "$1" 553_odd_width_integer_memory_runtime 556_wide_odd_size_memory_runtime
}

# Whether $1 has the warning channel and the ownership rules (Smart
# Threads L0, spec/00-language/ownership.xml): tests/threads/
# warning_channel.mlx compiles with exit status 0, its two MLX-W6002
# warnings and the line that counts them, and its program exits 13;
# `--report=ownership` lists a warning with its function; and
# tests/threads/drop_once_runtime.mlx exits 13 (an explicit `x.deinit()`
# is a move of `x`: older compilers ran the automatic drop after it, a
# second `deinit` of the one value, and said nothing of the copies), and
# tests/threads/move_first_met_runtime.mlx is compiled and exits 13 (the
# first compiler with the rules refused a `@move` of a binding first met
# in a loop's body that it read twice).
warns_of_ownership() {
    local probe output="" report="" status=0
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    if output=$("$1" --quiet tests/threads/warning_channel.mlx -o "$probe/warned" 2>&1) \
        && [[ "$output" == *"warning_channel.mlx:21:18: warning: MLX-W6002: "* && "$output" == *"warnings: 2 (W6002: 2)" ]] \
        && report=$("$1" --quiet --report=ownership tests/threads/warning_channel.mlx 2> /dev/null) \
        && [[ "$report" == *"W6002 copy tests/threads/warning_channel.mlx:21:18 twice"* ]] \
        && "$1" --quiet tests/threads/drop_once_runtime.mlx -o "$probe/dropped" > /dev/null 2>&1 \
        && "$1" --quiet tests/threads/move_first_met_runtime.mlx -o "$probe/met" > /dev/null 2>&1; then
        "$probe/warned" > /dev/null 2>&1 || status=$?
        if [[ $status -eq 13 ]]; then
            status=0
            "$probe/dropped" > /dev/null 2>&1 || status=$?
        fi
        if [[ $status -eq 13 ]]; then
            status=0
            "$probe/met" > /dev/null 2>&1 || status=$?
        fi
    else
        status=1
    fi
    rm -rf -- "$probe"
    [[ $status -eq 13 ]]
}

# Whether $1 keeps the raw boundary (Smart Threads step L1; spec
# unsafe.xml, RawBoundary): tests/threads/unsafe_fn_runtime.mlx, which
# declares `unsafe fn`s, holds one in a field of type `unsafe fn(...) ->
# R` and declares `blocking(K) fn`s, exits 13, and `--report=raw-boundary`
# names the calls of an `unsafe fn` outside unsafe in
# tests/threads/e7004_unsafe_fn_call.mlx, and `--report=raw-wrappers`
# reads std/src/turns.mlx, which is no program, names its `fillWord` as
# a function of table T2 and ends with its counts
# (tests/run_raw_boundary.sh reads both reports). Earlier compilers
# refused `unsafe fn` and `blocking(K) fn` (MLX-E2001) and knew neither
# report; the first with the audit wanted a `main` for it.
keeps_the_raw_boundary() {
    local probe status=0 ok=0 report
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    if "$1" --quiet tests/threads/unsafe_fn_runtime.mlx -o "$probe/run" > /dev/null 2>&1; then
        "$probe/run" > /dev/null 2>&1 || status=$?
    else
        status=1
    fi
    [[ $status -eq 13 ]] || ok=1
    if [[ $ok -eq 0 ]]; then
        report=$("$1" --quiet --report=raw-boundary tests/threads/e7004_unsafe_fn_call.mlx 2> /dev/null) || ok=1
        grep -q '^E7004 unsafe-fn-call tests/threads/e7004_unsafe_fn_call.mlx:' <<< "$report" || ok=1
    fi
    if [[ $ok -eq 0 ]]; then
        report=$("$1" --quiet --report=raw-wrappers std/src/turns.mlx 2> /dev/null) || ok=1
        [[ "$(tail -1 <<< "$report")" == "raw wrappers: "* ]] || ok=1
        grep -q ':fillWord parameter 1 -> .* (table T2)$' <<< "$report" || ok=1
    fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 writes the table of a program's block literals (.mlx_tasks,
# compiler/selfhost/object/task_table.mlx), and takes the calls std's
# locks tell the Thread Inspector with as calls that keep no borrow
# (sema/thread_table.mlx, handsBack: std/src/sync/watched.mlx); earlier
# compilers refuse a program that locks a typed lock (MLX-E6007).
tells_of_block_literals() {
    local probe ok=1
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    if "$1" --quiet tests/threads/task_local_mutex_runtime.mlx -o "$probe/run" > /dev/null 2>&1 && grep -q MLXTASKS "$probe/run"; then ok=0; fi
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 forwards a load to a load of its own register class only
# (tests/559_loads_by_class_runtime.mlx exits 13); older compilers made
# one value of a float and an integer read from the same bytes one after
# the other (an extern union's f64 and u64), and a call passed both from
# the first one's register.
forwards_loads_by_class() {
    passes_tests "$1" 559_loads_by_class_runtime
}

# Whether $1 holds the raw boundary in every compile (Smart Threads step
# L1 after gate G1's wrapping; spec unsafe.xml, RawBoundary): it refuses
# tests/threads/e7004_raw_system_call.mlx, with MLX-E7004 at the call of
# an extern("syscall") function outside unsafe and a `help:` line that
# says what to write, and compiles it with --raw-boundary=count. Earlier
# compilers counted by default and refused only with
# --raw-boundary=enforce, and said MLX-W7006 of such a call.
refuses_raw_places() {
    local probe output ok=0
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    if output=$("$1" --quiet tests/threads/e7004_raw_system_call.mlx -o "$probe/refused" 2>&1); then
        ok=1
    else
        grep -q 'error: MLX-E7004: `rawWrite` is an extern("syscall") function' <<< "$output" || ok=1
        grep -q 'help: write `unsafe { rawWrite(...) }`' <<< "$output" || ok=1
    fi
    "$1" --quiet --raw-boundary=count tests/threads/e7004_raw_system_call.mlx -o "$probe/counted" > /dev/null 2>&1 || ok=1
    # (A generic body is read for the boundary after its lowering, which
    # says what else is wrong in it.)
    output=$("$1" --quiet tests/support/array_lengths_invalid/generic_field_unknown.mlx -o "$probe/refused" 2>&1) && ok=1
    grep -q 'error: MLX-E4001: `P` has no field `nope`' <<< "$output" || ok=1
    rm -rf -- "$probe"
    return $ok
}

# An argument for a parameter written over a generic function's comptime
# parameters fits the type the call's instance gives it (an integer is no
# `*u8`, an `unsafe fn` no `fn`): earlier compilers took it as it was. And
# table T2 has std.os.brix's threadCreate, threadCreateOnArena and launch,
# whose records hold addresses as integers, mapNodeAt, which maps over
# what is at an address, and the functions that give the runtime a hook.
# (A compiler without mapNodeAt's row also refuses a right program that
# has just so many symbols: its store of them moved when it grew,
# tests/150_selfhost_symbols_runtime.mlx.)
fits_generic_arguments() {
    local probe output ok=0
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    if output=$("$1" --quiet tests/threads/e4001_generic_argument.mlx -o "$probe/refused" 2>&1); then
        ok=1
    else
        grep -q 'error: MLX-E4001: expected `\*u8`, found `usize`' <<< "$output" || ok=1
        grep -q 'error: MLX-E7004: an `unsafe fn` is not a `fn`' <<< "$output" || ok=1
    fi
    "$1" --quiet tests/threads/generic_argument_runtime.mlx -o "$probe/fits" > /dev/null 2>&1 || ok=1
    output=$("$1" --quiet tests/threads/e7004_table_os.mlx -o "$probe/refused" 2>&1) && ok=1
    grep -q 'error: MLX-E7004: `std.os.brix.threadCreate` takes addresses as a record' <<< "$output" || ok=1
    grep -q 'error: MLX-E7004: `std.os.brix.mapNodeAt`' <<< "$output" || ok=1
    output=$("$1" --quiet tests/threads/e7004_runtime_hooks.mlx -o "$probe/refused" 2>&1) && ok=1
    grep -q 'error: MLX-E7004: `std.turns.keepWith` is given a function the runtime calls' <<< "$output" || ok=1
    grep -q 'error: MLX-E7004: `std.live.describeWith` is given a function the runtime calls' <<< "$output" || ok=1
    grep -q 'error: MLX-E7004: `host.onInterrupted` is given a function the runtime calls' <<< "$output" || ok=1
    rm -rf -- "$probe"
    return $ok
}

# Whether $1 has inline assembly (spec/00-language/asm.xml): operands of
# every class and kind, a text that takes the arena's registers under
# signals, narrow results and flags, and a register a text writes and
# does not name refused at its line (MLX-E8012).
assembles_texts() {
    local output
    passes_tests "$1" 900_asm_operands_runtime 909_asm_arena_signal_runtime 918_asm_narrow_results_runtime || return 1
    output=$("$1" --quiet tests/asm/effects.mlx -o /dev/null 2>&1) && return 1
    grep -q 'tests/asm/effects.mlx:8:32: error: MLX-E8012: `mul` writes rdx' <<< "$output"
}

# Whether a program of $1 ends when main returns, with main's result,
# while a thread of it still sleeps (earlier compilers left by Linux's
# exit, which ends the one thread).
ends_with_main() {
    local probe status=0
    probe=$(mktemp -d mlx-out/probe.XXXXXX)
    if "$1" --quiet tests/threads/main_ends_program.mlx -o "$probe/probe" > /dev/null 2>&1; then
        timeout 20 "$probe/probe" > /dev/null 2>&1 || status=$?
    fi
    rm -rf -- "$probe"
    [[ $status -eq 13 ]]
}

# The probes with what each one stands for.
probes=(
    "writes_shared_objects|--shared objects"
    "writes_symbol_tables|symbol tables"
    "accepts_discards|\`_ = value\`"
    "keeps_slice_lengths|slice lengths kept on assignment"
    "orders_import_cycles|import cycles broken in order"
    "has_large_arena|the 1 GiB arena"
    "keeps_match_widths|match values stored at their width"
    "extends_signed_results|signed results sign-extended"
    "extends_signed_wrapping|signed wrapping arithmetic sign-extended"
    "writes_symbol_versions|symbol versions"
    "resolves_named_array_lengths|array lengths from named constants"
    "exports_data|data symbols for export const"
    "lowers_atomics|the atomic builtins"
    "lowers_globals|module-level var globals"
    "builds_freestanding_plugins|plugins without libc on stack arenas"
    "lowers_thread_builtins|the thread builtins"
    "builds_mlxlibc|what mlxlibc needs (@frameAddress, signed loads through pointers, array initializers of module vars, --entry and --init)"
    "decodes_escapes|\\xHH escapes"
    "stores_through_slice_addresses|slices stored through their address keeping their length"
    "returns_wide_tuples|tuples of more than three words"
    "steps_many_pointers|array pointers as many-item pointers, p + n"
    "reads_slice_pointers|a slice's .pointer"
    "folds_float_literals|arithmetic on float literals"
    "returns_wide_error_payloads|error union payloads of several words"
    "rounds_floats|@floor, @ceil and @trunc"
    "reports_unknown_names|unknown names reported (MLX-E3001)"
    "has_unsafe_expressions|unsafe { expression }"
    "enforces_unsafe|pointer casts outside unsafe rejected (MLX-E7004)"
    "keeps_aggregates_in_frame|aggregates that stay in their function kept in the frame"
    "returns_into_caller_storage|struct, union and array results in storage the caller provides"
    "tests_equality_chains|conditions as jumps, equality chains as bit masks"
    "explains_call_mistakes|calls with the wrong argument count named (MLX-E4001)"
    "calls_methods_on_pointers|methods called on pointers and on addressable values"
    "checks_literal_ranges|integers checked against their type, mismatches named (MLX-E4001)"
    "explains_silent_failures|failing defers, stray breaks and module declarations said at their place"
    "keeps_locals_in_registers|locals kept in callee-saved registers"
    "mixes_platform_integers|usize and u64 taking each other"
    "keeps_values_out_of_the_frame|constants and register loads kept out of the frame"
    "promotes_single_stores|locals stored once read as their value"
    "names_aggregates_in_their_bodies|a struct named inside its own body"
    "resolves_recursive_types|types naming each other through pointers"
    "holds_large_programs|an arena with room for the largest programs"
    "writes_depfiles|--depfile"
    "runs_build|the build command (mlx build)"
    "inlines_with_own_names|inlined functions reading their own module's variables, not the caller's locals"
    "says_its_version|its version (mlx4 --version)"
    "builds_freestanding_kernels|kernels (--target=x86_64-freestanding)"
    "resolves_aggregate_constant_lengths|a struct's constants as its array fields' lengths"
    "lets_locals_shadow_members|locals shadowing their struct's members and module declarations"
    "names_unresolved_symbols|the unresolved backend symbol named (MLX-E3004)"
    "resolves_local_module_aliases|a module's declarations through a local bound to it"
    "lays_out_packed_structs|packed structs laid out in bits"
    "negates_floats_by_sign|floats negated by their sign bit (-0.0)"
    "parses_function_types_in_builtins|function types as a builtin's type argument"
    "atomics_take_optional_pointers|atomics on optional pointers"
    "initializes_globals_with_addresses|module-level vars initialized with floats and addresses"
    "types_functions_named_ahead|a function named in an initializer above its declaration"
    "ends_functions_with_endless_loops|a function ending with a while true no break ends"
    "resolves_types_across_import_rings|records of modules that import one another naming one another"
    "leaves_brixos_by_process_exit|a linked brixOS program leaving by process_exit"
    "maps_brixos_arena_natively|a brixOS program's value arena from memory_map"
    "maps_brixos_plugin_arenas_natively|a brixOS plugin's export arenas from memory_map and memory_unmap"
    "spares_needless_plugin_arenas|a plugin's export without an arena it does not need"
    "reads_constant_tables_from_static_data|module-level const tables read from static data"
    "aligns_functions|functions at multiples of 16"
    "types_slices_of_constants|slices of constants and of by-value parameters as []const T"
    "passes_float_comparisons_as_values|comparisons of floats passed as bools"
    "takes_addresses_of_constants|the address of a module-level constant"
    "writes_places_through_try|places with a try among their parts as writable as without"
    "nests_function_types|function types with function types among their parameters"
    "ends_statements_after_postfix|a statement ended by a line's last .* or .?"
    "addresses_constants|the address of a module-level constant"
    "shifts_powers_of_two|divisions and products by a constant power of two as shifts and masks"
    "reads_constant_tables_with_addresses|const tables of strings, functions and slices of other tables read from one read-only image"
    "traps_narrow_overflow|checked arithmetic on i8 to i32 and u8 to u32 trapping at the type's bounds"
    "traps_wide_overflow|checked arithmetic on 64-bit integers trapping on overflow with no option (--wide-overflow=trap the default)"
    "tags_optional_zeros|optionals holding zero apart from null (a ?f64 holding 0.0 tagged)"
    "keeps_zero_data_out_of_files|globals that start zero in a .bss, out of the program's file"
    "resolves_local_constant_lengths|array lengths from a function's own constants, a length not known at compile time refused (MLX-E5001)"
    "works_out_typed_values|compile-time values at their type's width where the code is generated, a wrong one refused (MLX-E4001)"
    "works_out_exact_values|compile-time values exact in kind and width (enums, u128, every operator), a literal of 2^64 or more refused"
    "prunes_known_conditions|every condition known at compile time decides what is generated (match, if over a function's constant, && and ||, loops)"
    "initializes_wide_globals|globals wider than 64 bits at their width (negative values, values computed at the start)"
    "switches_arenas|@arena, @arenaSwitch, @pause and @cycles, the frame probe (a plugin's stack arena too) and --report=frames, no export inlined beside a switch, no function that switches inlined (@arenaSwitch refused on aarch64 where one is left, MLX-E9001)"
    "calls_program_ends|the program's start calling mlxProgramEnds after main (std.live's end of a watched program)"
    "resolves_aliased_generic_fields|a record's field of a generic container named through an alias (no store a loop's back edge reads left out)"
    "lowers_threadlocals|threadlocal: each thread's area at its arena's end ([r15 + offset]), the main thread's mapped and started from the image in _start, __mlx_tls_image and __mlx_tls_size, @tlsImage(), refused where no area is (MLX-E9001), for an initial value the image cannot hold (MLX-E5001), after threadlocal other than var (MLX-E2001) and for an untyped number (MLX-E9001)"
    "tells_thread_locals|builtin.thread_locals (whether a threadlocal has a lowering where the program is built)"
    "types_memory_classes|the memory classes: @immutable, @shared, @owned, @local and @sealed as types, @threadClass, std.shared, @shared places through their addresses, a module-level var through init (MLX-E7011, MLX-E7010)"
    "follows_borrows|the borrows: a view into a class-qualified value kept where it is declared (MLX-E6007), the value standing still while one is in use (MLX-E6008), under a \`for\` that goes over it, between the operands of one expression, through a plain value that holds its address, in generic instances too; containers of owners moved and not copied; and std.owned"
    "reads_blocks|blocks: \`@Block(fn(A...) -> R)\`, \`|x| { ... }\` as an argument and after a call, the type parameters a call leaves out (MLX-E4016, MLX-E6009), errors of any set in \`!T\`, and std.owned.List.each"
    "runs_tasks|tasks: the bodies of std.task's scopes, tasks and loops, their captures by copy, by move and by reference (MLX-E7006, MLX-E6009, MLX-E6008, MLX-E6007), the views given to a function along with a scope, std.task called in a generic type's methods, what a task's code reaches (MLX-E7008 through whatever holds an address, MLX-E7012, MLX-E7015), and the tag of a union looked at in a program with tasks"
    "runs_safe_threads|Safe Threads: the body of Scope.thread, its captures by copy and by move, its own turns (std.thread.Turns), a function that gives back its handle, and what a thread's code reaches as errors (MLX-E7008, MLX-E7012)"
    "reads_empty_tuples|\`()\` where a value stands"
    "refuses_deadlocks|the deadlock rules: a wait under a guard (MLX-E7016), a lock against the levels (MLX-E7017), a task's wait for another task or thread (MLX-E7018)"
    "captures_views|a view into an owner (\`list.items()\`, \`box.get()\`) captured by a task, the owner standing still until the scope ends (MLX-E6008, MLX-E7006)"
    "keeps_the_frame|a returned address that leads into the function's own frame refused (MLX-E6011), and a struct a \`for\` gives copied out of it"
    "tells_of_block_literals|the table of a program's block literals (.mlx_tasks), and table T1's rows for what std's locks tell the Thread Inspector"
    "casts_bytes_to_words|@bitCast between bytes in memory and a float, a bool, an enum, an address, an optional or a wide integer (the value, not the bytes' address)"
    "lowers_enum_tags_at_their_type|@intFromEnum lowered as a number of the enum's tag type (an enum(i8)'s -2 below 0)"
    "types_loop_values|a loop used as a value typed where its breaks are (a local of its body, two words, a ?struct) and checked as a loop"
    "returns_values_before_defers|a struct, array or tuple given by return or break as it was before the defers ran"
    "lowers_constants_naming_constants|an aggregate's constants naming its other constants, and a module's optional constants, null or not"
    "stores_integers_at_their_size|integers of 3, 5, 6 or 7 bytes, and the top word of an i72 or a u96, read and written as their bytes"
    "warns_of_ownership|warnings that do not refuse a program (MLX-W6002 for the ownership rules, counted in one line, --report=ownership), an explicit deinit on a whole local as its move, a binding first met at its @move in a loop read twice"
    "keeps_the_raw_boundary|the raw boundary: \`unsafe fn\` and its type, \`blocking(K) fn\`, tables T2 and T3, --report=raw-boundary and --report=raw-wrappers"
    "forwards_loads_by_class|a float and an integer read from the same bytes (an extern union's members) as two values, each in a register of its class"
    "refuses_raw_places|the raw boundary held in every compile: MLX-E7004 with what to write at each place outside unsafe, a call of an extern(\"syscall\") function among them; --raw-boundary=count for code written before; a generic body's other errors said as before"
    "fits_generic_arguments|an argument checked against the type a generic call's instance gives its parameter (MLX-E4001, MLX-E7004 for an \`unsafe fn\` given as a \`fn\`); table T2's std.os.brix threadCreate, threadCreateOnArena, launch and mapNodeAt, and the setters of the runtime's hooks; a symbol store that does not move"
    "assembles_texts|inline assembly: @asm (MLX-E8010 to MLX-E8013)"
    "ends_with_main|the program ending when main returns, whatever threads it still has (exit_group)"
)

# What compiler $1 lacks, one feature per line (nothing when it has all).
missing_features() {
    local compiler=$1 entry probe what
    for entry in "${probes[@]}"; do
        probe=${entry%%|*}
        what=${entry#*|}
        "$probe" "$compiler" || echo "$what"
    done
}

# Builds the compiler from the current sources with $1 into $2, saying $3.
build_stage() {
    echo "  $3" >&2
    "$1" --quiet compiler/selfhost/main.mlx -o "$2"
}

# The compiler rebuilt from the current sources by $1 in two stages (it
# builds the new compiler, which builds itself), installed as the canonical
# one when it has every feature. Fails with the old compiler untouched when
# a stage fails or the result still lacks something.
rebuild_with() {
    local seed=$1
    local next=$canonical.next fixed=$canonical.fixed
    rm -f "$next" "$fixed"
    # The version the compiler says (mlx4 --version): VERSION and the git
    # history now, written by mlx-build-number built by the seed.
    tools/version_module.sh "$seed" >&2 || true
    if ! build_stage "$seed" "$next" "stage 1 of 2: $seed builds the compiler from the current sources"; then
        echo "ensure_compiler.sh: $seed cannot build the current compiler sources" >&2
        rm -f "$next"
        return 1
    fi
    if ! build_stage "$next" "$fixed" "stage 2 of 2: the new compiler builds itself"; then
        echo "ensure_compiler.sh: the compiler $seed built cannot build the sources again" >&2
        rm -f "$next" "$fixed"
        return 1
    fi
    # A seed with a bug the new sources fixed builds a stage-1 compiler that
    # still behaves the old way in that spot (a cast it got wrong, say), so
    # stage 2 can differ from what stage 2 builds in turn. Up to two more
    # stages then reach the fixed point: the compiler that builds itself
    # byte for byte.
    local again=$canonical.again extra
    for extra in 3 4; do
        if ! build_stage "$fixed" "$again" "stage $extra: the compiler builds itself again, for its fixed point"; then
            rm -f "$again"
            break
        fi
        if cmp -s "$fixed" "$again"; then
            rm -f "$again"
            break
        fi
        mv "$again" "$fixed"
    done
    local still
    still=$(missing_features "$fixed")
    if [[ -n "$still" ]]; then
        echo "ensure_compiler.sh: the compiler rebuilt by $seed still lacks:" >&2
        sed 's/^/    /' <<< "$still" >&2
        rm -f "$next" "$fixed"
        return 1
    fi
    # The compiler it replaces stays as $canonical.previous: the
    # compiler's sources must stay what it builds (tools/check_bootstrap.sh).
    if [[ -x $canonical && "$seed" == "$canonical" ]]; then cp -f "$canonical" "$canonical.previous"; fi
    mv "$fixed" "$canonical"
    rm -f "$next"
    return 0
}

# The bootstrap compiler zig-out/bin/mlx1: zig builds mlx0 from
# compiler/bootstrap, mlx0 builds the self-hosted compiler (what
# build.mlx's bootstrap group does too). It is built when missing, and
# with "fresh" also when there is one: that one may be months older than
# the sources and not know their syntax. mlx0 is built again only when a
# source of its own is newer (without zig the one there is used as it
# is). The path on stdout, or failure, which leaves an older mlx1 there.
bootstrap_seed() {
    if [[ "${1:-}" == fresh || ! -x zig-out/bin/mlx1 ]]; then
        local sources=missing
        if [[ -x zig-out/bin/mlx0 ]]; then
            sources=$(find compiler/bootstrap -name '*.zig' -newer zig-out/bin/mlx0 | to_end head -n 1)
        fi
        if [[ -n "$sources" ]]; then
            if command -v zig > /dev/null; then
                echo "building the stage-0 compiler zig-out/bin/mlx0 with zig" >&2
                mkdir -p zig-out/bin
                zig build-exe compiler/bootstrap/main.zig --name mlx0 -femit-bin=zig-out/bin/mlx0 >&2 || return 1
            elif [[ ! -x zig-out/bin/mlx0 ]]; then
                echo "ensure_compiler.sh: no bootstrap compiler that builds these sources (zig-out/bin/mlx1), no zig-out/bin/mlx0 and no zig to build one" >&2
                return 1
            fi
        fi
        echo "building the bootstrap compiler zig-out/bin/mlx1 with mlx0" >&2
        tools/version_module.sh >&2 || return 1
        if ! zig-out/bin/mlx0 compiler/selfhost/main.mlx -o zig-out/bin/mlx1.next >&2; then
            rm -f zig-out/bin/mlx1.next
            return 1
        fi
        mv zig-out/bin/mlx1.next zig-out/bin/mlx1
    fi
    echo zig-out/bin/mlx1
}

# The canonical compiler built from the bootstrap compiler: from the mlx1
# that is there, and when that one cannot (it is older than what the
# sources use), from one built anew.
rebuild_from_bootstrap() {
    local seed had=no
    if [[ -x zig-out/bin/mlx1 ]]; then had=yes; fi
    seed=$(bootstrap_seed) || return 1
    echo "building the canonical compiler $canonical from $seed" >&2
    if rebuild_with "$seed"; then return 0; fi
    if [[ $had == no ]]; then return 1; fi
    echo "$seed is older than the sources: building it anew" >&2
    seed=$(bootstrap_seed fresh) || return 1
    echo "building the canonical compiler $canonical from $seed" >&2
    rebuild_with "$seed"
}

if [[ ! -x $canonical ]]; then
    rebuild_from_bootstrap || exit 1
else
    missing=$(missing_features "$canonical")
    if [[ -n "$missing" ]]; then
        echo "rebuilding $canonical from the current compiler sources: it lacks $(awk 'NR > 1 { printf ", " } { printf "%s", $0 }' <<< "$missing")" >&2
        if ! rebuild_with "$canonical"; then
            echo "rebuilding $canonical from the bootstrap compiler instead" >&2
            rebuild_from_bootstrap || { echo "ensure_compiler.sh: $canonical stays as it is; the bootstrap compiler needs zig (./mlx build bootstrap)" >&2; exit 1; }
        fi
    fi
fi
echo "$canonical"
