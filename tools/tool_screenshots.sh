#!/usr/bin/env bash
# The pictures of the command-line tools in docs/PICTURES.md
# (docs/pictures/tool-*.png): each tool typed into vector, the desktop's
# terminal, with flux as its shell, on the nested compositor under
# tools/wayland-test-host, which plays the keys and saves the frame (as
# tools/voyager_screenshots.sh does for Voyager); and of the desktop's
# helpers that show themselves only when something happens (beacon's
# notifications, scope's question). The programs are this
# checkout's (./mlx build), the profiles and the home are the run's own.
# Python with Pillow turns the frames into PNGs.
#
#   tools/tool_screenshots.sh [output directory]
#     (default docs/pictures; TOOL_SHOTS_ONLY=NAME makes only that one:
#     compiler, codemap, profile, build, cc, notification,
#     permission)
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
out=${1:-docs/pictures}
bin=$repo_root/mlx-out/bin
compiler=${MLX_COMPILER:-$bin/compiler/mlx4}
fail() { echo "tool_screenshots.sh: $*" >&2; exit 1; }
python3 -c "import PIL" 2> /dev/null || fail "needs Python with Pillow (pip install pillow)"
command -v xkbcli > /dev/null || fail "xkbcli is not installed"
for program in vector flux mlx-codemap mlx-profile mlx-cc kepler synapse beacon mlx-notify scope; do
    [[ -x "$bin/$program" ]] || fail "$bin/$program is missing (./mlx build)"
done

# (Short: the Wayland sockets' paths are at most 107 bytes.)
work=$(mktemp -d -t tools.XXXXXX)
trap '[[ -n "${KEEP_WORK:-}" ]] || rm -rf -- "$work"' EXIT
export XDG_RUNTIME_DIR="$work/runtime"
mkdir -m 700 "$XDG_RUNTIME_DIR"
mkdir -p "$work/home/.local/state" "$work/demo" "$out"
"$compiler" --quiet tools/wayland-test-host/main.mlx -o "$work/test-host"
xkbcli compile-keymap --layout us > "$work/us.xkb"

# What the tools are shown: a program with a mistake, the same without it,
# one in C.
cat > "$work/demo/orbit.mlx" << 'EOF'
const std = @import("std")

// Rounds a planet has made when Earth has made `years`.
fn rounds(days: usize, years: usize) -> usize {
    return years * 36525 / (days * 100)
}

pub fn main() -> u8 {
    const mercury: u8 = rounds(88, 100)
    return if mercury == 415 { 0 } else { 1 }
}
EOF
sed 's/mercury: u8/mercury: usize/' "$work/demo/orbit.mlx" > "$work/demo/fixed.mlx"
# (The compiler finds the standard library where it runs.)
ln -s "$repo_root/std" "$work/demo/std"
cat > "$work/demo/hello.c" << 'EOF'
#include <stdio.h>

int main(void)
{
    puts("Hello from C, built without gcc or clang");
    return 0;
}
EOF

# The shell in the terminal: this checkout's tools first in PATH, a short
# prompt, a home of its own.
cat > "$work/run" << EOF
#!/bin/sh
export HOME="$work/home" XDG_STATE_HOME="$work/home/.local/state" SHELL="$bin/flux"
export PATH="$bin:$bin/compiler:\$PATH" PS1='\$ '
cd "\$TOOL_DIRECTORY"
exec "$bin/vector" --columns 100 --rows 26 2> "$work/vector.log"
EOF
chmod +x "$work/run"

