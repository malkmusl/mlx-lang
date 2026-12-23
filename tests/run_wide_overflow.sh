#!/usr/bin/env bash
# Checked arithmetic on integers of 64 bits and wider, and --wide-overflow
# (spec operators.xml, Arithmetic; compiler/selfhost/ir/lower.mlx,
# emitArithmeticPolicy): tests/791_wide_overflow_runtime.mlx's values in
# range in every mode and at every optimization level, and each of its
# overflowing cases run as a program of its own:
#   no option              the trap ends it (status 132: SIGILL), the
#                          compiler's default on x86_64,
#   --wide-overflow=trap   the same, said,
#   --wide-overflow=wrap   it wraps and exits 0, but for the signed
#                          smallest value / -1, which the processor
#                          faults on (136: SIGFPE),
#   --safety=off           as wrap, whatever --wide-overflow says.
# x86_64 only: the AArch64 backend has no wide checks (there the default
# is wrap and the compiler refuses trap and report, which is checked too).
#
#   tests/run_wide_overflow.sh [compiler]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
failures=0
test=791_wide_overflow_runtime

fail() {
    echo "FAIL $test $1"
    failures=$((failures + 1))
}

# run LABEL EXPECTED OPTIONS...: the values (13), then case 1, 2, ...
# until the program says there is none (2), each ending with EXPECTED
# (132, or 0: then 136 too, for the division).
run() {
    local label=$1 expected=$2
    shift 2
    if ! "$compiler" --quiet "$@" "tests/$test.mlx" -o "$work/program"; then
        fail "did not compile with $label"
        return
    fi
    local status=0 k=1 as_expected=0 before=$failures
    "$work/program" values || status=$?
    [[ $status -eq 13 ]] || fail "with $label: the values in range, check $status"
    while true; do
        status=0
        { "$work/program" "$k" > /dev/null 2>&1 || status=$?; } 2> /dev/null
        if [[ $status -eq 2 ]]; then break; fi
        if [[ $status -eq $expected || ( $expected -eq 0 && $status -eq 136 ) ]]; then
            as_expected=$((as_expected + 1))
        else
            fail "with $label: case $k exited $status, not $expected"
        fi
        k=$((k + 1))
    done
    [[ $k -gt 10 ]] || fail "with $label: only $((k - 1)) cases ran"
    if [[ $failures -eq $before ]]; then
        if [[ $expected -eq 132 ]]; then
            echo "ok   $test with $label: the values in range; all $as_expected overflowing cases trapped"
        else
            echo "ok   $test with $label: the values in range; all $as_expected overflowing cases went on, wrapped"
        fi
    fi
}

run "the default" 132
run "the default -O0" 132 -O0
run "--wide-overflow=wrap" 0 --wide-overflow=wrap
for level in -O0 -O1 -O2 -O3; do
    run "--wide-overflow=trap $level" 132 --wide-overflow=trap "$level"
done
run "--wide-overflow=trap --safety=off" 0 --wide-overflow=trap --safety=off
run "--safety=off" 0 --safety=off

# Integers wider than a word (u128, i128, u100, i72): the same check,
# worked out in the lowering (compiler/selfhost/ir/lowering/wide.mlx).
test=793_wider_overflow_runtime
run "the default" 132
run "--wide-overflow=wrap" 0 --wide-overflow=wrap
for level in -O0 -O2; do
    run "--wide-overflow=trap $level" 132 --wide-overflow=trap "$level"
done
run "--wide-overflow=trap --safety=off" 0 --wide-overflow=trap --safety=off

# The checks the compiler takes out because they cannot fire
# (compiler/selfhost/ir/proven_checks.mlx): as many as the test's `fits`
# operations, the values right, and every neighbour still trapping.
test=792_wide_overflow_proven_runtime
expected=$(sed -n 's|^// PROVEN-CHECKS: ||p' "tests/$test.mlx")
for level in -O0 -O2; do
    proven=$("$compiler" "$level" "tests/$test.mlx" -o "$work/program" 2>&1 | sed -n 's|.*64-bit overflow checks proven unneeded: ||p')
    if [[ "$proven" == "$expected" ]]; then
        echo "ok   $test $level: the compiler took out the $proven checks that cannot fire"
    else
        fail "$level: the compiler took out ${proven:-no} checks, not $expected"
    fi
done
# (Not run unchecked: a neighbour that wraps is a loop without end.)
run "the default" 132
run "the default -O0" 132 -O0
test=791_wide_overflow_runtime

status=0
"$compiler" --quiet --wide-overflow=sometimes "tests/$test.mlx" -o "$work/program" > "$work/refused" 2>&1 || status=$?
if [[ $status -ne 0 ]] && grep -q 'unknown --wide-overflow' "$work/refused"; then
    echo "ok   an unknown --wide-overflow is refused"
else
    fail "an unknown --wide-overflow was not refused"
fi

status=0
"$compiler" --quiet --target=aarch64-linux --wide-overflow=trap "tests/$test.mlx" -o "$work/program" > "$work/refused" 2>&1 || status=$?
if [[ $status -ne 0 ]] && grep -q 'x86_64 only' "$work/refused"; then
    echo "ok   --wide-overflow=trap is refused for AArch64, which has no such check"
else
    fail "--wide-overflow=trap was taken for AArch64"
fi
if "$compiler" --quiet --target=aarch64-linux "tests/$test.mlx" -o "$work/program"; then
    echo "ok   the test compiles for AArch64, whose default is wrap (not run here)"
else
    fail "did not compile for AArch64"
fi

# The nine operations that wrapped before the compiler had the check, each
# in a child the trap ends (tests/684_wide_checked_traps_runtime.mlx).
test=684_wide_checked_traps_runtime
status=0
"$compiler" --quiet "tests/$test.mlx" -o "$work/program" && { "$work/program" > /dev/null 2>&1 || status=$?; }
if [[ $status -eq 13 ]]; then
    echo "ok   $test: every case traps with no option"
else
    fail "check $status"
fi

if [[ $failures -ne 0 ]]; then
    echo "run_wide_overflow.sh: $failures failure(s)"
    exit 1
fi
echo "run_wide_overflow.sh: all checks passed"
