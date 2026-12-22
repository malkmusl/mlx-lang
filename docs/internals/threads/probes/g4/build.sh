#!/bin/bash
# usage: build.sh FILE.mlx: compiles next to the source with the tree's own
# compiler (mlx-out/bin/compiler/mlx4), prints the diagnostics
f="$1"; shift
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../../../../.." && pwd)"
out="$here/$(basename "$f" .mlx)"
rm -f "$out"
cd "$root"
nice -n 15 mlx-out/bin/compiler/mlx4 --quiet "$here/$(basename "$f")" -o "$out" "$@" > "$out.log" 2>&1
rc=$?
grep -E "error|warning|note:|help:" "$out.log" | sed "s#$here/##" | head -${LINES_MAX:-12}
echo "mlx4 rc=$rc"
