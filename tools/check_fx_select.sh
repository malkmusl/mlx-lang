#!/usr/bin/env bash
# The machine code of the fast back end (compiler/selfhost/backend/fx/x86,
# docs/internals/fast-backend.md) on the small functions of
# compiler/cc/tests/machineforms.c: a load read in place, a change made in
# memory, a compare with memory and a way without a frame where they must
# be, and none where a store, a call, a second reader or `volatile` is in
# the way; and on those of machineatomics.c: an atomic change without the
# old value where nobody wants it; on those of fxbits.c: one bit asked by
# a count; on those of fxmemorywidths.c: a place changed by the shift the
# extension above the load asks for, and not where only its low part was
# read; and on those of fxcoldcalls.c: no register saved for a call
# seldom made. (check_fx.sh runs the programs.) What is
# looked at is the compiler's own text of the finished code
# (MLX_FX_DUMP=NAME:code).
#
#   tools/check_fx_select.sh [MLX_CC]
set -euo pipefail
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }
repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
work=$(mktemp -d /tmp/mlx-fx-select.XXXXXX)
trap 'rm -rf -- "${work:?}"' EXIT
cc=${1:-mlx-out/bin/mlx-cc}
fail() { echo "FAIL $1" >&2; exit 1; }

export MLX_FX=2 MLX_FX_BACKEND=x86 MLX_FX_CHECK=1
for name in machineforms machineatomics fxbits fxmemorywidths fxcoldcalls; do
    source=compiler/cc/tests/$name.c
    MLX_FX_DUMP=$(case $name in fxbits) echo b_;; fxmemorywidths) echo w_;; fxcoldcalls) echo c_;; *) echo m_;; esac):code MLX_FX_STATS=1 "$cc" -O2 -c -o "$work/$name.o" "$source" > "$work/$name.code" 2>&1 || fail "$source does not compile: $(head -3 "$work/$name.code")"
    ! grep "not selected" "$work/$name.code" || fail "$source: selection left a function to the old back end"
    grep -v '^fx: ' "$work/$name.code" >> "$work/forms.code"
done
# The function's instructions that are written, without their numbers.
code() { awk -v f="; code of $1" '$0 == f { on = 1; next } /^; / { on = 0 } on && !/^b/ && $2 !~ /~/ { $1 = ""; print substr($0, 2) }' "$work/forms.code"; }
# Those that read or write memory (lea does not).
memory() { code "$1" | grep -E '\*[1248][+-]' | grep -v '^lea' || true; }
only() { # NAME MNEMONIC: one instruction touches memory, this one
    [[ $(memory "$1" | wc -l) == 1 && $(memory "$1") == $2.* ]] || fail "$1: not one $2 with memory: $(memory "$1" | tr '\n' ';')"
}
count() { # NAME N: so many touch memory, the first a plain load
    [[ $(memory "$1" | wc -l) == "$2" ]] || fail "$1: $(memory "$1" | wc -l) instructions touch memory, not $2: $(memory "$1" | tr '\n' ';')"
    [[ $(memory "$1" | to_end head -n 1) =~ ^mov ]] || fail "$1: its first access is no load of its own: $(memory "$1" | to_end head -n 1)"
}

has() { code "$1" | to_end grep -q -E "$2" || fail "$1: no $2: $(code "$1" | tr '\n' ';')"; }
hasnot() { code "$1" > "$work/one"; ! grep -q -E "$2" "$work/one" || fail "$1: has $2: $(code "$1" | tr '\n' ';')"; }

only m_add_memory add
only m_sub_memory sub
only m_compare_immediate cmp
only m_compare_byte cmp
only m_compare_signed_byte cmp
only m_test_bit test
for name in m_rest_of_ten m_rest_of_three m_rest_of_seven m_rest_of_ninety; do has "$name" '^udivrem\.4 '; done
for name in m_rest_wrong_factor m_rest_wrong_divisor; do has "$name" '^udivrem\.8 '; done
echo "ok   what a division by a constant leaves is small, and nothing is said of it when the factor is not the constant's"
hasnot m_condition_twice '^(setcc|movzx|test)'
hasnot m_pass_on '^mov\.8 [^,]*@rdi, [^,]*@rbx'
echo "ok   a condition used twice is asked for in the flags; a parameter is passed on where it is"
for name in m_bytes_differ m_bytes_below m_levels_below m_same_text; do
    count "$name" 2
    has "$name" '^cmp\.1 '
