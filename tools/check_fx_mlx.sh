#!/usr/bin/env bash
# Mlx's own compiler through the fast back end (compiler/selfhost/backend/fx,
# docs/internals/fast-backend.md, "Mlx's functions"): mlx4 with MLX_FX=1 and 2,
# compared with the way it makes code without.
#
#   - Without MLX_FX and with MLX_FX=2 a program is the same bytes.
#   - tests/fx/mlx: each program exits 13 with every level, the verifier
#     running after every pass, and no function of it is refused.
#     inliner.mlx: nothing `acts` calls is still a call, what must stay
#     one is (noinline, recursion, parameters read above the frame), a
#     function only copies need has no code, one whose address is asked
#     for has. waits.mlx: a program that
#     waits on memory another process writes ends; the loop that waits
#     reads in every turn, one that counts reads its bound once.
#     fields.mlx: a struct copied for one field reads that field; a read
#     the program wrote stays. traps.mlx: every overflow and every index
#     outside traps, also one whose value nobody reads, and what stands
#     before it is done. frames.mlx: a crash in a function that was
#     copied, in a copy in a copy, under a call from a copy: the report's
#     frames are those it has without fx, function by function and line by
#     line. reports.mlx: built with --wide-overflow=report, where an
#     overflow is said and the program goes on: the wrapped results, and
#     the same places said, as tests/support/overflow_goes_on.mlx's.
#   - An exported variable of a shared object is reached through the GOT.
#   - In a program that switches arenas a function whose frame is above
#     32 KiB is touched a page at a time as it is entered: fx leaves it to
#     the old way, which does.
#   - Four random programs (tools/fx/random_mlx.py: checked, wrapping and
#     saturating arithmetic of every width, bounds, optionals, error
#     unions, loops) give the same numbers and end in the same traps at
#     the same lines, also where an overflow wraps or is only reported;
#     more of them: tools/fx/random_mlx.py --run COMPILER COUNT SEED.
#   - Four random programs of owners (tools/fx/random_owners.py: moved on
#     one path only, made again, left by break, return and `try`, among
#     `defer` and `errdefer`) drop each owner once and in the same order,
#     without any pass and with the simple allocator too.
#   - The compiler itself, built with MLX_FX=2, compiles itself to the
#     same bytes as the compiler built without.
#   - Runtime tests of the repository's own suite (tests/*.mlx; the ones
#     named below, or with --all every one, an hour and a half) end with
#     the same status and print the same with fx as without.
#
#   tools/check_fx_mlx.sh [--all] [COMPILER]
set -euo pipefail
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }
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
    MLX_FX=2 "$compiler" --quiet "$file" -o "$work/$name.two" || fail "$name.mlx does not compile with MLX_FX=2"
    cmp -s "$work/$name.plain" "$work/$name.two" || fail "$name.mlx: no MLX_FX makes other bytes than MLX_FX=2"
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
dump inliner frames > "$work/above"
[[ $(grep -c 'call @.*aboveFrame' "$work/above") -eq 1 && $(grep -c 'call @' "$work/above") -eq 1 ]] || fail "frames does not make its one call, of the function that reads its parameters above its frame: $(grep 'call @' "$work/above" | to_end head -n 3)"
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

# frames LEVEL HOW: the report's frames without their offsets.
frames() { { XDG_STATE_HOME="$work" "$work/frames.$1" "$2" 2>&1 || true; } 2> /dev/null | sed -n '/^  at \|^  from /{s/+0x[0-9a-f]*//;p}'; }
for how in index overflow store return; do
    frames 0 "$how" > "$work/plain"
    [[ $(wc -l < "$work/plain") -ge 3 ]] || fail "frames.mlx $how: no report without fx: $(cat "$work/plain")"
    for level in 1 2; do
        frames "$level" "$how" > "$work/said"
        [[ $level -eq 1 ]] || grep -q ' (inlined) at ' "$work/said" || fail "frames.mlx $how: nothing was copied: $(cat "$work/said")"
        sed 's/ (inlined) at / at /' "$work/said" | cmp -s "$work/plain" - || fail "frames.mlx $how: other frames with MLX_FX=$level: $(cat "$work/said")"
    done
done
echo "ok   the frames of 4 crashes in copied functions are those without fx"

