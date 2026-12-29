#!/usr/bin/env bash
# Checks that the compiler's sources stay buildable by the compilers that
# bootstrap them (compiler/selfhost/README.md, "Bootstrapping"):
#
#   1. the previous canonical compiler (mlx-out/bin/compiler/mlx4.previous,
#      kept by tools/ensure_compiler.sh when it installs a new one; else the
#      canonical compiler itself) builds compiler/selfhost/main.mlx, and the
#      compiler it builds compiles and runs a test (generic containers);
#   2. the import closure of compiler/selfhost/main.mlx (the depfile of that
#      build) never reaches the std root, std/src/std.mlx, and no module of
#      it uses a construct newer than two compiler generations (the list
#      below: a `threadlocal` declaration, the arena builtins, @asm,
#      blocks; the closure takes none until two canonical compilers have it,
#      docs/internals/threads/SMART-THREADS.md, risk 6). Step 1 refuses
#      such a construct only while the previous compiler lacks it, and
#      step 3 cannot tell it among mlx0's errors, which it has at the base
#      already;
#   3. mlx0 (zig-out/bin/mlx0, when there is one; ./mlx build bootstrap
#      makes it, with zig) compiles and runs its smoke tests and the
#      programs of tests/mlx0 (each exits 13), builds the compiler
#      (mlx1), and the chain reaches its fixed point: mlx1 compiles and
#      runs the tests of step 1, then builds mlx2, mlx2 builds mlx3, mlx3
#      builds mlx4, and mlx3 and mlx4 are the same bytes. MLX0_STRICT=0
#      relaxes the build and the chain to notes (what mlx0 lacks, then,
#      is reported, as long as it still parses the closure and analyzes
#      its module graph: no syntax it lacks, no import cycle);
#   4. mlx-codemap layers finds no import against codemap.layers (which
#      says the same as 2 for each module of the closure).
#
# The toolchain's version module the sources import (mlx-out/version.mlx,
# self-contained) is written first (tools/version_module.sh).
#
#   tools/check_bootstrap.sh [previous-compiler] [mlx0]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
canonical=mlx-out/bin/compiler/mlx4
previous=${1:-${MLX_PREVIOUS_COMPILER:-}}
if [[ -z "$previous" ]]; then
    if [[ -x $canonical.previous ]]; then previous=$canonical.previous; else previous=$canonical; fi
fi
mlx0=${2:-${MLX0:-zig-out/bin/mlx0}}
[[ -x "$previous" ]] || { echo "check_bootstrap.sh: $previous is missing (run tools/ensure_compiler.sh)" >&2; exit 1; }

work=$(mktemp -d)
cleanup() {
    local status=$?
    trap - EXIT
    rm -rf -- "$work"
    exit "$status"
}
trap cleanup EXIT

failures=0
fail() {
    echo "FAIL $1" >&2
    [[ -f "${2:-}" ]] && tail -20 "$2" >&2
    failures=$((failures + 1))
}
pass() { echo "ok   $1"; }

# The toolchain's version module the sources import (mlx-out/version.mlx).
tools/version_module.sh "$previous" || { echo "check_bootstrap.sh: no mlx-out/version.mlx" >&2; exit 1; }

# 1. The previous canonical compiler builds the sources.
if "$previous" --quiet --depfile="$work/closure.d" compiler/selfhost/main.mlx -o "$work/mlx-stage1" > "$work/stage1.log" 2>&1; then
    pass "$previous builds compiler/selfhost/main.mlx"
    # (The generic containers; a loop's flag, which the optimizer of the
    # sources lost once, in every program the new compiler made.)
    for smoke in tests/397_generic_containers_runtime.mlx tests/545_loop_flag_store_runtime.mlx; do
        smoke_status=0
        if "$work/mlx-stage1" --quiet "$smoke" -o "$work/smoke" > "$work/smoke.log" 2>&1; then
            "$work/smoke" > /dev/null 2>&1 || smoke_status=$?
        else
            smoke_status=-1
        fi
        if [[ $smoke_status == 13 ]]; then
            pass "the compiler it built compiles and runs $smoke"
        else
            fail "the compiler $previous built does not compile $smoke to a program exiting 13" "$work/smoke.log"
        fi
    done
