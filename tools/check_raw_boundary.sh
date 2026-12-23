#!/usr/bin/env bash
# The tree has no place of the raw boundary outside `unsafe` (docs/
# internals/threads/SMART-THREADS.md, step 15; spec/00-language/
# unsafe.xml, RawBoundary): the compiler refuses one in every compile, and
# this check says of every program of the tree at once where one stands,
# without building anything. Each program is analyzed with
# `mlx4 --report=raw-boundary`, which refuses no place and prints a line
# for each,
#
#     E7004 RULE PATH:LINE:COLUMN FUNCTION    an error in a compile
#     W7004 linux-thread ...                  @spawnThread built for brixOS
#                                             (a warning in a compile)
#
# The rules of E7004: `spawn-thread`, `arena-switch`, `align-cast`,
# `bit-cast` (from or to a type that holds an address), `union-member`,
# `union-store`, `union-address` (members of unions that hold an address),
# `unsafe-fn-call` (a declared `unsafe fn`: std.sync.Lock's operations,
# std.thread's spawnRaw), `table-function` (table T2), `table-literal`,
# `table-store` (table T3), `atomic-address` (`@atomicRmw` other than
# `xchg` on an address), `raw-system-call` (a call of an
# `extern("syscall")` function).
#
# The programs are tools/check_threads_identity.sh's list (`list` prints
# each with its compiler arguments, which are build.mlx's): the toolchain,
# the desktop, the compositor, Nebula, Observatory, the libraries, and
# brixOS with its tools, and with them every other Mlx step of build.mlx
# (group `build`: WebKit's generators, the coreutils of the host, the
# examples); with --tests the numbered tests too. A std
# module's place is in every program that imports it: the totals count
# each place once.
#
#   tools/check_raw_boundary.sh [-j JOBS] [--compiler COMPILER] [--tests]
#       [--count] [--top N] [--sites FILE] [GROUP ...]
#
#   --count: only count (a tree written before the rules, or one being
#   wrapped): a place does not fail the check. --top N: the N files with
#   the most places (25). --sites FILE: every place once, written to FILE.
#   GROUP: a group of the list (toolchain, desktop, brix, build, ...); by default
#   every group but tests.
#
# It exits 0 when every program was analyzed and none has a place, 1 when
# one has (without --count) or the compiler refused one for another
# reason (a numbered test it refuses is a fixture of an error, and only
# counted), 2 when it could not run. tests/run_raw_boundary.sh runs it
# with --tests.
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
jobs=2
compiler=""
with_tests=0
only_count=0
top=25
sites_file=""
groups=()
while [[ $# -gt 0 ]]; do
    case $1 in
        -j) jobs=$2; shift 2 ;;
        --compiler) compiler=$2; shift 2 ;;
        --tests) with_tests=1; shift ;;
        --count) only_count=1; shift ;;
        --top) top=$2; shift 2 ;;
        --sites) sites_file=$2; shift 2 ;;
        -*) echo "check_raw_boundary.sh: unknown option $1" >&2; exit 2 ;;
        *) groups+=("$1"); shift ;;
    esac
done
if [[ -z $compiler ]]; then
    compiler=$(tools/ensure_compiler.sh) || { echo "check_raw_boundary.sh: no compiler" >&2; exit 2; }
fi
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

