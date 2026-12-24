#!/usr/bin/env bash
# Voyager heard in brixOS, in a person's session: the build's boot image
# (mlx-out/bin/brix/brix.img, with Voyager.app) boots in QEMU with a USB
# sound card whose output QEMU writes to a WAV file, a person logs in at
# the greeter (the account brix, password "brix": sentinel starts their
# session, the desktop as them, not the desktop as root's system service),
# starts Voyager from the launcher (Super, "voyager", Enter) and opens
# projects/voyager/tests/tone.html from this check's own HTTP server on
# the host: a video of four seconds with a 440 Hz tone, whose page says
# where it is in its title. The check then asks which bus Voyager asked
# for the sound server, what the media engine's trace says of the sound,
# and whether the tone is in what the sound card got.
#
# The image must be the tree's: where a source of it is newer than it
# (brixOS whole, with what its kernel shares with the image's tool and its
# Vulkan driver; init, the desktop's programs, the shell, std, the C
# library, Voyager and its port, and build.mlx: image_sources), the build
# is asked whether anything is to be built for it (a dry run, nothing is
# built), and if so the check fails, naming a source and `./mlx build
# brix`. The closing line has the image's date.
#
# Nothing of the image is built here: a copy of it (under mlx-out/, 325
# MB; removed at the end) gets two files of its own with brix-image --add:
#   - login.service with its log on the serial console (sentinel's lines
#     are waited for);
#   - Voyager.app's app.ini, whose Exec line starts Voyager through env
#     with VOYAGER_TRACE=1 MLX_TRACE_MEDIA=1 JSC_usePollingTraps=true
#     MLX_COMPOSITING=cpu. A session's environment is the dozen variables
#     sentinel gives it (projects/desktop/login/session.mlx,
#     environmentOf), and the launcher starts an app with its own: the
#     app's entry is where a variable for one app goes.
# In a session Voyager's output goes where kepler's does, into the
# person's ~/.config/mlx/compositor.log: the serial shell (root) follows
# that file with tail -f, so that its lines are on the serial line, where
# they are waited for. The system's bus keeps its log in its file
# (/temporary/logs/ipcd.log, read through the serial shell). The session's
# bus is the synapse sentinel starts the session under, as the person
# (projects/desktop/login/session.mlx: synapse --run kepler); sentinel's
# --verbose is its session's bus's too, and the bus writes where sentinel
# does, into the login's log, the console here. An "ipc:" line on the
# serial line outside what the commands printed is therefore the
# session's bus's.
#
#   tools/check_brix_voyager_sound.sh [--keep DIR]
#
# One line a part, in this order, and a closing line:
#   session  a person is logged in: sentinel started their session, its
#            compositor logs in their home
#   voyager  Voyager started from the launcher inside that session; its
#            start page is loaded
#   page     tone.html, typed into the address bar: the title says
#            tone:playing and then tone:ended:N with N from 3 to 6; the
#            media trace says that pictures were shown up to the end; a
#            picture of the screen taken after tone:playing shows the
#            video (or its last picture, which stays when it is over)
#   bus      the session has its bus (its node "bus" in the person's
#            runtime directory, and that bus's line on the serial line
#            that it listens there); Voyager is on it (a line of that
#            bus's names voyager) and not on the system's
#            (/temporary/bus, whose log does not name it), and that bus
#            gave it a direct channel to org.mlx.Audio, the sound server
#   stream   the media trace: "sound of 44100 Hz, 2 channels: a stream on
#            MLX Audio"
#   tone     tools/check_tone.py finds 440 Hz for 4000 ms in the WAV file
#   native   no call of the kernel's Linux layer from voyager, resonance
#            or mlx-audio in the kernel's log
# "ok PART", "FAIL PART: what was seen" or, for a part that cannot be
# judged because one before it failed, "skip PART: needs PART". Exits 0
# only when every part is ok. --keep DIR copies the serial log (as it
# came, serial-raw.txt, and without the line editor's redraws,
# serial.txt), the picture (playing.png) and the WAV file (voyager.wav)
# to DIR. Without /dev/kvm, QEMU, python3 or WebKit's tree
# (projects/webkit/upstream: the image has Voyager.app only where it is)
# it prints "skip: REASON" and exits 0.
#
# QEMU runs with KVM and 6 GB (Voyager's 690 MB are unpacked into
# memory): one such machine at a time on a small host. The sound card is
# QEMU's usb-audio on an xHCI controller, its backend the WAV file alone
# (QEMU_AUDIO_DRV=none besides): nothing reaches the host's sound. A run
# takes about half a minute.
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
caller=$PWD
cd "$repo_root"
keep=
while (( $# > 0 )); do
    case $1 in
        --keep)
            (( $# >= 2 )) || { echo "usage: tools/check_brix_voyager_sound.sh [--keep DIR]" >&2; exit 2; }
            keep=$2
            [[ $keep == /* ]] || keep=$caller/$keep
            shift 2
            ;;
        *) echo "usage: tools/check_brix_voyager_sound.sh [--keep DIR]" >&2; exit 2 ;;
    esac
done
image=mlx-out/bin/brix/brix.img
tests=projects/voyager/tests
# The person who logs in (projects/brix/settings/users, shadow), and where
# sentinel puts their session's runtime directory (login.service:
# --runtime-dir /temporary/users, then the uid).
person=brix
password=brix
runtime=/temporary/users/1000
system_bus_log=/temporary/logs/ipcd.log
# The greeter's compositor logs in the greeter's own directory (the serial
# line names the file: "kepler: logging to ...").
greeter_log=/temporary/users/greeter/.config/mlx/compositor.log
# What Voyager is started with, in its entry's Exec line.
variables="VOYAGER_TRACE=1 MLX_TRACE_MEDIA=1 JSC_usePollingTraps=true MLX_COMPOSITING=cpu"

if [[ ! -e /dev/kvm ]]; then
    echo "skip: no /dev/kvm"
    exit 0
fi
if [[ ! -d projects/webkit/upstream ]]; then
    echo "skip: no projects/webkit/upstream (the image has Voyager.app only where WebKit's tree is)"
    exit 0
fi
for tool in qemu-system-x86_64 python3; do
    if ! command -v "$tool" > /dev/null; then
        echo "skip: no $tool"
        exit 0
    fi
done
[[ -f $image ]] || { echo "FAIL no boot image at $image (./mlx build brix)" >&2; exit 1; }
[[ -x mlx-out/bin/brix-image ]] || { echo "FAIL no mlx-out/bin/brix-image (./mlx build brix-image)" >&2; exit 1; }
LC_ALL=C grep -qaF 'share/apps/Voyager.app/voyager' "$image" || { echo "FAIL $image has no Voyager.app (./mlx build brix)" >&2; exit 1; }
# What the image is made from, as directories and files, and the first file
# there that is newer than it. (Whole projects, not the parts a program is
# known to import: one file too many costs the question to the build, one
# too few a PASS on an old image.)
image_sources=(projects/brix projects/init projects/desktop projects/shell projects/voyager projects/webkit compiler/libc compiler/libcpp compiler/cc std build.mlx)
newer_source() {
    find "${image_sources[@]}" \( -path projects/webkit/upstream -o -path projects/brix/screenshots -o -name tests \) -prune -o -type f ! -name '*.md' -newer "$image" -print -quit
}
image_date=$(date -r "$image" '+%Y-%m-%d %H:%M')
newer=$(newer_source)
if [[ -n $newer ]]; then
    # (Newer by its date alone, as after a checkout, is no other image:
    # what the build would do says it, in about a minute. The compiler
    # itself, not ./mlx, which would make a compiler first.)
    asked=$(mlx-out/bin/compiler/mlx4 build brix.img --dry-run 2>&1 | tail -n 1 || true)
    [[ $asked == "mlx build: all "*" steps current "* ]] || { echo "FAIL $image, of $image_date, is not this tree's: $newer is newer, and the build does not call it current (${asked:-it said nothing}): ./mlx build brix" >&2; exit 1; }
fi
[[ -f $tests/tone.html && -f $tests/tone.mp4 ]] || { echo "FAIL no $tests/tone.html with its tone.mp4" >&2; exit 1; }

work=$(mktemp -d)
# The image's copy: too large for a temporary directory in memory.
big=$(mktemp -d "$repo_root/mlx-out/check_brix_voyager_sound.XXXXXX")
qemu_pid=
server_pid=
cleanup() {
    { exec 3>&-; } 2> /dev/null || true
    [[ -n "$qemu_pid" ]] && kill "$qemu_pid" 2> /dev/null || true
    [[ -n "$qemu_pid" ]] && wait "$qemu_pid" 2> /dev/null || true
    [[ -n "$server_pid" ]] && kill "$server_pid" 2> /dev/null || true
    rm -rf -- "$work" "$big"
}
trap cleanup EXIT
began=$SECONDS

# The copy of the image with the login's log on the console and Voyager's
# entry with the variables.
services=projects/brix/settings/init/services
sed -e '$a log = console' "$services/login.service" > "$work/login.service" || { echo "FAIL no login.service made from $services/login.service" >&2; exit 1; }
grep -q '^exec = sentinel .*--runtime-dir /temporary/users$' "$work/login.service" || { echo "FAIL login.service is not the shipped one" >&2; exit 1; }
sed -e "s|^Exec=voyager |Exec=env $variables /system/share/apps/Voyager.app/voyager |" projects/desktop/apps/Voyager.app/app.ini > "$work/app.ini" || { echo "FAIL no app.ini made from projects/desktop/apps/Voyager.app/app.ini" >&2; exit 1; }
grep -q "^Exec=env $variables /system/share/apps/Voyager.app/voyager %u\$" "$work/app.ini" || { echo "FAIL Voyager.app's app.ini is not the shipped one" >&2; exit 1; }
mlx-out/bin/brix-image --add "$image" "$big/brix.img" "settings/init/services/login.service=$work/login.service" \
    "share/apps/Voyager.app/app.ini=$work/app.ini" > /dev/null || { echo "FAIL brix-image --add did not put login.service and app.ini into a copy of $image" >&2; exit 1; }

# The page and its video at a short address: this check's HTTP server on
# the host, which the guest reaches at 10.0.2.2 (QEMU's user network).
mkdir "$work/www"
cp "$tests/tone.html" "$tests/tone.mp4" "$work/www/"
port=$(python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')
(cd "$work/www" && exec python3 -I -m http.server --bind 127.0.0.1 "$port" > "$work/server.txt" 2>&1) &
server_pid=$!
for _ in $(seq 1 50); do
    python3 -I -c "import socket,sys; s=socket.socket(); s.settimeout(0.2); sys.exit(0 if s.connect_ex(('127.0.0.1',$port))==0 else 1)" && break
    sleep 0.1
done
url=http://10.0.2.2:$port/tone.html

# monitor COMMAND...: QEMU monitor commands over its socket, a twelfth of
# a second apart (a key is held 30 ms: "sendkey a 30"). Nothing when QEMU
# has ended: the line waited for next does not come then.
monitor() {
    python3 -I - "$work/monitor" "$@" <<'PY' 2> /dev/null || true
import socket, sys, time
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.connect(sys.argv[1])
s.settimeout(0.02)
def drain():
    try:
        while s.recv(65536): pass
    except socket.timeout:
        pass
drain()
for command in sys.argv[2:]:
    s.sendall((command + "\n").encode())
    time.sleep(0.08)
    drain()
time.sleep(0.1)
drain()
PY
}
# keys TEXT: TEXT typed on QEMU's keyboard (a name, an address).
keys() {
    local text=$1 names=() c i
    for (( i = 0; i < ${#text}; i++ )); do
        c=${text:i:1}
        case $c in
            [a-z0-9]) names+=("sendkey $c 30") ;;
            .) names+=("sendkey dot 30") ;;
            /) names+=("sendkey slash 30") ;;
            :) names+=("sendkey shift-semicolon 30") ;;
            *) echo "FAIL no key for \"$c\"" >&2; exit 1 ;;
        esac
    done
    monitor "${names[@]}"
}

# The serial line: the line editor's redraws taken out, and the shell's
# prompt from before a line that followed it (what a program in the
# background writes after a prompt).
serial() { sed 's/\x1b\[K//g' "$work/serial.txt" | tr '\r' '\n'; }
output() { serial | sed 's/^root@brix:[^#]*# \(.\)/\1/'; }
alive() { kill -0 "$qemu_pid" 2> /dev/null; }
# await PATTERN SECONDS: whether the serial line comes to hold a line
# matching PATTERN within SECONDS; not when QEMU ends.
await() {
    local deadline=$(( SECONDS + $2 ))
    until output | to_end grep -a -q -- "$1"; do
        (( SECONDS < deadline )) && alive || return 1
        sleep 0.1
    done
}
# joined: lines as one, " | " between them.
joined() { paste -s -d '|' | sed 's/|/ | /g'; }
# last PATTERN: the serial line's last three lines matching PATTERN, as
# one line: what a FAIL says was there instead. (Voyager's and kepler's
# counts of frames are never it.)
last() {
    local found
    found=$(output | grep -a -v '^voyager: compositor paints \|^perf: ' | grep -a -- "$1" | tail -n 3 | cut -c1-200 | joined || true)
    echo "${found:-nothing}"
}
# The serial line without what the commands typed on the shell printed
# (the system bus's log among it).
unasked() { output | sed '/^@@ [0-9]*$/,/^@@ [0-9]* ended$/d'; }
# run NAME COMMAND: COMMAND typed on the serial shell; what it printed
# goes to $work/NAME. False when its end is not seen within 20 s, or QEMU
# has ended: nobody reads the FIFO then, and the write fails (SIGPIPE, let
# through, would end this script without a word).
marks=0
run() {
    marks=$(( marks + 1 ))
    # (A command put in the background ends with its "&", not a ";".)
    local separator=";"
    [[ $2 == *"&" ]] && separator=""
    (trap '' PIPE; printf '%s\r' "echo @@ $marks; $2$separator echo @@ $marks ended" >&3) 2> /dev/null || return 1
    await "^@@ $marks ended\$" 20 || return 1
    output | sed -n "/^@@ $marks\$/,/^@@ $marks ended\$/p" | sed '1d;$d' | grep -a -v '^$' > "$work/$1" || true
}

# The sound card: QEMU's USB audio device on an xHCI controller, what it
# is given to play written to a WAV file and nowhere else.
sound=(-device qemu-xhci,id=xhci -audiodev "wav,id=snd,path=$work/voyager.wav" -device usb-audio,audiodev=snd,bus=xhci.0)
rm -f "$work/input"
mkfifo "$work/input"
: > "$work/serial.txt"
QEMU_AUDIO_DRV=none qemu-system-x86_64 -m 6G -smp 4 -accel kvm -cpu max -vga std -display none \
    -monitor "unix:$work/monitor,server,nowait" -no-reboot -serial stdio \
    -kernel "$big/brix.img" -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
    "${sound[@]}" < "$work/input" > "$work/serial.txt" 2>&1 &
qemu_pid=$!
exec 3> "$work/input"
for _ in $(seq 1 100); do [[ -S $work/monitor ]] && break; sleep 0.1; done

# The parts. Each says in `seen` what was there when it fails.
seen=
tail_pid=
part_session() {
    await '^brixOS: net0 is 10.0.2.15, gateway 10.0.2.2, name server 10.0.2.3 (DHCP)$' 60 || { seen="no address by DHCP: $(last '.')"; return 1; }
    local deadline=$(( SECONDS + 60 ))
    until serial | to_end grep -a -q '^root@brix:[^#]*# '; do
        (( SECONDS < deadline )) && alive || { seen="no serial shell: $(last '.')"; return 1; }
        sleep 0.1
    done
    await '^login: greeter started$' 60 || { seen="no greeter: $(last '^login: \|^impulse: ')"; return 1; }
    # The password is typed once the greeter can take it: it is on the bus
    # (the system's, whose log is a file), and its compositor has given its
    # window the keyboard, which that compositor's log (a file as well) says
    # with "focus: " and the window's title, "Login" or "Anmeldung". The
    # password's field has the focus before the greeter takes its first
    # event (projects/desktop/greeter/main.mlx), so the keys from then on
    # are the password's.
    local tries=0
    while true; do
        run bus.txt "cat $system_bus_log" || { seen="the serial shell does not answer: $(last '.')"; return 1; }
        grep -q '^ipc: :1\.[0-9]* is aurora (mlx)$' "$work/bus.txt" && break
        (( ++tries < 100 )) || { seen="the greeter is not on the system's bus: $(joined < "$work/bus.txt")"; return 1; }
        sleep 0.2
    done
    deadline=$(( SECONDS + 20 ))
    while true; do
        run greeter.txt "cat $greeter_log" || { seen="the serial shell does not answer: $(last '.')"; return 1; }
        grep -q '^focus: \(Login\|Anmeldung\)$' "$work/greeter.txt" && break
        (( SECONDS < deadline )) || { seen="the greeter's window did not get the keyboard; its compositor's log ($greeter_log) ends: $(tail -n 3 "$work/greeter.txt" | joined)"; return 1; }
        sleep 0.2
    done
    keys "$password"
    monitor "sendkey ret 30"
    await '^login: session started$' 30 || { seen="no session after the password: $(last '^login: ')"; return 1; }
    await "^kepler: logging to /users/$person/" 30 || { seen="the session's compositor does not log in /users/$person: $(last '^kepler: \|^login: ')"; return 1; }
    # From here the session's log is on the serial line.
    run tail.txt "tail -n +1 -f /users/$person/.config/mlx/compositor.log &" || { seen="the serial shell does not answer: $(last '.')"; return 1; }
    run tail.txt 'echo tail $!' || { seen="the serial shell does not answer: $(last '.')"; return 1; }
    tail_pid=$(awk '/^tail /{ print $2 }' "$work/tail.txt")
    [[ -n $tail_pid ]] || { seen="tail -f of the session's log did not start: $(joined < "$work/tail.txt")"; return 1; }
    await '^layer: horizon ' 30 || { seen="the desktop has no top bar: $(last '^layer: \|^kepler: ')"; return 1; }
}
part_voyager() {
    monitor "sendkey meta_l 30"
    await '^focus: launch$' 15 || { seen="Super did not open the launcher: $(last '^focus: \|^layer: ')"; return 1; }
    keys voyager
    monitor "sendkey ret 30"
    await '^voyager: tab [0-9]* loaded: voyager://about' 60 || { seen="no loaded start page: $(last '^voyager: \|^map: \|^focus: \|^rights: ')"; return 1; }
}
# The screen as QEMU dumped it once the title had said tone:playing (a
# PPM: its pixels are read as they are) written as $work/playing.png; prints
# how many of its pixels are the magenta of the video's test picture
# (ffmpeg's testsrc, with a bar of it: some 9000 pixels, and nothing else
# on the screen has the color), nothing when there is no whole picture.
picture() {
    python3 -I - "$work/playing.ppm" "$work/playing.png" <<'PY' 2> /dev/null || true
import struct, sys, zlib
data = open(sys.argv[1], "rb").read()
magic, size, depth, pixels = data.split(b"\n", 3)
width, height = map(int, size.split())
assert len(pixels) >= width * height * 3
rows = b"".join(b"\x00" + pixels[y * width * 3:(y + 1) * width * 3] for y in range(height))
def chunk(kind, body): return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body) & 0xffffffff)
open(sys.argv[2], "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows, 6)) + chunk(b"IEND", b""))
print(sum(1 for i in range(0, width * height * 3, 3) if pixels[i] > 180 and pixels[i + 1] < 80 and pixels[i + 2] > 180))
PY
}
part_page() {
    monitor "sendkey ctrl-l 30"
    await '^voyager: address focused, ' 10 || { seen="Ctrl+L did not reach the address bar: $(last '^voyager: ')"; return 1; }
    keys "$url"
    monitor "sendkey ret 30"
    if ! await '^voyager: title tone:playing$' 30; then
        seen="no tone:playing after $url was typed: $(last '^voyager: title \|^voyager: url \|^voyager: tab [0-9]* \(loaded\|failed\): \|^media: '); the server: $(tail -n 2 "$work/server.txt" | joined)"
        return 1
    fi
    # The picture, at once: the video is four seconds long. It is taken
    # again until it shows the video or the title says that the video is
    # over (15 s at the most), so that a FAIL speaks of the four seconds
    # and not of one moment. The last one may come after the end, when the
    # video's last picture stays on the screen: a picture here shows that
    # the video is painted, and the media trace, asked below, that it
    # played. (The page's background, green while the video plays, is not
    # asked for: in some runs, seen with the host busy, Voyager leaves it
    # white until the end.)
    local shown shots=0 over='^voyager: title tone:\(ended\|error\):[0-9]*$' deadline=$(( SECONDS + 15 ))
    while true; do
        rm -f "$work/playing.ppm"
        monitor "screendump $work/playing.ppm"
        shown=$(picture)
        shots=$(( shots + 1 ))
        [[ -z $shown ]] || (( shown < 5000 )) || break
        if output | to_end grep -a -q "$over" || (( SECONDS >= deadline )) || ! alive; then break; fi
    done
    if ! await "$over" $(( deadline > SECONDS ? deadline - SECONDS : 0 )); then
        seen="the video did not end: $(last '^voyager: title \|^media: ')"
        return 1
    fi
    local title seconds
    title=$(output | grep -a "$over" | to_end head -n 1)
    seconds=${title##*:}
    if [[ $title != "voyager: title tone:ended:"* ]] || (( seconds < 3 || seconds > 6 )); then
        seen="$title (the video is 4 s long): $(last '^media: ')"
        return 1
    fi
    if ! output | to_end grep -a -q '^media: ended, [1-9][0-9]* frames shown, '; then
        seen="the media trace does not say that the video was shown to its end: $(last '^media: ')"
        return 1
    fi
    if [[ -z $shown ]]; then
        seen="no picture of the screen after the title said tone:playing (the monitor's screendump wrote none that can be read)"
        return 1
    fi
    if (( shown < 5000 )); then
        seen="none of the $shots pictures taken from tone:playing to the video's end shows the video: the last has $shown pixels of its test picture's magenta"
        return 1
    fi
}
# What the running system is asked after the video, for the parts below:
# the session's log is not followed any more (its lines would fall into
# what the commands print).
collected=no
collect() {
    alive || return 0
    [[ -z $tail_pid ]] || run kill.txt "kill $tail_pid" || return 0
    run bus.txt "cat $system_bus_log" || return 0
    run runtime.txt "ls -1 $runtime" || return 0
    run klog.txt "cat /devices/klog" || return 0
    collected=yes
}
part_bus() {
    [[ $collected == yes ]] || { seen="the serial shell did not answer after the video: $(last '.')"; return 1; }
    local voyager='^ipc: :1\.[0-9]* is voyager\( (sandboxed)\)\?\( (mlx)\)\?$'
    if grep -q "$voyager" "$work/bus.txt"; then
        seen="Voyager asked the system's bus (/temporary/bus): $(grep "$voyager" "$work/bus.txt" | to_end head -n 1)"
        return 1
    fi
    # The session's bus: its node, then its own word that it listens there
    # (no other bus's log can hold that address).
    if ! grep -q '^bus$' "$work/runtime.txt"; then
        seen="Voyager reached no bus: the session has none of its own ($runtime holds: $(paste -s -d ' ' "$work/runtime.txt")), and the system's (/temporary/bus) did not hear of voyager"
        return 1
    fi
    unasked > "$work/unasked.txt"
    if ! grep -a -q "^ipc: listening at unix:path=$runtime/bus\$" "$work/unasked.txt"; then
        seen="a bus is at $runtime/bus, but its log is not on the serial line (no line that it listens there), so nothing says whether voyager is on it"
        return 1
    fi
    local names name
    names=$(grep -a "$voyager" "$work/unasked.txt" | cut -d ' ' -f 2 || true)
    if [[ -z $names ]]; then
        seen="the session's bus ($runtime/bus) did not hear of voyager: $(grep -a '^ipc: ' "$work/unasked.txt" | tail -n 3 | joined)"
        return 1
    fi
    # What Voyager asked it for: a channel of its own to the sound server.
    for name in $names; do
        grep -a -q "^ipc: a direct channel from $name to org\.mlx\.Audio\$" "$work/unasked.txt" && return 0
    done
    seen="voyager is on the session's bus ($(joined <<< "$names")), which gave it no direct channel to org.mlx.Audio: $(grep -a 'org\.mlx\.Audio' "$work/unasked.txt" | tail -n 3 | joined || true)"
    return 1
}
part_stream() {
    if ! output | to_end grep -a -q '^media: sound of 44100 Hz, 2 channels: a stream on MLX Audio$'; then
        seen=$(output | grep -a '^media: sound of \|^media: the sound server ' | tail -n 2 | joined || true)
        seen=${seen:-the media trace has no line about the sound: $(last '^media: ')}
        return 1
    fi
}
part_tone() {
    [[ -f tools/check_tone.py ]] || { seen="no tools/check_tone.py"; return 1; }
    if ! python3 -I tools/check_tone.py "$work/voyager.wav" 440 4000 > "$work/tone.txt" 2>&1; then
        seen="$(tail -n 3 "$work/tone.txt" | joined) ($(stat -c %s "$work/voyager.wav" 2> /dev/null || echo no) bytes of WAV)"
        return 1
    fi
}
part_native() {
    [[ $collected == yes ]] || { seen="the kernel's log was not read: the serial shell did not answer after the video"; return 1; }
    # The log from its first line on, or a line that is not there says
    # nothing. (The kernel keeps the first 256 KiB of a boot and drops what
    # comes after them: LOG_CAPACITY, projects/brix/kernel/console.mlx.)
    grep -q '^brixOS: kernel at ' "$work/klog.txt" || { seen="/devices/klog is not the kernel's log from its beginning: $(head -n 2 "$work/klog.txt" | joined)"; return 1; }
    (( $(stat -c %s "$work/klog.txt") < 250000 )) || { seen="the kernel's log is full (256 KiB): what came after says nothing"; return 1; }
    if grep -E '^linux call: (voyager|resonance|mlx-audio) ' "$work/klog.txt" > "$work/calls.txt"; then
        seen="$(wc -l < "$work/calls.txt") calls of the Linux layer, the first: $(head -n 2 "$work/calls.txt" | cut -c1-160 | joined)"
        return 1
    fi
}

# judge PART NEEDS: PART's line, by its function; skipped when the part it
# needs is not ok.
declare -A verdict
running=yes
failed=()
skipped=()
judge() {
    local part=$1 needs=$2
    if [[ -n $needs && ${verdict[$needs]} != ok ]]; then
        verdict[$part]=skip
        skipped+=("$part")
        echo "skip $part: needs $needs"
        return 0
    fi
    seen=
    if "part_$part"; then
        verdict[$part]=ok
        echo "ok $part"
    else
        [[ $running == no ]] || alive || seen="QEMU ended: $seen"
        verdict[$part]=FAIL
        failed+=("$part")
        echo "FAIL $part: $seen"
    fi
}
judge session ""
judge voyager session
judge page voyager
collect
judge bus page
judge stream page
# The WAV file is whole once QEMU has ended.
running=no
if alive; then
    monitor quit 2> /dev/null || true
    for _ in $(seq 1 50); do alive || break; sleep 0.1; done
fi
alive && kill "$qemu_pid" 2> /dev/null || true
wait "$qemu_pid" 2> /dev/null || true
judge tone stream
judge native voyager

if [[ -n $keep ]]; then
    mkdir -p "$keep"
    cp "$work/serial.txt" "$keep/serial-raw.txt"
    output > "$keep/serial.txt"
    # (A picture taken before the page failed is kept too.)
    [[ -f $work/playing.png ]] || picture > /dev/null
    for file in playing.png voyager.wav; do
        [[ ! -f $work/$file ]] || cp "$work/$file" "$keep/$file"
    done
fi
what="Voyager in a person's session in brixOS"
took="$(( SECONDS - began )) s$([[ -z $keep ]] || echo "; the serial log, the picture and the WAV file in $keep")"
if (( ${#failed[@]} > 0 || ${#skipped[@]} > 0 )); then
    echo "FAIL $what: failed: ${failed[*]:-none}; skipped: ${skipped[*]:-none} ($took)"
    exit 1
fi
echo "PASS $what: the video played, and its tone is in what the sound card got, with the image of $image_date ($took)"
