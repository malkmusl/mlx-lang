#!/usr/bin/env bash
# brixOS's session end, from the desktop down to the kernel, all native:
# the top bar's session menu (projects/desktop/topbar/session.mlx: Log
# Out, Restart, Shut Down, each asking first) tells the compositor on
# the bar's channel; a log out ends the session and sentinel starts the
# greeter again; for a restart or a shut down the compositor asks
# sentinel (org.mlx.Login.Restart and PowerOff on the system bus, MLXIPC's
# own format), which asks the bus who calls (the kernel names the
# program and its user to the bus: channel_peer) and does it only for the
# user who holds the seat, then has impulse end the system (its control,
# which only the system may write); the kernel powers the machine off by
# ACPI's S5 (the FADT's PM1 control, the DSDT's \_S5) or resets it (the
# FADT's reset register, port 0xCF9). The greeter (aurora) has the same
# two under its card.
#
# A person's session has its bus: sentinel starts the session's program
# under a synapse of the session's own (projects/desktop/login/session.mlx:
# synapse --run kepler, as the person, at $XDG_RUNTIME_DIR/bus), the
# desktop's programs are on it, what the launcher starts has its address,
# and it ends with the session: after a log out nothing of it is left, and
# the next session has another. MLX Audio starts with the session where the
# system has its service file, and is not spoken of where it has none: this
# image has no sound server, and a stand-in's file is put there between the
# first two sessions. When the bus ends before the desktop under it (it is
# killed in the second session), sentinel ends that desktop before it starts
# the greeter.
#
# Two machines: QEMU's q35 (its tables name a reset register), started
# with -no-reboot, restarted from the greeter (QEMU ends at the reset);
# and QEMU's pc without -no-reboot, where a log out brings the greeter
# back, a restart from the session menu resets the machine into a second
# boot, and a shut down from the menu ends QEMU by itself. The pointer is
# moved and clicked through QEMU's monitor, which also dumps the screen
# and types the password.
#
#   tools/check_brix_session.sh [compiler]
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
# DejaVu lives in different places per distribution (Debian and Ubuntu;
# Arch), the same bytes wherever it is (build.mlx, brixFont).
fonts=/usr/share/fonts/truetype/dejavu
[[ -f $fonts/DejaVuSans.ttf ]] || fonts=/usr/share/fonts/TTF
if ! command -v qemu-system-x86_64 > /dev/null; then
    echo "skip: no qemu-system-x86_64"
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
fail() { echo "FAIL $1" >&2; [[ -f "$work/serial.txt" ]] && cat -v "$work/serial.txt" | tail -n 40 >&2; exit 1; }

brix=--target=x86_64-brixos
mkdir -p "$work/bin" "$work/services"
"$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$work/kernel"
"$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
"$compiler" --quiet $brix projects/shell/main.mlx -o "$work/flux"
"$compiler" --quiet $brix projects/init/brixos.mlx -o "$work/impulse"
"$compiler" --quiet $brix projects/init/tool.mlx -o "$work/impulsectl"
"$compiler" --quiet $brix projects/desktop/splash/brixos.mlx -o "$work/ignition"
"$compiler" --quiet $brix projects/desktop/compositor/main.mlx -o "$work/kepler"
"$compiler" --quiet $brix projects/desktop/terminal/main.mlx -o "$work/vector"
"$compiler" --quiet $brix projects/desktop/launcher/main.mlx -o "$work/launch"
"$compiler" --quiet $brix projects/desktop/dock/main.mlx -o "$work/orbit"
"$compiler" --quiet $brix projects/desktop/topbar/main.mlx -o "$work/horizon"
"$compiler" --quiet $brix projects/desktop/ipc/main.mlx -o "$work/synapse"
"$compiler" --quiet $brix projects/desktop/login/main.mlx -o "$work/sentinel"
"$compiler" --quiet $brix projects/desktop/greeter/main.mlx -o "$work/aurora"
# What a program of the desktop does to ask for a restart or a power off,
# as a command (the serial shell runs it: root, without the seat).
"$compiler" --quiet $brix projects/brix/tools/powerask/main.mlx -o "$work/bin/powerask"
keymap=()
if [[ -f /usr/share/X11/xkb/rules/evdev ]]; then
    "$compiler" --quiet projects/brix/tools/keymap/main.mlx -o "$work/brix-keymap"
    "$work/brix-keymap" us "$work/us.xkb"
    keymap=("settings/keyboard/us.xkb=$work/us.xkb")
