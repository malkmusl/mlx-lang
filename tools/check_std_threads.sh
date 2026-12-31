#!/usr/bin/env bash
# std under threads started by hand, before std has a thread API
# (docs/internals/threads/SMART-THREADS.md 4.2, step 6): the fixtures of
# tests/threads, on Linux, each run several times (a race shows in some
# runs only):
#   - crash_two_threads: two threads fail a runtime check at the same
#     moment; one whole report (one crashed line, one thread's frames),
#     one line kept in crashes.log, the exit status of the crash (132);
#   - crash_full_arena_thread and crash_full_arena_size: a thread fills
#     an arena of its own and then fails: one whole report that names the
#     arena as full (including the std.thread arena's actual size), while
#     a 64 KiB arena with room left reports a bounds check, not exhaustion,
#     and says the worker's own context, not the main thread's;
#     each has the thread's frames and one line in crashes.log, 132;
#   - heap_large_threads: 16 threads take and give back large blocks of
#     std.heap, 10^5 rounds: with the heap told of the threads (it keeps
#     freed mappings), under MLX_LEAK_CHECK=1 (every block noted, the
#     counts exact, nothing kept), and on the main thread alone (each
#     free unmaps its block, as before there were threads);
#   - watched_forked: a program whose heap is watched makes 40 children
#     while another thread writes the snapshot over and over; each child
#     writes one of its own and ends;
#   - heap_keep_sparse: the keep in a process told of a thread: a sparse
#     48 MiB block given back and taken again stays as resident as a
#     fresh one (no mapping above 2 MiB is kept, since a kept one is
#     cleared whole), and a 2 MiB block is kept and handed out zeroed;
#   - tinypage_threads: eight threads take and give back tiny-page blocks
#     from the first touch of the region on; the empty pages a process
#     with threads keeps, and the 64 a process without keeps;
#   - thread_turns_raw: std.turns on a thread that shares the main
#     thread's arena releases nothing; the main thread's turns release;
#     and so when the thread is the first to locate the arena
#     (thread_turns_raw child-first);
#   - thread_turns: std.thread.Turns releases only the calling thread's
#     arena, on both the main thread and a std.thread worker;
#   - sync_park: std.sync's parking lot, grants and cancels racing;
#   - thread_identity_foreign: current(), parkRecord() and the closure's
#     hook on the main thread, a std thread and a thread on another's
#     arena;
#   - threadlocal_threads: tests/186 through spawnRaw, two threads
#     counting in their own threadlocal at once, the main's untouched;
#   - thread_control: the calling thread's set of processors (held to
#     each of its processors in turn, four threads held at once, a set
#     of none refused), its name in the system's lists and its times;
#   - thread_churn (once): 200,000 threads one after the other on one
#     pair, then 200,000 alternating arenas of 64 KiB and 4 GiB on two;
#   - diagnostics_threads: two threads ask framesOn at once with
#     MLX_FRAMES=1, and both are answered true; two threads note GPU
#     devices of two names while a third reads the record under gpuLock,
#     and no read sees a name of both (diagnostics_threads gpu).
#
#   tools/check_std_threads.sh [--runs N] [compiler]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
runs=5
compiler=
while [[ $# -gt 0 ]]; do
    case $1 in
        --runs) runs=$2; shift 2 ;;
        *) compiler=$1; shift ;;
    esac
