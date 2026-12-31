#!/usr/bin/env bash
# Mlx's own compiler through the fast back end (compiler/selfhost/backend/fx,
# docs/internals/fast-backend.md, "Mlx's functions"): mlx4 with MLX_FX=1 and 2,
# compared with the way it makes code without.
#
#   - Without MLX_FX and with MLX_FX=0 a program is the same bytes.
#   - tests/fx/mlx: each program exits 13 with every level, the verifier
#     running after every pass, and no function of it is refused.
#     inliner.mlx: nothing `acts` calls is still a call, what must stay
#     one is (noinline, recursion), a function only copies need has no
#     code, one whose address is asked for has. waits.mlx: a program that
#     waits on memory another process writes ends; the loop that waits
#     reads in every turn, one that counts reads its bound once.
#     fields.mlx: a struct copied for one field reads that field; a read
#     the program wrote stays. traps.mlx: every overflow and every index
#     outside traps, also one whose value nobody reads, and what stands
#     before it is done.
#   - The compiler itself, built with MLX_FX=2, compiles itself to the
#     same bytes as the compiler built without.
#   - Runtime tests of the repository's own suite (tests/*.mlx; the ones
#     named below, or with --all every one, an hour and a half) end with
#     the same status and print the same with fx as without.
#
#   tools/check_fx_mlx.sh [--all] [COMPILER]
set -euo pipefail
repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
work=$(mktemp -d /tmp/mlx-fx-mlx.XXXXXX)
trap 'rm -rf -- "${work:?}"' EXIT
fail() { echo "FAIL $1" >&2; exit 1; }
all=0
if [[ "${1:-}" == --all ]]; then
    all=1
    shift
fi
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
tests=tests/fx/mlx
unset MLX_FX MLX_FX_DUMP MLX_FX_PASSES MLX_FX_LIMIT MLX_FX_FUNCTION

status_of() {
    local status=0
    { timeout -k 2 60 "$@" < /dev/null > "$work/out" 2> "$work/err" || status=$?; } 2> /dev/null
    echo "$status"
}

