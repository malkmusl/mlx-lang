#!/bin/bash
# usage: build.sh FILE.mlx [extra mlx4 args]: compiles next to the source with
# the compiler of the worktree this file is in (mlx-out/bin/compiler/mlx4),
# prints the diagnostics; the full log stays in NAME.log when it fails
f="$1"; shift
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../../../../.." && pwd)"
out="$here/$(basename "$f" .mlx)"
rm -f "$out"
cd "$root"
nice -n 15 mlx-out/bin/compiler/mlx4 --quiet "$here/$(basename "$f")" -o "$out" "$@" > "$out.log" 2>&1
rc=$?
grep -E "error|warning|note:|help:" "$out.log" | sed "s#$here/##" | head -${LINES_MAX:-20}
[ $rc -eq 0 ] && rm -f "$out.log"
echo "mlx4 rc=$rc"
exit $rc