done
compiler=${compiler:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
fail() { echo "FAIL $1" >&2; [[ -f "${2:-}" ]] && cat "$2" >&2; exit 1; }

for fixture in crash_two_threads crash_full_arena_thread crash_full_arena_size heap_large_threads watched_forked heap_keep_sparse tinypage_threads thread_turns_raw thread_turns diagnostics_threads sync_lock_stress sync_park thread_spawn_raw thread_identity_foreign threadlocal_threads thread_control thread_churn; do
    "$compiler" --quiet "tests/threads/$fixture.mlx" -o "$work/$fixture" > "$work/$fixture.build" 2>&1 || fail "$fixture does not build" "$work/$fixture.build"
done

# run NAME STATUS [VARIABLE=VALUE...] PROGRAM ARGUMENT...: the program run
# in an environment of these alone (std.leaks reads the first 8 KiB of
# the environment for MLX_LEAK_CHECK), with its state and runtime
# directories in the work directory; its output in $work/NAME.out.
run() {
    local name=$1 expected=$2
    shift 2
    local status=0
    timeout 300 env -i PATH="$PATH" XDG_STATE_HOME="$work/state" XDG_RUNTIME_DIR="$work/runtime" "$@" > "$work/$name.out" 2>&1 < /dev/null || status=$?
    [[ $status -eq $expected ]] || fail "$name exited $status, not $expected" "$work/$name.out"
}

# How many lines of FILE match PATTERN (0 when none).
count() { grep -c -e "$1" "$2" || true; }

run_index=0
while [[ $run_index -lt $runs ]]; do
    run_index=$((run_index + 1))

    run crash "132" "$work/crash_two_threads"
    [[ $(count ': crashed: illegal instruction' "$work/crash.out") -eq 1 ]] || fail "run $run_index: not one crash line" "$work/crash.out"
    first=$(count ':firstFails+0x' "$work/crash.out")
    second=$(count ':secondFails+0x' "$work/crash.out")
    [[ $((first + second)) -eq 1 ]] || fail "run $run_index: the report does not name one thread's function" "$work/crash.out"
    [[ $(count '^  from tests/threads/crash_two_threads.mlx:[0-9]*:worker+0x' "$work/crash.out") -eq 1 ]] || fail "run $run_index: the thread's entry is not among the frames" "$work/crash.out"
    [[ $(count . "$work/state/mlx/crashes.log") -eq $((4 * run_index - 3)) ]] || fail "run $run_index: crashes.log does not have a line a run" "$work/state/mlx/crashes.log"

    run full 132 "$work/crash_full_arena_thread"
    [[ $(count ": crashed: illegal instruction (the values' arena is full" "$work/full.out") -eq 1 ]] || fail "run $run_index: the full arena's report does not say so" "$work/full.out"
    [[ $(count "never given back, a loop that does not release its turns with std.thread.Turns)" "$work/full.out") -eq 1 ]] || fail "run $run_index: the thread arena's report does not name std.thread.Turns" "$work/full.out"
    [[ $(count '^  from tests/threads/crash_full_arena_thread.mlx:[0-9]*:worker+0x' "$work/full.out") -eq 1 ]] || fail "run $run_index: the thread's entry is not among the full arena's frames" "$work/full.out"
    [[ $(count . "$work/state/mlx/crashes.log") -eq $((4 * run_index - 2)) ]] || fail "run $run_index: crashes.log does not have a line for the full arena" "$work/state/mlx/crashes.log"

    run full-size 132 "$work/crash_full_arena_size"
    [[ $(count ": crashed: illegal instruction (the values' arena is full: 64 MiB of values" "$work/full-size.out") -eq 1 ]] || fail "run $run_index: the report does not name the thread arena's size" "$work/full-size.out"
    [[ $(count "never given back, a loop that does not release its turns with std.thread.Turns)" "$work/full-size.out") -eq 1 ]] || fail "run $run_index: the sized arena's report does not name std.thread.Turns" "$work/full-size.out"
    [[ $(count '^  from tests/threads/crash_full_arena_size.mlx:[0-9]*:worker+0x' "$work/full-size.out") -eq 1 ]] || fail "run $run_index: the thread's entry is not among the sized arena's frames" "$work/full-size.out"
    [[ $(count . "$work/state/mlx/crashes.log") -eq $((4 * run_index - 1)) ]] || fail "run $run_index: crashes.log does not have a line for the sized arena" "$work/state/mlx/crashes.log"

    run small-arena 132 "$work/crash_full_arena_size" small
    [[ $(count ": crashed: illegal instruction (a failed runtime check" "$work/small-arena.out") -eq 1 ]] || fail "run $run_index: a small arena with room left is reported as full" "$work/small-arena.out"
    [[ $(count '^  at tests/threads/crash_full_arena_size.mlx:[0-9]*:worker+0x' "$work/small-arena.out") -eq 1 ]] || fail "run $run_index: the small arena's worker is not the faulting frame" "$work/small-arena.out"
    [[ $(sed -n 2p "$work/small-arena.out") == "  while reading tests/threads/worker.data:7" ]] || fail "run $run_index: the report does not say the worker's own context" "$work/small-arena.out"
    [[ $(sed -n 3p "$work/small-arena.out") =~ ^\ \ on\ thread\ [1-9][0-9]*\ \"filler\"$ ]] || fail "run $run_index: the report does not name the thread" "$work/small-arena.out"
    [[ $(count '^  on thread [1-9][0-9]* "filler"$' "$work/full-size.out") -eq 1 ]] || fail "run $run_index: the full arena's report does not name the thread" "$work/full-size.out"
    [[ $(count . "$work/state/mlx/crashes.log") -eq $((4 * run_index)) ]] || fail "run $run_index: crashes.log does not have a line for the small arena check" "$work/state/mlx/crashes.log"

    run heap 13 "$work/heap_large_threads"
    [[ $(count '^heap_large_threads: 16 threads, 100000 rounds, kept [1-9][0-9]* mappings' "$work/heap.out") -eq 1 ]] || fail "run $run_index: the threads' heap says otherwise" "$work/heap.out"
    run heap-leaks 13 MLX_LEAK_CHECK=1 "$work/heap_large_threads"
    [[ $(count '^heap_large_threads: 16 threads, 100000 rounds, kept 0 mappings (0 KiB), noted 100000 allocations and 100000 frees$' "$work/heap-leaks.out") -eq 1 ]] || fail "run $run_index: the leak run's counts are not exact" "$work/heap-leaks.out"
    run heap-alone 13 "$work/heap_large_threads" single
    [[ $(count '^heap_large_threads: the main thread alone, 100000 rounds, kept 0 mappings (0 KiB)$' "$work/heap-alone.out") -eq 1 ]] || fail "run $run_index: the main thread's heap says otherwise" "$work/heap-alone.out"

    run watched-forked 13 "$work/watched_forked"

    run keep 13 "$work/heap_keep_sparse"
    [[ $(count '^heap_keep_sparse: a 48 MiB block taken again, [0-9]* KiB more resident; a 2 MiB block kept and handed out again zeroed$' "$work/keep.out") -eq 1 ]] || fail "run $run_index: the keep says otherwise" "$work/keep.out"

    run tiny 13 "$work/tinypage_threads"
    run tiny-alone 13 "$work/tinypage_threads" alone
    [[ $(count '^tinypage_threads: the main thread alone, 2048 empty pages, 64 kept$' "$work/tiny-alone.out") -eq 1 ]] || fail "run $run_index: the tiny pages alone keep other than 64" "$work/tiny-alone.out"

    run turns 13 "$work/thread_turns_raw"
    run turns-child 13 "$work/thread_turns_raw" child-first
    run thread-turns 13 "$work/thread_turns"
    [[ $(count '^thread_turns: main and worker turns release only their own arenas$' "$work/thread-turns.out") -eq 1 ]] || fail "run $run_index: std.thread.Turns released another thread's arena" "$work/thread-turns.out"

    run frames 13 MLX_FRAMES=1 "$work/diagnostics_threads"
    run gpu 13 "$work/diagnostics_threads" gpu

    run sync 13 "$work/sync_lock_stress"
    run spawn 13 "$work/thread_spawn_raw"
    run park 13 "$work/sync_park"
    run identity 13 "$work/thread_identity_foreign"
    run threadlocal 13 "$work/threadlocal_threads"
    run control 13 "$work/thread_control"
done
# Once: 400,000 threads take a few seconds.
run churn 13 "$work/thread_churn"
echo "ok   two threads failing at once: one report, of one thread ($runs runs)"
echo "ok   a thread that fills its own arena and fails: one whole report ($runs runs)"
echo "ok   std.thread arena size in a full-arena crash report ($runs runs)"
echo "ok   16 threads on the heap's large blocks: kept, counted exactly under the leak check, and alone as before ($runs runs)"
echo "ok   a watched program's children, made while another thread writes what is allocated, write and end too ($runs runs)"
echo "ok   the keep: a sparse 48 MiB block taken again as resident as a fresh one, a 2 MiB block kept and zeroed ($runs runs)"
echo "ok   8 threads on the tiny pages from their first touch; the empty pages kept with threads and without ($runs runs)"
echo "ok   std.turns on a thread sharing the main arena releases nothing, also when it locates first ($runs runs)"
echo "ok   std.thread.Turns releases only the calling thread's arena ($runs runs)"
echo "ok   std.sync: 8 threads, 800,000 rounds of one Lock, one Once run once ($runs runs)"
echo "ok   std.thread.spawnRaw: arenas of their own, the sizes asked, kept pairs, 2,000 threads one after the other ($runs runs)"
echo "ok   std.sync's parking lot: 8 waiters, grants and cancels racing, exactly one of them wins each wait ($runs runs)"
echo "ok   who a thread is: the main thread and a thread on another's arena foreign, a std thread's block through current() and the closure's hook ($runs runs)"
echo "ok   two spawnRaw threads count in their own threadlocal at once, the main thread's as it left it ($runs runs)"
echo "ok   std.thread's setAffinity, setName and times: a thread held to a processor is there, a name read back, the time grows ($runs runs)"
echo "ok   200,000 threads one after the other on one pair, then 200,000 alternating 64 KiB and 4 GiB arenas on two more, each threadlocal fresh"
echo "ok   std.diagnostics: framesOn asked by two threads at once answers both; the GPU record read whole under gpuLock ($runs runs)"
