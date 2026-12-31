#!/usr/bin/env bash
# mlx-cc, the C compiler in Mlx (compiler/cc):
#
#   - it builds with the Mlx compiler, and finds its own headers next to
#     the program (include/); its modules' variables are all in the
#     prefix snapshot's lists (tools/cc_snapshot_state.py --check);
#   - -E: compiler/cc/tests/preprocess.c (C11 6.10.3.5's examples and
#     more directives) preprocesses to preprocess.expected;
#   - every test program in compiler/cc/tests (NAME.c, with NAME2.c as its
#     second file when there is one, and the options of NAME.flags, such
#     as -std=c23) compiles, on mlxlibc by default (its loader, found as
#     `libc/libmlxc.so.1` next to mlx-cc, the program's interpreter), and
#     runs printing what NAME.expected says (stdout and stderr, then the
#     exit status), as the program gcc made of it did when the file was
#     written;
#     (the tests directory is an include directory, for #embed <...>);
#   - diagnostics: each NAME.c of compiler/cc/tests/diagnostics is
#     refused with the message of NAME.error (a structure given or taken
#     where C11 6.5.16.1 allows none of its type), as gcc refuses it;
#   - -std=: each variant from c89 to gnu23 predefines what gcc does
#     (tests/standards.c prints __STDC_VERSION__, __STRICT_ANSI__,
#     `linux` and `unix`);
#   - the same programs built with --host-libc (the host's dynamic loader
#     and C library) print the same on the host's libc, and run alike
#     under mlxlibc as their dynamic loader and C library (`libmlxc.so.1
#     PROGRAM`, an empty environment but for the path to the libm built
#     next to it): a program built for glibc runs on it unchanged; and one
#     built with --dynamic-linker naming mlxlibc starts on it by itself;
#     without mlxlibc beside it and without --host-libc, mlx-cc refuses to
#     link (it never falls back on the host's C library);
#   - -Wl,-rpath,'$ORIGIN/lib' (mlx-ld's -rpath): the program has that
#     DT_RUNPATH and finds its library (an Mlx plugin) in lib/ beside
#     it, run from anywhere and moved elsewhere, with no
#     LD_LIBRARY_PATH; mlx-ld joins its -rpath options in order;
#   - tests/pasconfig.c, libpas's shape (a configuration built as a
#     compound literal, passed by value down always_inline calls): in the
#     LIR of `allocate` after optimization there is no copy of it and no
#     zeroing left (region_loads.mlx), and its frame holds no place
#     (frame.mlx);
#   - tests/compareloads.c: a load read only by the branch after it is
#     compared in memory (cmp BYTE PTR [rdi+5], 0x21), one read of the
#     load's width, where the constant is one its bytes can hold; not a
#     value read twice, a float, a bit field or a register's
#     (MLX_CC_COMPARE_LOADS=0 turns it off);
#   - tests/coldlast.c: the block of a crash (a call of a function that
#     does not return) goes behind its function's other code, so the code
#     after the check follows its branch (block_order.mlx); not a block
#     that returns, nor one that is the last already
#     (MLX_CC_COLD_LAST=0 turns it off);
#   - tests/savepoints.c: with MLX_CC_SAVE_POINTS=1 a function saves its
#     callee-saved registers where its blocks first use them
#     (save_points.mlx), so the short way
#     out of `cached` neither saves nor restores, each register by
#     itself (a parameter's on entry, the long way's where it starts); on
#     entry when the long way joins the short one again (with
#     MLX_CC_SAVE_POINTS=1; without, always on entry); no caller's
#     register comes back changed;
#   - tests/barriers.c: an asm without an instruction does what it says: a
#     load is made again after `asm volatile("" ::: "memory")`, the signal
#     fence and an acquiring load, in a loop too, and a store stays before
#     it, without an instruction of their own, where the same function
#     without them loads once; "+r" gives back what the optimizer does not
#     know; a value given to it is kept until there; a function reads and
#     saves the callee-saved registers its asm names;
#   - tests/floatbuiltins.c: __builtin_fabs, isnan, isinf, isfinite
#     evaluate their operand once, without a branch;
#   - tests/declared.c: constructor and destructor functions, asm labels,
#     register variables of asm statements, #pragma push_macro;
#   - separate compilation: every program again from objects (-c, one
#     per .c file; the second file through an archive mlx-ar made, found
#     by -L and -l) linked by mlx-cc, printing the same on mlxlibc (the
#     default) and on the host's libc (--host-libc);
#   - those objects are divided into parts as relocatable.mlx says
#     (compiler/selfhost/object/parts_check.mlx), but for those with
#     file-level asm, which no linker may take apart; objectparts.o holds
#     the statics marked `used`, those something refers to and no others,
#     no text of a function's name nobody reads, and const objects among
#     what is only read.
#
#   tools/check_cc.sh [compiler]
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
work=$(mktemp -d /tmp/mlx-cc.XXXXXX)
trap 'rm -rf -- "$work"' EXIT
fail() { echo "FAIL $1" >&2; exit 1; }

