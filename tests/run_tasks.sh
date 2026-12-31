#!/usr/bin/env bash
# Tasks and scopes (docs/internals/threads/SMART-THREADS.md, step 21, L6a;
# spec/00-language/threads.xml; spec/04-stdlib/task.xml): std.task, what a
# task's body may capture, and what a program that runs tasks is held to.
#
# A fixture says itself what it expects, as those of tests/run_blocks.sh
# do: a line of tests/threads/NAME.mlx that ends in
#
#     // expect MLX-E7006: words      or      // expect MLX-W7001: words
#
# must be reported at that line, as an error or as a warning, with that
# code and those words in its message.
#
#   - refused: every expected error is reported, no error stands at any
#     other line of the file, the compiler's exit status is not 0, and it
#     says the same at -O0 and at -O3;
#   - warned: the program compiles with exactly the expected warnings, the
#     same at every level, and exits 13;
#   - runs, at -O0, -O2 and -O3: compiled without a word, exit 13, with
#     the pool of threads std chooses; and the one of -O2 again with one
#     worker, with seven, held to one processor, in a debug run
#     (MLX_THREAD_CHECK=1) and watched for blocks nobody gave back
#     (MLX_LEAK_CHECK=1), three times each: a race shows in some runs only.
#     It compiles without a word for brixOS, and for aarch64, where the
#     tasks run each at its spawn (std/src/task/run.mlx);
#   - traps, at the same levels: compiled without a word, ended by its
#     crash report with the reason given here, and not by a status of its
#     own;
#   - reports: what std.crash says of a program that breaks in a task or a
#     loop (tests/threads/task_reports.mlx): the line of the program the
#     task was spawned at or the loop begun, by whatever thread it ran;
#   - in_std: refused for what a task or a Safe Thread reaches in std: the
#     errors stand at std's places, name the entry at the fixture's line
#     marked `// here: refused` and no other, and there is one for each
#     place that is given here; `--report=threads` lists the same places and
#     refuses nothing;
#   - the tag of a union is looked at in a program that runs tasks and in
#     no other (the trap is `ud1` with the reason 2: 0f b9 c2).
#
# Safe Threads (step 22; Scope.thread, std.thread.Thread) are the last part,
# with their own words for what is asked of them:
#
#   - threads: as runs, and the program of -O2 again in a debug run, in one
#     watched for blocks nobody gave back, with a pool of one worker and
#     of seven and held to one processor, three times each; compiled for
#     brixOS without a word;
#   - thread_forked: a forked child that waits for its parent's Safe Thread
#     ends with a report;
#   - work_forked: a forked child of a program with work beside its loop
#     (std.task's Works) leaves or cancels it and goes on; one that closes
#     the works ends with a report;
#   - thread_std_reach, and task_std_libraries for what a task calls:
#     compiled for both systems without a word, and `--report=threads` has
#     no place of std's for them;
#   - late: ended with status 70 and the report of a thread that would not
#     stop.
#
#   tests/run_tasks.sh [compiler]
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q), and after it
# the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
failures=0
t=tests/threads

pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