for file in "$tests/reports.mlx" tests/support/overflow_goes_on.mlx; do
    for level in 0 1 2; do
        MLX_FX=$level "$compiler" --quiet --wide-overflow=report "$file" -o "$work/goes_on" || fail "$file does not compile with --wide-overflow=report and MLX_FX=$level"
        status=$(status_of "$work/goes_on" wrap)
        [[ $status == 13 ]] || fail "$file with --wide-overflow=report and MLX_FX=$level exits $status"
        sed 's/+0x[0-9a-f]*//g' "$work/err" > "$work/said"
        [[ $level -ne 0 ]] || cp "$work/said" "$work/plain"
        [[ $(grep -c 'integer overflow' "$work/plain") -ge 6 ]] || fail "$file says less than 6 overflows: $(cat "$work/plain")"
        cmp -s "$work/plain" "$work/said" || fail "$file with MLX_FX=$level says other overflows: $(diff "$work/plain" "$work/said")"
    done
done
echo "ok   --wide-overflow=report: wrapped results and every place said, as without fx"

for kind in --shared --plugin; do
    for level in 0 1 2; do
        MLX_FX=$level "$compiler" --quiet "$kind" --no-libc tests/support/native_library.mlx -o "$work/shared.so" > "$work/log" 2>&1 || fail "native_library.mlx does not compile with $kind and MLX_FX=$level: $(tail -2 "$work/log")"
        readelf -rW "$work/shared.so" > "$work/relocations"
        [[ $level -ne 0 ]] || cp "$work/relocations" "$work/plain"
        [[ $(grep -c 'GLOB_DAT.*mlx_native_library_counter' "$work/relocations") == "$(grep -c 'GLOB_DAT.*mlx_native_library_counter' "$work/plain")" ]] || fail "$kind with MLX_FX=$level: an exported variable is not reached through the GOT"
    done
done
[[ $(grep -c GLOB_DAT "$work/plain") -ge 1 ]] || fail "native_library.mlx has no exported variable in the GOT"
echo "ok   an exported variable of a shared object is reached through the GOT"

python3 - > "$work/wide.mlx" <<'PY'
# 4300 locals whose addresses are given away.
print("var sum: usize = 0\nfn note(at: usize) -> void { sum +%= at }\nnoinline fn wide(seed: usize) -> usize {")
for i in range(4300): print(f"    var v{i}: usize = seed +% {i}\n    note(@intFromPtr(&v{i}))")
print("    var all: usize = 0")
for i in range(0, 4300, 10): print("    all +%= " + " +% ".join(f"v{k}" for k in range(i, i + 10)))
print("""    return all
}
fn switches() -> void { unsafe { @arenaSwitch(8, 16) } }
pub fn main(arguments: [][*]const u8) -> u8 {
    if arguments.length > 5 { switches() }
    return if wide(1) == 4300 + 4299 * 2150 { 13 } else { 1 }
}""")
PY
for level in 0 1 2; do
    MLX_FX=$level MLX_FX_STATS=1 "$compiler" --quiet --report=frames "$work/wide.mlx" -o "$work/wide" > "$work/log" 2>&1 || fail "the program with a wide frame does not compile with MLX_FX=$level: $(tail -2 "$work/log")"
    grep -q ':wide  probed on entry$' "$work/log" || fail "a wide frame is not probed with MLX_FX=$level: $(grep frame "$work/log")"
    [[ $level -eq 0 ]] || grep -q '^fx: functions refused for their frame 1$' "$work/log" || fail "MLX_FX=$level: $(grep 'for their frame' "$work/log")"
    status=$(status_of "$work/wide")
    [[ $status == 13 ]] || fail "the program with a wide frame exits $status with MLX_FX=$level"
done
echo "ok   a frame above 32 KiB in a program that switches arenas is probed as it is entered"

random=$(python3 tools/fx/random_mlx.py --run "$compiler" 4 1 2>&1) || fail "random programs: $random"
echo "ok   $random"
random=$(python3 tools/fx/random_owners.py --run "$compiler" 4 1 2>&1) || fail "random programs of owners: $random"
echo "ok   $random"

MLX_FX=2 "$compiler" --quiet compiler/selfhost/main.mlx -o "$work/mlx4" > "$work/log" 2>&1 || fail "mlx4 does not compile with MLX_FX=2: $(tail -2 "$work/log")"
MLX_FX=0 "$compiler" --quiet compiler/selfhost/main.mlx -o "$work/a" || fail "mlx4 does not compile with MLX_FX=0"
"$work/a" --quiet compiler/selfhost/main.mlx -o "$work/c" || fail "the mlx4 made without fx does not compile mlx4"
"$work/mlx4" --quiet compiler/selfhost/main.mlx -o "$work/b" || fail "the mlx4 made with fx does not compile mlx4"
cmp -s "$work/c" "$work/b" || fail "the mlx4 made with fx makes another mlx4"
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
