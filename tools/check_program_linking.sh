#!/usr/bin/env bash
# What our programs link (CLAUDE.md, "Native first"): no C on brixOS.
#
#   - Every program build.mlx builds for brixOS (its brix steps, built
#     one by one by `mlx build`: not the brix group, which also holds
#     mlxlibc, and the brix-coreutils) is a static executable: no
#     PT_INTERP, no PT_DYNAMIC, no DT_NEEDED. Its Vulkan driver is linked
#     in (std.vulkan.loader's offer); std.vulkan.system, the one place std
#     declares C functions (glibc's dlopen for Mesa on Linux), has none
#     there (system.brixos.mlx), and the loader reads no manifests.
#
# A program on EXPECTED_DYNAMIC_BRIX may still be dynamic, with the reason
# beside it; one on it that is static fails too (the list is out of date).
#
# Before it looks at the programs, the check shows that it would see what
# it looks for: a probe that calls a C function, built for brixOS, must be
# found dynamic (its negative control).
#
#   tools/check_program_linking.sh [compiler]
set -euo pipefail
repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
[[ -x "$compiler" ]] || { echo "check_program_linking.sh: no compiler at $compiler" >&2; exit 2; }
command -v readelf > /dev/null || { echo "check_program_linking.sh: no readelf" >&2; exit 2; }
work=$(mktemp -d)
trap '[[ -n "${KEEP_WORK:-}" ]] || rm -rf -- "$work"' EXIT
failures=0
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

# brixOS programs that may be dynamic for now, and why.
declare -A EXPECTED_DYNAMIC_BRIX=(
    [kepler]="the compositor's modules (modules.mlx) still go through the system's dlopen"
)

# What makes FILE a dynamically linked program: its interpreter, its
# dynamic section and the libraries it needs, one line; nothing when it
# is static.
dynamic_parts() {
    local file=$1 parts=""
    readelf -lW "$file" > "$work/headers" 2> /dev/null || { echo "unreadable"; return; }
    readelf -dW "$file" > "$work/dynamic" 2> /dev/null || true
    local interpreter
    interpreter=$(sed -n 's/.*Requesting program interpreter: \(.*\)\]/\1/p' "$work/headers")
    [[ -n "$interpreter" ]] && parts+="INTERP $interpreter "
    grep -Eq '^ +DYNAMIC ' "$work/headers" && parts+="DYNAMIC "
    local needed
    needed=$(sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p' "$work/dynamic" | tr '\n' ' ')
    [[ -n "$needed" ]] && parts+="NEEDED $needed"
    echo "${parts% }"
}

# The negative control: a program calling a C function, for brixOS.
cat > "$work/probe.mlx" <<'EOF'
extern("c") fn getpid() -> i32
pub fn main() -> u8 {
    if getpid() < 0 { return 1 }
    return 13
}
EOF
"$compiler" --quiet --target=x86_64-brixos "$work/probe.mlx" -o "$work/probe-brixos"
control=$(dynamic_parts "$work/probe-brixos")
if [[ "$control" != *INTERP* || "$control" != *NEEDED* ]]; then
    echo "FAIL the negative control: a brixOS program calling a C function was not found dynamic ($control)"
    exit 1
fi
echo "ok   the negative control: a brixOS program calling a C function is found dynamic ($control)"

# The brixOS programs, by build.mlx's own steps.
# (The list goes to stderr.)
./mlx build --list > "$work/steps" 2>&1
mapfile -t brix_steps < <(awk '$2 == "program" && $1 ~ /^brix\// && $1 != "brix/kernel" { print $1 }' "$work/steps")
(( ${#brix_steps[@]} > 20 )) || { echo "FAIL build.mlx lists only ${#brix_steps[@]} brixOS programs" >&2; exit 1; }
./mlx build "${brix_steps[@]}" brix-coreutils > "$work/build.log" 2>&1 || { cat "$work/build.log"; echo "FAIL the brixOS programs do not build"; exit 1; }
checked=0
for step in "${brix_steps[@]}"; do
    name=${step#brix/}
    file=mlx-out/bin/brix/$name
    [[ -f "$file" ]] || { fail "$step: no $file"; continue; }
    parts=$(dynamic_parts "$file")
    checked=$((checked + 1))
    if [[ -n "${EXPECTED_DYNAMIC_BRIX[$name]:-}" ]]; then
        if [[ -z "$parts" ]]; then
            fail "$step is static now: take it off EXPECTED_DYNAMIC_BRIX"
        else
            echo "note $step is still dynamic ($parts): ${EXPECTED_DYNAMIC_BRIX[$name]}"
        fi
    elif [[ -n "$parts" ]]; then
        fail "$step is a dynamically linked program on brixOS: $parts"
    fi
done
for file in mlx-out/bin/brix/coreutils/*; do
    [[ -f "$file" ]] || continue
    parts=$(dynamic_parts "$file")
    checked=$((checked + 1))
    [[ -z "$parts" ]] || fail "brix-coreutils ${file##*/} is a dynamically linked program on brixOS: $parts"
done
if (( failures == 0 )); then
    echo "ok   $checked brixOS programs are static: no interpreter, no dynamic section, no library"
fi

if (( failures > 0 )); then
    echo "$failures failure(s)"
    exit 1
fi
