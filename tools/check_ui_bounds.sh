#!/usr/bin/env bash
# std.ui's window and the room the desktop gives it (xdg_toplevel's
# configure_bounds, which brixOS's desktop sends: the screen without its
# bars), with a program that names no least size of its own
# (examples/android/widgets.mlx, 480 x 760, .minWidth = .minHeight = 0),
# under tools/wayland-test-host:
#   - bounds larger than the window: it opens at its own size, and its
#     least size stays that size;
#   - bounds smaller than the window (480 x 700, 300 x 500): it opens at
#     the bounds, and the least size it asked for (its first size) is
#     lowered to the bounds and sent again, so the desktop does not hold
#     the window above the room there is.
# A program's own least size (Options.minWidth/minHeight) stays the floor
# under any bounds: tools/check_nebula.sh checks that.
#
#   tools/check_ui_bounds.sh [compiler]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
[[ -x "$compiler" ]] || { echo "check_ui_bounds.sh: no compiler at $compiler" >&2; exit 2; }

work=$(mktemp -d)
trap '[[ -n "${KEEP_WORK:-}" ]] || rm -rf -- "$work"' EXIT
fail() { echo "FAIL $1" >&2; [[ -f "${2:-}" ]] && cat "$2" >&2; exit 1; }

"$compiler" --quiet tools/wayland-test-host/main.mlx -o "$work/test-host" || fail "the test host does not build"
"$compiler" --quiet projects/brix/tools/keymap/main.mlx -o "$work/brix-keymap" || fail "the keymap tool does not build"
"$work/brix-keymap" us "$work/us.xkb" || fail "no keymap (the host's XKB data)"
"$compiler" --quiet examples/android/widgets.mlx -o "$work/widgets" || fail "examples/android/widgets.mlx does not build"

# The program in a window under the host, told to fit in BOUNDS
# (WIDTHxHEIGHT, none for no bounds); its picture in NAME.ppm, its output
# in NAME.log, the host's in NAME.host.
window() {
    local name=$1 bounds=${2:-} runtime host_pid status=0
    cat > "$work/$name.script" <<EOF
wait 800
shot $work/$name.ppm
close
EOF
    runtime=$(mktemp -d)
    XDG_RUNTIME_DIR=$runtime "$work/test-host" host-bounds "$work/us.xkb" "$work/$name.script" ${bounds:+"$bounds"} > "$work/$name.host" 2>&1 &
    host_pid=$!
    for _ in $(seq 1 50); do [[ -S "$runtime/host-bounds" ]] && break; sleep 0.1; done
    env -i PATH="$PATH" HOME="$work" XDG_RUNTIME_DIR="$runtime" WAYLAND_DISPLAY=host-bounds LANG=en_US.UTF-8 \
        timeout 30 "$work/widgets" > "$work/$name.log" 2>&1 || status=$?
    wait "$host_pid" || fail "the test host failed ($name)" "$work/$name.host"
    rm -rf -- "$runtime"
    [[ $status -eq 0 ]] || fail "the window exited with status $status ($name)" "$work/$name.log"
}

# NAME's picture is WIDTH x HEIGHT, and the least sizes the window asked
# for, in order, are MINS (space-separated WxH).
expect() {
    local name=$1 width=$2 height=$3 mins=$4 got
    python3 - "$work/$name.ppm" "$width" "$height" <<'PY' || fail "the window's size ($name)" "$work/$name.host"
import sys
data = open(sys.argv[1], 'rb').read()
_, size, _, _ = data.split(b'\n', 3)
got = tuple(map(int, size.split()))
want = (int(sys.argv[2]), int(sys.argv[3]))
assert got == want, (got, want)
PY
    got=$(sed -n 's/^host: min size //p' "$work/$name.host" | tr '\n' ' ' | sed 's/ $//')
    [[ "$got" == "$mins" ]] || fail "the least sizes the window asked for ($name): \"$got\", not \"$mins\"" "$work/$name.host"
}

window roomy 1000x900
expect roomy 480 760 "480x760"
echo "ok   bounds larger than the window: it opens at its own size (480 x 760), its least size stays that"

window shorter 480x700
expect shorter 480 700 "480x760 480x700"
echo "ok   bounds shorter than the window: it opens at 480 x 700, its least size lowered to that"

window small 300x500
expect small 300 500 "480x760 300x500"
echo "ok   bounds smaller both ways: it opens at 300 x 500, its least size lowered to that"

window unbounded
expect unbounded 480 760 "480x760"
echo "ok   no bounds (a desktop without configure_bounds): its own size"

echo "PASS check_ui_bounds"
