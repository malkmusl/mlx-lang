#!/usr/bin/env bash
# The scalar passes of the fast back end (compiler/selfhost/backend/fx/passes:
# simplify, gvn, sccp, dse, ifconv, narrow), each on its own functions
# of tests/fx/scalar: NAME.fx holds, for every rule of the pass, a
# function where the rule acts and one where it must not; NAME.expected
# is what the pass (then dce and clean) makes of them. The verifier and
# the interpreter's comparison run after every pass, and the result is
# compared with the input once more as a whole.
#
#   tools/check_fx_scalar.sh [MLX-FX]     (default: built here from tools/fx/main.mlx)
set -euo pipefail
repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
work=$(mktemp -d /tmp/mlx-fx-scalar.XXXXXX)
trap 'rm -rf -- "${work:?}"' EXIT
fail() { echo "FAIL $1" >&2; exit 1; }
fx=${1:-}
if [[ -z "$fx" ]]; then
    fx="$work/mlx-fx"
    "${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}" --quiet tools/fx/main.mlx -o "$fx" || fail "tools/fx does not compile"
fi
tests=tests/fx/scalar
total=0
for name in simplify gvn sccp dse ifconv narrow; do
    [[ -f "$tests/$name.fx" ]] || continue
    "$fx" verify "$tests/$name.fx" > /dev/null || fail "$name.fx is not taken by the verifier"
    "$fx" pass "$name,dce,clean" "$tests/$name.fx" > "$work/$name.out" || fail "$name: $(tail -1 "$work/$name.out")"
    cmp -s "$tests/$name.expected" "$work/$name.out" || fail "$name makes otherwise: $(diff "$tests/$name.expected" "$work/$name.out" | head -8)"
    "$fx" compare "$tests/$name.fx" "$work/$name.out" > "$work/$name.cmp" || fail "$name changes what a function does: $(grep different "$work/$name.cmp" | head -3)"
    # Running the pass again on its own result finds nothing wrong either.
    "$fx" pass "$name,dce,clean" "$work/$name.out" > "$work/$name.twice" || fail "$name on its own result: $(tail -1 "$work/$name.twice")"
    total=$((total + $(grep -c '^func ' "$tests/$name.fx")))
done
echo "ok   the scalar passes make of $total test functions what tests/fx/scalar expects, and keep what each one does"