# expectations FILE KIND LETTER: what the compiler said about FILE (in
# $work/said) against the file's `// expect MLX-LETTER` lines: every
# expected KIND (error, warning) is there, and none stands at a line that
# expects none. Prints what is wrong; status 0 when nothing is.
expectations() {
    local file=$1 kind=$2 letter=$3 wrong=0 number code words line
    while IFS= read -r line; do
        number=${line%%:*}
        line=${line#*// expect MLX-}
        code=${line%%: *}
        words=${line#*: }
        if ! grep -F -- "$file:$number:" "$work/said" | grep -F -- "$kind: MLX-$code: " | to_end grep -qF -- "$words"; then
            echo "     $file:$number: expected $kind MLX-$code: $words"
            wrong=1
        fi
    done < <(grep -n "// expect MLX-$letter" "$file")
    while IFS= read -r line; do
        number=${line#"$file":}
        number=${number%%:*}
        # (The line that ends a refused compile, at the file's start, and
        # the one a function with an error in it ends with, at its name.)
        if [[ $number == 1 ]] && grep -qE ':1:1: error: MLX-E4001: (declaration type|function body) could not be resolved$' <<< "$line"; then continue; fi
        if grep -qE ': error: MLX-E4001: semantic analysis failed in function$' <<< "$line"; then continue; fi
        if ! sed -n "${number}p" "$file" | to_end grep -q "// expect MLX-$letter"; then
            echo "     not expected: $line"
            wrong=1
        fi
    done < <(grep -F -- "$file:" "$work/said" | grep -F ": $kind: " | grep "^$file:" || true)
    return $wrong
}

# refused NAME: tests/threads/NAME.mlx is refused with exactly its
# expected errors, at every level.
refused() {
    local name=$1 file=$t/$1.mlx report level good=1
    if "$compiler" --quiet "$file" -o "$work/refused" > "$work/said" 2>&1; then
        fail "$name compiled; it is to be refused"
        return
    fi
    if ! report=$(expectations "$file" error E); then
        echo "$report"
        good=0
    fi
    for level in -O0 -O3; do
        "$compiler" --quiet "$level" "$file" -o "$work/refused" > "$work/said-again" 2>&1 || true
        if ! cmp -s "$work/said" "$work/said-again"; then
            echo "     the compiler says something else at $level"
            good=0
        fi
    done
    if [[ $good -eq 1 ]]; then pass "$name: refused, $(grep -c '// expect MLX-E' "$file") expected error(s)"; else fail "$name"; fi
}

# warned NAME: tests/threads/NAME.mlx compiles with exactly its expected
# warnings, none of them in another file, and exits 13.
warned() {
    local name=$1 file=$t/$1.mlx level report status good
    for level in -O0 -O2 -O3; do
        status=0
        good=1
        "$compiler" --quiet "$level" "$file" -o "$work/$name$level" > "$work/said" 2>&1 || status=$?
        if [[ $status -ne 0 ]]; then
            fail "$name $level: the compiler exited $status and said: $(cat "$work/said")"
            continue
        fi
        if ! report=$(expectations "$file" warning W); then
            echo "$report"
            good=0
        fi
        if grep -F ': warning: ' "$work/said" | to_end grep -qv "^$file:"; then
            echo "     a warning in another file: $(grep -F ': warning: ' "$work/said" | grep -v "^$file:")"
            good=0
        fi
        "$work/$name$level" || status=$?
        if [[ $status -ne 13 ]]; then
            echo "     the program exited $status"
            good=0
        fi
        if [[ $good -eq 1 ]]; then pass "$name $level: $(grep -c '// expect MLX-W' "$file") expected warning(s), exit 13"; else fail "$name $level"; fi
    done
}

# built NAME LEVEL: tests/threads/NAME.mlx compiles without a word.
built() {
    local name=$1 level=$2 status=0 output
    output=$("$compiler" --quiet "$level" "$t/$name.mlx" -o "$work/$name$level" 2>&1) || status=$?
    if [[ $status -ne 0 || -n "$output" ]]; then
        fail "$name $level: the compiler exited $status and said: $output"
        return 1
    fi
}

# runs NAME: tests/threads/NAME.mlx compiles without a word and exits 13,
# whatever threads run its tasks.
runs() {
    local name=$1 level status
    for level in -O0 -O2 -O3; do
        if ! built "$name" "$level"; then continue; fi
        status=0
        "$work/$name$level" || status=$?
        if [[ $status -eq 13 ]]; then pass "$name $level"; else fail "$name $level exited $status"; fi
    done
    if [[ -x "$work/$name-O2" ]]; then on_every_pool "$name" "$work/$name-O2"; fi
    for level in x86_64-brixos aarch64-linux; do
        status=0
        "$compiler" --quiet --target="$level" "$t/$name.mlx" -o "$work/other" > "$work/said" 2>&1 || status=$?
        if [[ $status -eq 0 && ! -s "$work/said" ]]; then pass "$name for $level"; else fail "$name for $level: the compiler exited $status and said: $(cat "$work/said")"; fi
    done
}

# on_every_pool NAME PROGRAM: PROGRAM exits 13 on pools of every kind, and
# gives back every block of the heap: for that its main is run by another,
# which watches the heap and asks at the end. (A clean environment:
# std.leaks reads the first 8 KiB of it.) Two hold owners in an array or in
# a struct without a deinit, which gives up nothing, in a task or not
# (ownership.xml, AutomaticDeinitialization): they leave exactly those.
left_by() {
    case $1 in
        owner_array_moved_into_task_runtime) echo 2 ;;
        task_owns_moved_capture_runtime) echo 1 ;;
        *) echo 0 ;;
    esac
}
one=$(taskset -pc $$ | sed 's/.*: //; s/[,-].*//')
on_every_pool() {
    local name=$1 program=$2 good=1 turn how status ran left
    left=$(left_by "$name")
    cat > "$work/watched.mlx" <<EOF
const crash = @import("std.crash")
const leaks = @import("std.leaks")
const fixture = @import("$(realpath --relative-to="$work" "$t/$name.mlx")")
pub fn main() -> u8 {
    _ = crash.install()
    leaks.mark()
    const code = fixture.main()
    if leaks.report() != $left || leaks.problemCount() != 0 { return 97 }
    return code
}
EOF
    if ! "$compiler" --quiet -O2 "$work/watched.mlx" -o "$work/watched" > "$work/pool.out" 2>&1; then
        fail "$name with its heap watched does not compile: $(head -c 600 "$work/pool.out")"
        return
    fi
    for turn in 1 2 3; do
        for how in MLX_TASK_WORKERS=1 MLX_TASK_WORKERS=7 one MLX_THREAD_CHECK=1 MLX_LEAK_CHECK=1; do
            status=0
            ran=$program
            if [[ $how == MLX_LEAK_CHECK=1 ]]; then ran=$work/watched; fi
            if [[ $how == one ]]; then
                timeout 120 taskset -c "$one" "$program" > "$work/pool.out" 2>&1 || status=$?
            else
                timeout 120 env -i PATH="$PATH" XDG_STATE_HOME="$work/state" XDG_RUNTIME_DIR="$work/runtime" "$how" "$ran" > "$work/pool.out" 2>&1 || status=$?
            fi
            if [[ $status -ne 13 ]]; then
                echo "     $how: exited $status: $(head -c 600 "$work/pool.out")"
                good=0
            elif [[ $how == MLX_LEAK_CHECK=1 && $left -eq 0 ]] && ! grep -q ': no leaks; ' "$work/pool.out"; then
                echo "     $how: $(head -c 600 "$work/pool.out")"
                good=0
            fi
        done
    done
    if [[ $good -eq 1 ]]; then pass "$name on every pool"; else fail "$name on every pool"; fi
}

