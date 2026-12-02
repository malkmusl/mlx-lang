#!/usr/bin/env bash
# (S), single-thread speed (docs/internals/threads/SMART-THREADS.md 4.0):
# what a single-threaded program costs, in instructions run in user mode,
# never in wall time. This is its Linux-host half:
#
#   1. the instrument: `mlx-profile --count` on tests/threads/known_count's
#      program, whose instructions are known one by one (its first thread,
#      a child and a thread): the counts must be those;
#   2. tests/threads/single_speed.mlx operation by operation: each
#      operation counted in a run with PASSES passes and in one with none,
#      the instructions of one pass the difference divided by PASSES (it
#      must divide: every pass the same), held against
#      tools/single_thread_speed.expected and SMART-RUNTIME.md 8.1's
#      budget: an allocation and its free in a small class, a turn, a
#      descriptor call (file) and the loop itself no instruction more; a
#      large block, a lock or once pass at most two more; sql's mutex at
#      most ten more (the identity lookup). Fewer is said, and passes;
#   3. the large workloads (mlx4 building itself) only where the host has
#      a processor's counter: by single steps they take days (4.4 x 10^9
#      instructions at about 45 us a step).
#
# Counted by single steps (no counter: /sys/bus/event_source/devices lists
# no processor), an iteration of a repeated string instruction is a step
# (std's block moves are rep movsb: the larger classes' zeroing), and a
# processor's counter counts the instruction once; so the expected file
# keeps the numbers of each method apart ("steps", "counter"), and a host
# is held against those of its own method.
#
# The brixOS half (step 1's user cycles read with sysinfo before and after
# single_speed and mlx4 building itself, at -smp 1 -icount shift=0) is not
# in this script yet: those counters come with step 1.
#
#   tools/check_single_thread_speed.sh [--record] [compiler]
#
# --record writes the expected file's lines of this host's method from
# this run (its passes from the table below). The single-step counts take
# about two minutes; no count depends on the load of the machine.
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"

record=0
if [[ "${1:-}" == --record ]]; then
    record=1
    shift
fi
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
expected=tools/single_thread_speed.expected

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
fail() { echo "FAIL $1" >&2; [[ -f "${2:-}" ]] && cat "$2" >&2; exit 1; }

"$compiler" --quiet tools/profile/main.mlx -o "$work/mlx-profile"
"$compiler" --quiet tests/threads/known_count.mlx -o "$work/known_count"
"$compiler" --quiet tests/threads/single_speed.mlx -o "$work/single_speed"

# The count line of `mlx-profile --count` (the program's output before it).
count_of() { awk '/^mlx-profile: [0-9]+ instructions in user mode/ { print $2 }' "$1"; }

# 1. The instrument.
"$work/known_count" "$work/known" > "$work/known.txt"
"$work/mlx-profile" --count "$work/known" > "$work/known.count" 2>&1 || fail "mlx-profile --count did not count the known program" "$work/known.count"
total=$(count_of "$work/known.count")
[[ -n "$total" ]] || fail "mlx-profile --count said no count" "$work/known.count"
first=$(awk '/^first thread: / { print $3 }' "$work/known.txt")
string=$(awk '/^first thread: / { sub(/^\(/, "", $8); print $8 }' "$work/known.txt")
child=$(awk '/^child: / { print $2 }' "$work/known.txt")
thread=$(awk '/^thread: / { print $2 }' "$work/known.txt")
steps=$(awk '/^steps: / { print $2 }' "$work/known.txt")
instructions=$(awk '/^instructions: / { print $2 }' "$work/known.txt")
if grep -q 'by single steps' "$work/known.count"; then
    method=steps
    want="mlx-profile: $steps instructions in user mode, by single steps ($((first + string)) in the program's first thread, $((child + thread)) in the 2 threads and processes it started)"
    grep -qxF "$want" "$work/known.count" || fail "the known program is not counted right: expected \"$want\"" "$work/known.count"
    echo "ok   mlx-profile --count by single steps: the known program's $((first + string)) instructions in its first thread (a rep movsb of $string bytes $string of them), $child in its child, $thread in its thread"
else
    method=counter
    # (A counter may see a few instructions about the exec: 0.1% at most.)
    awk -v got="$total" -v want="$instructions" 'BEGIN { d = got - want; if (d < 0) d = -d; exit !(d * 1000 <= want) }' \
        || fail "the processor's counter says $total instructions for the known program's $instructions" "$work/known.count"
    echo "ok   mlx-profile --count by the processor's counter: $total instructions for the known program's $instructions"
fi

