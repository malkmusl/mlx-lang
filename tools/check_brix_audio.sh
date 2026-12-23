#!/usr/bin/env bash
# brixOS and sound: the sound outputs as programs have them, the nodes
# /devices/sound/N (spec/04-stdlib/os/brix.xml, Sound), from the kernel's
# ring to what a device plays. One phase for each way a sound takes; each
# boots brixOS in QEMU with the devices it needs and types into the serial
# console's shell.
#
#   tools/check_brix_audio.sh [PHASE ...] [compiler]
#
# Without a phase, every phase that is written runs, and one that is not
# is named: "skip PHASE: not written yet". A phase named that is not
# written says "PHASE: not written yet" and the script exits 2. Exit 0
# when all that ran passed, 1 with a line "FAIL ..." and the serial line's
# last 40 lines at the first thing that did not.
#
#   null         the output that plays to nobody (the kernel's
#                sound_null.mlx, there with QEMU's `-device edu`): the node,
#                its record, a tone written by sound-tone and counted as
#                played without an underrun, one holder at a time, no call
#                of the kernel's Linux layer
#   usb          a USB sound card                                (not written yet)
#   hda          HD Audio: the sound of HDMI and DisplayPort     (not written yet)
#   server-null  the sound server on the output that plays to nobody
#                                                                (not written yet)
#   server-usb   the sound server on a USB sound card            (not written yet)
#   server-hda   the sound server on HD Audio                    (not written yet)
#   voyager      Voyager's sound through the sound server        (not written yet)
#
# How a phase is added: write its function, `phase_NAME` (a `-` in the
# name is a `_` in the function's), in place of its stub below. In it:
#
# - `build_image` first: the kernel, the shell (flux), sound-tone and a few
#   coreutils as $work/brix.img, built once for all phases. A program a
#   phase needs more is built there and added to the image's line.
# - `start QEMU-ARGUMENTS` boots it (Q35, 1 GB, two processors, KVM where
#   /dev/kvm can be used) with the serial line as the shell's; `stop` ends
#   it: every phase stops the QEMU it started (one runs at a time).
# - `wait_for REGEX [COUNT]` waits up to a minute until the serial line
#   has COUNT lines (1) that match (grep's basic expressions: a
#   parenthesis is itself); `type_line COMMAND` types a line at the next
#   prompt of the shell; `settle` waits until the command typed last is
#   done (the prompt after it); `output` is the serial line so far;
#   `monitor COMMAND ...` speaks to QEMU's monitor (a device plugged in:
#   "device_add ...", pulled out: "device_del ID").
# - `$work` is the phase's and the script's directory for small files
#   (the image, the serial line, sockets); it is in memory. What a sound
#   device of QEMU plays is written down as a WAV file, and those are
#   large: `wav NAME` names one under mlx-out/ (on the disk), for QEMU's
#   `-audiodev wav,id=ID,path=$(wav NAME)`. After `stop` (QEMU ends the
#   file then) `heard NAME HZ MS [--no-holes]` asks tools/check_tone.py
#   whether it holds that tone, and fails with what it found if not. Both
#   directories are removed at the end.
# - A failure is `fail "what was expected and what came"`: it prints
#   "FAIL ...", the serial line's end, and exits 1 (the QEMU is stopped by
#   the exit's cleanup). What passed is said with `echo "ok   ..."`, one
#   line for each thing shown.
# - A check that boots brixOS fails when a program of ours makes a call of
#   the kernel's Linux layer: `no_linux_calls PROGRAM ...` reads the
#   kernel's log for it.
set -euo pipefail
repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"

phases=(null usb hda server-null server-usb server-hda voyager)
compiler=${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}
chosen=()
for argument in "$@"; do
    known=0
    for phase in "${phases[@]}"; do [[ $argument == "$phase" ]] && known=1; done
    if (( known )); then chosen+=("$argument"); else compiler=$argument; fi
