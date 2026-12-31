#!/usr/bin/env bash
# The colour rules of Voyager's automatic dark mode, and the pass that
# applies them to a recording (projects/webkit/port/platform/graphics/mlx:
# MlxDarkColors.cpp, MlxDarkGround.cpp), without WebCore: builds the
# programs here with them and libSkia.a, by mlx-cc with the flags Skia is
# built with (projects/webkit/skia.mlx), and runs them. Needs
# `./mlx build webkit-skia`.
#
#   projects/webkit/tests/dark/colors.sh [--table | --times]
#                     [--toolchain DIR] [--skia LIBSKIA] [--work DIR]
#     (--table: what common colours become; --times: what the pass costs;
#     --toolchain: another mlx-out, its bin, include, lib and libc;
#     --skia: another libSkia.a; --work: the objects kept in DIR)
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
repo_root=$(cd "$here/../../../.." && pwd)
cd "$repo_root"
out=$repo_root/mlx-out
skia=""
work=""
mode=""
while [ $# -gt 0 ]; do
    case $1 in
        --table|--times) mode=$1 ;;
        --toolchain) out=$2; shift ;;
        --skia) skia=$2; shift ;;
        --work) work=$2; shift ;;
        *) echo "colors.sh: unknown argument $1" >&2; exit 2 ;;
    esac
    shift
done
[ -n "$skia" ] || skia=$out/webkit/lib/libSkia.a
if [ -z "$work" ]; then
    work=$(mktemp -d /tmp/mlx-webkit-dark.XXXXXX)
    trap 'rm -rf -- "$work"' EXIT
fi
mkdir -p "$work"

source=projects/webkit/upstream/Source/ThirdParty/skia
port=projects/webkit/port/platform/graphics/mlx
# (WebCore's name of Skia's headers.)
ln -sfn "$repo_root/$source/include" "$work/skia"
constant() { sed -n "s/^\\(pub \\)\\{0,1\\}const $1: \\[\\]const u8 = \"\\(.*\\)\"\$/\\2/p" projects/webkit/skia.mlx; }
read -ra flags <<< "$(constant DEFINES) $(constant PORTABLE)"
flags+=("-DSK_USER_CONFIG_HEADER=<WebKitSkiaConfig.h>" -std=c++23 -O2 "-I$source" "-I$work" "-I$out/include/mlx-freetype" "-I$out/include/mlx-zlib" -Iprojects/webkit/tests/skia "-I$port" "-I$out/webkit/mlx/generated")

compile() { # SOURCE: its object, made anew when the source or a header of the rules is newer
    local object
    object=$work/$(basename "$1").o
    if [ ! -e "$object" ] || [ "$1" -nt "$object" ] || [ "$port/MlxDarkColors.h" -nt "$object" ] || { [ -e "$port/MlxDarkGround.h" ] && [ "$port/MlxDarkGround.h" -nt "$object" ]; } || [ "$port/MlxDarkImages.h" -nt "$object" ]; then
        "$out/bin/mlx-cc" "${flags[@]}" -c "$1" -o "$object"
    fi
}
libraries=()
for name in freetype harfbuzz z png16 jpeg webp vulkan pixels; do libraries+=("$out/lib/libmlx$name.so"); done
link() { # PROGRAM OBJECT...
    "$out/bin/mlx-cc" -o "$work/$1" "${@:2}" "$skia" "${libraries[@]}" "-Wl,-rpath,$out/lib" "$out/lib/libmlxcpp.a" -lm
}

compile "$port/MlxDarkColors.cpp"
if [ "$mode" != --times ]; then
    compile "$here/colors.cpp"
    link colors "$work/colors.cpp.o" "$work/MlxDarkColors.cpp.o"
fi
if [ "$mode" = --table ]; then
    exec "$work/colors" --table
fi
objects=()
# (Skia's library asks for the port's own blur and pixel routines.)
for file in "$here/ground.cpp" "$port"/{MlxDarkGround,MlxDarkColors,SkiaBlurMlx,SkiaRoutinesMlx,SkiaPipelineMlx}.cpp; do
    compile "$file"
    objects+=("$work/$(basename "$file").o")
done
link ground "${objects[@]}"
if [ "$mode" = --times ]; then
    exec "$work/ground" --times
fi
failed=0
for name in colors ground; do
    if "$work/$name"; then
        echo "ok   the $name"
    else
        echo "FAIL the $name" >&2
        failed=1
    fi
done
exit $failed
