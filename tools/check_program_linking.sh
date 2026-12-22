#!/usr/bin/env bash
# What our programs link (CLAUDE.md, "Native first"): no C on brixOS, and
# on Linux only glibc's dlopen of the system's Vulkan drivers (Mesa), in
# the programs that use the GPU.
#
#   - brixOS: every program build.mlx builds for brixOS (its brix steps,
#     built one by one by `mlx build`: not the brix group, which also
#     holds mlxlibc, and the brix-coreutils) is a static executable: no
#     PT_INTERP, no PT_DYNAMIC, no DT_NEEDED. Its Vulkan driver is linked
#     in (std.vulkan.loader's offer); std.vulkan.system, which declares C
#     functions for Mesa on Linux, has none there (system.brixos.mlx).
#   - Linux: every program of the groups desktop, login, network, splash,
#     init, coreutils, tools and examples is static, but for the ones on
#     GPU_PROGRAMS: those draw on the GPU (they offer std.ui's GPU canvas)
#     or open Vulkan themselves, and are dynamic for Mesa alone: the
#     interpreter /lib64/ld-linux-x86-64.so.2, libc.so.6 the one library,
#     and nothing imported but the dynamic linker's dlopen, dlsym and
#     dlclose (std.vulkan.system's) and exit (a linked program's _start
#     leaves through it); std.vulkan's loader is in the program. A program
#     on the list that is static fails too: it no longer asks for the GPU
#     (or the list is out of date). So is every other program step of
#     build.mlx (the toolchain's Mlx tools, the generators, the brixOS
#     image tools), built one by one, but for those on LEFT_OUT.
#   - The compositor's modules (the shared objects build.mlx builds,
#     libmlx-shell.so and libmlx-render.so, loaded by std.library): no
#     interpreter, no library, nothing imported.
#   - The compiler itself ($compiler, mlx4: no step of build.mlx) is a
#     static Linux program.
#   - std's modules as a program takes them, beyond what build.mlx's
#     programs import today: the programs of STD_PROBES (the tests of
#     std.unicode: its memory, the environment, the clock, cldr.dat, the
#     formatters), built for brixOS and for Linux, are static.
#
# A brixOS program on EXPECTED_DYNAMIC_BRIX may still be dynamic, and a
# Linux program on MORE_IMPORTS may import more, with the reason beside
# it; one on either list that no longer needs to be there fails. Both are
# empty now.
#
# Before it looks at the programs, the check shows that it would see what
# it looks for (its negative controls): a probe that calls a C function,
# built for brixOS and for Linux, must be found dynamic and fail as a
# program that is not on the list, a static program must fail as one on
# the list, and shared objects built without --no-libc or calling a C
# function must fail as modules.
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
declare -A EXPECTED_DYNAMIC_BRIX=()

