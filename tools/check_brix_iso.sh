#!/usr/bin/env bash
# brixOS's live medium (brix-image --iso, projects/brix/image/iso.mlx): an
# ISO image of an EFI application, the EFI system partition a FAT image in
# it, that a UEFI firmware boots as a CD (El Torito) and, written to a
# stick or a disk as it is, from its GPT. Two images: a small one (FAT16,
# the El Torito sector count the FAT image's sectors) and one past 128 MiB
# (FAT32, the count 0: "to the end of the medium"), as brixos-lean.iso and
# brixos.iso are.
#
#   1. Read back by brix-image --iso-check (the MBR, both GPTs, the ISO's
#      descriptors, catalog and tree, the FAT, the loader's bytes), and by
#      the readers of others where they are installed: xorriso's El
#      Torito and system area reports, isoinfo, sgdisk -v, sfdisk, fdisk,
#      fsck.fat and mtools on the EFI system partition cut out at the
#      GPT's sectors; BOOTX64.EFI taken out of the FAT and out of the ISO's
#      tree is the application, byte for byte. The same application makes
#      the same image; another one other GUIDs. Damaged images (another
#      application, a GPT entry, a path table or FAT32's root directory
#      beyond the image, no MBR, no El Torito record) --iso-check refuses
#      with its reason, never crashing on what it reads.
#   2. Booted by OVMF in QEMU (q35) three ways, each to the shell, which
#      answers: as a CD on the AHCI controller (-cdrom), as a USB stick
#      (qemu-xhci, usb-storage) and as a disk (virtio, NVMe), the
#      firmware saying which device it started. And each way alone: the
#      small image without its MBR and GPT boots as a CD (El Torito), and
#      without its El Torito boot record as a disk (the GPT's ESP).
#
#   tools/check_brix_iso.sh [compiler]
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }
cd "$(dirname "$0")/.."
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
firmware=""
for candidate in /usr/share/ovmf/OVMF.fd /usr/share/qemu/OVMF.fd /usr/share/OVMF/OVMF.fd /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/OVMF/OVMF_CODE.fd /usr/share/edk2/ovmf/OVMF_CODE.fd /usr/share/edk2/x64/OVMF_CODE.4m.fd; do
    [[ -f $candidate ]] && firmware=$candidate && break
done
if ! command -v qemu-system-x86_64 > /dev/null || [[ -z $firmware ]]; then
    echo "skip: no qemu-system-x86_64 or OVMF"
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
fail() { echo "FAIL $1" >&2; [[ -f $work/serial.txt ]] && sed 's/\x1b\[K//g' "$work/serial.txt" | tr '\r' '\n' | tail -n 30 | cat -v >&2; exit 1; }
has() { command -v "$1" > /dev/null; }

mkdir -p "$work/bin"
"$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$work/kernel"
"$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
"$compiler" --quiet --target=x86_64-brixos projects/shell/main.mlx -o "$work/flux"
"$compiler" --quiet --target=x86_64-brixos projects/coreutils/uname/main.mlx -o "$work/bin/uname"
# The small application: the shell and uname. The large one: 160 MiB
# more in its archive that does not pack (random bytes).
"$work/brix-image" "$work/kernel" "$work/small.efi" "flux=$work/flux" "$work/bin/"
head -c 167772160 /dev/urandom > "$work/filler"
"$work/brix-image" "$work/kernel" "$work/large.efi" "flux=$work/flux" "filler=$work/filler" "$work/bin/"
rm -f "$work/filler"
for name in small large; do
    "$work/brix-image" --iso "$work/$name.efi" "$work/$name.iso" || fail "brix-image --iso made no image of the $name application"
done
echo "ok   the kernel, the small and the large EFI application and their ISO images build ($(stat -c %s "$work/small.iso") and $(stat -c %s "$work/large.iso") bytes)"

# 1. Read back.
for name in small large; do
    "$work/brix-image" --iso-check "$work/$name.iso" "$work/$name.efi" > "$work/$name.check" || fail "brix-image --iso-check finds the $name image wrong"
