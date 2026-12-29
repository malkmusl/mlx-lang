#!/usr/bin/env bash
# Counts what the ownership rules say of the programs of build.mlx
# (docs/internals/threads/SMART-THREADS.md, step 14; spec/00-language/
# ownership.xml, "The rules as warnings"): the copy rule, the drop rule
# and the move states are warnings (MLX-W6002) for the types that exist,
# and this is how many places each program has to change before they
# become errors. Nothing is built: each program is analyzed with
# `mlx4 --report=ownership`, which prints a line a place,
#
#     W6002 RULE PATH:LINE:COLUMN FUNCTION
#     deinit-move PATH:LINE:COLUMN FUNCTION
#
# The rules: `copy` (a non-copyable place passed, assigned, put into a
# literal or bound by value; a by-value receiver; `for o in`), `drop` (a
# fresh value with a `deinit` that is not bound), `deinit` (an explicit
# `deinit` that is no move of a whole local: through a pointer, on a
# field outside the owner's `deinit`, by another name, in a `defer`),
# `assign` (an assignment over a binding that still holds a value),
# `moved` (a use of a value that is moved, or moved on one path only),
# `loop` (a move inside a loop of a binding declared outside), `try` (a
# `try` after a moved argument), `defer` (a move a `defer` forbids),
# `bitcast` (`@bitCast` of a non-copyable type outside `unsafe`), `limit`
# (a function with more non-copyable bindings, or deeper loops, than the
# rules follow: what they do not follow there is not checked), `generic`
# (a body only an instance gives its types, which handles a value with one
# owner and was not read: with --raw-boundary=count alone; else such a
# body is read for each instance, and its places are under their rules).
# With them the one rule of the memory classes that is a warning for the
# types that exist (step 16; spec/00-language/threads.xml, SharedPlaces):
# `atomic` (MLX-W7005, an atomic store, read-modify-write or
# compare-exchange through a `*const T` that is not shared), printed as
#
#     W7005 atomic PATH:LINE:COLUMN FUNCTION
#
#
# A `deinit-move` is not a warning: an explicit `x.deinit()` on a whole
# local is a move of `x` from this step on, so the automatic drop no
# longer follows it and the program's code changes there (decision K7
# (a)). The programs that hold one are the ones a step that changes
# nothing else may change: they are printed as the `--except` arguments
# of tools/check_threads_identity.sh.
#
# The programs are every Mlx step of build.mlx (a program, a plugin, a
# shared object, of every group: `mlx build --dry-run --verbose` prints
# each with its compiler arguments), Nebula first. The ones
# tools/check_threads_identity.sh's list has are named as there
# (host/nebula, brixos/nebula; with them the few programs the checks
# build that build.mlx does not), the others build/STEP; a program two
# lists have with the same arguments is analyzed once. With --tests the
# numbered tests too. A std module's place is in every program that
# imports it: the totals count each place once.
#
#   tools/check_copies.sh [OPTIONS] [ITEM ...]
#
#   OPTIONS: -j JOBS (analyses at once, 2), --compiler COMPILER (by
#   default the one tools/ensure_compiler.sh names), --tests (the numbered
#   tests too), --top N (the N files with the most places, 25), --sites
#   FILE (every place, with the programs that hold it, written to FILE),
#   --except-only (only the `--except` arguments, on one line),
#   --program "ARGUMENTS" (a program of no list, by its compiler
#   arguments, the source last; counted as program/SOURCE, and alone
#   when no ITEM is named: `--program my/main.mlx`).
#   ITEM: an item of the list (host/nebula, build/tar), or a group
#   (desktop, build); by default every program.
#
# It exits 0 when every program was analyzed (whatever it counted), 1
# when the compiler refused one (a numbered test that it refuses is a
# fixture of an error, and only counted), 2 when it could not run.
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"

jobs=2
compiler=""
with_tests=0
top=25
sites_file=""
except_only=0
wanted=()
programs=()
while [[ $# -gt 0 ]]; do
    case "$1" in
    -j) jobs=$2; shift 2 ;;
    --compiler) compiler=$2; shift 2 ;;
    --tests) with_tests=1; shift ;;
    --top) top=$2; shift 2 ;;
    --sites) sites_file=$2; shift 2 ;;
    --except-only) except_only=1; shift ;;
    --program) programs+=("$2"); shift 2 ;;
    -h | --help) sed -n '2,56p' "$0"; exit 0 ;;
    -*) echo "check_copies.sh: unknown option $1" >&2; exit 2 ;;
    *) wanted+=("$1"); shift ;;
    esac
