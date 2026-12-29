#!/usr/bin/env bash
# brixOS and sound: the sound outputs as programs have them, the nodes
# /devices/sound/N (spec/04-stdlib/os/brix.xml, Sound), from the kernel's
# ring to what a device plays. One phase for each way a sound takes; each
# boots brixOS in QEMU with the devices it needs and types into the serial
# console's shell.
#
#   tools/check_brix_audio.sh [PHASE ...] [compiler]
#
# Without a phase, every phase runs. A word that is neither a phase nor an
# executable file (the compiler) is refused, exit 2. Exit 0
# when all that ran passed, 1 with a line "FAIL ..." and the serial line's
# last 40 lines at the first thing that did not. What this machine or this
# tree lacks for a phase is said, "skip PHASE: ...", and the phase passes
# over; when no phase ran at all, the last line says so and not PASS.
#
#   null         the output that plays to nobody (the kernel's
#                sound_null.mlx, there with QEMU's `-device edu`): the node,
#                its record, a tone written by sound-tone and counted as
#                played without an underrun, one holder at a time, no call
#                of the kernel's Linux layer
#   usb          a USB sound card (the kernel's usb.mlx; QEMU's usb-audio
#                on an xHCI controller, what it is sent written down as a
#                WAV file): the node with the card's name, a tone written
#                by sound-tone and heard in the file without a hole; the
#                card pulled out while it plays (the writer is told
#                peer_gone, the node goes) and plugged in again; the card
#                beside the output that plays to nobody; one holder at a
#                time; the same tone on a controller that is only polled;
#                no packet lost by the driver's own account, no call of
#                the kernel's Linux layer
#   hda          HD Audio (QEMU's `-device intel-hda` with its codec,
#                `-device hda-output`, whose line out QEMU writes down as
#                a WAV file): the controller and the node, a tone written
#                by sound-tone and heard in that file without a hole, by
#                the controller's interrupt and by the tick alone; beside
#                the output that plays to nobody each plays its own; one
#                holder at a time; no call of the kernel's Linux layer
#   server-null  the sound server (resonance) in a person's session, on
#                the output that plays to nobody: `mlx-audio status`
#                names the output, `mlx-audio play` of a tone ends in
#                time and leaves no underrun, no call of the kernel's
#                Linux layer by the server, its tool or the bus; and what
#                the server asks of the system it runs on
#                (tests/910_resonance_system_runtime.mlx, built for
#                brixOS) holds there
#   server-usb   the same on a USB sound card, and the tone is in what
#                QEMU's card played (skipped while the tree has no
#                projects/brix/kernel/usbaudio.mlx)
#   server-hda   the same on HD Audio (skipped while the tree has no
#                projects/brix/kernel/hda.mlx)
#   server       the three server parts
#   voyager      Voyager in a person's session: a video's tone is in what
#                a USB sound card got, by the sound server the session's
#                bus starts. The parts, their lines and how to keep their
#                logs: tools/check_brix_voyager_sound.sh, which this phase
#                runs (the build's image, a QEMU of 6 GB; skipped without
#                that image, WebKit's tree or /dev/kvm; failed where the
#                image is older than the tree: `./mlx build brix`). The
#                last line names that image's date
#
# The server's parts boot brixOS with the login and the desktop, log the
# account brix in (the password typed through QEMU's monitor) and type
# into the serial shell, which is root's, what a program of the session
# would run: as brix (the tool `as`) with the session's environment. The
# session has a bus of its own, which sentinel starts as the person, at
# $XDG_RUNTIME_DIR/bus (projects/desktop/login/session.mlx); a session
# without one fails the check. The sound server is MLX Audio's own, started
# by that bus with the session, from the image's service file
# (/system/share/dbus-1/services). BRIX_AUDIO_IMAGE
# names a boot image made elsewhere to boot instead of one built here
# (build.mlx's: `./mlx build brix-lean.img`, then
# BRIX_AUDIO_IMAGE=mlx-out/bin/brix/brix-lean.img): the check adds its own
# four files to a copy of it (`as`, the tone, the test 910, the login's log
# on the console) and so shows what that image holds.
#
# How a phase is added: write its function, `phase_NAME` (a `-` in the
# name is a `_` in the function's), and name it in `phases`. In it:
#
# - `build_image` first: the kernel, the shell (flux), sound-tone and a few
#   coreutils as $work/brix.img, built once for all phases. A program a
#   phase needs more is built there and added to the image's line. (The
#   server's parts have an image of their own, `build_session_image`.)
# - `start QEMU-ARGUMENTS` boots the image built last (Q35, 1 GB, two
#   processors, KVM where /dev/kvm can be used) with the serial line as
#   the shell's; `stop` ends it: every phase stops the QEMU it started
#   (one runs at a time).
# - `wait_for REGEX [COUNT]` waits up to a minute until the serial line
#   has COUNT lines (1) that match (grep's basic expressions: a
#   parenthesis is itself); `type_line COMMAND` types a line at the next
#   prompt of the shell; `settle` waits until the command typed last is
#   done (the prompt after it); `output` is the serial line so far;
#   `monitor COMMAND ...` speaks to QEMU's monitor (a device plugged in:
#   "device_add ...", pulled out: "device_del ID").
# - What is to be counted without an underrun is started with one line:
#   nothing is typed while a tone plays. The shell draws its line anew for
#   every key, and the kernel writes that to the serial port a byte at a
#   time with its lock held; on a guest that is held up a ring of 40 ms
#   runs dry over it (the second of two tones typed while the first
#   played, a guest that shared one processor with another program: an
#   underrun in 15 of 224 tones; both started with one line: in none).
#   A `cat /devices/klog` does the same.
#   (A guest that gets no processor at all for 40 ms has its underrun
#   whatever is typed, and the check fails: it wants a machine that is
#   not building something else on every processor.)
# - After the boot the kernel's lines go to its log, not to the serial
#   line: `read_log` reads the log as it is now into $work/klog, and
#   `wait_for_log REGEX [COUNT]` waits (a quarter of a minute) until it
#   has COUNT lines (1) that match, for a device that is plugged in or
#   pulled out while the system runs.
# - `$work` is the phase's and the script's directory for small files
#   (the image, the serial line, sockets); it is in memory. What a sound
#   device of QEMU plays is written down as a WAV file, and those are
#   large: `wav NAME` names one under mlx-out/ (on the disk), for QEMU's
#   `-audiodev wav,id=ID,path=$(wav NAME)`. After `stop` (QEMU ends the
#   file then) `heard NAME HZ MS [OPTION ...]` asks tools/check_tone.py
#   whether it holds that tone, and fails with what it found if not. What
#   follows the length is check_tone.py's own options, all passed on. A
#   phase that plays one tone and hears all of it asks for the whole tone,
#   `heard NAME HZ MS "${whole[@]}"`: as long as it was played to 5 ms
#   (--within 5) and, under KVM, going on without a break (--no-holes).
#   Where the tone tells one output, or one card, from another, it is one
#   of 1130 Hz: a packet of 48 frames and a period of 480 are no whole
#   number of its waves, so that one that is missing or played twice is
#   heard (of 1000 Hz they are 1 and 10 waves, and nothing is). Both
#   directories are removed at the end.
# - A failure is `fail "what was expected and what came"`: it prints
#   "FAIL ...", the serial line's end, and exits 1 (the QEMU is stopped by
#   the exit's cleanup). What passed is said with `echo "ok   ..."`, one
#   line for each thing shown.
# - A check that boots brixOS fails when a program of ours makes a call of
#   the kernel's Linux layer: `no_linux_calls PROGRAM ...` reads the
#   kernel's log for it.
# - A phase in a person's session (the server's parts, `server_part`):
#   `build_session_image`, `start`, `log_in`, then `run COMMAND` for
#   every line typed (what it printed is $work/out, with "exit N" last;
#   `$session COMMAND` runs it as the person), `session_bus` (it is there)
#   and `bus_said REGEX` for the session's bus, `native PROGRAM ...` for
#   the kernel's log.
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }
repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"