done
has m_halves_above '^cmp\.2 '
hasnot m_byte_and_level '^cmp\.1 '
hasnot m_byte_and_word '^cmp\.1 '
echo "ok   two bytes, or two of 2, extended alike are compared as they are; a byte with a level or an int is not"
only m_multiply_memory muls
only m_widen_memory movsx
echo "ok   a load is read by its reader: add, sub, cmp of 4 bytes and of one, a test of one bit, muls, movsx"
count m_store_between 2
count m_call_between 1
count m_read_twice 1
count m_volatile 2
echo "ok   it is a load of its own where a store or a call is between, where two read it, and when it is volatile"
only m_count_up add
only m_total_down add
only m_set_bits or
only m_clear_bits and
only m_shift_down sar
only m_shift_mask shr
only m_shift_up shl
only m_shift_level sar
only m_negate neg
only m_byte_sum add
echo "ok   a change of what is in memory is one instruction: add, or, and, sar, shr, shl, neg, a byte's sum"
only w_level_as_word shr
only w_word_as_level sar
for name in w_low_shifted w_low_level_shifted w_low_set w_low_turned w_low_with w_low_added w_low_up w_low_not w_low_negated; do
    [[ $(memory "$name" | wc -l) == 2 ]] || fail "$name: not a load and a store: $(memory "$name" | tr '\n' ';')"
done
echo "ok   a shift in memory brings in what the value's extension says, not the place's type; a place whose low part alone was read is loaded and stored"
count m_update_between 3
count m_update_other 2
[[ $(memory m_update_used | wc -l) -le 2 ]] || fail "m_update_used: more than a load and a store"
echo "ok   it is a load and a store where another store is between and where the place is another one"
for name in m_equal_branch m_unequal_branch; do
    has "$name" '^jcc\.8/1[67] '
    hasnot "$name" '^(setcc|movzx|test)'
done
for name in m_choose_equal m_choose_unequal; do
    [[ $(code "$name" | grep -c '^cmovcc') == 2 ]] || fail "$name: not two cmov: $(code "$name" | tr '\n' ';')"
    hasnot "$name" '^(setcc|movzx|test)'
done
echo "ok   floats equal and not equal: two jumps or two cmov, no value of 0 or 1"
for name in m_constant_bytes m_constant_floats m_constants_backward; do
    [[ $(memory "$name" | wc -l) == 1 ]] || fail "$name: the constants are not one store: $(memory "$name" | tr '\n' ';')"
done
for name in m_constants_wide m_constants_three m_constants_volatile; do
    [[ $(memory "$name" | wc -l) == 2 ]] || fail "$name: not two stores: $(memory "$name" | tr '\n' ';')"
done
for name in m_constants_store m_constants_load; do
    [[ $(memory "$name" | wc -l) == 3 ]] || fail "$name: not three accesses: $(memory "$name" | tr '\n' ';')"
done
echo "ok   constants side by side are one store where a store has room for them, and not where one is volatile or another access is between"
[[ $(memory m_same_value | wc -l) == 0 ]] || fail "m_same_value: stores what the place holds: $(memory m_same_value | tr '\n' ';')"
[[ $(memory m_same_between | wc -l) == 3 ]] || fail "m_same_between: not a load and two stores: $(memory m_same_between | tr '\n' ';')"
echo "ok   what the place holds already is not stored, and is where another store is between"
for name in m_float_bits m_double_bits m_bits_float; do
    [[ $(memory "$name" | wc -l) == 1 ]] || fail "$name: not one load: $(memory "$name" | tr '\n' ';')"
    hasnot "$name" '^movq'