fi
for program in cat ls mkdir printenv sleep; do
    "$compiler" --quiet $brix "projects/coreutils/$program/main.mlx" -o "$work/bin/$program"
done
# Who runs, as whom and whose child (brixOS has no ps of its own).
"$compiler" --quiet $brix tests/support/brix_processes.mlx -o "$work/bin/ps"
# An app that prints its environment: what a program the launcher starts
# in the session is given (its output is the session's, the compositor's
# log).
mkdir "$work/Environment.app"
printf '[Desktop Entry]\nType=Application\nName=Environment\nExec=printenv\n' > "$work/Environment.app/app.ini"

cp projects/brix/settings/init/services/serial-shell.service "$work/services/"
# The bus and the login as shipped, their logs on the serial console
# (--verbose on the bus: which app may use which permission).
sed -e 's/^exec = synapse /exec = synapse --verbose /' -e '$a log = console' \
    projects/brix/settings/init/services/ipcd.service > "$work/services/ipcd.service"
grep -q '^exec = synapse --verbose ' "$work/services/ipcd.service" || fail "ipcd.service is not the shipped one"
sed -e '$a log = console' \
    projects/brix/settings/init/services/login.service > "$work/services/login.service"
grep -q '^exec = sentinel --verbose ' "$work/services/login.service" || fail "login.service is not the shipped one"