phases=(null usb hda server-null server-usb server-hda voyager)
compiler=${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}
chosen=()
for argument in "$@"; do
    known=0
    for phase in "${phases[@]}"; do [[ $argument == "$phase" ]] && known=1; done
    if [[ $argument == server ]]; then chosen+=(server-null server-usb server-hda)
    elif (( known )); then chosen+=("$argument")
    elif [[ -f $argument && -x $argument ]]; then compiler=$argument
    else
        echo "tools/check_brix_audio.sh: \"$argument\" is neither a phase (${phases[*]}, server) nor an executable file" >&2
        exit 2
    fi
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
    # (The compilers that still run beside one that failed:
    # build_session_image.)
    local running
    running=$(jobs -p)
    [[ -n "$running" ]] && kill $running 2> /dev/null || true
    rm -rf -- "$work" "$large"
}
trap cleanup EXIT
fail() { echo "FAIL $1" >&2; [[ -f "$work/serial.txt" ]] && legible | tail -n 40 >&2; exit 1; }
# The serial line as a person reads it: of a line typed into the shell,
# which the line editor draws again at every key, the whole one alone.
legible() {
    output | awk '
        $0 == "" { next }
        held != "" && !(held ~ /^root@brix:/ && index($0, held) == 1) { print held }
        { held = $0 }
        END { if (held != "") print held }'
}

