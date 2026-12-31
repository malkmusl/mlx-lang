#!/usr/bin/env bash
# Random C++ programs (tools/fx/random_program.py: structs of 1 to 24
# bytes, bit-fields, floats, 128 bits, shifts and narrow types, volatile,
# atomics, setjmp, irreducible loops, switches, deep inlining, address
# taken in one branch, big frames, many arguments, varargs) through
# mlx-cc's old code generator and the fast one (docs/internals/
# fast-backend.md), level 1 and 2, with the verifier and the allocation's
# checker: every program must print the same in every way, also when one
# half of it is the old way's and the other the new one's (the calls
# between them are the ABI). Where a g++ is installed its -O0 is the
# reference too; it only compares, nothing is built with it.
#
#   tools/check_fx_random.sh [COUNT] [FIRST_SEED] [SIZE]    (40, 1, 1.0)
#
# A program that differs is named by its seed: tools/fx/random_program.py
# SEED SIZE writes it again.
set -euo pipefail
repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
work=$(mktemp -d /tmp/mlx-fx-random.XXXXXX)
trap 'rm -rf -- "${work:?}"' EXIT
fail() { echo "FAIL $1" >&2; exit 1; }
cc=${MLX_CC:-mlx-out/bin/mlx-cc}
count=${1:-40}
first=${2:-1}
size=${3:-1.0}
[[ -x $cc ]] || fail "no $cc (./mlx build mlx-cc)"
gxx=$(command -v g++ || true)
export MLX_FX_BACKEND=x86 MLX_FX_CHECK=1 MLX_FX_VERIFY=1

build() { # LEVEL OUTPUT ARGS...
    local level=$1 output=$2
    shift 2
    MLX_FX=$level "$cc" -O2 "$@" -o "$output" "$work/p.cpp" 2> "$work/err" || fail "seed $seed (size $size) does not compile with MLX_FX=$level $*: $(head -3 "$work/err")"
}
run() { # PROGRAM NAME: its output and exit status into NAME.out
    local status=0
    timeout 20 "$1" > "$work/$2.out" 2>&1 || status=$?
    echo "exit $status" >> "$work/$2.out"
}
same() { cmp -s "$work/$reference.out" "$work/$1.out" || fail "seed $seed (size $size): $2 prints otherwise than $reference: $(diff "$work/$reference.out" "$work/$1.out" | head -6)"; }

done_count=0
left=0
for ((seed = first; seed < first + count; seed++)); do
    python3 tools/fx/random_program.py "$seed" "$size" > "$work/p.cpp"
    reference=old
    if [[ -n $gxx ]]; then
        # (A few texts are not C++ to g++: a bit-field and a volatile in
        # one conditional. They are left out.)
        if ! "$gxx" -O0 -w -fwrapv -fno-strict-aliasing -ffp-contract=off -fno-exceptions -o "$work/reference" "$work/p.cpp" 2> "$work/err"; then
            left=$((left + 1))
            continue
        fi
        run "$work/reference" g++
        reference=g++
    fi
    build 0 "$work/old"
    run "$work/old" old
    [[ $reference == old ]] || same old "the old way"
    for level in 1 2; do
        build "$level" "$work/new"
        run "$work/new" "new$level"
        same "new$level" "MLX_FX=$level"
    done
    build 0 "$work/1.o" -c -DPART=1
    build 2 "$work/2.o" -c -DPART=2
    "$cc" -o "$work/mixed" "$work/1.o" "$work/2.o" 2> "$work/err" || fail "seed $seed: the halves do not link: $(head -3 "$work/err")"
    run "$work/mixed" mixed
    same mixed "half old, half new"
    done_count=$((done_count + 1))
done
echo "ok   $done_count random programs from seed $first, size $size: the same from ${gxx:+g++ -O0, }MLX_FX=0, 1, 2 and from halves of both ($left left out)"
echo "check_fx_random: all passed"