done
grep -q '^iso-check: FAT16 of ' "$work/small.check" || fail "the small image's EFI system partition is not FAT16"
grep -q '^iso-check: FAT32 of ' "$work/large.check" || fail "the large image's EFI system partition is not FAT32"
grep -q 'sector count 0$' "$work/small.check" && fail "the small image's El Torito count is 0, not its FAT image's sectors"
grep -q 'sector count 0$' "$work/large.check" || fail "the large image's El Torito count is not 0"
# refuses ISO EFI WHAT: brix-image --iso-check says what is wrong with ISO
# (status 1 and its reason), not crashing on what it reads there.
refuses() {
    local status=0
    "$work/brix-image" --iso-check "$1" "$2" > "$work/refusal.txt" 2>&1 || status=$?
    [[ $status == 1 ]] && grep -q '^brix-image: ' "$work/refusal.txt" || fail "brix-image --iso-check does not refuse $3 (status $status): $(head -c 300 "$work/refusal.txt")"
}
# damaged NAME OFFSET BYTES: a copy of NAME's image with BYTES (printf's
# escapes) at OFFSET.
damaged() {
    cp "$work/$1.iso" "$work/damaged.iso"
    printf "$3" | dd of="$work/damaged.iso" bs=1 seek="$2" conv=notrunc status=none
}
refuses "$work/small.iso" "$work/large.efi" "another application than the image's"
damaged small $((1024 + 40)) '\x01'
refuses "$work/damaged.iso" "$work/small.efi" "a GPT entry changed"
damaged small $((16 * 2048 + 140)) '\xff\xff\xff\x7f'
refuses "$work/damaged.iso" "$work/small.efi" "a path table far beyond the image"
damaged large $((1048576 + 44)) '\xf0\xff\xff\x0f'
refuses "$work/damaged.iso" "$work/large.efi" "a FAT32 root directory past the volume's clusters"
rm -f "$work/damaged.iso"
echo "ok   brix-image --iso-check reads both back: $(grep -o 'FAT16 of [0-9]* clusters' "$work/small.check"), El Torito count $(grep -o 'sector count [0-9]*' "$work/small.check" | grep -o '[0-9]*'); $(grep -o 'FAT32 of [0-9]* clusters' "$work/large.check"), count 0; it refuses another application, a changed GPT entry, a path table and a FAT32 root beyond the image, without crashing"

"$work/brix-image" --iso "$work/small.efi" "$work/again.iso"
cmp -s "$work/small.iso" "$work/again.iso" || fail "the same application makes another image"
rm -f "$work/again.iso"
echo "ok   the same application makes the same image, byte for byte"