# The Linux programs that use the GPU, and how.
declare -A GPU_PROGRAMS=(
    [kepler]="the compositor: its renderer opens the GPU"
    [vector]="draws on the GPU"
    [orbit]="draws on the GPU"
    [horizon]="draws on the GPU"
    [launch]="draws on the GPU"
    [control]="draws on the GPU"
    [polaris]="draws on the GPU"
    [pulsar]="draws on the GPU"
    [comet]="draws on the GPU"
    [lander]="draws on the GPU"
    [mlx-observatory]="draws on the GPU"
    [mlx-capture]="draws on the GPU"
    [scope]="draws on the GPU"
    [beacon]="draws on the GPU"
    [aurora]="draws on the GPU"
    [umbra]="draws on the GPU"
    [session-lock-test]="a test client drawing as the desktop's do"
    [wayland-drag-source]="a test client drawing as the desktop's do"
    [vulkan-info]="a Vulkan example"
    [vulkan-decode]="a Vulkan example"
    [vulkan-wayland-client]="a Vulkan example"
)
# What a GPU program imports: the dynamic linker's three and exit.
ALLOWED_IMPORTS="dlclose dlopen dlsym exit"
declare -A MORE_IMPORTS=()
LINUX_GROUPS=(desktop login network splash init coreutils tools examples)
# Programs that take std's modules no step of build.mlx takes yet.
STD_PROBES=(tests/345_unicode_text_runtime.mlx tests/346_unicode_locale_runtime.mlx tests/541_unicode_native_runtime.mlx)
# Program steps of no group above that this check does not build, and
# why (a name ending in * stands for all that start so).
declare -A LEFT_OUT=(
    [mlx-cc]="the C compiler (compiler/cc): the C toolchain's own checks"
    [webkit-*]="WebKit's build tools (the webkit group): WebKit is the one exception"
    [*.apk]="Android's packages: a foreign platform's (std/src/android.mlx)"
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

# The symbols FILE imports, sorted, on one line.
imports_of() {
    readelf --dyn-syms -W "$1" 2> /dev/null | awk '$7 == "UND" && $8 != "" { sub(/@.*/, "", $8); print $8 }' | sort -u | tr '\n' ' ' | sed 's/ $//'
}

# What is wrong with the brixOS program NAME at FILE (nothing: it is as
# it should be).
brixos_problem() {
    local name=$1 file=$2 parts
    parts=$(dynamic_parts "$file")
    if [[ -n "${EXPECTED_DYNAMIC_BRIX[$name]:-}" ]]; then
        [[ -n "$parts" ]] || echo "is static now: take it off EXPECTED_DYNAMIC_BRIX"
    elif [[ -n "$parts" ]]; then
        echo "is a dynamically linked program on brixOS: $parts"
    fi
}

# What is wrong with the Linux program NAME at FILE; LISTED: whether it
# counts as on GPU_PROGRAMS.
linux_problem() {
    local name=$1 file=$2 listed=$3 parts imports allowed symbol extra
    parts=$(dynamic_parts "$file")
    if [[ "$listed" != yes ]]; then
        [[ -z "$parts" ]] || echo "is dynamically linked but uses no GPU (not on GPU_PROGRAMS): $parts"
        return
    fi
    if [[ -z "$parts" ]]; then
        echo "is on GPU_PROGRAMS but static: it no longer asks for the GPU, or the list is out of date"
        return
    fi
    [[ "$parts" == "INTERP /lib64/ld-linux-x86-64.so.2 DYNAMIC NEEDED libc.so.6" ]] || { echo "links more than the system's loader and libc.so.6: $parts"; return; }
    allowed=" $ALLOWED_IMPORTS ${MORE_IMPORTS[$name]:-} "
    imports=$(imports_of "$file")
    for symbol in $imports; do
        [[ "$allowed" == *" $symbol "* ]] || { echo "imports $symbol (only the dynamic linker's dlopen, dlsym, dlclose and exit)"; return; }
    done
    for extra in ${MORE_IMPORTS[$name]:-}; do
        [[ " $imports " == *" $extra "* ]] || { echo "no longer imports $extra: take it off MORE_IMPORTS"; return; }
    done
    readelf -sW "$file" > "$work/symbols" 2> /dev/null || true
    grep -q 'std/src/vulkan/loader.mlx:' "$work/symbols" || echo "imports dlopen, but has no std.vulkan loader"
}

# What is wrong with the compositor's module at FILE: a shared object
# std.library loads has a dynamic section, and nothing else of linking.
module_problem() {
    local file=$1 parts imports
    readelf -hW "$file" > "$work/header" 2> /dev/null || { echo "is unreadable"; return; }
    grep -Eq '^ +Type: +DYN ' "$work/header" || { echo "is not a shared object"; return; }
    parts=$(dynamic_parts "$file")
    [[ "$parts" == "DYNAMIC" ]] || { echo "links more than itself: $parts"; return; }
    imports=$(imports_of "$file")
    [[ -z "$imports" ]] || echo "imports $imports"
}

# The negative controls: a program calling a C function, for brixOS and
# for Linux, and a static one; shared objects with the C library and with
# a C function, and one without.
cat > "$work/probe.mlx" <<'EOF'
extern("c") fn getpid() -> i32
pub fn main() -> u8 {
    if getpid() < 0 { return 1 }
    return 13
}
EOF
cat > "$work/static.mlx" <<'EOF'
pub fn main() -> u8 { return 13 }
EOF
"$compiler" --quiet --target=x86_64-brixos "$work/probe.mlx" -o "$work/probe-brixos"
"$compiler" --quiet "$work/probe.mlx" -o "$work/probe-linux"
"$compiler" --quiet "$work/static.mlx" -o "$work/static-linux"
control=$(brixos_problem probe "$work/probe-brixos")
[[ "$control" == *"dynamically linked"*INTERP*NEEDED* ]] || { echo "FAIL the negative control: a brixOS program calling a C function was not found dynamic ($control)"; exit 1; }
echo "ok   the negative control: a brixOS program calling a C function is found: $control"
control=$(linux_problem probe "$work/probe-linux" no)
[[ "$control" == *"uses no GPU"* ]] || { echo "FAIL the negative control: a Linux program calling a C function, not on the list, was not found ($control)"; exit 1; }
echo "ok   the negative control: a Linux program calling a C function, not on the list, is found: $control"
control=$(linux_problem probe "$work/probe-linux" yes)
[[ "$control" == *"imports getpid"* ]] || { echo "FAIL the negative control: a listed program importing getpid was not found ($control)"; exit 1; }
echo "ok   the negative control: a listed program importing more than dlopen is found: $control"
control=$(linux_problem probe "$work/static-linux" yes)
[[ "$control" == *"static"* ]] || { echo "FAIL the negative control: a static program on the list was not found ($control)"; exit 1; }
echo "ok   the negative control: a static program on the list is found: $control"
cat > "$work/module.mlx" <<'EOF'
export fn mlx_probe_module() -> i32 { return 13 }
EOF
cat > "$work/module-import.mlx" <<'EOF'
extern("c") fn getpid() -> i32
export fn mlx_probe_module() -> i32 { return getpid() }
EOF
"$compiler" --quiet --shared "$work/module.mlx" -o "$work/module-libc.so"
"$compiler" --quiet --shared --no-libc "$work/module-import.mlx" -o "$work/module-import.so"
"$compiler" --quiet --shared --no-libc "$work/module.mlx" -o "$work/module.so"
control=$(module_problem "$work/module-libc.so")
[[ "$control" == *"NEEDED libc.so.6"* ]] || { echo "FAIL the negative control: a module built without --no-libc was not found ($control)"; exit 1; }
echo "ok   the negative control: a module built without --no-libc is found: $control"
control=$(module_problem "$work/module-import.so")
[[ "$control" == *"imports getpid"* ]] || { echo "FAIL the negative control: a module calling a C function was not found ($control)"; exit 1; }
echo "ok   the negative control: a module calling a C function is found: $control"
control=$(module_problem "$work/module.so")
[[ -z "$control" ]] || { echo "FAIL the negative control: a module of Mlx alone was refused ($control)"; exit 1; }

# build.mlx's steps: name, kind, output (the list goes to stderr).
./mlx build --list > "$work/steps" 2>&1
declare -A kind_of output_of
while read -r step kind output _; do
    kind_of[$step]=$kind
    output_of[$step]=$output
done < <(awk '/^steps:/ { inside = 1; next } inside && NF >= 3 { print $1, $2, $3 }' "$work/steps")
# (A shared object's kind is two words.)
mapfile -t module_steps < <(awk '/^steps:/ { inside = 1; next } inside && $2 == "shared" && $3 == "object" { print $1 " " $4 }' "$work/steps")
(( ${#module_steps[@]} >= 2 )) || { echo "FAIL build.mlx lists only ${#module_steps[@]} shared objects (the compositor's modules)" >&2; exit 1; }
mapfile -t brix_steps < <(awk '/^steps:/ { inside = 1; next } inside && $2 == "program" && $1 ~ /^brix\// && $1 != "brix/kernel" { print $1 }' "$work/steps")
(( ${#brix_steps[@]} > 20 )) || { echo "FAIL build.mlx lists only ${#brix_steps[@]} brixOS programs" >&2; exit 1; }
# The groups' steps, in the order they would be built.
./mlx build --dry-run --force "${LINUX_GROUPS[@]}" > "$work/linux-steps" 2>&1
mapfile -t linux_steps < <(sed -n 's/^\[[0-9]*\/[0-9]*\] //p' "$work/linux-steps")
(( ${#linux_steps[@]} > 50 )) || { echo "FAIL the groups ${LINUX_GROUPS[*]} hold only ${#linux_steps[@]} steps" >&2; exit 1; }
# The other program steps (not brixOS's, not the groups', not left out).
left_out() {
    local name=$1 key
    for key in "${!LEFT_OUT[@]}"; do
        # shellcheck disable=SC2053
        [[ "$name" == $key ]] && return 0
    done
    return 1
}
declare -A in_groups=()
for step in "${linux_steps[@]}"; do in_groups[$step]=1; done
other_steps=()
while read -r step; do
    [[ -n "${in_groups[$step]:-}" ]] && continue
    left_out "$step" && continue
    other_steps+=("$step")
done < <(awk '/^steps:/ { inside = 1; next } inside && $2 == "program" && $1 !~ /^brix\// { print $1 }' "$work/steps")
(( ${#other_steps[@]} > 5 )) || { echo "FAIL build.mlx has only ${#other_steps[@]} program steps outside the groups" >&2; exit 1; }

# (mlx build takes at most 64 names at a time.)
build() {
    ./mlx build "$@" >> "$work/build.log" 2>&1 || { cat "$work/build.log"; echo "FAIL the programs do not build"; exit 1; }
}
for (( at = 0; at < ${#brix_steps[@]}; at += 60 )); do
    build "${brix_steps[@]:at:60}"
done
build brix-coreutils "${LINUX_GROUPS[@]}" "${module_steps[@]%% *}"
for (( at = 0; at < ${#other_steps[@]}; at += 60 )); do
    build "${other_steps[@]:at:60}"
done

# brixOS.
checked=0
before=$failures
for step in "${brix_steps[@]}"; do
    name=${step#brix/}
    file=mlx-out/bin/brix/$name
    [[ -f "$file" ]] || { fail "$step: no $file"; continue; }
    checked=$((checked + 1))
    problem=$(brixos_problem "$name" "$file")
    if [[ -n "$problem" ]]; then
        fail "$step $problem"
    elif [[ -n "${EXPECTED_DYNAMIC_BRIX[$name]:-}" ]]; then
        echo "note $step is still dynamic: ${EXPECTED_DYNAMIC_BRIX[$name]}"
    fi
done
for file in mlx-out/bin/brix/coreutils/*; do
    [[ -f "$file" ]] || continue
    checked=$((checked + 1))
    problem=$(brixos_problem "coreutils/${file##*/}" "$file")
    [[ -z "$problem" ]] || fail "brix-coreutils ${file##*/} $problem"
done
(( failures > before )) || echo "ok   $checked brixOS programs are static: no interpreter, no dynamic section, no library"

# Linux.
checked=0
gpu=0
before=$failures
declare -A seen=()
for step in "${linux_steps[@]}" "${other_steps[@]}"; do
    [[ "${kind_of[$step]:-}" == program ]] || continue
    file=${output_of[$step]}
    [[ "$file" == mlx-out/bin/* ]] || continue
    [[ -f "$file" ]] || { fail "$step: no $file"; continue; }
    seen[$step]=1
    checked=$((checked + 1))
    listed=no
    if [[ -n "${GPU_PROGRAMS[$step]:-}" ]]; then listed=yes; gpu=$((gpu + 1)); fi
    problem=$(linux_problem "$step" "$file" "$listed")
    [[ -z "$problem" ]] || fail "$step $problem"
done
for name in "${!GPU_PROGRAMS[@]}"; do
    [[ -n "${seen[$name]:-}" ]] || fail "$name is on GPU_PROGRAMS but no program of the groups ${LINUX_GROUPS[*]}"
done
(( failures > before )) || echo "ok   $checked Linux programs (the groups' and ${#other_steps[@]} other steps; left out: ${!LEFT_OUT[*]}): $((checked - gpu)) static, $gpu that use the GPU dynamic for Mesa alone (the system's loader, libc.so.6, dlopen, dlsym, dlclose and exit)"

# The compositor's modules.
before=$failures
for entry in "${module_steps[@]}"; do
    step=${entry%% *}
    file=${entry#* }
    [[ -f "$file" ]] || { fail "$step: no $file"; continue; }
    problem=$(module_problem "$file")
    [[ -z "$problem" ]] || fail "$step $problem"
done
(( failures > before )) || echo "ok   ${#module_steps[@]} shared objects (the compositor's modules): no interpreter, no library, nothing imported"

# The compiler.
problem=$(linux_problem mlx4 "$compiler" no)
if [[ -n "$problem" ]]; then fail "the compiler $compiler $problem"; else echo "ok   the compiler ($compiler) is static"; fi

# std's modules in a program.
before=$failures
for probe in "${STD_PROBES[@]}"; do
    name=$(basename "$probe" .mlx)
    "$compiler" --quiet --target=x86_64-brixos "$probe" -o "$work/$name-brixos" || { fail "$probe does not build for brixOS"; continue; }
    "$compiler" --quiet "$probe" -o "$work/$name-linux" || { fail "$probe does not build"; continue; }
    problem=$(brixos_problem "$name" "$work/$name-brixos")
    [[ -z "$problem" ]] || fail "$probe (brixOS) $problem"
    problem=$(linux_problem "$name" "$work/$name-linux" no)
    [[ -z "$problem" ]] || fail "$probe (Linux) $problem"
done
(( failures > before )) || echo "ok   ${#STD_PROBES[@]} programs of std's modules (std.unicode's tests), for brixOS and Linux: static"

if (( failures > 0 )); then
    echo "$failures failure(s)"
    exit 1
fi