# The toolchain in tool/ (mlx-cc, mlx-ld, mlx-ar, include/, libc/), apart
# from the programs (one of them is called libc).
tool="$work/tool"
mkdir -p "$tool"
"$compiler" --quiet compiler/cc/main.mlx -o "$tool/mlx-cc" || fail "mlx-cc does not build"
cp -r compiler/cc/include "$tool/include"
cc="$tool/mlx-cc"
"$compiler" --quiet compiler/ld/main.mlx -o "$tool/mlx-ld" || fail "mlx-ld does not build"
"$compiler" --quiet compiler/cc/ar.mlx -o "$tool/mlx-ar" || fail "mlx-ar does not build"
echo "ok   mlx-cc builds ($(stat -c %s "$cc") bytes), and mlx-ld and mlx-ar"
# mlxlibc next to mlx-cc (libc/libmlxc.so.1; mlx-out/libc is beside
# mlx-out/bin): what the programs start on by default.
tools/build_mlxlibc.sh --compiler "$compiler" --out "$tool/libc" > /dev/null || fail "mlxlibc does not build"
lib="$tool/libc/libmlxc.so.1"
# and its headers made by mlx-cheaders (include/mlxlibc, as
# mlx-out/include/mlxlibc), before mlx-cc's own but with --host-libc.
"$compiler" --quiet compiler/cc/cheaders.mlx -o "$work/mlx-cheaders" || fail "mlx-cheaders does not build"
"$work/mlx-cheaders" "$tool/include/mlxlibc" compiler/libc/api/*.mlx > /dev/null || fail "mlx-cheaders does not make mlxlibc's headers"
# Every module-level variable is in a prefix snapshot or marked `(per run)`.
python3 tools/cc_snapshot_state.py --check || fail "the prefix snapshot's lists of variables are out of date"
echo "ok   the prefix snapshot's lists name every variable of the compiler's modules"

tests=compiler/cc/tests
(cd "$tests" && "$cc" -E preprocess.c) > "$work/preprocess.out" 2> "$work/preprocess.err" || fail "-E: $(head -3 "$work/preprocess.err")"
cmp -s "$tests/preprocess.expected" "$work/preprocess.out" || fail "-E differs: $(diff "$tests/preprocess.expected" "$work/preprocess.out" | to_end head -10)"
echo "ok   -E: the C11 examples expand as the standard says"

# The test programs: NAME.c (and NAME2.c), their expected output.
programs=()
for source in "$tests"/*.c; do
    name=$(basename "$source" .c)
    [[ $name == preprocess || $name == standards || $name == *2 ]] && continue
    programs+=("$name")
done
mkdir -p "$work/run"
for name in "${programs[@]}"; do
    files=("$tests/$name.c")
    [[ -f "$tests/${name}2.c" ]] && files+=("$tests/${name}2.c")
    flags=()
    [[ -f "$tests/$name.flags" ]] && read -r -a flags < "$tests/$name.flags"
    "$cc" "${flags[@]}" -I "$tests" -o "$work/$name" "${files[@]}" 2> "$work/$name.cc" || fail "$name does not compile: $(head -5 "$work/$name.cc")"
    [[ ! -s "$work/$name.cc" ]] || fail "$name: the compiler said: $(head -5 "$work/$name.cc")"
    grep -qaF "$lib" "$work/$name" || fail "$name does not name mlxlibc's loader ($lib) as its interpreter"
    status=0
    (cd "$work/run" && timeout 20 "$work/$name" arg > "$work/$name.out" 2>&1) || status=$?
    echo "exit $status" >> "$work/$name.out"
    cmp -s "$tests/$name.expected" "$work/$name.out" || fail "$name prints otherwise (expected < > got): $(diff "$tests/$name.expected" "$work/$name.out" | to_end head -12)"
done
echo "ok   ${#programs[@]} programs compile on mlxlibc (by default) and run as expected: ${programs[*]}"

# Diagnostics (compiler/cc/tests/diagnostics): each NAME.c is refused
# with the message of NAME.error (as tools/check_cpp.sh holds C++'s, in
# compiler/cc/tests/cpp/diagnostics).
diagnosed=()
for source in "$tests"/diagnostics/*.c; do
    name=$(basename "$source" .c)
    (cd "$tests/diagnostics" && "$cc" -c -o /dev/null "$name.c") 2> "$work/$name.err" && fail "$name compiled"
    grep -qxF "$(cat "$tests/diagnostics/$name.error")" "$work/$name.err" || fail "$name says otherwise: $(head -3 "$work/$name.err")"
    diagnosed+=("$name")
done
echo "ok   ${#diagnosed[@]} programs refused with their messages: ${diagnosed[*]}"

# GCC vector types (compiler/cc/vector.mlx): an operation SSE2 has is
# its packed instruction (paddd, mulps, pcmpgtw xmm0 <- xmm1), and lane
# by lane, with none of them, under MLX_CC_VECTOR_LANES=1.
# (The packing of the front end, as the old code generator emits it; the
# fast one packs by itself, check_fx_vector.sh.)
MLX_FX=0 "$cc" -c -o "$work/vectorpacked.o" "$tests/vectorpacked.c" || fail "vectorpacked.c does not compile"
MLX_FX=0 MLX_CC_VECTOR_LANES=1 "$cc" -c -o "$work/vectorlanes.o" "$tests/vectorpacked.c" || fail "vectorpacked.c does not compile lane by lane"
for bytes in '\x66\x0f\xfe\xc1' '\x0f\x59\xc1' '\x66\x0f\x65[\xc1\xc8]'; do
    LC_ALL=C grep -qaP "$bytes" "$work/vectorpacked.o" || fail "vectorpacked: the packed instruction $bytes is not in the object"
    ! LC_ALL=C grep -qaP "$bytes" "$work/vectorlanes.o" || fail "vectorpacked: MLX_CC_VECTOR_LANES=1 still packs ($bytes)"
done
echo "ok   vectorpacked: a vector's +, * and > are paddd, mulps and pcmpgtw; lane by lane with MLX_CC_VECTOR_LANES=1"

# libpas's configuration: built on the stack at every call before
# (12 µs an allocation in bmalloc), now folded into its fields' values.
MLX_FX=0 MLX_CC_LIR_TRACE=1 "$cc" -c -o "$work/pasconfig.o" "$tests/pasconfig.c" 2> "$work/pasconfig.trace" || fail "pasconfig.c does not compile with the LIR trace"
left=$(awk '/^lir optimized allocate:/ {on = 1; next} on && /^lir/ {exit} on && ($2 == "mem_copy" || $2 == "external") {n++} END {print n + 0}' "$work/pasconfig.trace")
[[ $left == 0 ]] || fail "pasconfig: $left copies or zeroings of the configuration are left in allocate"
frame=$(sed -n 's/^lir: frame of allocate: [0-9]* bytes compacted to \([0-9]*\),.*/\1/p' "$work/pasconfig.trace")
[[ $frame == 0 ]] || fail "pasconfig: allocate's frame keeps ${frame:-all its} bytes of places"
echo "ok   pasconfig: allocate copies and zeroes no configuration, and its frame holds no place"

