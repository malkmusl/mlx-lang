#!/usr/bin/env bash
# What pictures become on a page that is painted dark
# (projects/webkit/port/platform/graphics/mlx: MlxDarkImages.cpp,
# MlxDarkPixels.cpp), without WebCore: builds images.cpp with them and
# libSkia.a, by mlx-cc with the flags Skia is built with
# (projects/webkit/skia.mlx), and runs it. Needs `./mlx build webkit-skia`.
#
#   projects/webkit/tests/dark/images.sh [--times | --pictures DIR]
#                     [--toolchain DIR] [--skia LIBSKIA] [--work DIR]
#     (--times: what a look and a change cost; --pictures: each picture
#     before and after, written to DIR; --toolchain: another mlx-out, its
#     bin, include, lib and libc; --skia: another libSkia.a; --work: the
#     objects kept in DIR)
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
repo_root=$(cd "$here/../../../.." && pwd)
cd "$repo_root"
out=$repo_root/mlx-out
skia=""
work=""
arguments=()
while [ $# -gt 0 ]; do
    case $1 in
        --times) arguments=(--times) ;;
        --pictures) mkdir -p "$2"; arguments=(--pictures "$(cd "$2" && pwd)"); shift ;;
        --toolchain) out=$2; shift ;;
        --skia) skia=$2; shift ;;
        --work) work=$2; shift ;;
        *) echo "images.sh: unknown argument $1" >&2; exit 2 ;;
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

objects=()
# (Skia's library asks for the port's own blur and pixel routines.)
for file in "$port"/{MlxDarkColors,MlxDarkPixels,MlxDarkImages,SkiaBlurMlx,SkiaRoutinesMlx,SkiaPipelineMlx}.cpp "$here/images.cpp"; do
    object=$work/$(basename "$file").o
    objects+=("$object")
    stale=0
    for newer in "$file" "$port"/MlxDark{Colors,Ground,Images,Pixels}.h; do
        if [ "$newer" -nt "$object" ]; then stale=1; fi
    done
    if [ $stale -eq 1 ]; then "$out/bin/mlx-cc" "${flags[@]}" -c "$file" -o "$object"; fi
done
libraries=()
for name in freetype harfbuzz z png16 jpeg webp vulkan pixels; do libraries+=("$out/lib/libmlx$name.so"); done
"$out/bin/mlx-cc" -o "$work/images" "${objects[@]}" "$skia" "${libraries[@]}" "-Wl,-rpath,$out/lib" "$out/lib/libmlxcpp.a" -lm

if "$work/images" "${arguments[@]}"; then
    if [ "${arguments[0]:-}" != --times ]; then echo "ok   the pictures"; fi
else
    echo "FAIL the pictures" >&2
    exit 1
fi