# NAME DIRECTORY WAIT COMMAND...: the commands typed one after another,
# WAIT milliseconds after each, and a picture of the terminal.
picture() {
    local name=$1 directory=$2 pause=$3
    shift 3
    [[ -z "${TOOL_SHOTS_ONLY:-}" || "$TOOL_SHOTS_ONLY" == "$name" ]] || return 0
    {
        printf 'wait 2500\n'
        for command in "$@"; do printf 'type %s\nenter\nwait %s\n' "$command" "$pause"; done
        printf 'shot %s\nclose\n' "$work/$name.ppm"
    } > "$work/$name.script"
    "$work/test-host" "host-$name" "$work/us.xkb" "$work/$name.script" > "$work/$name-host.log" 2>&1 &
    local host_pid=$!
    for _ in $(seq 1 50); do [[ -S "$XDG_RUNTIME_DIR/host-$name" ]] && break; sleep 0.1; done
    TOOL_DIRECTORY=$directory WAYLAND_DISPLAY="host-$name" timeout 300 "$bin/kepler" --verbose --no-fps --renderer cpu --xwayland none --socket "nested-$name" --run "$work/run" > "$work/$name-compositor.log" 2>&1 || true
    wait "$host_pid" || { cat "$work/$name-host.log" >&2; fail "the test host failed ($name)"; }
    local window
    window=$(sed -n 's/^window: \([0-9]*\)x\([0-9]*\) at \([0-9]*\),\([0-9]*\)$/\1 \2 \3 \4/p' "$work/$name-compositor.log" | sed -n 1p)
    [[ -n "$window" ]] || { cat "$work/$name-compositor.log" >&2; fail "the terminal's window did not show ($name)"; }
    # shellcheck disable=SC2086
    python3 - "$work/$name.ppm" "$out/tool-$name.png" $window << 'PY'
import sys
from PIL import Image
width, height, x, y = map(int, sys.argv[3:7])
# (From the top of the screen: the window moves down when the top bar
# comes.)
image = Image.open(sys.argv[1]).convert('RGB')
box = (max(x - 16, 0), 0, min(x + width + 16, image.width), min(y + height + 44, image.height))
image.crop(box).save(sys.argv[2], optimize=True)
PY
    echo "$out/tool-$name.png"
}

picture compiler "$work/demo" 1500 "mlx4 --quiet orbit.mlx -o orbit" "mlx4 --quiet fixed.mlx -o orbit" "./orbit && echo it is 415"
picture cc "$work/demo" 2000 "cat hello.c" "mlx-cc hello.c -o hello" "./hello"
picture codemap "$repo_root" 6000 "mlx-codemap find serveLeft" "mlx-codemap callers std/src/wayland/server.mlx:serviceClient" "mlx-codemap imports projects/desktop/lock/main.mlx"
picture profile "$repo_root" 9000 "mlx-profile mlx-out/bin/mlx-codemap json > /dev/null" "mlx-codemap hot | head -n 16"
picture build "$repo_root" 8000 "./mlx build --list 2>&1 | head -n 18"

# NAME COMMANDS: a session with a bus (synapse) that runs the shell lines
# COMMANDS, and a picture of the upper part of its screen.
helper() {
    local name=$1 commands=$2
    [[ -z "${TOOL_SHOTS_ONLY:-}" || "$TOOL_SHOTS_ONLY" == "$name" ]] || return 0
    printf '#!/bin/sh\nsleep 2\n%s\nsleep 20\n' "$commands" > "$work/$name.sh"
    chmod +x "$work/$name.sh"
    printf 'wait 7000\nshot %s\nclose\n' "$work/$name.ppm" > "$work/$name.script"
    "$work/test-host" "host-$name" "$work/us.xkb" "$work/$name.script" > "$work/$name-host.log" 2>&1 &
    local host_pid=$!
    for _ in $(seq 1 50); do [[ -S "$XDG_RUNTIME_DIR/host-$name" ]] && break; sleep 0.1; done
    env -i PATH="$bin:$PATH" HOME="$work/home" XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR" XDG_CONFIG_HOME="$work/home/.config" \
        XDG_DATA_DIRS="$work/none" WAYLAND_DISPLAY="host-$name" MLX_CANVAS=cpu \
        timeout 60 "$bin/synapse" --address "$XDG_RUNTIME_DIR/bus-$name" --run \
        "$bin/kepler" --backend nested --session --verbose --no-fps --renderer cpu --xwayland none --socket "nested-$name" \
        --run "$work/$name.sh" > "$work/$name-compositor.log" 2>&1 || true
    wait "$host_pid" || { cat "$work/$name-host.log" >&2; fail "the test host failed ($name)"; }
    python3 - "$work/$name.ppm" "$out/tool-$name.png" << 'PY'
import sys
from PIL import Image
image = Image.open(sys.argv[1]).convert('RGB')
image.crop((0, 0, image.width, 340)).save(sys.argv[2], optimize=True)
PY
    echo "$out/tool-$name.png"
}

apps=$repo_root/projects/desktop/apps
helper notification "beacon &
sleep 1
mlx-notify -t 0 -a Voyager -i $apps/Voyager.app/icon.png 'Download finished' 'orbits.pdf, 2.1 MB'
mlx-notify -t 0 -a Vector -i $apps/Vector.app/icon.png -A open=Open -A later=Later 'The build is done' 'mlx build: everything is current'"
helper permission "scope --ask voyager audio.record"