# Small structures out of the frame (compiler/cc/split.mlx): points and
# rectangles through inlined calls are slots; a structure whose address a
# call gets and a volatile one keep their places.
MLX_FX=0 MLX_CC_LIR_TRACE=1 "$cc" -c -o "$work/splitplaces.o" "$tests/splitplaces.c" 2> "$work/splitplaces.trace" || fail "splitplaces.c does not compile with the LIR trace"
for name in k_points zeroed; do
    grep -q "^lir optimized $name:" "$work/splitplaces.trace" || fail "splitplaces: the trace does not show $name"
    left=$(awk -v f="lir optimized $name:" '$0 == f {on = 1; next} on && /^lir/ {exit} on && $2 == "frame_local" {n++} END {print n + 0}' "$work/splitplaces.trace")
    [[ $left == 0 ]] || fail "splitplaces: $name keeps $left addresses of frame places (its structures are to be slots)"
done
for name in handed_out volatile_object; do
    left=$(awk -v f="lir optimized $name:" '$0 == f {on = 1; next} on && /^lir/ {exit} on && $2 == "frame_local" {n++} END {print n + 0}' "$work/splitplaces.trace")
    [[ $left != 0 ]] || fail "splitplaces: $name keeps no frame place (its structure is to stay in memory)"
done
MLX_CC_SPLIT=0 "$cc" -o "$work/splitplaces_off" "$tests/splitplaces.c" 2> "$work/splitplaces_off.cc" || fail "splitplaces does not compile with MLX_CC_SPLIT=0"
status=0
(cd "$work/run" && timeout 20 "$work/splitplaces_off" arg > "$work/splitplaces_off.out" 2>&1) || status=$?
echo "exit $status" >> "$work/splitplaces_off.out"
cmp -s "$tests/splitplaces.expected" "$work/splitplaces_off.out" || fail "splitplaces prints otherwise with MLX_CC_SPLIT=0"
echo "ok   splitplaces: points and rectangles are slots, a structure handed out and a volatile one stay in memory"

# A load read only by the branch after it: compared in memory, where the
# constant is one its bytes can hold; not a value read twice, a float, a
# bit field, a register's, a constant out of the bytes' range.
MLX_FX=0 MLX_CC_LIR_TRACE=1 "$cc" -c -o "$work/compareloads.o" "$tests/compareloads.c" 2> "$work/compareloads.trace" || fail "compareloads.c does not compile with the LIR trace"
compared() { sed -n "s/^lir: compares in memory \([0-9]*\) of $1\$/\1/p" "$work/compareloads.trace"; }
for name in b_eq b_ne b_ge b_lt b_gt255 b_eq255 sb_lt sb_ge sb_eq sb_ne sb_gt h_eq h_lt h_ge sh_lt sh_gt sh_eq w_eq w_lt w_ge w_eqm1 sw_lt sw_ge sw_eq sw_le q_eq q_lt q_ge sq_lt sq_le p_eq q_ltr sq_ltr idx_b idx_w ptr_b ptr_nb ptr_sq; do
    [[ $(compared $name) == 1 ]] || fail "compareloads: $name compares $(compared $name) loads in memory, not its one"
done
[[ $(compared twice) == 4 ]] || fail "compareloads: twice compares $(compared twice) loads in memory, not its four"
for name in b_eq256 b_ltm1 sb_eq200 q_gt sq_gt both flt bitf reg; do
    [[ $(compared $name) == 0 ]] || fail "compareloads: $name compares $(compared $name) loads in memory (a constant its bytes cannot hold, a value read twice, a float, a bit field or a register)"
done
MLX_FX=0 MLX_CC_COMPARE_LOADS=0 MLX_CC_LIR_TRACE=1 "$cc" -c -o "$work/compareloads.o" "$tests/compareloads.c" 2> "$work/compareloads.trace" || fail "compareloads.c does not compile with MLX_CC_COMPARE_LOADS=0"
[[ -z $(grep '^lir: compares in memory [1-9]' "$work/compareloads.trace") ]] || fail "compareloads: MLX_CC_COMPARE_LOADS=0 still compares in memory"
echo "ok   compareloads: 39 loads read by a branch alone are compared in memory, 9 that may not be are not, none with MLX_CC_COMPARE_LOADS=0"
# (The register a compare in memory reads must hold its value at the
# branch: libpas's min heap, where it was rax with something else in it.
# The function still compares in memory; what it prints is checked with
# the other programs, and here against the build without.)
MLX_FX=0 MLX_CC_LIR_TRACE=1 "$cc" -c -o "$work/compareloadslive.o" "$tests/compareloadslive.c" 2> "$work/compareloadslive.trace" || fail "compareloadslive.c does not compile with the LIR trace"
live=$(sed -n 's/^lir: compares in memory \([0-9]*\) of add$/\1/p' "$work/compareloadslive.trace")
[[ ${live:-0} -ge 2 ]] || fail "compareloadslive: add compares ${live:-no} loads in memory (the capacities' compare is not among them)"
"$cc" -o "$work/compareloadslive.on" "$tests/compareloadslive.c" 2> /dev/null && MLX_CC_COMPARE_LOADS=0 "$cc" -o "$work/compareloadslive.off" "$tests/compareloadslive.c" 2> /dev/null || fail "compareloadslive.c does not build"
[[ $("$work/compareloadslive.on") == $("$work/compareloadslive.off") && $("$work/compareloadslive.on") == $(head -1 "$tests/compareloadslive.expected") ]] || fail "compareloadslive: prints $("$work/compareloadslive.on"), with MLX_CC_COMPARE_LOADS=0 $("$work/compareloadslive.off"), expected $(head -1 "$tests/compareloadslive.expected")"
echo "ok   compareloadslive: a value compared with a load in memory is read where it is at the branch (libpas's min heap)"

