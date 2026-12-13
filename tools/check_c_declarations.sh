#!/usr/bin/env bash
# Where our Mlx code declares C functions (CLAUDE.md, "Native first"; the
# programs' side is tools/check_program_linking.sh): nowhere in std/,
# projects/, tools/, examples/ and tests/ but in the files of ALLOWED,
# each with the reason beside it. A declaration is an `extern` function
# or variable with the C ABI: `extern("c")`, or `extern` with no ABI
# (spec/01-abi/foreign-abi.xml). `extern("syscall")` (the kernel's
# calls) and `extern struct` / `extern union` (a C layout) declare none.
# compiler/ (the C toolchain, mlxlibc and mlxlibcpp) and projects/webkit
# (the one exception, which uses C and C++) are not looked at.
#
# A file on ALLOWED that declares no C function any more fails: take it
# off the list. Before it looks at the repository, the check shows that
# it would see what it looks for (its negative controls): in a probe
# tree, `extern("c") fn`, `pub extern fn` and `extern pub var` are found, and
# `extern("syscall") fn`, `extern struct` and a comment are not.
#
#   tools/check_c_declarations.sh
set -euo pipefail
repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

ROOTS=(std projects tools examples tests)
# Files (a path) or trees (a path ending in /) that may declare C
# functions, and why.
declare -A ALLOWED=(
    [std/src/vulkan/system.mlx]="Linux: glibc's dlopen, dlsym and dlclose for the system's Vulkan drivers (Mesa), the one exception; only programs that use the GPU link it, brixOS has none (system.brixos.mlx)"
    [std/src/android.mlx]="Android: the NDK's ANativeActivity and ANativeWindow, a foreign platform's only interface"
    [std/src/unicode/calendar.mlx]="libmlxunicode, the ICU library for C programs: getenv, readlink, clock_gettime (the owner decides how it goes on)"
    [std/src/unicode/format/number/decimalformat.mlx]="libmlxunicode, the ICU library for C programs: strtod (the owner decides how it goes on)"
    [std/src/unicode/locale/defaults.mlx]="libmlxunicode, the ICU library for C programs: getenv (the owner decides how it goes on)"
    [std/src/unicode/locale/resources.mlx]="libmlxunicode, the ICU library for C programs: getenv, open, read, close (the owner decides how it goes on)"
    [std/src/unicode/memory.mlx]="libmlxunicode, the ICU library for C programs: the C program's calloc, realloc and free (the owner decides how it goes on)"
    [projects/desktop/capture/obs.mlx]="mlx-capture.so, a plugin OBS Studio (a C program) loads: OBS's own API"
    [projects/cts/port/driver.mlx]="the Vulkan conformance suite's port (Khronos' C++, a measuring tool of the host, projects/cts/README.md)"
    [projects/cts/port/api/MlxCtsDriver.mlx]="the conformance suite's port: the C header of our driver library for its C++"
    [projects/lattice/]="WebKit translated into Mlx (projects/webkit/LATTICE.md): mlx-cc --emit-mlx's output of WebKit's and ANGLE's C++, the WebKit exception"
    [tools/codemap/tests/cpp/api.mlx]="mlx-codemap's check across Mlx and C++: the header of an Mlx export to C"
    [tests/247_foreign_c_runtime.mlx]="the language's extern(\"c\") itself (spec/01-abi/foreign-abi.xml)"
    [tests/271_shared_object_runtime.mlx]="the language's --shared objects, loaded by the system's dlopen"
    [tests/512_zero_data_runtime.mlx]="a linked program's zero data (with a C call, so it is linked)"
    [tests/aarch64/shared_library.mlx]="aarch64's calls into a C library"
    [tests/support/brixos_linked_exit/main.mlx]="a brixOS program linked against C, refused by the kernel's loader"
    [tests/support/plugin_library.mlx]="--plugin: a library a C program loads"
)

# Every C declaration under the directories given: "path:line:text".
c_declarations() {
    grep -rnE --include='*.mlx' '^[[:space:]]*((pub|export|inline|noinline)[[:space:]]+)*extern[[:space:]]*(\([[:space:]]*"[^"]*"[[:space:]]*\))?[[:space:]]+((pub|export|inline|noinline)[[:space:]]+)*(fn|var|const)[[:space:]]' "$@" > "$work/found" 2> /dev/null || true
    grep -vE '^[^:]+:[0-9]+:[[:space:]]*((pub|export|inline|noinline)[[:space:]]+)*extern[[:space:]]*\([[:space:]]*"syscall"[[:space:]]*\)' "$work/found" || true
}

# Whether PATH may declare C functions.
allowed() {
    local path=$1 key
    [[ -n "${ALLOWED[$path]:-}" ]] && return 0
    for key in "${!ALLOWED[@]}"; do
        [[ "$key" == */ && "$path" == "$key"* ]] && return 0
    done
    return 1
}

# The negative controls.
mkdir -p "$work/probe/std/src"
cat > "$work/probe/std/src/a.mlx" <<'EOF'
extern("c") fn getpid() -> i32
EOF
cat > "$work/probe/std/src/b.mlx" <<'EOF'
pub extern fn strlen(text: [*]const u8) -> usize
EOF
cat > "$work/probe/std/src/c.mlx" <<'EOF'
extern pub var environ: usize
EOF
cat > "$work/probe/std/src/d.mlx" <<'EOF'
pub extern("syscall") fn syscall1(number: usize, a1: usize) -> isize {}
const Point = extern struct { x: i32, y: i32 }
// extern("c") fn getpid() -> i32
EOF
(cd "$work/probe" && c_declarations std) > "$work/probe.found"
found=$(cut -d: -f1 "$work/probe.found" | sort -u | tr '\n' ' ')
[[ "$found" == "std/src/a.mlx std/src/b.mlx std/src/c.mlx " ]] || { echo "FAIL the negative control: in the probe tree the check found [${found% }], not std/src/a.mlx, b.mlx and c.mlx alone"; exit 1; }
echo "ok   the negative control: extern(\"c\") fn, pub extern fn and extern pub var are found; extern(\"syscall\"), extern struct and a comment are not"

existing=()
for root in "${ROOTS[@]}"; do [[ -d "$root" ]] && existing+=("$root"); done
c_declarations "${existing[@]}" > "$work/repository.found"
failures=0
declare -A declares=()
while IFS=: read -r path line text; do
    [[ "$path" == projects/webkit/* ]] && continue
    declares[$path]=1
    if ! allowed "$path"; then
        echo "FAIL $path:$line declares a C function:$text"
        failures=$((failures + 1))
    fi
done < "$work/repository.found"
for key in "${!ALLOWED[@]}"; do
    used=no
    for path in "${!declares[@]}"; do
        if [[ "$path" == "$key" || ( "$key" == */ && "$path" == "$key"* ) ]]; then used=yes; break; fi
    done
    if [[ $used == no ]]; then
        echo "FAIL $key is on ALLOWED but declares no C function: take it off"
        failures=$((failures + 1))
    fi
done
if (( failures > 0 )); then
    echo "$failures failure(s)"
    exit 1
fi
echo "ok   ${#declares[@]} files in ${existing[*]} declare C functions, each on ALLOWED with its reason; no other file does (compiler/ and projects/webkit not looked at)"
