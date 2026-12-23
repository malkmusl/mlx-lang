#!/usr/bin/env bash
# Inline assembly, `@asm` (spec/00-language/asm.xml,
# docs/reference/assembly.md).
#
#   - tests/asm/*.mlx are refused as their marks say: under a line a
#     comment with a caret below the column, the code and the message:
#
#         .a = in(eax, a)
#     //         ^ E8011 `eax` is no place
#     //         ^ help write `reg`, `vec` or ...
#
#     (`help` and `note` for such lines; a text takes these comments too).
#     Every mark is said, in this order, and nothing else is. A file with
#     no mark compiles. `// options: ...` are the compile's options, one
#     compile a line.
#   - the examples of the page and of the specification are, word for
#     word, in tests/921_asm_page_runtime.mlx, which runs them.
#   - the numbered tests 900 to 929 that need more than a compile and a
#     run: 907 with its shared object and its plugins. The others are in
#     tests/run_std_modules.sh; `--levels` runs them all at every
#     optimization level, and without the checks of --safety=off too.
#
#   - `--random COUNT` compiles programs 1 to COUNT of
#     tools/assembler/random_functions.py at every optimization level and
#     runs them: random functions with texts among them, each against the
#     same function in Mlx alone. A program that fails is kept and named.
#
#   tests/run_inline_assembly.sh [--levels] [--random COUNT] [compiler]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
levels=0
random=0
if [[ ${1:-} == --levels ]]; then levels=1; shift; fi
if [[ ${1:-} == --random ]]; then random=$2; shift 2; fi
every_level=("" -O0 -O1 -O2 -O3 "-O3 --safety=off" "-O0 --safety=off")
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
if [[ ! -x $compiler ]]; then echo "run_inline_assembly.sh: no compiler at $compiler"; exit 2; fi
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
failures=0

pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

# marks FILE: what its marks expect, as "LINE:COLUMN: KIND: words".
marks() {
    awk '
        /^[ \t]*\/\/ *\^ / {
            at = index($0, "^")
            words = substr($0, at + 2)
            kind = words
            sub(/ .*/, "", kind)
            words = substr(words, length(kind) + 2)
            if (kind != "help" && kind != "note") kind = "error: MLX-" kind
            print line ":" at ": " kind ": " words
            next
        }
        { line = NR }
    ' "$1"
}

# said FILE [OPTIONS]: what the compiler says of it in the same form,
# without the sentences that only say where sema stopped.
said() {
    local file=$1
    shift
    "$compiler" --quiet "$@" "$file" -o "$work/program" 2>&1 \
        | grep -v ': MLX-E4001: \(semantic analysis failed in function\|function body could not be resolved\|return value does not match function type\)$' \
        | grep -v ':1:1: error: MLX-E7004: operations that require unsafe stand outside it' \
        | sed "s|^$file:||" || true
}