# A crash's block behind its function's other code: the function's code
# ends in the call and ud2, no jump over them on the way that goes on.
MLX_FX=0 MLX_CC_LIR_TRACE=1 "$cc" -c -o "$work/coldlast.o" "$tests/coldlast.c" 2> "$work/coldlast.trace" || fail "coldlast.c does not compile with the LIR trace"
moved() { sed -n "s/^lir: cold blocks moved \([0-9]*\) of $1\$/\1/p" "$work/coldlast.trace"; }
for name in one stores reads loop address floats puns; do
    [[ $(moved $name) == 1 ]] || fail "coldlast: $name has $(moved $name) blocks moved behind its code, not its one"
done
[[ $(moved two) == 2 ]] || fail "coldlast: two has $(moved two) blocks moved behind its code, not its two"
for name in die fill returns; do
    [[ $(moved $name) == 0 ]] || fail "coldlast: $name has $(moved $name) blocks moved (it has no block that ends the run)"
done
# (`one`: the check, the load, the return, then the crash: nothing after ud2.)
objdump -d --no-show-raw-insn "$work/coldlast.o" | awk '/^[0-9a-f]+ <one>:/ { on = 1; next } /^[0-9a-f]+ <.*>:/ { on = 0 } on && NF > 1 && $2 != "int3" { print $2 }' > "$work/coldlast.one"
[[ $(grep -v '^nop' "$work/coldlast.one" | tail -1) == ud2 ]] || fail "coldlast: one does not end in its crash (ud2): $(tr '\n' ' ' < "$work/coldlast.one")"
[[ $(grep -c '^jmp' "$work/coldlast.one") == 0 ]] || fail "coldlast: one jumps over its crash: $(tr '\n' ' ' < "$work/coldlast.one")"
MLX_FX=0 MLX_CC_COLD_LAST=0 MLX_CC_LIR_TRACE=1 "$cc" -c -o "$work/coldlast.o" "$tests/coldlast.c" 2> "$work/coldlast.trace" || fail "coldlast.c does not compile with MLX_CC_COLD_LAST=0"
[[ -z $(grep '^lir: cold blocks moved [1-9]' "$work/coldlast.trace") ]] || fail "coldlast: MLX_CC_COLD_LAST=0 still moves blocks"
"$cc" -o "$work/coldlast.on" "$tests/coldlast.c" 2> /dev/null && MLX_CC_COLD_LAST=0 "$cc" -o "$work/coldlast.off" "$tests/coldlast.c" 2> /dev/null || fail "coldlast.c does not build"
[[ $("$work/coldlast.on") == $("$work/coldlast.off") && $("$work/coldlast.on") == $(head -1 "$tests/coldlast.expected") ]] || fail "coldlast: the program prints $("$work/coldlast.on") with the blocks moved, $("$work/coldlast.off") without, expected $(head -1 "$tests/coldlast.expected")"
echo "ok   coldlast: 9 blocks that end in a crash are behind their functions' code, none in 3 functions without one, none with MLX_CC_COLD_LAST=0; the program prints the same"

# The callee-saved registers saved where the blocks first use them: the
# way out of `cached` before its first return holds no callee-saved
# register, the way after it saves and restores them.
MLX_FX=0 MLX_CC_SAVE_POINTS=1 MLX_CC_LIR_TRACE=1 "$cc" -c -o "$work/savepoints.o" "$tests/savepoints.c" 2> "$work/savepoints.trace" || fail "savepoints.c does not compile with MLX_CC_SAVE_POINTS=1 and the LIR trace"
saving() { sed -n "s/^lir: save points \([0-9]*\) of $1\$/\1/p" "$work/savepoints.trace"; }
for name in cached param looped ends; do
    [[ $(saving $name) == 1 ]] || fail "savepoints: $name saves at $(saving $name) labels, not at its one"
done
[[ $(saving two) == 2 ]] || fail "savepoints: two saves at $(saving two) labels, not at its two"
for name in joins turns slow other; do
    [[ $(saving $name) == 0 ]] || fail "savepoints: $name saves at $(saving $name) labels (a long way that joins the short one, a loop around both, no short way: on entry)"
done
# (`param` keeps its parameter in a callee-saved register: that one is
# saved on entry, the long way's two where it starts.)
objdump -d --no-show-raw-insn "$work/savepoints.o" | awk '/^[0-9a-f]+ <param>:/ { on = 1; next } /^[0-9a-f]+ <.*>:/ { on = 0 } on && NF > 1' > "$work/savepoints.param"
[[ $(awk '{ print } $2 ~ /^ret/ { exit }' "$work/savepoints.param" | grep -cE '%(rbx|r1[2-5]),-?0x[0-9a-f]+\(%rbp\)') == 1 ]] || fail "savepoints: param does not save its one register on the short way: $(head -12 "$work/savepoints.param")"

objdump -d --no-show-raw-insn "$work/savepoints.o" | awk '/^[0-9a-f]+ <cached>:/ { on = 1; next } /^[0-9a-f]+ <.*>:/ { on = 0 } on && NF > 1' > "$work/savepoints.cached"
short=$(awk '{ print } $2 ~ /^ret/ { exit }' "$work/savepoints.cached")
[[ -n "$short" && -z $(grep -E '%rbx|%r1[2-5]' <<< "$short") ]] || fail "savepoints: the short way out of cached touches a callee-saved register: $short"
[[ $(grep -cE '%(rbx|r1[2-5]),-?0x[0-9a-f]+\(%rbp\)' "$work/savepoints.cached") -ge 1 ]] || fail "savepoints: cached saves no callee-saved register on its long way"
MLX_FX=0 MLX_CC_LIR_TRACE=1 "$cc" -c -o "$work/savepoints.o" "$tests/savepoints.c" 2> "$work/savepoints.trace" || fail "savepoints.c does not compile with the LIR trace"
[[ -z $(grep '^lir: save points [1-9]' "$work/savepoints.trace") ]] || fail "savepoints: a label saves without MLX_CC_SAVE_POINTS=1"
MLX_CC_SAVE_POINTS=1 "$cc" -o "$work/savepoints.on" "$tests/savepoints.c" 2> /dev/null && "$cc" -o "$work/savepoints.off" "$tests/savepoints.c" 2> /dev/null && MLX_CC_SAVE_POINTS=1 "$cc" -O2 -o "$work/savepoints.on2" "$tests/savepoints.c" 2> /dev/null || fail "savepoints.c does not build"
[[ $("$work/savepoints.on") == $("$work/savepoints.off") && $("$work/savepoints.on2") == $("$work/savepoints.off") && $("$work/savepoints.on") == $(head -1 "$tests/savepoints.expected") ]] || fail "savepoints: the program prints $("$work/savepoints.on") with MLX_CC_SAVE_POINTS=1 ($("$work/savepoints.on2") at -O2), $("$work/savepoints.off") without, expected $(head -1 "$tests/savepoints.expected")"
echo "ok   savepoints: 6 labels of 5 functions save callee-saved registers, 4 functions save on entry, cached's short way touches none and param's one, none without MLX_CC_SAVE_POINTS=1; no caller's register changes"

