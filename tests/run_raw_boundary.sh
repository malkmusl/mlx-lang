#!/usr/bin/env bash
# The raw boundary, Smart Threads step L1 (docs/internals/threads/
# SMART-THREADS.md, step 15; spec/00-language/unsafe.xml, RawBoundary and
# UnsafeFunctions and ThreadTable).
#
# The fixtures say what they expect in a mark at a line's end:
#
#   // E7004 RULE    this line needs `unsafe` and has none: MLX-E7004
#                    there, with the rule's words and a `help:` line that
#                    says what to write, and a site of
#                    `mlx4 --report=raw-boundary` (E7004 RULE FILE:LINE:...)
#   // W7004 RULE    MLX-W7004, the warning (@spawnThread built for
#                    brixOS), and a site of the report
#   // refused       refused in every mode (MLX-E7004: an `unsafe fn` where
#                    a `fn` is wanted)
#
# For each fixture of a rule:
#   - the report lists the marked lines of the file with their rule, and
#     no other line of it (the same operation inside `unsafe { }` in the
#     fixture is no site);
#   - a compile fails and says MLX-E7004 with the rule's words and the
#     rule's help at each marked line, with and without
#     --raw-boundary=enforce, which is the default said in words;
#   - with each marked line written as its help says (the statement, or
#     the value of a binding or a return, inside `unsafe { }`) the file
#     compiles and says nothing: each allowed form is allowed;
#   - with --raw-boundary=count, which compiles code written before the
#     rules, the file as it stands compiles and no MLX-E7004 is said.
# The runtime fixtures exit 13 and have no site.
#
# The tree's own sources have no site (gate G1's wrapping): the last part
# runs tools/check_raw_boundary.sh over the programs of the identity
# list, which fails on the first. `--fixtures` leaves that part out (it
# takes minutes; the fixtures take one).
#
#   tests/run_raw_boundary.sh [--fixtures] [compiler]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
with_tree=1
if [[ ${1:-} == --fixtures ]]; then with_tree=0; shift; fi
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
work=$(mktemp -d)
# (The fixtures written as their help says: beside the tree's root, two
# directories deep as tests/threads is, so that their imports hold.)
mkdir -p mlx-out
wrapped=$(mktemp -d mlx-out/raw-boundary.XXXXXX)
trap 'rm -rf -- "$work" "$wrapped"' EXIT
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
        raw-system-call) echo 'is an extern("syscall") function: the kernel makes addresses from its integers, so a call of it requires unsafe' ;;
        *) echo "no words for $1" ;;
    esac
}

# What the `help:` line of a rule says to write (a part of it).
advice() {
    case $1 in
        spawn-thread) echo 'write `unsafe { @spawnThread(...) }`' ;;
        arena-switch) echo 'write `unsafe { @arenaSwitch(...) }`' ;;
        align-cast) echo 'write `unsafe { @alignCast(...) }`' ;;
        bit-cast) echo 'write `unsafe { @bitCast(...) }`' ;;
        union-member) echo 'write `unsafe { ... .' ;;
        union-store) echo 'assign a whole value of the union'"'"'s type, or write the store as `unsafe { ... .' ;;
        union-address) echo 'bind the member'"'"'s value in a `match`' ;;
        unsafe-fn-call | table-function | raw-system-call) echo '(...) }` around the call alone' ;;
        table-literal) echo '.{ ... } }`' ;;
        table-store) echo 'write the store as `unsafe { ... .' ;;
        atomic-address) echo 'write `unsafe { @atomicRmw(...) }`' ;;
        *) echo "no advice for $1" ;;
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

# refuses NAME [OPTIONS]: a compile fails, with MLX-E7004 and the rule's
# words at each line marked E7004, and under it the `help:` line of the
# rule; and the same with --raw-boundary=enforce.
refuses() {
    local name=$1 file=tests/threads/$1.mlx output code rule line text missing mode
    shift
    for mode in "" --raw-boundary=enforce; do
        if output=$("$compiler" --quiet $mode "$@" "$file" -o /dev/null 2>&1); then
            fail "$name: compiled ${mode:-by default}"
            continue
        fi
        missing=""
        while read -r code rule line; do
            [[ $code == E7004 ]] || continue
            text=$(words "$rule")
            grep -F "$file:$line:" <<< "$output" | grep -F 'error: MLX-E7004: ' | to_end grep -qF -- "$text" || missing+=" $line($rule)"
            text=$(advice "$rule")
            grep -F "$file:$line:" <<< "$output" | grep -F ': help: ' | to_end grep -qF -- "$text" || missing+=" $line($rule, its help)"
        done < <(marks "$file")
        if [[ -z $missing ]]; then
            pass "$name: refused ${mode:-by default}, MLX-E7004 and what to write at each marked line"
        else
            fail "$name ${mode:-by default}: no MLX-E7004 with the rule's words, or no help, at line$missing"
        fi
    done
}

