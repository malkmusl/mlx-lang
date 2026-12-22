#!/usr/bin/env bash
# The raw boundary, Smart Threads step L1 (docs/internals/threads/
# SMART-THREADS.md, step 15; spec/00-language/unsafe.xml, RawBoundary and
# UnsafeFunctions and ThreadTable).
#
# The fixtures say what they expect in a mark at a line's end:
#
#   // E7004 RULE    this line needs `unsafe` and has none: a site of
#                    `mlx4 --report=raw-boundary` (E7004 RULE FILE:LINE:...)
#                    and, with --raw-boundary=enforce, MLX-E7004 there
#   // W7006 RULE    likewise for the warnings (MLX-W7006, MLX-W7004):
#   // W7004 RULE    a site of the report
#   // refused       refused in every mode (MLX-E7004: an `unsafe fn` where
#                    a `fn` is wanted)
#
# For each fixture: the report lists the marked lines of the file with
# their rule, and no other line of it; with --raw-boundary=enforce the
# compile fails and says MLX-E7004 with the rule's words at each line
# marked E7004. The runtime fixtures exit 13 and have no site.
#
# Until the tree's own sources are wrapped (gate G1) the new rules are
# counted, not refused, without --raw-boundary=enforce: std's own sites
# are in every report here, and only the fixture's lines are compared.
#
# The warnings (MLX-W7006 for a call of an extern("syscall") function
# outside unsafe, MLX-W7004 for @spawnThread built for brixOS) go to the
# warning channel of step L0 with --raw-boundary=enforce, and are sites of
# the report without it.
#
#   tests/run_raw_boundary.sh [compiler]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
failures=0

# to_end READER...: a pipe's reader that stops early (grep -q, head), and
# after it the pipe read to its end (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

# The words MLX-E7004 says for a rule (the start of its message, or what
# it holds).
words() {
    case $1 in
        spawn-thread) echo '`@spawnThread` requires unsafe' ;;
        arena-switch) echo '`@arenaSwitch` requires unsafe' ;;
        align-cast) echo '`@alignCast` requires unsafe' ;;
        bit-cast) echo 'a type that holds an address makes or shows an address: it requires unsafe' ;;
        union-member) echo 'of a union that holds an address is read, stored and addressed only inside unsafe' ;;
        union-store) echo 'assign the whole union: a store into member' ;;
        union-address) echo 'of a tagged union would outlive a change of its active member' ;;
        unsafe-fn-call) echo 'is an `unsafe fn`: a call of it requires unsafe' ;;
        table-function) echo '(table T2): a call of it requires unsafe' ;;
        table-literal) echo 'requires unsafe (table T3)' ;;
        table-store) echo 'requires unsafe (table T3)' ;;
        atomic-address) echo '`@atomicRmw` on an address takes `xchg` only outside unsafe' ;;
        *) echo "no words for $1" ;;
    esac
}

# sites FILE [OPTIONS]: the report's lines for FILE, as "CODE RULE LINE".
sites() {
    local file=$1
    shift
    "$compiler" --quiet --report=raw-boundary "$@" "$file" 2> "$work/report.err" \
        | awk -v file="$file" '$3 ~ "^" file ":" { split($3, at, ":"); print $1, $2, at[length(at) - 1] }' | sort -k3,3n -k2,2
}

# marks FILE: what the file's marks expect, in the same form.
marks() {
    awk '{ n = split($0, part, "// "); if (n > 1 && part[n] ~ /^(E7004|W7006|W7004) [a-z-]+$/) { split(part[n], mark, " "); print mark[1], mark[2], NR } }' "$1" | sort -k3,3n -k2,2
}

