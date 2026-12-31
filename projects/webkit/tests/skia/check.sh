#!/usr/bin/env bash
# The port's versions of Skia's raster routines, of its blur and of its
# raster pipeline's stages (projects/webkit/port/platform/graphics/mlx:
# SkiaRoutinesMlx.cpp, SkiaBlurMlx.cpp, SkiaPipelineMlx.cpp, with
# libmlxpixels.so) against
# Skia's portable ones: builds the sources here
# with them and libSkia.a, by mlx-cc with the flags Skia is built with
# (projects/webkit/skia.mlx), runs the program and compares what it prints
# with routines.expected. Needs `./mlx build webkit-skia`.
#
#   projects/webkit/tests/skia/check.sh [--times] [--toolchain DIR]
#                                       [--skia LIBSKIA] [--work DIR]
#     (--times: each routine's CPU time a pixel, before and after, instead;
#     --toolchain: another mlx-out, its bin, include, lib and libc;
#     --skia: another libSkia.a; --work: the objects kept in DIR)
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
repo_root=$(cd "$here/../../../.." && pwd)
cd "$repo_root"
out=$repo_root/mlx-out
skia=""
work=""
times=0
while [ $# -gt 0 ]; do
    case $1 in
        --times) times=1 ;;
        --toolchain) out=$2; shift ;;
        --skia) skia=$2; shift ;;
        --work) work=$2; shift ;;
        *) echo "check.sh: unknown argument $1" >&2; exit 2 ;;
    esac
    shift
done
[ -n "$skia" ] || skia=$out/webkit/lib/libSkia.a
if [ -z "$work" ]; then
    work=$(mktemp -d /tmp/mlx-webkit-skia.XXXXXX)
    trap 'rm -rf -- "$work"' EXIT
fi
mkdir -p "$work"

source=projects/webkit/upstream/Source/ThirdParty/skia
routines=projects/webkit/port/platform/graphics/mlx
# The flags of skia.mlx: its two strings of defines and its include paths.
constant() { sed -n "s/^\\(pub \\)\\{0,1\\}const $1: \\[\\]const u8 = \"\\(.*\\)\"\$/\\2/p" projects/webkit/skia.mlx; }
read -ra flags <<< "$(constant DEFINES) $(constant PORTABLE)"
flags+=("-DSK_USER_CONFIG_HEADER=<WebKitSkiaConfig.h>" -std=c++23 "-I$source" "-I$out/include/mlx-freetype" "-I$out/include/mlx-zlib" "-I$here" "-I$routines" "-I$work/include")

# The loops over pixels (projects/webkit/port/mlx/pixels.mlx) and their
# header, as the build makes them.
"$out/bin/mlx-cheaders" "$work/include" projects/webkit/port/mlx/api/MlxWebPixels.mlx
"$out/bin/compiler/mlx4" --quiet --plugin --stack-arena --soname=libmlxpixels.so projects/webkit/port/mlx/pixels.mlx -o "$work/libmlxpixels.so"

objects=()
compile() { # SOURCE [FLAG...]
    local object
    object=$work/$(basename "$1").o
    "$out/bin/mlx-cc" "${flags[@]}" "${@:2}" -c "$1" -o "$object"
    objects+=("$object")
}
compile "$here/routines.cpp"
compile "$here/blur.cpp"
compile "$here/pipeline.cpp"
compile "$routines/SkiaRoutinesMlx.cpp"
compile "$routines/SkiaBlurMlx.cpp"
compile "$routines/SkiaPipelineMlx.cpp"
# (Skia's engine under its other name: skia.mlx's sourceFlags(). In front
# of a libSkia.a that may still have it under its own.)
compile "$source/src/core/SkBlurEngine.cpp" -DGetRasterBlurEngine=SkiaRasterBlurEngine
# (And its pipeline in floats with the port's header.)
compile "$source/src/core/SkOpts.cpp" -DSK_ENABLE_OPTIMIZE_SIZE -include "$routines/MlxSkiaFloats.h"

libraries=()
for name in freetype harfbuzz z png16 jpeg webp vulkan; do libraries+=("$out/lib/libmlx$name.so"); done
"$out/bin/mlx-cc" -o "$work/routines" "${objects[@]}" "$skia" "${libraries[@]}" "$work/libmlxpixels.so" -Wl,-rpath,"$out/lib:$(cd "$work" && pwd)" "$out/lib/libmlxcpp.a" -lm

if [ "$times" -eq 1 ]; then
    exec "$work/routines" --times
fi
"$work/routines" > "$work/routines.out" || { cat "$work/routines.out"; echo "FAIL the port's Skia routines" >&2; exit 1; }
diff "$here/routines.expected" "$work/routines.out" || { echo "FAIL routines.expected" >&2; exit 1; }
echo "ok   the port's Skia routines paint what Skia's portable ones do"
