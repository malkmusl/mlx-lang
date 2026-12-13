#!/usr/bin/env bash
# Makes the README's pictures of Nebula with `nebula --script` (no
# window; each picture is a frame drawn into memory):
#
#   projects/nebula/screenshots/make.sh [OUTDIR]
#
# OUTDIR is this directory when not given. The compiler is
# mlx-out/bin/compiler/mlx4, or MLX_COMPILER. Each picture is made with
# its own HOME and settings, so the settings of whoever runs this do
# not show in them.
#
#   painting.png         strokes, a rectangle and an ellipse (1280 x 800)
#   filter-menu.png      the Filter menu open from the header over a stroke
#   german-selection.png an elliptic selection being made, in German
#   header-light.png     the light theme in the window brixOS gives Nebula
#                        on its 1024 x 768 screen (1020 x 642): two
#                        documents' tabs in the header, one with changes,
#                        the brush's options across the window
#   header-narrow.png    the least window (720 x 480) in German: the menu
#                        button, the strip of titles under the header
#
# brixos.png, Nebula on brixOS's desktop in QEMU, is a screen dump of
# tools/check_brix_nebula.sh: NEBULA_SHOTS=DIR tools/check_brix_nebula.sh
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
out=${1:-$here}
compiler=${MLX_COMPILER:-$root/mlx-out/bin/compiler/mlx4}
[[ -x $compiler ]] || { echo "make.sh: no compiler at $compiler" >&2; exit 2; }
mkdir -p "$out"
out=$(cd "$out" && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

"$compiler" --quiet "$root/projects/nebula/main.mlx" -o "$work/nebula"

# Plays the script on standard input with THEME (dark or light).
play() {
    local theme=$1 run
    run=$(mktemp -d "$work/run.XXXX")
    mkdir -p "$run/config/mlx" "$run/home"
    printf '[General]\ntheme = %s\n' "$theme" > "$run/config/mlx/nebula.conf"
    cat > "$run/a.script"
    if ! (cd "$run" && env -i PATH="$PATH" HOME="$run/home" XDG_CONFIG_HOME="$run/config" LANG=en_US.UTF-8 \
            timeout 120 "$work/nebula" --script a.script) > "$run/log" 2>&1; then
        echo "make.sh: the script failed" >&2
        cat "$run/log" >&2
        exit 1
    fi
}

play dark <<EOF
size 1280 800
new 1200 800 FFFFFF
tool brush
color 2040C0
drag 300 310 900 350 24
tool rectangle
color E04060
drag 350 430 600 610 12
tool ellipse
color 30A050
drag 650 430 900 630 12
tool brush
color 8030C0
drag 320 650 950 700 24
pointer 950 700
shot $out/painting.png
EOF

play dark <<EOF
size 1280 800
new 1200 800 FFFFFF
tool brush
color 2040C0
drag 300 310 900 410 24
pointer 1100 760
key F10
key Right
key Right
key Right
key Right
key Right
key Right
shot $out/filter-menu.png
EOF

play dark <<EOF
size 1280 800
german
new 1200 800 FFFFFF
tool brush
color E04060
drag 300 310 900 410 24
tool selectellipse
pointer 400 260
press
pointer 600 380
pointer 800 510
shot $out/german-selection.png
release
EOF

play light <<EOF
size 1020 642
new 800 600 FFFFFF
new 640 480 FFFFFF
tool brush
color 2040C0
drag 300 350 580 370 24
pointer 900 630
shot $out/header-light.png
EOF

play dark <<EOF
size 720 480
german
new 800 600 FFFFFF
tool brush
color 2040C0
drag 260 300 460 320 16
key F10
key Right
key Right
key Right
shot $out/header-narrow.png
EOF
echo "pictures in $out"
