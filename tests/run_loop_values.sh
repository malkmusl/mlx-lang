#!/usr/bin/env bash
# A `while` used as a value (`const x = while ... { ... break v }`,
# `return while ...`), with the self-hosted compiler:
# tests/549_break_value_body_local_runtime.mlx runs (a break naming a
# local of the body gives the loop its type) and
# tests/554_loop_value_two_words_runtime.mlx runs (a loop's value of two
# words, a ?u32 or a slice, and an optional of a struct), and so does
# tests/898_loop_value_numbers_runtime.mlx (a literal is a value of the
# loop's type, whichever break comes first). The programs in
# tests/support/loop_value_invalid are refused: the loop is checked as a
# loop, its body's statements as any loop's (sema/control_flow.mlx
# analyzeValueLoop). Only the loop's value was typed, and a body with a
# local of the wrong type, a call with a wrong argument or a name nothing
# declares compiled. The loop is a `while true`, and its breaks give values
# of one type that holds them.
#
#   tests/run_loop_values.sh [COMPILER]
set -euo pipefail

to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
failures=0

run() {
    local name=$1 what=$2
    local status=0
    if ! "$compiler" --quiet "tests/$name.mlx" -o "$work/$name"; then
        echo "FAIL $name did not compile"
        failures=$((failures + 1))
        return
    fi
    (cd tests && "$work/$name") || status=$?
    if [[ $status -eq 13 ]]; then
        echo "ok   $name: $what"
    else
        echo "FAIL $name exited $status"
        failures=$((failures + 1))
    fi
}
run 549_break_value_body_local_runtime "a break naming a local of the body gives the loop its type"
run 554_loop_value_two_words_runtime "a loop's value of two words and an optional of a struct"
run 898_loop_value_numbers_runtime "a literal of a break is a value of the loop's type, f32 and i128 too"

expect() {
    local fixture=$1 message=$2
    local output=""
    if output=$("$compiler" --quiet "tests/support/loop_value_invalid/$fixture.mlx" -o "$work/$fixture" 2>&1); then
        echo "FAIL $fixture compiled"
        failures=$((failures + 1))
        return
    fi
    if [[ -e "$work/$fixture" ]]; then
        echo "FAIL $fixture: refused, and a program was written all the same"
        failures=$((failures + 1))
        return
    fi
    if [[ "$output" == *"$message"* ]]; then
        echo "ok   $fixture: $message"
    else
        echo "FAIL $fixture: expected '$message', got:"
        echo "$output" | to_end head -3
        failures=$((failures + 1))
    fi
}
expect local_body 'local_body.mlx:6:27: error: MLX-E4001: expected `u8`, found `bool`'
expect returned_body 'returned_body.mlx:10:28: error: MLX-E4001: expected `bool`, found `u32`'
expect unknown_name 'unknown_name.mlx:6:9: error: MLX-E3001: unknown name `missing`'
expect large_number 'large_number.mlx:6:27: error: MLX-E4001: the value of this expression does not fit in `u8`'
expect inexact_float 'inexact_float.mlx:5:29: error: MLX-E4001: this integer is no `f32` exactly'
expect no_common_type "no_common_type.mlx:5:15: error: MLX-E4001: the values this loop's \`break\`s give have no type in common"
expect no_break 'no_break.mlx:4:20: error: MLX-E4001: a loop that gives a value is a `while true`'

if [[ $failures -ne 0 ]]; then
    echo "$failures failure(s)"
    exit 1
fi
echo "all loop value checks passed"