# traps NAME WORDS: tests/threads/NAME.mlx compiles without a word and ends
# with the crash report, which says WORDS and names the file.
traps() {
    local name=$1 words=$2 level status output
    for level in -O0 -O2 -O3; do
        if ! built "$name" "$level"; then continue; fi
        status=0
        output=$("$work/$name$level" 2>&1) || status=$?
        if [[ $status -ne 0 && $status -ne 13 && "$output" == *"$words"* && "$output" == *"$t/$name.mlx:"* ]]; then
            pass "$name $level: ends with \"$words\""
        else
            fail "$name $level exited $status and said: $output"
        fi
    done
}

# reports CASE WORDS...: tests/threads/task_reports.mlx, told CASE, ends
# with a crash report that has every WORDS (a pattern) in a line, on pools
# of several sizes, and says that it was in a task or a loop and that this
# was spawned or begun at the line marked `here: CASE`.
reports() {
    local case=$1 level how turn words line status good
    shift
    line=$(grep -n "here: $case\$" "$t/task_reports.mlx" | cut -d: -f1)
    for level in -O0 -O2; do
        good=1
        for how in 0 1 6 1 6; do
            status=0
            timeout 60 env -i XDG_STATE_HOME="$work/state" XDG_RUNTIME_DIR="$work/runtime" MLX_TASK_WORKERS="$how" "$work/task_reports$level" "$case" > "$work/said" 2>&1 || status=$?
            [[ $status -ge 128 && $status -lt 192 ]] || { echo "     with $how workers it exited $status"; good=0; }
            for words in '^  in a \(task\|parallel loop\)' "^  \(spawned\|begun\) at $t/task_reports.mlx:.* at $t/task_reports.mlx:$line\$" "$@"; do
                if ! grep -q -e "$words" "$work/said"; then
                    echo "     with $how workers it does not say '$words': $(head -c 900 "$work/said")"
                    good=0
                fi
            done
        done
        if [[ $good -eq 1 ]]; then pass "the report of a break in a task: $case $level"; else fail "the report of a break in a task: $case $level"; fi
    done
}

