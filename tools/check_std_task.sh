#!/usr/bin/env bash
# std.task's pool, its raw interface, what it adds to std, and std.task on
# it (docs/internals/threads/SMART-THREADS.md step 26; SMART-INTERFACE.md
# 5.1 and 5.1a), on Linux, each several times (a race shows in some runs
# only):
#   - 955 to 958, 960 to 970, 975 and 977 to 979 as they are, at -O0 and
#     -O2, and held to one processor;
#   - 955, 956, 958, 959, 965, 966, 968 and 970 under MLX_LEAK_CHECK=1: every
#     block given back, no bad free;
#   - the same under MLX_THREAD_CHECK=1: the debug runs find nothing in
#     them;
#   - the same under MLX_TASKS=1: the pool does the same work while its
#     tasks are shown (the picture itself: 990 to 992);
#   - threads/task_checks: the reports of a program that breaks in a task
#     (that it was one and where it was spawned, both arenas' sizes, whose
#     arena an address is in), of a forked child that joins a task of its
#     parent's other threads or waits for a crew's piece there, and what
#     the debug runs find: a followed address of an ended task's value, a
#     write to a freed block, a turn under a task that reads its values, a
#     task on another thread's scope. Each of those but the first ends
#     quietly without the variable; the first reads whatever stands there
#     by then.
# The fixtures of the language's rules for tasks, on pools of every size,
# are tests/run_tasks.sh's.
#
#   tools/check_std_task.sh [--runs N] [compiler]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
runs=3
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

pool="955_task_pool_jobs 956_task_scopes_cancel 957_task_pool_workers 958_task_ranges 960_task_pool_process 961_task_pool_straits 962_task_pool_storm 963_task_deque 964_task_one_processor 965_task_outcomes 966_task_cancel_waits 967_task_join_recursion 968_task_typed_storm 969_task_arena_retires 970_task_crew 975_task_grain_measured 977_task_crew_in_tasks 978_task_fork_at_first_scope 979_task_short_waits"
for test in $pool 959_shared_heap_cache; do
    for level in O0 O2; do
        "$compiler" --quiet "-$level" "tests/${test}_runtime.mlx" -o "$work/$test.$level" > "$work/$test.build" 2>&1 || fail "$test does not build at -$level" "$work/$test.build"
    done
done
"$compiler" --quiet tests/threads/task_checks.mlx -o "$work/task_checks" > "$work/task_checks.build" 2>&1 || fail "task_checks does not build" "$work/task_checks.build"

# run NAME STATUS [VARIABLE=VALUE...] PROGRAM ARGUMENT...: in an
# environment of these alone (std.leaks reads the first 8 KiB of it), the
# output in $work/NAME.out.
run() {
    local name=$1 expected=$2
    shift 2
    local status=0
    timeout 300 env -i PATH="$PATH" XDG_STATE_HOME="$work/state" XDG_RUNTIME_DIR="$work/runtime" "$@" > "$work/$name.out" 2>&1 < /dev/null || status=$?
    [[ $status -eq $expected ]] || fail "$name exited $status, not $expected" "$work/$name.out"
}

# says NAME PATTERN: a line of the output matches.
says() { grep -q -e "$2" "$work/$1.out" || fail "$1 does not say '$2'" "$work/$1.out"; }

one=$(taskset -pc $$ | sed 's/.*: //; s/[,-].*//')
run_index=0
while [[ $run_index -lt $runs ]]; do
    run_index=$((run_index + 1))
    for test in $pool; do
        for level in O0 O2; do run "$test.$level" 13 "$work/$test.$level"; done
        run "$test.one" 13 taskset -c "$one" "$work/$test.O2"
        run "$test.check" 13 MLX_THREAD_CHECK=1 "$work/$test.O2"
        run "$test.shown" 13 MLX_TASKS=1 "$work/$test.O2"
    done
    run cache 13 "$work/959_shared_heap_cache.O2"
    run cache.O0 13 "$work/959_shared_heap_cache.O0"
    for test in 955_task_pool_jobs 956_task_scopes_cancel 958_task_ranges 959_shared_heap_cache 965_task_outcomes 966_task_cancel_waits 968_task_typed_storm 970_task_crew; do
        run "$test.leaks" 13 MLX_LEAK_CHECK=1 "$work/$test.O2"
        says "$test.leaks" ': no leaks; '
    done

    for level in 0 1; do
        run crashed 132 MLX_THREAD_CHECK=$level "$work/task_checks" crashed
        says crashed '^  in a task'
        says crashed '^  at tests/threads/task_checks.mlx:[0-9]*:reachesBeyond+0x'
        says crashed '^  spawned at tests/support/task_raw.mlx:[0-9]*:spawn+0x'
        run sizes 132 MLX_THREAD_CHECK=$level "$work/task_checks" sizes
        says sizes "the values' arena is full: 64 KiB of values.*; in a parallel loop, which runs on a worker (an arena of 1 GiB) or on the thread whose scope or loop it is (64 KiB))$"
        says sizes '^  in a parallel loop$'
        says sizes '^  begun at tests/threads/task_checks.mlx:[0-9]*:loops+0x'
        run arena 139 MLX_THREAD_CHECK=$level "$work/task_checks" arena
        says arena "in the values' arena of thread [1-9][0-9]*$"
        run turns 13 MLX_THREAD_CHECK=$level "$work/task_checks" turns
        run boundary 13 MLX_THREAD_CHECK=$level "$work/task_checks" boundary
        run forked 13 MLX_THREAD_CHECK=$level "$work/task_checks" forked
        says forked ': failed: std.task: a forked child waits for a task that ran on another thread of its parent'
        run crew 13 MLX_THREAD_CHECK=$level "$work/task_checks" crew
        says crew ": failed: std.task: a forked child waits for work of its parent's threads"
        says crew ': failed: std.task: a forked child waits for a task that ran on another thread of its parent'
    done
    for name in block turn scope; do run "$name.quiet" 13 "$work/task_checks" $name; done
    # (What stands at an ended task's value is its thread's to use again:
    # the value still, or, where a worker ran the task, what the worker
    # placed there since. The program may read either, or follow it into
    # nothing; what it never reads without the checks is their poison.)
    status=0
    timeout 300 env -i PATH="$PATH" XDG_STATE_HOME="$work/state" XDG_RUNTIME_DIR="$work/runtime" "$work/task_checks" value > "$work/value.quiet.out" 2>&1 < /dev/null || status=$?
    [[ $status -eq 13 || $status -eq 4 || $status -eq 139 ]] || fail "value.quiet exited $status" "$work/value.quiet.out"
    ! grep -q '0xa5a5' "$work/value.quiet.out" || fail "value.quiet read the checks' poison" "$work/value.quiet.out"
    run value 139 MLX_THREAD_CHECK=1 "$work/task_checks" value
    says value '0xa5a5a5a5a5a5a5a5 is what'
    run block 1 MLX_THREAD_CHECK=1 "$work/task_checks" block
    says block ': failed: std.heap: a block was written after this thread freed it'
    says block '^  in a task'
    run turn 1 MLX_THREAD_CHECK=1 "$work/task_checks" turn
    says turn ': failed: std.thread: Turns.turn() while a task of this thread that was not joined'
    run scope 1 MLX_THREAD_CHECK=1 "$work/task_checks" scope
    says scope ': failed: std.task: a task is spawned on a scope of another thread'
done
echo "std.task: the pool, the typed interface on it, cancellation, loops and debug runs hold ($runs runs)"
