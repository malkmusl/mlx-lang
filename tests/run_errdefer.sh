#!/usr/bin/env bash
# `defer` and `errdefer` (spec/00-language/control-flow.xml), with the
# self-hosted compiler:
#
#   - tests/983_errdefer_runtime.mlx exits 13 at -O0, -O2 and -O3: an
#     `errdefer` runs when an error leaves its block for the caller, in
#     its turn among the `defer`s, in functions, block literals and the
#     bodies of tasks;
#   - tests/81_errdefer_success_runtime.mlx compiles;
#   - tests/82_errdefer_requires_error_function.mlx and the programs in
#     tests/support/deferred_invalid are refused with MLX-E4001: an
#     `errdefer` in a function that returns no error union, and a body
#     that would be left by a `return`, a `try`, a `break` or a `continue`.
#
#   tests/run_errdefer.sh [COMPILER]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
failures=0

runs() {
    local name=$1 level=$2 wanted=$3 what=$4
    local status=0
    if ! "$compiler" --quiet "$level" "tests/$name.mlx" -o "$work/$name"; then
        echo "FAIL $name $level did not compile"
        failures=$((failures + 1))
        return
    fi
    "$work/$name" || status=$?
    if [[ $status -eq $wanted ]]; then
        echo "ok   $name $level: $what"
    else
        echo "FAIL $name $level exited $status"
        failures=$((failures + 1))
    fi
}
for level in -O0 -O2 -O3; do
    runs 983_errdefer_runtime "$level" 13 "an errdefer runs on the way of an error, in its turn, and on no other"
done
runs 81_errdefer_success_runtime -O2 0 "an errdefer in a function that gives a result"

refused() {
    local file=$1 message=$2
    local output="" status=0
    output=$("$compiler" --quiet "$file" -o "$work/refused" 2>&1) || status=$?
    if [[ $status -eq 0 || -e "$work/refused" ]]; then
        echo "FAIL $file compiled"
        failures=$((failures + 1))
    elif [[ $status -gt 100 || "$output" != *"$message"* ]]; then
        echo "FAIL $file (status $status) said:"
        printf '%s\n' "$output"
        failures=$((failures + 1))
    else
        echo "ok   $file: refused"
    fi
}
left='error: MLX-E4001: the body of a `defer` or `errdefer` cannot be left'
refused tests/82_errdefer_requires_error_function.mlx ':2:5: error: MLX-E4001: `errdefer` in a function that returns no error union'
refused tests/support/deferred_invalid/try_in_errdefer.mlx ":10:16: $left"
refused tests/support/deferred_invalid/return_in_defer.mlx ":4:25: $left"
refused tests/support/deferred_invalid/break_in_defer.mlx ":6:33: $left"
refused tests/support/deferred_invalid/continue_in_defer.mlx ":6:33: $left"

if [[ $failures -ne 0 ]]; then
    echo "run_errdefer.sh: $failures failed"
    exit 1
fi
echo "run_errdefer.sh: all checks passed"