for file in tests/asm/*.mlx; do
    name=$(basename "$file" .mlx)
    marks "$file" > "$work/expected"
    count=$(grep -c . "$work/expected" || true)
    sed -n 's|^// options: ||p' "$file" > "$work/options"
    if [[ ! -s "$work/options" ]]; then echo > "$work/options"; fi
    while read -r -a options; do
        said "$file" ${options[@]+"${options[@]}"} > "$work/found"
        if ! diff "$work/found" "$work/expected" > "$work/difference"; then
            fail "$name ${options[*]-}: what is said and the marks differ (< said, > marked):"
            grep '^[<>]' "$work/difference"
        elif [[ $count -eq 0 && ! -s "$work/program" ]]; then
            fail "$name ${options[*]-}: it compiled to nothing"
        elif [[ $count -ne 0 && -e "$work/program" ]]; then
            fail "$name ${options[*]-}: refused, and a program was written"
        else
            pass "$name ${options[*]-}: $count lines said, each at its place"
        fi
        rm -f "$work/program"
    done < "$work/options"
done

# Every ```mlx block of the page and every example of the specification
# stands in the test that runs them.
if ! command -v python3 > /dev/null; then
    echo "skip the page's examples: no python3"
elif output=$(python3 -I - <<'PY'
import re
test = open('tests/921_asm_page_runtime.mlx', encoding='utf-8').read()
page = open('docs/reference/assembly.md', encoding='utf-8').read()
spec = open('spec/00-language/asm.xml', encoding='utf-8').read()
examples = [('docs/reference/assembly.md', b) for b in re.findall(r'^```mlx\n(.*?)^```$', page, re.S | re.M)]
examples += [('spec/00-language/asm.xml', b) for b in re.findall(r'<!\[CDATA\[(.*?)\]\]>', spec, re.S)]
examples = [(where, text) for where, text in examples if '@asm' in text]
# (By declarations: two examples may share one.)
missing = [(where, part) for where, text in examples for part in re.split(r'\n\n(?=\S)', text.strip()) if part.rstrip() not in test]
for where, text in missing:
    print('%s: not in the test: %s' % (where, text.strip().splitlines()[0]))
print('%d examples' % len(examples))
raise SystemExit(1 if missing or not examples else 0)
PY
); then
    pass "tests/921_asm_page_runtime.mlx has the page's and the specification's $output"
else
    fail "the page's examples and the test that runs them differ: $output"
fi

# A shared object and a plugin, with an arena of its own and on the stack.
shared_object() {
    local status=0
    if ! "$compiler" --quiet --shared --no-libc tests/support/asm_shared_object.mlx -o "$work/shared.so" \
        || ! "$compiler" --quiet --plugin --no-libc tests/support/asm_shared_object.mlx -o "$work/plugin.so" \
        || ! "$compiler" --quiet --plugin --no-libc --stack-arena tests/support/asm_shared_object.mlx -o "$work/stack.so" \
        || ! "$compiler" --quiet tests/907_asm_shared_object_runtime.mlx -o "$work/907"; then
        fail "907_asm_shared_object_runtime: the test or its objects did not compile"
        return
    fi
    "$work/907" "$work/shared.so" "$work/plugin.so" "$work/stack.so" || status=$?
    if [[ $status -eq 13 ]]; then
        pass "907_asm_shared_object_runtime (a shared object, a plugin, a plugin with a stack arena)"
    else
        fail "907_asm_shared_object_runtime exited $status"
    fi
}
shared_object

if [[ $levels -eq 1 ]]; then
    for file in tests/9[012][0-9]_*_runtime.mlx; do
        name=$(basename "$file" .mlx)
        if [[ $name == 907_* ]]; then continue; fi
        for options in "${every_level[@]}"; do
            status=0
            # shellcheck disable=SC2086
            if "$compiler" --quiet $options "$file" -o "$work/test"; then "$work/test" > /dev/null || status=$?; else status="nothing: no compile"; fi
            if [[ $status == 13 ]]; then pass "$name $options"; else fail "$name $options exited $status"; fi
        done
    done
fi

for ((seed = 1; seed <= random; seed++)); do
    file="$work/random_$seed.mlx"
    python3 -I tools/assembler/random_functions.py "$seed" > "$file"
    wrong=""
    for options in "${every_level[@]}"; do
        status=0
        # shellcheck disable=SC2086
        if "$compiler" --quiet $options "$file" -o "$work/test"; then "$work/test" > /dev/null || status=$?; else status="nothing: no compile"; fi
        if [[ $status != 13 ]]; then wrong="$wrong [$options] exited $status;"; fi
    done
    if [[ -z $wrong ]]; then
        pass "random functions $seed"
    else
        mkdir -p mlx-out/inline_assembly
        cp "$file" mlx-out/inline_assembly/
        fail "random functions $seed (mlx-out/inline_assembly/random_$seed.mlx):$wrong"
    fi
    rm -f "$file"
done

if [[ $failures -ne 0 ]]; then
    echo "$failures inline assembly checks failed"
    exit 1
fi
echo "inline assembly: all checks passed"
