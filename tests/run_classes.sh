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
#     e7009_owned_through_const (rule R6: an `@owned` field, element, part
#     of a tuple or pointee read through a `const` path is `const`), e7009_generic_member (R6 where a generic
#     function's body names the field), e7010_immutable_to_mut,
#     e7010_local_to_immutable (with the address of a local array
#     literal), e7010_owned_undefined, e7010_undefined_pointer_to_sealed
#     (the critic's K9), e7010_constant_unknown (a module-level constant
#     without static memory), e7007_shared_direct, e7007_shared_copy,
#     e7007_shared_view (an address in a place is read to reach what is
#     behind it),
#     e7007_owned_atomic_load, e7011_shared_holds_local,
#     e7011_shared_in_const, e7011_shared_in_threadlocal,
#     e7011_owned_pointee_local (the depth check),
#     e7011_global_owner, e7011_guard_in_field, e7011_literal_element,
#     e7011_union_member,
#     e7011_owned_many_pointer, e7011_container_element (K9),
#     e7011_container_of_sealed_pointers and e7011_container_late (an
#     element that is or holds a pointer to a class-qualified type, also
#     where its layout is known later than the field), e7010_undefined_holder
#     (`undefined` for what holds one, however deep),
#     e7013_many_pointer_of_sealed_pointers, e7007_const_shared_local_read
#     (a local `const` of a `@shared` type is a place),
#     e7013_sealed_literal, e7013_sealed_undefined, e7013_sealed_method
#     (homes: tests/threads/support/sealed/vault.mlx and the directory
#     vault/ beside it), e7013_many_pointer_index (K9),
#     e7013_shared_allocator_literal (K11), e6002_class_qualified,
#     e6002_class_qualified_rules and e6002_field_builtin_class (step 14's
#     rules as errors for class-qualified types), e6008_module_value (a module-level value of
#     one stays where it is), e7004_class_cast and e7004_class_cast_generic
#     (`@bitCast` and `@alignCast` from or to one outside `unsafe`),
#     global_init_refused (what a module-level initializer through `init`
#     does not take), and e4001_bitcast_size (bytes in memory cast to a
#     value of another size);
#   - warns: w7005_atomic_through_const compiles, says each expected
#     warning, and exits 13;
#   - runs, at -O0 and -O2, exit 13: shared_atomic_runtime,
#     global_init_runtime, thread_class_runtime, sealed_home_runtime,
#     shared_heap_runtime, unsafe_undefined_runtime,
#     immutable_static_runtime (what is lifted into `@immutable` is static
#     memory), class_cast_runtime (a cast that gives or takes a class
#     leaves the address as it was, whatever its shape),
#     bitcast_words_runtime (`@bitCast` between bytes in memory and a
#     value of words: what std moves out of memory with),
#     undefined_plain_holder_runtime, const_shared_local_runtime and
#     thread_class_mixed_runtime (the class of a type that holds two);
#   - linked, programs written here: the depth check of types that name
#     themselves holds however many there are and however deep the LOCAL
#     address lies.
#
# WAITING lists the fixtures that cannot pass yet, each with what it waits
# for. They are run all the same: one that does not pass is printed as
# `wait`, and one that passes fails this script until it is taken off the
# list, so the list cannot go stale.
#
#   tests/run_classes.sh [compiler]
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q), and after it
# the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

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
# (Nothing waits: step 14 (L0), on which MLX-W7005 and the ownership
# rules as errors for class-qualified types stood, is merged under this
# step.)
declare -A WAITING=()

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
        if ! grep -F -- "$file:$number:" "$work/said" | grep -F -- "$kind: MLX-$code: " | to_end grep -qF -- "$words"; then
            echo "     $file:$number: expected $kind MLX-$code: $words"
            wrong=1
        fi
    done < <(grep -n '// expect MLX-' "$file")
    if [[ $kind == error ]]; then
        while IFS= read -r line; do
            number=${line#"$file":}
            number=${number%%:*}
            # (The line that ends a refused compile, at the file's start.)
            if [[ $number == 1 ]] && grep -qE ':1:1: error: MLX-E4001: (declaration type|function body) could not be resolved$' <<< "$line"; then continue; fi
            # (And the line sema ends a function with that has an error
            # in it, at the function's name.)
            if grep -qE ': error: MLX-E4001: semantic analysis failed in function$' <<< "$line"; then continue; fi
            if ! sed -n "${number}p" "$file" | to_end grep -q '// expect MLX-E'; then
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

for name in e7009_write_immutable e7009_owned_through_const e7009_generic_member \
    e7010_immutable_to_mut e7010_local_to_immutable e7010_owned_undefined e7010_undefined_pointer_to_sealed \
    e7010_constant_unknown e7007_shared_direct e7007_shared_copy e7007_shared_view e7007_owned_atomic_load \
    e7011_shared_holds_local e7011_shared_in_const e7011_shared_in_threadlocal e7011_owned_pointee_local e7011_global_owner \
    e7011_guard_in_field e7011_literal_element e7011_union_member e7011_owned_many_pointer e7011_container_element \
    e7013_sealed_literal e7013_sealed_undefined e7013_sealed_method e7013_many_pointer_index \
    e7011_container_of_sealed_pointers e7011_container_late e7010_undefined_holder \
    e7013_many_pointer_of_sealed_pointers e7007_const_shared_local_read \
    e7013_shared_allocator_literal e7013_sealed_generic e7007_shared_generic e7010_generic e6002_class_qualified \
    e6002_class_qualified_rules e6002_field_builtin_class e6008_module_value e7004_class_cast e7004_class_cast_generic global_init_refused \
    e4001_bitcast_size; do
    refused "$name"
done
# (An `@alignCast` from or to a class is refused in a tree counted with
# --raw-boundary=count too, and there with the class's words.)
said=$("$compiler" --quiet --raw-boundary=count "$t/e7004_class_cast.mlx" -o "$work/refused" 2>&1) && fail "e7004_class_cast compiled with --raw-boundary=count"
if grep -qF ': error: MLX-E7004: `@alignCast` from `@immutable(*const u64)`, a class-qualified type, requires unsafe' <<< "$said" \
    && grep -qF ': error: MLX-E7004: `@alignCast` to `@shared(*u64)`, a class-qualified type, requires unsafe' <<< "$said"; then
    pass "e7004_class_cast with --raw-boundary=count: \`@alignCast\` from and to a class is refused with the class's words"
else
    fail "e7004_class_cast with --raw-boundary=count: the class's words of the two \`@alignCast\` are not said"
fi
warns w7005_atomic_through_const
for name in shared_atomic_runtime global_init_runtime thread_class_runtime sealed_home_runtime shared_heap_runtime unsafe_undefined_runtime immutable_static_runtime class_cast_runtime bitcast_words_runtime \
    undefined_plain_holder_runtime const_shared_local_runtime thread_class_mixed_runtime; do
    runs "$name"
done

# linked NODES DEPTH: NODES types that name themselves behind an `@owned`
# address, and after them one that does and holds a `[]u8`, DEPTH structs
# down. Its layout is not known where the address type is written, so its
# check waits for the layout, as those of all the others do.
linked() {
    local nodes=$1 depth=$2 index file="$work/linked.mlx" status=0
    {
        for ((index = 0; index < nodes; index++)); do echo "const Node$index = struct { value: u64, next: ?@owned(*Node$index) }"; done
        echo "const Deep0 = struct { view: []u8, next: ?@owned(*Deep$depth) }"
        for ((index = 1; index <= depth; index++)); do echo "const Deep$index = struct { inner: Deep$((index - 1)) }"; done
        echo 'pub fn main() -> u8 { return 0 }'
    } > "$file"
    "$compiler" --quiet "$file" -o "$work/linked" > "$work/said" 2>&1 || status=$?
    if [[ $status -ne 0 && $(grep -c 'error: MLX-E7011' "$work/said") -eq 1 ]] \
        && grep -qF "linked.mlx:$((nodes + 1)):" "$work/said" && grep -qF 'an owner holds a LOCAL address: field `view: []u8` of `Deep0`' "$work/said"; then
        pass "$nodes types that name themselves, a LOCAL address $depth structs down: refused at its place"
    else
        fail "$nodes types that name themselves, a LOCAL address $depth structs down: exit $status, said: $(head -n 3 "$work/said")"
    fi
}
linked 0 0
linked 0 17
linked 0 30
linked 300 1
linked 1000 1

if [[ $failures -ne 0 ]]; then
    echo "run_classes.sh: $failures failure(s), $waits waiting"
    exit 1
fi
echo "run_classes.sh: all checks passed, $waits waiting"