# reports NAME [OPTIONS]: the report of tests/threads/NAME.mlx is its marks.
reports() {
    local name=$1 file=tests/threads/$1.mlx found expected
    shift
    found=$(sites "$file" "$@") || { fail "$name: --report=raw-boundary failed: $(head -3 "$work/report.err")"; return; }
    expected=$(marks "$file")
    if [[ "$found" == "$expected" ]]; then
        pass "$name: --report=raw-boundary lists its $(grep -c . <<< "$expected" || true) marked lines and no other"
    else
        fail "$name: the report and the marks differ (< report, > marks): $(diff <(echo "$found") <(echo "$expected") | grep '^[<>]' | tr '\n' ' ')"
    fi
}

# refuses NAME: with --raw-boundary=enforce the compile fails, with
# MLX-E7004 and the rule's words at each line marked E7004.
refuses() {
    local name=$1 file=tests/threads/$1.mlx output code rule line text missing=""
    if output=$("$compiler" --quiet --raw-boundary=enforce "$file" -o /dev/null 2>&1); then
        fail "$name: compiled with --raw-boundary=enforce"
        return
    fi
    while read -r code rule line; do
        [[ $code == E7004 ]] || continue
        text=$(words "$rule")
        grep -F "$file:$line:" <<< "$output" | grep -F 'error: MLX-E7004: ' | to_end grep -qF -- "$text" || missing+=" $line($rule)"
    done < <(marks "$file")
    if [[ -z $missing ]]; then
        pass "$name: refused with --raw-boundary=enforce, MLX-E7004 at each marked line"
    else
        fail "$name: no MLX-E7004 with the rule's words at line$missing"
    fi
}

# runs NAME: tests/threads/NAME.mlx exits 13 at -O0 and -O2 and has no
# site of its own.
runs() {
    local name=$1 file=tests/threads/$1.mlx level status found
    for level in -O0 -O2; do
        status=0
        if ! "$compiler" --quiet "$level" "$file" -o "$work/$name$level" 2> "$work/build.err"; then
            fail "$name $level did not compile: $(head -3 "$work/build.err")"
            continue
        fi
        "$work/$name$level" || status=$?
        if [[ $status -eq 13 ]]; then pass "$name $level"; else fail "$name $level exited $status"; fi
    done
    found=$(sites "$file") || found="the report failed"
    if [[ -z $found ]]; then pass "$name: no site of its own"; else fail "$name: sites in a file that has all inside unsafe: $found"; fi
}

for name in e7004_spawn_outside_unsafe e7004_arena_switch e7004_aligncast e7004_unsafe_fn_call e7004_unsafe_fn_pointer e7004_fillword e7004_heap_pointer e7004_table_os e7004_heap_fields e7004_turns_literal e7004_bitcast_address e7004_union_member e7004_tagged_union_store e7004_atomic_pointer_arithmetic e7004_generic_body; do
    reports "$name"
    refuses "$name"
done

# The warnings (MLX-W7006, MLX-W7004): sites of the report; with
# --raw-boundary=enforce they are said on the warning channel, each at its
# line, counted in the compile's `warnings:` line, and refuse nothing.
# Without it a compile says none of them (until the tree's own sources
# are wrapped: gate G1).
# warned NAME CODE [OPTIONS]
warned() {
    local name=$1 code=$2 file=tests/threads/$1.mlx output status=0 count missing="" mark rule line
    shift 2
    if ! output=$("$compiler" --quiet --raw-boundary=enforce "$@" "$file" -o "$work/$name" 2>&1); then
        fail "$name: refused with --raw-boundary=enforce: $(head -3 <<< "$output")"
        return
    fi
    count=0
    while read -r mark rule line; do
        count=$((count + 1))
        grep -F "$file:$line:" <<< "$output" | to_end grep -qF "warning: MLX-$code: " || missing+=" $line"
    done < <(marks "$file")
    if [[ -z $missing && "$output" == *"warnings: $count ($code: $count)" ]]; then
        pass "$name: MLX-$code at each marked line, \`warnings: $count ($code: $count)\`, and the compile is not refused"
    else
        fail "$name: no MLX-$code at line$missing, or no \`warnings: $count ($code: $count)\` line: $(tail -1 <<< "$output")"
    fi
    output=$("$compiler" --quiet "$@" "$file" -o "$work/$name" 2>&1) || status=1
    if [[ $status -eq 0 && -z $output ]]; then pass "$name: a compile without --raw-boundary=enforce says nothing"; else fail "$name: a plain compile said: $(head -2 <<< "$output")"; fi
}
reports w7006_raw_system_call
warned w7006_raw_system_call W7006
status=0
"$work/w7006_raw_system_call" > /dev/null || status=$?
if [[ $status -eq 13 ]]; then pass "w7006_raw_system_call runs"; else fail "w7006_raw_system_call exited $status"; fi
reports w7004_spawn_brixos --target=x86_64-brixos
warned w7004_spawn_brixos W7004 --target=x86_64-brixos
found=$(sites tests/threads/w7004_spawn_brixos.mlx) || found="the report failed"
if [[ -z $found ]]; then pass "w7004_spawn_brixos: no MLX-W7004 when built for Linux"; else fail "w7004_spawn_brixos: sites when built for Linux: $found"; fi

