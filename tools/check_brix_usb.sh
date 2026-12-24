#!/usr/bin/env bash
# brixOS and USB: an xHCI controller (QEMU's `-device qemu-xhci` on the Q35
# machine, a stand-in for the Supermicro H11's USB ports) with a USB
# keyboard and a USB mouse, for real hardware that has no PS/2 i8042. The
# kernel (usb.mlx) brings the controller up (reset, the command and event
# rings), and for each device enables a slot, addresses it, reads its
# descriptors, sets its configuration, configures the interrupt endpoint
# and puts it in boot protocol -- a full control-transfer path -- so each
# shows up as /devices/keyboard or /devices/mouse.
#
# The mouse is read by its report descriptor, and /devices/mouse gives
# the kernel's records (std.os.brix's PointerRecord: sixteen bytes, the
# buttons held, the movement in screen sense, the wheel and the wheel
# sideways in 120ths of a notch), whichever mouse spoke: the USB mouse's
# movements, its wheel and the two buttons at its side in the first run;
# in the second, which has no USB mouse, the PS/2 mouse's (the i8042's,
# asked for its wheel by the IntelliMouse knock: id 4), with the wheel
# sideways too, which QEMU's USB mouse does not have.
#
# Then what happens while the system runs: the controller's interrupt
# comes as a message (MSI-X here) and a key typed on the USB keyboard is
# read from /devices/keyboard; a hub is plugged in, a second keyboard
# behind it (each brought up by the same steps the boot takes), a key
# typed on that one arrives too; the hub is pulled out and both its slot
# and the keyboard's behind it are given back. A second run on a
# controller with no message-signalled interrupt (QEMU's nec-usb-xhci with
# MSI and MSI-X off) shows the same keyboard served by the timer tick
# alone.
#
#   tools/check_brix_usb.sh [compiler]
set -euo pipefail
repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
if ! command -v qemu-system-x86_64 > /dev/null; then
    echo "skip: no qemu-system-x86_64"
    exit 0
fi
if ! command -v python3 > /dev/null; then
    echo "skip: no python3 for QEMU's monitor"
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
fail() { echo "FAIL $1" >&2; [[ -f "$work/serial.txt" ]] && tr -d '\r' < "$work/serial.txt" | tail -n 40 >&2; exit 1; }

brix=--target=x86_64-brixos
mkdir -p "$work/bin"
"$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$work/kernel"
"$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
"$compiler" --quiet $brix projects/shell/main.mlx -o "$work/flux"
"$compiler" --quiet $brix projects/brix/tools/sysinfo/main.mlx -o "$work/sysinfo"
for program in cat head base64; do
    "$compiler" --quiet $brix "projects/coreutils/$program/main.mlx" -o "$work/bin/$program"
done
"$work/brix-image" "$work/kernel" "$work/brix.img" "flux=$work/flux" "sysinfo=$work/sysinfo" "$work/bin/"
echo "ok   the kernel and a Q35 boot image build"

# The QEMU monitor on a socket: keys, devices plugged in and pulled out.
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
    time.sleep(0.2)
    drain()