else
    fail "$previous cannot build compiler/selfhost/main.mlx" "$work/stage1.log"
fi

# 2. The closure stays off the std root.
if [[ -s "$work/closure.d" ]]; then
    modules=$(wc -l < "$work/closure.d")
    if grep -q 'std/src/std\.mlx' "$work/closure.d"; then
        fail "compiler/selfhost/main.mlx's import closure reaches std/src/std.mlx"
    else
        pass "the import closure ($modules modules) does not reach std/src/std.mlx"
    fi
else
    fail "no depfile from $previous (its --depfile)"
fi
# The constructs the closure takes no part of yet, each with the step that
# added it (a name out of the list once two canonical compilers have it):
# a `threadlocal var` declaration (Smart Threads step 9), @arena,
# @arenaSwitch, @pause, @cycles, @tlsImage (steps 3 and 9), inline
# assembly, @asm (spec/00-language/asm.xml), and blocks, @Block and
# `|x| {` (step 20, spec/00-language/blocks.xml). Strings and
# comments are left out; a declaration is matched anywhere on its line
# (after `pub`, `inline`, `noinline`, or another declaration). And the
# compiler of stage 1 has no symbol __mlx_tls_image (readelf -sW, where
# there is one): the image is in every program whose closure declares a
# threadlocal, used or not.
newer='(^|[^[:alnum:]_])threadlocal[[:space:]]+var([^[:alnum:]_]|$)|@(arena|arenaSwitch|asm|pause|cycles|tlsImage|Block)[[:space:]]*\(|\|[[:space:]]*\*?[[:alpha:]_][[:alnum:]_, *]*\|[[:space:]]*\{'
if [[ -s "$work/closure.d" ]]; then
    : > "$work/newer"
    while read -r module; do
        [[ -f "$module" ]] || continue
        sed -E 's/"([^"\\]|\\.)*"/""/g; s|//.*||' "$module" | grep -nE "$newer" | sed "s|^|$module:|" >> "$work/newer" || true
    done < "$work/closure.d"
    if [[ -x "$work/mlx-stage1" ]] && command -v readelf > /dev/null \
        && readelf -sW "$work/mlx-stage1" 2> /dev/null | awk '$8 == "__mlx_tls_image" { found = 1 } END { exit found ? 0 : 1 }'; then
        echo "the compiler of stage 1 has the symbol __mlx_tls_image (a threadlocal of the closure)" >> "$work/newer"
    fi
    if [[ -s "$work/newer" ]]; then
        fail "a module of compiler/selfhost/main.mlx's import closure uses a construct newer than two compiler generations: $(head -n 3 "$work/newer" | paste -sd ';' -)"
    else
        pass "no module of the closure declares a threadlocal or uses the arena builtins, @asm or blocks (newer than two compiler generations), and the compiler it builds has no thread-local image"
    fi
fi

