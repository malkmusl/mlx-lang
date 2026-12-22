#!/usr/bin/env bash
# The counts of Smart Threads step 17 (L4, borrows;
# docs/internals/threads/SMART-THREADS.md; spec/00-language/ownership.xml,
# "Borrows"): that the borrow rules say nothing of any program the
# repository builds, and why.
#
#   tools/check_borrows.sh [-j JOBS] [--list-only] [COMPILER]
#
# 1. Every program of the identity list (tools/check_threads_identity.sh
#    list: the toolchain, every numbered test, the desktop, the
#    compositor, brixOS's programs and kernel, the libraries in Mlx) is
#    compiled by COMPILER (default: the canonical compiler) with the
#    list's arguments, and the errors MLX-E6007 (a borrow escapes) and
#    MLX-E6008 (an owner changed while borrowed) in what it says are
#    counted. None is expected: the script fails on the first. A program
#    the compiler refuses for another reason is counted apart (the tests
#    that expect a refusal are among them; whether a refusal is new is
#    the identity check's to say: tools/check_threads_identity.sh Ic).
#    The one item that is not compiled by mlx4 (libmlxcpp.a) is left out.
# 2. The census: the files outside tests/threads that write a class
#    constructor (@owned, @shared, @immutable, @local, @sealed) in code,
#    not in a comment or a string. A borrow
#    is an address into a value of a class-qualified type, so a program
#    that reaches none of these files has no borrow at all, which is why
#    1 holds; the files listed are the ones the rules can meet.
# 3. tests/run_borrows.sh with COMPILER (--list-only leaves it out).
#
# What is built goes to a directory of mktemp and is removed.
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
jobs=2
list_only=0
compiler=
while [[ $# -gt 0 ]]; do
    case $1 in
        -j) jobs=$2; shift 2 ;;
        --list-only) list_only=1; shift ;;
        -h|--help) sed -n '2,27p' "$0"; exit 0 ;;
        *) compiler=$1; shift ;;
    esac
done
[[ -n "$compiler" ]] || compiler=${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}
[[ "$compiler" == /* ]] || compiler="$repo_root/$compiler"
[[ -x "$compiler" ]] || { echo "check_borrows.sh: $compiler is missing (tools/ensure_compiler.sh)" >&2; exit 2; }
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

# One program: its number in the list, its name, its arguments. Writes
# NUMBER.out (what the compiler said) and NUMBER.status.
compile_one() {
    local number=$1 name=$2 arguments=$3 status=0
    # shellcheck disable=SC2086
    "$compiler" --quiet $arguments -o "$work/$number.bin" > "$work/$number.out" 2>&1 || status=$?
    rm -f -- "$work/$number.bin"
    echo "$status" > "$work/$number.status"
}
export -f compile_one
export compiler work

tools/check_threads_identity.sh list | awk -F'\t' 'NF == 3 && $3 !~ /^\(/ { print NR "\t" $2 "\t" $3 }' > "$work/list"
total=$(wc -l < "$work/list")
[[ $total -gt 0 ]] || { echo "check_borrows.sh: the identity list is empty" >&2; exit 2; }
tr '\t' '\n' < "$work/list" | xargs -d '\n' -n 3 -P "$jobs" bash -c 'compile_one "$1" "$2" "$3"' _

escapes=0
changed=0
refused=0
while IFS=$'\t' read -r number name arguments; do
    [[ -f "$work/$number.status" ]] || { echo "check_borrows.sh: $name was not compiled" >&2; exit 2; }
    found=$(grep -c 'error: MLX-E6007: ' "$work/$number.out" || true)
    escapes=$((escapes + found))
    if [[ $found -ne 0 ]]; then echo "FAIL $name: $(grep -m1 'error: MLX-E6007: ' "$work/$number.out")"; fi
    found=$(grep -c 'error: MLX-E6008: ' "$work/$number.out" || true)
    changed=$((changed + found))
    if [[ $found -ne 0 ]]; then echo "FAIL $name: $(grep -m1 'error: MLX-E6008: ' "$work/$number.out")"; fi
    if [[ $(cat "$work/$number.status") -ne 0 ]]; then refused=$((refused + 1)); fi
done < "$work/list"
echo "programs of the identity list compiled: $total"
echo "MLX-E6007 (a borrow escapes): $escapes"
echo "MLX-E6008 (an owner changed while borrowed): $changed"
echo "refused for another reason (expected refusals among the tests; the identity check says whether one is new): $refused"

echo "files outside tests/threads that write a class constructor (comments and strings apart):"
written() { sed -e 's|//.*||' -e 's|"[^"]*"||g' -- "$1" | grep -cE '@(owned|shared|immutable|local|sealed)\(' || true; }
census=0
while IFS= read -r file; do
    lines=$(written "$file")
    if [[ $lines -ne 0 ]]; then
        echo "  $file: $lines lines"
        census=$((census + 1))
    fi
done < <(git ls-files -- '*.mlx' | grep -v '^tests/threads/' | xargs grep -lE '@(owned|shared|immutable|local|sealed)\(' 2>/dev/null || true)
echo "  $census files"

status=0
if [[ $escapes -ne 0 || $changed -ne 0 ]]; then
    echo "check_borrows.sh: the borrow rules refuse a program of the list"
    status=1
fi
if [[ $list_only -eq 0 ]]; then
    tests/run_borrows.sh "$compiler" | tail -1
    [[ ${PIPESTATUS[0]} -eq 0 ]] || status=1
fi
if [[ $status -eq 0 ]]; then echo "check_borrows.sh: no program of the list is refused by the borrow rules"; fi
exit $status