PY
}
# QEMU's QMP socket, for the input events the monitor's mouse commands do
# not make (the wheel sideways, the buttons at a mouse's side): each
# argument a button of QMP's InputButton, pressed, or let go with ":up".
qmp_buttons() {
    python3 - "$work/qmp" "$@" <<'PY'
import json, socket, sys, time
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.connect(sys.argv[1])
f = s.makefile("rw")
f.readline()
def call(command):
    f.write(json.dumps(command) + "\n")
    f.flush()
    while True:
        answer = json.loads(f.readline())
        if "return" in answer or "error" in answer:
            return answer
call({"execute": "qmp_capabilities"})
for word in sys.argv[2:]:
    button, _, state = word.partition(":")
    event = {"type": "btn", "data": {"down": state != "up", "button": button}}
    answer = call({"execute": "input-send-event", "arguments": {"events": [event]}})
    if "error" in answer:
        sys.exit("QMP: " + json.dumps(answer))
    time.sleep(0.3)
PY
}
# /devices/mouse's records as `base64` prints them: each argument one
# record, "buttons dx dy wheel pan" (sixteen bytes, the lowest first:
# the size, the buttons, the four numbers with their signs, four of 0).
records() {
    python3 - "$@" <<'PY'
import base64, struct, sys
data = b"".join(struct.pack("<HHhhhhI", 16, *map(int, record.split()), 0) for record in sys.argv[1:])
print(base64.b64encode(data).decode())
PY
}
# `$1` records read from /devices/mouse by the shell's `head` (which waits
# for them), printed as base64.
read_records() { type_line "head -c $(($1 * 16)) /devices/mouse | base64"; sleep 1; }
output() { sed 's/\x1b\[K//g' "$work/serial.txt" | tr '\r' '\n'; }
wait_for() {
    local tries=0 want=${2:-1}
    while (( $(output | grep -c -- "$1" || true) < want )); do
        (( tries++ < 600 )) || fail "no \"$1\" (x$want) on the serial line"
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
# QEMU with the devices given, its serial line the shell's.
start() {
    rm -f "$work/input" "$work/monitor" "$work/qmp"
    mkfifo "$work/input"
    : > "$work/serial.txt"
    prompts=0
    qemu-system-x86_64 -machine q35 -m 1G -smp 2 -cpu max -display none -monitor "unix:$work/monitor,server,nowait" -no-reboot \
        -qmp "unix:$work/qmp,server,nowait" -serial stdio -kernel "$work/brix.img" "$@" < "$work/input" > "$work/serial.txt" 2>&1 &
    qemu_pid=$!
    exec 3> "$work/input"
    for (( i = 0; i < 100; i++ )); do [[ -S $work/monitor && -S $work/qmp ]] && break; sleep 0.1; done
}
stop() {
    exec 3>&-
    kill "$qemu_pid" 2> /dev/null || true
    wait "$qemu_pid" 2> /dev/null || true
    qemu_pid=
}
# The keys `a` and `b` typed on the USB keyboard QEMU types on (its last
# one) read from /devices/keyboard: their scancodes, pressed and released
# (1e 9e 30 b0), as base64. `$1`: how often that was seen before.
type_keys() {
    type_line 'head -c 4 /devices/keyboard | base64'
    sleep 1
    monitor "sendkey a"
    sleep 0.3
    monitor "sendkey b"
    wait_for '^Hp4wsA==$' "$1"
}

start -device qemu-xhci,id=xhci -device usb-kbd,bus=xhci.0 -device usb-mouse,bus=xhci.0
wait_for '^usb: xHCI controller [0-9a-f:.]*, registers at 0x[0-9a-f]*$'
echo "ok   PCI finds the xHCI controller"
wait_for '^usb: /devices/keyboard (xHCI slot [0-9]* if [0-9]* dci [0-9]*)$'
wait_for '^usb: /devices/mouse (xHCI slot [0-9]* if [0-9]* dci [0-9]*)$'
echo "ok   the USB keyboard and mouse are enumerated over xHCI (slot, address, descriptors, config, boot protocol)"
wait_for '^usb: xHCI [0-9]* ports, context size [0-9]*, interrupts by MSI-X$'
type_keys 1
type_line 'sysinfo'
wait_for '^device interrupts: [1-9][0-9]*$'
echo "ok   the controller's interrupt comes as a message (MSI-X); a key typed on the USB keyboard is read from /devices/keyboard"

# The mouse: the kernel reads from its report descriptor where its reports
# have x, y, the wheel and the buttons (a mouse need not send the boot
# protocol's three bytes: many send numbered reports with 16-bit
# movement) and says so, and two movements arrive at /devices/mouse as
# records (30 right and 20 up; 5 left and 9 down). The log has the reports
# as they came from the USB mouse.
wait_for "^usb: the mouse's reports: x 8 bits at 8, y 8 bits at 16, wheel 8 bits at 24, no pan, 5 buttons at 0\$"
read_records 2
monitor "mouse_move 30 -20"
sleep 0.5
monitor "mouse_move -5 9"
wait_for "^$(records '0 30 -20 0 0' '0 -5 9 0 0')\$"
type_line 'cat /devices/klog'
wait_for '^usb: mouse report, 4 bytes: 00 1e ec 00$'
wait_for '^usb: mouse report, 4 bytes: 00 fb 09 00$'
echo "ok   the USB mouse's reports are read by its report descriptor: movements arrive at /devices/mouse as records"
# Its wheel: a notch up (away from the hand: -120 in the record), a notch
# down (120). The kernel's log has a wheel's first turn.
read_records 2
monitor "mouse_move 0 0 1"
sleep 0.5
monitor "mouse_move 0 0 -1"
wait_for "^$(records '0 0 0 -120 0' '0 0 0 120 0')\$"
type_line 'cat /devices/klog'
wait_for '^usb: mouse report, 4 bytes: 00 00 00 01$'
wait_for "^mouse: a wheel's first turn: a USB mouse, -120 (120 a notch; towards the hand counts up)\$"
echo "ok   the USB mouse's wheel: a notch up and a notch down are records of -120 and 120"
# The two buttons at its side (its fourth and fifth: back, 8, and
# forward, 16), each pressed and let go.
read_records 2
qmp_buttons side side:up
wait_for "^$(records '8 0 0 0 0' '0 0 0 0 0')\$"
read_records 2
qmp_buttons extra extra:up
wait_for "^$(records '16 0 0 0 0' '0 0 0 0 0')\$"
echo "ok   the USB mouse's fourth and fifth button are the records' back and forward"

# A hub, then a keyboard behind it, while the system runs (the kernel's
# word about them is in its log, not on the console).
monitor "device_add usb-hub,bus=xhci.0,port=3,id=hub"
sleep 2
monitor "device_add usb-kbd,bus=xhci.0,port=3.1,id=behind"
sleep 2
type_line 'cat /devices/klog'
wait_for '^usb: port [0-9]*: a hub of 8 ports$'
wait_for '^usb: port [0-9]*\.1 -> slot [0-9]* speed [0-9]*$'
wait_for '^usb: /devices/keyboard (xHCI slot [0-9]* if [0-9]* dci [0-9]*)$' 3
type_keys 2
echo "ok   a hub plugged in while the system runs and a keyboard plugged into it are brought up; its keys arrive"

monitor "device_del hub"
sleep 2
type_line 'cat /devices/klog'
wait_for '^usb: port [0-9]*: gone (slot [0-9]*)$'
wait_for '^usb: port [0-9]*\.1: gone (slot [0-9]*)$'
# The slots are the controller's again: a keyboard plugged in gets the
# lowest, the one the hub had.
monitor "device_add usb-kbd,bus=xhci.0,port=4,id=again"
sleep 2
type_line 'cat /devices/klog'
wait_for '^usb: port [0-9]* -> slot 3 speed [0-9]*$' 3
type_keys 3
echo "ok   the hub pulled out takes the keyboard behind it along; their slots are given back and used again"
stop

# A controller with no message-signalled interrupt: the tick serves it.
start -device nec-usb-xhci,id=xhci,msi=off,msix=off -device usb-kbd,bus=xhci.0
wait_for '^usb: xHCI [0-9]* ports, context size [0-9]*, polled$'
wait_for '^usb: /devices/keyboard (xHCI slot [0-9]* if [0-9]* dci [0-9]*)$'
type_keys 1
type_line 'sysinfo'
wait_for '^device interrupts: 0$'
echo "ok   a controller that raises no message is served by the timer tick: the keyboard is read all the same"

# No USB mouse here: the PS/2 mouse (the Q35 board's i8042) is the one
# QEMU moves. The kernel asked it for its wheel at the boot (the
# IntelliMouse knock; QEMU's takes both steps, id 4), and its packets come
# out of the same node as the same records: a movement, the wheel a notch
# up and down, the wheel sideways a notch to the right and to the left
# (120 and -120), the two buttons at its side.
wait_for '^mouse: PS/2 mouse, a wheel and 5 buttons (id 4, 4 bytes a packet)$'
read_records 3
monitor "mouse_move 30 -20"
sleep 0.5
monitor "mouse_move 0 0 1"
sleep 0.5
monitor "mouse_move 0 0 -1"
wait_for "^$(records '0 30 -20 0 0' '0 0 0 -120 0' '0 0 0 120 0')\$"
read_records 2
qmp_buttons wheel-right wheel-left
wait_for "^$(records '0 0 0 0 120' '0 0 0 0 -120')\$"
read_records 2
qmp_buttons side side:up
wait_for "^$(records '8 0 0 0 0' '0 0 0 0 0')\$"
read_records 2
qmp_buttons extra extra:up
wait_for "^$(records '16 0 0 0 0' '0 0 0 0 0')\$"
type_line 'cat /devices/klog'
wait_for "^mouse: a wheel's first turn: the PS/2 mouse, -120 (120 a notch; towards the hand counts up)\$"
wait_for "^mouse: a wheel's first turn sideways: the PS/2 mouse, 120 (120 a notch; to the right counts up)\$"
echo "ok   the PS/2 mouse took the IntelliMouse knock (id 4): its movement, wheel, wheel sideways and side buttons are the same records"
# A read that has no room for a record is refused, not given a part of one.
type_line 'head -c 8 /devices/mouse; echo "status $?"'
wait_for '^status [1-9][0-9]*$'
echo "ok   /devices/mouse gives whole records only: a read of fewer bytes than one is refused"
stop
echo "PASS brixOS on Q35: USB keyboards and mice on xHCI, by interrupt and by the tick, plugged in and pulled out; the mice's records (movement, wheel, side buttons) from USB and PS/2"