# An `unsafe fn` where a `fn` is wanted: refused in every mode, at each
# line marked `refused`.
for options in "" "--raw-boundary=enforce"; do
    file=tests/threads/e7004_unsafe_fn_not_fn.mlx
    if output=$("$compiler" --quiet $options "$file" -o /dev/null 2>&1); then
        fail "e7004_unsafe_fn_not_fn $options: compiled"
        continue
    fi
    missing=""
    while read -r line; do
        grep -F "$file:$line:" <<< "$output" | to_end grep -qF 'error: MLX-E7004: an `unsafe fn` is not a `fn`' || missing+=" $line"
    done < <(awk '/\/\/ refused$/ { print NR }' "$file")
    if [[ -z $missing ]]; then pass "e7004_unsafe_fn_not_fn ${options:-(no option)}: MLX-E7004 at each line"; else fail "e7004_unsafe_fn_not_fn $options: nothing said at line$missing"; fi
done

# blocking(K): a K that is no kind is a syntax error at it.
output=$("$compiler" --quiet tests/threads/blocking_modifier_refused.mlx -o /dev/null 2>&1 || true)
if [[ "$output" == *"tests/threads/blocking_modifier_refused.mlx:3:10: error: MLX-E2001"* ]]; then
    pass "blocking_modifier_refused: MLX-E2001 at the kind"
else
    fail "blocking_modifier_refused: $output"
fi

# A `@bitCast` outside unsafe is said once, whichever rule it breaks: one
# of a non-copyable type that holds an address is the ownership rules'
# (MLX-W6002) while the raw boundary only counts, and the raw boundary's
# (MLX-E7004) once it refuses.
file=tests/threads/w6002_bitcast_once.mlx
reports w6002_bitcast_once
refuses w6002_bitcast_once
said() { grep -oE "^$file:(15|20|25|27):[0-9]+: (warning|error): MLX-[EW][0-9]+" | sed "s|^$file:||; s|:[0-9]*: | |; s|: MLX-| |"; }
found=$("$compiler" --quiet "$file" -o "$work/once" 2>&1 | said) || true
if [[ "$found" == $'15 warning W6002\n20 warning W6002' ]]; then pass "w6002_bitcast_once: MLX-W6002 once at each"; else fail "w6002_bitcast_once: $found"; fi
found=$("$compiler" --quiet --raw-boundary=enforce "$file" -o /dev/null 2>&1 | said) || true
if [[ "$found" == $'15 warning W6002\n20 error E7004' ]]; then pass "w6002_bitcast_once: with --raw-boundary=enforce, MLX-E7004 instead where it refuses"; else fail "w6002_bitcast_once, enforced: $found"; fi

runs unsafe_fn_runtime
runs blocking_modifier_runtime
runs turns_undefined_runtime

