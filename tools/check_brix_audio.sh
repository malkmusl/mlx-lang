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
#   server-null  the sound server (resonance) in a person's session, on
#                the output that plays to nobody: `mlx-audio status`
#                names the output, `mlx-audio play` of a tone ends in
#                time and leaves no underrun, no call of the kernel's
#                Linux layer by the server, its tool or the bus
#   server-usb   the same on a USB sound card, and the tone is in what
#                QEMU's card played (skipped while the tree has no
#                projects/brix/kernel/usbaudio.mlx)
#   server-hda   the same on HD Audio (skipped while the tree has no
#                projects/brix/kernel/hda.mlx)
#   server       the three server parts
#   voyager      Voyager's sound through the sound server        (not written yet)
#
# The server's parts boot brixOS with the login and the desktop, log the
# account brix in (the password typed through QEMU's monitor) and type
# into the serial shell, which is root's, what a program of the session
# would run: as brix (the tool `as`) with the session's environment. The
# sound server is MLX Audio's own, started by the session's bus from the
# image's service file (/system/share/dbus-1/services). BRIX_AUDIO_IMAGE
# names a boot image made elsewhere to boot instead of one built here
# (build.mlx's: `./mlx build brix-lean.img`, then
# BRIX_AUDIO_IMAGE=mlx-out/bin/brix/brix-lean.img): the check adds its own
# three files to a copy of it (`as`, the tone, the login's log on the
# console) and so shows what that image holds.
#
# STAND-IN, until the login starts a person's session under a bus of its
# own (sentinel: `synapse --start org.mlx.Audio --run PROGRAM`): where
# the session has no bus, `session_bus` below starts one the way the
# login will, as brix at $XDG_RUNTIME_DIR/bus. It looks first: once the
# session has its bus, nothing is started here.
#
# How a phase is added: write its function, `phase_NAME` (a `-` in the
# name is a `_` in the function's), in place of its stub below. In it:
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
# - A phase in a person's session (the server's parts, `server_part`):
#   `build_session_image`, `start`, `log_in`, then `run COMMAND` for
#   every line typed (what it printed is $work/out, with "exit N" last;
#   `$session COMMAND` runs it as the person), `session_bus` and
#   `bus_said REGEX` for the session's bus, `native PROGRAM ...` for the
#   kernel's log.
set -euo pipefail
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
    else compiler=$argument; fi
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
    # Two seconds of 440 Hz: 96000 frames, each taken by the device, which
    # never found too few.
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
    # the 336 and plays them, which is the one underrun the record says.
    type_line 'sound-tone 0 1000 257; echo "third $?"'
    wait_for '^sound-tone: 12336 frames, 1 underruns$'
    wait_for '^third 0$'
    echo "ok   null: the output is free again once its holder ended; a tone that ends inside a period is played to its last frame (12336 frames, the one underrun of its end)"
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
# check's own three files: `as`, two seconds of 440 Hz ($tone: an image's
# files are under /system), and the login's log on the console
# (sentinel's lines and its session's are waited for).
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
    python3 -B -c 'import sys; sys.path.insert(0, "tools"); import check_tone; check_tone.tone_file(sys.argv[1], 440, 2000)' "$work/session/tone.wav"
    sed -e '$a log = console' "$settings/init/services/login.service" > "$work/session/login.service"
    grep -q '^exec = sentinel ' "$work/session/login.service" || fail "login.service is not the shipped one"
    own=("as=$work/session/as" "share/sounds/tone.wav=$work/session/tone.wav" "settings/init/services/login.service=$work/session/login.service")
    if [[ -n ${BRIX_AUDIO_IMAGE:-} ]]; then
        [[ -f $BRIX_AUDIO_IMAGE ]] || fail "BRIX_AUDIO_IMAGE: no file $BRIX_AUDIO_IMAGE"
        "$work/brix-image" --add "$BRIX_AUDIO_IMAGE" "$image" "${own[@]}"
        session_built=1
        echo "ok   the server parts' boot image is $BRIX_AUDIO_IMAGE with the check's three files added"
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
    until sed -n "/^@@ $commands ended\$/,\$p" "$work/serial.now" | grep -q '^root@brix:[^#]*# '; do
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
}

