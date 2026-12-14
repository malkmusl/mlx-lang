#!/usr/bin/env bash
# The boot screen is round on a screen of another shape than its display's
# mode. A card's firmware often has no mode of a wide monitor's shape; the
# loader sets the nearest it has, the monitor stretches it across the
# screen, and what was drawn round is an ellipse. The kernel says the
# screen's shape with the display's geometry (/devices/framebuffer: the
# monitor's own mode, else the mode the image names), and ignition draws
# its picture for that shape and brings it to the mode's width on its way
# out.
#
# Here: an image that names 3840x1080 (a monitor twice as wide as OVMF's
# largest mode of that height, 1920x1080) started by OVMF in QEMU; the
# kernel says the shape, a program reads it, ignition says what it draws,
# and on the screen (dumped through QEMU's monitor) the letters lie half
# as wide for their height as in the picture the same ignition draws for
# a screen of the mode's own shape.
#
# Then the way of a real monitor: one that says 3840x1080 of itself. OVMF
# passes no monitor's word on (it has no EDID Active protocol), so the
# word is put where the loader writes it, in the boot information of the
# image inside the EFI application. An image that names no mode: the
# loader takes the nearest mode on the monitor's word and the kernel the
# screen's shape from it. An image that names 1280x960: the mode is the
# image's, the shape still the monitor's.
#
#   tools/check_brix_shape.sh [compiler]
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }
cd "$(dirname "$0")/.."
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
fonts=/usr/share/fonts/truetype/dejavu
firmware=""
for candidate in /usr/share/ovmf/OVMF.fd /usr/share/qemu/OVMF.fd /usr/share/OVMF/OVMF.fd /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/OVMF/OVMF_CODE.fd /usr/share/edk2/ovmf/OVMF_CODE.fd /usr/share/edk2/x64/OVMF_CODE.4m.fd; do
    [[ -f $candidate ]] && firmware=$candidate && break
done
if ! command -v qemu-system-x86_64 > /dev/null || [[ -z $firmware ]]; then
    echo "skip: no qemu-system-x86_64 or OVMF"
    exit 0
fi
if ! command -v python3 > /dev/null; then
    echo "skip: no python3 for QEMU's monitor"
    exit 0
fi
if [[ ! -f $fonts/DejaVuSansMono.ttf || ! -f $fonts/DejaVuSans.ttf ]]; then
    echo "skip: no DejaVu fonts in $fonts"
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
# (The serial line of the QEMU that runs: the second boot has its own.)
serial=$work/serial.txt
fail() { echo "FAIL $1" >&2; [[ -f "$serial" ]] && cat -v "$serial" | tail -n 40 >&2; exit 1; }

brix=--target=x86_64-brixos
mkdir -p "$work/bin" "$work/services" "$work/esp/EFI/BOOT"
"$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$work/kernel"
"$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
"$compiler" --quiet $brix projects/shell/main.mlx -o "$work/flux"
"$compiler" --quiet $brix projects/init/brixos.mlx -o "$work/impulse"
"$compiler" --quiet $brix projects/init/tool.mlx -o "$work/impulsectl"
"$compiler" --quiet $brix projects/desktop/splash/brixos.mlx -o "$work/ignition"
# (The same splash for the host: the picture to compare with.)
"$compiler" --quiet projects/desktop/splash/main.mlx -o "$work/ignition-host"
for program in cat echo head base64 sleep; do
    "$compiler" --quiet $brix "projects/coreutils/$program/main.mlx" -o "$work/bin/$program"
done
cp projects/brix/settings/init/services/serial-shell.service "$work/services/"
# A service that takes the screen and draws nothing: the splash is told to
# quit keeping its picture, which then stays on the display.
cat > "$work/services/still.service" <<'UNIT'
description = takes the screen and leaves the picture on it
exec = sleep 3600
screen = yes
after = serial-shell
UNIT
printf '3840x1080\n' > "$work/display"
"$work/brix-image" "$work/kernel" "$work/esp/EFI/BOOT/BOOTX64.EFI" "flux=$work/flux" "impulse=$work/impulse" "impulsectl=$work/impulsectl" "ignition=$work/ignition" \
    "fonts/DejaVuSansMono.ttf=$fonts/DejaVuSansMono.ttf" "fonts/DejaVuSans.ttf=$fonts/DejaVuSans.ttf" \
    "settings/init/services/serial-shell.service=$work/services/serial-shell.service" "settings/init/services/still.service=$work/services/still.service" "settings/display=$work/display" "$work/bin/"
echo "ok   the kernel, impulse, ignition and an EFI image that names 3840x1080 build"

