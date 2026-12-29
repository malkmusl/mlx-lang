#!/usr/bin/env bash
# The compiler's part of Smart Threads steps C0 and L2 (docs/internals/
# threads/SMART-THREADS.md, steps 3 and 9; spec/00-language/
# atomics-tls.xml, Arenas and <TLS>). Step C0:
#
#   - tests/threads/arena_switch_runtime.mlx, cycles_pause_runtime.mlx and
#     stack_hole_runtime.mlx exit 13 at -O0 and at -O2 (@arena and
#     @arenaSwitch, the switch as a barrier; @pause and @cycles; a thread's
#     stack over a hole, every frame above 32 KiB touched on entry), and
#     arena_switch_export_runtime.mlx at -O0, -O2 and -O3 (no export is
#     inlined in a program that switches arenas);
#   - arena_switch_inline.mlx exits 13 at -O0, -O2 and -O3, and
#     `mlx4 -O3 --report=frames enter main` still names its `enter` (a
#     function that contains @arenaSwitch is never inlined; the program's
#     result is the same either way, so the report is what shows it);
#   - the instructions' bytes on x86_64 (od: no disassembler needed): in
#     cycles_pause_runtime's program @cycles' rdtsc, shl rdx, 32 and
#     or rax, rdx (0f 31 48 c1 e2 20 48 09 d0; its run sees a wrong join
#     only when the low word carries) and @pause's pause (f3 90); in
#     stack_hole_runtime's program the probe's loop (sub rsp, 4096;
#     or qword [rsp], 0; cmp rsp, r11; jne: 48 81 ec 00 10 00 00
#     48 83 0c 24 00 4c 39 dc 75);
#   - arena_switch_refused.mlx is refused, with a message at each call: a
#     negative literal as an address, and the builtins called with the
#     wrong number of arguments;
#   - tests/threads/plugin_arena_switch.mlx built --plugin, loaded with
#     python3's ctypes and called 2,000 times: the export unmaps the arena
#     it mapped although it switched away from it (the address space does
#     not grow); built --plugin --stack-arena (64 KiB) and
#     --stack-arena=32768 (the frame and its arena above the limit
#     together, neither alone), its stack arena is probed and
#     --report=frames counts it in the export's frame and marks it probed;
#   - tests/threads/builtins_aarch64_runtime.mlx, built for aarch64-linux,
#     holds yield (d503203f) and exits 13 in tools/aarch64_linux_emulator.py
#     when python3 has unicorn (@arena of the one global arena, @pause as
#     yield, @cycles from cntvct_el0);
#   - tests/threads/arena_switch_aarch64.mlx is refused for aarch64-linux
#     with MLX-E9001 and its message (`mlx4 --quiet FILE -o /dev/null`),
#     and runs on x86_64; arena_switch_aarch64_dead.mlx, whose switches
#     are in functions that do not survive or after a return, builds for
#     aarch64-linux (and exits 13 in the emulator), runs on x86_64, and
#     has no frame probed;
#   - mlx4 --report=frames names the wide frame of stack_hole_runtime.mlx
#     and marks it probed and, of a program without @arenaSwitch, says
#     nothing is.
#
# Step L2 (threadlocal):
#
#   - tests/186_threadlocal_runtime.mlx exits 13 at -O0 and -O2 (two
#     threads, started by hand with @spawnThread, count in their own
#     area), tests/threads/threadlocal_main_runtime.mlx at -O0, -O2 and -O3
#     (the main thread's area: each kind of initial value, the layout,
#     @tlsImage(), one area per arena), threadlocal_address_tail_runtime.mlx
#     at -O0 and -O2 (an image that ends with an address word);
#   - the bytes on x86_64: in threadlocal_main_runtime's program `_start`
#     maps 1 GiB + 8 and the 4272-byte area (mov esi, 0x400010b8) and
#     copies the image up to its last byte that is not zero (mov rdi, r15;
#     mov ecx, 0x10ab; rep movsb), a threadlocal is read at [r15 + 8], and
#     the image's symbols __mlx_tls_image and __mlx_tls_size are named; a
#     program without a threadlocal maps 1 GiB + 8 (mov esi, 0x40000008)
#     and names neither; built for brixOS the area is in memory_map's
#     length all the same;
#   - each refusal with its code, place and message: a threadlocal left in
#     a plugin (also --stack-arena), a shared object, a freestanding
#     program and an aarch64 one (MLX-E9001); one in a function, an
#     exported one, threadlocals past the area's 65536 bytes, one of an
#     untyped number (MLX-E9001); an initial value from a call, a
#     variable's address, a named constant aggregate and float arithmetic
#     (MLX-E5001); `threadlocal const` and `threadlocal let` (MLX-E2001);
#     a global whose initial value is a threadlocal's address (MLX-E5001:
#     it would be the main thread's for every thread); an @tlsImage() left
#     in a plugin or a shared object whose image holds an address word,
#     which stays zero there (MLX-E9001);
#   - the image's symbol (readelf -sW) is as long as the image, and no
#     constant-table symbol covers it;
#   - tests/threads/threadlocal_dead.mlx, whose threadlocal is left in no
#     code, and threadlocal_dead_address.mlx, whose threadlocals are left
#     in no code and hold a function's and a string's address, build as a
#     plugin, a shared object, a freestanding program and for aarch64
#     (where they exit 13 in the emulator), and exit 13 on x86_64 Linux at
#     -O0 and -O2, as threadlocal_freestanding.mlx does;
#   - tests/threads/threadlocal_builtin.mlx, which keeps its value in a
#     threadlocal only `if comptime builtin.thread_locals`, builds the
#     same ways (the constant is false there, the branch with the
#     threadlocal pruned) and exits 13 on x86_64 Linux at -O0 and -O2,
#     where the constant is true and the value is kept in the area.
#
# The program's end: tests/threads/main_ends_program.mlx exits 13 at once
# at -O0 and -O2, while a detached thread of it sleeps for a minute (main's
# return ends the program, every thread of it, with main's result).
#
#   tests/run_threads.sh [compiler]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
failures=0

pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

# runs NAME LEVEL [FILE]: tests/threads/NAME.mlx (or FILE) built at LEVEL
# exits 13.
runs() {
    local name=$1 level=$2 file=${3:-tests/threads/$1.mlx} status=0
    if ! "$compiler" --quiet "$level" "$file" -o "$work/$name$level"; then
        fail "$name $level did not compile"
        return
    fi
    "$work/$name$level" || status=$?
    if [[ $status -eq 13 ]]; then
        pass "$name $level"
    else
        fail "$name $level exited $status"
    fi
}
for name in arena_switch_runtime cycles_pause_runtime stack_hole_runtime arena_switch_export_runtime; do
    runs "$name" -O0
    runs "$name" -O2
done
runs arena_switch_export_runtime -O3
runs main_ends_program -O0
runs main_ends_program -O2
for level in -O0 -O2 -O3; do runs arena_switch_inline "$level"; done
output=$("$compiler" --quiet -O3 --report=frames enter main tests/threads/arena_switch_inline.mlx 2>&1 || true)
if [[ "$output" == *"tests/threads/arena_switch_inline.mlx:"*":enter"* && "$output" == *"2 functions named"* ]]; then
    pass "arena_switch_inline -O3: enter, which switches arenas, is not inlined"
else
    fail "arena_switch_inline -O3: enter is not a function of its own: $output"
fi