# ---------------------------------------------------------------------------
# Scopes and tasks: results, errors, cancelling, the arena, the sugar.
runs task_scope_sum_runtime
runs task_sugar_runtime
runs task_scope_helper_runtime
runs task_view_with_scope_runtime
runs task_generic_runtime
runs task_result_owner_runtime
runs task_plain_values_runtime
runs task_error_cancels_runtime
runs task_error_handled_runtime
runs task_cancel_before_start_runtime
runs task_arena_runtime
runs task_allocates_runtime
traps task_joined_twice_trap "std.task: a task was joined that had been joined already"
traps task_joined_long_ago_trap "std.task: a task was joined that had been joined already"

# ---------------------------------------------------------------------------
# A program that breaks in a task. (An arena of 64 KiB has room for some
# bytes less than 64 KiB of values; a worker's for 1 GiB.)
if built task_reports -O0 && built task_reports -O2; then
    reports task ': crashed: arithmetic exception$'
    reports loop ': crashed: arithmetic exception$'
    reports reduce ': crashed: arithmetic exception$'
    reports arena "the values' arena is full: 64 KiB of values.*; in a parallel loop, which runs on a worker (an arena of 1 GiB) or on the thread whose scope or loop it is (64 KiB))$"
    reports deep 'the stack ran out, a recursion without end?' ' tasks deep on this stack$'
fi

# ---------------------------------------------------------------------------
# The loops, against the same work done one after another.
runs parallel_for_tiles_runtime
runs parallel_chunks_buffer_runtime
runs parallel_map_blur_runtime
runs reduce_combine_pure_runtime
traps parallel_chunks_size_zero_trap "std.task.parallel_chunks: the size of a piece is 0"
traps parallel_map_overlap_trap "std.task.parallel_map: the source and the target overlap"

# ---------------------------------------------------------------------------
# What a body captures, and how long it stands still.
runs task_captures_runtime
runs param_alias_capture_runtime
runs capture_alias_values_runtime
runs task_spawn_in_defer_runtime
runs capture_view_inner_block_runtime
runs owner_array_moved_into_task_runtime
runs task_owns_moved_capture_runtime
runs task_local_mutex_runtime
runs scope_moves_outer_runtime
runs task_reads_list_runtime
runs view_captures_runtime
warned w7001_large_capture
refused e4016_task_param
refused e4016_task_param_generic
refused e4016_free_spawn
refused e4016_capture_block
refused e6001_no_extent_moves
refused e6001_shared_inside_extent
refused e6002_spawn_move_in_loop
refused e6007_handle_escapes
refused e6007_task_returns_borrow
refused e6008_capture_inner_block
refused e6008_capture_view
refused e6009_capture_kinds
refused e6009_var_shared_capture
refused e6009_byvalue_owner_param_captured
refused e6009_mixed_struct_in_each
refused e7006_capture_slice
refused e7006_capture_view
refused e7006_capture_given_view
refused e7006_result_local
refused e7006_map_nonplain
refused e7006_borrow_inside_extent
refused e7006_work_beside_captures
refused e7006_view_with_scope
refused e6008_view_with_scope
# (A program's own module at a path that ends as std.task's does, with a
# sealed type of its own that comes first, hides no scope.)
mkdir -p "$work/second/std/src"
cat > "$work/second/std/src/task.mlx" <<'EOF'
pub const First = @sealed(@noncopy(struct) { n: u64
    fn deinit(self: *Self) -> void { } })
EOF
cat > "$work/second/main.mlx" <<'EOF'
const own = @import("./std/src/task.mlx")
const First = own.First
const task = @import("std.task")
const sync = @import("std.sync")
const shared = @import("std.shared")
fn reads(s: *const task.Scope, p: @immutable(*const u64)) -> void { _ = s.spawn(u64) { return p.* } }
fn run() -> !void {
    try task.scope(void) |s| {
        const frozen = try sync.freeze(u64, shared.heap, 5)
        reads(s, frozen.get())
    }
}
pub fn main() -> u8 {
    @discardError(run())
    return 0
}
EOF
if "$compiler" --quiet "$work/second/main.mlx" -o "$work/refused" > "$work/said" 2>&1; then
    fail "a second module std/src/task.mlx hides std.task's scope"
elif grep -qF 'main.mlx:10:25: error: MLX-E7006: a view of `frozen` cannot be given to a function along with the scope' "$work/said"; then
    pass "a second module std/src/task.mlx hides no scope"