entries=()
for service in "$work"/services/*.service; do entries+=("settings/init/services/$(basename "$service")=$service"); done
"$work/brix-image" "$work/kernel" "$work/brix.img" \
    "flux=$work/flux" "impulse=$work/impulse" "impulsectl=$work/impulsectl" "ignition=$work/ignition" \
    "kepler=$work/kepler" "vector=$work/vector" "launch=$work/launch" "orbit=$work/orbit" "horizon=$work/horizon" \
    "synapse=$work/synapse" "sentinel=$work/sentinel" "aurora=$work/aurora" \
    "settings/users=projects/brix/settings/users" "settings/groups=projects/brix/settings/groups" "settings/shadow=projects/brix/settings/shadow" \
    "share/wayland-sessions/brix.desktop=projects/brix/settings/share/wayland-sessions/brix.desktop" \
    "share/apps/Vector.app/app.ini=projects/desktop/apps/Vector.app/app.ini" \
    "share/apps/Vector.app/icon.png=projects/desktop/apps/Vector.app/icon.png" \
    "share/apps/Environment.app/app.ini=$work/Environment.app/app.ini" \
    "${keymap[@]}" "fonts/DejaVuSansMono.ttf=$fonts/DejaVuSansMono.ttf" "fonts/DejaVuSans.ttf=$fonts/DejaVuSans.ttf" \
    "${entries[@]}" "$work/bin/"
echo "ok   the kernel, the desktop, synapse, sentinel, aurora and a boot image with the bus and login services build"

# The QEMU monitor on a socket: screen dumps, keys, the mouse.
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
# Of the screen now: how many pixels of the kind $1 the rectangle $2 $3
# (its left top) $4 $5 (its width and height) holds. light: text and
# symbols on the dark panels (every part above 170); blue: the button
# that does what a question asks (the accent colour).
pixels() {
    rm -f "$work/screen.ppm"
    monitor "screendump $work/screen.ppm"
    python3 - "$work/screen.ppm" "$@" <<'PY'
import sys, time
for _ in range(20):
    try:
        data = open(sys.argv[1], "rb").read()
        parts = data.split(b"\n", 3)
        width, height = map(int, parts[1].split())
        pixels = parts[3]
        if len(pixels) >= width * height * 3: break
    except (OSError, IndexError, ValueError):
        pass
    time.sleep(0.1)
else:
    print(0)
    sys.exit(0)
kind = sys.argv[2]
left, top, wide, high = map(int, sys.argv[3:7])
count = 0
for y in range(top, min(top + high, height)):
    row = y * width * 3
    for x in range(left, min(left + wide, width)):
        i = row + x * 3
        r, g, b = pixels[i], pixels[i + 1], pixels[i + 2]
        if kind == "light" and r > 170 and g > 170 and b > 170: count += 1
        if kind == "blue" and b > 150 and b - r > 60: count += 1
print(count)
PY
}
# Whether the rectangle $2 $3 $4 $5 comes to hold more than $6 pixels of
# the kind $1 within $7 looks (a third of a second apart); `seen`: how
# many it held at the last look.
seen=0
appears() {
    local i
    for (( i = 0; i < $7; i++ )); do
        seen=$(pixels "$1" "$2" "$3" "$4" "$5")
        (( seen > $6 )) && return 0
        kill -0 "$qemu_pid" 2> /dev/null || fail "QEMU ended"
        sleep 0.3
    done
    return 1
}
# Waits until it does ($1 says what that is).
wait_pixels() {
    local what=$1
    shift
    appears "$@" 100 || fail "$what is not on the screen ($seen $1 pixels at $2,$3 in $4x$5)"
}
# The pointer at $1 $2 of the screen, whatever it was at: into the top
# left corner (the compositor keeps it on the screen), then out to there
# in steps the PS/2 mouse's packets hold.
pointer() {
    local x=$1 y=$2 moves=("mouse_move -250 -250" "mouse_move -250 -250" "mouse_move -250 -250" "mouse_move -250 -250" "mouse_move -250 -250")
    while (( x > 0 || y > 0 )); do
        local dx=$(( x > 200 ? 200 : x )) dy=$(( y > 200 ? 200 : y ))
        moves+=("mouse_move $dx $dy")
        x=$(( x - dx ))
        y=$(( y - dy ))
    done
    monitor "${moves[@]}"
    sleep 0.3
}
click() {
    pointer "$1" "$2"
    monitor "mouse_button 1" "mouse_button 0"
    sleep 0.8
}
# A click at $2 $3 that makes the rectangle $5 $6 $7 $8 hold more than $9
# pixels of the kind $4 ($1 says what that is); clicked again when it
# does not (a click that came before the program looked is lost), three
# times at most.
click_for() {
    local what=$1 x=$2 y=$3
    shift 3
    for (( try = 0; try < 3; try++ )); do
        click "$x" "$y"
        appears "$@" 15 && return 0
    done
    fail "$what is not on the screen after a click at $x,$y ($seen $1 pixels at $2,$3 in $4x$5)"
}

# QEMU with the image and the options given, its serial line the root
# shell's, its monitor on the socket.
start() {
    rm -f "$work/input" "$work/monitor"
    mkfifo "$work/input"
    : > "$work/serial.txt"
    qemu-system-x86_64 -m 512M -display none -monitor "unix:$work/monitor,server,nowait" -cpu max -serial stdio "$@" \
        -kernel "$work/brix.img" < "$work/input" > "$work/serial.txt" 2>&1 &
    qemu_pid=$!
    exec 3> "$work/input"
    for (( i = 0; i < 100; i++ )); do [[ -S $work/monitor ]] && break; sleep 0.1; done
}
output() { sed 's/\x1b\[K//g' "$work/serial.txt" | tr '\r' '\n'; }
wait_for() {
    local tries=0 want=${2:-1}
    while (( $(output | grep -a -c -- "$1" || true) < want )); do
        (( tries++ < 900 )) || fail "no \"$1\" (x$want) on the serial line"
        kill -0 "$qemu_pid" 2> /dev/null || fail "QEMU ended"
        sleep 0.1
    done
}
# run COMMAND: COMMAND typed on the serial shell (root's); what it printed
# goes to $work/out.
marks=0
run() {
    marks=$(( marks + 1 ))
    printf '%s\r' "echo @@ $marks; $1; echo @@ $marks ended" >&3
    wait_for "^@@ $marks ended\$"
    output | sed -n "/^@@ $marks\$/,/^@@ $marks ended\$/p" | sed '1d;$d' | grep -a -v '^$' > "$work/out" || true
}
# Waits for QEMU to end by itself ($1 says what should have ended it).
wait_end() {
    for (( i = 0; i < 300; i++ )); do kill -0 "$qemu_pid" 2> /dev/null || break; sleep 0.1; done
    kill -0 "$qemu_pid" 2> /dev/null && fail "QEMU still runs: $1"
    wait "$qemu_pid" 2> /dev/null || true
    qemu_pid=
    exec 3>&-
}

# Where things are on the 1024x768 screen QEMU's display has. The greeter:
# its card in the middle, under it "Restart ..." and "Shut Down ...", which
# a click turns into a question with Cancel and the button that does it
# (blue, in the rectangle named).
greeter_buttons=(380 575 270 30)
greeter_restart=(440 589)
greeter_confirm=(584 627)
greeter_confirm_button=(518 610 132 34)
# The session: the mark at the bar's left opens the session menu under it;
# its rows (the first, and where the last two's words stand), and the
# question's button that does it.
mark=(22 14)
row_settings=(20 90 250 30)
row_log_out=(88 178)
row_restart=(88 214)
row_shut_down=(88 250)
words_restart=(56 201 180 30)
words_shut_down=(56 237 180 30)
menu_cancel=(80 206)
menu_confirm=(200 206)
menu_confirm_button=(147 190 115 32)
# (The Restart row where the question's button comes to stand.)
row_restart_right=(200 214)

# The greeter is up $1 times now (since this QEMU started), and has the
# keyboard.
greeter_up() {
    wait_for '^login: greeter started$' "$1"
    wait_for '^ipc: :1\.[0-9]* is aurora (mlx)$' "$1"
    # Its two buttons under the card are drawn: it is on the screen.
    wait_pixels "the greeter with Restart and Shut Down under its card" light "${greeter_buttons[@]}" 60
}
# The password "brix" of the account brix, one key at a time, then Enter:
# the session is up $1 times now, its top bar drawn (the mark and the
# clock in it).
log_in() {
    sleep 1
    for key in b r i x ret; do monitor "sendkey $key"; sleep 0.3; done
    wait_for '^login: session started$' "$1"
    wait_for '^kepler: logging to /users/brix/' "$1"
    wait_pixels "the session's top bar" light 0 2 1024 26 150
    sleep 1
}
# The session menu opened with the pointer: its rows are there.
open_menu() {
    click_for "the session menu" "${mark[@]}" light "${row_settings[@]}" 40
}
# The row at $2 $3 of the open menu clicked ($1 says which): its question
# is there, with the button that does it.
ask() {
    click_for "the question of $1" "$2" "$3" blue "${menu_confirm_button[@]}" 1500
}

# The person's runtime directory (login.service: --runtime-dir
# /temporary/users, then the uid), where the session's bus listens, and the
# session's log (the compositor's, and what it starts writes there too).
runtime=/temporary/users/1000
session_log=/users/brix/.config/mlx/compositor.log
# The session has its bus, the $1-th session's since this QEMU started.
# sentinel's --verbose is its session's bus's too, and the bus writes where
# sentinel does: into the login's log, which is the console here. The
# system's bus is on the console as well; a line is the session's bus's
# by what it names: its own address, and the processes it registered
# (org.mlx.Live: a program registers with its session's bus), which are
# the bus's own child and that one's children. `session_bus_pid`: the
# bus's process.
session_bus_pid=
session_bus() {
    # (Not anchored: the serial shell's prompt may stand before a line.)
    wait_for "ipc: listening at unix:path=$runtime/bus\$" "$1"
    # The desktop's programs are on it: what the bus said since then. All
    # four are waited for before anything is typed: what the serial shell
    # writes meanwhile may fall into a line of the bus's, which then never
    # comes whole.
    local tries=0 program
    for program in kepler orbit horizon launch; do
        until output | awk -v bus="ipc: listening at unix:path=$runtime/bus" 'index($0, bus) { said = "" } { said = said $0 "\n" } END { printf "%s", said }' > "$work/said" &&
            grep -a -q "ipc: live: $program ([0-9]*) registered\$" "$work/said"; do
            (( ++tries < 300 )) || fail "$program did not come to the session's bus: $(grep -a 'ipc: live: ' "$work/said" | paste -s -d '|')"
            sleep 0.1
        done
    done
    # The bus is the person's, started by sentinel; the session's program
    # is the bus's child (synapse --run kepler), and the dock, the top bar
    # and the launcher are that one's.
    local sentinel bus="" compositor="" pid registered=()
    tries=0
    while true; do
        run ps
        sentinel=$(sed -n 's/^process \([0-9]*\) of [0-9]*, user 0: sentinel$/\1/p' "$work/out")
        [[ -z $sentinel ]] || bus=$(sed -n "s/^process \\([0-9]*\\) of $sentinel, user 1000: synapse\$/\\1/p" "$work/out")
        [[ ! $bus =~ ^[0-9]+$ ]] || compositor=$(sed -n "s/^process \\([0-9]*\\) of $bus, user 1000: kepler\$/\\1/p" "$work/out")
        if [[ $compositor =~ ^[0-9]+$ ]]; then
            registered=("kepler ($compositor)")
            for program in orbit horizon launch; do
                pid=$(sed -n "s/^process \\([0-9]*\\) of $compositor, user 1000: $program\$/\\1/p" "$work/out")
                [[ ! $pid =~ ^[0-9]+$ ]] || registered+=("$program ($pid)")
            done
            (( ${#registered[@]} < 4 )) || break
        fi
        (( ++tries < 10 )) || fail "the session is not a bus of brix's that sentinel started (a synapse of user 1000, sentinel's child) with the compositor under it and the dock, the top bar and the launcher under that: $(paste -s -d '|' "$work/out")"
        sleep 0.5
    done
    [[ $bus != "$session_bus_pid" ]] || fail "the session's bus is the one of the session before (process $bus)"
    session_bus_pid=$bus
    # Its node, in the person's runtime directory and theirs.
    run "ls -l $runtime/bus"
    grep -q "^s.* brix brix .* $runtime/bus\$" "$work/out" || fail "$runtime/bus is not there as brix's: $(paste -s -d '|' "$work/out")"
    # And it is they whom the bus registered: the same processes.
    for program in "${registered[@]}"; do
        grep -a -q "ipc: live: $program registered\$" "$work/said" || fail "the bus registered another process than $program: $(grep -a 'ipc: live: ' "$work/said" | paste -s -d '|')"
    done
}
# What the launcher starts in the session has the bus's address: Super
# opens the launcher, "environment" and Enter start the app that prints
# its environment into the session's log.
session_bus_address() {
    local tries=0
    monitor "sendkey meta_l"
    until run "cat $session_log" && grep -a -q '^focus: launch$' "$work/out"; do
        (( ++tries < 20 )) || fail "Super did not open the launcher: $(grep -a '^focus: \|^layer: ' "$work/out" | tail -n 5 | paste -s -d '|')"
        sleep 0.5
    done
    for key in e n v i r o n m e n t ret; do monitor "sendkey $key"; sleep 0.3; done
    tries=0
    until run "cat $session_log" && grep -a -q '^DBUS_SESSION_BUS_ADDRESS=' "$work/out"; do
        (( ++tries < 20 )) || fail "a program the launcher started in the session has no DBUS_SESSION_BUS_ADDRESS: $(grep -a '^XDG_RUNTIME_DIR=\|^DBUS_' "$work/out" | paste -s -d '|')"
        sleep 0.5
    done
    grep -a -q "^DBUS_SESSION_BUS_ADDRESS=unix:path=$runtime/bus\$" "$work/out" || fail "a program the launcher started in the session has another bus's address: $(grep -a '^DBUS_SESSION_BUS_ADDRESS=' "$work/out" | paste -s -d '|')"
}
# The session's bus is gone with the session (the bus's last line the
# $1-th time): its node, its process, the compositor it ran.
session_bus_gone() {
    wait_for 'ipc: ended ([0-9]* messages delivered, [0-9]* refused)$' "$1"
    run "ls -1 $runtime"
    grep -q '^bus$' "$work/out" && fail "the session ended and $runtime/bus is still there"
    run ps
    grep -q ', user 1000: \(synapse\|kepler\)$' "$work/out" && fail "the session ended and its bus or its compositor still runs: $(grep ', user 1000: ' "$work/out" | paste -s -d '|')"
    return 0
}

# The services that start with the session (session.mlx, SESSION_SERVICES:
# MLX Audio) and where the system has their files (a data directory of the
# session's). The stand-in for the sound server is a program that ends by
# itself: the bus's line that it starts it is what is looked for.
sound_service=org.mlx.Audio
service_files=/system/share/dbus-1/services
install_sound_service() {
    run "mkdir -p $service_files; printf '[D-BUS Service]\\nName=$sound_service\\nExec=/system/programs/sleep 8\\n' > $service_files/$sound_service.service; cat $service_files/$sound_service.service"
    grep -q "^Name=$sound_service\$" "$work/out" && grep -q '^Exec=/system/programs/sleep 8$' "$work/out" || fail "the stand-in's service file was not written: $(paste -s -d '|' "$work/out")"
}

# ---------------------------------------------------------------------------
# q35: the kernel's line about ACPI, and a restart from the greeter.

start -machine q35 -no-reboot
wait_for '^brixOS: display 1024x768 '
wait_for '^brixOS: power off by ACPI: PM1a control at 0x[0-9a-f]*, S5 type [0-7].*; reset by ACPI.s reset register (port 0xcf9, value 0x[0-9a-f]*)$'
echo "ok   q35: $(output | grep -a '^brixOS: power off by ACPI' | to_end head -1 | sed 's/^brixOS: //')"
greeter_up 1
echo "ok   the greeter shows Restart and Shut Down under its card"
click_for "the greeter's question before a restart" "${greeter_restart[@]}" blue "${greeter_confirm_button[@]}" 1500
click "${greeter_confirm[@]}"
# The bus's policy lets the greeter ask; sentinel finds its user holding
# the seat (nobody is logged in), ends the greeter and asks the init.
wait_for '^ipc: aurora may use login.power$'
wait_for '^login: restart asked by :1\.[0-9]*, user [0-9]*, who holds the seat$'
wait_for '^login: greeter stopped$'
wait_for '^impulse: reboot$'
wait_for '^brixOS: restarting$'
wait_for '^brixOS: reset by ACPI.s reset register (port 0xcf9, value 0x[0-9a-f]*)$'
wait_end "the kernel's write to ACPI's reset register did not reset q35"
echo "ok   Restart on the greeter: sentinel lets the user who holds the seat, impulse stops the services, the kernel resets q35 by ACPI's reset register"

# ---------------------------------------------------------------------------
# pc: log out, restart into a second boot, shut down.

start
wait_for '^brixOS: display 1024x768 '
wait_for '^brixOS: power off by ACPI: PM1a control at 0x[0-9a-f]*, S5 type [0-7].*; reset by port 0xcf9 (the tables name no reset register)$'
echo "ok   pc: $(output | grep -a '^brixOS: power off by ACPI' | to_end head -1 | sed 's/^brixOS: //')"
greeter_up 1
log_in 1
echo "ok   the greeter logs brix in; the desktop is up"
session_bus 1
session_bus_address
echo "ok   the session has its bus: a synapse of brix's that sentinel started (process $session_bus_pid) listens at $runtime/bus, the compositor is its child and registered with it, as the dock, the top bar and the launcher did, and a program the launcher starts has DBUS_SESSION_BUS_ADDRESS naming it"

# Who may: the serial shell is root, but root does not hold the seat, and
# powerask is not one of the two programs that have login.power (the
# compositor and the greeter: MLXIPC's "The system's own"). The bus
# refuses the program, sentinel answers so, and nothing happens.
wait_for '^root@brix:[^#]*# '
printf 'DBUS_SYSTEM_BUS_ADDRESS=unix:path=/temporary/bus powerask poweroff\r' >&3
wait_for '^ipc: powerask may not use login.power$'
wait_for '^login: power off refused: the bus does not let :1\.[0-9]* use login.power$'
wait_for '^powerask: refused$'
output > "$work/now"
grep -a -q '^impulse: poweroff$' "$work/now" && fail "a power off asked by a user who does not hold the seat reached the init"
echo "ok   a program that is neither the compositor nor the greeter (powerask, as root on the serial console) asks for a power off: the bus does not let it use login.power, sentinel refuses it, the init never hears of it"

# The session menu: five rows, the last two Restart and Shut Down.
open_menu
restart_row=$(pixels light "${words_restart[@]}")
shut_down_row=$(pixels light "${words_shut_down[@]}")
(( restart_row > 40 && shut_down_row > 40 )) || fail "the session menu has no Restart and Shut Down rows ($restart_row and $shut_down_row light pixels where they stand)"
echo "ok   the session menu has Restart and Shut Down below Log Out ($restart_row and $shut_down_row light pixels in their rows)"

# A double click on "Restart ..." only asks. The question's button comes
# to stand where the row was, and the second click (the pointer a pixel
# on, as a hand moves it) falls on it before anyone has read the
# question: it must not count. (The monitor's commands in one write, so
# that the two clicks are milliseconds apart.)
pointer "${row_restart_right[@]}"
python3 - "$work/monitor" <<'PY'
import socket, sys, time
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.connect(sys.argv[1])
s.sendall(b"mouse_button 1\nmouse_button 0\nmouse_move 1 0\nmouse_button 1\nmouse_button 0\n")
time.sleep(0.5)
PY
wait_pixels "the question of Restart after a double click on its row" blue "${menu_confirm_button[@]}" 1500
sleep 2
output > "$work/now"
grep -a -q '^impulse: reboot$' "$work/now" && fail "a double click on Restart restarted the machine: its second click answered the question"
(( $(pixels blue "${menu_confirm_button[@]}") > 1500 )) || fail "the question of Restart is gone after a double click on its row"
echo "ok   a double click on Restart only asks: the question stays, nothing restarts"

# Cancel: the list is back, and nothing has happened.
click "${menu_cancel[@]}"
wait_pixels "the session menu's list after Cancel" light "${row_settings[@]}" 40
(( $(pixels blue "${menu_confirm_button[@]}") < 200 )) || fail "the question is still there after Cancel"
output > "$work/now"
grep -a -q '^impulse: \(reboot\|poweroff\)$' "$work/now" && fail "Cancel did not cancel: the init was asked to end the system"
grep -a -q 'login: session ended' "$work/now" && fail "Cancel did not cancel: the session ended"
echo "ok   Cancel takes the question away: the list is back, the session goes on"

# Log Out: asked first, then the session ends and the greeter is back.
ask "Log Out" "${row_log_out[@]}"
click "${menu_confirm[@]}"
# (Not anchored: the serial shell's prompt stands before it.)
wait_for 'login: session ended; the seat is free$'
greeter_up 2
echo "ok   Log Out (after its question) ends the session; sentinel starts the greeter again"
first_bus=$session_bus_pid
session_bus_gone 1
output > "$work/now"
grep -a "$sound_service" "$work/now" > "$work/sound" && fail "a system without $sound_service's service file: the first session spoke of it: $(paste -s -d '|' "$work/sound")"
install_sound_service
log_in 2
echo "ok   a second login works"
session_bus 2
wait_for "ipc: starting $sound_service: /system/programs/sleep 8\$"
echo "ok   $sound_service starts with the session once the system has its service file ($service_files); the first session, without one, said nothing of it"
# No call of the kernel's Linux layer on the way (the kernel's log names
# each: "linux call: PROGRAM ...").
run "cat /devices/klog"
grep -q '^brixOS: kernel at ' "$work/out" || fail "the kernel's log was not read: $(head -n 2 "$work/out" | paste -s -d '|')"
if grep -E '^linux call: (sentinel|synapse|kepler) ' "$work/out" > "$work/linux_calls"; then
    fail "the login, a session's bus or its compositor used the Linux layer: $(sort -u "$work/linux_calls" | to_end head -n 5 | paste -s -d '|')"
fi
echo "ok   the first session's bus ended with it (its node and its process $first_bus are gone, no compositor of brix's was left); the second session has its own (process $session_bus_pid); neither sentinel, a session's bus nor its compositor made a call of the Linux layer"

# The session's bus killed under its program: the bus is the process
# sentinel started and watches, the desktop runs on without it. sentinel
# ends what is left of the session before the greeter comes: a compositor
# of brix's that stayed would draw over the greeter and read the password
# typed there (its handle on the keyboard stays good whoever the node is
# given to).
lost_bus=$session_bus_pid
run "kill -KILL $lost_bus"
wait_for 'login: session ended; the seat is free$' 2
greeter_up 3
run ps
grep -q ', user 1000: \(synapse\|kepler\|orbit\|horizon\|launch\)$' "$work/out" && fail "the session's bus (process $lost_bus) was killed, the greeter is there, and the desktop of the session still runs: $(grep ', user 1000: ' "$work/out" | paste -s -d '|')"
grep -q ', user 0: sentinel$' "$work/out" || fail "the processes were not read: $(paste -s -d '|' "$work/out")"
log_in 3
session_bus 3
echo "ok   the session's bus killed (process $lost_bus): sentinel ends the desktop that ran under it before the greeter is there, and brix logs in again, with a bus (process $session_bus_pid)"

# Restart: the compositor closes the windows and asks sentinel, which
# finds brix holding the seat; the kernel resets the machine, which boots
# again.
open_menu
ask "Restart" "${row_restart[@]}"
click "${menu_confirm[@]}"
wait_for '^ipc: kepler may use login.power$'
wait_for '^login: restart asked by :1\.[0-9]*, user 1000, who holds the seat$'
wait_for '^login: session stopped$'
wait_for '^impulse: reboot$'
wait_for '^brixOS: restarting$'
wait_for '^brixOS: reset by port 0xcf9$'
wait_for '^brixOS: kernel at ' 2
wait_for '^brixOS: power off by ACPI: ' 2
echo "ok   Restart in the session menu: sentinel lets brix, who holds the seat; the kernel resets the machine (port 0xcf9) and it boots again"

# The second boot. Shut Down: the same way, and the kernel powers the
# machine off by ACPI: QEMU ends by itself.
greeter_up 4
log_in 4
open_menu
ask "Shut Down" "${row_shut_down[@]}"
click "${menu_confirm[@]}"
wait_for '^login: power off asked by :1\.[0-9]*, user 1000, who holds the seat$'
wait_for '^impulse: poweroff$'
wait_for '^brixOS: powering off$'
wait_for '^brixOS: power off by ACPI: S5 type [0-7] to PM1a control at 0x[0-9a-f]*$'
wait_end "the kernel's ACPI power off did not end the machine"
echo "ok   Shut Down in the session menu, after the second boot: the kernel powers the machine off by ACPI (S5 to PM1a control) and QEMU ends by itself"
echo "PASS brixOS session end: log out, restart and shut down from the desktop to ACPI, all native"