done
echo "ok   the bits of a float in memory go into the register they are wanted in"
[[ $(code m_point_sum | grep -c '^packed') == 1 ]] || fail "m_point_sum: not one addition of both: $(code m_point_sum | tr '\n' ';')"
hasnot m_point_sum '^(movq|shr|shl|or|picks|pairs)'
hasnot m_point_above '^(movq|shr)'
has m_point_store '^(pairs|movs\.4 [^;]*\*1\+4)'
hasnot m_point_store '^(movq|shl|or)'
hasnot m_point_wide '^pairs'
echo "ok   two floats in one register are added together as they are, taken apart and put together there, not by way of an integer"
hasnot m_float_calls '^movs\.8 [^,]*@xmm[^,]*, [^,]*@xmm'
echo "ok   a call's result that is kept in memory is stored from the register it is made in"
only m_equal_memory ucomis
echo "ok   the float in memory is compared in place, whichever side it is"
has m_low_byte '^test\.1 '
has m_low_half '^test\.2 '
only m_byte_in_memory cmp
hasnot m_low_byte '^movzx'
hasnot m_byte_sign '^test\.1 '
has m_choose_words '^cmovcc\.4'
echo "ok   whether an extended value is 0 is asked of the bytes before it, whether it is below 0 is not"
for name in m_early_out m_early_load; do
    code "$name" | to_end grep -q '^ret.8/1' || fail "$name: no way returns without the frame"
    code "$name" | to_end grep -q '^ret.8 ' || fail "$name: no way returns with it"
done
# (A parameter may be moved out of a call's way first.)
[[ $(code m_early_load | grep -n -E '\*[1248][+-]' | to_end head -n 1 | cut -d: -f1) -le 3 ]] || fail "m_early_load: its first load is not at its entry"
echo "ok   the way that calls nobody has no frame, the other one has"
has m_local_address '^lea\.8 .*:d@rdi, o'
hasnot m_local_address '^mov\.8 .*:d@rdi'
for name in m_outer_factor m_number; do hasnot "$name" '^mov\.'; done
# (The sum goes into the result's register once, behind the loop.)
[[ $(code m_outer_float | grep -A1 '^movs\.8 ' | grep -vc '^ret') -le 1 ]] || fail "m_outer_float: a factor is copied in the loop: $(code m_outer_float | tr '\n' ';')"
echo "ok   an object's address is made where it is wanted, and of two factors the one is changed that nobody needs any more"
# (An `if` of one arm: nothing stands behind the return, or its body does.)
[[ $(code m_if_body | tail -1) == ret.* ]] || fail "m_if_body: the body stands elsewhere: $(code m_if_body | tr '\n' ';')"
[[ $(code m_if_calls | tail -1) == jmp.* ]] || fail "m_if_calls: the body stands in the loop: $(code m_if_calls | tr '\n' ';')"
[[ $(code m_no_pointer | grep -E '^(call|ret)' | to_end head -n 1) == ret.* ]] || fail "m_no_pointer: no pointer is taken for the usual way: $(code m_no_pointer | tr '\n' ';')"
[[ $(code m_search | grep -E '^(call|ret)' | to_end head -n 1) == ret.* ]] || fail "m_search: leaving the loop early is taken for the usual way: $(code m_search | tr '\n' ';')"
echo "ok   the usual way is fallen into: an if's body in its place, one that calls, a missing pointer and a loop's early way out behind the rest"
only m_flag test
only m_flag_high test
has m_flag '^test\.1 '
has m_flag_register '^bt\.8 '
for name in m_flag m_flag_high m_flag_register m_flag_level; do hasnot "$name" '^(shr|sar|and)'; done
count m_flag_store 2
echo "ok   a flag is asked where it is, not shifted down first"
for f in bool byte char word short; do
    code m_asks_$f > "$work/one"
    grep -A1 '^call' "$work/one" > "$work/other" || true
    grep -Eq '^test\.[12] ' "$work/one" && ! grep -Eq '^(movzx|movsx|test\.[48])' "$work/other" || fail "m_asks_$f: a narrow result is extended to be asked: $(code m_asks_$f | tr '\n' ';')"
done
echo "ok   whether a call's narrow result is 0"
# (`return 0` twice: with the frame and without it.)
for name in m_not_below m_not_same; do
    code $name > "$work/one"
    [[ $(grep -c '^setcc' "$work/one") == 1 ]] && ! grep -q '^test' "$work/one" || fail "$name: not one condition that reaches the return: $(code $name | tr '\n' ';')"
done
# (One way out without a frame, one with it.)
[[ $(code m_same_ends | grep -c '^ret') == 2 && $(code m_same_ends | grep -c '^movi64.*, #1, #0') == 1 ]] || fail "m_same_ends: not two ways out: $(code m_same_ends | tr '\n' ';')"
echo "ok   the same end is there once"
# Atomic changes.
only m_ref locked
only m_unref locked
for name in m_add_register m_set m_clear m_turn m_add_far m_add_128 m_element; do only "$name" locked; done
has m_add_128 '^locked\.4/5 '
hasnot m_ref '^mov_?imm'
for name in m_deref m_deref_new m_deref_plain m_deref_kept m_choose; do
    only "$name" locked
    hasnot "$name" '^(cmp|test|xadd)'
