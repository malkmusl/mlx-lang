#!/usr/bin/env bash
# The compiler's part of Smart Threads step 20, L5: sequential blocks and
# the errors of `!T` (docs/internals/threads/SMART-THREADS.md, step 20;
# spec/00-language/errors.xml, "Open" and "Numbers").
#
# A fixture says itself what it expects, as those of tests/run_classes.sh
# do: a line of tests/threads/NAME.mlx that ends in
#
#     // expect MLX-E4016: words
#
# must be reported at that line with that code and those words in its
# message, and no error is reported at any other line of the file.
#
#   - refused: every expected error is reported, nothing else is, the
#     compiler's exit status is not 0, and it says the same at -O0 and at
#     -O3;
#   - runs, at -O0, -O2 and -O3, with no word of the compiler, exit 13:
#     error_return_open_runtime (`return Failure.Broken` in `!T`),
#     error_match_open_runtime (`match` on an open error union against
#     the members of several error sets).
#
#   tests/run_blocks.sh [compiler]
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

# expectations FILE: what the compiler said about FILE (in $work/said)
# against the file's `// expect` lines: every expected error is there, and
# none stands at a line that expects none. Prints what is wrong; status 0
# when nothing is.
expectations() {
    local file=$1 wrong=0 number code words line
    while IFS= read -r line; do
        number=${line%%:*}
        line=${line#*// expect MLX-}
        code=${line%%: *}
        words=${line#*: }
        if ! grep -F -- "$file:$number:" "$work/said" | grep -F -- "error: MLX-$code: " | to_end grep -qF -- "$words"; then
            echo "     $file:$number: expected error MLX-$code: $words"
            wrong=1
        fi
    done < <(grep -n '// expect MLX-' "$file")
    while IFS= read -r line; do
        number=${line#"$file":}
        number=${number%%:*}
        # (The line that ends a refused compile, at the file's start, and
        # the one a function with an error in it ends with, at its name.)
        if [[ $number == 1 ]] && grep -qE ':1:1: error: MLX-E4001: (declaration type|function body) could not be resolved$' <<< "$line"; then continue; fi
        if grep -qE ': error: MLX-E4001: semantic analysis failed in function$' <<< "$line"; then continue; fi
        if ! sed -n "${number}p" "$file" | to_end grep -q '// expect MLX-E'; then
            echo "     not expected: $line"
            wrong=1
        fi
    done < <(grep -F -- "$file:" "$work/said" | grep -F ': error: ' || true)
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
    if ! report=$(expectations "$file"); then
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

# runs NAME: tests/threads/NAME.mlx compiles without a word and exits 13.
runs() {
    local name=$1 file=$t/$1.mlx level status output
    for level in -O0 -O2 -O3; do
        status=0
        output=$("$compiler" --quiet "$level" "$file" -o "$work/$name$level" 2>&1) || status=$?
        if [[ $status -ne 0 || -n "$output" ]]; then
            fail "$name $level: the compiler exited $status and said: $output"
            continue
        fi
        "$work/$name$level" || status=$?
        if [[ $status -eq 13 ]]; then pass "$name $level"; else fail "$name $level exited $status"; fi
    done
}

# ---------------------------------------------------------------------------
# Errors in `!T`.
runs error_return_open_runtime
runs error_match_open_runtime

if [[ $failures -ne 0 ]]; then
    echo "run_blocks.sh: $failures failure(s)"
    exit 1
fi
echo "run_blocks.sh: all checks passed"
