#!/usr/bin/env bash
# What a task or a Safe Thread would be refused for if it called a function
# of std (rule R5 of Smart Threads; spec/00-language/threads.xml, Globals):
# `mlx4 --report=threads-all` reads every function of a program as if it
# were the body of a task and lists the places where one reaches a variable
# that is written (MLX-E7008), an extern function outside `unsafe`
# (MLX-E7012) or std.turns, the main thread's arena (MLX-E7015). This runs
# it with every module of std as the root, for Linux and for brixOS, and
# compares the list with tools/std_reach.baseline:
#
#   - an entry the baseline does not have fails the check: std has a
#     variable that two threads can write. A table is built at compile time
#     or published with an atomic; a word is `@shared`; what a caller works
#     with goes into the caller's own struct;
#   - an entry of the baseline that is no longer listed fails it too, so
#     that the baseline only shrinks on purpose: `--update` rewrites it.
#
# What the baseline holds is the main thread's by decision (docs/internals/
# threads/SMART-THREADS.md, step 23): installing the crash handler, frames,
# the live view's own thread and signals, brixOS's events and upcalls, the
# loops std.build, std.http's server and std.ui's panel run on a thread's own
# arena, and Android's native activity. A task that calls one of these is
# refused.
#
# An entry is what is reached and the file where, without lines and chains:
#
#     E7008 PATH GLOBAL        E7012 PATH EXTERN        E7015 PATH FUNCTION
#
# Generic functions are read where a module instantiates them; a module the
# compiler refuses for a target is said and not counted.
#
#   tools/check_std_reach.sh [-j JOBS] [--compiler COMPILER] [--update | MODULE.mlx...]
#
# With MODULEs (and what they import) only new entries are looked for.
# Exit status: 0 the list is the baseline; 1 it differs; 2 it could not run.
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
jobs=2
compiler=""
update=0
only=()
while [[ $# -gt 0 ]]; do
    case $1 in
        -j) jobs=$2; shift 2 ;;
        --compiler) compiler=$2; shift 2 ;;
        --update) update=1; shift ;;
        -*) echo "check_std_reach.sh: unknown argument $1" >&2; exit 2 ;;
        *) only+=("$1"); shift ;;
    esac
done
if [[ -z $compiler ]]; then
    compiler=$(tools/ensure_compiler.sh) || { echo "check_std_reach.sh: no compiler" >&2; exit 2; }
fi
baseline=tools/std_reach.baseline
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

# The roots: std's modules, but the variants a target picks itself
# (NAME.brixos.mlx beside NAME.mlx).
if [[ ${#only[@]} -gt 0 ]]; then
    if [[ $update -eq 1 ]]; then echo "check_std_reach.sh: --update reads every module" >&2; exit 2; fi
    printf '%s\n' "${only[@]}" > "$work/roots"
else
    git ls-files 'std/src/**.mlx' 'std/bootstrap/**.mlx' | awk -F/ '{ n = split($NF, part, "."); if (n == 2) print }' | sort > "$work/roots"
fi
total=$(awk 'END { print NR }' "$work/roots")
[[ $total -gt 0 ]] || { echo "check_std_reach.sh: no std module found" >&2; exit 2; }

mkdir -p "$work/out"
export compiler work
# (Reaching std.turns makes the compiler exit with an error after its list.)
analyze() {
    local target=$1 root=$2 out
    out=$work/out/$target.$(printf '%s' "$root" | tr '/' '_')
    if ! "$compiler" --quiet --report=threads-all "--target=$target" "$root" > "$out" 2>&1 && ! grep -q 'MLX-E7015' "$out"; then
        echo "$root" >> "$work/refused.$target"
        rm -f -- "$out"
    fi
}
export -f analyze
for target in x86_64-linux x86_64-brixos; do
    : > "$work/refused.$target"
    xargs -P "$jobs" -I{} bash -c 'analyze "$1" "$2"' _ "$target" {} < "$work/roots"
done
cat "$work"/out/x86_64-*.std_* > "$work/lines" 2> /dev/null || true
if [[ ! -s $work/lines ]]; then
    echo "check_std_reach.sh: the report listed nothing" >&2
    exit 2
fi

# The name between the backquotes after `word` in a line.
awk '
    function named(word,    at, rest) {
        at = index($0, word " `")
        if (at == 0) return "?"
        rest = substr($0, at + length(word) + 2)
        return substr(rest, 1, index(rest, "`") - 1)
    }
    function path(text) { sub(/:.*/, "", text); return text }
    $1 == "E7008" { print "E7008", path($2), named("global") }
    $1 == "E7012" { print "E7012", path($2), named("extern") }
    / error: MLX-E7015: / { print "E7015", path($1), named("reaches") }
' "$work/lines" | sort -u > "$work/entries"

echo "modules of std read for Linux and for brixOS: $total ($(sort -u "$work"/refused.* | awk 'END { print NR }') refused for a target and not counted)"
sort -u "$work"/refused.* | awk '{ print "    refused: " $0 }'
echo "by file:"
awk '{ by[$1 " " $2]++ } END { for (key in by) { split(key, part, " "); printf "%6d  %s %s\n", by[key], part[1], part[2] } }' "$work/entries" | sort -k1,1nr -k3,3

if [[ $update -eq 1 ]]; then
    {
        echo "# What a task is refused for in std (tools/check_std_reach.sh says what"
        echo "# an entry is, and --update writes this file)."
        cat "$work/entries"
    } > "$baseline"
    echo "ok   $baseline written: $(awk 'END { print NR }' "$work/entries") entries"
    exit 0
fi
[[ -f $baseline ]] || { echo "check_std_reach.sh: no $baseline (--update writes it)" >&2; exit 2; }
grep -v '^#' "$baseline" | sort -u > "$work/known" || true
comm -23 "$work/entries" "$work/known" > "$work/new"
comm -13 "$work/entries" "$work/known" > "$work/gone"
status=0
if [[ -s $work/new ]]; then
    status=1
    echo "FAIL new entries (not in $baseline): a task that calls this is refused:"
    while read -r code path name; do
        echo "    $code $path $name"
        grep -F "$path:" "$work/lines" | grep -F "\`$name\`" | sort -u | awk 'NR <= 2 { print "        " $0 }' || true
    done < "$work/new"
fi
if [[ -s $work/gone && ${#only[@]} -eq 0 ]]; then
    status=1
    echo "FAIL entries of $baseline that are no longer listed (tools/check_std_reach.sh --update takes them out):"
    awk '{ print "    " $0 }' "$work/gone"
fi
if [[ $status -eq 0 ]]; then
    if [[ ${#only[@]} -gt 0 ]]; then
        echo "ok   nothing that is not in $baseline"
    else
        echo "ok   the list is $baseline ($(awk 'END { print NR }' "$work/known") entries)"
    fi
fi
exit $status