# 2. single_speed, operation by operation.
# The passes counted on this host (single_speed's own passes, the plan's,
# are for a run as a whole: 2,000 a class is about 3 x 10^8 steps here).
passes_for() {
    case $1 in
    small-16|small-32|small-48|small-64|small-96|small-128|small-192|small-256|small-384|small-512|small-768) echo 20 ;;
    small-1024|small-1536|small-2048|small-3072|small-4096) echo 5 ;;
    small-*) echo 2 ;;
    large-*) echo 20 ;;
    *) echo 200 ;;
    esac
}
# SMART-RUNTIME.md 8.1: the instructions a pass may take above the
# numbers recorded.
budget_for() {
    case $1 in
    large-*|lock|once) echo 2 ;;
    sql-mutex) echo 10 ;;
    *) echo 0 ;;
    esac
}
# Instructions of a run of single_speed OPERATION PASSES (six digits). At
# the addresses of every such run (--fixed-addresses): std.turns' begin
# reads /proc/self/maps a character at a time (a digit a to f takes
# more instructions than 0 to 9), so the turn's run moves with where the
# kernel put the program's memory: 36,000 to 36,156 instructions in ten
# runs of `turn 0` at random addresses, 36,228 in every run at the fixed
# ones. No other run moves, and no pass.
run_count() {
    local name=$1 passes=$2 out
    out="$work/run-$name-$passes"
    "$work/mlx-profile" --count --fixed-addresses "$work/single_speed" "$name" "$(printf '%06d' "$passes")" > "$out" 2>&1 || fail "single_speed $name $passes failed" "$out"
    count_of "$out"
}

"$work/single_speed" list > "$work/operations"
: > "$work/measured"
started=$SECONDS
while read -r name _; do
    if [[ $record -eq 1 ]]; then
        passes=$(passes_for "$name")
    else
        passes=$(awk -v m="$method" -v n="$name" '$1 == m && $2 == n { print $3 }' "$expected")
        [[ -n "$passes" ]] || fail "$expected has no line \"$method $name\" (record with --record)"
    fi
    none=$(run_count "$name" 0)
    with=$(run_count "$name" "$passes")
    difference=$((with - none))
    if [[ $method == steps && $((difference % passes)) -ne 0 ]]; then
        fail "$name: $difference instructions in $passes passes, not the same in every pass"
    fi
    echo "$method $name $passes $(( (difference + passes / 2) / passes ))" >> "$work/measured"
done < "$work/operations"
echo "     counted $(wc -l < "$work/measured") operations in $((SECONDS - started)) s"

if [[ $record -eq 1 ]]; then
    {
        echo "# (S) on a Linux host: tests/threads/single_speed.mlx operation by operation,"
        echo "# the instructions of one pass in user mode (mlx-profile --count; \"steps\":"
        echo "# by single steps, \"counter\": by the processor's counter), written by"
        echo "# tools/check_single_thread_speed.sh --record at the commit below."
        echo "# A line: method, operation, passes counted, instructions a pass."
        echo "commit $(git rev-parse --short=9 HEAD 2> /dev/null || echo unknown)"
        if [[ -f "$expected" ]]; then awk -v m="$method" '$1 != "commit" && $1 != "#" && $1 != m' "$expected"; fi
        cat "$work/measured"
    } > "$work/expected"
    mv "$work/expected" "$expected"
    echo "ok   recorded $(wc -l < "$work/measured") operations of the \"$method\" method in $expected"
else
    status=0
    while read -r _ name passes count; do
        recorded=$(awk -v m="$method" -v n="$name" '$1 == m && $2 == n { print $4 }' "$expected")
        budget=$(budget_for "$name")
        if [[ $count -eq $recorded ]]; then
            printf 'same %-12s %8d instructions a pass\n' "$name" "$count"
        elif [[ $count -lt $recorded ]]; then
            printf 'less %-12s %8d instructions a pass, %d fewer than recorded\n' "$name" "$count" $((recorded - count))
        elif [[ $((count - recorded)) -le $budget ]]; then
            printf 'ok   %-12s %8d instructions a pass, %d more than recorded (the budget: %d)\n' "$name" "$count" $((count - recorded)) "$budget"
        else
            printf 'FAIL %-12s %8d instructions a pass, %d more than recorded (the budget: %d)\n' "$name" "$count" $((count - recorded)) "$budget"
            status=1
        fi
    done < "$work/measured"
    [[ $status -eq 0 ]] || fail "single_speed takes more instructions than the budget allows"
    echo "ok   single_speed: every operation within the budget of the numbers of $(awk '$1 == "commit" { print $2 }' "$expected")"
fi

# 3. The large workloads, where the host has a counter.
if [[ $method == counter ]]; then
    "$work/mlx-profile" --count "$compiler" --quiet compiler/selfhost/main.mlx -o "$work/mlx4-self" > "$work/self.count" 2>&1 || fail "mlx4 did not build itself" "$work/self.count"
    self=$(count_of "$work/self.count")
    recorded=$(awk '$1 == "counter" && $2 == "mlx4-self-build" { print $4 }' "$expected")
    if [[ $record -eq 1 ]]; then
        echo "counter mlx4-self-build 1 $self" >> "$expected"
        echo "ok   recorded mlx4 building itself: $self instructions"
    elif [[ -z "$recorded" ]]; then
        echo "     mlx4 building itself: $self instructions (nothing recorded for this host's counter)"
    elif awk -v got="$self" -v want="$recorded" 'BEGIN { exit !(got * 1000 <= want * 1002) }'; then
        echo "ok   mlx4 building itself: $self instructions, within 0.2% of $recorded"
    else
        fail "mlx4 building itself: $self instructions, more than 0.2% above $recorded"
    fi
else
    echo "     the large workloads are not counted on this host: it has no processor's counter (mlx-profile --count steps)"
fi
