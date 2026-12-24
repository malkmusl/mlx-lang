#!/usr/bin/env bash
# brixOS building brixOS: `mlx build` (std.build's runner, compiled and
# run by mlx4 in brixOS) builds the brix group there, the kernel, the
# tools, the coreutils and the boot image among them, from the part of the
# repository the group needs (build.mlx and the modules it imports,
# compiler/selfhost, the assembler, std, projects/brix and the programs
# in the image; WebKit's steps are left out without its tree, the
# conformance suite's without its sources), fetched as a gzip tar archive
# made by our tar on the host. The boot image built in brixOS is byte for
# byte the one the host builds from the same files, and so are the live
# ISO images it makes of them (brixos.iso, brixos-lean.iso: brix-image
# --iso, std's file calls only). QEMU without KVM: minutes.
#
# What the boot image takes from the system that builds it, its fonts and
# its keymaps (build.mlx: brixFont, brixKeymapEntry), the check gives the
# system from the host's build: the host's fonts, and the keymaps the
# host's build compiled from the host's XKB data. brixOS has no XKB data,
# so brix-keymap and the keymap steps do not run there (124 steps against
# the host's 134 today): the keymaps in the image built in brixOS are the
# host's, copied, and that they are the same is not something brixOS
# built.
#
#   tools/check_brix_build.sh [compiler]
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
if ! command -v qemu-system-x86_64 > /dev/null; then
    echo "skip: no qemu-system-x86_64"
    exit 0
fi
if ! command -v python3 > /dev/null; then
    echo "skip: no python3 for the host's HTTP server"
    exit 0
fi
work=$(mktemp -d)
qemu_pid=
server_pid=
cleanup() {
    exec 3>&- 2> /dev/null || true
    [[ -n "$qemu_pid" ]] && kill "$qemu_pid" 2> /dev/null || true
    [[ -n "$server_pid" ]] && kill "$server_pid" 2> /dev/null || true
    rm -rf -- "$work"
}
trap cleanup EXIT
fail() { echo "FAIL $1" >&2; [[ -f "$work/serial.txt" ]] && cat -v "$work/serial.txt" | tail -n 40 >&2; exit 1; }

brix=--target=x86_64-brixos
mkdir -p "$work/bin" "$work/www"
"$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$work/kernel"
"$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
"$compiler" --quiet $brix projects/shell/main.mlx -o "$work/flux"
"$compiler" --quiet $brix projects/wget/main.mlx -o "$work/wget"
"$compiler" --quiet $brix projects/tar/main.mlx -o "$work/tar"
"$compiler" --quiet $brix projects/brix/tools/brixfs/main.mlx -o "$work/brixfs"
"$compiler" --quiet $brix compiler/selfhost/main.mlx -o "$work/mlx4"
"$compiler" --quiet projects/tar/main.mlx -o "$work/tar-host"
"$compiler" --quiet projects/brix/tools/brixfs/main.mlx -o "$work/brixfs-host"
for program in cat wc ls sha256sum; do
    "$compiler" --quiet $brix "projects/coreutils/$program/main.mlx" -o "$work/bin/$program"
done
echo "ok   the kernel, wget, tar, brixfs and mlx4 for brixOS build"

# What the brix group needs of the repository, as an archive (our tar),
# and the same files built on the host for comparison.
parts=(VERSION mlx-out/version.mlx compiler/selfhost compiler/cc/asm.mlx compiler/cc/base.mlx std/src std/bootstrap
    projects/brix projects/shell projects/coreutils projects/wget projects/ping projects/tar projects/console projects/init projects/desktop/splash projects/desktop/shared projects/desktop/compositor projects/desktop/terminal projects/desktop/launcher projects/desktop/dock projects/desktop/topbar projects/desktop/ipc projects/desktop/audio projects/desktop/login projects/desktop/greeter projects/desktop/lock projects/desktop/files projects/desktop/settings projects/filemanager-shared projects/desktop/apps tools/build-number/main.mlx)
