#!/usr/bin/env bash
# Voyager's disk for brixOS (projects/webkit/PORT.md, "On brixOS"): a
# brixfs volume holding Voyager linked for brixOS, for
# tools/brix_voyager_shots.sh and anyone who boots brixOS with it as
# /devices/disk0 (mounted at /volumes/disk0):
#
#   voyager/voyager   mlx-out/webkit/brix/bin/voyager (stripped, ~690 MB)
#   voyager/lib/      the libraries it names by soname, found through its
#                     run path $ORIGIN/lib (mlx-out/lib/brix: libmlxunicode,
#                     libmlxz, libmlxxml2, libmlxsqlite3, libmlxharfbuzz,
#                     libmlxfreetype, libmlxwebport, libmlxpixels,
#                     libmlxvulkan, libvoyager, libm; libc.so.6 is the image's loader,
#                     /system/programs/libmlxc.so.1, itself)
#   voyager/share/mlx-unicode/cldr.dat
#                     mlx-unicode's locale data (20 MB: CLDR's formats of
#                     numbers, dates, times, plurals), which
#                     libmlxunicode.so.1 maps from ../share beside the
#                     directory the loader found it in: without it every
#                     Intl constructor of JavaScriptCore throws
#   profile/          an empty profile directory (voyager --profile)
#   home/             an empty home (HOME: std.fontconfig's cache)
#
# No fonts.conf: std.fontconfig's fallback reads std.platform's FONTS,
# /system/fonts on brixOS, where the image has DejaVu Sans and Sans Mono.
#
# The build's boot image carries Voyager.app whole where WebKit's tree
# is (/system/share/apps/Voyager.app: voyager, lib/ and share/ as here;
# build.mlx's brixImages), and the desktop starts it from there. This
# disk is for an image without it (mlx-out/bin/brix/brix-lean.img, or
# one built without WebKit's tree), whose Voyager.app has only its name
# and icon: a program in neither its bundle nor a PATH directory is
# looked for on the mounted volumes as /volumes/VOLUME/PROGRAM/PROGRAM
# and started by that path (projects/desktop/shared/apps.mlx), so
# voyager/voyager on any volume will do. tools/brix_voyager_shots.sh
# uses it with BRIX_VOYAGER_DISK, or for such an image.
#
# There is no host tool that writes files into a brixfs image (the
# writer is the kernel's), so brixOS writes them, as
# tools/check_brix_selfhost.sh moves its payload in: our tar packs the
# files on the host into a gzip archive, an HTTP server on the host
# serves it, and in QEMU (a boot image of the build's kernel, flux, wget,
# tar and the coreutils) wget fetches it into /temporary and tar unpacks
# it onto the volume; sha256sum in brixOS must then name every file's
# bytes as the host does. (The archive goes to /temporary, which is in
# memory only, and the machine has one processor: the kernel commits a
# volume's changes whenever a processor is idle, and each commit walks
# every block of a file being written, so a file growing on the volume
# while another processor idles is written slower and slower: the
# archive fetched onto the volume with two processors took 17 minutes,
# and unpacking ran at 20 MB a minute by the time voyager was half
# written.) The disk is a sparse 2 GiB file; it is made under a
# temporary name and renamed when brixOS has written it whole and
# synced, and DISK.sums records the files it holds, so a later run knows
# whether it is current (tools/brix_voyager_shots.sh) and this script
# does nothing while it is.
#
#   tools/brix_voyager_disk.sh [--no-build] [--force] [DISK]
#
# DISK defaults to mlx-out/brix/voyager-disk.img. Without --no-build it
# first runs ./mlx build brix brix-libraries unicode-cldr-data
# webkit-brix-voyager.
# BRIX_VOYAGER_DISK_MIB sizes the volume (default 2048). QEMU without
# KVM: the fetch and the unpacking take minutes.
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
build=1
force=0
while [[ $# -gt 0 ]]; do
    case $1 in
        --no-build) build=0; shift ;;
        --force) force=1; shift ;;
        -*) echo "usage: tools/brix_voyager_disk.sh [--no-build] [--force] [DISK]" >&2; exit 2 ;;
        *) break ;;
    esac
