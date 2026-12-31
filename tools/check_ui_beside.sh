#!/usr/bin/env bash
# A window's loop on a thread of its own (std.ui.host's runBeside on a
# Safe Thread of std.thread), with examples/beside/main.mlx under
# tools/wayland-test-host:
#   - the compiler's thread report names no variable the two threads
#     share unguarded, for Linux and for brixOS (built for both; brixOS is
#     not run here);
#   - the window answers the pointer and a new size while the program's
#     first thread computes for two seconds without a pause, and ends
#     with status 0 when it is closed, with the threads' run-time check
#     on (MLX_THREAD_CHECK=1).
#
#   tools/check_ui_beside.sh [compiler]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
[[ -x "$compiler" ]] || { echo "check_ui_beside.sh: no compiler at $compiler" >&2; exit 2; }

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
fail() { echo "FAIL $1" >&2; [[ -n "${2:-}" ]] && cat "$2" >&2; exit 1; }
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

"$compiler" --quiet tools/wayland-test-host/main.mlx -o "$work/test-host" || fail "the test host does not build"
"$compiler" --quiet projects/brix/tools/keymap/main.mlx -o "$work/brix-keymap" || fail "the keymap tool does not build"
"$work/brix-keymap" us "$work/us.xkb" || fail "no keymap (the host's XKB data)"
for target in "" "--target=x86_64-brixos"; do
    "$compiler" $target examples/beside/main.mlx --report=threads -o "$work/beside${target:+.brixos}" > "$work/report.txt" 2>&1 || fail "examples/beside/main.mlx does not build (${target:-linux})" "$work/report.txt"
    grep -q "^tasks: 0 places reach a variable that is written$" "$work/report.txt" || fail "the window's thread and the first share a variable unguarded (${target:-linux})" "$work/report.txt"
done
echo "ok   examples/beside builds for Linux and for brixOS; the compiler finds nothing its two threads share unguarded"

export XDG_RUNTIME_DIR="$work/runtime"
mkdir -m 700 "$XDG_RUNTIME_DIR"
printf 'wait 500\npointer 50 50\nresize 640 400\nwait 3000\nclose\n' > "$work/script"
"$work/test-host" beside-host "$work/us.xkb" "$work/script" > "$work/host.log" 2>&1 &
host_pid=$!
for _ in $(seq 1 50); do [[ -S "$XDG_RUNTIME_DIR/beside-host" ]] && break; sleep 0.1; done
status=0
WAYLAND_DISPLAY=beside-host MLX_THREAD_CHECK=1 timeout 30 "$work/beside" > "$work/beside.log" 2>&1 || status=$?
wait "$host_pid" || fail "the test host failed" "$work/host.log"
[[ $status -eq 0 ]] || fail "the window ended with status $status" "$work/beside.log"
line_of() { grep -n "$1" "$work/beside.log" | to_end head -1 | cut -d: -f1; }
computed=$(line_of "^beside: the first thread computed for two seconds$")
moved=$(line_of "^beside: the pointer moved$")
closed=$(line_of "^beside: closed$")
sizes=$(grep -c "^beside: the window has a size$" "$work/beside.log" || true)
[[ -n "$computed" && -n "$moved" && "$moved" -lt "$computed" ]] || fail "the window did not answer the pointer while the first thread computed" "$work/beside.log"
[[ "$sizes" -ge 2 ]] || fail "the window was not given its new size ($sizes sizes)" "$work/beside.log"
[[ -n "$closed" && "$closed" -gt "$computed" ]] || fail "the window did not close after the first thread was done" "$work/beside.log"
echo "ok   the window answers the pointer and a new size while the first thread computes, and closes with status 0 (MLX_THREAD_CHECK=1)"
echo "PASS check_ui_beside"
