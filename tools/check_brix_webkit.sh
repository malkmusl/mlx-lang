#!/usr/bin/env bash
# WebKit's programs on brixOS (projects/webkit/PORT.md, "On brixOS"):
# wtf-runloop and jsc linked for brixOS from the host's objects
# (./mlx build webkit-brix-wtf-runloop webkit-brix-jsc: the image's
# loader /system/programs/libmlxc.so.1 as their interpreter, the
# libraries of mlx-out/lib/brix by soname, the run path $ORIGIN/lib,
# stripped) run in QEMU on mlxlibc's native interface:
#   - wtf-runloop, in the boot image's archive with libmlxunicode.so.1
#     and libm.so.6 beside the loader (the loader's own directory finds
#     them), starts, stops, destroys and fires WTF's generic run loop's
#     timers and prints what projects/webkit/tests/wtf-runloop.expected
#     says, as on the host (tools/check_jsc_mlxlibc.sh);
#   - jsc (185 MB: too large for the boot archive) comes onto a brixfs
#     disk as a gzip tar archive made by our tar with its lib/
#     (libmlxunicode.so.1, libm.so.6: found through $ORIGIN/lib),
#     mlx-unicode's locale data beside it (share/mlx-unicode/cldr.dat,
#     which libmlxunicode.so.1 maps from ../share beside the directory
#     the loader found it in: Intl's formats) and the scripts of
#     projects/webkit/tests/jsc, fetched by wget from an HTTP server on
#     the host and unpacked by tar; each script prints what its
#     .expected says, as on the host, with the JIT on, in an empty
#     environment but JSC_usePollingTraps=true (VMTraps without
#     signals: a signal to one thread is not yet brixOS's);
#   - neither program, mlxlibc nor the tools the check runs there (flux,
#     env, wget, tar, sha256sum, cat) made a call of the Linux layer (the
#     kernel's log names each such call: "linux call: PROGRAM ...").
# QEMU without KVM: loading jsc takes a while.
#
#   tools/check_brix_webkit.sh [--no-build] [compiler]
# BRIX_WEBKIT_SMP selects the QEMU processor count (default 2);
# BRIX_WEBKIT_CPU QEMU's -cpu (default max, with AVX, whose state
# brixOS's kernel keeps by XSAVE: JavaScriptCore uses AVX where CPUID
# says so, and wasm's SIMD only with it; max,-avx,-avx2,-fma,-f16c is one
# without AVX, where wasm.js's SIMD part fails: PORT.md's "On brixOS");
# BRIX_WEBKIT_KEEP=DIR keeps the serial line and each case's output there.
# A case that prints otherwise is reported and the next one runs; the
# check fails at the end (a program that hangs ends it at once).
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
build=1
if [[ "${1:-}" == --no-build ]]; then
    build=0
    shift
fi
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}

if ! command -v qemu-system-x86_64 > /dev/null; then
    echo "skip brixOS: no qemu-system-x86_64"
    exit 0
fi
if ! command -v python3 > /dev/null; then
    echo "skip: no python3 for the host's HTTP server"
    exit 0
fi
if [[ ! -d projects/webkit/upstream/Source ]]; then
    echo "skip: no projects/webkit/upstream (WebKit's steps are left out)"
    exit 0
fi

