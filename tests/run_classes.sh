#!/usr/bin/env bash
# The compiler's part of Smart Threads step 16, L3: the memory classes
# (docs/internals/threads/SMART-THREADS.md, step 16 and decisions 3.6 #12
# and #16; spec/00-language/threads.xml; spec/04-stdlib/shared.xml).
#
# A fixture says itself what it expects. A line of tests/threads/NAME.mlx
# that ends in
#
#     // expect MLX-E7011: words
#
# must be reported at that line with that code and those words in its
# message (an E code as an error, a W code as a warning), and no error is
# reported at any other line of the file. So a fixture's allowed forms,
# which stand in the same file, are checked too.
#
#   - refused: every expected error is reported, nothing else is, and the
#     compiler's exit status is not 0. The classes: e7009_write_immutable,
#     e7009_owned_through_const (rule R6: an `@owned` field read through a
#     `const` path is `const`), e7010_immutable_to_mut,
#     e7010_local_to_immutable (with the address of a local array
#     literal), e7010_owned_undefined, e7010_undefined_pointer_to_sealed
#     (the critic's K9), e7007_shared_direct, e7007_shared_copy,
#     e7007_owned_atomic_load, e7011_shared_holds_local,
#     e7011_shared_in_const, e7011_owned_pointee_local (the depth check),
#     e7011_global_owner, e7011_guard_in_field, e7011_union_member,
#     e7011_owned_many_pointer, e7011_container_element (K9),
#     e7013_sealed_literal, e7013_sealed_undefined, e7013_sealed_method
#     (homes: tests/threads/support/sealed/vault.mlx and the directory
#     vault/ beside it), e7013_many_pointer_index (K9),
#     e7013_shared_allocator_literal (K11), e6002_class_qualified (step
#     14's rules as errors for class-qualified types), and
#     global_init_refused (what a module-level initializer through `init`
#     does not take);
#   - warns: w7005_atomic_through_const compiles, says each expected
#     warning, and exits 13;
#   - runs, at -O0 and -O2, exit 13: shared_atomic_runtime,
#     global_init_runtime, thread_class_runtime, sealed_home_runtime,
#     shared_heap_runtime.
#
# WAITING lists the fixtures that cannot pass yet, each with what it waits
# for. They are run all the same: one that does not pass is printed as
# `wait`, and one that passes fails this script until it is taken off the
# list, so the list cannot go stale.
#
#   tests/run_classes.sh [compiler]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
failures=0
waits=0
t=tests/threads

# (Its own part of the compiler: the fixtures landed first, as the step's
# head start orders them.)
own="this step's own compiler change, which follows on this branch"
declare -A WAITING=(
    [e7009_write_immutable]="$own"
    [e7009_owned_through_const]="$own"
    [e7010_immutable_to_mut]="$own"
    [e7010_local_to_immutable]="$own"
    [e7010_undefined_pointer_to_sealed]="$own"
    [e7007_shared_direct]="$own"
    [e7007_shared_copy]="$own"
    [e7007_owned_atomic_load]="$own"
    [e7011_shared_holds_local]="$own"
    [e7011_shared_in_const]="$own"
    [e7011_owned_pointee_local]="$own"
    [e7011_global_owner]="$own"
    [e7011_guard_in_field]="$own"
    [e7011_union_member]="$own"
    [e7011_owned_many_pointer]="$own"
    [e7011_container_element]="$own"
    [e7013_sealed_literal]="$own"
    [e7013_sealed_undefined]="$own"
    [e7013_sealed_method]="$own"
    [e7013_shared_allocator_literal]="$own"
    [global_init_refused]="$own"
    [shared_atomic_runtime]="$own"
    [global_init_runtime]="$own"
    [thread_class_runtime]="$own"
    [sealed_home_runtime]="$own"
    [shared_heap_runtime]="$own"
    [w7005_atomic_through_const]="step 14 (L0): MLX-W7005 goes out on the warning channel (diagnostic.warn), which is not on this branch yet"
    [e6002_class_qualified]="step 14 (L0): the copy rule, the drop rule and the move states are its walk (sema/ownership.mlx); this step gives it types.isClassQualified to turn W6002 into E6002"
    [e7010_owned_undefined]="step 14 (L0): the allowed forms need sema's own inside-unsafe bit (Scope.insideUnsafe) for \`unsafe { undefined }\`"
    [e7013_many_pointer_index]="step 14 (L0): the allowed form needs sema's own inside-unsafe bit (Scope.insideUnsafe) for an index in \`unsafe\`"
)

pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