done
if [[ -z "$compiler" ]]; then
    compiler=$(tools/ensure_compiler.sh) || { echo "check_copies.sh: no compiler (tools/ensure_compiler.sh)" >&2; exit 2; }
fi
[[ -x "$compiler" ]] || { echo "check_copies.sh: $compiler is missing" >&2; exit 2; }
# (The module the sources import for the toolchain's version.)
[[ -f mlx-out/version.mlx ]] || tools/version_module.sh "$compiler" > /dev/null || { echo "check_copies.sh: no mlx-out/version.mlx" >&2; exit 2; }

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

# The lists' programs, into $work/list: GROUP <tab> ITEM <tab> COMPILER
# ARGUMENTS.
listed() {
    # The identity list.
    # (libmlxcpp.a is C++, and a line that starts with # is the list's note.)
    tools/check_threads_identity.sh list > "$work/list.identity" || { echo "check_copies.sh: tools/check_threads_identity.sh list failed" >&2; exit 2; }

    # build.mlx's Mlx steps, by name from --list (NAME KIND FILE), then each
    # with its compiler line from a dry run (the names in batches: the build
    # takes about a hundred arguments): build <tab> build/STEP <tab> ARGUMENTS.
    ./mlx build --list > "$work/steps.all" 2>&1 || { echo "check_copies.sh: ./mlx build --list failed" >&2; tail -n 3 "$work/steps.all" >&2; exit 2; }
    awk '/^steps:/ { on = 1; next } on && ($2 == "program" || $2 == "plugin" || ($2 == "shared" && $3 == "object")) { print $1 }' "$work/steps.all" > "$work/steps"
    local steps at=0 found
    mapfile -t steps < "$work/steps"
    [[ ${#steps[@]} -gt 0 ]] || { echo "check_copies.sh: ./mlx build --list names no Mlx step" >&2; exit 2; }
    : > "$work/dry"
    while [[ $at -lt ${#steps[@]} ]]; do
        ./mlx build --dry-run --verbose --force "${steps[@]:$at:64}" >> "$work/dry" 2>&1 || { echo "check_copies.sh: ./mlx build --dry-run failed" >&2; tail -n 3 "$work/dry" >&2; exit 2; }
        at=$((at + 64))
    done
    awk '
        /^\[[0-9]+\/[0-9]+\] / { name = $2; next }
        /^    / && / --quiet / && name != "" { line = $0; sub(/^    ("[^"]*"|[^ ]*) --quiet /, "", line); print "build\tbuild/" name "\t" line; name = "" }
    ' "$work/dry" | sort -u > "$work/list.build"
    found=$(awk 'END { print NR }' "$work/list.build")
    [[ $found -eq ${#steps[@]} ]] || { echo "check_copies.sh: the dry run printed $found of build.mlx's ${#steps[@]} Mlx steps" >&2; exit 2; }

    # Both lists, a program with the same arguments once (the identity
    # list's name stays), Nebula first.
    awk -F'\t' -v tests="$with_tests" -v wanted="${wanted[*]:-}" '
        # The arguments as a key: the options in order, the source last.
        function key(arguments,    count, word, i, j, held, text) {
            count = split(arguments, word, " ")
            for (i = 2; i < count; i++) {
                held = word[i]
                for (j = i - 1; j >= 1 && word[j] > held; j--) word[j + 1] = word[j]
                word[j + 1] = held
            }
            text = ""
            for (i = 1; i <= count; i++) text = text " " word[i]
            return text
        }
        BEGIN { count = split(wanted, names, " "); for (i = 1; i <= count; i++) want[names[i]] = 1 }
        /^#/ || NF < 3 || $3 !~ /\.mlx$/ { next }
        seen[key($3)]++ { next }
        count > 0 && !($1 in want) && !($2 in want) { next }
        count == 0 && $1 == "tests" && !tests { next }
        { print ($2 ~ /\/nebula$/ ? 0 : 1) "\t" NR "\t" $0 }
    ' "$work/list.identity" "$work/list.build" | sort -t "$(printf '\t')" -k1,1n -k2,2n | cut -f3- > "$work/list"
}
: > "$work/list"
# (Programs named by their arguments alone need no list.)
if [[ ${#programs[@]} -eq 0 || ${#wanted[@]} -gt 0 ]]; then
    listed
fi
for arguments in ${programs[@]+"${programs[@]}"}; do
    printf 'program\tprogram/%s\t%s\n' "${arguments##* }" "$arguments" >> "$work/list"
done
total=$(awk 'END { print NR }' "$work/list")
[[ $total -gt 0 ]] || { echo "check_copies.sh: no program of the list is named ${wanted[*]:-}" >&2; exit 2; }

# split_words LINE: LINE's words into `words` ("double quotes" keep a
# space in a word, as the build writes a command line).
split_words() {
    words=()
    local line=$1 word="" quoted=0 some=0 at char
    for ((at = 0; at < ${#line}; at++)); do
        char=${line:at:1}
        if [[ $char == '"' ]]; then
            quoted=$((1 - quoted))
            some=1
        elif [[ $char == ' ' && $quoted -eq 0 ]]; then
            if [[ $some -eq 1 ]]; then
                words+=("$word")
                word=""
                some=0
            fi
        else
            word+=$char
            some=1
        fi
    done
    [[ $some -eq 0 ]] || words+=("$word")
}

# One program: its report in $work/reports/N (the compiler's stdout), its
# status in N.status.
mkdir -p "$work/reports"
analyze() {
    local number=$1 status=0 words
    split_words "$2"
    "$compiler" --quiet --report=ownership "${words[@]}" > "$work/reports/$number" 2> "$work/reports/$number.err" || status=$?
    echo "$status" > "$work/reports/$number.status"
}
number=0
running=0
while IFS=$'\t' read -r group item arguments; do
    number=$((number + 1))
    analyze "$number" "$arguments" &
    running=$((running + 1))
    if [[ $running -ge $jobs ]]; then
        wait -n || true
        running=$((running - 1))
    fi
done < "$work/list"
wait

# Every line of every report with its program: ITEM <tab> KIND <tab> RULE
# <tab> PLACE <tab> FUNCTION (a deinit-move has the rule `-`).
number=0
refused=0
refused_tests=0
: > "$work/lines"
: > "$work/refused"
while IFS=$'\t' read -r group item arguments; do
    number=$((number + 1))
    status=$(cat "$work/reports/$number.status" 2> /dev/null || echo 2)
    if [[ $status -ne 0 && $group == tests ]]; then
        # (The numbered tests hold the fixtures the compiler is to refuse.)
        refused_tests=$((refused_tests + 1))
    elif [[ $status -ne 0 ]]; then
        refused=$((refused + 1))
        echo "$item (exit $status): $(grep -m 1 'error' "$work/reports/$number.err" || echo 'no error line')" >> "$work/refused"
    fi
    awk -v item="$item" '
        $1 == "deinit-move" { print item "\tmove\t-\t" $2 "\t" $3; next }
        $1 ~ /^W[0-9]+$/ { print item "\t" $1 "\t" $2 "\t" $3 "\t" $4 }
    ' "$work/reports/$number" >> "$work/lines"
    echo "$item" >> "$work/items"
done < "$work/list"

if [[ $except_only -eq 1 ]]; then
    # (A build/STEP and a program/SOURCE are no items of the identity list.)
    awk -F'\t' '$2 == "move" && $1 !~ /^(build|program)\// && !seen[$1]++ { printf "%s--except %s", (n++ ? " " : ""), $1 } END { if (n) print "" }' "$work/lines"
    [[ $refused -eq 0 ]] || exit 1
    exit 0
fi

rules="copy drop deinit assign moved loop try defer bitcast limit generic atomic"
echo "The ownership rules as warnings (MLX-W6002; 'atomic' is MLX-W7005), by program ($total programs, $compiler):"
echo
awk -F'\t' -v rules="$rules" '
    BEGIN { count = split(rules, rule, " ") }
    FNR == NR { order[++programs] = $1; next }
    $2 == "move" { moves[$1]++; next }
    { warned[$1]++; by[$1, $3]++ }
    END {
        printf "%-46s %6s", "program", "places"
        for (i = 1; i <= count; i++) printf " %7s", rule[i]
        printf " %12s\n", "deinit-moves"
        for (p = 1; p <= programs; p++) {
            name = order[p]
            if (!warned[name] && !moves[name]) { clean++; continue }
            printf "%-46s %6d", name, warned[name]
            for (i = 1; i <= count; i++) printf " %7d", by[name, rule[i]]
            printf " %12d\n", moves[name]
        }
        printf "\n%d programs with nothing to change and no deinit-move.\n", clean
    }
' "$work/items" "$work/lines"
if [[ $refused_tests -gt 0 ]]; then
    echo "($refused_tests of them are tests the compiler refuses, as before: their fixtures of errors.)"
fi

# The places, each once (a std module's place is in every program that
# imports it).
awk -F'\t' '$2 != "move" && !seen[$3 "\t" $4]++ { print $3 "\t" $4 "\t" $5 }' "$work/lines" > "$work/places"
awk -F'\t' '$2 == "move" && !seen[$4]++ { print $4 "\t" $5 }' "$work/lines" > "$work/moves"
echo
echo "Places, each counted once: $(awk 'END { print NR }' "$work/places") (the sum over the programs is $(awk -F'\t' '$2 != "move" { n++ } END { print n + 0 }' "$work/lines"))."
awk -F'\t' -v rules="$rules" '
    BEGIN { count = split(rules, rule, " ") }
    { by[$1]++ }
    END { for (i = 1; i <= count; i++) printf "    %-8s %6d\n", rule[i], by[rule[i]] }
' "$work/places"
echo
echo "By part of the tree (places, each once):"
awk -F'\t' '
    {
        path = $2
        sub(/:[0-9]+:[0-9]+$/, "", path)
        parts = split(path, part, "/")
        key = part[1]
        if (parts > 2 && (part[1] == "projects" || part[1] == "std" || part[1] == "compiler" || part[1] == "tools")) key = part[1] "/" part[2]
        if (parts > 3 && part[1] == "projects" && (part[2] == "desktop" || part[2] == "brix")) key = key "/" part[3]
        by[key]++
    }
    END { for (key in by) printf "%6d  %s\n", by[key], key }
' "$work/places" | sort -k1,1nr -k2,2
echo
echo "The $top files with the most places:"
awk -F'\t' '{ path = $2; sub(/:[0-9]+:[0-9]+$/, "", path); by[path]++ } END { for (path in by) printf "%6d  %s\n", by[path], path }' "$work/places" | sort -k1,1nr -k2,2 > "$work/files"
awk -v top="$top" 'NR <= top' "$work/files"
echo "(of $(awk 'END { print NR }' "$work/files") files)"
echo
moves=$(awk 'END { print NR }' "$work/moves")
echo "Explicit \`deinit\` calls taken as moves, where the program changes (K7 (a)): $moves places"
sort -t "$(printf '\t')" -k1,1 "$work/moves" | awk -F'\t' '{ printf "    %s  %s\n", $1, $2 }'
echo
echo "The programs that hold one (those of the identity list leave it at this step):"
awk -F'\t' '$2 == "move" && !seen[$1]++ { n++; print "    " $1 } END { if (!n) print "    none" }' "$work/lines"
excepts=$(awk -F'\t' '$2 == "move" && $1 !~ /^(build|program)\// && !seen[$1]++ { printf "%s--except %s", (n++ ? " " : ""), $1 }' "$work/lines")
if [[ -n "$excepts" ]]; then
    echo
    echo "For tools/check_threads_identity.sh: $excepts"
fi
if [[ -n "$sites_file" ]]; then
    # Every place with its rule, its function and the programs that hold it.
    awk -F'\t' '
        { key = ($2 == "move" ? "deinit-move" : $2 " " $3) "\t" $4 "\t" $5; if (!(key in held)) order[++count] = key; held[key] = held[key] (held[key] == "" ? "" : ",") $1 }
        END { for (i = 1; i <= count; i++) print order[i] "\t" held[order[i]] }
    ' "$work/lines" > "$sites_file"
    echo
    echo "Every place, with the programs that hold it: $sites_file"
fi
if [[ $refused -ne 0 ]]; then
    echo
    echo "check_copies.sh: the compiler refused $refused of $total programs:" >&2
    cat "$work/refused" >&2
    exit 1
fi
