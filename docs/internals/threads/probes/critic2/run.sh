#!/bin/bash
# usage: run.sh FILE.mlx [extra mlx4 args]   -- compiles from the repository root, prints diagnostics, runs, prints the exit code
f="$1"; shift
here="$(cd "$(dirname "$0")" && pwd)"
out="$here/$(basename "$f" .mlx).out"
rm -f "$out"
cd /home/user/mlx-lang
mlx-out/bin/compiler/mlx4 --quiet "$here/$(basename "$f")" -o "$out" "$@" > "$out.log" 2>&1
rc=$?
grep -E "error|warning|note:|help:" "$out.log" | sed "s#$here/##" | head -${LINES_MAX:-12}
echo "mlx4 rc=$rc"
if [ -x "$out" ]; then "$out"; echo "exit=$?"; fi