else
    fail "a second module std/src/task.mlx: the compiler said: $(cat "$work/said")"
fi
refused e7013_scope_literal

# ---------------------------------------------------------------------------
# What a program that runs tasks is held to, in what it reaches.
# in_std NAME KIND TARGET PLACES...: tests/threads/NAME.mlx is refused for
# TARGET, by errors MLX-E7008 at std's places alone, of the entry of its
# marked line (KIND: task, thread) alone, among them each of PLACES ("PATH
# VARIABLE").
in_std() {
    local name=$1 kind=$2 target=$3 place good=1 line others
    shift 3
    line=$(grep -n '// here: refused' "$t/$name.mlx" | cut -d: -f1)
    if "$compiler" --quiet --target="$target" "$t/$name.mlx" -o "$work/refused" > "$work/said" 2>&1; then
        fail "$name compiled; it is to be refused"
        return
    fi
    for place in "$@"; do
        if ! grep "^${place% *}:" "$work/said" | grep -F ': error: MLX-E7008: ' | to_end grep -qF -- " reaches global \`${place#* }\` "; then
            echo "     no error at ${place% *} for \`${place#* }\`"
            good=0
        fi
    done
    others=$(grep -F ': error: ' "$work/said" | grep -vF ": error: MLX-E7008: $kind \`$t/$name.mlx:$line:$kind\` reaches global " || true)
    if [[ -n "$others" ]]; then
        echo "     not expected: $others"
        good=0
    fi
    if [[ $good -eq 1 ]]; then pass "$name: refused at $(grep -cF ': error: ' "$work/said") place(s) of std"; else fail "$name"; fi
}

refused e7008_task_global
refused e7008_work_beside_reach
refused e7008_threadlocal_address
refused e7008_hook_variable
refused e7008_reduce_combine
refused e7008_address_ways
refused e7008_written_through_address
refused e7008_reached_ways
refused e7008_atomic_const_view
refused e7008_shared_parts
refused e7008_extern_export
refused e7012_foreign_call
in_std e7008_task_std_global task x86_64-linux "std/src/diagnostics.mlx frameCount" "std/src/diagnostics.mlx frameStarted"
in_std e7008_task_std_global task x86_64-brixos "std/src/diagnostics.mlx frameCount" "std/src/diagnostics.mlx frameStarted"
runs globals_never_written_runtime
runs read_through_address_runtime
runs shared_under_lock_runtime
runs std_libraries_runtime
warned w6002_regime_unreachable
refused e6002_regime
refused e6002_regime_ways
refused e7015_turns_in_task
refused e7015_turn_in_scope
runs task_allocates_runtime

# ---------------------------------------------------------------------------
# The rules against deadlocks (step 25, L8; spec/00-language/threads.xml,
# "Deadlocks"), and the traps behind them for what the compiler was told.
refused e7016_join_under_guard
refused e7016_parallel_under_guard
refused e7016_block_under_guard
refused e7016_drop_under_guard
refused e7016_extern_export
refused e7017_relock
refused e7017_order_through_call
refused e7017_bounded_under_leaf
refused e7018_channel_in_task
refused e7018_pipeline_of_tasks
refused e7018_drop_in_task
refused e7018_mark_hides_wait
refused e7018_unmarked_raw_wait
refused e7018_wait_inside_unsafe
runs mutex_counter_runtime
runs mutex_early_unlock_runtime
runs nested_parallel_runtime
traps join_under_hidden_guard_trap "std.sync: a wait for tasks while a typed lock is held (level 3)"
traps task_waits_hidden_trap "std.task: a task waits for another thread"
# (What a guard is, on which they stand.)
refused e6001_guard_after_deinit
refused e6002_guard_discarded
refused e6007_guard_escapes
refused e7006_send_guard

# ---------------------------------------------------------------------------
runs tagged_union_check_runtime
runs tagged_union_plain
traps tagged_union_wrong_tag_trap "a member of a tagged union was read while its tag is another member's"

