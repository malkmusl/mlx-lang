#!/usr/bin/env bash
# Nebula, the painting program (projects/nebula), end to end:
#   - its tests (projects/nebula/test.sh: the engine, the brushes, the
#     filters, the file formats, the widgets and the program as a whole,
#     each built for Linux and for brixOS and run here);
#   - the program builds for both systems, and both builds are static:
#     no interpreter, no dynamic section, no shared library, and nothing
#     of std.vulkan in them (Nebula draws on the CPU and never offers
#     std.ui's GPU canvas, so no Vulkan driver path is linked);
#   - played by a script without a window (nebula --script): a new image,
#     a stroke that becomes one step of the history, undo and redo by
#     their keys, the eraser, the frame saved as a picture;
#   - in a window under tools/wayland-test-host: it says it draws on the
#     CPU, its window shows the canvas with the image on it, a stroke
#     dragged over the canvas paints, Ctrl+Z takes it back; the header
#     at its top has the prism line along its bottom, and the window's
#     title names the document, with "*" while it has changes;
#   - on a screen smaller than its 1280 x 800 (the host gives the window
#     bounds of 1000 x 700, as brixOS's desktop gives the screen without
#     its bars) the window opens at the bounds, not past them; under
#     bounds smaller than its least size (720 x 480) it opens at that;
#   - Control held as the keyboard leaves the window does not count when
#     the pointer comes back: with "Zoom with" at ctrl+wheel the wheel
#     then moves the view, it does not zoom.
# brixOS itself is booted by tools/check_brix_nebula.sh.
#
#   tools/check_nebula.sh [compiler]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
[[ -x "$compiler" ]] || { echo "check_nebula.sh: no compiler at $compiler" >&2; exit 2; }

work=$(mktemp -d)
trap '[[ -n "${KEEP_WORK:-}" ]] || rm -rf -- "$work"' EXIT
fail() { echo "FAIL $1" >&2; [[ -f "${2:-}" ]] && cat "$2" >&2; exit 1; }

# The tests.
projects/nebula/test.sh -c "$compiler" > "$work/tests.log" 2>&1 || fail "nebula's tests" "$work/tests.log"
echo "ok   nebula's tests: $(grep -c '^ok' "$work/tests.log") passed, for Linux and built for brixOS"