# 3. mlx0, and the chain from it.
strict=${MLX0_STRICT:-1}
# required WHAT [LOG]: a failure, or a note with MLX0_STRICT=0.
required() {
    if [[ $strict == 0 ]]; then
        echo "note $1"
    else
        fail "$1" "${2:-}"
    fi
}
# runs_13 COMPILER SOURCE [ARGS...]: the program COMPILER builds from
# SOURCE exits 13 (the status, -1 when it does not build, in $status).
runs_13() {
    local compiler=$1 source=$2
    shift 2
    status=0
    if "$compiler" "$source" "$@" -o "$work/smoke" > "$work/smoke.log" 2>&1; then
        "$work/smoke" > /dev/null 2>&1 < /dev/null || status=$?
    else
        status=-1
    fi
    [[ $status == 13 ]]
}
if [[ -x "$mlx0" ]]; then
    for source in tests/234_slice_var_reassign_bootstrap_bug.mlx \
        tests/support/bootstrap_slice_runtime.mlx \
        tests/support/bootstrap_constants_runtime.mlx \
        tests/support/bootstrap_pointer_runtime.mlx \
        tests/mlx0/*.mlx; do
        if runs_13 "$mlx0" "$source" --quiet; then
            pass "$mlx0 compiles and runs $source"
        else
            fail "$mlx0 does not compile $source to a program exiting 13 (status $status)" "$work/smoke.log"
        fi
    done
    if "$mlx0" compiler/selfhost/main.mlx -o "$work/mlx1" > "$work/mlx0.log" 2>&1; then
        pass "$mlx0 builds compiler/selfhost/main.mlx (mlx1)"
        # The chain: mlx1 is a working compiler, and it reaches the fixed
        # point (compiler/selfhost/README.md, "Bootstrapping").
        for smoke in tests/397_generic_containers_runtime.mlx tests/545_loop_flag_store_runtime.mlx; do
            if runs_13 "$work/mlx1" "$smoke" --quiet; then
                pass "mlx1 compiles and runs $smoke"
            else
                required "mlx1 does not compile $smoke to a program exiting 13 (status $status)" "$work/smoke.log"
            fi
        done
        chain_ok=1
        previous_stage=mlx1
        for stage in mlx2 mlx3 mlx4; do
            if ! "$work/$previous_stage" --quiet compiler/selfhost/main.mlx -o "$work/$stage" > "$work/$stage.log" 2>&1; then
                required "$previous_stage does not build compiler/selfhost/main.mlx ($stage)" "$work/$stage.log"
                chain_ok=0
                break
            fi
            previous_stage=$stage
        done
        if [[ $chain_ok == 1 ]]; then
            if cmp -s "$work/mlx3" "$work/mlx4"; then
                pass "the chain mlx1 -> mlx2 -> mlx3 -> mlx4 reaches its fixed point (mlx3 and mlx4 are the same)"
            else
                required "the chain from mlx1 does not reach its fixed point: mlx3 and mlx4 differ"
            fi
        fi
    else
        errors=$(grep -c 'error:' "$work/mlx0.log" || true)
        # (What mlx0 said before its third step, in a file of its own: that
        # sed could not read the log is not taken for "no error".)
        sed -n '/^\[mlx0 3\/7\]/q;p' "$work/mlx0.log" > "$work/mlx0.before-3"
        if grep -q '^\[mlx0 3/7\]' "$work/mlx0.log" && ! grep -q 'error\|cannot\|cycle' "$work/mlx0.before-3"; then
            pass "$mlx0 parses the closure and analyzes its module graph"
            first=$(grep -m1 'error:' "$work/mlx0.log" | sed "s|$repo_root/||")
            required "$mlx0 does not build compiler/selfhost/main.mlx ($errors errors, first: $first)" "$work/mlx0.log"
        else
            fail "$mlx0 does not parse compiler/selfhost/main.mlx's closure or its module graph" "$work/mlx0.log"
        fi
    fi
else
    echo "skip $mlx0 is missing (zig builds it: ./mlx build bootstrap)"
fi

# 4. The layer rules.
if mlx-out/bin/compiler/mlx4 --quiet tools/codemap/main.mlx -o "$work/mlx-codemap" > "$work/codemap.log" 2>&1; then
    "$work/mlx-codemap" -C "$repo_root" layers > "$work/layers.log" 2>&1 || true
    if grep -q '^-- 0 imports against the rules' "$work/layers.log"; then
        pass "mlx-codemap layers: no import against codemap.layers"
    else
        fail "mlx-codemap layers finds imports against codemap.layers" "$work/layers.log"
    fi
else
    fail "mlx-codemap does not build" "$work/codemap.log"
fi

if [[ $failures -ne 0 ]]; then
    echo "check_bootstrap.sh: $failures failed" >&2
    exit 1
fi
echo "check_bootstrap.sh: all checks passed"
