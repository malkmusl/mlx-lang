#!/usr/bin/env bash
# The automatic dark mode (projects/webkit/PORT.md, "Forced dark mode"):
# the pages of projects/webkit/tests/dark painted by webcore-dump at
# 800x600 as they are and darkened, from the same layout, and measured in
# the pictures (tools/dark_measure.py --check): each page says on its
# elements (data-dark) what is demanded there, a text's contrast, a card
# lighter than its ground, a photo's pixels kept, a logo still seen. A
# page with a demand not met fails, printed with what was found; spy.html
# looks for traces of the dark mode in what a script can read. Each page is
# painted twice, composed on the GPU as Voyager does and on the processor
# (MLX_COMPOSITING set: that one alone). Before the pages the rules they
# rest on, without WebCore, and what they cost a page made to be dear:
# colors.sh, images.sh and extremes.sh there.
#
#   tools/check_webkit_mlx_dark.sh [--no-build] [-j N] [--program PROGRAM]
#                                  [--toolchain DIR] [--keep DIR] [PAGE...]
#     (--no-build: the program as it is; -j: the build's jobs, 2 by
#     default; --program: another webcore-dump, not built; --toolchain:
#     another mlx-out for the rules' programs; --keep: the pictures and
#     what was measured, kept in DIR; PAGE: shop, veil..., these alone,
#     without the rules)
set -uo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
pages=projects/webkit/tests/dark
work=$(mktemp -d /tmp/mlx-webkit-dark.XXXXXX)
trap 'rm -rf -- "$work"' EXIT
fail() { echo "FAIL $1" >&2; exit 1; }

build=1
jobs=2
keep=""
toolchain=$repo_root/mlx-out
program=$repo_root/mlx-out/webkit/mlx/bin/webcore-dump
chosen=()
while [[ $# -gt 0 ]]; do
    case $1 in
        --no-build) build=0 ;;
        -j) jobs=$2; shift ;;
        --program) program=$(realpath "$2"); build=0; shift ;;
        --toolchain) toolchain=$2; shift ;;
        --keep) keep=$2; shift ;;
        -*) fail "unknown argument $1" ;;
        *) chosen+=("$1") ;;
    esac
    shift
done
if [[ $build -eq 1 ]]; then
    # (The rules' programs link Skia with its picture libraries.)
    targets="libc png jpeg webp webkit-mlx-port webkit-mlx-webcore-dump"
    ./mlx build $targets -j "$jobs" > "$work/build.log" 2>&1 || { tail -20 "$work/build.log"; fail "./mlx build $targets"; }
    echo "ok   ./mlx build $targets"
fi
[[ -x "$program" ]] || fail "$program is missing"
command -v python3 > /dev/null || fail "python3 is missing"
[[ -n "$keep" ]] && mkdir -p "$keep"

passed=0
failed=0
met=0
if [[ ${#chosen[@]} -eq 0 ]]; then
    # (Skia as this tree has it, whatever the toolchain.)
    skia=()
    [[ -f mlx-out/webkit/lib/libSkia.a ]] && skia=(--skia "$repo_root/mlx-out/webkit/lib/libSkia.a")
    for rules in colors images extremes; do
        "$pages/$rules.sh" --toolchain "$toolchain" "${skia[@]}" > "$work/$rules.log" 2>&1 || { cat "$work/$rules.log" >&2; failed=$(( failed + 1 )); }
        grep "^ok\|^FAIL" "$work/$rules.log"
    done
fi
mkdir -p "$work/home"
compositors=(gpu cpu)
[[ -n "${MLX_COMPOSITING:-}" ]] && compositors=("$MLX_COMPOSITING")
for file in "$pages"/*.html; do for compositor in "${compositors[@]}"; do
    page=$(basename "$file" .html)
    if [[ ${#chosen[@]} -gt 0 ]] && [[ ! " ${chosen[*]} " == *" $page "* ]]; then continue; fi
    name=$page-$compositor
    status=0
    variable=()
    [[ $compositor == gpu ]] || variable=(MLX_COMPOSITING="$compositor")
    env -i HOME="$work/home" PATH="$PATH" "${variable[@]}" timeout 300 "$program" --size 800x600 --dark --force-dark \
        --png-before "$work/$name-before.png" --png "$work/$name.png" --evaluate "$pages/collect.js" "$work/$name.runs" \
        "$repo_root/$file" > /dev/null 2> "$work/$name.log" || status=$?
    if [[ $status -ne 0 ]]; then
        failed=$(( failed + 1 ))
        echo "FAIL $name: webcore-dump exit $status: $(tail -1 "$work/$name.log")"
        continue
    fi
    python3 tools/dark_measure.py --check "$work/$name-before.png" "$work/$name.png" "$work/$name.runs" > "$work/$name.check" 2>&1 || status=$?
    [[ -n "$keep" ]] && cp "$work/$name"* "$keep/"
    fine=$(grep -c "^ok" "$work/$name.check")
    met=$(( met + fine ))
    if [[ $status -eq 0 ]]; then
        passed=$(( passed + 1 ))
        echo "PASS $name: $fine demands met"
    else
        failed=$(( failed + 1 ))
        echo "FAIL $name:"
        grep -v "^ok" "$work/$name.check" | sed 's/^/     /'
    fi
done; done

[[ $passed -gt 0 || $failed -gt 0 ]] || fail "no such page in $pages"
echo "check_webkit_mlx_dark.sh: $passed of the pages' pictures pass, $met demands met, $failed failed"
[[ $failed -eq 0 ]] || fail "something is not darkened as it is to be"
echo "check_webkit_mlx_dark.sh: all checks passed"
