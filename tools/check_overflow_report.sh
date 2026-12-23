#!/usr/bin/env bash
# A checked operation that overflows says so: std.crash's report of
# tests/support/overflow_report.mlx is "integer overflow", with the
# function and the line of the operation, for a 64-bit sum (built with
# --wide-overflow=trap, whose trap is at the function's cold end and
# still named by the operation's line) and for a narrower one; a failed
# check that is no overflow (an index out of range) is not called one.
# The reason is in the trap itself (ud1 with the reason as its operand,
# compiler/selfhost/backend/x86_64/encoder.mlx, emitTrapReason), which
# std.crash reads at the place the program stopped.
#
#   tools/check_overflow_report.sh [compiler]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
fail() { echo "FAIL $1" >&2; [[ -f "${2:-}" ]] && cat "$2" >&2; exit 1; }

"$compiler" --quiet --wide-overflow=trap tests/support/overflow_report.mlx -o "$work/overflowing"

run() {
    set +e
    XDG_STATE_HOME="$work/state" "$work/overflowing" "$1" > "$work/$1.out" 2>&1
    status=$?
    set -e
    [[ $status -eq 132 ]] || fail "overflowing $1 exited $status, not 132" "$work/$1.out"
}

run wide
grep -q '^overflowing: crashed: integer overflow' "$work/wide.out" || fail "a 64-bit overflow is not called one" "$work/wide.out"
grep -q '^  at tests/support/overflow_report.mlx:15:wide+0x[0-9a-f]* at tests/support/overflow_report.mlx:17$' "$work/wide.out" || fail "the 64-bit overflow is not placed in wide, line 17" "$work/wide.out"
grep -q '^  from tests/support/overflow_report.mlx:29:main+0x[0-9a-f]* at tests/support/overflow_report.mlx:33$' "$work/wide.out" || fail "main (line 33) is not among the callers" "$work/wide.out"
echo "ok   a 64-bit overflow's report says integer overflow, the function and the line"

run narrow
grep -q '^overflowing: crashed: integer overflow' "$work/narrow.out" || fail "a 32-bit overflow is not called one" "$work/narrow.out"
grep -q ' at tests/support/overflow_report.mlx:21$' "$work/narrow.out" || fail "the 32-bit overflow is not placed at line 21" "$work/narrow.out"
echo "ok   a narrower integer's overflow says the same"

run index
grep -q '^overflowing: crashed: illegal instruction (a failed runtime check' "$work/index.out" || fail "an index out of range is not a failed runtime check" "$work/index.out"
grep -q 'integer overflow' "$work/index.out" && fail "an index out of range is called an overflow" "$work/index.out"
grep -q ' at tests/support/overflow_report.mlx:26$' "$work/index.out" || fail "the index is not placed at line 26" "$work/index.out"
echo "ok   an index out of range is not called an overflow"

echo "check_overflow_report.sh: all checks passed"