tools/check_threads_identity.sh list > "$work/list.all" || { echo "check_raw_boundary.sh: tools/check_threads_identity.sh list failed" >&2; exit 2; }
# build.mlx's own Mlx steps beside it (a program, a plugin, a shared
# object, of every group: WebKit's generators and the other programs the
# identity list leaves out), each with its compiler line from a dry run,
# as tools/check_copies.sh takes them: build <tab> build/STEP <tab>
# ARGUMENTS. (A quoted word is a label with a space, nothing the
# analysis reads.)
./mlx build --list > "$work/steps.all" 2>&1 || { echo "check_raw_boundary.sh: ./mlx build --list failed" >&2; awk 'NR <= 3' "$work/steps.all" >&2; exit 2; }
awk '/^steps:/ { on = 1; next } on && ($2 == "program" || $2 == "plugin" || ($2 == "shared" && $3 == "object")) { print $1 }' "$work/steps.all" > "$work/steps"
mapfile -t steps < "$work/steps"
[[ ${#steps[@]} -gt 0 ]] || { echo "check_raw_boundary.sh: ./mlx build --list names no Mlx step" >&2; exit 2; }
: > "$work/dry"
at=0
while [[ $at -lt ${#steps[@]} ]]; do
    ./mlx build --dry-run --verbose --force "${steps[@]:$at:64}" >> "$work/dry" 2>&1 || { echo "check_raw_boundary.sh: ./mlx build --dry-run failed" >&2; exit 2; }
    at=$((at + 64))
done
awk '
    /^\[[0-9]+\/[0-9]+\] / { name = $2; next }
    /^    / && / --quiet / && name != "" { line = $0; sub(/^    ("[^"]*"|[^ ]*) --quiet /, "", line); gsub(/"[^"]*" /, "", line); print "build\tbuild/" name "\t" line; name = "" }
' "$work/dry" | sort -u > "$work/list.build"
found=$(awk 'END { print NR }' "$work/list.build")
[[ $found -eq ${#steps[@]} ]] || { echo "check_raw_boundary.sh: the dry run printed $found of build.mlx's ${#steps[@]} Mlx steps" >&2; exit 2; }
cat "$work/list.build" >> "$work/list.all"

# GROUP <tab> ITEM <tab> COMPILER ARGUMENTS; an item two groups build
# with the same arguments is analyzed once. An item that is not one
# compile of mlx4 (libmlxcpp.a: mlx-cc and mlx-ar) has no source in Mlx
# as its last argument, and nothing to read.
awk -F'\t' -v tests="$with_tests" -v wanted="${groups[*]:-}" '
    BEGIN { n = split(wanted, names, " "); for (i = 1; i <= n; i++) want[names[i]] = 1 }
    /^#/ || NF < 3 || $3 !~ /\.mlx$/ { next }
    $1 == "tests" && !tests && !("tests" in want) { next }
    n > 0 && !($1 in want) { next }
    !seen[$3]++ { print }
' "$work/list.all" > "$work/list"
total=$(awk 'END { print NR }' "$work/list")
[[ $total -gt 0 ]] || { echo "check_raw_boundary.sh: no program to analyze" >&2; exit 2; }

mkdir -p "$work/reports"
export compiler work
analyze() {
    local number=$1 arguments status=0
    arguments=$(awk -F'\t' -v number="$number" 'NR == number { print $3 }' "$work/list")
    local -a words
    read -r -a words <<< "$arguments"
    # (The arguments name an output: the report writes none without -o.)
    local -a kept=()
    local skip=0 word
    for word in "${words[@]}"; do
        if [[ $skip -eq 1 ]]; then skip=0; continue; fi
        if [[ $word == -o ]]; then skip=1; continue; fi
        kept+=("$word")
    done
    "$compiler" --quiet --report=raw-boundary "${kept[@]}" > "$work/reports/$number" 2> "$work/reports/$number.err" || status=$?
    echo "$status" > "$work/reports/$number.status"
}
export -f analyze
seq 1 "$total" | xargs -P "$jobs" -I{} bash -c 'analyze "$1"' _ {}

# ITEM <tab> CODE <tab> RULE <tab> PLACE <tab> FUNCTION
: > "$work/lines"
: > "$work/programs"
refused=0
number=0
while IFS=$'\t' read -r group item arguments; do
    number=$((number + 1))
    status=$(cat "$work/reports/$number.status" 2> /dev/null || echo 2)
    if [[ $status -ne 0 ]]; then
        if [[ $group == tests ]]; then
            echo "$item	refused (a fixture of an error)" >> "$work/programs"
        else
            refused=$((refused + 1))
            echo "FAIL $item: the compiler refused it: $(awk 'NR <= 2' "$work/reports/$number.err" | tr '\n' ' ')"
        fi
        continue
    fi
    awk -v item="$item" '$1 ~ /^[EW][0-9]+$/ { print item "\t" $1 "\t" $2 "\t" $3 "\t" $4 }' "$work/reports/$number" >> "$work/lines"
    awk -v item="$item" '
        $1 ~ /^E[0-9]+$/ { errors++ } $1 == "W7004" { threads++ }
        END { printf "%s\t%d\t%d\n", item, errors, threads }' "$work/reports/$number" >> "$work/programs"
done < "$work/list"

awk -F'\t' '!seen[$2 "\t" $3 "\t" $4]++ { print $2 "\t" $3 "\t" $4 "\t" $5 }' "$work/lines" > "$work/places"
[[ -z $sites_file ]] || cp "$work/places" "$sites_file"

echo "Programs analyzed: $((total - refused)) of $total."
echo "Places, each counted once: $(awk 'END { print NR }' "$work/places") (the sum over the programs is $(awk 'END { print NR }' "$work/lines"))."
echo "By code and rule:"
awk -F'\t' '{ by[$1 " " $2]++ } END { for (key in by) printf "%7d  %s\n", by[key], key }' "$work/places" | sort -k2,2 -k1,1nr
echo "MLX-E7004: $(awk -F'\t' '$1 == "E7004" { n++ } END { print n + 0 }' "$work/places") places in $(awk -F'\t' '$1 == "E7004" { path = $3; sub(/:[0-9]+:[0-9]+$/, "", path); if (!seen[path]++) n++ } END { print n + 0 }' "$work/places") files."
echo "By directory (E7004 / W7004):"
awk -F'\t' '
    { path = $3; sub(/:[0-9]+:[0-9]+$/, "", path); n = split(path, part, "/"); dir = part[1]; if (n > 2) dir = dir "/" part[2]
      if ($1 == "E7004") e[dir]++; else t[dir]++; all[dir]++ }
    END { for (dir in all) printf "%7d %7d  %s\n", e[dir], t[dir], dir }' "$work/places" | sort -k3,3
echo "The $top files with the most places (E7004 / W7004):"
awk -F'\t' '
    { path = $3; sub(/:[0-9]+:[0-9]+$/, "", path); if ($1 == "E7004") e[path]++; else t[path]++; all[path]++ }
    END { for (path in all) printf "%7d %7d %7d  %s\n", all[path], e[path], t[path], path }' "$work/places" | sort -k1,1nr -k4,4 > "$work/files"
awk -v top="$top" 'NR <= top { printf "%7d %7d  %s\n", $2, $3, $4 }' "$work/files"
echo "(of $(awk 'END { print NR }' "$work/files") files)"
echo "By program (E7004 / W7004), the programs with a place:"
awk -F'\t' 'NF == 3 && ($2 + $3) > 0 { printf "%7d %7d  %s\n", $2, $3, $1 }' "$work/programs" | sort -k3,3
echo "Programs with no place: $(awk -F'\t' 'NF == 3 && ($2 + $3) == 0 { n++ } END { print n + 0 }' "$work/programs")."
if [[ $refused -ne 0 ]]; then
    echo "check_raw_boundary.sh: $refused program(s) refused"
    exit 1
fi
places=$(awk 'END { print NR }' "$work/places")
if [[ $places -ne 0 && $only_count -eq 0 ]]; then
    echo "check_raw_boundary.sh: $places place(s) outside unsafe; the first:"
    awk -F'\t' 'NR <= 10 { print "  " $1 " " $2 " " $3 " " $4 }' "$work/places"
    exit 1
fi
