#!/usr/bin/env bash
# Random C++ programs (tools/fx/random_program.py: structs of 1 to 24
# bytes, bit-fields, floats, 128 bits, shifts and narrow types, volatile,
# atomics, setjmp, irreducible loops, switches, deep inlining, address
# taken in one branch, big frames, many arguments, varargs) through
# mlx-cc's old code generator and the fast one (docs/internals/
# fast-backend.md), level 1 and 2, with the verifier and the allocation's
# checker, both back to the LIR and by its own machine code, with
# every body inlined that can be, and without any pass: every
# program must print the same in every way, also when one half of it is
# the old way's and the other the new one's (the calls between them are
# the ABI). Then as many programs of small functions on edge values
# (tools/fx/random_arith.py: constants at the edges, narrow types,
# comparisons compared, divisions by constants, small loops) and as many
# of small functions on memory (tools/fx/random_memory.py: pointers that
# meet at any offset, accesses over each other, copies, whole structs,
# locals whose address leaves in one branch), on values and addresses
# with several readers of different widths (tools/fx/random_forms.py: for
# the selection of instructions), on places in memory read, asked and
# changed as something wider, narrower or of the other sign
# (tools/fx/random_widths.py: for what is read or changed in place), of functions that lend their objects
# to calls (tools/fx/random_lent.py: callees that give them back or keep
# them) and on values of 128 bits (tools/fx/random_vectors.py: SSE2's
# intrinsics, GCC's vectors, lanes one by one). Where a g++ is installed
# its -O0 is the reference too; it only compares, nothing is built with
# it.
#
#   tools/check_fx_random.sh [COUNT] [FIRST_SEED] [SIZE]    (40, 1, 1.0)
#
# A program that differs is named by its seed: tools/fx/random_program.py
# SEED SIZE (random_arith.py SEED, random_memory.py SEED,
# random_forms.py SEED, random_widths.py SEED, random_lent.py SEED,
# random_vectors.py SEED)
# writes it again.
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (head, grep -q), and after it the pipe read to its end (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }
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
export MLX_FX_CHECK=1 MLX_FX_VERIFY=1

source=p.cpp
kind="size $size"
build() { # LEVEL BACKEND OUTPUT ARGS...
    local level=$1 backend=$2 output=$3
    shift 3
    MLX_FX=$level MLX_FX_BACKEND=$backend "$cc" -O2 "$@" -o "$output" "$work/$source" 2> "$work/err" || fail "seed $seed ($kind) does not compile with MLX_FX=$level MLX_FX_BACKEND=$backend $*: $(head -3 "$work/err")"
}
run() { # PROGRAM NAME: its output and exit status into NAME.out
    local status=0
    timeout 20 "$1" > "$work/$2.out" 2>&1 || status=$?
    echo "exit $status" >> "$work/$2.out"
}
same() { cmp -s "$work/$reference.out" "$work/$1.out" || fail "seed $seed ($kind): $2 prints otherwise than $reference: $(diff "$work/$reference.out" "$work/$1.out" | to_end head -n 6)"; }

every_way() { # the fast back end's six ways against the reference
    local level backend
    for level in 1 2; do
        for backend in x86 lir; do
            build "$level" "$backend" "$work/new"
            run "$work/new" new
            same new "MLX_FX=$level MLX_FX_BACKEND=$backend"
        done
    done
    # Every body that can go into its callers does (their places share the
    # frame, x86/frame.mlx), and the front end's inliner takes none.
    (
        export MLX_CC_INLINE=0 MLX_FX_INLINE_BASE=2000 MLX_FX_INLINE_HOT=2000 MLX_FX_INLINE_DECLARED=2000
        build 2 x86 "$work/new"
    )
    run "$work/new" new
    same new "every body inlined, MLX_FX=2 MLX_FX_BACKEND=x86"
    # No pass runs: the selection gets what the front end wrote, which the
    # passes would have made simpler.
    (
        export MLX_FX_PASSES=none
        build 2 x86 "$work/new"
    )
    run "$work/new" new
    same new "without passes, MLX_FX=2 MLX_FX_BACKEND=x86"
}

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
    build 0 lir "$work/old"
    run "$work/old" old
    [[ $reference == old ]] || same old "the old way"
    every_way
    build 0 lir "$work/1.o" -c -DPART=1
    build 2 x86 "$work/2.o" -c -DPART=2
    "$cc" -o "$work/mixed" "$work/1.o" "$work/2.o" 2> "$work/err" || fail "seed $seed: the halves do not link: $(head -3 "$work/err")"
    run "$work/mixed" mixed
    same mixed "half old, half new"
    done_count=$((done_count + 1))
done
echo "ok   $done_count random programs from seed $first, size $size: the same from ${gxx:+g++ -O0, }MLX_FX=0, 1, 2 and from halves of both ($left left out)"

for kind in random_arith.py random_memory.py random_forms.py random_widths.py random_lent.py random_vectors.py; do
    source=p.c
    language=c
    if [[ $kind == random_vectors.py ]]; then
        source=p.cpp
        language=c++
    fi
    for ((seed = first; seed < first + count; seed++)); do
        python3 "tools/fx/$kind" "$seed" > "$work/$source"
        reference=old
        if [[ -n $gxx ]]; then
            "$gxx" -x "$language" -O0 -w -fwrapv -fno-strict-aliasing -ffp-contract=off -o "$work/reference" "$work/$source" 2> "$work/err" || fail "seed $seed ($kind) is no $language to g++: $(head -3 "$work/err")"
            run "$work/reference" g++
            reference=g++
        fi
        build 0 lir "$work/old"
        run "$work/old" old
        [[ $reference == old ]] || same old "the old way"
        every_way
    done
    echo "ok   $count programs of $kind from seed $first: the same in every way"
done
echo "check_fx_random: all passed"