programs=0
for file in "$tests"/*.mlx; do
    name=$(basename "$file" .mlx)
    "$compiler" --quiet "$file" -o "$work/$name.plain" || fail "$name.mlx does not compile"
    MLX_FX=0 "$compiler" --quiet "$file" -o "$work/$name.0" || fail "$name.mlx does not compile with MLX_FX=0"
    cmp -s "$work/$name.plain" "$work/$name.0" || fail "$name.mlx: MLX_FX=0 makes other bytes than no MLX_FX"
    for level in 1 2; do
        MLX_FX=$level MLX_FX_VERIFY=2 MLX_FX_STATS=1 "$compiler" --quiet "$file" -o "$work/$name.$level" > "$work/log" 2>&1 || fail "$name.mlx does not compile with MLX_FX=$level: $(tail -2 "$work/log")"
        grep -q '^fx: functions taken [1-9]' "$work/log" || fail "$name.mlx: MLX_FX=$level takes no function"
        if grep -q 'refused.* [1-9][0-9]*$' "$work/log"; then fail "$name.mlx: $(grep -m 1 'refused.* [1-9]' "$work/log")"; fi
    done
    for level in 0 1 2; do
        if [[ $name == traps ]]; then status=$(status_of "$work/$name.$level" values); else status=$(status_of "$work/$name.$level"); fi
        [[ $status == 13 ]] || fail "$name.mlx with MLX_FX=$level exits $status"
    done
    programs=$((programs + 1))
done

# dump FILE FUNCTION: the function as the passes leave it.
dump() { MLX_FX=2 MLX_FX_DUMP="$2:end" "$compiler" --quiet "$tests/$1.mlx" -o "$work/dumped" 2>&1; }
dump inliner acts > "$work/acts"
grep -q '^func ' "$work/acts" || fail "no function acts in the dump"
if grep -q 'call @' "$work/acts"; then fail "acts still calls: $(grep -m 1 'call @' "$work/acts")"; fi
dump inliner stays > "$work/stays"
[[ $(grep -c 'call @' "$work/stays") -eq 2 ]] || fail "stays does not make its two calls"
nm "$work/inliner.2" > "$work/names"
for name in triple half refuse byValue once onlyCopied; do
    if grep -q ":$name\$" "$work/names"; then fail "$name has code though only copies of it are used"; fi
done
for name in kept asked again; do
    grep -q ":$name\$" "$work/names" || fail "$name has no code"
done
dump waits waitDirect > "$work/waits"
[[ $(grep -c 'aload' "$work/waits") -ge 1 ]] || fail "waitDirect's load is no load that stays"
dump waits waitRecord > "$work/record"
[[ $(grep -c 'aload\| load\.' "$work/record") -eq 4 ]] || fail "waitRecord does not read its record again"
dump waits counted > "$work/counted"
if grep -q aload "$work/counted"; then fail "counted reads its bound in every turn"; fi
dump fields kindOf > "$work/kind"
[[ $(grep -c ' load\.' "$work/kind") -eq 1 ]] || fail "kindOf reads $(grep -c ' load\.' "$work/kind") times"
dump fields touched > "$work/touched"
[[ $(grep -c ' load\.' "$work/touched") -eq 1 ]] || fail "touched does not read what it says"
echo "ok   $programs programs of $tests, in both levels: verified, no function refused, inlined what may be, waited for what others write"

cases=1
while true; do
    old=$(status_of "$work/traps.0" "$cases")
    cp "$work/out" "$work/old"
    [[ $old -ne 2 ]] || break
    for level in 1 2; do
        new=$(status_of "$work/traps.$level" "$cases")
        [[ $new == "$old" ]] || fail "traps.mlx case $cases: $new with MLX_FX=$level, $old without"
        cmp -s "$work/old" "$work/out" || fail "traps.mlx case $cases prints otherwise with MLX_FX=$level"
    done
    cases=$((cases + 1))
done
[[ $cases -gt 24 ]] || fail "traps.mlx has only $((cases - 1)) cases"
echo "ok   $((cases - 1)) cases of traps.mlx end as without fx, what they printed before the trap is there"

MLX_FX=2 "$compiler" --quiet compiler/selfhost/main.mlx -o "$work/mlx4" > "$work/log" 2>&1 || fail "mlx4 does not compile with MLX_FX=2: $(tail -2 "$work/log")"
"$compiler" --quiet compiler/selfhost/main.mlx -o "$work/a" || fail "mlx4 does not compile"
"$work/mlx4" --quiet compiler/selfhost/main.mlx -o "$work/b" || fail "the mlx4 made with fx does not compile mlx4"
cmp -s "$work/a" "$work/b" || fail "the mlx4 made with fx makes another mlx4"
echo "ok   mlx4 made with fx compiles mlx4 to the same bytes ($(stat -c %s "$work/a") bytes without fx, $(stat -c %s "$work/mlx4") with)"

if [[ $all -eq 1 ]]; then
    names=$(cd tests && ls [0-9]*.mlx | sed 's/\.mlx$//')
else
    names="02_nocopy_error 101_error_set_runtime 130_function_pointer_runtime 186_threadlocal_runtime 188_inline_function_runtime
        190_recursive_inline_guard_runtime 191_inline_multi_return_runtime 225_runtime_bounds_safety 228_runtime_slice_range_safety
        298_spawn_thread_runtime 323_error_union_payload_words_runtime 393_inline_own_names_runtime 456_float_comparison_values_runtime
        489_display_modes_runtime 524_narrow_overflow_runtime 791_wide_overflow_runtime 792_wide_overflow_proven_runtime
        916_asm_threads_runtime 969_task_arena_retires_runtime 993_task_watch_threads_runtime"
fi
same=0
for name in $names; do
    file=tests/$name.mlx
    old_compiled=0
    MLX_FX=0 "$compiler" --quiet "$file" -o "$work/old.program" > "$work/log" 2>&1 || old_compiled=1
    new_compiled=0
    MLX_FX=2 "$compiler" --quiet "$file" -o "$work/new.program" > "$work/log" 2>&1 || new_compiled=1
    [[ $old_compiled == "$new_compiled" ]] || fail "$name compiles only $([[ $old_compiled == 0 ]] && echo without || echo with) fx: $(tail -2 "$work/log")"
    if [[ $old_compiled == 0 ]]; then
        old=$(status_of "$work/old.program")
        cp "$work/out" "$work/old"
        new=$(status_of "$work/new.program")
        [[ $new == "$old" ]] || fail "$name exits $new with fx, $old without"
        cmp -s "$work/old" "$work/out" || fail "$name prints otherwise with fx"
    fi
    same=$((same + 1))
done
echo "ok   $same tests of the suite end and print the same with fx as without"
