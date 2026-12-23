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
# where a float is wanted is that float), and the programs in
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

if [[ $failures -ne 0 ]]; then
    echo "$failures literal checks failed"
    exit 1
fi
echo "all literal checks passed"
