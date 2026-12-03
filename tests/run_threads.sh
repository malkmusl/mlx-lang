#!/usr/bin/env bash
# The compiler's part of Smart Threads step C0 (docs/internals/threads/
# SMART-THREADS.md, step 3; spec/00-language/atomics-tls.xml, Arenas):
#
#   - tests/threads/arena_switch_runtime.mlx, cycles_pause_runtime.mlx and
#     stack_hole_runtime.mlx exit 13 at -O0 and at -O2 (@arena and
#     @arenaSwitch, the switch as a barrier; @pause and @cycles; a thread's
#     stack over a hole, every frame above 32 KiB touched on entry);
#   - tests/threads/builtins_aarch64_runtime.mlx, built for aarch64-linux,
#     exits 13 in tools/aarch64_linux_emulator.py when python3 has unicorn
#     (@arena of the one global arena, @pause as yield, @cycles from
#     cntvct_el0);
#   - tests/threads/arena_switch_aarch64.mlx is refused for aarch64-linux
#     with MLX-E9001 and its message (`mlx4 --quiet FILE -o /dev/null`),
#     and runs on x86_64;
#   - mlx4 --report=frames names the wide frame of stack_hole_runtime.mlx
#     as probed and, of a program without @arenaSwitch, says nothing is.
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
for name in arena_switch_runtime cycles_pause_runtime stack_hole_runtime; do
    runs "$name" -O0
    runs "$name" -O2
done

if python3 -c "import unicorn" 2> /dev/null; then
    if "$compiler" --quiet --target=aarch64-linux tests/threads/builtins_aarch64_runtime.mlx -o "$work/builtins_aarch64"; then
        status=0
        python3 tools/aarch64_linux_emulator.py "$work/builtins_aarch64" || status=$?
        if [[ $status -eq 13 ]]; then
            pass "builtins_aarch64_runtime on aarch64 (emulated)"
        else
            fail "builtins_aarch64_runtime on aarch64 exited $status"
        fi
    else
        fail "builtins_aarch64_runtime did not compile for aarch64"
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

output=$("$compiler" --quiet --report=frames tests/threads/stack_hole_runtime.mlx)
if [[ "$output" == *"tests/threads/support/wide_frame.mlx:"*":wide"* && "$output" == *"; probed on entry: the program switches arenas"* ]]; then
    pass "--report=frames: the wide frame, probed"
else
    fail "--report=frames of stack_hole_runtime: $output"
fi
output=$("$compiler" --quiet --report=frames tests/threads/cycles_pause_runtime.mlx)
if [[ "$output" == *"; not probed: no @arenaSwitch is left in the program"* ]]; then
    pass "--report=frames: a program without @arenaSwitch is not probed"
else
    fail "--report=frames of cycles_pause_runtime: $output"
fi

if [[ $failures -ne 0 ]]; then
    echo "run_threads.sh: $failures failure(s)"
    exit 1
fi
echo "run_threads.sh: all checks passed"
