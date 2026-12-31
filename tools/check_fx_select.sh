#!/usr/bin/env bash
# The machine code of the fast back end (compiler/selfhost/backend/fx/x86,
# docs/internals/fast-backend.md) on the small functions of
# compiler/cc/tests/machineforms.c: a load read in place, a change made in
# memory, a compare with memory and a way without a frame where they must
# be, and none where a store, a call, a second reader or `volatile` is in
# the way. (check_fx.sh runs the program itself.) What is looked at is the
# compiler's own text of the finished code (MLX_FX_DUMP=NAME:code).
#
#   tools/check_fx_select.sh [MLX_CC]
set -euo pipefail
repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
work=$(mktemp -d /tmp/mlx-fx-select.XXXXXX)
trap 'rm -rf -- "${work:?}"' EXIT
cc=${1:-mlx-out/bin/mlx-cc}
source=compiler/cc/tests/machineforms.c
fail() { echo "FAIL $1" >&2; exit 1; }

export MLX_FX=2 MLX_FX_BACKEND=x86 MLX_FX_CHECK=1
MLX_FX_DUMP=m_:code "$cc" -O2 -c -o "$work/forms.o" "$source" > "$work/forms.code" 2>&1 || fail "$source does not compile: $(head -3 "$work/forms.code")"
# The function's instructions that are written, without their numbers.
code() { awk -v f="; code of $1" '$0 == f { on = 1; next } /^; / { on = 0 } on && !/^b/ && $2 !~ /~/ { $1 = ""; print substr($0, 2) }' "$work/forms.code"; }
# Those that read or write memory (lea does not).
memory() { code "$1" | grep -E '\*[1248][+-]' | grep -v '^lea' || true; }
only() { # NAME MNEMONIC: one instruction touches memory, this one
    [[ $(memory "$1" | wc -l) == 1 && $(memory "$1") == $2.* ]] || fail "$1: not one $2 with memory: $(memory "$1" | tr '\n' ';')"
}
count() { # NAME N: so many touch memory, the first a plain load
    [[ $(memory "$1" | wc -l) == "$2" ]] || fail "$1: $(memory "$1" | wc -l) instructions touch memory, not $2: $(memory "$1" | tr '\n' ';')"
    [[ $(memory "$1" | head -1) =~ ^mov ]] || fail "$1: its first access is no load of its own: $(memory "$1" | head -1)"
}

only m_add_memory add
only m_sub_memory sub
only m_compare_immediate cmp
only m_compare_byte cmp
only m_compare_signed_byte cmp
only m_test_bit test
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
count m_update_between 3
count m_update_other 2
[[ $(memory m_update_used | wc -l) -le 2 ]] || fail "m_update_used: more than a load and a store"
echo "ok   it is a load and a store where another store is between and where the place is another one"
has() { code "$1" | grep -q -E "$2" || fail "$1: no $2: $(code "$1" | tr '\n' ';')"; }
hasnot() { ! code "$1" | grep -q -E "$2" || fail "$1: has $2: $(code "$1" | tr '\n' ';')"; }
for name in m_equal_branch m_unequal_branch; do
    has "$name" '^jcc\.8/1[67] '
    hasnot "$name" '^(setcc|movzx|test)'
done
for name in m_choose_equal m_choose_unequal; do
    [[ $(code "$name" | grep -c '^cmovcc') == 2 ]] || fail "$name: not two cmov: $(code "$name" | tr '\n' ';')"
    hasnot "$name" '^(setcc|movzx|test)'
done
echo "ok   floats equal and not equal: two jumps or two cmov, no value of 0 or 1"
has m_low_byte '^test\.1 '
has m_low_half '^test\.2 '
only m_byte_in_memory cmp
hasnot m_low_byte '^movzx'
hasnot m_byte_sign '^test\.1 '
has m_choose_words '^cmovcc\.4'
echo "ok   whether an extended value is 0 is asked of the bytes before it, whether it is below 0 is not"
for name in m_early_out m_early_load; do
    code "$name" | grep -q '^ret.8/1' || fail "$name: no way returns without the frame"
    code "$name" | grep -q '^ret.8 ' || fail "$name: no way returns with it"
done
[[ $(code m_early_load | grep -n -E '\*[1248][+-]' | head -1 | cut -d: -f1) -le 2 ]] || fail "m_early_load: its first load is not at its entry"
echo "ok   the way that calls nobody has no frame, the other one has"
echo "check_fx_select: all passed"