# asm statements without an instruction: a barrier, what it gives back,
# what it keeps; beside each the neighbour the optimizer still works on.
body() { awk -v f="<$1>:" '/^[0-9a-f]+ </ { on = ($2 == f); next } on && NF > 1 && $2 != "int3"' "$work/$dumped.dump"; }
count() { body "$1" | awk -v wanted="$2" '$0 ~ wanted { n++ } END { print n + 0 }'; }
# holds_count FUNCTION PATTERN NUMBER WHAT
holds_count() { [[ $(count "$1" "$2") == "$3" ]] || fail "$dumped: $1 has $(count "$1" "$2") $4, not $3: $(body "$1" | to_end head -20)"; }
# With both code generators: the same loads and stores in the same order,
# each with its own instructions.
for level in 0 2; do
MLX_FX=$level "$cc" -c -o "$work/barriers.o" "$tests/barriers.c" 2> "$work/barriers.cc" || fail "barriers.c does not compile with MLX_FX=$level: $(head -3 "$work/barriers.cc")"
objdump -d --no-show-raw-insn "$work/barriers.o" > "$work/barriers.dump"
dumped=barriers
if [[ $level == 0 ]]; then
    loads='movslq +[(]%r..?[)],%r'
    counted='[(]%r9[)]'
else
    loads='(mov|movslq|add) +[(]%r..?[)],%[er]'
    counted='[(]%rdi[)]'
fi
[[ -n $(body load_plain) ]] || fail "barriers: no code of load_plain found"
for name in load_fenced load_basic load_signal load_acquire load_thread load_inlined; do
    holds_count "$name" "$loads" "$([[ $name == load_acquire ]] && echo 3 || echo 2)" "loads"
done
for name in load_plain load_keeps; do holds_count "$name" "$loads" 1 "loads"; done
for name in load_fenced load_basic load_signal load_inlined store_fenced; do holds_count "$name" 'fence|lock|xchg|call' 0 "instructions of a barrier (it is for the compiler)"; done
holds_count load_thread mfence 1 "fences"
holds_count load_after_store "$loads" 1 "loads"
holds_count load_of_store "$loads" 0 "loads"
holds_count load_arm "$loads" 2 "loads"
holds_count load_plain_arm "$loads" 1 "loads"
holds_count load_turns '[ ,]0x8[(]%r' 2 "loads of the member"
holds_count load_once '[ ,]0x8[(]%r' 1 "loads of the member"
# (The count before the values, and again behind them.)
[[ $(body load_sequence | awk -v counted="$counted" '/[(]%r/ && !/nop/ && !/lea/ { n = n ($0 ~ counted ? "c" : "v") } END { print n }') == cvvc ]] || fail "barriers: load_sequence does not read the count, the two values, the count: $(body load_sequence)"
holds_count store_fenced 'movl +[$]0x[12],[(]%r' 2 "stores"
[[ $(body store_order | awk '/movl +[$]/ { match($0, /[$]0x[0-9]/); n = n substr($0, RSTART + 3, 1) } END { print n }') == 123 ]] || fail "barriers: store_order does not store 1, 2, 3 in that order: $(body store_order)"
holds_count local_escaped 'mov(slq)? +-0x[0-9a-f]+[(]%rbp[)],' 1 "loads of the local whose address is known elsewhere"
for name in local_private struct_private; do holds_count "$name" '[(]%rbp' 0 "uses of a place in the frame"; done
holds_count opaque_constant imul 1 "multiplications"
holds_count plain_constant imul 0 "multiplications"
holds_count opaque_tied 'cmp' 1 "compares"
holds_count opaque_address "$loads" 2 "loads"
holds_count memory_operand 'mov.*[(]%rbp' 2 "uses of the operand's place (a store and a load)"
# (`c` in a register over the call, beside the pointer into it; the fast
# generator's own keep_alive is check_fx.sh's.)
if [[ $level == 0 ]]; then
    holds_count alive_scope '%r15,-' 1 "registers for its cell"
    holds_count alive_dropped '%r15,-' 0 "registers for a cell nothing uses after the first line"
fi
holds_count see '(push|pop) +%r(bx|1)' 0 "registers saved around an asm that only reads one"
holds_count writes 'push +%r(bx|1)' 3 "registers saved (the three its asm names)"
done
echo "ok   barriers, with both code generators: asm statements without an instruction and signal fences stop 8 functions' loads and stores from being joined, their neighbours load once; what an asm gives back is unknown, what it is given is kept"

# The floating builtins without a branch, a constant's folded.
"$cc" -c -o "$work/floatbuiltins.o" "$tests/floatbuiltins.c" 2> "$work/floatbuiltins.cc" || fail "floatbuiltins.c does not compile: $(head -3 "$work/floatbuiltins.cc")"
objdump -d --no-show-raw-insn "$work/floatbuiltins.o" > "$work/floatbuiltins.dump"
dumped=floatbuiltins
for name in magnitude_of is_infinite magnitude_known; do holds_count "$name" '[ \t]j[a-z]+ |mulsd|divsd|call' 0 "branches, multiplications, divisions and calls"; done
holds_count magnitude_of 'and(p[sd])? +' 1 "masks"
holds_count magnitude_known 'and(p[sd])? +' 0 "masks"
echo "ok   floatbuiltins: a magnitude and a test for infinity are a mask, without a branch; of a constant, folded"