monitor() {
    python3 - "$work/monitor" "$@" <<'PY'
import socket, sys, time
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.connect(sys.argv[1])
s.settimeout(0.5)
def drain():
    try:
        while s.recv(4096): pass
    except socket.timeout:
        pass
drain()
for command in sys.argv[2:]:
    s.sendall((command + "\n").encode())
    time.sleep(0.12)
    drain()
PY
}
# How wide the lit letters lie in a picture (a PPM dump, or a PNG the
# splash wrote: both read by hand): over the nearly white pixels of the
# tallest band of rows that has such (the letters; the progress bar is a
# thin band, the rings' lights are few), the spread of their columns
# over the spread of their rows, times 1000; and the picture's size.
letters() {
    python3 - "$1" <<'PY'
import sys, math, zlib, struct
def ppm(data):
    parts = data.split(b"\n", 3)
    w, h = map(int, parts[1].split())
    return w, h, 3, parts[3]
def png(data):
    at = 8
    w = h = kind = 0
    packed = b""
    while at < len(data):
        size, tag = struct.unpack(">I4s", data[at:at + 8])
        body = data[at + 8:at + 8 + size]
        if tag == b"IHDR": w, h, depth, kind = struct.unpack(">IIBB", body[:10])
        if tag == b"IDAT": packed += body
        at += 12 + size
    step = 4 if kind == 6 else 3
    raw = zlib.decompress(packed)
    row = w * step
    out = bytearray()
    before = bytearray(row)
    at = 0
    for y in range(h):
        f = raw[at]
        line = bytearray(raw[at + 1:at + 1 + row])
        at += 1 + row
        for x in range(row):
            a = line[x - step] if x >= step else 0
            b = before[x]
            c = before[x - step] if x >= step else 0
            if f == 1: line[x] = (line[x] + a) & 255
            elif f == 2: line[x] = (line[x] + b) & 255
            elif f == 3: line[x] = (line[x] + (a + b) // 2) & 255
            elif f == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[x] = (line[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        out += line
        before = line
    return w, h, step, bytes(out)
data = open(sys.argv[1], "rb").read()
w, h, step, px = ppm(data) if data[:2] == b"P6" else png(data)
found = []
for y in range(h):
    row = px[y * w * step:(y + 1) * w * step]
    r, g, b = row[0::step], row[1::step], row[2::step]
    found.append([x for x in range(w) if r[x] > 150 and g[x] > 150 and b[x] > 150])
need = max(4, w // 200)
top = bottom = 0
y = 0
while y < h:
    if len(found[y]) >= need:
        start = y
        while y < h and len(found[y]) >= need: y += 1
        if y - start > bottom - top: top, bottom = start, y
    else:
        y += 1
n = sx = sy = sxx = syy = 0
for y in range(top, bottom):
    for x in found[y]:
        n += 1; sx += x; sy += y; sxx += x * x; syy += y * y
if n < 500:
    print(0, w, h)
else:
    across = math.sqrt(sxx / n - (sx / n) ** 2)
    down = math.sqrt(syy / n - (sy / n) ** 2)
    print(int(1000 * across / down) if down > 0 else 0, w, h)
PY
}

rm -f "$work/input"
mkfifo "$work/input"
: > "$serial"
qemu-system-x86_64 -m 1G -cpu max -display none -monitor "unix:$work/monitor,server,nowait" -no-reboot -serial stdio -net none \
    -bios "$firmware" -drive "format=raw,file=fat:rw:$work/esp" < "$work/input" > "$serial" 2>&1 &
qemu_pid=$!
exec 3> "$work/input"
output() { sed 's/\x1b\[K//g' "$serial" | tr '\r' '\n'; }
# (The firmware takes its time where the processor is emulated.)
wait_for() {
    local tries=0
    while ! output | to_end grep -aq -- "$1"; do
        (( tries++ < 2400 )) || fail "no \"$1\" on the serial line"
        kill -0 "$qemu_pid" 2> /dev/null || fail "QEMU ended"
        sleep 0.1
    done
}
# `$1` is on the serial line by the time `$2` is, which the same writer
# says after it: a line that is missing fails when `$2` comes, not after
# the whole wait.
said_by() {
    wait_for "$2"
    output | to_end grep -aq -- "$1" || fail "no \"$1\" on the serial line"
}
for (( i = 0; i < 100; i++ )); do [[ -S $work/monitor ]] && break; sleep 0.1; done

# The kernel: the nearest mode the firmware has, and the screen's shape
# from the mode the image names (OVMF's display says no mode of its own).
wait_for '^brixOS: display [0-9]*x[0-9]* '
mode=$(output | grep -a '^brixOS: display [0-9]*x[0-9]* ' | to_end head -1 | grep -ao '[0-9][0-9]*x[0-9][0-9]*' | to_end head -1)
[[ $mode == 1920x1080 ]] || fail "the image that names 3840x1080 came up in $mode, not in the nearest the firmware has (1920x1080)"
said_by '^brixOS: the picture is shown on a screen of the shape 3840:1080 (the mode the image names); /devices/framebuffer says so to the programs that draw for it$' "^impulse: brixOS's init\$"
echo "ok   the loader sets the nearest mode the firmware has ($mode) and the kernel takes the screen's shape from the mode the image names (3840:1080)"

# Ignition draws for the screen's shape. (Its notes land on the serial
# line beside the shell's prompt: both come up at once.)
said_by "ignition: the screen's shape is 3840:1080, the display's mode 1920x1080: drawn 3840 wide and brought to the mode's width, so that it is round on the screen\$" 'ignition: up, boot, on the display$'
echo "ok   ignition draws its picture 3840 wide for the screen's shape and brings it to the mode's 1920"
# The boot ends: the service that takes the screen draws nothing, the
# splash's last picture stays on it, and the one it leaves for the next
# program is the display's (1920 across), not the wider one it drew.
wait_for 'ignition: told to quit, the picture stays$'
wait_for 'ignition: 1920x1080, [0-9]* frames in '
output > "$work/now"
grep -aq 'ignition: the picture could not be left' "$work/now" && fail "ignition could not leave its picture for the next program"
wait_for '^root@brix:[^#]*# '
# (It says what its frames cost before it writes the picture: asked for
# until it is there whole.)
left=
for (( i = 0; i < 20 && ${#left} == 0; i++ )); do
    printf 'head -c 32 /temporary/screen-picture | base64\r' >&3
    for (( k = 0; k < 50 && ${#left} == 0; k++ )); do
        sleep 0.1
        left=$(output | grep -a '^[A-Za-z0-9+/]\{43\}=$' | tail -1 || true)
    done
done
[[ -n $left ]] || fail "no picture left for the next program (/temporary/screen-picture)"
left_words=$(python3 -c 'import base64, struct, sys; d = base64.b64decode(sys.argv[1]); print(d[:8].decode("ascii", "replace"), *struct.unpack("<3Q", d[8:]))' "$left")
[[ $left_words == "brixpic1 1920 1080 "* ]] || fail "the picture left for the next program is \"$left_words\", not one of 1920x1080"
echo "ok   told to quit, ignition leaves the picture the display holds for the next program ($left_words)"

# A program reads the shape with the geometry: six words.
printf 'head -c 48 /devices/framebuffer | base64\r' >&3
wait_for '^[A-Za-z0-9+/]\{64\}$'
record=$(output | grep -a '^[A-Za-z0-9+/]\{64\}$' | tail -1)
words=$(python3 -c 'import base64, struct, sys; print(*struct.unpack("<6Q", base64.b64decode(sys.argv[1])))' "$record")
read -r wide high pitch format shape_wide shape_high <<< "$words"
[[ $wide == 1920 && $high == 1080 && $shape_wide == 3840 && $shape_high == 1080 ]] || fail "/devices/framebuffer says $words, not a 1920x1080 picture on a screen of the shape 3840:1080"
(( pitch >= 1920 * 4 )) || fail "/devices/framebuffer's pitch is $pitch"
echo "ok   /devices/framebuffer says the geometry and the screen's shape: ${wide}x${high}, pitch $pitch, format $format, shown on ${shape_wide}:${shape_high}"

# The screen: the letters lie half as wide for their height as in the
# picture drawn for a screen of the mode's own shape (the monitor makes
# them twice as wide again: round rings, letters as they are meant).
"$work/ignition-host" --size 1920x1080 --progress 100 --at 9 --png "$work/plain.png"
read -r plain plain_wide plain_high < <(letters "$work/plain.png")
(( plain > 2000 )) || fail "the picture to compare with has no letters to measure (spread $plain, ${plain_wide}x${plain_high})"
squeezed=0
for (( i = 0; i < 20; i++ )); do
    monitor "screendump $work/screen.ppm"
    sleep 0.3
    [[ -s $work/screen.ppm ]] || continue
    # (A dump not yet whole reads as none: asked for again.)
    read -r squeezed screen_wide screen_high < <(letters "$work/screen.ppm" 2> /dev/null) || squeezed=0
    (( squeezed > 0 )) && break
    sleep 0.5
done
[[ ${screen_wide:-0} == 1920 && ${screen_high:-0} == 1080 ]] || fail "the screen dump is ${screen_wide:-?}x${screen_high:-?}, not 1920x1080"
(( squeezed > 0 )) || fail "no letters on the screen to measure"
(( squeezed * 100 >= plain * 42 && squeezed * 100 <= plain * 58 )) || fail "on the screen the letters' spread across over their spread down is $squeezed thousandths; drawn for a screen of the mode's shape it is $plain: not about half of it (the picture is not drawn for the screen twice as wide)"
echo "ok   on the screen the letters lie half as wide for their height ($squeezed thousandths, $plain when drawn for a screen of the mode's own shape): round on the monitor that stretches them"

# The monitor's own word, as on a real machine. The kernel alone is
# enough of an image; 3840x1080 goes where the loader writes what the
# monitor's EDID says (the boot information's MONITOR_WIDTH and
# MONITOR_HEIGHT, layout.mlx; the image is found in the application by
# its Multiboot header).
exec 3>&-
field() { sed -n "s/^ *pub const $1: usize = \(0x[0-9A-Fa-f]*\)\$/\1/p" projects/brix/layout.mlx | to_end head -1; }
# An image (what follows `$3` goes into it) started on a monitor that says
# 3840x1080: it comes up in the mode `$1`, set as the kernel's line `$2`
# says, and the kernel has the screen's shape from the monitor. Its files
# and its serial line are named `$3`.
monitor_says() {
    local wanted=$1 by=$2 name=$3
    shift 3
    kill "$qemu_pid" 2> /dev/null || true
    wait "$qemu_pid" 2> /dev/null || true
    qemu_pid=
    mkdir -p "$work/$name/EFI/BOOT"
    "$work/brix-image" "$work/kernel" "$work/$name/EFI/BOOT/BOOTX64.EFI" "$@"
    python3 - "$work/$name/EFI/BOOT/BOOTX64.EFI" "$(field BOOT_INFO)" "$(field MONITOR_WIDTH)" "$(field MONITOR_HEIGHT)" 3840 1080 <<'PY' || fail "the monitor's word could not be put into the image's boot information (layout.mlx's BOOT_INFO, MONITOR_WIDTH, MONITOR_HEIGHT)"
import struct, sys
path = sys.argv[1]
info, wide_at, high_at = (int(word, 16) for word in sys.argv[2:5])
data = bytearray(open(path, "rb").read())
start = data.find(struct.pack("<II", 0x1BADB002, 0x00010003))
if start < 0 or struct.unpack_from("<QQ", data, start + info + wide_at) != (0, 0):
    sys.exit(1)
struct.pack_into("<Q", data, start + info + wide_at, int(sys.argv[5]))
struct.pack_into("<Q", data, start + info + high_at, int(sys.argv[6]))
open(path, "wb").write(data)
PY
    serial=$work/$name.txt
    : > "$serial"
    qemu-system-x86_64 -m 1G -cpu max -display none -monitor none -no-reboot -serial stdio -net none \
        -bios "$firmware" -drive "format=raw,file=fat:rw:$work/$name" < /dev/null > "$serial" 2>&1 &
    qemu_pid=$!
    wait_for '^brixOS: display [0-9]*x[0-9]* '
    mode=$(output | grep -a '^brixOS: display [0-9]*x[0-9]* ' | to_end head -1 | grep -ao '[0-9][0-9]*x[0-9][0-9]*' | to_end head -1)
    [[ $mode == "$wanted" ]] || fail "on a monitor that says 3840x1080 the image came up in $mode, not in $wanted"
    # (The firmware's modes are said after the shape.)
    said_by "^brixOS: the loader set this mode, $by; " "^brixOS: the firmware's modes:"
    output | to_end grep -aq "^brixOS: the picture is shown on a screen of the shape 3840:1080 (the monitor's own mode); /devices/framebuffer says so to the programs that draw for it\$" || fail "the kernel does not take the screen's shape from the monitor's own mode (3840:1080, the picture $mode)"
}
# An image that names no mode: the loader looks for the monitor's and
# takes the nearest the firmware has.
monitor_says 1920x1080 "the nearest the firmware has to the monitor's own" monitor-esp
echo "ok   a monitor that says 3840x1080 of itself: the loader sets the nearest mode the firmware has ($mode), the kernel takes the screen's shape from the monitor (3840:1080)"
# An image that names a mode the firmware has, of another shape: the mode
# is the image's, the screen's shape still the monitor's (its word goes
# before the image's).
printf '1280x960\n' > "$work/display-named"
monitor_says 1280x960 "the one the image names (settings/display)" named-esp "settings/display=$work/display-named"
echo "ok   the image names $mode on that monitor: the mode is the image's, the screen's shape the monitor's (3840:1080)"
echo PASS