# A program's bytes, one after another with a space around each.
bytes_of() { od -An -v -tx1 "$1" | tr -s ' \n' ' '; }
for level in -O0 -O2 -O3; do
    if [[ ! -x "$work/tagged_union_plain$level" || ! -x "$work/tagged_union_wrong_tag_trap$level" ]]; then
        fail "the tag check $level: a program is missing"
        continue
    fi
    plain=$(bytes_of "$work/tagged_union_plain$level")
    kept=$(bytes_of "$work/tagged_union_wrong_tag_trap$level")
    if [[ "$plain" == *" 0f b9 c2 "* ]]; then
        fail "the tag check $level: it is in a program without tasks"
    elif [[ "$kept" != *" 0f b9 c2 "* ]]; then
        fail "the tag check $level: it is not in a program that runs tasks"
    else
        pass "the tag check $level: in the program that runs tasks and not in the other"
    fi
done

# What is refused is listed for who looks for all of it, and nothing is
# refused then.
for name in e7008_task_std_global e7008_task_global; do
    path=$t/$name.mlx
    variable=total
    if [[ $name == e7008_task_std_global ]]; then path=std/src/diagnostics.mlx variable=frameCount; fi
    report=$("$compiler" --quiet --report=threads $t/$name.mlx 2> "$work/said") || report="failed: $report"
    if [[ "$report" == *"E7008 $path:"*" reaches global \`$variable\` (written at \`$path:"*" places reach a variable that is written" && ! -s "$work/said" ]]; then
        pass "--report=threads lists what $name is refused for"
    else
        fail "--report=threads says of $name: $(head -3 "$work/said") $(head -c 600 <<< "$report")"
    fi
done

# ---------------------------------------------------------------------------
# Safe Threads.

# threads NAME: tests/threads/NAME.mlx compiles without a word, for brixOS
# too, and exits 13 whatever processors, workers and checks there are. (A
# clean environment where std.leaks is asked: it reads the first 8 KiB.)
threads() {
    local name=$1 level how turn status good=1 processor
    for level in -O0 -O2 -O3; do
        if ! built "$name" "$level"; then continue; fi
        status=0
        timeout 120 "$work/$name$level" || status=$?
        if [[ $status -eq 13 ]]; then pass "$name $level"; else fail "$name $level exited $status"; fi
    done
    [[ -x "$work/$name-O2" ]] || return 0
    processor=$(taskset -pc $$ | sed 's/.*: //; s/[,-].*//')
    for turn in 1 2 3; do
        for how in MLX_THREAD_CHECK=1 MLX_LEAK_CHECK=1 MLX_TASK_WORKERS=1 MLX_TASK_WORKERS=7 one; do
            status=0
            if [[ $how == one ]]; then
                timeout 120 taskset -c "$processor" "$work/$name-O2" > "$work/how.out" 2>&1 || status=$?
            else
                timeout 120 env -i PATH="$PATH" XDG_STATE_HOME="$work/state" XDG_RUNTIME_DIR="$work/runtime" "$how" "$work/$name-O2" > "$work/how.out" 2>&1 || status=$?
            fi
            if [[ $status -ne 13 ]]; then
                echo "     $how: exited $status: $(head -c 600 "$work/how.out")"
                good=0
            elif [[ $how == MLX_LEAK_CHECK=1 && -s "$work/how.out" ]] && ! grep -q ': no leaks; ' "$work/how.out"; then
                echo "     $how: $(head -c 600 "$work/how.out")"
                good=0
            fi
        done
    done
    if [[ $good -eq 1 ]]; then pass "$name: debug run, no leaks, one worker, seven, one processor"; else fail "$name in another surrounding"; fi
    status=0
    "$compiler" --quiet --target=x86_64-brixos "$t/$name.mlx" -o "$work/other" > "$work/said" 2>&1 || status=$?
    if [[ $status -eq 0 && ! -s "$work/said" ]]; then pass "$name for brixOS"; else fail "$name for brixOS: the compiler exited $status and said: $(cat "$work/said")"; fi
}

# late NAME WORDS...: tests/threads/NAME.mlx ends with status 70 and a
# report that has every WORDS, and names the line marked `// here: deaf`
# as the one the thread was started at.
late() {
    local name=$1 level status good words line
    shift
    line=$(grep -n '// here: deaf' "$t/$name.mlx" | cut -d: -f1)
    for level in -O0 -O2 -O3; do
        if ! built "$name" "$level"; then continue; fi
        status=0
        good=1
        timeout 60 "$work/$name$level" > "$work/said" 2>&1 || status=$?
        for words in "$@"; do
            if ! grep -qF -- "$words" "$work/said"; then
                echo "     it does not say '$words'"
                good=0
            fi
        done
        if ! grep -q "^  the thread was started at $t/$name.mlx:.* at $t/$name.mlx:$line\$" "$work/said"; then
            echo "     it does not say that the thread was started at line $line"
            good=0
        fi
        if [[ $status -eq 70 && $good -eq 1 ]]; then pass "$name $level: status 70 and the report"; else fail "$name $level exited $status and said: $(head -c 900 "$work/said")"; fi
    done
}

