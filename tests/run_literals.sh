#!/usr/bin/env bash
# String and character literals with the self-hosted compiler (spec
# lexical.xml, StringLiterals and CharacterLiterals):
# tests/302_string_escapes_runtime.mlx runs (\xHH, \u{H..H}, the old
# escapes, character literals), the programs in tests/support/escapes_invalid
# are rejected with the message that names the escapes, and
# tests/303_slice_address_runtime.mlx runs (a slice stored through its
# address keeps its length; the address of a local of several words).
# Numbers without a type (types.xml, Conversions; comptime.xml, Integers):
# tests/895_integer_literal_float_runtime.mlx runs (an integer literal
# where a float is wanted is that float) and
# tests/896_integer_literal_typed_runtime.mlx (one beside an integer is a
# value of its type, the smallest and the largest too) and
# tests/897_wide_branch_values_runtime.mlx (one given to an i128 or u128,
# and values of several words out of an if and a match) and
# tests/899_instance_match_type_runtime.mlx (the type of a match an instance
# decides), and the programs in
# tests/support/literal_values_invalid, a number its place does not hold,
# are rejected.
#
#   tests/run_literals.sh [compiler]
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
failures=0

run() {
    local test=$1 words=$2
    local status=0
    if ! "$compiler" --quiet "tests/$test.mlx" -o "$work/$test"; then
        echo "FAIL $test did not compile"
        failures=$((failures + 1))
        return
    fi
    "$work/$test" || status=$?
    if [[ $status -eq 13 ]]; then
        echo "ok   $test: $words"
    else
        echo "FAIL $test exited $status"
        failures=$((failures + 1))
    fi
}
run 302_string_escapes_runtime "\\xHH, \\u{H..H}, the old escapes and character literals"
run 303_slice_address_runtime "a slice stored through its address keeps its length"
run 895_integer_literal_float_runtime "an integer literal is the f32 or f64 its place wants, exactly"
run 896_integer_literal_typed_runtime "an integer literal beside an integer, in a match and in a range is a value of that type, up to its bounds"
run 897_wide_branch_values_runtime "a literal given to an i128 is that number, and an if and a match give every word of their value"
run 899_instance_match_type_runtime "a match decided in an instance has the type of the arm it takes"

fixtures=escapes_invalid
expect() {
    local fixture=$1 message=$2
    local output=""
    if output=$("$compiler" --quiet "tests/support/$fixtures/$fixture.mlx" -o "$work/$fixture" 2>&1); then
        echo "FAIL $fixture compiled"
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
message='unknown escape in a quoted literal (the escapes are \n \r \t \0 \\ \" \'"'"' \xHH and \u{H...H})'
expect unknown_escape "$message"
expect short_hex "$message"
expect open_unicode "$message"
expect character_escape "$message"

fixtures=literal_values_invalid
expect float_inexact 'float_inexact.mlx:3:24: error: MLX-E4001: this integer is no `f32` exactly'
expect float_inexact_operand 'float_inexact_operand.mlx:4:47: error: MLX-E4001: this integer is no `f64` exactly'
expect float_inexact_variable 'float_inexact_variable.mlx:2:25: error: MLX-E4001: this integer is no `f32` exactly'
expect float_run_time 'float_run_time.mlx:6:24: error: MLX-E4001: an integer worked out where the program runs does not become a `f32` by itself'
expect float_match 'float_match.mlx:3:18: error: MLX-E4001: a `match` looks at an integer, an enum, a tagged union or a bool, not at a `f32`'
expect negative_operand 'negative_operand.mlx:2:39: error: MLX-E4001: the value of this expression does not fit in `u32`'
expect negative_operand_wide 'negative_operand_wide.mlx:2:41: error: MLX-E4001: the value of this expression does not fit in `u128`, which holds no negative number'
expect negative_operand_generic 'negative_operand_generic.mlx:3:61: error: MLX-E4001: the value of this expression does not fit in `u8`'
expect negative_mask 'negative_mask.mlx:3:56: error: MLX-E4001: the value of this expression does not fit in `usize`'
expect negative_pattern 'negative_pattern.mlx:5:9: error: MLX-E4001: the value of this expression does not fit in `u8`'
expect negative_index 'negative_index.mlx:3:36: error: MLX-E4001: the value of this expression does not fit in `usize`'
expect large_comparison 'large_comparison.mlx:3:46: error: MLX-E4001: the value of this expression does not fit in `u8`'
expect large_branch 'large_branch.mlx:2:43: error: MLX-E4001: the value of this expression does not fit in `u8`'
expect bitcast_float 'bitcast_float.mlx:4:29: error: MLX-E4001: a float of no type has the bits of an `f64`, and `u32` is not of its size'
expect bitcast_float_generic 'bitcast_float_generic.mlx:3:53: error: MLX-E4001: a float of no type has the bits of an `f64`, and `u16` is not of its size'
expect bitcast_large 'bitcast_large.mlx:3:28: error: MLX-E4001: the value of this expression does not fit in `u8`'
expect wide_run_time 'wide_run_time.mlx:5:21: error: MLX-E4001: an integer worked out where the program runs does not become a `i128` by itself'
expect tuple_run_time 'tuple_run_time.mlx:5:38: error: MLX-E4001: an integer worked out where the program runs does not become a `(*const u64, ...)` by itself: give it a type where it is made'
expect large_range 'large_range.mlx:5:12: error: MLX-E4001: the value of this expression does not fit in `u8`'
expect empty_tuple 'empty_tuple.mlx:9:17: error: MLX-E4001: expected `u8`, found `()`'
expect empty_tuple 'empty_tuple.mlx:8:20: error: MLX-E4001: @intCast takes 2 arguments, not 0'

if [[ $failures -ne 0 ]]; then
    echo "$failures literal checks failed"
    exit 1
fi
echo "all literal checks passed"