# A program's bytes, one byte after another with a space around each
# (od: no disassembler needed), so a pattern matches at a byte's start.
bytes_of() { od -An -v -tx1 "$1" | tr -s ' \n' ' '; }
bytes=""
if [[ -x "$work/cycles_pause_runtime-O2" ]]; then bytes=$(bytes_of "$work/cycles_pause_runtime-O2"); fi
if [[ "$bytes" == *" 0f 31 48 c1 e2 20 48 09 d0 "* ]]; then
    pass "@cycles on x86_64: rdtsc; shl rdx, 32; or rax, rdx"
else
    fail "@cycles on x86_64: no rdtsc; shl rdx, 32; or rax, rdx in cycles_pause_runtime's program"
fi
if [[ "$bytes" == *" f3 90 "* ]]; then
    pass "@pause on x86_64: pause"
else
    fail "@pause on x86_64: no pause (f3 90) in cycles_pause_runtime's program"
fi
bytes=""
if [[ -x "$work/stack_hole_runtime-O2" ]]; then bytes=$(bytes_of "$work/stack_hole_runtime-O2"); fi
if [[ "$bytes" == *" 48 81 ec 00 10 00 00 48 83 0c 24 00 4c 39 dc 75 "* ]]; then
    pass "the frame probe on x86_64: sub rsp, 4096; or qword [rsp], 0; cmp rsp, r11; jne"
else
    fail "the frame probe on x86_64: no probe loop in stack_hole_runtime's program"
fi

# Refused calls, each with its message.
output=""
if output=$("$compiler" --quiet tests/threads/arena_switch_refused.mlx -o /dev/null 2>&1); then
    fail "arena_switch_refused compiled"
else
    for message in \
        'arena_switch_refused.mlx:7:18: error: MLX-E4001: `-1` does not fit in `usize`' \
        'arena_switch_refused.mlx:11:6: error: MLX-E4001: @arenaSwitch takes 2 arguments, not 1' \
        'arena_switch_refused.mlx:15:6: error: MLX-E4001: @arenaSwitch takes 2 arguments, not 3' \
        'arena_switch_refused.mlx:19:6: error: MLX-E4001: @pause takes 0 arguments, not 1' \
        'arena_switch_refused.mlx:23:13: error: MLX-E4001: @cycles takes 0 arguments, not 1'; do
        if [[ "$output" == *"$message"* ]]; then
            pass "refused: $message"
        else
            fail "arena_switch_refused: expected '$message', got: $output"
        fi
    done
fi

# A plugin's export that switches arenas unmaps the arena it mapped.
if ! command -v python3 > /dev/null; then
    echo "skip plugin_arena_switch: no python3"
elif ! "$compiler" --quiet --plugin tests/threads/plugin_arena_switch.mlx -o "$work/plugin_switch.so"; then
    fail "plugin_arena_switch did not compile with --plugin"
elif status=0; output=$(python3 - "$work/plugin_switch.so" 2>&1 <<'PY'
import ctypes, sys
library = ctypes.CDLL(sys.argv[1])
library.mlx_switch_inside.restype = ctypes.c_uint64
def size():
    return int(open('/proc/self/statm').read().split()[0])
for _ in range(50):
    assert library.mlx_switch_inside() == 7
before = size()
for _ in range(2000):
    assert library.mlx_switch_inside() == 7
grown = size() - before
assert grown < 64, "the address space grew by %d pages in 2,000 calls" % grown
PY
) || status=$?; [[ $status -eq 0 ]]; then
    pass "plugin_arena_switch: 2,000 calls, the arena each mapped unmapped"
else
    fail "plugin_arena_switch: python3 exited $status: $output"
