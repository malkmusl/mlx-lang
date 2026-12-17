#!/usr/bin/env bash
# Builds mlxlibcpp (compiler/libcpp): the C++ standard library for mlx-cc,
# as a static library mlx-cc links into every C++ program by itself.
#
#   tools/build_mlxlibcpp.sh [options]
#     --out DIR        where to put it (default: mlx-out/libcpp)
#     --compiler PATH  the Mlx compiler (default: tools/ensure_compiler.sh)
#
# Builds, into DIR:
#   libmlxcpp.a    the library (new and delete, std::string, iostream),
#                  found by mlx-cc through MLX_CC_LIB=DIR, next to the
#                  compiler as lib/, or in /usr/local/lib/mlx-cc/lib
#   mlx-cc, mlx-ld, mlx-ar the tools that built it (mlx-ld, which
#                  mlx-cc runs for its links, beside it)
#   libc/, include/mlxlibc  mlxlibc (tools/build_mlxlibc.sh) and its
#                  headers made by mlx-cheaders, where this mlx-cc finds
#                  them: the C library its programs link against unless
#                  --host-libc
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"

out=mlx-out/libcpp
compiler=""
while [[ $# -gt 0 ]]; do
    case $1 in
    --out) out=$2; shift ;;
    --compiler) compiler=$2; shift ;;
    -h|--help) sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
    *) echo "build_mlxlibcpp.sh: unknown argument $1 (see --help)" >&2; exit 2 ;;
    esac
    shift
done
[[ -n "$compiler" ]] || compiler=$(tools/ensure_compiler.sh)
mkdir -p "$out/obj"

"$compiler" --quiet compiler/cc/main.mlx -o "$out/mlx-cc"
"$compiler" --quiet compiler/ld/main.mlx -o "$out/mlx-ld"
"$compiler" --quiet compiler/cc/ar.mlx -o "$out/mlx-ar"
"$compiler" --quiet compiler/cc/cheaders.mlx -o "$out/mlx-cheaders"
tools/build_mlxlibc.sh --compiler "$compiler" --out "$out/libc" > /dev/null
"$out/mlx-cheaders" "$out/include/mlxlibc" compiler/libc/api/*.mlx > /dev/null
export MLX_CC_INCLUDE="$repo_root/compiler/cc/include"
objects=()
for source in compiler/libcpp/*.cpp; do
    name=$(basename "$source" .cpp)
    "$out/mlx-cc" -c -o "$out/obj/$name.o" "$source"
    objects+=("$out/obj/$name.o")
done
rm -f "$out/libmlxcpp.a"
"$out/mlx-ar" rcs "$out/libmlxcpp.a" "${objects[@]}"