done
disk=${1:-mlx-out/brix/voyager-disk.img}
compiler=${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}
megabytes=${BRIX_VOYAGER_DISK_MIB:-2048}

for tool in qemu-system-x86_64 python3; do
    command -v "$tool" > /dev/null || { echo "FAIL no $tool" >&2; exit 1; }
done

if (( build )); then
    ./mlx build brix brix-libraries unicode-cldr-data webkit-brix-voyager
fi
programs=mlx-out/webkit/brix/bin
libraries=mlx-out/lib/brix
brixbin=mlx-out/bin/brix
cldr=mlx-out/share/mlx-unicode/cldr.dat
# What Voyager needs: its NEEDED entries but libc.so.6 (the loader).
sonames=(libmlxunicode.so.1 libmlxz.so.1 libmlxxml2.so.2 libmlxsqlite3.so.0 libmlxharfbuzz.so.0 libmlxfreetype.so.6 libmlxwebport.so libmlxpixels.so libmlxvulkan.so.1 libvoyager.so libm.so.6)
for file in "$programs/voyager" "${sonames[@]/#/$libraries/}" "$cldr" mlx-out/bin/brix-image mlx-out/bin/brixfs "$brixbin/kernel" "$brixbin/flux" "$brixbin/wget" "$brixbin/tar" "$brixbin/coreutils/sha256sum"; do
    [[ -f $file ]] || { echo "FAIL $file is missing (./mlx build brix brix-libraries unicode-cldr-data webkit-brix-voyager)" >&2; exit 1; }
