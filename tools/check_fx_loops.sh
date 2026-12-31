#!/usr/bin/env bash
# The fast back end's loop and control passes (lane 3 of
# docs/internals/fast-backend.md: rotate, licm, unroll, switches, ivopts,
# addrfold), on the hand-written functions of tests/fx/loops:
#
#   - each file NAME.fx goes through the passes its first line names
#     ("; passes rotate,licm"), with the verifier and the interpreter's
#     comparison after every pass, and comes out as NAME.expected: the
#     functions where a pass must act are changed as written there, the
#     ones where it must not are left as they were;
#   - the result does what the input does (the interpreter on 16 inputs
#     per function);
#   - with --programs the C test programs (compiler/cc/tests), built at
#     -O2 with MLX_FX=2 (the loop passes are level 2's) and the verifier
#     and the comparison after every pass, print what they should.
#
#   tools/check_fx_loops.sh [--programs]
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (head, grep -q), and after it the pipe read to its end (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }
repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
work=$(mktemp -d /tmp/mlx-fx-loops.XXXXXX)
trap 'rm -rf -- "${work:?}"' EXIT
fail() { echo "FAIL $1" >&2; exit 1; }
export MLX_FX_BACKEND=lir
fx=${MLX_FX_TOOL:-mlx-out/bin/mlx-fx}
cc=${MLX_CC:-mlx-out/bin/mlx-cc}
tests=tests/fx/loops
[[ -x $fx ]] || fail "no $fx (./mlx build mlx-fx)"

for file in "$tests"/*.fx; do
    name=$(basename "$file" .fx)
    passes=$(sed -n '1s/^; passes //p' "$file")
    [[ -n $passes ]] || fail "$file does not name its passes in its first line"
    "$fx" verify "$file" > "$work/verify.out" || fail "$file: $(grep -v '^ok ' "$work/verify.out" | to_end head -n 3)"
    "$fx" pass "$passes" "$file" > "$work/$name.out" 2> "$work/$name.err" || fail "$passes on $name.fx: $(tail -2 "$work/$name.out" "$work/$name.err")"
    cmp -s "$tests/$name.expected" "$work/$name.out" || fail "$passes on $name.fx makes otherwise: $(diff "$tests/$name.expected" "$work/$name.out" | to_end head -n 8)"
    "$fx" compare "$file" "$work/$name.out" > "$work/$name.cmp" || fail "$passes changes what a function of $name.fx does: $(grep different "$work/$name.cmp")"
    grep -q '^undecided' "$work/$name.cmp" && fail "$name.fx: the interpreter has no verdict: $(grep '^undecided' "$work/$name.cmp" | to_end head -n 3)"
    echo "ok   $name.fx through $passes: $(grep -c '^same ' "$work/$name.cmp") functions as expected, each doing what it did"
done

if [[ ${1:-} == --programs ]]; then
    directory=compiler/cc/tests
    mkdir -p "$work/run"
    : > "$work/stats"
    count=0
    for source in "$directory"/*.c; do
        name=$(basename "$source" .c)
        [[ $name == preprocess || $name == standards || $name == *2 ]] && continue
        files=("$source")
        [[ -f "$directory/${name}2.c" ]] && files+=("$directory/${name}2.c")
        flags=()
        [[ -f "$directory/$name.flags" ]] && read -r -a flags < "$directory/$name.flags"
        MLX_FX=2 MLX_FX_VERIFY=2 MLX_FX_SELFCHECK=2 MLX_FX_STATS=1 "$cc" -O2 "${flags[@]}" -I "$directory" -o "$work/program" "${files[@]}" 2> "$work/program.cc" || fail "$name does not compile with MLX_FX=2: $(grep -v '^fx: ' "$work/program.cc" | to_end head -n 5)"
        grep '^fx: ' "$work/program.cc" >> "$work/stats" || true
        input=/dev/null
        [[ -f "$directory/$name.stdin" ]] && input="$PWD/$directory/$name.stdin"
        status=0
        (cd "$work/run" && exec -a "$work/$name" timeout 20 "$work/program" arg < "$input" > "$work/program.out" 2>&1) || status=$?
        echo "exit $status" >> "$work/program.out"
        cmp -s "$directory/$name.expected" "$work/program.out" || fail "$name prints otherwise with MLX_FX=2 (expected < > got): $(diff "$directory/$name.expected" "$work/program.out" | to_end head -n 12)"
        count=$((count + 1))
    done
    total() { awk -v key="^fx: $1 " '$0 ~ key { n += $NF } END { print n + 0 }' "$work/stats"; }
    echo "ok   $count programs of $directory at -O2 with MLX_FX=2 print what they should; rewrites: rotate $(total 'rewrites of rotate:'), licm $(total 'rewrites of licm:'), unroll $(total 'rewrites of unroll:'), switches $(total 'rewrites of switches:'), ivopts $(total 'rewrites of ivopts:'), addrfold $(total 'rewrites of addrfold:'); $(total 'selfcheck runs') comparisons by the interpreter"
fi
echo "check_fx_loops: all passed"