done
named=${#chosen[@]}
(( named )) || chosen=("${phases[@]}")

if ! command -v qemu-system-x86_64 > /dev/null; then
    echo "skip: no qemu-system-x86_64"
    exit 0
fi
if ! command -v python3 > /dev/null; then
    echo "skip: no python3 for QEMU's monitor and for the tone's analysis"
    exit 0
fi
work=$(mktemp -d)
mkdir -p mlx-out
large=$(mktemp -d "$repo_root/mlx-out/check_brix_audio.XXXXXX")
qemu_pid=
cleanup() {
    exec 3>&- 2> /dev/null || true
    [[ -n "$qemu_pid" ]] && kill "$qemu_pid" 2> /dev/null || true
    rm -rf -- "$work" "$large"
}
trap cleanup EXIT
fail() { echo "FAIL $1" >&2; [[ -f "$work/serial.txt" ]] && tr -d '\r' < "$work/serial.txt" | tail -n 40 >&2; exit 1; }

# The boot image of all phases, built at the first one's start.
built=0
build_image() {
    (( built )) && return 0
    local brix=--target=x86_64-brixos program
    mkdir -p "$work/bin"
    "$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$work/kernel"
    "$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
    "$compiler" --quiet $brix projects/shell/main.mlx -o "$work/flux"
    "$compiler" --quiet $brix projects/brix/tools/soundtone.mlx -o "$work/sound-tone"
    for program in cat head base64; do
        "$compiler" --quiet $brix "projects/coreutils/$program/main.mlx" -o "$work/bin/$program"
    done
    "$work/brix-image" "$work/kernel" "$work/brix.img" "flux=$work/flux" "sound-tone=$work/sound-tone" "$work/bin/"
    built=1
    echo "ok   the kernel and a Q35 boot image with sound-tone build"
}

# The QEMU monitor on a socket: devices plugged in and pulled out.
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
# The command typed last is done: the prompt after it is there.
settle() { wait_for '^root@brix:[^#]*# $' "$((prompts + 1))"; }
# KVM where this user may use it: sound is a matter of time, and a
# processor that is computed is late more often.
accel=()
[[ -w /dev/kvm ]] && accel=(-accel kvm)
# QEMU with the devices given, its serial line the shell's.
start() {
    rm -f "$work/input" "$work/monitor" "$work/qmp"
    mkfifo "$work/input"
    : > "$work/serial.txt"
    prompts=0
    qemu-system-x86_64 -machine q35 "${accel[@]}" -m 1G -smp 2 -cpu max -display none -monitor "unix:$work/monitor,server,nowait" -no-reboot \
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
# Where what a sound device of QEMU plays is written down.
wav() { printf '%s/%s.wav' "$large" "$1"; }
# Whether that file holds a tone of $2 Hz for $3 ms ($4: --no-holes).
heard() {
    local found
    found=$(python3 tools/check_tone.py ${4:+"$4"} "$(wav "$1")" "$2" "$3" 2>&1) || fail "$1: no tone of $2 Hz for $3 ms: $found"
    echo "ok   $found"
}
# None of the programs named made a call of the kernel's Linux layer: the
# kernel's log has a line for the first of each kind a program makes.
no_linux_calls() {
    local before names
    before=$(output | grep -c '^brixOS: kernel at ' || true)
    type_line 'cat /devices/klog'
    settle
    (( $(output | grep -c '^brixOS: kernel at ' || true) > before )) || fail "the kernel's log was not read"
    names=$(IFS='|'; echo "$*")
    if output | grep -E "^linux call: ($names) " > "$work/linux_calls"; then
        fail "a call of the Linux layer: $(sort -u "$work/linux_calls" | head -n 10)"
    fi
}

# A phase's stub: it did not run.
written=1
not_written() {
    if (( named )); then
        echo "$1: not written yet"
        exit 2
    fi
    echo "skip $1: not written yet"
    written=0
}

# The output that plays to nobody.
phase_null() {
    build_image
    start -device edu
    wait_for '^sound: /devices/sound/0 (none), 48000 Hz, 2 channels, 16 bits$'
    echo "ok   null: with QEMU's edu device the kernel has /devices/sound/0 (none), 48000 Hz, 2 channels, 16 bits"
    # Two seconds of 440 Hz: 96000 frames, each taken by the device, and
    # the output never ran dry while the tone was written.
    type_line 'sound-tone 0 440 2000'
    wait_for '^sound-tone: 96000 frames, 0 underruns$'
    echo "ok   null: sound-tone writes 2 s of 440 Hz a period at a time: 96000 frames played, 0 underruns"
    # One holder: a second sound-tone while the first plays is told busy
    # and ends with 1; the first plays on to its end.
    type_line 'sound-tone 0 440 2000 &'
    sleep 0.5
    type_line 'sound-tone 0 440 2000; echo "second $?"'
    wait_for '^sound-tone: /devices/sound/0: busy$'
    wait_for '^second 1$'
    # (The first one's line comes behind the prompt that was there by
    # then; a return gives the shell a prompt of its own again.)
    wait_for 'sound-tone: 96000 frames, 0 underruns$' 2
    printf '\r' >&3
    echo "ok   null: a second sound-tone while one plays: \"/devices/sound/0: busy\", exit 1; the first plays to its end"
    # It let go when it ended: the next one holds the output. Another
    # frequency, and a time that is no whole number of periods (257 ms:
    # 25 periods and 336 frames): the device comes for a period, finds
    # the 336 and plays them. That the output runs dry after the tone's
    # last frame is no underrun of the tone: sound-tone says the count as
    # it was when the last frame was written.
    type_line 'sound-tone 0 1000 257; echo "third $?"'
    wait_for '^sound-tone: 12336 frames, 0 underruns$'
    wait_for '^third 0$'
    echo "ok   null: the output is free again once its holder ended; a tone that ends inside a period is played to its last frame (12336 frames, 0 underruns)"
    # An output that is not there.
    type_line 'sound-tone 3; echo "fourth $?"'
    wait_for '^sound-tone: /devices/sound/3: not_found$'
    wait_for '^fourth 1$'
    echo "ok   null: an output that is not there: \"/devices/sound/3: not_found\", exit 1"
    # A program that only writes, and waits in its writes: half a second
    # of silence through the shell's redirection (the ring holds 40 ms:
    # the writer is woken a period at a time until all of it is taken).
    type_line 'head -c 96000 /devices/zero > /devices/sound/0; echo "fifth $?"'
    wait_for '^fifth 0$'
    type_line 'sound-tone 0 440 100'
    wait_for '^sound-tone: 4800 frames, 0 underruns$'
    echo "ok   null: a write that waits (head's, into the node) is taken to its end as the device makes room; the output is free after it"
    no_linux_calls sound-tone
    echo "ok   null: sound-tone made no call of the kernel's Linux layer"
    stop
}

phase_usb() { not_written usb; }
phase_hda() { not_written hda; }
phase_server_null() { not_written server-null; }
phase_server_usb() { not_written server-usb; }
phase_server_hda() { not_written server-hda; }
phase_voyager() { not_written voyager; }

ran=()
for phase in "${chosen[@]}"; do
    written=1
    "phase_${phase//-/_}"
    (( written )) && ran+=("$phase")
done
echo "PASS brixOS's sound: ${ran[*]:-nothing}"