done
needed=$(readelf -dW "$programs/voyager" | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p' | grep -vx libc.so.6 | sort | tr '\n' ' ')
[[ "$needed" == "$(printf '%s\n' "${sonames[@]}" | sort | tr '\n' ' ')" ]] || { echo "FAIL voyager for brixOS needs $needed" >&2; exit 1; }

# The files and their sums, as sha256sum prints them in brixOS (from
# /volumes/disk0).
sums() {
    (cd "$programs" && sha256sum voyager | sed 's|  |  voyager/|')
    for soname in "${sonames[@]}"; do (cd "$libraries" && sha256sum "$soname" | sed 's|  |  voyager/lib/|'); done
    (cd "$(dirname "$cldr")" && sha256sum cldr.dat | sed 's|  |  voyager/share/mlx-unicode/|')
}
mkdir -p "$(dirname "$disk")"
wanted=$(sums)
if (( !force )) && [[ -f $disk && -f $disk.sums ]] && [[ "$(cat "$disk.sums")" == "$wanted" ]]; then
    echo "ok   $disk is current (the voyager and libraries of $disk.sums)"
    exit 0
fi

work=$(mktemp -d)
qemu_pid=
server_pid=
cleanup() {
    exec 3>&- 2> /dev/null || true
    [[ -n "$qemu_pid" ]] && kill "$qemu_pid" 2> /dev/null || true
    [[ -n "$server_pid" ]] && kill "$server_pid" 2> /dev/null || true
    [[ -n "$qemu_pid" ]] && wait "$qemu_pid" 2> /dev/null || true
    rm -f -- "$disk.new"
    rm -rf -- "$work"
}
trap cleanup EXIT
fail() { echo "FAIL $1" >&2; [[ -f "$work/serial.txt" ]] && cat -v "$work/serial.txt" | tail -n 30 >&2; exit 1; }

# The archive (hard links where the scratch directory is on the same
# file system).
mkdir -p "$work/www" "$work/payload/voyager/lib" "$work/payload/voyager/share/mlx-unicode"
"$compiler" --quiet projects/tar/main.mlx -o "$work/tar-host"
ln "$programs/voyager" "$work/payload/voyager/voyager" 2> /dev/null || cp "$programs/voyager" "$work/payload/voyager/voyager"
for soname in "${sonames[@]}"; do
    ln "$libraries/$soname" "$work/payload/voyager/lib/$soname" 2> /dev/null || cp "$libraries/$soname" "$work/payload/voyager/lib/$soname"
done
ln "$cldr" "$work/payload/voyager/share/mlx-unicode/cldr.dat" 2> /dev/null || cp "$cldr" "$work/payload/voyager/share/mlx-unicode/cldr.dat"
(cd "$work/payload" && "$work/tar-host" -czf "$work/www/voyager.tar.gz" voyager)
rm -rf "$work/payload"
size=$(stat -c %s "$work/www/voyager.tar.gz")
echo "ok   voyager, its ${#sonames[@]} libraries and mlx-unicode's cldr.dat as a gzip archive ($size bytes)"

# A boot image of the build's kernel and tools (no services: flux on the
# serial line).
mlx-out/bin/brix-image "$brixbin/kernel" "$work/brix.img" "flux=$brixbin/flux" "wget=$brixbin/wget" "tar=$brixbin/tar" "$brixbin/coreutils/" > /dev/null
rm -f "$disk.new"
mlx-out/bin/brixfs create "$disk.new" "$megabytes" > /dev/null
echo "ok   a boot image with flux, wget, tar and the coreutils, a $megabytes MiB brixfs disk"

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
qemu-system-x86_64 -m 3G -smp 1 -display none -monitor none -no-reboot -cpu max -serial stdio \
    -kernel "$work/brix.img" -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
    -drive "file=$disk.new,format=raw,if=virtio" < "$work/input" > "$work/serial.txt" 2>&1 &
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
    wait_for '^root@brix:[^#]*# $' "$prompts" 1800
    printf '%s\r' "$1" >&3
}
wait_for '^brixOS: net0 is 10.0.2.15, gateway 10.0.2.2, name server 10.0.2.3 (DHCP)$'
wait_for "^brixOS: /devices/disk0, $((megabytes * 1024)) KiB"
started=$SECONDS
type_line "cd /volumes/disk0 && wget http://10.0.2.2:$port/voyager.tar.gz -O /temporary/voyager.tar.gz; echo fetched \$?"
wait_for '^fetched [0-9]*$' 1 36000
output | to_end grep -qx 'fetched 0' && output | to_end grep -qx "wget: /temporary/voyager.tar.gz: $size bytes" || fail "wget did not fetch the archive whole"
echo "ok   wget fetched the archive into /temporary ($(( SECONDS - started )) s)"
started=$SECONDS
type_line 'tar -xzf /temporary/voyager.tar.gz; echo unpacked $?'
wait_for '^unpacked [0-9]*$' 1 36000
output | to_end grep -qx 'unpacked 0' || fail "tar did not unpack the archive"
echo "ok   tar unpacked it onto the volume ($(( SECONDS - started )) s)"
type_line 'rm /temporary/voyager.tar.gz && mkdir -p profile home; echo made $?'
wait_for '^made 0$' 1 36000
type_line "sha256sum voyager/voyager $(printf 'voyager/lib/%s ' "${sonames[@]}")voyager/share/mlx-unicode/cldr.dat; echo summed \$?"
wait_for '^summed [0-9]*$' 1 36000
output | grep -E '^[0-9a-f]{64}  voyager/' > "$work/brix.sums" || true
diff <(echo "$wanted") "$work/brix.sums" > "$work/sums.diff" || fail "brixOS reads other bytes than the host's (< host, > brixOS): $(cat "$work/sums.diff")"
echo "ok   sha256sum in brixOS: every file's bytes as on the host"
started=$SECONDS
type_line 'sync; echo synced'
wait_for '^synced$' 1 36000
echo "ok   synced ($(( SECONDS - started )) s)"
type_line 'exit'
for _ in $(seq 1 300); do kill -0 "$qemu_pid" 2> /dev/null || break; sleep 0.1; done
if kill -0 "$qemu_pid" 2> /dev/null; then kill "$qemu_pid"; fi
wait "$qemu_pid" 2> /dev/null || true
qemu_pid=
mv -f "$disk.new" "$disk"
echo "$wanted" > "$disk.sums"
echo "ok   $disk: $(du -h "$disk" | cut -f1) used of $megabytes MiB, its files in $disk.sums"
echo PASS