# What the source says and mlx-cc passes over is said under
# MLX_CC_STATS=1, and only then.
cat > "$work/passed.c" <<'SOURCE'
__attribute__((section(".x"), unused)) int v;
int g(int a) { asm volatile("dmb ishst"); return a; }
#pragma weak g
#pragma GCC diagnostic push
int __attribute__((constructor, cold)) h(void) { return 0; }
SOURCE
MLX_CC_STATS=1 "$cc" -c -o "$work/passed.o" "$work/passed.c" 2>&1 | sed -n 's/^\(ignored: .*\), first at .*:\([0-9]*\)$/\1 \2/p' | sort > "$work/passed.said"
printf '%s\n' "ignored: 1 asm that is a trap dmb ishst 2" "ignored: 1 attribute section 1" "ignored: 1 pragma weak 3" > "$work/passed.wanted"
cmp -s "$work/passed.wanted" "$work/passed.said" || fail "MLX_CC_STATS=1 says otherwise what is passed over (expected < > got): $(diff "$work/passed.wanted" "$work/passed.said")"
[[ -z $("$cc" -c -o "$work/passed.o" "$work/passed.c" 2>&1) ]] || fail "what is passed over is said without MLX_CC_STATS=1"
echo "ok   MLX_CC_STATS=1 names the attributes, pragmas and asm statements passed over, and not those that are hints or have their effect"

# The variants: what each predefines, as gcc does.
variants=0
while read -r option expected; do
    [[ $option == default ]] && option=""
    "$cc" $option -o "$work/standards" "$tests/standards.c" 2> "$work/standards.cc" || fail "$option: standards.c does not compile: $(head -3 "$work/standards.cc")"
    printed=$("$work/standards")
    [[ "$printed" == "$expected" ]] || fail "$option: standards.c printed '$printed', expected '$expected'"
    variants=$((variants + 1))
done <<'TABLE'
-std=c89 none strict no-linux-unix
-ansi none strict no-linux-unix
-std=iso9899:1990 none strict no-linux-unix
-std=gnu89 none gnu linux unix
-std=c99 199901 strict no-linux-unix
-std=gnu99 199901 gnu linux unix
-std=c11 201112 strict no-linux-unix
-std=gnu11 201112 gnu linux unix
-std=c17 201710 strict no-linux-unix
-std=c18 201710 strict no-linux-unix
-std=gnu17 201710 gnu linux unix
-std=c23 202311 strict no-linux-unix
-std=c2x 202311 strict no-linux-unix
-std=gnu23 202311 gnu linux unix
default 201710 gnu linux unix
TABLE
echo "ok   -std=: $variants variants from c89 to gnu23 predefine what gcc does (gnu17 by default)"

# The same programs on the host's C library (--host-libc), and those
# programs (built for it) on mlxlibc as loader and C library.
mkdir -p "$work/host"
for name in "${programs[@]}"; do
    files=("$tests/$name.c")
    [[ -f "$tests/${name}2.c" ]] && files+=("$tests/${name}2.c")
    flags=()
    [[ -f "$tests/$name.flags" ]] && read -r -a flags < "$tests/$name.flags"
    "$cc" --host-libc "${flags[@]}" -I "$tests" -o "$work/host/$name" "${files[@]}" 2> "$work/host/$name.cc" || fail "$name does not compile with --host-libc: $(head -5 "$work/host/$name.cc")"
    ! grep -qaF "$lib" "$work/host/$name" || fail "$name with --host-libc names mlxlibc's loader"
    status=0
    (cd "$work/run" && timeout 20 "$work/host/$name" arg > "$work/host/$name.out" 2>&1) || status=$?
    echo "exit $status" >> "$work/host/$name.out"
    cmp -s "$tests/$name.expected" "$work/host/$name.out" || fail "$name on the host's libc prints otherwise (expected < > got): $(diff "$tests/$name.expected" "$work/host/$name.out" | to_end head -12)"
    status=0
    (cd "$work/run" && env -i LD_LIBRARY_PATH="$tool/libc" timeout 20 "$lib" "$work/host/$name" arg > "$work/host/$name.mlxlibc" 2>&1) || status=$?
    echo "exit $status" >> "$work/host/$name.mlxlibc"
    cmp -s "$tests/$name.expected" "$work/host/$name.mlxlibc" || fail "$name (--host-libc) on mlxlibc prints otherwise (expected < > got): $(diff "$tests/$name.expected" "$work/host/$name.mlxlibc" | to_end head -12)"
done
echo "ok   the ${#programs[@]} programs with --host-libc run alike on the host's libc and on mlxlibc as loader and C library"

# Without mlxlibc and without --host-libc, no program.
# (bin/ under bare/: neither bin/libc nor bare/libc is there)
mkdir -p "$work/bare/bin"
cp "$cc" "$work/bare/bin/mlx-cc"
cp "$tool/mlx-ld" "$work/bare/bin/mlx-ld"
answer=$(env -u MLX_CC_LIBC MLX_CC_INCLUDE="$tool/include" "$work/bare/bin/mlx-cc" -o "$work/bare/libc" "$tests/libc.c" 2>&1) && fail "mlx-cc linked without mlxlibc: $answer"
grep -q "libmlxc.so.1 is nowhere" <<< "$answer" || fail "mlx-cc without mlxlibc said: $answer"
[[ ! -e "$work/bare/libc" ]] || fail "mlx-cc without mlxlibc wrote a program"
echo "ok   without mlxlibc beside it mlx-cc refuses to link (no fallback on the host's libc): $answer"

