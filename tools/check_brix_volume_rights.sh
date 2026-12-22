#!/usr/bin/env bash
# brixOS: who may do what on a disk's volume. The desktop runs as the
# person who logged in, not as root, and copies files to a disk and back.
# Booted with a freshly formatted disk: uid 1000 copies a file there and
# back; what is somebody else's there it can neither remove, rename nor
# replace, and a link it makes there leads nobody else (root writing a
# log by its name least of all). A system directory somebody put there is
# no system the machine starts from; one `install` makes is, and its disk
# is root's alone to write on.
#
#   tools/check_brix_volume_rights.sh [compiler]
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
if ! command -v qemu-system-x86_64 > /dev/null; then
    echo "skip: no qemu-system-x86_64"
    exit 0
fi
work=$(mktemp -d)
qemu_pid=
cleanup() {
    exec 3>&- 2> /dev/null || true
    [[ -n "$qemu_pid" ]] && kill "$qemu_pid" 2> /dev/null || true
    rm -rf -- "$work"
}
trap cleanup EXIT
fail() { echo "FAIL $1" >&2; [[ -f "$work/serial.txt" ]] && cat -v "$work/serial.txt" | tail -n 40 >&2; exit 1; }

brix=--target=x86_64-brixos
mkdir -p "$work/bin"
"$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$work/kernel"
"$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
"$compiler" --quiet projects/brix/tools/brixfs/main.mlx -o "$work/brixfs"
"$compiler" --quiet $brix projects/shell/main.mlx -o "$work/flux"
"$compiler" --quiet $brix projects/brix/tools/as/main.mlx -o "$work/bin/as"
for program in ls cat cp mv rm ln mkdir chmod chown sync stat echo cmp; do
    [[ -d projects/coreutils/$program ]] || continue
    "$compiler" --quiet $brix "projects/coreutils/$program/main.mlx" -o "$work/bin/$program"
done
cat > "$work/bin/rights" <<'SCRIPT'
disk=/volumes/disk0
stat -c "root %a %u:%g" $disk
mkdir /users/brix
chown 1000:1000 /users/brix
as 1000:1000 cp /system/programs/ls $disk/ls; echo "to the disk $?"
as 1000:1000 cp $disk/ls /users/brix/ls; echo "from the disk $?"
stat -c "sizes %s" /system/programs/ls /users/brix/ls
stat -c "owner %u:%g" $disk/ls
echo log > $disk/boot.log
as 1000:1000 rm $disk/boot.log; echo "remove another's $?"
as 1000:1000 mv $disk/boot.log $disk/b; echo "rename another's $?"
as 1000:1000 mv $disk/ls $disk/boot.log; echo "replace another's $?"
as 1000:1000 mv $disk/ls $disk/own; echo "rename its own $?"
as 1000:1000 rm $disk/own; echo "remove its own $?"
echo secret > /users/root/file
as 1000:1000 ln -s /users/root/file $disk/later.log
echo written > $disk/later.log
echo "led to: $(cat /users/root/file)"
as 1000:1000 ln -s /users/brix/ls $disk/mine
as 1000:1000 cp $disk/mine /users/brix/again; echo "its own link $?"
as 1000:1000 mkdir $disk/system $disk/system/programs $disk/users $disk/temporary
as 1000:1000 cp /system/programs/flux $disk/system/programs/flux
install; echo "install over it $?"
sync
SCRIPT
"$work/brix-image" "$work/kernel" "$work/brix.img" "flux=$work/flux" "install=projects/brix/tools/install.sh" "$work/bin/"
"$work/brixfs" create "$work/disk.img" 24 > /dev/null
echo "ok   the kernel, a boot image and a formatted disk"

output() { sed 's/\x1b\[K//g' "$work/serial.txt" | tr '\r' '\n'; }
wait_for() {
    local tries=0 want=${2:-1}
    while (( $(output | grep -c -- "$1" || true) < want )); do
        (( tries++ < 300 )) || fail "no \"$1\" on the serial line"
        kill -0 "$qemu_pid" 2> /dev/null || fail "QEMU ended"
        sleep 0.1
    done
}
boot() {
    rm -f "$work/input"
    mkfifo "$work/input"
    : > "$work/serial.txt"
    qemu-system-x86_64 -m 256M -display none -monitor none -no-reboot -cpu max -serial stdio \
        -kernel "$work/brix.img" -drive "file=$work/disk.img,format=raw,if=virtio" \
        < "$work/input" > "$work/serial.txt" 2>&1 &
    qemu_pid=$!
    exec 3> "$work/input"
    wait_for '^root@brix:[^#]*# $'
    printf '%s\r' "$1" >&3
}
stop() {
    exec 3>&-
    kill "$qemu_pid" 2> /dev/null || true
    wait "$qemu_pid" 2> /dev/null || true
    qemu_pid=
}

boot 'flux /system/programs/rights; echo script-done'
wait_for '^script-done$'
wait_for '^root 1777 0:0$'
wait_for '^to the disk 0$'
wait_for '^from the disk 0$'
[[ $(output | grep '^sizes ' | sort -u | wc -l) == 1 ]] || fail "the copy is not as long as the file"
wait_for '^owner 1000:1000$'
echo "ok   uid 1000 copies a file to the disk and back"
wait_for "^remove another's 1$"
wait_for "^rename another's 1$"
wait_for "^replace another's 1$"
wait_for '^rename its own 0$'
wait_for '^remove its own 0$'
echo "ok   what is another's there stays; its own it renames and removes"
wait_for '^led to: secret$'
wait_for '^its own link 0$'
echo "ok   a link somebody made there leads only them"
wait_for '^install over it 1$'
stop

boot 'rm -r /volumes/disk0/system /volumes/disk0/users /volumes/disk0/temporary; stat -c "again %a" /volumes/disk0; install; stat -c "then %a" /volumes/disk0; echo installed'
wait_for "^brixOS: the system on /volumes/disk0 is not root's alone: not started$"
wait_for '^installed$'
wait_for '^again 1777$'
wait_for '^then 755$'
stop
boot 'as 1000:1000 cp /system/programs/ls /volumes/disk0/x; echo "to the system disk $?"'
wait_for '^brixOS: / from /volumes/disk0 (the boot archive at /volumes/boot)$'
wait_for '^to the system disk 1$'
stop
echo "ok   the machine starts from root's own system alone, and its disk is root's to write on"
echo PASS