# The program, for both systems.
"$compiler" --quiet projects/nebula/main.mlx -o "$work/nebula" || fail "nebula does not build"
"$compiler" --quiet --target=x86_64-brixos projects/nebula/main.mlx -o "$work/nebula-brixos" || fail "nebula does not build for brixOS"
echo "ok   nebula builds for Linux and for brixOS"
# What in FILE makes it more than a static program of our own: its
# interpreter, dynamic section and libraries, and the std.vulkan
# functions it holds; nothing when there is none.
not_static() {
    local file=$1 found="" needed vulkan
    readelf -lW "$file" > "$work/headers"
    grep -q 'Requesting program interpreter' "$work/headers" && found+="an interpreter, "
    grep -Eq '^ +DYNAMIC ' "$work/headers" && found+="a dynamic section, "
    needed=$(readelf -dW "$file" 2> /dev/null | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p' | tr '\n' ' ')
    [[ -z "$needed" ]] || found+="shared libraries (${needed% }), "
    vulkan=$(readelf -sW "$file" | awk '$8 ~ /^std\/src\/vulkan\// { count++ } END { print count + 0 }')
    (( vulkan == 0 )) || found+="$vulkan functions of std.vulkan, "
    echo "${found%, }"
}
# (The negative control: a program that offers the GPU canvas is found.)
printf '%s\n' 'const gpu_canvas = @import("std.ui.gpu_canvas")' 'pub fn main() -> u8 {' '    gpu_canvas.offer()' '    return 13' '}' > "$work/offers.mlx"
"$compiler" --quiet "$work/offers.mlx" -o "$work/offers" || fail "the negative control does not build"
control=$(not_static "$work/offers")
[[ "$control" == *interpreter*std.vulkan* ]] || fail "the negative control: a program offering the GPU canvas was not found (${control:-static})"
for build in nebula nebula-brixos; do
    found=$(not_static "$work/$build")
    [[ -z "$found" ]] || fail "$build is not a static program of its own: it has $found"
done
echo "ok   both builds are static, with nothing of std.vulkan (a program offering the GPU canvas has $control)"

# Played by a script.
cat > "$work/first.script" <<EOF
size 1000 700
new 800 600 FFFFFF
expect 400 300 FFFFFFFF
color 2040C0
drag 300 380 700 380 24
expect 400 300 FF2040C0
key Ctrl+Z
expect 400 300 FFFFFFFF
expect-note Undone
key Ctrl+Shift+Z
expect 400 300 FF2040C0
shot $work/script.png
EOF
(cd "$work" && timeout 60 ./nebula --script first.script) > "$work/script.log" 2>&1 || fail "nebula --script" "$work/script.log"
[[ -s "$work/script.png" ]] || fail "the script's picture was not written" "$work/script.log"
echo "ok   a script without a window: a stroke, undone and redone, the frame as a picture"

# In a window under the test host.
"$compiler" --quiet tools/wayland-test-host/main.mlx -o "$work/test-host"
"$compiler" --quiet projects/brix/tools/keymap/main.mlx -o "$work/brix-keymap"
"$work/brix-keymap" us "$work/us.xkb" || fail "no keymap (the host's XKB data)"
# Nebula in a window under the host playing SCRIPT, its output in LOG
# (the host's in LOG.host); HOME is the user's (where the settings are),
# BOUNDS (WIDTHxHEIGHT) what the window is told to fit in.
window() {
    local script=$1 log=$2 home=$3 bounds=${4:-} runtime host_pid status=0
    runtime=$(mktemp -d)
    XDG_RUNTIME_DIR=$runtime "$work/test-host" host-nebula "$work/us.xkb" "$script" ${bounds:+"$bounds"} > "$log.host" 2>&1 &
    host_pid=$!
    for _ in $(seq 1 50); do [[ -S "$runtime/host-nebula" ]] && break; sleep 0.1; done
    env -i PATH="$PATH" HOME="$home" XDG_RUNTIME_DIR="$runtime" WAYLAND_DISPLAY=host-nebula LANG=en_US.UTF-8 \
        timeout 60 "$work/nebula" > "$log" 2>&1 || status=$?
    wait "$host_pid" || fail "the test host failed ($script)" "$log.host"
    rm -rf -- "$runtime"
    [[ $status -eq 0 ]] || fail "nebula exited with status $status ($script)" "$log"
}
cat > "$work/app.script" <<EOF
wait 1500
shot $work/start.ppm
pointer 500 400
wait 100
press 272
pointer 560 400
wait 30
pointer 640 400
wait 30
pointer 760 400
wait 30
release 272
wait 400
shot $work/stroke.ppm
down 29
mods 4
down 44
up 44
mods 0
up 29
wait 400
shot $work/undone.ppm
close
EOF
window "$work/app.script" "$work/app.log" "$work"
grep -q "^nebula: drawing on the cpu" "$work/app.log" || fail "nebula did not say it draws on the CPU" "$work/app.log"
python3 - "$work/start.ppm" "$work/stroke.ppm" "$work/undone.ppm" <<'PY' || fail "the window's canvas" "$work/app.log"
import sys
def load(path):
    data = open(path, 'rb').read()
    header, size, depth, pixels = data.split(b'\n', 3)
    width, height = map(int, size.split())
    return width, height, pixels
width, height, start = load(sys.argv[1])
_, _, stroke = load(sys.argv[2])
_, _, undone = load(sys.argv[3])
def at(pixels, x, y): return tuple(pixels[(y * width + x) * 3:(y * width + x) * 3 + 3])
assert (width, height) == (1280, 800), (width, height)
# The white image in the middle of the canvas.
assert at(start, 640, 300) == (255, 255, 255), at(start, 640, 300)
# The stroke: dark along the line the pointer went, white above it.
dark = sum(1 for x in range(520, 740, 4) if max(at(stroke, x, 400)) < 60)
assert dark > 40, dark
assert at(stroke, 640, 340) == (255, 255, 255), at(stroke, 640, 340)
# Undone: white again.
assert at(undone, 640, 400) == (255, 255, 255), at(undone, 640, 400)
PY
echo "ok   in a window: the canvas shown, a stroke painted, Ctrl+Z takes it back"
# The header along the window's top (ui/header.mlx, 44 pixels tall at
# scale 1): the prism line lies in its last row, from 12 pixels in to
# the right edge; the header's glass is above it and left of it. The
# line runs from prism(0) at the left to prism(2) at the right, so its
# two ends differ and each of its pixels has a colour, not a grey.
python3 - "$work/start.ppm" <<'PY' || fail "the header's prism line" "$work/app.log"
import sys
data = open(sys.argv[1], 'rb').read()
header, size, depth, pixels = data.split(b'\n', 3)
width, height = map(int, size.split())
def at(x, y): return tuple(pixels[(y * width + x) * 3:(y * width + x) * 3 + 3])
def apart(a, b): return sum(abs(p - q) for p, q in zip(a, b))
glass = at(0, 42)
assert all(at(x, 42) == glass for x in range(width)), "the row above the line is not plain glass"
assert all(at(x, 43) == glass for x in range(12)), [at(x, 43) for x in range(12)]
for x in range(12, width):
    line = at(x, 43)
    assert max(line) - min(line) >= 40, (x, line)
    assert apart(line, glass) >= 60, (x, line, glass)
    assert apart(line, at(x, 44)) >= 60, (x, line, at(x, 44))
left, right = at(12, 43), at(width - 1, 43)
assert apart(left, right) >= 100, (left, right)
PY
# The window's title names the document, with "*" while it has changes:
# after the stroke and again without it after Ctrl+Z.
titles=$(sed -n 's/^host: title //p' "$work/app.log.host" | grep -v '^Nebula$' | tr '\n' '|')
[[ "$titles" == "Untitled-1 - Nebula|Untitled-1 * - Nebula|Untitled-1 - Nebula|" ]] \
    || fail "the window's titles: \"$titles\"" "$work/app.log.host"
echo "ok   in a window: the header's prism line, the document's name in the title, \"*\" while it has changes"

# On a smaller screen: the window fits the bounds it is given.
cat > "$work/bounds.script" <<EOF
wait 1500
shot $work/bounded.ppm
close
EOF
window "$work/bounds.script" "$work/app-bounds.log" "$work" 1000x700
python3 - "$work/bounded.ppm" <<'PY' || fail "the window on a smaller screen" "$work/app-bounds.log"
import sys
data = open(sys.argv[1], 'rb').read()
header, size, rest = data.split(b'\n', 2)
width, height = map(int, size.split())
assert (width, height) == (1000, 700), (width, height)
PY
mins=$(sed -n 's/^host: min size //p' "$work/app-bounds.log.host" | tr '\n' ' ' | sed 's/ $//')
[[ "$mins" == "720x480" ]] || fail "the least size nebula asks for under bounds of 1000 x 700: \"$mins\", not \"720x480\"" "$work/app-bounds.log.host"
echo "ok   on a smaller screen: the window opens at the bounds it is given (1000 x 700)"
# Bounds smaller than the window's least size: the least size wins (the
# compositor holds a resize to it).
cat > "$work/least.script" <<EOF
wait 1500
shot $work/least.ppm
close
EOF
window "$work/least.script" "$work/app-least.log" "$work" 640x400
python3 - "$work/least.ppm" <<'PY' || fail "the window under bounds smaller than its least size" "$work/app-least.log"
import sys
data = open(sys.argv[1], 'rb').read()
header, size, rest = data.split(b'\n', 2)
width, height = map(int, size.split())
assert (width, height) == (720, 480), (width, height)
PY
mins=$(sed -n 's/^host: min size //p' "$work/app-least.log.host" | tr '\n' ' ' | sed 's/ $//')
[[ "$mins" == "720x480" ]] || fail "the least size nebula asks for under bounds of 640 x 400: \"$mins\", not \"720x480\"" "$work/app-least.log.host"
echo "ok   under bounds smaller than its least size: the window opens at that size (720 x 480), not below it, and asks for no less"

# The keys held go with the keyboard. A stroke is painted; then Control
# is down as the keyboard leaves the window (a desktop's shortcut took
# it; the leave says nothing of the keys), the pointer comes back over
# the canvas and the wheel turns: with "Zoom with" at ctrl+wheel, the
# wheel moves the view (the stroke as long as before, elsewhere), it
# does not zoom (std.ui forgot the keys held at the leave). Ctrl+Z at
# the end leaves nothing to save.
mkdir -p "$work/keys/.config/mlx"
printf '[Canvas]\nwheel_zoom = ctrl+wheel\n' > "$work/keys/.config/mlx/nebula.conf"
cat > "$work/keys.script" <<EOF
wait 1500
pointer 500 400
wait 100
press 272
pointer 560 400
wait 30
pointer 640 400
wait 30
pointer 760 400
wait 30
release 272
wait 400
shot $work/keys-before.ppm
down 29
mods 4
leave
wait 100
pointer 640 300
wait 100
scroll 2560
wait 400
shot $work/keys-after.ppm
mods 0
up 29
down 29
mods 4
down 44
up 44
mods 0
up 29
wait 300
close
EOF
window "$work/keys.script" "$work/app-keys.log" "$work/keys"
python3 - "$work/keys-before.ppm" "$work/keys-after.ppm" <<'PY' || fail "the wheel after the keyboard left with Control down" "$work/app-keys.log"
import sys
def stroke(path):
    # The stroke's dark pixels around where it was painted (inside the
    # white image): their extent.
    data = open(path, 'rb').read()
    header, size, depth, pixels = data.split(b'\n', 3)
    width, height = map(int, size.split())
    left, top, right, bottom = width, height, -1, -1
    for y in range(320, 480):
        row = y * width * 3
        for x in range(440, 840):
            i = row + x * 3
            if max(pixels[i], pixels[i + 1], pixels[i + 2]) < 60:
                left, right = min(left, x), max(right, x)
                top, bottom = min(top, y), max(bottom, y)
    return left, top, right, bottom
before = stroke(sys.argv[1])
after = stroke(sys.argv[2])
assert before[2] - before[0] > 200, before
# As long as before (not zoomed), and moved up or down.
assert abs((after[2] - after[0]) - (before[2] - before[0])) <= 3, (before, after)
assert abs((after[1] + after[3]) - (before[1] + before[3])) >= 20, (before, after)
PY
echo "ok   Control held as the keyboard left does not count when the pointer comes back: the wheel moves the view, it does not zoom"
echo PASS