threads thread_two_ends_runtime
threads thread_error_unjoined_runtime
threads scope_body_cancelled_in_receive_runtime
threads thread_captures_runtime
threads thread_cancel_waits_runtime
threads thread_allocates_runtime
threads thread_guide_runtime
threads turn_beside_threads_runtime
threads callbacks_beside_threads_runtime
threads thread_std_waits_runtime
for name in thread_std_reach task_std_libraries; do
    for target in x86_64-linux x86_64-brixos; do
        report=$("$compiler" --quiet --target=$target --report=threads $t/$name.mlx 2>&1) || report="failed: $report"
        if [[ "$report" == "tasks: 0 places reach a variable that is written" ]] && "$compiler" --quiet --target=$target $t/$name.mlx -o "$work/reach" > "$work/said" 2>&1 && [[ ! -s "$work/said" ]]; then
            pass "$name for $target: it may use what it uses of std"
        else
            fail "$name for $target: $(head -c 900 <<< "$report")"
        fi
    done
done
late thread_stop_deadline 'std.task: the thread "deaf" (' 'still runs 60 ms after it was asked to stop (Options.stopMs)' 'the thread that listens ended'
for level in -O0 -O2 -O3; do
    if ! built thread_forked "$level"; then continue; fi
    status=0
    timeout 60 "$work/thread_forked$level" > "$work/said" 2>&1 || status=$?
    if [[ $status -eq 13 && $(grep -c 'failed: std.task: a forked child waits for a Safe Thread of its parent' "$work/said") -eq 2 ]]; then
        pass "thread_forked $level: a child that joins one, and one that ends its scope, end with the report"
    else
        fail "thread_forked $level exited $status and said: $(head -c 900 "$work/said")"
    fi
done
for level in -O0 -O2 -O3; do
    if ! built work_forked "$level"; then continue; fi
    status=0
    timeout 60 "$work/work_forked$level" > "$work/said" 2>&1 || status=$?
    if [[ $status -eq 13 && $(grep -c 'failed: std.task: a forked child waits for a task that ran on another thread of its parent' "$work/said") -eq 1 ]]; then
        pass "work_forked $level: work beside a loop in a program that forks: a child that leaves it or cancels it goes on, one that closes the works ends with the report, the parent has its value"
    else
        fail "work_forked $level exited $status and said: $(head -c 900 "$work/said")"
    fi
done
traps thread_joined_twice_trap "std.thread: a thread was joined that had been joined already"
refused e6001_thread_captures
refused e7006_thread_captures
refused e7006_thread_handle
refused e7006_turns_of_another_thread
refused e7013_turns_made_by_hand
refused e7006_thread_view
refused e7008_thread_global
refused e7008_drop_entry
refused e7011_thread_handle
refused e7012_thread_foreign
in_std e7008_thread_timeline thread x86_64-linux "std/src/diagnostics.mlx frameCount" "std/src/diagnostics.mlx frameStarted" "std/src/diagnostics.mlx framesWritten"
in_std e7008_thread_upcall thread x86_64-brixos "std/bootstrap/os/upcalls.mlx handlers" "std/bootstrap/os/upcalls.mlx handled" "std/bootstrap/os/upcalls.mlx entries" "std/bootstrap/os/upcalls.mlx owner"

# Where std has no threads a program that starts one is refused in words.
if "$compiler" --quiet --target=aarch64-linux $t/thread_two_ends_runtime.mlx -o "$work/other" > "$work/said" 2>&1; then
    fail "Scope.thread compiled for aarch64"
elif grep -qF 'MLX-E5003: Scope.thread: std has no threads on this architecture' "$work/said"; then
    pass "Scope.thread for aarch64: refused, std has no threads there"
else
    fail "Scope.thread for aarch64: $(head -c 600 "$work/said")"
fi

if [[ $failures -ne 0 ]]; then
    echo "run_tasks.sh: $failures failure(s)"
    exit 1
fi
echo "run_tasks.sh: all checks passed"
