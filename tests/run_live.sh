#!/usr/bin/env bash
# std.live and std.live_read with the self-hosted compiler:
# tests/support/live_program.mlx makes its live segment, writes frames,
# samples, allocations, a snapshot and names into it and reads them back
# with a reader as a watcher would; it laps the frame ring and checks that
# a fresh reader starts at the oldest frame still there, never one torn.
#
#   tests/run_live.sh [compiler]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

"$compiler" --quiet tests/support/live_program.mlx -o "$work/live_program"
status=0
"$work/live_program" > "$work/live.out" 2>&1 || status=$?
if [[ $status -eq 13 ]]; then
    echo "ok   live: segment written and read back, ring lapped"
else
    echo "FAIL live: live_program exited $status"
    sed 's/^/     /' "$work/live.out"
    exit 1
fi
