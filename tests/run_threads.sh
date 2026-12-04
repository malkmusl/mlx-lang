#!/usr/bin/env bash
# The compiler's part of Smart Threads step C0 (docs/internals/threads/
# SMART-THREADS.md, step 3; spec/00-language/atomics-tls.xml, Arenas):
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

# runs NAME LEVEL: tests/threads/NAME.mlx built at LEVEL exits 13.
runs() {
    local name=$1 level=$2 status=0
    if ! "$compiler" --quiet "$level" "tests/threads/$name.mlx" -o "$work/$name$level"; then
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

if [[ $failures -ne 0 ]]; then
    echo "run_threads.sh: $failures failure(s)"
    exit 1
fi
echo "run_threads.sh: all checks passed"