# The readers of others, where installed: each image's ESP at the GPT's
# sectors, and what each reader says.
for name in small large; do
    iso=$work/$name.iso
    efi=$work/$name.efi
    if has sgdisk; then
        sgdisk -v "$iso" > "$work/sgdisk.txt" 2>&1 || fail "sgdisk -v fails on the $name image: $(cat "$work/sgdisk.txt")"
        grep -q '^No problems found' "$work/sgdisk.txt" || fail "sgdisk -v finds problems in the $name image: $(cat "$work/sgdisk.txt")"
    else
        echo "note no sgdisk: GPT verification by it left out"
    fi
    if has sfdisk; then
        sfdisk -d "$iso" > "$work/$name.sfdisk" 2> /dev/null || fail "sfdisk cannot read the $name image's partitions"
        grep -q '^label: gpt$' "$work/$name.sfdisk" || fail "sfdisk sees no GPT in the $name image"
        grep -q 'start= *64, .*type=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7.*attrs="RequiredPartition GUID:60"' "$work/$name.sfdisk" || fail "sfdisk sees no read-only basic data partition from sector 64 in the $name image"
        line=$(grep 'type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B' "$work/$name.sfdisk" || true)
        [[ -n $line ]] || fail "sfdisk sees no EFI system partition in the $name image"
        start=$(sed 's/.*start= *\([0-9]*\),.*/\1/' <<< "$line")
        size=$(sed 's/.*size= *\([0-9]*\),.*/\1/' <<< "$line")
        dd if="$iso" of="$work/esp.img" bs=512 skip="$start" count="$size" status=none
    else
        echo "note no sfdisk: the ESP is cut out at sector 2048 by the image's layout"
        # (Whole MiB: the first one before it, the tail with the backup
        # GPT after it.)
        dd if="$iso" of="$work/esp.img" bs=1M skip=1 count=$(( $(stat -c %s "$iso") / 1048576 - 2 )) status=none
    fi
    if has fdisk; then
        fdisk -l "$iso" > "$work/fdisk.txt" 2>&1 || fail "fdisk -l fails on the $name image"
        grep -q '^Disklabel type: gpt$' "$work/fdisk.txt" || fail "fdisk sees no GPT in the $name image"
        grep -q 'EFI System$' "$work/fdisk.txt" || fail "fdisk sees no EFI System partition in the $name image"
    fi
    if has xorriso; then
        xorriso -indev "$iso" -report_el_torito plain -report_system_area plain > "$work/xorriso.txt" 2>&1 || fail "xorriso cannot read the $name image"
        count=$(grep -o 'sector count [0-9]*' "$work/$name.check" | grep -o '[0-9]*')
        grep -Eq "^El Torito boot img : +1 +UEFI +y +none +0x0000 +0x00 +$count +512\$" "$work/xorriso.txt" || fail "xorriso sees no UEFI boot image without emulation of count $count at block 512 in the $name image: $(grep 'El Torito' "$work/xorriso.txt")"
        grep -Eq '^El Torito img path : +1 +/BOOT/EFIBOOT.IMG$' "$work/xorriso.txt" || fail "xorriso does not find the $name image's El Torito image as BOOT/EFIBOOT.IMG"
        grep -q '^System area summary: MBR protective-msdos-label cyl-align-off GPT$' "$work/xorriso.txt" || fail "xorriso sees no protective MBR and GPT in the $name image's system area"
        grep -Eq '^GPT partition path : +2 +/BOOT/EFIBOOT.IMG$' "$work/xorriso.txt" || fail "xorriso does not find the $name image's GPT partition 2 as BOOT/EFIBOOT.IMG"
    else
        echo "note no xorriso: El Torito and system area verification by it left out"
    fi
    if has isoinfo; then
        isoinfo -d -i "$iso" > "$work/isoinfo.txt" 2>&1 || fail "isoinfo cannot read the $name image"
        grep -q '^Volume id: BRIXOS$' "$work/isoinfo.txt" || fail "isoinfo sees no volume BRIXOS"
        grep -q '^Volume size is: '"$(( $(stat -c %s "$iso") / 2048 ))"'$' "$work/isoinfo.txt" || fail "isoinfo's volume size is not the $name image's"
        grep -q 'El Torito VD version 1 found' "$work/isoinfo.txt" || fail "isoinfo finds no El Torito boot record"
        grep -q 'Arch 239' "$work/isoinfo.txt" || fail "isoinfo sees no platform EF in the validation entry"
        isoinfo -i "$iso" -x '/EFI/BOOT/BOOTX64.EFI;1' > "$work/out.efi"
        cmp -s "$work/out.efi" "$efi" || fail "isoinfo's EFI/BOOT/BOOTX64.EFI of the $name image is not the application"
        isoinfo -i "$iso" -x '/BOOT/EFIBOOT.IMG;1' > "$work/out.img"
        cmp -s "$work/out.img" "$work/esp.img" || fail "isoinfo's BOOT/EFIBOOT.IMG of the $name image is not its EFI system partition"
        isoinfo -i "$iso" -x '/README.TXT;1' | to_end grep -q 'dd if=brixos.iso' || fail "the $name image's README.TXT does not say how to write it to a stick"
    else
        echo "note no isoinfo: ISO 9660 verification by it left out"
    fi
    if has fsck.fat; then
        fsck.fat -n -v "$work/esp.img" > "$work/fsck.txt" 2>&1 || fail "fsck.fat finds the $name image's EFI system partition wrong: $(cat "$work/fsck.txt")"
        want=$([[ $name == small ]] && echo 16 || echo 32)
        grep -q "2 FATs, $want bit entries" "$work/fsck.txt" || fail "fsck.fat does not see FAT$want in the $name image"
    else
        echo "note no fsck.fat: the FAT verification by it left out"
    fi
    if has mcopy && has mdir; then
        mdir -i "$work/esp.img" :: > "$work/mdir.txt" 2>&1 || fail "mdir cannot read the $name image's EFI system partition"
        grep -q 'Volume in drive : is BRIXOS' "$work/mdir.txt" || fail "mdir sees no label BRIXOS"
        rm -f "$work/out.efi"
        mcopy -n -i "$work/esp.img" ::/EFI/BOOT/BOOTX64.EFI "$work/out.efi" || fail "mcopy cannot take EFI/BOOT/BOOTX64.EFI from the $name image"
        cmp -s "$work/out.efi" "$efi" || fail "mcopy's EFI/BOOT/BOOTX64.EFI of the $name image is not the application"
    else
        echo "note no mtools: the FAT's files are not read by them"
    fi
    rm -f "$work/esp.img" "$work/out.efi" "$work/out.img"
done
if has sfdisk; then
    [[ $(grep '^label-id:' "$work/small.sfdisk") != $(grep '^label-id:' "$work/large.sfdisk") ]] || fail "two applications make images of the same disk GUID"
fi
echo "ok   the readers here agree ($(for tool in sgdisk sfdisk fdisk xorriso isoinfo fsck.fat mcopy; do has $tool && printf '%s ' $tool; done)): GPT and protective MBR, the ESP FAT16 and FAT32, El Torito for UEFI, the ISO's tree, BOOTX64.EFI the application in both; two applications, two disk GUIDs"