# The boot image `start` boots: the one built last.
image=
# The boot image of the phases that need no session, built at the first
# one's start.
built=0
build_image() {
    image=$work/brix.img
    (( built )) && return 0
    local brix=--target=x86_64-brixos program
    mkdir -p "$work/bin"
    "$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$work/kernel"
    "$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
    "$compiler" --quiet $brix projects/shell/main.mlx -o "$work/flux"
    "$compiler" --quiet $brix projects/brix/tools/soundtone.mlx -o "$work/sound-tone"
    for program in cat head base64 sleep; do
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
# (The shell draws its line anew for every key: a return, the prompt, what
# was typed, "erase to the line's end". A drawing that is still under way
# at the serial line's end is left out: one that got as far as the prompt
# would read as a prompt with nothing typed behind it.)
output() { sed -e '$ { /\x1b\[K$/! s/\r[^\r]*$// }' -e 's/\x1b\[K//g' "$work/serial.txt" | tr '\r' '\n'; }
wait_for() {
    local tries=0 want=${2:-1}
    while (( $(output | grep -c -- "$1" || true) < want )); do
        (( tries++ < 600 )) || fail "no \"$1\" (x$want) on the serial line"
        kill -0 "$qemu_pid" 2> /dev/null || fail "QEMU ended"
        sleep 0.1
    done
}
# The serial line has $1 prompts of the shell with nothing typed at them.
# A prompt counts once the line editor's "erase to the end of the line"
# stands behind it: a line that is typed is drawn again for every
# character, the prompt first, so the serial line ends in a bare prompt
# for a moment each time, and one who looks just then would count a
# prompt that is none (seen: one look in twenty right after a line was
# typed).
wait_for_prompt() {
    local tries=0
    while (( $(tr '\r' '\n' < "$work/serial.txt" | grep -a -c $'^root@brix:[^#]*# \x1b\\[K$' || true) < $1 )); do
        (( tries++ < 600 )) || fail "no prompt of the shell (x$1) on the serial line"
        kill -0 "$qemu_pid" 2> /dev/null || fail "QEMU ended"
        sleep 0.1
    done
}
prompts=0
type_line() {
    prompts=$((prompts + 1))
    wait_for_prompt "$prompts"
    printf '%s\r' "$1" >&3
}
# The command typed last is done: the prompt after it is there.
settle() { wait_for_prompt "$((prompts + 1))"; }
# KVM where this user may use it: sound is a matter of time, and a
# processor that is computed is late more often.
accel=()
[[ -w /dev/kvm ]] && accel=(-accel kvm)
# What `heard` asks of a tone that is to go on without a hole: under KVM
# alone. Without it a hole with no underrun counted is QEMU's own (it did
# not come round in time): check_tone.py's line says the longest silence
# it found, and nothing fails for it. And what it asks of a whole tone.
no_holes=()
(( ${#accel[@]} )) && no_holes=(--no-holes)
whole=("${no_holes[@]}" --within 5)
# QEMU with the devices given, its serial line the shell's. The guest's
# memory is the host's before the guest runs (-mem-prealloc). Without it
# the host finds a page when the guest first touches it, and where its
# own memory is in pieces it moves others out of the way first, however
# idle its processors are: the guest's processor stands still in a page
# fault, the kernel's lock held, for up to some hundred milliseconds, and
# a sound device plays its 40 ms round and round meanwhile (server-hda's
# tone was broken in 13 of 52 boots; with the memory there from the
# start, at the same time on the same host, in none of 52).
start() {
    rm -f "$work/input" "$work/monitor" "$work/qmp"
    mkfifo "$work/input"
    : > "$work/serial.txt"
    prompts=0
    qemu-system-x86_64 -machine q35 "${accel[@]}" -m 1G -mem-prealloc -smp 2 -cpu max -display none -monitor "unix:$work/monitor,server,nowait" -no-reboot \
        -qmp "unix:$work/qmp,server,nowait" -serial stdio -kernel "$image" "$@" < "$work/input" > "$work/serial.txt" 2>&1 &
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
# Whether that file holds a tone of $2 Hz for $3 ms (from $4 on:
# check_tone.py's options).
heard() {
    local found
    found=$(python3 tools/check_tone.py "${@:4}" "$(wav "$1")" "$2" "$3" 2>&1) || fail "$1: no tone of $2 Hz for $3 ms: $found"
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
    output > "$work/serial.now"
    if grep -E "^linux call: ($names) " "$work/serial.now" > "$work/linux_calls"; then
        fail "a call of the Linux layer: $(sort -u "$work/linux_calls" | to_end head -n 10)"
    fi
}

# The kernel's log as it is now, in $work/klog: after the boot the kernel
# writes its lines there and not on the serial line (a device plugged in
# or pulled out, what a driver has to say of a device).
read_log() {
    type_line 'cat /devices/klog'
    settle
    output | awk '/^brixOS: kernel at / { kept = "" } { kept = kept $0 "\n" } END { printf "%s", kept }' > "$work/klog"
}
# The same as `wait_for`, of the kernel's log: read again twice a second,
# for a quarter of a minute.
wait_for_log() {
    local tries=0 want=${2:-1}
    while read_log; (( $(grep -c -- "$1" "$work/klog" || true) < want )); do
        (( tries++ < 30 )) || fail "no \"$1\" (x$want) in the kernel's log"
        sleep 0.5
    done
}

written=1
# A phase that cannot run here ($2: what it lacks): it did not run.
skipped() {
    echo "skip $1: $2"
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
    type_line 'sound-tone 0 440 2000 & sleep 1; sound-tone 0 440 2000; echo "second $?"'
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

# A USB sound card: QEMU's usb-audio (USB Audio 1.0: 48000 Hz, two
# channels, 16 bits) on an xHCI controller. What the card is sent, QEMU
# writes down as the WAV file named $1 (at its own rate, 44100 Hz: the
# file says so); what follows are further arguments of QEMU.
#
# QEMU moves a packet of the card's every millisecond, and on a machine
# too busy for that the output runs dry ("N underruns"; the output that
# plays to nobody does not feel it). 420 tones of a second on a controller
# that interrupts, by how much of the machine was idle meanwhile: more
# than 70 %, no underrun in 302; less than 50 % (compilers, memory short),
# underruns in 31 of 48. An underrun on a machine that is not busy is a
# defect.
usb_card() {
    local name=$1
    shift
    start -device qemu-xhci,id=xhci -audiodev "wav,id=snd,path=$(wav "$name")" -device usb-audio,id=card,audiodev=snd,bus=xhci.0 "$@"
}
# What every boot of the phase ends with ($1: which boot, for the lines).
# The driver lost no packet: one that ended with an error, a service the
# controller missed and a card that takes none are lines of the kernel's
# log, "usb: /devices/sound/N: ...", and none is there since the boot or
# since a card last went (what was queued for a card that is pulled out
# is lost with it). The file QEMU writes cannot say it: a packet that
# never came is no silence in it.
usb_boot_ends() {
    read_log
    awk '/^usb: \/devices\/sound\/[0-9]* gone$/ { said = "" } /^usb: \/devices\/sound\/[0-9]*: / { said = said $0 "\n" } END { printf "%s", said }' "$work/klog" > "$work/lost"
    [[ ! -s $work/lost ]] || fail "$1: the driver about its packets: $(head -n 5 "$work/lost")"
    echo "ok   usb: $1: the driver lost no packet (none ended with an error, no service was missed, the card took them all)"
    no_linux_calls sound-tone
    echo "ok   usb: $1: sound-tone made no call of the kernel's Linux layer"
    stop
}
phase_usb() {
    local node='/devices/sound/0 (USB: QEMU USB Audio), 48000 Hz, 2 channels, 16 bits'
    local driver='^usb: /devices/sound/0 (xHCI slot [0-9]* if [0-9]* dci [0-9]*), 48000 Hz$'
    build_image

    # The tone. The card is brought up at the boot (usb.mlx's probe runs
    # until every port is at rest), so the driver's line and the sound
    # layer's are on the serial line; the name is "USB: " and the product
    # string QEMU's card reports.
    usb_card usb-tone
    wait_for "^sound: $node\$"
    wait_for "$driver"
    wait_for '^usb: xHCI [0-9]* ports, context size [0-9]*, interrupts by MSI-X$'
    echo "ok   usb: with QEMU's usb-audio on an xHCI controller (interrupts by MSI-X) the kernel has $node"
    # Two seconds of 440 Hz: 96000 frames, each in a packet the card was
    # sent (a millisecond of 48 frames each), and the output never ran dry
    # while the tone was written.
    type_line 'sound-tone 0 440 2000'
    wait_for '^sound-tone: 96000 frames, 0 underruns$'
    echo "ok   usb: sound-tone writes 2 s of 440 Hz a period at a time: 96000 frames played, 0 underruns"
    usb_boot_ends "the tone"
    heard usb-tone 440 2000 "${whole[@]}"

    # The card goes while it plays. The shell waits for the writer (wait
    # $!), so the writer's line is a line of its own and its exit status
    # is seen; two seconds into the tone the card is pulled out. Every
    # wait here has its deadline: a writer that hangs is a failure a
    # minute later, not a check that never ends.
    usb_card usb-again
    wait_for "$driver"
    type_line 'sound-tone 0 440 10000 &'
    type_line 'wait $!; echo "writer $?"'
    sleep 2
    monitor "device_del card"
    wait_for '^sound-tone: /devices/sound/0: peer_gone$'
    wait_for '^writer 1$'
    echo "ok   usb: the card pulled out while sound-tone plays through it: the writer ends by itself, \"/devices/sound/0: peer_gone\", exit 1"
    wait_for_log '^usb: /devices/sound/0 gone$'
    type_line 'sound-tone 0 440 100; echo "after $?"'
    wait_for '^sound-tone: /devices/sound/0: not_found$'
    wait_for '^after 1$'
    echo "ok   usb: the kernel says \"usb: /devices/sound/0 gone\"; the node went with the card (\"/devices/sound/0: not_found\", exit 1), and the shell answers"
    # It comes back: a card plugged in while the system runs. Its output
    # is /devices/sound/0 again, the lowest number without an output (the
    # old one was taken away when the card went). QEMU begins the WAV file
    # anew when a card opens it: it holds what this card played.
    monitor "device_add usb-audio,id=card2,audiodev=snd,bus=xhci.0"
    wait_for_log "$driver" 2
    wait_for_log "^sound: $node\$" 2
    type_line 'sound-tone 0 1130 1000'
    wait_for '^sound-tone: 48000 frames, 0 underruns$'
    echo "ok   usb: a card plugged in while the system runs is /devices/sound/0 again (the lowest number that is free); 1 s of 1130 Hz through it: 48000 frames played, 0 underruns"
    usb_boot_ends "pulled out and plugged in"
    heard usb-again 1130 1000 "${whole[@]}"

    # Two outputs in one machine: main.mlx looks for USB's devices before
    # it starts the output that plays to nobody, so the card has the
    # lower number. A second of 1130 Hz into the card while two seconds of
    # 440 Hz go to nobody. The long one is started first, in the background,
    # and the short one ends first: they played at the same time. Only the
    # short one is in what the card was sent.
    usb_card usb-two -device edu
    wait_for "^sound: $node\$"
    wait_for '^sound: /devices/sound/1 (none), 48000 Hz, 2 channels, 16 bits$'
    echo "ok   usb: with the card and QEMU's edu device the kernel has two outputs: /devices/sound/0 the card (USB is looked at first), /devices/sound/1 (none)"
    type_line 'sound-tone 1 440 2000 & sound-tone 0 1130 1000; echo "card $?"; wait $!; echo "nobody $?"'
    wait_for '^sound-tone: 48000 frames, 0 underruns$'
    wait_for '^sound-tone: 96000 frames, 0 underruns$'
    wait_for '^nobody 0$'
    wait_for '^card 0$'
    [[ $(output | grep -o '^sound-tone: [0-9]* frames' | tr -dc '0-9\n' | tr '\n' ' ') == '48000 96000 ' ]] || fail "the tone of 1 s did not end before the one of 2 s started ahead of it: they did not play at the same time"
    echo "ok   usb: 1 s of 1130 Hz through the card while 2 s of 440 Hz play to nobody: 48000 and 96000 frames played, 0 underruns each"
    usb_boot_ends "two outputs"
    heard usb-two 1130 1000 "${whole[@]}"

    # One holder: a second sound-tone while the first plays through the
    # card is told busy and ends with 1; the first plays on to its end
    # (the shell waits for it), and its tone is whole in the file.
    usb_card usb-held
    wait_for "$driver"
    type_line 'sound-tone 0 440 2000 & sleep 1; sound-tone 0 440 2000; echo "second $?"; wait $!; echo "first $?"'
    wait_for '^sound-tone: /devices/sound/0: busy$'
    wait_for '^second 1$'
    wait_for '^sound-tone: 96000 frames, 0 underruns$'
    wait_for '^first 0$'
    echo "ok   usb: a second sound-tone while one plays through the card: \"/devices/sound/0: busy\", exit 1; the first plays to its end (96000 frames, 0 underruns, exit 0)"
    usb_boot_ends "one holder"
    heard usb-held 440 2000 "${no_holes[@]}"

    # A controller that raises no interrupt (no MSI, no MSI-X): the
    # driver looks at it on the timer tick, a hundred times a second, and
    # keeps 24 packets queued ahead of the card instead of 8. (A stream
    # that begins before it has the frames for them has a hole at its start
    # in two tones of a hundred only: test 903 is what holds that.)
    usb_card usb-polled -global qemu-xhci.msi=off -global qemu-xhci.msix=off
    wait_for '^usb: xHCI [0-9]* ports, context size [0-9]*, polled$'
    wait_for "$driver"
    type_line 'sound-tone 0 440 2000'
    wait_for '^sound-tone: 96000 frames, 0 underruns$'
    echo "ok   usb: on a controller that is only polled (no MSI, no MSI-X: the timer tick serves it) the same tone: 96000 frames played, 0 underruns"
    usb_boot_ends "a polled controller"
    heard usb-polled 440 2000 "${whole[@]}"
}
# HD Audio: QEMU's ICH6 controller (intel-hda) with its output-only codec
# (hda-output), whose line out QEMU writes down as a WAV file. A boot for
# each tone that is listened to: the file is one boot's.
#
# The tone is in the file to its last frame, behind 40 ms of silence: the
# stream starts on a buffer of it, and goes on in silence after the
# writer let go (hda.mlx's LINGER_MS), because QEMU, as a card may, plays
# behind the position it says and drops what it took and had not yet
# played when its stream is stopped.
phase_hda() {
    build_image
    local line_out='^sound: /devices/sound/0 (Line out), 48000 Hz, 2 channels, 16 bits$'
    local how name controller
    # One tone, heard whole: by the controller's interrupt (a message),
    # then on a card that has none to send (msi=off): the kernel takes no
    # other interrupt of it, the tick alone carries the stream.
    for how in 'interrupts by MSI' polled; do
        if [[ $how == polled ]]; then name=hda-polled controller=intel-hda,msi=off; else name=hda-msi controller=intel-hda; fi
        start -audiodev "wav,id=snd,path=$(wav "$name")" -device "$controller" -device hda-output,audiodev=snd
        wait_for "^hda: controller [0-9a-f:.]* (4 output streams, $how), 1 codec\$"
        wait_for "$line_out"
        echo "ok   hda: with QEMU's intel-hda and its codec the kernel has the controller (4 output streams, $how) and /devices/sound/0 (Line out), 48000 Hz, 2 channels, 16 bits"
        type_line 'sound-tone 0 440 2000'
        wait_for '^sound-tone: 96000 frames, 0 underruns$'
        echo "ok   hda ($how): sound-tone writes 2 s of 440 Hz a period at a time: 96000 frames played, 0 underruns"
        no_linux_calls sound-tone
        echo "ok   hda ($how): sound-tone made no call of the kernel's Linux layer"
        stop
        heard "$name" 440 2000 "${whole[@]}"
        echo "ok   hda ($how): the card played the whole tone: 2 s of 440 Hz in what QEMU wrote down"
    done
    # Two outputs in one machine: the card's line out is 0 (HD Audio is
    # probed first), the output that plays to nobody 1. A tone into each
    # at the same time: each is counted as played, and the card played
    # its own alone.
    start -audiodev "wav,id=snd,path=$(wav hda-two)" -device edu -device intel-hda -device hda-output,audiodev=snd
    wait_for "$line_out"
    wait_for '^sound: /devices/sound/1 (none), 48000 Hz, 2 channels, 16 bits$'
    echo "ok   hda: with QEMU's edu device beside the card the kernel has /devices/sound/0 (Line out) and /devices/sound/1 (none)"
    type_line 'sound-tone 1 440 1000 & sound-tone 0 1130 1000; echo "line out $?"; wait $!; echo "nobody $?"'
    wait_for '^sound-tone: 48000 frames, 0 underruns$' 2
    wait_for '^line out 0$'
    wait_for '^nobody 0$'
    echo "ok   hda: 1 s of 1130 Hz into the line out and 1 s of 440 Hz into the output that plays to nobody at the same time: 48000 frames played, 0 underruns, each"
    no_linux_calls sound-tone
    echo "ok   hda (two outputs): sound-tone made no call of the kernel's Linux layer"
    stop
    heard hda-two 1130 1000 "${whole[@]}"
    echo "ok   hda: the card played the line out's tone, all of it, not the other output's: 1 s, strongest at 1130 Hz"
    # One holder: a second sound-tone while the first plays is told busy
    # and ends with 1; the first plays on, and the card played it as if
    # the second had not been. (The first one's line comes behind the
    # prompt that was there by then; a return gives the shell a prompt of
    # its own again.)
    start -audiodev "wav,id=snd,path=$(wav hda-busy)" -device intel-hda -device hda-output,audiodev=snd
    wait_for "$line_out"
    type_line 'sound-tone 0 440 2000 & sleep 1; sound-tone 0 1000 2000; echo "second $?"'
    wait_for '^sound-tone: /devices/sound/0: busy$'
    wait_for '^second 1$'
    wait_for 'sound-tone: 96000 frames, 0 underruns$'
    printf '\r' >&3
    echo "ok   hda: a second sound-tone while one plays: \"/devices/sound/0: busy\", exit 1; the first plays on (96000 frames, 0 underruns)"
    no_linux_calls sound-tone
    echo "ok   hda (one holder): sound-tone made no call of the kernel's Linux layer"
    stop
    heard hda-busy 440 2000 "${no_holes[@]}"
    echo "ok   hda: the card played the first tone, the second did not touch it: 2 s of 440 Hz"
}

# ---------------------------------------------------------------------------
# The sound server in a person's session.

# The account the parts log in (projects/brix/settings/users), its
# runtime directory, and a command of its session: as that user, with
# what sentinel gives a session (projects/desktop/login/session.mlx,
# environmentOf). The tone the check puts into the image.
person=1000
runtime=/temporary/users/$person
session="HOME=/users/brix USER=brix LOGNAME=brix PATH=/system/programs XDG_DATA_DIRS=/system/share XDG_RUNTIME_DIR=$runtime as $person:$person"
tone=/system/share/sounds/tone.wav

# Where the DejaVu font $1 is on this system (the places build.mlx's
# brixFont looks in): the greeter draws its card with two of them.
font_file() {
    local directory
    for directory in /usr/share/fonts/truetype/dejavu /usr/share/fonts/TTF /usr/share/fonts/dejavu /usr/share/fonts/dejavu-sans-fonts /usr/share/fonts/dejavu-sans-mono-fonts /usr/local/share/fonts; do
        [[ -f $directory/$1 ]] || continue
        echo "$directory/$1"
        return 0
    done
    return 1
}

# The boot image of the server's parts, built at the first one's start:
# brixOS with the login, the desktop and MLX Audio where build.mlx's
# images have them (BRIX_AUDIO_IMAGE: such an image itself), and the
# check's own four files: `as`, two seconds of 440 Hz ($tone: an image's
# files are under /system), the test of what resonance asks of its system
# (`resonance-system`), and the login's log on the console (sentinel's
# lines and its session's are waited for).
session_built=0
build_session_image() {
    image=$large/session.img
    (( session_built )) && return 0
    local brix=--target=x86_64-brixos settings=projects/brix/settings own pair pid pids=() keymap=()
    local service=$settings/share/dbus-1/services/org.mlx.Audio.service
    # MLX Audio's service file as the images have it: what the sound
    # server's own says (org.mlx.Audio.service.in), with brixOS's place
    # for programs.
    [[ -f $service ]] || fail "MLX Audio's service file for the image is not there: $service"
    mkdir -p "$work/session/bin"
    sed 's|@BINDIR@|/system/programs|' projects/desktop/audio/org.mlx.Audio.service.in | grep -v '^#' > "$work/session/service.in"
    grep -v '^#' "$service" | cmp -s - "$work/session/service.in" || fail "$service does not say what projects/desktop/audio/org.mlx.Audio.service.in says, with /system/programs for @BINDIR@"
    [[ -f $work/brix-image ]] || "$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
    "$compiler" --quiet $brix projects/brix/tools/as/main.mlx -o "$work/session/as"
    "$compiler" --quiet $brix tests/910_resonance_system_runtime.mlx -o "$work/session/resonance-system"
    python3 -B -c 'import sys; sys.path.insert(0, "tools"); import check_tone; check_tone.tone_file(sys.argv[1], 440, 2000)' "$work/session/tone.wav"
    sed -e '$a log = console' "$settings/init/services/login.service" > "$work/session/login.service"
    grep -q '^exec = sentinel ' "$work/session/login.service" || fail "login.service is not the shipped one"
    own=("as=$work/session/as" "resonance-system=$work/session/resonance-system" "share/sounds/tone.wav=$work/session/tone.wav" "settings/init/services/login.service=$work/session/login.service")
    if [[ -n ${BRIX_AUDIO_IMAGE:-} ]]; then
        [[ -f $BRIX_AUDIO_IMAGE ]] || fail "BRIX_AUDIO_IMAGE: no file $BRIX_AUDIO_IMAGE"
        "$work/brix-image" --add "$BRIX_AUDIO_IMAGE" "$image" "${own[@]}"
        session_built=1
        echo "ok   the server parts' boot image is $BRIX_AUDIO_IMAGE with the check's four files added"
        return 0
    fi
    # (Six compilers at a time: the kernel's alone takes 1.5 GB.)
    for pair in kernel=projects/brix/kernel/main.mlx flux=projects/shell/main.mlx impulse=projects/init/brixos.mlx impulsectl=projects/init/tool.mlx ignition=projects/desktop/splash/brixos.mlx \
        kepler=projects/desktop/compositor/main.mlx launch=projects/desktop/launcher/main.mlx orbit=projects/desktop/dock/main.mlx horizon=projects/desktop/topbar/main.mlx \
        synapse=projects/desktop/ipc/main.mlx sentinel=projects/desktop/login/main.mlx aurora=projects/desktop/greeter/main.mlx \
        resonance=projects/desktop/audio/main.mlx mlx-audio=projects/desktop/audio/tool.mlx sound-tone=projects/brix/tools/soundtone.mlx bin/cat=projects/coreutils/cat/main.mlx bin/ls=projects/coreutils/ls/main.mlx; do
        if [[ $pair == kernel=* ]]; then "$compiler" --quiet --target=x86_64-freestanding "${pair#*=}" -o "$work/session/kernel" &
        else "$compiler" --quiet $brix "${pair#*=}" -o "$work/session/${pair%%=*}" & fi
        pids+=($!)
        (( ${#pids[@]} < 6 )) && continue
        for pid in "${pids[@]}"; do wait "$pid" || fail "a program of the server parts' image did not compile"; done
        pids=()
    done
    for pid in "${pids[@]}"; do wait "$pid" || fail "a program of the server parts' image did not compile"; done
    if [[ -f /usr/share/X11/xkb/rules/evdev ]]; then
        "$compiler" --quiet projects/brix/tools/keymap/main.mlx -o "$work/brix-keymap"
        "$work/brix-keymap" us "$work/session/us.xkb"
        keymap=("settings/keyboard/us.xkb=$work/session/us.xkb")
    fi
    "$work/brix-image" "$work/session/kernel" "$image" \
        "flux=$work/session/flux" "impulse=$work/session/impulse" "impulsectl=$work/session/impulsectl" "ignition=$work/session/ignition" \
        "kepler=$work/session/kepler" "launch=$work/session/launch" "orbit=$work/session/orbit" "horizon=$work/session/horizon" \
        "synapse=$work/session/synapse" "sentinel=$work/session/sentinel" "aurora=$work/session/aurora" \
        "resonance=$work/session/resonance" "mlx-audio=$work/session/mlx-audio" "sound-tone=$work/session/sound-tone" \
        "share/dbus-1/services/org.mlx.Audio.service=$service" \
        "settings/users=$settings/users" "settings/groups=$settings/groups" "settings/shadow=$settings/shadow" \
        "share/wayland-sessions/brix.desktop=$settings/share/wayland-sessions/brix.desktop" \
        "settings/init/services/serial-shell.service=$settings/init/services/serial-shell.service" \
        "settings/init/services/ipcd.service=$settings/init/services/ipcd.service" \
        "${keymap[@]}" "fonts/DejaVuSansMono.ttf=$(font_file DejaVuSansMono.ttf)" "fonts/DejaVuSans.ttf=$(font_file DejaVuSans.ttf)" \
        "${own[@]}" "$work/session/bin/"
    session_built=1
    echo "ok   the kernel, the login, the desktop, resonance, mlx-audio and a boot image with MLX Audio's service file build"
}

# A command line typed into the serial shell and awaited: what it printed
# is in $work/out, its last line "exit N" (its status), and `took` says
# how long it ran, in milliseconds (from the line's start to its end as
# the serial line shows them, looked at ten times a second: the typing is
# not in it). Unlike type_line this counts no prompts: in a session other
# programs write to the console as well (the login), and a line of theirs
# behind a prompt hides it.
commands=0
took=0
run() {
    local separator=";" began tries=0
    commands=$((commands + 1))
    # (A command put in the background ends with its "&", not a ";".)
    [[ $1 == *"&" ]] && separator=""
    # (Written into a QEMU that ended, the line would end this script
    # without a word.)
    kill -0 "$qemu_pid" 2> /dev/null || fail "QEMU ended before \"$1\""
    printf '%s\r' "echo @@ $commands; $1$separator echo exit \$?; echo @@ $commands ended" >&3
    wait_for "^@@ $commands\$"
    began=$(date +%s%N)
    wait_for "^@@ $commands ended\$"
    took=$(( ($(date +%s%N) - began) / 1000000 ))
    output > "$work/serial.now"
    sed -n "/^@@ $commands\$/,/^@@ $commands ended\$/p" "$work/serial.now" | sed '1d;$d' | grep -v '^$' > "$work/out" || true
    # (The next line is typed once the shell asks for it.)
    until sed -n "/^@@ $commands ended\$/,\$p" "$work/serial.now" > "$work/after" && grep -q '^root@brix:[^#]*# ' "$work/after"; do
        (( tries++ < 100 )) || fail "no prompt after \"$1\""
        sleep 0.05
        output > "$work/serial.now"
    done
}
# What the command run last printed, in one line (for a failure's message).
printed() { tr '\n' ';' < "$work/out"; }

# The greeter has the keyboard, the account brix logs in (its password
# typed through QEMU's monitor, as tools/check_brix_login.sh types it),
# and the session's compositor runs as brix. (A line of the login may
# stand behind the shell's prompt: not anchored at its start.)
log_in() {
    local tries=0
    wait_for '^root@brix:[^#]*# '
    wait_for 'login: greeter started$'
    # (The system's bus names the greeter once it is connected; its log
    # is a file.)
    while :; do
        run 'cat /temporary/logs/ipcd.log'
        grep -q '^ipc: :1\.[0-9]* is aurora (mlx)$' "$work/out" && break
        (( tries++ < 100 )) || fail "the greeter did not come to the system's bus"
        sleep 0.2
    done
    # (The greeter's compositor, whose log is a file too, says when it has
    # given the greeter's window the keyboard, by the window's title; the
    # password's field has the focus from the greeter's first event on.)
    tries=0
    while :; do
        run 'cat /temporary/users/greeter/.config/mlx/compositor.log'
        grep -q '^focus: \(Login\|Anmeldung\)$' "$work/out" && break
        (( tries++ < 100 )) || fail "the greeter's window did not get the keyboard"
        sleep 0.2
    done
    monitor "sendkey b" "sendkey r" "sendkey i" "sendkey x" "sendkey ret"
    wait_for 'login: session started$'
    wait_for 'kepler: logging to /users/brix/'
    # (The desktop's programs come to the session's bus, whose lines are
    # on the console: a command typed meanwhile has them in the middle of
    # what it prints.)
    local program
    tries=0
    for program in launch orbit horizon; do
        until output | to_end grep -q "ipc: live: $program ([0-9]*) registered"; do
            (( tries++ < 100 )) || fail "$program did not come to the session's bus in 20 s (a session without a bus of its own?)"
            sleep 0.2
        done
    done
}

# The session's bus, for the part $1: the person's own, at
# $XDG_RUNTIME_DIR/bus, started by the login with the session.
session_bus() {
    bus_said "ipc: listening at unix:path=$runtime/bus\$"
    run "ls $runtime/bus"
    grep -q '^exit 0$' "$work/out" || fail "$1: the session has no bus of its own: $(printed)"
    echo "ok   $1: the session has its bus, $runtime/bus"
}
# Waits (20 s and more) for a line the session's bus says (its --verbose
# lines, "ipc: ..."), $1 a regular expression. The bus writes where the
# login does, on the console (the check's login.service); a line of it may
# stand behind a prompt: no "^" before it.
bus_said() {
    local tries=0
    while :; do
        output > "$work/serial.now"
        grep -q -- "$1" "$work/serial.now" && return 0
        (( tries++ < 100 )) || fail "the session's bus did not say \"$1\""
        sleep 0.2
    done
}

# The kernel's log, read through `run`, names no call of the Linux layer
# by one of the programs given (no_linux_calls's question, where the
# console has other writers).
native() {
    local names
    run 'cat /devices/klog'
    grep -q '^brixOS: kernel at ' "$work/out" || fail "the kernel's log was not read"
    names=$(IFS='|'; echo "$*")
    if grep -E "^linux call: ($names) " "$work/out" > "$work/linux_calls"; then
        fail "a call of the Linux layer: $(sort -u "$work/linux_calls" | to_end head -n 10)"
    fi
}

# One part, $1: brixOS with the QEMU options from $4 on, whose sound
# output is named $2 (a basic regular expression); $3 names the WAV file
# QEMU's sound device writes ("" where nothing is written down).
server_part() {
    local part=$1 name=$2 written_down=$3 listed
    shift 3
    if [[ -z ${BRIX_AUDIO_IMAGE:-} ]] && ! { font_file DejaVuSansMono.ttf && font_file DejaVuSans.ttf; } > /dev/null; then
        skipped "$part" "no DejaVu fonts for the greeter (looked where build.mlx's brixFont looks)"
        return 0
    fi
    build_session_image
    start "$@"
    log_in
    echo "ok   $part: brixOS boots to the greeter, brix logs in, the session's compositor runs"
    # What plays at the machine is for who sits at it: the login gave the
    # outputs to the person (node_own), theirs alone to open.
    run 'ls -l /devices/sound'
    grep -q '^crw------- 1 brix brix .* [0-7]$' "$work/out" || fail "$part: no sound output is brix's alone: $(printed)"
    echo "ok   $part: the sound outputs are the logged-in person's ($(grep -c '^crw------- 1 brix brix ' "$work/out") in /devices/sound, brix's alone to open)"
    # MLX Audio in the image: the server, its tool, and the service file
    # where a session's bus looks (XDG_DATA_DIRS=/system/share).
    run 'ls /system/programs/resonance /system/programs/mlx-audio /system/share/dbus-1/services/org.mlx.Audio.service'
    grep -q '^exit 0$' "$work/out" || fail "$part: the image lacks MLX Audio (resonance, mlx-audio, its service file): $(printed)"
    run 'cat /system/share/dbus-1/services/org.mlx.Audio.service'
    grep -q '^Exec=/system/programs/resonance$' "$work/out" || fail "$part: the image's service file does not start /system/programs/resonance: $(printed)"
    echo "ok   $part: the image holds resonance, mlx-audio and MLX Audio's service file, /system/share/dbus-1/services/org.mlx.Audio.service"
    run "as 65534:65534 sound-tone 0 440 200"
    grep -q '^sound-tone: /devices/sound/0: denied$' "$work/out" && grep -q '^exit 1$' "$work/out" || fail "$part: sound-tone, run as another user, was not refused /devices/sound/0: $(printed)"
    echo "ok   $part: a program run as another user may not open /devices/sound/0: \"denied\", exit 1"
    session_bus "$part"
    bus_said 'ipc: starting org.mlx.Audio: /system/programs/resonance$'
    echo "ok   $part: the session's bus starts MLX Audio from the image's service file: /system/programs/resonance"
    run "$session mlx-audio status"
    cp "$work/out" "$work/status"
    grep -q '^control = 1$' "$work/status" || fail "$part: mlx-audio status was not answered by the sound server: $(printed)"
    (( took <= 5000 )) || fail "$part: mlx-audio status took $took ms, more than 5 s"
    echo "ok   $part: mlx-audio status, typed for the session, is answered by resonance within 5 s (about $took ms)"
    native resonance mlx-audio sound-tone synapse
    echo "ok   $part: so far (the server's start, a status) resonance, mlx-audio, sound-tone and the bus (synapse) made no call of the kernel's Linux layer"
    # The output it plays to, by its name: /devices/sound/0, which the
    # server's list has as brix:0. (That it is held is the next question's.)
    listed=$(grep "^device = p"$'\t'"brix:0"$'\t'"$name" "$work/status") || fail "$part: mlx-audio status names no output brix:0 \"$name\": $(tr '\n' ';' < "$work/status")"
    grep -q '^output = auto$' "$work/status" && grep -q '^playing = brix:0$' "$work/status" || fail "$part: mlx-audio status does not say that auto plays to brix:0: $(tr '\n' ';' < "$work/status")"
    echo "ok   $part: mlx-audio status names the output that auto plays to: $(tr '\t' ' ' <<< "$listed")"
    grep -q '^output-problem = *$' "$work/status" || fail "$part: the server has a problem with its output: $(grep '^output-problem' "$work/status")"
    # The server holds it: the person's own program, which may open it,
    # is told so.
    run "$session sound-tone 0 440 200"
    grep -q '^sound-tone: /devices/sound/0: busy$' "$work/out" && grep -q '^exit 1$' "$work/out" || fail "$part: the server does not hold /devices/sound/0 (sound-tone, run as brix, was not told \"busy\"): $(printed)"
    echo "ok   $part: the server holds /devices/sound/0: sound-tone, run as the person, is told \"busy\", exit 1"
    run "$session mlx-audio play $tone"
    grep -q '^exit 0$' "$work/out" || fail "$part: mlx-audio play failed: $(printed)"
    (( took <= 5000 )) || fail "$part: mlx-audio play of 2 s of sound took $took ms, more than 5 s"
    echo "ok   $part: mlx-audio play of 2 s of 440 Hz returns within 5 s (about $took ms)"
    # (The prompt is there a moment before the stream has ended for the
    # server, which counts the output's gaps for as long as a stream
    # plays: what is typed at once is typed into the tone, the head says
    # what comes of that. The count is of the whole tone all the same.)
    sleep 0.5
    run "$session mlx-audio status"
    grep -q '^underruns = 0$' "$work/out" || fail "$part: mlx-audio status after the tone does not say \"underruns = 0\": $(printed)"
    echo "ok   $part: after the tone mlx-audio status says underruns = 0"
    # (The bus as well: finding the service file and the direct channel
    # between the tool and the server are its part of this.)
    native resonance mlx-audio sound-tone synapse
    echo "ok   $part: resonance, mlx-audio, sound-tone and the bus (synapse) made no call of the kernel's Linux layer"
    if [[ $part == server-null ]]; then
        # What resonance asks of the system it runs on, asked in brixOS
        # itself: its timers against brixOS's clock, and what it answers
        # differently there. The test's own number for "every check held"
        # is 13; any other is that of the check that did not.
        run resonance-system
        grep -q '^exit 13$' "$work/out" || fail "$part: tests/910_resonance_system_runtime.mlx did not end with 13 in brixOS: $(printed)"
        (( took <= 1000 )) || fail "$part: tests/910_resonance_system_runtime.mlx took $took ms, more than a second"
        echo "ok   $part: what resonance asks of its system holds in brixOS: tests/910_resonance_system_runtime.mlx ends with 13 within a second (about $took ms)"
    fi
    stop
    [[ -z $written_down ]] || heard "$written_down" 440 2000 "${whole[@]}"
}

phase_server_null() { server_part server-null 'none' "" -device edu; }
phase_server_usb() {
    if [[ ! -f projects/brix/kernel/usbaudio.mlx ]]; then
        skipped server-usb "no USB sound driver in the tree (projects/brix/kernel/usbaudio.mlx)"
        return 0
    fi
    server_part server-usb 'USB: ' server-usb -device qemu-xhci,id=xhci -audiodev "wav,id=snd,path=$(wav server-usb)" -device usb-audio,audiodev=snd,bus=xhci.0
}
phase_server_hda() {
    if [[ ! -f projects/brix/kernel/hda.mlx ]]; then
        skipped server-hda "no HD Audio driver in the tree (projects/brix/kernel/hda.mlx)"
        return 0
    fi
    server_part server-hda 'Line out' server-hda -device intel-hda -audiodev "wav,id=snd,path=$(wav server-hda)" -device hda-output,audiodev=snd
}
# Voyager's sound has a script of its own, which says "skip: REASON" where
# it cannot run (no /dev/kvm, no projects/webkit/upstream) and exits 0.
phase_voyager() {
    local built=mlx-out/bin/brix/brix.img reason
    if [[ ! -f $built ]]; then
        skipped voyager "no boot image with Voyager.app ($built: ./mlx build brix)"
        return 0
    fi
    # (The serial line `fail` prints is that check's, not the phase's
    # before.)
    rm -f "$work/serial.txt"
    if ! tools/check_brix_voyager_sound.sh --keep "$work/voyager-kept" | tee "$work/voyager"; then
        if [[ -f $work/voyager-kept/serial.txt ]]; then cp "$work/voyager-kept/serial.txt" "$work/serial.txt"; fi
        fail "voyager: tools/check_brix_voyager_sound.sh did not pass: its lines above say where"
    fi
    reason=$(sed -n 's/^skip: //p' "$work/voyager")
    if [[ -n $reason ]]; then skipped voyager "$reason"; else image_note=" (voyager with $built of $(date -r "$built" '+%Y-%m-%d %H:%M'))"; fi
}

ran=()
image_note=
for phase in "${chosen[@]}"; do
    written=1
    "phase_${phase//-/_}"
    (( written )) && ran+=("$phase")
done
if (( ${#ran[@]} == 0 )); then
    echo "skip: no phase of brixOS's sound ran"
    exit 0
fi
echo "PASS brixOS's sound: ${ran[*]}$image_note"