fi
# Its stack arena is probed on entry: of 64 KiB, above the probe's limit
# alone, and of 32768 bytes, at the limit, above it with the export's frame.
for arena in "" =32768; do
    if output=$("$compiler" --plugin --stack-arena$arena tests/threads/plugin_arena_switch.mlx -o "$work/plugin_stack.so" 2>&1) && [[ "$output" == *"frames probed on entry: 1"* ]]; then
        pass "plugin_arena_switch --stack-arena$arena: the stack arena probed"
    else
        fail "plugin_arena_switch --stack-arena$arena: not probed: $(grep 'probed' <<< "$output")"
    fi
    output=$("$compiler" --quiet --plugin --stack-arena$arena --report=frames tests/threads/plugin_arena_switch.mlx)
    size=$(awk '/plugin_arena_switch.mlx:[0-9]*:mlx_switch_inside  probed on entry$/ { print $1 }' <<< "$output")
    least=$([[ -z "$arena" ]] && echo 65536 || echo 32768)
    if [[ -n "$size" && "$size" -gt $least && "$output" == *"1 of them probed on entry"* ]]; then
        pass "--report=frames --stack-arena$arena: the export's frame counts its arena ($size bytes), probed"
    else
        fail "--report=frames of plugin_arena_switch --stack-arena$arena: $output"
    fi
done

if "$compiler" --quiet --target=aarch64-linux tests/threads/builtins_aarch64_runtime.mlx -o "$work/builtins_aarch64"; then
    if [[ "$(bytes_of "$work/builtins_aarch64")" == *" 3f 20 03 d5 "* ]]; then
        pass "@pause on aarch64: yield (d503203f)"
    else
        fail "@pause on aarch64: no yield (d503203f) in builtins_aarch64_runtime's program"
    fi
else
    fail "builtins_aarch64_runtime did not compile for aarch64"
fi
if python3 -c "import unicorn" 2> /dev/null; then
    if [[ -x "$work/builtins_aarch64" ]]; then
        status=0
        python3 tools/aarch64_linux_emulator.py "$work/builtins_aarch64" || status=$?
        if [[ $status -eq 13 ]]; then
            pass "builtins_aarch64_runtime on aarch64 (emulated)"
        else
            fail "builtins_aarch64_runtime on aarch64 exited $status"
        fi
    fi
else
    echo "skip builtins_aarch64_runtime: python3 has no unicorn"
fi

message='MLX-E9001: @arenaSwitch has no lowering on aarch64: every thread there allocates from the one global arena'
output=""
if output=$("$compiler" --quiet --target=aarch64-linux tests/threads/arena_switch_aarch64.mlx -o /dev/null 2>&1); then
    fail "arena_switch_aarch64 compiled for aarch64"
elif [[ "$output" == *"$message"* ]]; then
    pass "arena_switch_aarch64 refused: $message"
else
    fail "arena_switch_aarch64: expected '$message', got: $output"
fi
runs arena_switch_aarch64 -O2

if output=$("$compiler" --quiet --target=aarch64-linux tests/threads/arena_switch_aarch64_dead.mlx -o "$work/dead_aarch64" 2>&1); then
    pass "arena_switch_aarch64_dead builds for aarch64: its switches do not survive"
    if python3 -c "import unicorn" 2> /dev/null; then
        status=0
        python3 tools/aarch64_linux_emulator.py "$work/dead_aarch64" || status=$?
        if [[ $status -eq 13 ]]; then
            pass "arena_switch_aarch64_dead on aarch64 (emulated)"
        else
            fail "arena_switch_aarch64_dead on aarch64 exited $status"
        fi
    fi
else
    fail "arena_switch_aarch64_dead refused for aarch64: $output"
fi
runs arena_switch_aarch64_dead -O0
runs arena_switch_aarch64_dead -O2

output=$("$compiler" --quiet --report=frames tests/threads/stack_hole_runtime.mlx)
if [[ "$output" == *"tests/threads/support/wide_frame.mlx:"*":wide  probed on entry"* && "$output" == *"1 of them probed on entry: the program switches arenas"* ]]; then
    pass "--report=frames: the wide frame, probed"
else
    fail "--report=frames of stack_hole_runtime: $output"
