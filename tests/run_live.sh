#!/usr/bin/env bash
# std.live and std.live_read with the self-hosted compiler:
# tests/support/live_program.mlx makes its live segment, writes frames,
# samples, allocations, a snapshot and names into it and reads them back
# with a reader as a watcher would; it laps the frame ring and checks that
# a fresh reader starts at the oldest frame still there, never one torn.
# Then std.live's check points, on a clock 100 times as fast
# (MLX_LIVE_TEST_CLOCK): the segment made after a second alive, the
# watcher's bits turning toggles on and (without a heartbeat) off, a forked
# child's own segment (with the page a child sees zeroed, and without it,
# as on brixOS); and MLX_PROFILE turning the profile on from the
# start; and std.diagnostics' frames, which a watcher's FRAMES bit turns on
# and off, into the segment, a later GPU time as a second entry. Last the
# main thread's sampler: a watcher's PROFILE bit gives samples named at the
# check points (the functions the program spent its time in), sleeps the
# signal cuts short still sleep their time, the bit off adds none; and a
# forked child of a program started with MLX_PROFILE=1 samples into its own
# segment. Then memory: a watcher's MEMORY bit starts std.leaks from that
# moment, through the heap's allocator kept before it; the blocks from
# before are counted, not said as invalid frees; the blocks taken after
# are in the segment's snapshot and allocation ring with the function
# that asked; and without the bit nothing is seen and nothing said.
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

status=0
MLX_LIVE_TEST_CLOCK=100 "$work/live_program" checkpoints > "$work/checkpoints.out" 2>&1 || status=$?
if [[ $status -eq 13 ]]; then
    MLX_LIVE_TEST_CLOCK=100 "$work/live_program" branch > "$work/branch.out" 2>&1 || status=$?
fi
if [[ $status -eq 13 ]]; then
    MLX_LIVE_TEST_CLOCK=100 MLX_PROFILE=1 "$work/live_program" flags > "$work/flags.out" 2>&1 || status=$?
fi
if [[ $status -eq 13 ]]; then
    echo "ok   live: created after a second, toggled by the control word and the flags"
else
    echo "FAIL live: live_program's check points exited $status"
    sed 's/^/     /' "$work/checkpoints.out" "$work"/branch.out "$work"/flags.out 2>/dev/null || true
    exit 1
fi

status=0
MLX_LIVE_TEST_CLOCK=100 XDG_RUNTIME_DIR="$work" "$work/live_program" frames > "$work/frames.out" 2>&1 || status=$?
if [[ $status -eq 13 ]]; then
    echo "ok   live: frames"
else
    echo "FAIL live: live_program frames exited $status"
    sed 's/^/     /' "$work/frames.out"
    exit 1
fi

status=0
MLX_LIVE_TEST_CLOCK=100 "$work/live_program" profile > "$work/profile.out" 2>&1 || status=$?
if [[ $status -eq 13 ]]; then
    MLX_LIVE_TEST_CLOCK=100 MLX_PROFILE=1 "$work/live_program" profile_fork > "$work/profile_fork.out" 2>&1 || status=$?
fi
if [[ $status -eq 13 ]]; then
    echo "ok   live: profile"
else
    echo "FAIL live: live_program's profile exited $status"
    sed 's/^/     /' "$work/profile.out" "$work"/profile_fork.out 2>/dev/null || true
    exit 1
fi

status=0
MLX_LIVE_TEST_CLOCK=100 XDG_RUNTIME_DIR="$work" "$work/live_program" memory > "$work/memory.out" 2>&1 || status=$?
if [[ $status -eq 13 && -s "$work/memory.out" ]]; then status=1; fi
if [[ $status -eq 13 ]]; then
    MLX_LIVE_TEST_CLOCK=100 XDG_RUNTIME_DIR="$work" "$work/live_program" memory_unwatched > "$work/memory_unwatched.out" 2>&1 || status=$?
    if [[ $status -eq 13 && -s "$work/memory_unwatched.out" ]]; then status=2; fi
fi
if [[ $status -eq 13 ]]; then
    echo "ok   live: memory from the moment of watching"
else
    echo "FAIL live: live_program's memory exited $status (1, 2: it said something)"
    sed 's/^/     /' "$work/memory.out" "$work"/memory_unwatched.out 2>/dev/null || true
    exit 1
fi