# 2. Booted by OVMF. `start NAME DEVICE...`: QEMU with the devices, the
# serial line the shell's; `boots WHAT DEVICE`: the firmware started
# DEVICE ("UEFI QEMU DVD-ROM" ...), the kernel came, the shell answers.
start() {
    rm -f "$work/input"
    mkfifo "$work/input"
    : > "$work/serial.txt"
    qemu-system-x86_64 -machine q35 -m 2G -smp 2 -cpu max -display none -monitor none -no-reboot -serial stdio -net none \
        -bios "$firmware" "$@" < "$work/input" > "$work/serial.txt" 2>&1 &
    qemu_pid=$!
    exec 3> "$work/input"
}
stop() {
    exec 3>&-
    kill "$qemu_pid" 2> /dev/null || true
    wait "$qemu_pid" 2> /dev/null || true
    qemu_pid=
}
output() { sed 's/\x1b\[K//g' "$work/serial.txt" | tr '\r' '\n'; }
# Waits (the firmware takes its time where the processor is emulated: up
# to three minutes) until the output has a line matching $1.
wait_for() {
    local tries=0
    while ! output | to_end grep -aq -- "$1"; do
        (( tries++ < 1800 )) || fail "no \"$1\" on the serial line"
        kill -0 "$qemu_pid" 2> /dev/null || fail "QEMU ended"
        sleep 0.1
    done
}
boots() {
    wait_for "BdsDxe: starting Boot[0-9A-F]* \"$2"
    wait_for '^brixOS: kernel at 0x200000'
    wait_for '^root@brix:[^#]*# $'
    printf 'echo started from the %s; uname -o\r' "$1" >&3
    wait_for "^started from the $1\$"
    wait_for '^brixOS$'
    stop
}
for name in small large; do
    iso=$work/$name.iso
    start -cdrom "$iso"
    boots "$name CD" "UEFI QEMU DVD-ROM"
    start -device qemu-xhci,id=xhci -drive "if=none,id=stick,format=raw,file=$iso,snapshot=on" -device usb-storage,bus=xhci.0,drive=stick
    boots "$name USB stick" "UEFI QEMU QEMU USB HARDDRIVE"
    if [[ $name == small ]]; then
        start -drive "file=$iso,format=raw,if=virtio,snapshot=on"
        boots "$name virtio disk" "UEFI Misc Device"
        what=virtio
    else
        start -drive "id=nvm,file=$iso,format=raw,if=none,snapshot=on" -device nvme,serial=brixnvme,drive=nvm
        boots "$name NVMe disk" "UEFI QEMU NVMe Ctrl brixnvme"
        what=NVMe
    fi
    # brixOS's own block layer reads the GPT too.
    output | to_end grep -aq "^brixOS: /devices/disk0, [0-9]* KiB ($what, partitioned)\$" || fail "brixOS does not see the $name image on $what as a partitioned disk"
    output | to_end grep -aq '^brixOS: /devices/disk0p2, [0-9]* KiB (a partition)$' || fail "brixOS does not see the $name image's EFI system partition"
    echo "ok   OVMF boots the $name image as a CD, as a USB stick and as a $what disk; brixOS's shell answers each time, and sees the disk's two partitions"
done

# Each way alone: without the MBR and the GPTs (the system area and the
# last 33 sectors zeroed) as a CD, without the El Torito boot record as
# a disk.
cp "$work/small.iso" "$work/cd-only.iso"
dd if=/dev/zero of="$work/cd-only.iso" bs=2048 count=16 conv=notrunc status=none
dd if=/dev/zero of="$work/cd-only.iso" bs=512 seek=$(( $(stat -c %s "$work/cd-only.iso") / 512 - 33 )) count=33 conv=notrunc status=none
refuses "$work/cd-only.iso" "$work/small.efi" "an image without its MBR"
start -cdrom "$work/cd-only.iso"
boots "CD by El Torito alone" "UEFI QEMU DVD-ROM"
cp "$work/small.iso" "$work/disk-only.iso"
dd if=/dev/zero of="$work/disk-only.iso" bs=2048 seek=17 count=1 conv=notrunc status=none
refuses "$work/disk-only.iso" "$work/small.efi" "an image without its El Torito boot record"
start -drive "file=$work/disk-only.iso,format=raw,if=virtio,snapshot=on"
boots "disk by the GPT alone" "UEFI Misc Device"
echo "ok   each way alone: without MBR and GPT the image boots as a CD (El Torito), without the El Torito boot record as a disk (the GPT's EFI system partition)"
echo PASS