# settle NAME STATUS WORDS: the outcome of fixture NAME (STATUS 0: it did
# what it is to do), with WORDS saying what; a fixture on the waiting list
# is turned round.
settle() {
    local name=$1 status=$2 words=$3
    if [[ -n ${WAITING[$name]:-} ]]; then
        if [[ $status -eq 0 ]]; then
            fail "$name passes ($words): take it off the WAITING list of tests/run_classes.sh"
        else
            echo "wait $name: ${WAITING[$name]}"
            waits=$((waits + 1))
        fi
    elif [[ $status -eq 0 ]]; then
        pass "$name: $words"
    else
        fail "$name: $words"
    fi
}

# expectations FILE KIND: what the compiler said about FILE (in
# $work/said) against the file's `// expect` lines. KIND is `error` or
# `warning`: of that kind every expected line must be there, and for
# `error` no error may stand at a line that expects none. Prints what is
# wrong; status 0 when nothing is.
expectations() {
    local file=$1 kind=$2 wrong=0 number code words line
    while IFS= read -r line; do
        number=${line%%:*}
        line=${line#*// expect MLX-}
        code=${line%%: *}
        words=${line#*: }
        if [[ $kind == error && $code == W* ]] || [[ $kind == warning && $code == E* ]]; then continue; fi
        if ! grep -F -- "$file:$number:" "$work/said" | grep -F -- "$kind: MLX-$code: " | grep -qF -- "$words"; then
            echo "     $file:$number: expected $kind MLX-$code: $words"
            wrong=1
        fi
    done < <(grep -n '// expect MLX-' "$file")
    if [[ $kind == error ]]; then
        while IFS= read -r line; do
            number=${line#"$file":}
            number=${number%%:*}
            if ! sed -n "${number}p" "$file" | grep -q '// expect MLX-E'; then
                echo "     not expected: $line"
                wrong=1
            fi
        done < <(grep -F -- "$file:" "$work/said" | grep -F ': error: ' || true)
    fi
    return $wrong
}

# refused NAME: tests/threads/NAME.mlx is refused with exactly its
# expected errors.
refused() {
    local name=$1 file=$t/$1.mlx status=0 report=""
    if "$compiler" --quiet "$file" -o "$work/refused" > "$work/said" 2>&1; then
        settle "$name" 1 "compiled; it is to be refused"
        return
    fi
    report=$(expectations "$file" error) || status=1
    if [[ $status -ne 0 && -z ${WAITING[$name]:-} ]]; then echo "$report"; fi
    settle "$name" $status "refused, $(grep -c '// expect MLX-E' "$file") expected error(s)"
}

# warns NAME: tests/threads/NAME.mlx compiles, says its expected warnings
# and exits 13.
warns() {
    local name=$1 file=$t/$1.mlx status=0 report="" exit_status=0
    if ! "$compiler" --quiet "$file" -o "$work/$name" > "$work/said" 2>&1; then
        settle "$name" 1 "did not compile: $(head -n 1 "$work/said")"
        return
    fi
    report=$(expectations "$file" warning) || status=1
    "$work/$name" || exit_status=$?
    if [[ $exit_status -ne 13 ]]; then status=1; fi
    if [[ $status -ne 0 && -z ${WAITING[$name]:-} ]]; then echo "$report"; fi
    settle "$name" $status "compiles with $(grep -c '// expect MLX-W' "$file") expected warning(s), exits $exit_status"
}

# runs NAME: tests/threads/NAME.mlx built at -O0 and at -O2 exits 13.
runs() {
    local name=$1 file=$t/$1.mlx level status exit_status words=""
    status=0
    for level in -O0 -O2; do
        exit_status=0
        if ! "$compiler" --quiet "$level" "$file" -o "$work/$name$level" > "$work/said" 2>&1; then
            status=1
            words="$words $level did not compile ($(head -n 1 "$work/said"));"
            continue
        fi
        "$work/$name$level" || exit_status=$?
        if [[ $exit_status -ne 13 ]]; then status=1; fi
        words="$words $level exits $exit_status;"
    done
    settle "$name" $status "${words# }"
}

for name in e7009_write_immutable e7009_owned_through_const \
    e7010_immutable_to_mut e7010_local_to_immutable e7010_owned_undefined e7010_undefined_pointer_to_sealed \
    e7007_shared_direct e7007_shared_copy e7007_owned_atomic_load \
    e7011_shared_holds_local e7011_shared_in_const e7011_owned_pointee_local e7011_global_owner \
    e7011_guard_in_field e7011_union_member e7011_owned_many_pointer e7011_container_element \
    e7013_sealed_literal e7013_sealed_undefined e7013_sealed_method e7013_many_pointer_index \
    e7013_shared_allocator_literal e6002_class_qualified global_init_refused; do
    refused "$name"
done
warns w7005_atomic_through_const
for name in shared_atomic_runtime global_init_runtime thread_class_runtime sealed_home_runtime shared_heap_runtime; do
    runs "$name"
done

if [[ $failures -ne 0 ]]; then
    echo "run_classes.sh: $failures failure(s), $waits waiting"
    exit 1
fi
echo "run_classes.sh: all checks passed, $waits waiting"