# $MLX_CC_LIBC relative: the interpreter is its absolute path (the program
# starts from any directory), the headers those beside it.
mkdir -p "$work/relative/elsewhere"
(cd "$work" && env MLX_CC_INCLUDE="$tool/include" MLX_CC_LIBC=tool/libc "$work/bare/bin/mlx-cc" -o relative/libc "$repo_root/$tests/libc.c") 2> "$work/relative.cc" || fail "MLX_CC_LIBC=tool/libc: $(head -3 "$work/relative.cc")"
grep -qaF "$tool/libc/libmlxc.so.1" "$work/relative/libc" || fail "MLX_CC_LIBC=tool/libc: the interpreter is not $tool/libc/libmlxc.so.1"
status=0
(cd "$work/relative/elsewhere" && env -i timeout 20 "$work/relative/libc" arg > "$work/relative/libc.out" 2>&1) || status=$?
echo "exit $status" >> "$work/relative/libc.out"
cmp -s "$tests/libc.expected" "$work/relative/libc.out" || fail "the program linked with a relative MLX_CC_LIBC prints otherwise elsewhere: $(diff "$tests/libc.expected" "$work/relative/libc.out" | to_end head -8)"
echo "ok   a relative MLX_CC_LIBC is made absolute: the program's interpreter is $tool/libc/libmlxc.so.1, and it runs from another directory"

# A loader without its headers: refused, compiling too (a program would
# call what mlxlibc's headers declare undeclared).
mkdir -p "$work/half/libc"
ln -s "$lib" "$work/half/libc/libmlxc.so.1"
answer=$(env MLX_CC_INCLUDE="$tool/include" MLX_CC_LIBC="$work/half/libc" "$work/bare/bin/mlx-cc" -c -o "$work/half/libc.o" "$tests/libc.c" 2>&1) && fail "mlx-cc compiled against a loader without its headers: $answer"
grep -q "mlxlibc's headers (include/mlxlibc) are not beside its loader" <<< "$answer" || fail "mlx-cc with a loader without headers said: $answer"
echo "ok   mlxlibc's loader without its headers is refused, compiling too: $answer"

# A program that names mlxlibc as its interpreter starts on it by itself.
"$cc" --dynamic-linker "$lib" -o "$work/own" "$tests/libc.c" 2> "$work/own.cc" || fail "--dynamic-linker: $(head -3 "$work/own.cc")"
status=0
(cd "$work/run" && env -i LD_LIBRARY_PATH="$tool/libc" timeout 20 "$work/own" arg > "$work/own.out" 2>&1) || status=$?
echo "exit $status" >> "$work/own.out"
cmp -s "$tests/libc.expected" "$work/own.out" || fail "the program with mlxlibc as interpreter prints otherwise: $(diff "$tests/libc.expected" "$work/own.out" | to_end head -8)"
echo "ok   --dynamic-linker: a program naming libmlxc.so.1 as its interpreter runs on its own"

# -Wl,-rpath (mlx-ld's -rpath, DT_RUNPATH): a program finds its library
# in lib/ beside it through $ORIGIN, from any directory and moved
# elsewhere, with no LD_LIBRARY_PATH; without the runpath it does not.
mkdir -p "$work/rpath/app/lib"
cat > "$work/rpath/triple.mlx" <<'EOF_MLX'
// The library of the runpath check: a function with the C ABI.
export fn triple_plus_one(x: i32) -> i32 {
    return x * 3 + 1
}
EOF_MLX
cat > "$work/rpath/main.c" <<'EOF_C'
#include <stdio.h>
int triple_plus_one(int x);
int main(void) { printf("triple %d\n", triple_plus_one(4)); return 0; }
EOF_C
"$compiler" --quiet --plugin --soname=libtriple.so.1 "$work/rpath/triple.mlx" -o "$work/rpath/app/lib/libtriple.so.1" || fail "the runpath check's library does not build"
"$cc" -o "$work/rpath/app/prog" "$work/rpath/main.c" -l:libtriple.so.1 '-Wl,-rpath,$ORIGIN/lib' 2> "$work/rpath/cc.err" || fail "-Wl,-rpath: $(head -3 "$work/rpath/cc.err")"
"$cc" -o "$work/rpath/app/plain" "$work/rpath/main.c" -l:libtriple.so.1 2> "$work/rpath/cc.err" || fail "the program without a runpath: $(head -3 "$work/rpath/cc.err")"
if command -v readelf > /dev/null; then
    readelf -d "$work/rpath/app/prog" > "$work/rpath/prog.dynamic"
    grep -qF '(RUNPATH)            Library runpath: [$ORIGIN/lib]' "$work/rpath/prog.dynamic" || fail "-Wl,-rpath wrote no DT_RUNPATH \$ORIGIN/lib: $(grep -E 'RPATH|RUNPATH' "$work/rpath/prog.dynamic")"
    readelf -d "$work/rpath/app/plain" > "$work/rpath/plain.dynamic"
    grep -q 'RUNPATH' "$work/rpath/plain.dynamic" && fail "a program linked without -rpath has a runpath"
fi
[[ "$(cd / && env -i "$work/rpath/app/prog")" == "triple 13" ]] || fail "the program does not find its library through \$ORIGIN/lib: $(cd / && env -i "$work/rpath/app/prog" 2>&1 | to_end head -3)"
cp -r "$work/rpath/app" "$work/rpath/moved"
[[ "$(cd "$work/run" && env -i "$work/rpath/moved/prog")" == "triple 13" ]] || fail "the program moved with its lib/ does not find its library: $(cd "$work/run" && env -i "$work/rpath/moved/prog" 2>&1 | to_end head -3)"
answer=$(cd / && env -i "$work/rpath/app/plain" 2>&1) && fail "the program without a runpath found its library: $answer"
# mlx-ld itself: -rpath DIR, --rpath=DIR and -rpath=DIR, each after the
# one before.
"$cc" -c -o "$work/rpath/main.o" "$work/rpath/main.c" || fail "-c of the runpath check's program"
"$tool/mlx-ld" -o "$work/rpath/app/linked" --dynamic-linker "$lib" -rpath /first --rpath=/second '-rpath=$ORIGIN/lib' "$work/rpath/main.o" -l:libtriple.so.1 || fail "mlx-ld -rpath does not link"
if command -v readelf > /dev/null; then
    readelf -d "$work/rpath/app/linked" > "$work/rpath/linked.dynamic"
    grep -qF 'Library runpath: [/first:/second:$ORIGIN/lib]' "$work/rpath/linked.dynamic" || fail "mlx-ld's runpaths are not joined in order: $(grep RUNPATH "$work/rpath/linked.dynamic")"