# build.mlx and the modules it imports by path, and those these import
# (WebKit's and the conformance suite's build files, the build number's
# module): build.mlx compiles with all of them or not at all, also where
# their steps are left out. They are read from the files themselves, so
# that a module build.mlx comes to import is in the archive, and nothing
# beside them of the directories they lie in.
modules=(build.mlx)
for (( i = 0; i < ${#modules[@]}; i++ )); do
    while IFS= read -r path; do
        path=$(realpath -m --relative-to=. "$(dirname "${modules[i]}")/$path")
        [[ -f $path ]] || fail "${modules[i]} imports $path, which is not there"
        [[ " ${modules[*]} " == *" $path "* ]] || modules+=("$path")
    done < <(sed -n 's/.*@import("\(\.\.\{0,1\}\/[^"]*\)").*/\1/p' "${modules[i]}")
done
parts+=("${modules[@]}")
# The task manager, the text editor, the painting program and Observatory
# (with the code map and the language server's checks it is built of),
# mlxlibc for brixOS (its own files, not the C API shims' directories)
# and the single-byte charsets its iconv reads.
parts+=(projects/desktop/pulsar projects/desktop/comet projects/desktop/installer projects/nebula tools/codemap tools/mlx-lsp std/registry/unicode/charsetgenerate.mlx std/registry/unicode/charsets)
for file in projects/observatory/*.mlx compiler/libc/*.mlx; do parts+=("$file"); done
# The card's check (projects/brix/tools/gpucheck) runs this test's
# comparisons of the compute kernels on the card itself, and draws with
# the shaders of the driver's scenes: a file each.
parts+=(tests/497_gcn_compiler_runtime.mlx tests/support/spirv/scene_shaders.mlx)
"$work/tar-host" -czf "$work/www/mlx.tar.gz" "${parts[@]}"
members=$("$work/tar-host" -tzf "$work/www/mlx.tar.gz" | wc -l)
size=$(stat -c %s "$work/www/mlx.tar.gz")
mkdir -p "$work/host"
"$work/tar-host" -xzf "$work/www/mlx.tar.gz" -C "$work/host"
(cd "$work/host" && MLX_BUILD_CACHE=off "$OLDPWD/$compiler" build brix -j 4 > "$work/host-build.txt" 2>&1) || { cat "$work/host-build.txt" >&2; fail "the host cannot build the brix group from the archive's files"; }
grep -q "WebKit's steps are left out" "$work/host-build.txt" || fail "the host's build did not leave WebKit out"
image_sum=$(sha256sum "$work/host/mlx-out/bin/brix/brix.img" | cut -d' ' -f1)
iso_sum=$(sha256sum "$work/host/mlx-out/bin/brix/brixos.iso" | cut -d' ' -f1)
lean_iso_sum=$(sha256sum "$work/host/mlx-out/bin/brix/brixos-lean.iso" | cut -d' ' -f1)
kernel_sum=$(sha256sum "$work/host/mlx-out/bin/brix/kernel" | cut -d' ' -f1)
steps=$(grep -o '[0-9]* built' "$work/host-build.txt" | tail -n 1)
# (1 GiB: the sources, and what the group makes of them, the boot
# images, the EFI applications and the ISO images among it.)
"$work/brixfs-host" create "$work/disk0.img" 1024 > /dev/null
echo "ok   the archive ($members members, $size bytes) builds the brix group on the host ($steps); a 1024 MiB brixfs disk"

# The system that builds: a boot image with the programs above and with
# what the host's build of the image took from the host itself. brixOS's
# build takes the same from the system it runs on (build.mlx: brixFont,
# brixKeymapEntry), so the system has them: the font mlx-console draws
# with, and every keymap the host's build compiled from its XKB data (us
# and the layouts beside it; none where the host has no XKB data).
system=()
for name in DejaVuSansMono.ttf DejaVuSans.ttf; do
    if [[ -f /usr/share/fonts/truetype/dejavu/$name ]]; then system+=("fonts/$name=/usr/share/fonts/truetype/dejavu/$name"); fi
done
keymaps=0
for keymap in "$work"/host/mlx-out/bin/brix/keymap/*.xkb; do
    [[ -f $keymap ]] || continue
    system+=("settings/keyboard/${keymap##*/}=$keymap")
    keymaps=$((keymaps + 1))
done
"$work/brix-image" "$work/kernel" "$work/brix.img" "flux=$work/flux" "wget=$work/wget" "tar=$work/tar" "brixfs=$work/brixfs" "mlx4=$work/mlx4" "${system[@]}" "$work/bin/"
echo "ok   a boot image to build in: those programs, and the font and the $keymaps keymaps the host's build took from the host"

port=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')
(cd "$work/www" && exec python3 -m http.server --bind 127.0.0.1 "$port" > "$work/server.txt" 2>&1) &
server_pid=$!
for i in $(seq 1 50); do
    python3 -c "import socket,sys; s=socket.socket(); s.settimeout(0.2); sys.exit(0 if s.connect_ex(('127.0.0.1',$port))==0 else 1)" && break
    sleep 0.1
done

rm -f "$work/input"
mkfifo "$work/input"
: > "$work/serial.txt"
qemu-system-x86_64 -m 2G -smp 2 -display none -monitor none -no-reboot -cpu max -serial stdio \
    -kernel "$work/brix.img" -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
    -drive "file=$work/disk0.img,format=raw,if=virtio" < "$work/input" > "$work/serial.txt" 2>&1 &
qemu_pid=$!
exec 3> "$work/input"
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
type_line() {
    prompts=$((prompts + 1))
    wait_for '^root@brix:[^#]*# $' "$prompts"
    printf '%s\r' "$1" >&3
}
wait_for '^brixOS: net0 is 10.0.2.15, gateway 10.0.2.2, name server 10.0.2.3 (DHCP)$'
wait_for '^brixOS: /devices/disk0, 1048576 KiB'
type_line "cd /volumes/disk0 && wget http://10.0.2.2:$port/mlx.tar.gz -O mlx.tar.gz"
wait_for "^wget: mlx.tar.gz: $size bytes$" 1 1800
type_line 'tar -xzf mlx.tar.gz; echo tar $?'
wait_for '^tar 0$' 1 3000
echo "ok   the archive fetched and unpacked in brixOS"
# (Two jobs where they fit: the runner has the memory figures from
# system_info there, and build.mlx says what the big units take.)
type_line 'mlx4 build brix -j 2; echo build $?'
wait_for '^build 0$' 1 36000
wait_for "^mlx build: WebKit's steps are left out" 0 || true
grep -q "WebKit's steps are left out" <(output) || fail "the build in brixOS did not say WebKit is left out"
built=$(output | grep -o 'mlx build: [0-9]* built[^)]*)' | tail -n 1)
type_line 'sha256sum mlx-out/bin/brix/kernel mlx-out/bin/brix/brix.img mlx-out/bin/brix/brixos.iso mlx-out/bin/brix/brixos-lean.iso; echo summed'
wait_for '^summed$'
their_kernel=$(output | sed -n 's|^\([0-9a-f]\{64\}\)  mlx-out/bin/brix/kernel$|\1|p' | tail -n 1)
their_image=$(output | sed -n 's|^\([0-9a-f]\{64\}\)  mlx-out/bin/brix/brix.img$|\1|p' | tail -n 1)
their_iso=$(output | sed -n 's|^\([0-9a-f]\{64\}\)  mlx-out/bin/brix/brixos.iso$|\1|p' | tail -n 1)
their_lean_iso=$(output | sed -n 's|^\([0-9a-f]\{64\}\)  mlx-out/bin/brix/brixos-lean.iso$|\1|p' | tail -n 1)
[[ $their_kernel == "$kernel_sum" ]] || fail "the kernel brixOS builds is not the host's (sha256 ${their_kernel:-none} there, $kernel_sum here)"
[[ $their_image == "$image_sum" ]] || fail "the boot image brixOS builds is not the host's, with the same kernel in it (sha256 ${their_image:-none} there, $image_sum here): what the image takes from the system it is built on (build.mlx: the fonts, the keymaps) is not what the host's build took from the host"
[[ $their_iso == "$iso_sum" && $their_lean_iso == "$lean_iso_sum" ]] || fail "the ISO images brixOS makes are not the host's (sha256 ${their_iso:-none} and ${their_lean_iso:-none} there, $iso_sum and $lean_iso_sum here) of the same boot image"
type_line 'sync; echo synced'
wait_for '^synced$'
echo "ok   mlx build runs in brixOS ($built): the kernel, the boot image and the ISO images it makes are byte for byte the host's"
echo PASS