fi
for name in cycles_pause_runtime arena_switch_aarch64_dead; do
    output=$("$compiler" --quiet --report=frames "tests/threads/$name.mlx")
    if [[ "$output" == *"; not probed: no @arenaSwitch is left in the program"* ]]; then
        pass "--report=frames: $name, without an @arenaSwitch left, is not probed"
    else
        fail "--report=frames of $name: $output"
    fi
done

# Step L2: threadlocal.
for level in -O0 -O2; do runs 186_threadlocal_runtime "$level" tests/186_threadlocal_runtime.mlx; done
for level in -O0 -O2 -O3; do runs threadlocal_main_runtime "$level"; done
for level in -O0 -O2; do
    runs threadlocal_address_tail_runtime "$level"
    runs threadlocal_dead "$level"
    runs threadlocal_dead_address "$level"
    runs threadlocal_builtin "$level"
    runs threadlocal_freestanding "$level"
done

# The area in `_start`, a threadlocal read from it, and the image's
# symbols (their names in the symbol table, each between two zero bytes).
tls_image=" 00 5f 5f 6d 6c 78 5f 74 6c 73 5f 69 6d 61 67 65 00 "
tls_size=" 00 5f 5f 6d 6c 78 5f 74 6c 73 5f 73 69 7a 65 00 "
bytes=""
if [[ -x "$work/threadlocal_main_runtime-O2" ]]; then bytes=$(bytes_of "$work/threadlocal_main_runtime-O2"); fi
if [[ "$bytes" == *" be b8 10 00 40 "* ]]; then
    pass "threadlocal in _start: 1 GiB + 8 and the 4272-byte area mapped (mov esi, 0x400010b8)"
else
    fail "threadlocal in _start: no mov esi, 0x400010b8 in threadlocal_main_runtime's program"
fi
if [[ "$bytes" == *" 4c 89 ff b9 ab 10 00 00 f3 a4 "* ]]; then
    pass "threadlocal in _start: the image copied to r15 (mov rdi, r15; mov ecx, 0x10ab; rep movsb)"
else
    fail "threadlocal in _start: no copy of the image's 0x10ab bytes to r15 in threadlocal_main_runtime's program"
fi
if [[ "$bytes" =~ \ 4[9d]\ 8b\ [4-7][7f]\ 08\  ]]; then
    pass "threadlocal read at [r15 + 8]"
else
    fail "threadlocal: no load from [r15 + 8] in threadlocal_main_runtime's program"
fi
if [[ "$bytes" == *"$tls_image"* && "$bytes" == *"$tls_size"* ]]; then
    pass "threadlocal: __mlx_tls_image and __mlx_tls_size named"
else
    fail "threadlocal: __mlx_tls_image or __mlx_tls_size not named in threadlocal_main_runtime's program"