work=$(mktemp -d)
qemu_pid=
server_pid=
cleanup() {
    exec 3>&- 2> /dev/null || true
    if [[ -n "${BRIX_WEBKIT_KEEP:-}" ]]; then
        mkdir -p "$BRIX_WEBKIT_KEEP"
        cp -f "$work"/serial.txt "$work"/*.out "$work"/*.diff "$BRIX_WEBKIT_KEEP"/ 2> /dev/null || true
    fi
    [[ -n "$qemu_pid" ]] && kill "$qemu_pid" 2> /dev/null || true
    [[ -n "$server_pid" ]] && kill "$server_pid" 2> /dev/null || true
    rm -rf -- "$work"
}
trap cleanup EXIT
fail() { echo "FAIL $1" >&2; [[ -f "${2:-$work/serial.txt}" ]] && cat -v "${2:-$work/serial.txt}" | tail -n 40 >&2; exit 1; }
# A case that printed otherwise: reported now, the check failed at the end.
problems=()
problem() { echo "FAIL $1" >&2; problems+=("$1"); }

if (( build )); then
    ./mlx build brix/libmlxc.so.1 brix/libmlxunicode.so.1 brix/libm.so.6 unicode-cldr-data webkit-brix-wtf-runloop webkit-brix-jsc > "$work/build.log" 2>&1 || { tail -20 "$work/build.log"; fail "./mlx build webkit-brix-wtf-runloop webkit-brix-jsc"; }
    echo "ok   ./mlx build webkit-brix-wtf-runloop webkit-brix-jsc (and the brixOS libraries they need)"
fi
programs=mlx-out/webkit/brix/bin
libraries=mlx-out/lib/brix
cldr=mlx-out/share/mlx-unicode/cldr.dat
for file in "$programs/wtf-runloop" "$programs/jsc" "$libraries/libmlxc.so.1" "$libraries/libmlxunicode.so.1" "$libraries/libm.so.6" "$cldr"; do
    [[ -f "$file" ]] || fail "$file is missing (./mlx build webkit-brix-wtf-runloop webkit-brix-jsc brix-libraries unicode-cldr-data)"
done

# How they are linked: the image's loader, sonames, the run path, no
# symbol table.
for program in wtf-runloop jsc; do
    interpreter=$(readelf -lW "$programs/$program" | sed -n 's/.*Requesting program interpreter: \(.*\)]/\1/p')
    [[ "$interpreter" == /system/programs/libmlxc.so.1 ]] || fail "$program's interpreter is $interpreter"
    needed=$(readelf -dW "$programs/$program" | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p' | tr '\n' ' ')
    [[ "$needed" == "libc.so.6 libmlxunicode.so.1 libm.so.6 " ]] || fail "$program needs $needed"
    runpath=$(readelf -dW "$programs/$program" | sed -n 's/.*(RUNPATH).*\[\(.*\)\]/\1/p')
    [[ "$runpath" == '$ORIGIN/lib' ]] || fail "$program's run path is $runpath"
    readelf -SW "$programs/$program" > "$work/$program.sections"
    ! grep -qE ' \.(symtab|strtab) ' "$work/$program.sections" || fail "$program for brixOS has its symbol table"
done
echo "ok   wtf-runloop and jsc for brixOS: interpreter /system/programs/libmlxc.so.1, libc.so.6 libmlxunicode.so.1 libm.so.6 by soname, run path \$ORIGIN/lib, stripped"

brix=--target=x86_64-brixos
mkdir -p "$work/www" "$work/payload/webkit/lib" "$work/payload/webkit/share/mlx-unicode" "$work/payload/webkit/tests"
"$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$work/kernel"
"$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
"$compiler" --quiet $brix projects/shell/main.mlx -o "$work/flux"
"$compiler" --quiet $brix projects/wget/main.mlx -o "$work/wget"
"$compiler" --quiet $brix projects/tar/main.mlx -o "$work/tar"
"$compiler" --quiet $brix projects/coreutils/cat/main.mlx -o "$work/cat"
"$compiler" --quiet $brix projects/coreutils/env/main.mlx -o "$work/env"
"$compiler" --quiet $brix projects/coreutils/sha256sum/main.mlx -o "$work/sha256sum"
"$compiler" --quiet projects/tar/main.mlx -o "$work/tar-host"
"$compiler" --quiet projects/brix/tools/brixfs/main.mlx -o "$work/brixfs-host"
"$work/brix-image" "$work/kernel" "$work/brix.img" "flux=$work/flux" "wget=$work/wget" "tar=$work/tar" "cat=$work/cat" "env=$work/env" "sha256sum=$work/sha256sum" \
    "libmlxc.so.1=$libraries/libmlxc.so.1" "libmlxunicode.so.1=$libraries/libmlxunicode.so.1" "libm.so.6=$libraries/libm.so.6" \
    "wtf-runloop=$programs/wtf-runloop" > /dev/null
echo "ok   the kernel, flux, wget, tar, cat, env, sha256sum and a boot image with mlxlibc, mlx-unicode, libm and wtf-runloop"

# jsc, its libraries and the scripts as an archive (our tar).
cp "$programs/jsc" "$work/payload/webkit/jsc"
cp "$libraries/libmlxunicode.so.1" "$libraries/libm.so.6" "$work/payload/webkit/lib/"
cp "$cldr" "$work/payload/webkit/share/mlx-unicode/"
cp projects/webkit/tests/jsc/*.js "$work/payload/webkit/tests/"
(cd "$work/payload" && "$work/tar-host" -czf "$work/www/webkit.tar.gz" webkit)
size=$(stat -c %s "$work/www/webkit.tar.gz")
jsc_sum=$(sha256sum "$programs/jsc" | cut -d' ' -f1)
"$work/brixfs-host" create "$work/disk0.img" 768 > /dev/null
echo "ok   jsc, its lib/, mlx-unicode's cldr.dat and the scripts as an archive ($size bytes), a 768 MiB brixfs disk"

port=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')
(cd "$work/www" && exec python3 -m http.server --bind 127.0.0.1 "$port" > "$work/server.txt" 2>&1) &
server_pid=$!
for _ in $(seq 1 50); do
    python3 -c "import socket,sys; s=socket.socket(); s.settimeout(0.2); sys.exit(0 if s.connect_ex(('127.0.0.1',$port))==0 else 1)" && break
    sleep 0.1
done

rm -f "$work/input"
mkfifo "$work/input"
: > "$work/serial.txt"
qemu-system-x86_64 -m 2G -smp "${BRIX_WEBKIT_SMP:-2}" -display none -monitor none -no-reboot -cpu "${BRIX_WEBKIT_CPU:-max}" -serial stdio \
    -kernel "$work/brix.img" -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
    -drive "file=$work/disk0.img,format=raw,if=virtio" < "$work/input" > "$work/serial.txt" 2>&1 &
qemu_pid=$!
exec 3> "$work/input"

# The serial output with the line editor's redraws taken out.
output() { sed 's/\x1b\[K//g' "$work/serial.txt" | tr '\r' '\n'; }
# wait_for PATTERN [COUNT [TENTHS]]: COUNT lines matching PATTERN within
# TENTHS tenths of a second (a minute unless given).
wait_for() {
    local tries=0 want=${2:-1} most=${3:-600}
    while (( $(output | grep -c -- "$1" || true) < want )); do
        (( tries++ < most )) || fail "no \"$1\" (x$want) on the serial line"
        kill -0 "$qemu_pid" 2> /dev/null || fail "QEMU ended"
        sleep 0.1
    done
}
prompts=0
# Runs the command line $2 at the next prompt as the case $1, waiting up
# to $3 tenths of a second: what it printed goes to $work/$1.out (its
# exit status as the last line, empty lines left out).
run() {
    prompts=$((prompts + 1))
    wait_for '^root@brix:[^#]*# $' "$prompts" 1800
    printf '%s\r' "echo @@ $1; $2; echo exit \$?; echo @@ $1 ended" >&3
    wait_for "^@@ $1 ended\$" 1 "${3:-600}"
    output | sed -n "/^@@ $1\$/,/^@@ $1 ended/p" | sed '1d;$d' | grep -v '^$' | grep -v '^root@brix' > "$work/$1.out" || true
}

wait_for '^brixOS: kernel at 0x200000'
wait_for '^brixOS: net0 is 10.0.2.15, gateway 10.0.2.2, name server 10.0.2.3 (DHCP)$'
wait_for '^brixOS: /devices/disk0, 786432 KiB'

run runloop "env -i /system/programs/wtf-runloop" 3000
{ grep -v '^$' projects/webkit/tests/wtf-runloop.expected; echo 'exit 0'; } > "$work/runloop.expected"
if diff "$work/runloop.expected" "$work/runloop.out" > "$work/runloop.diff"; then
    echo "ok   wtf-runloop from the boot archive: WTF's generic run loop's timers started, stopped, destroyed and fired, as on the host"
else
    problem "wtf-runloop on brixOS prints otherwise (< expected, > brixOS): $(head -40 "$work/runloop.diff")"
fi

run fetch "cd /volumes/disk0 && wget http://10.0.2.2:$port/webkit.tar.gz -O webkit.tar.gz && tar -xzf webkit.tar.gz && sha256sum webkit/jsc" 18000
grep -q "^$jsc_sum " "$work/fetch.out" && grep -qx 'exit 0' "$work/fetch.out" || fail "jsc's archive was not fetched and unpacked whole" "$work/fetch.out"
echo "ok   wget fetches jsc's archive onto the brixfs volume, tar unpacks it (jsc's bytes as on the host)"

# The scripts as tools/check_jsc_mlxlibc.sh runs them on the host: in
# projects/webkit/tests/jsc's copy, each with its .expected.
failed=()
ran=()
script() { # NAME SCRIPT [ARGUMENTS]
    local name=$1
    shift
    run "$name" "cd /volumes/disk0/webkit/tests && env -i JSC_usePollingTraps=true ../jsc $*" 6000
    { grep -v '^$' "projects/webkit/tests/jsc/$name.expected"; echo 'exit 0'; } > "$work/$name.expected"
    if diff "$work/$name.expected" "$work/$name.out" > "$work/$name.diff"; then
        ran+=("$name")
    else
        echo "     $name prints otherwise (< host, > brixOS):" >&2
        head -20 "$work/$name.diff" >&2
        failed+=("$name")
    fi
}
script core core.js
script intl intl.js
script numbers-currency numbers.js -- currency
script numbers-percent numbers.js -- percent
script stress stress.js
script sort sort.js
script f64 f64.js
script exceptions exceptions.js
script wasm wasm.js
if (( ${#failed[@]} == 0 )); then
    echo "ok   jsc from a brixfs disk (its libraries through \$ORIGIN/lib): ${#ran[@]} scripts print what they print on the host, the JIT on: ${ran[*]}"
else
    problem "jsc on brixOS: ${#ran[@]} scripts as on the host (${ran[*]}), ${#failed[@]} otherwise: ${failed[*]}"
fi

run log "cat /devices/klog"
grep -q '^brixOS: kernel at 0x200000' "$work/log.out" || fail "the kernel's log was not read" "$work/log.out"
if grep -E '^linux call: (wtf-runloop|jsc|libmlxc\.so\.1|flux|env|wget|tar|sha256sum|cat) ' "$work/log.out" > "$work/linux_calls"; then
    fail "wtf-runloop, jsc, mlxlibc or a tool used the Linux layer: $(sort "$work/linux_calls" | uniq -c | sort -rn | sed -n 1,20p)" "$work/log.out"
fi
echo "ok   neither wtf-runloop, jsc, mlxlibc nor flux, env, wget, tar, sha256sum and cat made a call of the Linux layer"

printf 'sync; exit\r' >&3
(( ${#problems[@]} == 0 )) || { echo "FAIL WebKit's programs on brixOS: ${#problems[@]} cases print otherwise" >&2; exit 1; }
echo "PASS WebKit's wtf-runloop and jsc on brixOS"