# The tests the step leaves as they were.
for name in 298_spawn_thread_runtime 315_tinypage_runtime 390_heap_runtime; do
    file=tests/$name.mlx
    status=0
    if ! "$compiler" --quiet "$file" -o "$work/numbered" 2> "$work/build.err"; then
        fail "$file did not compile: $(head -3 "$work/build.err")"
        continue
    fi
    "$work/numbered" > /dev/null 2>&1 || status=$?
    if [[ $status -eq 13 ]]; then pass "$file runs as before"; else fail "$file exited $status"; fi
done

# The table and the tree. T3 holds outside the closure modules only, and
# thread_table.mlx lists them by name: the compiler's own program loads
# exactly its closure, so a T3 site in it is a closure module the list
# lacks. And the compiler's own sources use no `unsafe fn` (the previous
# compiler and mlx0 build them).
report=$("$compiler" --quiet --report=raw-boundary compiler/selfhost/main.mlx 2> /dev/null) || report="failed"
if [[ "$report" == *"raw boundary: "* ]] && ! grep -qE '^E7004 (table-literal|table-store|unsafe-fn-call) ' <<< "$report"; then
    pass "the compiler's closure: no T3 site and no call of a declared unsafe fn ($(tail -1 <<< "$report"))"
else
    fail "the compiler's closure has T3 sites or unsafe fn calls: $(grep -E '^E7004 (table-literal|table-store|unsafe-fn-call) ' <<< "$report" | to_end head -5)"
fi

# The audit (--report=raw-wrappers): a function of table T2 is found by
# the report itself, with the chain to where the address is made, and an
# allocator that rounds its own mapping is not listed. The whole list for
# std is tools/check_raw_wrappers.sh's (minutes, so it is not run here).
wrappers=$("$compiler" --quiet --report=raw-wrappers tools/codemap/main.mlx 2> /dev/null) || wrappers="failed"
if grep -qE '^function std/src/turns\.mlx:[0-9]+:fillWord parameter 1 -> address made at std/src/turns\.mlx:[0-9]+ \(table T2\)$' <<< "$wrappers"; then
    pass "--report=raw-wrappers lists fillWord with its chain and the table's mark"
else
    fail "--report=raw-wrappers does not list fillWord: $(grep -F 'fillWord' <<< "$wrappers" | to_end head -3)"
fi
if grep -qE '^function [^ ]*:heapAlloc ' <<< "$wrappers"; then
    fail "--report=raw-wrappers lists heapAlloc: $(grep -E '^function [^ ]*:heapAlloc ' <<< "$wrappers" | to_end head -3)"
else
    pass "--report=raw-wrappers does not list heapAlloc"
fi
if [[ "$(tail -1 <<< "$wrappers")" =~ ^raw\ wrappers:\ [0-9]+\ functions\ \(and\ [0-9]+\ of\ table\ T2\),\ [0-9]+\ fields,\ [0-9]+\ returned\ addresses$ ]]; then
    pass "--report=raw-wrappers ends with its counts ($(tail -1 <<< "$wrappers"))"
else
    fail "--report=raw-wrappers ends with: $(tail -1 <<< "$wrappers")"
fi
# Alone, the report makes no code: a module that is no program is read.
if "$compiler" --quiet --report=raw-wrappers std/src/turns.mlx > "$work/wrappers.out" 2> "$work/wrappers.err" && grep -q '^raw wrappers: ' "$work/wrappers.out" && [[ ! -e a.out ]]; then
    pass "--report=raw-wrappers reads a module that is no program and writes no file"
else
    fail "--report=raw-wrappers on std/src/turns.mlx: $(head -2 "$work/wrappers.err")"
fi

if [[ $failures -ne 0 ]]; then
    echo "run_raw_boundary.sh: $failures failure(s)"
    exit 1
fi
echo "run_raw_boundary.sh: all checks passed"