fi
# The image's symbol covers the image (its st_size the area's 4272
# bytes), and the constant tables' one symbol does not take it in: the
# symbol table leaves the two read-only globals whose names start with
# `_` out of that entry (object/symbol_table.mlx). (A compiler without
# that exception names an image of 0 bytes and a __mlx_constant_tables
# of 4272 over it, and passes every other check here.)
symbols=""
if [[ -x "$work/threadlocal_main_runtime-O2" ]]; then symbols=$(readelf -sW "$work/threadlocal_main_runtime-O2" 2> /dev/null || true); fi
image_symbol=$(awk '$8 == "__mlx_tls_image" { print $2, $3 }' <<< "$symbols")
tables_symbol=$(awk '$8 == "__mlx_constant_tables" { print $2, $3 }' <<< "$symbols")
read -r image_at image_size <<< "${image_symbol:-0 0}"
read -r tables_at tables_size <<< "${tables_symbol:-0 0}"
image_at=$((16#$image_at))
tables_at=$((16#$tables_at))
if [[ $image_size == 4272 ]] && { [[ -z $tables_symbol ]] || (( tables_at + tables_size <= image_at || tables_at >= image_at + image_size )); }; then
    pass "threadlocal: __mlx_tls_image is the 4272 bytes of the image, and no constant-table symbol covers it"
else
    fail "threadlocal: __mlx_tls_image is $image_size bytes at $image_at, __mlx_constant_tables ${tables_symbol:-none} (readelf -sW of threadlocal_main_runtime's program)"
fi
bytes=""
if [[ -x "$work/cycles_pause_runtime-O2" ]]; then bytes=$(bytes_of "$work/cycles_pause_runtime-O2"); fi
if [[ "$bytes" == *" be 08 00 00 40 "* && "$bytes" != *"$tls_image"* && "$bytes" != *"$tls_size"* ]]; then
    pass "no threadlocal: 1 GiB + 8 mapped (mov esi, 0x40000008), no image"
else
    fail "no threadlocal: cycles_pause_runtime's program maps more than 1 GiB + 8 or names a thread-local image"
fi
if "$compiler" --quiet -O2 --target=x86_64-brixos tests/threads/threadlocal_main_runtime.mlx -o "$work/threadlocal_brixos"; then
    bytes=$(bytes_of "$work/threadlocal_brixos")
    if [[ "$bytes" == *" b8 10 40 00 00 31 ff be b8 10 00 40 31 d2 0f 05 "* && "$bytes" == *" 4c 89 ff b9 ab 10 00 00 f3 a4 "* ]]; then
        pass "threadlocal on brixOS: memory_map maps the area too, the image copied"
    else
        fail "threadlocal on brixOS: no memory_map of 0x400010b8 bytes or no copy of the image"
    fi
else
    fail "threadlocal_main_runtime did not compile for brixOS"
fi

# refused FILE OPTIONS PLACE MESSAGE: FILE built with OPTIONS is refused,
# PLACE (file:line:col) and MESSAGE in what the compiler says.
refused() {
    local file=$1 options=$2 place=$3 message=$4 output=""
    # (OPTIONS are words, split by the shell.)
    if output=$("$compiler" --quiet $options "$file" -o "$work/refused" 2>&1); then
        fail "$file $options compiled"
    elif [[ "$output" == *"$place: error: $message"* ]]; then
        pass "refused${options:+ $options}: $place: $message"
    else
        fail "$file $options: expected '$place: error: $message', got: $output"
    fi
}
t=tests/threads
refused $t/threadlocal_plugin.mlx --plugin $t/threadlocal_plugin.mlx:10:5 \
    'MLX-E9001: threadlocal has no lowering in a plugin: its exports run on arenas of their own, with no thread-local area'
refused $t/threadlocal_plugin.mlx "--plugin --stack-arena" $t/threadlocal_plugin.mlx:10:5 \
    'MLX-E9001: threadlocal has no lowering in a plugin: its exports run on arenas of their own, with no thread-local area'
refused $t/threadlocal_plugin.mlx --shared $t/threadlocal_plugin.mlx:10:5 \
    "MLX-E9001: threadlocal has no lowering in a shared object: its exports run on their caller's arena, whose thread-local area is laid out for the caller"
refused $t/threadlocal_freestanding.mlx --target=x86_64-freestanding $t/threadlocal_freestanding.mlx:10:12 \
    'MLX-E9001: threadlocal has no lowering in a freestanding program: the arena its loader gives has no thread-local area'
refused $t/threadlocal_freestanding.mlx --target=aarch64-linux $t/threadlocal_freestanding.mlx:10:12 \
    'MLX-E9001: threadlocal has no lowering on aarch64: every thread there allocates from the one global arena'
refused $t/threadlocal_local.mlx "" $t/threadlocal_local.mlx:5:21 \
    "MLX-E9001: threadlocal declares a module-level variable: a function's local has no thread-local storage"
refused $t/threadlocal_export.mlx "" $t/threadlocal_export.mlx:5:24 \
    'MLX-E9001: a threadlocal cannot be export or extern: every thread has one of its own, at no address of the image'
refused $t/threadlocal_limit.mlx "" $t/threadlocal_limit.mlx:6:17 \
    "MLX-E9001: the program's threadlocals take more than 65536 bytes, the thread-local area's limit"
initial="MLX-E5001: a threadlocal's initial value must be one the thread-local image holds: integer and bool constants, float literals, enum values, \`undefined\`, \`null\`, optionals, struct and array literals of them, and the addresses of functions, strings and constant tables (not a call's result, a variable's address, a named constant aggregate or an element of one, float arithmetic or a comptime call): every thread's area starts as a copy of the image"
refused $t/threadlocal_runtime_init.mlx "" $t/threadlocal_runtime_init.mlx:8:34 "$initial"
refused $t/threadlocal_variable_address.mlx "" $t/threadlocal_variable_address.mlx:9:31 "$initial"
refused $t/threadlocal_named_table.mlx "" $t/threadlocal_named_table.mlx:9:31 "$initial"
refused $t/threadlocal_float_arithmetic.mlx "" $t/threadlocal_float_arithmetic.mlx:5:30 "$initial"
binding="MLX-E2001: threadlocal is followed by var: \`threadlocal var NAME: T = VALUE\` is the one form (a constant needs no thread-local storage)"
refused $t/threadlocal_const.mlx "" $t/threadlocal_const.mlx:6:13 "$binding"
refused $t/threadlocal_keyword.mlx "" $t/threadlocal_keyword.mlx:5:13 "$binding"
refused $t/threadlocal_untyped.mlx "" $t/threadlocal_untyped.mlx:7:17 \
    'MLX-E9001: a threadlocal of an untyped number needs its type written (threadlocal var NAME: T = VALUE): comptime_int and comptime_float have no size in the thread-local area'
refused $t/threadlocal_global_address.mlx "" $t/threadlocal_global_address.mlx:12:21 \
    "MLX-E5001: a global's initial value cannot be a threadlocal's address: written when the program starts, it would be the main thread's instance for every thread (take the address where it is used)"
refused $t/threadlocal_image_plugin.mlx --plugin $t/threadlocal_image_plugin.mlx:12:61 \
    'MLX-E9001: threadlocal has no lowering in a plugin: its exports run on arenas of their own, with no thread-local area'
refused $t/threadlocal_image_plugin.mlx --shared $t/threadlocal_image_plugin.mlx:12:61 \
    "MLX-E9001: threadlocal has no lowering in a shared object: its exports run on their caller's arena, whose thread-local area is laid out for the caller"

# A threadlocal left in no code is refused nowhere, whatever its initial
# value (threadlocal_dead_address: a function's and a string's address,
# words the image of a plugin, a shared object or a freestanding program
# leaves zero).
for name in threadlocal_dead threadlocal_dead_address threadlocal_builtin; do
    for options in --plugin --shared --target=x86_64-freestanding; do
        if output=$("$compiler" --quiet $options $t/$name.mlx -o "$work/${name}_built" 2>&1); then
            pass "$name builds $options: its threadlocal is left in no code"
        else
            fail "$name refused $options: $output"
        fi
    done
    if output=$("$compiler" --quiet --target=aarch64-linux $t/$name.mlx -o "$work/${name}_aarch64" 2>&1); then
        pass "$name builds for aarch64: its threadlocal is left in no code"
        if python3 -c "import unicorn" 2> /dev/null; then
            status=0
            python3 tools/aarch64_linux_emulator.py "$work/${name}_aarch64" || status=$?
            if [[ $status -eq 13 ]]; then
                pass "$name on aarch64 (emulated)"
            else
                fail "$name on aarch64 exited $status"
            fi
        fi
    else
        fail "$name refused for aarch64: $output"
    fi
done

if [[ $failures -ne 0 ]]; then
    echo "run_threads.sh: $failures failure(s)"
    exit 1
fi
echo "run_threads.sh: all checks passed"
