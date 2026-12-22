#!/usr/bin/env bash
# The audit of the raw boundary over std (docs/internals/threads/
# SMART-LANG.md 4.7; Smart Threads step L1): `mlx4 --report=raw-wrappers`
# lists the functions that are no `unsafe fn` in which a caller's integer
# becomes an address, the fields that are such integers, and the `pub fn`s
# that hand out a writable address made from a global or such a field
# (compiler/selfhost/driver/raw_wrappers.mlx says what a line is). This
# runs the report with every module of std as the root, for Linux and for
# brixOS, and compares what it lists with tools/raw_wrappers.baseline:
#
#   - an entry the baseline does not have fails the check: the function
#     becomes an `unsafe fn` (in a closure module: a row of table T2,
#     compiler/selfhost/sema/thread_table.mlx), the field's type is sealed
#     (in a closure module: table T3), or the code stops making an address
#     of a caller's integer;
#   - an entry of the baseline that is no longer listed fails it too, so
#     that the baseline only shrinks on purpose: `--update` rewrites it.
#
# An entry is a report line without its line numbers and its chain:
#
#     function PATH:NAME parameter N        function PATH:NAME field TYPE.FIELD
#     table PATH:NAME parameter N           (a function of table T2: the
#                                           table checked against the code)
#     type TYPE.FIELD                       returns PATH:NAME global|field|view
#
# No build runs this and no build warns: the check is run on demand.
# Generic functions are read where a module instantiates them; a module
# the compiler refuses for a target is said and not counted.
#
#   tools/check_raw_wrappers.sh [-j JOBS] [--compiler COMPILER] [--update] [--lines FILE]
#
#   --lines FILE: the report's full lines (with chains), written to FILE.
# Exit status: 0 the list is the baseline; 1 it differs; 2 it could not run.
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
jobs=2
compiler=""
update=0
lines_file=""
while [[ $# -gt 0 ]]; do
    case $1 in
        -j) jobs=$2; shift 2 ;;
        --compiler) compiler=$2; shift 2 ;;
        --update) update=1; shift ;;
        --lines) lines_file=$2; shift 2 ;;
        *) echo "check_raw_wrappers.sh: unknown argument $1" >&2; exit 2 ;;
    esac
done
if [[ -z $compiler ]]; then
    compiler=$(tools/ensure_compiler.sh) || { echo "check_raw_wrappers.sh: no compiler" >&2; exit 2; }
fi
baseline=tools/raw_wrappers.baseline
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

# The roots: std's modules, but the variants a target picks itself
# (NAME.brixos.mlx beside NAME.mlx).
git ls-files 'std/src/**.mlx' 'std/bootstrap/**.mlx' | awk -F/ '{ n = split($NF, part, "."); if (n == 2) print }' | sort > "$work/roots"
total=$(awk 'END { print NR }' "$work/roots")
[[ $total -gt 0 ]] || { echo "check_raw_wrappers.sh: no std module found" >&2; exit 2; }

mkdir -p "$work/out"
export compiler work
analyze() {
    local target=$1 root=$2 name
    name=$(printf '%s' "$root" | tr '/' '_')
    if ! "$compiler" --quiet --report=raw-wrappers "--target=$target" "$root" > "$work/out/$target.$name" 2> "$work/out/$target.$name.err"; then
        echo "$root" >> "$work/refused.$target"
        rm -f -- "$work/out/$target.$name"
    fi
}
export -f analyze
for target in x86_64-linux x86_64-brixos; do
    : > "$work/refused.$target"
    xargs -P "$jobs" -I{} bash -c 'analyze "$1" "$2"' _ "$target" {} < "$work/roots"
done

cat "$work"/out/x86_64-*.std_* 2> /dev/null | grep -v '^raw wrappers: ' | sort -u > "$work/lines" || true
if [[ ! -s $work/lines ]]; then
    echo "check_raw_wrappers.sh: the report listed nothing: $(cat "$work"/out/*.err 2> /dev/null | sort -u | awk 'NR <= 3')" >&2
    exit 2
fi
[[ -z $lines_file ]] || cp "$work/lines" "$lines_file"

# A line's entry: no line numbers, no chain.
awk '
    function place(text) { sub(/:[0-9]+:/, ":", text); return text }
    $1 == "function" { kind = ($0 ~ / \(table T2\)$/) ? "table" : "function"; print kind, place($2), $3, $4 }
    $1 == "type" { print "type", $2 }
    $1 == "returns" { print "returns", place($2), $3 }
' "$work/lines" | sort -u > "$work/entries"

count() { awk -v kind="$1" '$1 == kind { n++ } END { print n + 0 }' "$work/entries"; }
echo "std: $total modules read for Linux and for brixOS ($(sort -u "$work"/refused.* | awk 'END { print NR }') refused for a target and not counted)"
sort -u "$work"/refused.* | awk '{ print "    refused: " $0 }'
echo "raw wrappers: $(count function) functions, $(count type) fields, $(count returns) returned addresses; $(count table) entries of table T2"
echo "by file:"
awk '$1 == "function" || $1 == "returns" { path = $2; sub(/:[^:]*$/, "", path); by[path]++ } END { for (path in by) printf "%6d  %s\n", by[path], path }' "$work/entries" | sort -k1,1nr -k2,2

if [[ $update -eq 1 ]]; then
    {
        echo "# What mlx4 --report=raw-wrappers lists for std (tools/check_raw_wrappers.sh"
        echo "# says what an entry is, and --update writes this file). An entry leaves"
        echo "# when its function becomes an unsafe fn or its type is sealed."
        cat "$work/entries"
    } > "$baseline"
    echo "ok   $baseline written: $(awk 'END { print NR }' "$work/entries") entries"
    exit 0
fi
[[ -f $baseline ]] || { echo "check_raw_wrappers.sh: no $baseline (--update writes it)" >&2; exit 2; }
grep -v '^#' "$baseline" | sort -u > "$work/known" || true
comm -23 "$work/entries" "$work/known" > "$work/new"
comm -13 "$work/entries" "$work/known" > "$work/gone"
status=0
if [[ -s $work/new ]]; then
    status=1
    echo "FAIL new entries (not in $baseline): make the function an \`unsafe fn\` (a closure module: table T2), seal the type (table T3), or keep the caller's integer from becoming an address:"
    while read -r kind place rest; do
        echo "    $kind $place $rest"
        awk -v kind="$kind" -v place="$place" '{ at = $2; sub(/:[0-9]+:/, ":", at) } at == place && (kind == "returns" ? $1 == "returns" : $1 == "function") { print "        " $0 }' "$work/lines"
    done < "$work/new"
fi
if [[ -s $work/gone ]]; then
    status=1
    echo "FAIL entries of $baseline that are no longer listed (tools/check_raw_wrappers.sh --update takes them out):"
    awk '{ print "    " $0 }' "$work/gone"
fi
if [[ $status -eq 0 ]]; then echo "ok   the list is $baseline ($(awk 'END { print NR }' "$work/known") entries)"; fi
exit $status