done
[[ $(code m_ref_unref | grep -c '^locked') == 2 ]] || fail "m_ref_unref: not two locked changes: $(code m_ref_unref | tr '\n' ';')"
hasnot m_ref_unref '^(cmp|test|xadd)'
echo "ok   an atomic change is lock add, or, and, xor where nobody wants the old value, and its flags say whether anything is left"
for name in m_deref_register m_other_constant m_old_zero m_below m_asked_twice m_store_after m_load_after m_divide_after m_later m_old m_old_widened m_in_loop; do
    hasnot "$name" '^locked'
    has "$name" '^xadd'
done
only m_wraps locked
[[ $(memory m_load_before | to_end head -n 1) == mov* ]] || fail "m_load_before: the load went behind the change: $(memory m_load_before | tr '\n' ';')"
only m_exchange xchg
for name in m_old m_old_widened m_exchange; do hasnot "$name" '^(movzx|mov\.4)'; done
echo "ok   the old value is asked for when something else is asked of it, or something stands between; its upper half is clear"
hasnot m_long_mask '^(shl|shr)'
echo "ok   a value that is read as far as a long mask goes is no reason to refuse the function"
# Sixteen constants for the loop, nine of them in registers round it.
[[ $(code m_many_constants | grep -c '^movi64') -le 24 ]] || fail "m_many_constants: constants are made for nobody: $(code m_many_constants | grep '^movi64' | tr '\n' ';')"
echo "ok   a constant made again where it is wanted is not made in front of the loop as well"
# One bit by a count nobody knows.
for name in b_long b_long_down b_long_signed b_value b_value_not b_set b_run; do
    has "$name" '^bt\.8 '
    hasnot "$name" '^(shl|test)'
done
for name in b_word b_word_down b_word_signed b_byte b_signed_byte; do
    has "$name" '^bt\.4 '
    hasnot "$name" '^(shl|test)'
done
for name in b_mixed b_low_half b_kept b_two_bits b_two_down; do hasnot "$name" '^bt'; done
echo "ok   one bit is asked by bt where the register has every bit the count can name, and by a shift where it has not or the mask is wanted elsewhere"
# Values over calls seldom made, and over one every round makes.
# (One that is not named before the calls costs the same either way.)
for name in c_two_cold c_loop_cold c_one_way c_result; do hasnot "$name" '@(r12|r13|r14|r15)'; done
for register in rbx r12 r13; do has c_loop_usual "@$register"; done
echo "ok   values over a call on a way seldom taken are stored round the call, not kept in registers the function saves"
# What the front end wrote, no pass over it: a value that is zero above
# bit 31 asks its operand for the lower half alone, so an operation that
# changes nothing (| 0) is not the operand's eight bytes in memory.
cat > "$work/halves.c" << 'EOF'
int printf(const char *, ...);
__attribute__((noinline)) unsigned long word(unsigned long s, unsigned long b) { return s + ((unsigned long)(unsigned)b | 0ul); }
__attribute__((noinline)) unsigned long place(unsigned long s, unsigned long *b) { return s * 3 + ((unsigned long)(unsigned)*b ^ 0ul); }
__attribute__((noinline)) int less(unsigned long s, unsigned long *b) { return s < ((unsigned long)(unsigned)*b + 0ul); }
int main(void) {
    unsigned long b = 0xABCDEF0180000003ul;
    printf("%lx %lx %d\n", word(1, b), place(2, &b), less(0x80000003ul, &b));
    return 0;
}
EOF
MLX_FX=2 MLX_FX_BACKEND=x86 MLX_FX_PASSES=none "$cc" -O2 -o "$work/halves" "$work/halves.c" || fail "halves.c does not compile without passes"
"$work/halves" > "$work/halves.out"
[[ $(cat "$work/halves.out") == "80000004 80000009 0" ]] || fail "a word's upper half comes back behind | 0: $(cat "$work/halves.out")"
echo "ok   without passes: what is zero above bit 31 is not read whole from memory behind an operation that changes nothing"
echo "check_fx_select: all passed"