fi
[[ "$(cd / && env -i "$work/rpath/app/linked")" == "triple 13" ]] || fail "mlx-ld -rpath: the program does not find its library"
echo "ok   -Wl,-rpath and mlx-ld -rpath: DT_RUNPATH, and a program finds its library through \$ORIGIN/lib from anywhere"

# Separate compilation: the programs from objects and archives.
mkdir -p "$work/sep"
for name in "${programs[@]}"; do
    flags=()
    [[ -f "$tests/$name.flags" ]] && read -r -a flags < "$tests/$name.flags"
    (cd "$work/sep" && "$cc" "${flags[@]}" -I "$repo_root/$tests" -c "$repo_root/$tests/$name.c") 2> "$work/sep/$name.cc" || fail "-c $name: $(head -5 "$work/sep/$name.cc")"
    inputs=("$work/sep/$name.o")
    if [[ -f "$tests/${name}2.c" ]]; then
        (cd "$work/sep" && "$cc" "${flags[@]}" -I "$repo_root/$tests" -c "$repo_root/$tests/${name}2.c") 2>> "$work/sep/$name.cc" || fail "-c ${name}2: $(head -5 "$work/sep/$name.cc")"
        "$tool/mlx-ar" rcs "$work/sep/lib$name.a" "$work/sep/${name}2.o" || fail "mlx-ar: $name"
        inputs+=("-L$work/sep" "-l$name")
    fi
    "$cc" "${flags[@]}" -o "$work/sep/$name" "${inputs[@]}" 2>> "$work/sep/$name.cc" || fail "linking $name: $(head -5 "$work/sep/$name.cc")"
    "$cc" --host-libc "${flags[@]}" -o "$work/sep/$name.host" "${inputs[@]}" 2>> "$work/sep/$name.cc" || fail "linking $name with --host-libc: $(head -5 "$work/sep/$name.cc")"
    [[ ! -s "$work/sep/$name.cc" ]] || fail "$name from objects: the compiler said: $(head -5 "$work/sep/$name.cc")"
    status=0
    (cd "$work/run" && timeout 20 "$work/sep/$name" arg > "$work/sep/$name.out" 2>&1) || status=$?
    echo "exit $status" >> "$work/sep/$name.out"
    cmp -s "$tests/$name.expected" "$work/sep/$name.out" || fail "$name from objects prints otherwise (expected < > got): $(diff "$tests/$name.expected" "$work/sep/$name.out" | to_end head -12)"
    status=0
    (cd "$work/run" && timeout 20 "$work/sep/$name.host" arg > "$work/sep/$name.host.out" 2>&1) || status=$?
    echo "exit $status" >> "$work/sep/$name.host.out"
    cmp -s "$tests/$name.expected" "$work/sep/$name.host.out" || fail "$name from objects on the host's libc prints otherwise: $(diff "$tests/$name.expected" "$work/sep/$name.host.out" | to_end head -12)"
done
echo "ok   -c, mlx-ar, -L and -l: the ${#programs[@]} programs built from objects and archives run alike, on mlxlibc and on the host's libc"

# What the objects are made of.
"$compiler" --quiet compiler/selfhost/object/parts_check.mlx -o "$work/parts_check" || fail "parts_check does not build"
answer=$("$work/parts_check" "$work"/sep/*.o) || fail "an object is not divided as it must be: $answer"
whole=()
for name in "${programs[@]}"; do
    one=$("$work/parts_check" "$work/sep/$name.o") || fail "$name.o: $one"
    [[ $one == "1 divided, 0 whole" ]] || whole+=("$name")
done
[[ "${whole[*]}" == "barriers bootasm fileasm savepoints" ]] || fail "the objects not divided are those of ${whole[*]}, not barriers', bootasm's, fileasm's and savepoints' (their asm stands outside functions)"
nm "$work/sep/objectparts.o" > "$work/objectparts.nm"
for wanted in 't keptFunction' 'd keptVariable' 'r keptText' 'r texts' 'r handlers' 'R limits' 'W unreferenced'; do
    grep -q " $wanted\$" "$work/objectparts.nm" || fail "objectparts.o lacks '$wanted': $(cat "$work/objectparts.nm")"
done
for name in droppedFunction droppedVariable; do
    ! grep -q " $name\$" "$work/objectparts.nm" || fail "objectparts.o has $name, which nothing refers to"
done
strings -d "$work/sep/objectparts.o" > "$work/objectparts.texts"
grep -qx "main" "$work/objectparts.texts" || fail "objectparts.o lacks the text of main's __func__"
for text in droppedFunction unreferenced; do
    ! grep -qF "$text" "$work/objectparts.texts" || fail "objectparts.o holds the text '$text' among its data, which nothing reads"
done
echo "ok   the objects are divided into parts ($answer), and hold what is referred to or marked used, no more"
# -MD, -MMD, -MF, -MT: the dependency file make and mlx build read.
mkdir -p "$work/deps"
printf '#include "deps.h"\nint main(void) { return VALUE; }\n' > "$work/deps/main.c"
printf '#include <stddef.h>\n#define VALUE 0\n' > "$work/deps/deps.h"
(cd "$work/deps" && "$cc" -MD -MT made.o -MF main.dep -c main.c -o main.o) || fail "-MD did not compile"
grep -q '^made.o: main.c' "$work/deps/main.dep" && grep -q '^  deps.h ' "$work/deps/main.dep" && grep -q 'stddef.h$' "$work/deps/main.dep" || fail "-MD wrote the wrong dependency file: $(cat "$work/deps/main.dep")"
(cd "$work/deps" && "$cc" -MMD -c main.c -o other.o) || fail "-MMD did not compile"
grep -q '^other.o: main.c' "$work/deps/other.d" || fail "-MMD did not write OUTPUT.d"
echo "ok   -MD, -MMD, -MF and -MT write the dependency file"
echo "check_cc.sh: all checks passed"