# The session's bus, for the part $1: the person's own, at
# $XDG_RUNTIME_DIR/bus.
#
# STAND-IN, until the login starts a person's session under a bus of its
# own (sentinel, `synapse --start org.mlx.Audio --run PROGRAM` as the
# person): where nothing is at that path, a bus is started here the same
# way, as brix with the session's environment, the sound server with it.
# Its lines go to a file ($bus_log), so that they do not fall into what
# the commands typed here print. A session that has its bus is left
# alone: nothing is started then, and $bus_log stays empty.
bus_log=
has_bus() {
    run "ls $runtime/bus"
    grep -q '^exit 0$' "$work/out"
}
session_bus() {
    bus_log=
    if has_bus; then
        echo "ok   $1: the session has its bus, $runtime/bus"
        return 0
    fi
    bus_log=/temporary/session-bus.log
    run "$session synapse --verbose --start org.mlx.Audio > $bus_log 2>&1 &"
    bus_said "^ipc: listening at unix:path=$runtime/bus\$"
    echo "ok   $1: a stand-in (the session has no bus of its own yet): a bus started as brix with the session's environment listens at $runtime/bus"
}
# Waits (20 s and more) for a line the session's bus says (its --verbose
# lines, "ipc: ..."), $1 a regular expression. Where the bus writes: the
# console, for a bus the login started (the check's login.service logs
# there; a line may stand behind a prompt, so the expression's "^" is
# dropped); the stand-in's file. The one place to change when a session's
# bus logs elsewhere.
bus_said() {
    local tries=0
    while :; do
        if [[ -n $bus_log ]]; then
            run "cat $bus_log"
            grep -q -- "$1" "$work/out" && return 0
        else
            output > "$work/serial.now"
            grep -q -- "${1#^}" "$work/serial.now" && return 0
        fi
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
        fail "a call of the Linux layer: $(sort -u "$work/linux_calls" | head -n 10)"
    fi
}

# One part, $1: brixOS with the QEMU options from $4 on, whose sound
# output is named $2 (a basic regular expression); $3 names the WAV file
# QEMU's sound device writes ("" where nothing is written down).
server_part() {
    local part=$1 name=$2 written_down=$3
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
    if [[ -z $written_down ]] && ! has_bus; then
        # A program of the person's plays to the output itself: only
        # while no server holds it (a session with a bus of its own has
        # the server from its start: this falls away with the stand-in),
        # and not where QEMU writes the sound down (the server's tone is
        # alone there).
        run "$session sound-tone 0 440 200"
        grep -q '^sound-tone: 9600 frames, 0 underruns$' "$work/out" && grep -q '^exit 0$' "$work/out" || fail "$part: sound-tone, run as brix, did not play to /devices/sound/0: $(printed)"
        echo "ok   $part: a program run as the person opens /devices/sound/0 and plays (sound-tone: 9600 frames, 0 underruns)"
    fi
    session_bus "$part"
    bus_said '^ipc: starting org.mlx.Audio: /system/programs/resonance$'
    echo "ok   $part: the session's bus starts MLX Audio from the image's service file: /system/programs/resonance"
    run "$session mlx-audio status"
    cp "$work/out" "$work/status"
    grep -q '^control = 1$' "$work/status" || fail "$part: mlx-audio status was not answered by the sound server: $(printed)"
    (( took <= 5000 )) || fail "$part: mlx-audio status took $took ms, more than 5 s"
    echo "ok   $part: mlx-audio status, typed for the session, is answered by resonance within 5 s (about $took ms)"
    native resonance mlx-audio sound-tone synapse
    echo "ok   $part: so far (the server's start, a status) resonance, mlx-audio, sound-tone and the bus (synapse) made no call of the kernel's Linux layer"
    # The output it plays to, by its name.
    grep -q "^\(output\|device = p\).*$name" "$work/status" || fail "$part: mlx-audio status names no output \"$name\": $(tr '\n' ';' < "$work/status")"
    echo "ok   $part: mlx-audio status names the output: $(grep "^\(output\|device = p\).*$name" "$work/status" | head -n 1 | tr '\t' ' ')"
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
    run "$session mlx-audio status"
    grep -q '^underruns = 0$' "$work/out" || fail "$part: mlx-audio status after the tone does not say \"underruns = 0\": $(printed)"
    echo "ok   $part: after the tone mlx-audio status says underruns = 0"
    # (The bus as well: finding the service file and the direct channel
    # between the tool and the server are its part of this.)
    native resonance mlx-audio sound-tone synapse
    echo "ok   $part: resonance, mlx-audio, sound-tone and the bus (synapse) made no call of the kernel's Linux layer"
    stop
    [[ -z $written_down ]] || heard "$written_down" 440 2000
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
phase_voyager() { not_written voyager; }

ran=()
for phase in "${chosen[@]}"; do
    written=1
    "phase_${phase//-/_}"
    (( written )) && ran+=("$phase")
done
echo "PASS brixOS's sound: ${ran[*]:-nothing}"
