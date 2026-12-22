#!/bin/bash
# usage: build.sh FILE.mlx [extra mlx4 args]: compiles with the checkout's own
# compiler, under nice; the program and its log go to $OUT (default: next to
# the source); prints diagnostics
f="$1"; shift
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../../../../.." && pwd)"
dir="${OUT:-$here}"
mkdir -p "$dir"
out="$dir/$(basename "$f" .mlx)${SUFFIX:-}"
rm -f "$out"
cd "$here"
nice -n 15 "$root/mlx-out/bin/compiler/mlx4" --quiet "$here/$(basename "$f")" -o "$out" "$@" > "$out.log" 2>&1
rc=$?
grep -E "error|warning|note:|help:" "$out.log" | sed "s#$here/##" | head -${LINES_MAX:-12}
echo "mlx4 rc=$rc"
