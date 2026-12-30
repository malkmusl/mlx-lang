#!/usr/bin/env bash
# `mlx-codemap threads PROGRAM` (tools/codemap/cmd_threads.mlx) and the
# compiler's list behind it (`mlx4 --report=thread-reach`):
#   - of a small program with one use of each kind
#     (tools/codemap/tests/threads/reach.mlx) it says what
#     tools/codemap/tests/threads/expected/ holds: the variables by class,
#     the foreign functions, the types whose integers become addresses,
#     the `unsafe` blocks, the functions that index a many-pointer; both
#     entries, and one alone (PATH:LINE);
#   - of tests/threads/task_allocates_runtime.mlx, for Linux and for
#     brixOS, it lists the heap's words and no variable that others write;
#   - a program without a task says so (tools/name-frames), mlx-codemap's
#     own parse of its files side by side is listed with no variable that
#     others write, and a program the compiler does not take shows the
#     compiler's words.
#
#   tools/check_codemap_threads.sh [compiler]
#   CHECK_UPDATE=1 tools/check_codemap_threads.sh    writes the expected files
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
MLX_COMPILER=$(realpath "$compiler")
export MLX_COMPILER
project=tools/codemap/tests/threads
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
failures=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

"$MLX_COMPILER" --quiet tools/codemap/main.mlx -o "$work/codemap"

same() {
    "$work/codemap" threads "${@:2}" > "$work/$1" 2>&1 || true
    if [[ -n "${CHECK_UPDATE:-}" ]]; then cp "$work/$1" "$project/expected/$1"; fi
    if diff -u "$project/expected/$1" "$work/$1" > "$work/differs"; then pass "threads ${*:2}"; else fail "threads ${*:2}: $(cat "$work/differs")"; fi
}
says() {
    if grep -qF -- "$2" "$1"; then pass "$3"; else fail "$3: no \"$2\" in: $(head -c 900 "$1")"; fi
}

same both.txt "$project/reach.mlx"
same one.txt "$project/reach.mlx" reach.mlx:52

for target in x86_64-linux x86_64-brixos; do
    "$work/codemap" threads tests/threads/task_allocates_runtime.mlx --target=$target > "$work/allocates" 2>&1 || true
    says "$work/allocates" "ownRegion" "task_allocates for $target: the heap's words are listed"
    if grep -qF "MLX-E7008" "$work/allocates"; then fail "task_allocates for $target: a variable others write: $(grep -F -A 3 MLX-E7008 "$work/allocates")"; else pass "task_allocates for $target: none that others write"; fi
done

"$work/codemap" threads tools/name-frames/main.mlx > "$work/none" 2>&1 || true
says "$work/none" "starts no task and no thread" "a program without a task says so"
# mlx-codemap itself parses its files side by side (index.mlx's ParseJob).
"$work/codemap" threads tools/codemap/main.mlx > "$work/own" 2>&1 || true
says "$work/own" "each tools/codemap/index.mlx:" "mlx-codemap's own parse is listed"
if grep -qF "MLX-E7008" "$work/own"; then fail "mlx-codemap's own parse: a variable others write: $(grep -F -A 3 MLX-E7008 "$work/own")"; else pass "mlx-codemap's own parse: none that others write"; fi
"$work/codemap" threads tests/threads/no_such_program.mlx > "$work/refused" 2>&1 || true
says "$work/refused" "MLX-E" "a program the compiler does not take shows its words"

[[ $failures -eq 0 ]] || { echo "check_codemap_threads.sh: $failures failed" >&2; exit 1; }
echo "codemap threads: ok"
