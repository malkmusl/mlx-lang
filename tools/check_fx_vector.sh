#!/usr/bin/env bash
# The vector passes of the fast back end (compiler/selfhost/backend/fx/
# passes/vector.mlx: vector, slp, pack; floats, copies; the places
# aligned by hand of sroa, the branches of clean that decide nothing), each on its own
# functions of tests/fx/vector: NAME.fx holds functions where the pass
# acts and functions where it must not; PASS.expected is what the pass
# (then dce and clean) makes of them. The verifier and the interpreter's
# comparison run after every pass, the result is compared with the input
# once more as a whole. Then random rows of lanes (loads of 1 to 8 bytes,
# integer and float operations lane by lane, now and then an unlike one,
# words put together and taken apart by shifts) go the same way, and
# random functions over values of 128 bits (values.py).
#
#   tools/check_fx_vector.sh [MLX-FX [RANDOM-FUNCTIONS]]
set -euo pipefail
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }
repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
work=$(mktemp -d /tmp/mlx-fx-vector.XXXXXX)
trap 'rm -rf -- "${work:?}"' EXIT
fail() { echo "FAIL $1" >&2; exit 1; }
fx=${1:-}
random=${2:-1000}
if [[ -z "$fx" ]]; then
    fx="$work/mlx-fx"
    "${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}" --quiet tools/fx/main.mlx -o "$fx" || fail "tools/fx does not compile"
fi
tests=tests/fx/vector
total=0
for pair in vector:slp vector:pack floats:floats copies:copies places:sroa ways:clean; do
    name=${pair%:*}
    pass=${pair#*:}
    "$fx" verify "$tests/$name.fx" > /dev/null || fail "$name.fx is not taken by the verifier"
    "$fx" dump "$tests/$name.fx" > "$work/dump.fx" || fail "$name.fx is not read"
    cmp -s "$tests/$name.fx" "$work/dump.fx" || fail "$name.fx is not its own round trip: $(diff "$tests/$name.fx" "$work/dump.fx" | to_end head -n 6)"
    "$fx" pass "$pass,dce,clean" "$tests/$name.fx" > "$work/$pass.out" || fail "$pass: $(tail -1 "$work/$pass.out")"
    cmp -s "$tests/$pass.expected" "$work/$pass.out" || fail "$pass makes otherwise: $(diff "$tests/$pass.expected" "$work/$pass.out" | to_end head -n 8)"
    "$fx" compare "$tests/$name.fx" "$work/$pass.out" > "$work/$pass.cmp" || fail "$pass changes what a function does: $(grep different "$work/$pass.cmp" | to_end head -n 3)"
    # Running the pass again on its own result finds nothing wrong either.
    "$fx" pass "$pass,dce,clean" "$work/$pass.out" > "$work/$pass.twice" || fail "$pass on its own result: $(tail -1 "$work/$pass.twice")"
    total=$((total + $(grep -c '^func ' "$tests/$name.fx")))
done
seed=1
packed=0
while (( (seed - 1) * 200 < random )); do
    python3 -I "$tests/lanes.py" "$seed" 200 > "$work/random.fx"
    "$fx" pass slp,dce,clean "$work/random.fx" > "$work/random.out" || fail "slp, random functions $seed: $(tail -1 "$work/random.out")"
    "$fx" compare "$work/random.fx" "$work/random.out" > "$work/random.cmp" || fail "slp changes random functions $seed: $(grep different "$work/random.cmp" | to_end head -n 3)"
    ! grep -q undecided "$work/random.cmp" || fail "random functions $seed are not decided: $(grep undecided "$work/random.cmp" | to_end head -n 1)"
    packed=$((packed + $(grep -c 'store\.16' "$work/random.out" || true)))
    python3 -I "$tests/values.py" "$seed" 200 > "$work/values.fx"
    for pass in vector slp; do
        "$fx" pass "$pass,dce,clean" "$work/values.fx" > "$work/values.out" || fail "$pass, random values $seed: $(tail -1 "$work/values.out")"
        "$fx" compare "$work/values.fx" "$work/values.out" > "$work/values.cmp" || fail "$pass changes random values $seed: $(grep different "$work/values.cmp" | to_end head -n 3)"
    done
    seed=$((seed + 1))
done
(( packed * 2 >= random )) || fail "only $packed rows of $random random functions were packed"
echo "fx vector: $total functions under the passes, $(( (seed - 1) * 200 )) random ones ($packed rows packed) and as many over 128-bit values"