# allows NAME [OPTIONS]: the file with each marked line written as the
# help says compiles and says nothing: `const x = unsafe { VALUE }` for a
# binding, `return unsafe { VALUE }` for a return, `unsafe { STATEMENT }`
# for any other line.
allows() {
    local name=$1 file=tests/threads/$1.mlx output
    shift
    awk '{
        n = split($0, part, "// ")
        if (n > 1 && part[n] ~ /^E7004 [a-z-]+$/) {
            line = $0
            sub(/[ \t]*\/\/ E7004 [a-z-]+$/, "", line)
            match(line, /^[ \t]*/)
            indent = substr(line, 1, RLENGTH)
            rest = substr(line, RLENGTH + 1)
            if (rest ~ /^(const|var) [A-Za-z_0-9]+(: [^=]+)? = /) {
                match(rest, / = /)
                print indent substr(rest, 1, RSTART + 2) "unsafe { " substr(rest, RSTART + 3) " }"
            } else if (rest ~ /^return /) {
                print indent "return unsafe { " substr(rest, 8) " }"
            } else {
                print indent "unsafe { " rest " }"
            }
        } else print
    }' "$file" > "$wrapped/$name.mlx"
    if output=$("$compiler" --quiet "$@" "$wrapped/$name.mlx" -o "$work/$name.allowed" 2>&1) && [[ -z $output ]]; then
        pass "$name: with each marked line inside unsafe it compiles and says nothing"
    else
        fail "$name: written as the help says it does not compile, or says: $(head -3 <<< "$output")"
    fi
}

