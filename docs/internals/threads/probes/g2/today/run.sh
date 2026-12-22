#!/bin/bash
# usage: run.sh FILE.mlx [extra mlx4 args]
# Builds one probe with the worktree's own mlx4 (nice -n 15), into the
# scratch directory, prints the diagnostics, runs the program under a
# 60-second bound and prints its exit status. Nothing is written here.
f="$1"; shift
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../../../../../.." && pwd)"
scratch="${G2_SCRATCH:-/tmp/claude-0/s/469101752725/scratchpad/gates/g2}"
mkdir -p "$scratch"
name="$(basename "$f" .mlx)"
out="$scratch/$name${SUFFIX:-}"
rm -f "$out"
cd "$root"
nice -n 15 mlx-out/bin/compiler/mlx4 --quiet "$here/$name.mlx" -o "$out" "$@" > "$out.log" 2>&1
rc=$?
grep -E "error|warning|note:|help:" "$out.log" | sed "s#$here/##" | head -${LINES_MAX:-12}
echo "mlx4 rc=$rc"
if [ -x "$out" ]; then timeout 60 nice -n 15 "$out"; echo "exit=$?"; fi
