#!/usr/bin/env bash
# The kernel's waits on words of memory, alerts, events, stops and kills
# with several processors, on the host (no QEMU): the kernel's sources
# with the machine put out (tools/brix_host_kernel.py) under
# tests/threads/kernel_waits.mlx, whose head says what is held: what each
# call answers by the spec, a hand-over and an alert against everything
# that can come between, and random orders of the kernel's entries on 1
# to 8 processors, the same ones at every run.
#
#   tools/check_brix_waits.sh [RUNS [COMPILER]]
#
# RUNS: how many random runs (400). A run that fails says its number;
# mlx-out/brix-waits/kernel_waits N N T+1 makes run N alone and writes
# each step of its thread T.
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
runs=${1:-400}
compiler=${2:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
work=mlx-out/brix-waits
fail() { echo "FAIL $1" >&2; exit 1; }

rm -rf -- mlx-out/brix-waits
mkdir -p "$work/tree/tests/threads"
"$compiler" --quiet --target=x86_64-freestanding --depfile="$work/kernel.d" projects/brix/kernel/main.mlx -o "$work/kernel" || fail "the kernel does not build"
python3 tools/brix_host_kernel.py "$work/kernel.d" "$work/tree" || fail "the kernel's sources and tools/brix_host_kernel.py do not fit"
cp tests/threads/kernel_waits.mlx "$work/tree/tests/threads/"
"$compiler" --quiet "$work/tree/tests/threads/kernel_waits.mlx" -o "$work/kernel_waits" || fail "tests/threads/kernel_waits.mlx does not build"
status=0
"$work/kernel_waits" 1 "$runs" > "$work/kernel_waits.txt" 2>&1 || status=$?
cat "$work/kernel_waits.txt"
[[ $status -eq 13 ]] || fail "tests/threads/kernel_waits.mlx exited $status"
echo "ok   $runs random orders of the kernel's entries on 1 to 8 processors"