# counts NAME [OPTIONS]: --raw-boundary=count compiles the file as it
# stands, and no MLX-E7004 is said.
counts() {
    local name=$1 file=tests/threads/$1.mlx output
    shift
    if output=$("$compiler" --quiet --raw-boundary=count "$@" "$file" -o "$work/$name.counted" 2>&1) && ! grep -qF 'MLX-E7004' <<< "$output"; then
        pass "$name: --raw-boundary=count compiles it as before"
    else
        fail "$name: --raw-boundary=count does not compile it: $(head -3 <<< "$output")"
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

for name in e7004_spawn_outside_unsafe e7004_arena_switch e7004_aligncast e7004_unsafe_fn_call e7004_unsafe_fn_pointer e7004_fillword e7004_runtime_hooks e7004_heap_pointer e7004_table_os e7004_heap_fields e7004_turns_literal e7004_bitcast_address e7004_union_member e7004_tagged_union_store e7004_atomic_pointer_arithmetic e7004_generic_body e7004_raw_system_call; do
    reports "$name"
    refuses "$name"
    allows "$name"
    counts "$name"
done
# The system calls of e7004_raw_system_call are real ones: inside unsafe
# the program runs.
status=0
"$work/e7004_raw_system_call.allowed" > /dev/null || status=$?
if [[ $status -eq 13 ]]; then pass "e7004_raw_system_call: with its calls inside unsafe it runs"; else fail "e7004_raw_system_call, its calls inside unsafe, exited $status"; fi
# A compile without -o holds the rules too (it makes the generic
# instances, and writes nothing).
if output=$("$compiler" --quiet tests/threads/e7004_generic_body.mlx 2>&1); then
    fail "e7004_generic_body: accepted without -o"
elif [[ $(grep -c 'error: MLX-E7004: .*requires unsafe\|error: MLX-E7004: member' <<< "$output") -eq $(marks tests/threads/e7004_generic_body.mlx | grep -c .) ]]; then
    pass "e7004_generic_body: refused without -o too, each place once"
else
    fail "e7004_generic_body without -o: $(grep -c 'error: MLX-E7004' <<< "$output") errors"
fi

# The warning (MLX-W7004, @spawnThread built for brixOS, wherever it
# stands): a site of the report; a compile says it on the warning channel
# at its line, with its help when not --quiet, counts it in the
# `warnings:` line and is not refused. With --raw-boundary=count a
# compile says nothing.
# warned NAME CODE [OPTIONS]
warned() {
    local name=$1 code=$2 file=tests/threads/$1.mlx output status=0 count missing="" mark rule line
    shift 2
    if ! output=$("$compiler" --quiet "$@" "$file" -o "$work/$name" 2>&1); then
        fail "$name: refused: $(head -3 <<< "$output")"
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
    output=$("$compiler" "$@" "$file" -o "$work/$name" 2>&1) || true
    if grep -F ': help: ' <<< "$output" | to_end grep -qF 'start the thread with std.thread.spawnRaw'; then pass "$name: the warning's help says what to write"; else fail "$name: no help under the warning"; fi
    output=$("$compiler" --quiet --raw-boundary=count "$@" "$file" -o "$work/$name" 2>&1) || status=1
    if [[ $status -eq 0 && -z $output ]]; then pass "$name: a compile with --raw-boundary=count says nothing"; else fail "$name: a compile with --raw-boundary=count said: $(head -2 <<< "$output")"; fi
}
reports w7004_spawn_brixos --target=x86_64-brixos
warned w7004_spawn_brixos W7004 --target=x86_64-brixos
found=$(sites tests/threads/w7004_spawn_brixos.mlx) || found="the report failed"
if [[ -z $found ]]; then pass "w7004_spawn_brixos: no MLX-W7004 when built for Linux"; else fail "w7004_spawn_brixos: sites when built for Linux: $found"; fi
if output=$("$compiler" --quiet tests/threads/w7004_spawn_brixos.mlx -o "$work/spawn_linux" 2>&1) && [[ -z $output ]]; then pass "w7004_spawn_brixos: built for Linux it compiles and says nothing"; else fail "w7004_spawn_brixos for Linux: $(head -2 <<< "$output")"; fi

# An `unsafe fn` where a `fn` is wanted: refused in every mode, at each
# line marked `refused`.
for options in "" "--raw-boundary=enforce" "--raw-boundary=count"; do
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

# A parameter written over a generic function's comptime parameters
# (`value: T`) takes what fits its type in the call's instance, in every
# mode: an integer is no address (MLX-E4001 at each line marked E4001),
# an `unsafe fn` no `fn` (each line marked `refused`); what fits goes in.
# (Where the argument has its type only in an instance of the caller, the
# place is found when that instance's body is read: by every compile that
# holds the boundary, not by one with --raw-boundary=count.)
for options in "" "--raw-boundary=count"; do
    for name in e4001_generic_argument e4001_generic_argument_instance; do
        [[ -n $options && $name == e4001_generic_argument_instance ]] && continue
        file=tests/threads/$name.mlx
        if output=$("$compiler" --quiet $options "$file" -o /dev/null 2>&1); then
            fail "$name $options: compiled"
            continue
        fi
        missing=""
        while read -r line; do
            grep -F "$file:$line:" <<< "$output" | to_end grep -qF 'error: MLX-E4001: expected `' || missing+=" $line"
        done < <(awk '/\/\/ E4001$/ { print NR }' "$file")
        while read -r line; do
            grep -F "$file:$line:" <<< "$output" | to_end grep -qF 'error: MLX-E7004: an `unsafe fn` is not a `fn`' || missing+=" $line"
        done < <(awk '/\/\/ refused$/ { print NR }' "$file")
        if [[ -z $missing ]]; then pass "$name ${options:-(no option)}: refused at each marked line"; else fail "$name $options: nothing said at line$missing"; fi
    done
done
runs generic_argument_runtime

# blocking(K): a K that is no kind is a syntax error at it.
output=$("$compiler" --quiet tests/threads/blocking_modifier_refused.mlx -o /dev/null 2>&1 || true)
if [[ "$output" == *"tests/threads/blocking_modifier_refused.mlx:3:10: error: MLX-E2001"* ]]; then
    pass "blocking_modifier_refused: MLX-E2001 at the kind"
else
    fail "blocking_modifier_refused: $output"
fi

# A `@bitCast` outside unsafe is said once, whichever rule it breaks: one
# of a non-copyable type that holds an address is the raw boundary's
# (MLX-E7004), and the ownership rules' (MLX-W6002) where the raw
# boundary only counts.
file=tests/threads/w6002_bitcast_once.mlx
reports w6002_bitcast_once
refuses w6002_bitcast_once
said() { grep -oE "^$file:(15|20|25|27):[0-9]+: (warning|error): MLX-[EW][0-9]+" | sed "s|^$file:||; s|:[0-9]*: | |; s|: MLX-| |"; }
found=$("$compiler" --quiet --raw-boundary=count "$file" -o "$work/once" 2>&1 | said) || true
if [[ "$found" == $'15 warning W6002\n20 warning W6002' ]]; then pass "w6002_bitcast_once: with --raw-boundary=count, MLX-W6002 once at each"; else fail "w6002_bitcast_once, counted: $found"; fi
found=$("$compiler" --quiet "$file" -o /dev/null 2>&1 | said) || true
if [[ "$found" == $'15 warning W6002\n20 error E7004' ]]; then pass "w6002_bitcast_once: MLX-E7004 instead where the raw boundary refuses"; else fail "w6002_bitcast_once: $found"; fi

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
if [[ "$(tail -1 <<< "$report")" == "raw boundary: 0 sites" ]]; then
    pass "the compiler's closure: no site (and so no T3 site, and no call of a declared unsafe fn)"
else
    fail "the compiler's closure has sites: $(awk 'NR <= 5' <<< "$report" | tr '\n' ' ')"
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

# The tree: no program of the identity list, the numbered tests with it,
# has a place.
if [[ $with_tree -eq 1 ]]; then
    if tools/check_raw_boundary.sh --tests --compiler "$compiler" > "$work/tree.out" 2>&1; then
        pass "the tree: $(grep -m1 '^Programs analyzed' "$work/tree.out") $(grep -m1 '^Places' "$work/tree.out")"
    else
        fail "the tree has places outside unsafe (tools/check_raw_boundary.sh --tests): $(grep -m1 '^Places' "$work/tree.out"; tail -3 "$work/tree.out" | tr '\n' ' ')"
    fi
fi

if [[ $failures -ne 0 ]]; then
    echo "run_raw_boundary.sh: $failures failure(s)"
    exit 1
fi
echo "run_raw_boundary.sh: all checks passed"
