#!/usr/bin/env bash
# Nebula, the painting program (projects/nebula), on brixOS itself: the
# image is the desktop's (the manner of tools/check_brix_apps.sh: kepler
# as the screen service, its log on the serial line) with Nebula.app in
# /system/share/apps, as build.mlx's image ships it. Its programs are
# static, as every program of ours on brixOS (no interpreter, no dynamic
# section, no library; a probe calling a C function shows the check
# would see one that is not). Nebula is started from the launcher by the
# keyboard (Super, "neb", Enter); then
#   - it says it draws (on the CPU: QEMU has no Vulkan here);
#   - its window is on the 1024 x 768 screen: Nebula asks for 1280 x 800,
#     and the desktop's bounds (xdg_toplevel.configure_bounds: the screen
#     without its bars) are the most it takes; the compositor's log says
#     the window's size and place;
#   - the window shows the canvas with the new image on it (white);
#   - the header at its top has the prism line along its bottom;
#   - a stroke dragged over the image with QEMU's mouse paints, and
#     Ctrl+Z takes it back.
# Every check that fails is listed; the first does not end the run.
# With NEBULA_SHOTS=DIR the screen dumps (start.ppm, stroke.ppm) are kept
# in DIR, and the one with the stroke as brixos.png (the picture in
# projects/nebula/README.md).
#
#   tools/check_brix_nebula.sh [compiler]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
fonts=/usr/share/fonts/truetype/dejavu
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
    [[ -n "${KEEP_WORK:-}" ]] || rm -rf -- "$work"
}
trap cleanup EXIT
fail() { echo "FAIL $1" >&2; [[ -f "$work/serial.txt" ]] && cat -v "$work/serial.txt" | tail -n 30 >&2; exit 1; }
# A check that failed: said, counted, and the run goes on.
problems=0
problem() { echo "FAIL $1"; problems=$((problems + 1)); }

brix=--target=x86_64-brixos
mkdir -p "$work/bin" "$work/services"
"$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$work/kernel"
"$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
"$compiler" --quiet $brix projects/shell/main.mlx -o "$work/flux"
"$compiler" --quiet $brix projects/init/brixos.mlx -o "$work/impulse"
"$compiler" --quiet $brix projects/init/tool.mlx -o "$work/impulsectl"
"$compiler" --quiet $brix projects/desktop/splash/brixos.mlx -o "$work/ignition"
"$compiler" --quiet $brix projects/desktop/compositor/main.mlx -o "$work/kepler"
"$compiler" --quiet $brix projects/desktop/launcher/main.mlx -o "$work/launch"
"$compiler" --quiet $brix projects/desktop/dock/main.mlx -o "$work/orbit"
"$compiler" --quiet $brix projects/desktop/topbar/main.mlx -o "$work/horizon"
"$compiler" --quiet $brix projects/nebula/main.mlx -o "$work/nebula"
keymap=()
if [[ -f /usr/share/X11/xkb/rules/evdev ]]; then
    "$compiler" --quiet projects/brix/tools/keymap/main.mlx -o "$work/brix-keymap"
    "$work/brix-keymap" us "$work/us.xkb"
    keymap=("settings/keyboard/us.xkb=$work/us.xkb")
fi
for program in cat echo; do
    "$compiler" --quiet $brix "projects/coreutils/$program/main.mlx" -o "$work/bin/$program"
done
cp projects/brix/settings/init/services/serial-shell.service "$work/services/"
# The desktop service as shipped, its log on the serial console
# (--verbose: windows, their sizes and focus).
sed -e 's/^exec = kepler$/exec = kepler --verbose/' -e '/^disabled = yes$/d' -e '$a log = console' -e '$a env = MLX_COMPOSITOR_LOG=-' \
    projects/brix/settings/init/services/desktop.service > "$work/services/desktop.service"
grep -q '^exec = kepler --verbose$' "$work/services/desktop.service" || fail "desktop.service is not the shipped one"
entries=()
for service in "$work"/services/*.service; do entries+=("settings/init/services/$(basename "$service")=$service"); done
entries+=("share/apps/Nebula.app/app.ini=projects/desktop/apps/Nebula.app/app.ini" "share/apps/Nebula.app/icon.png=projects/desktop/apps/Nebula.app/icon.png")
"$work/brix-image" "$work/kernel" "$work/brix.img" "flux=$work/flux" "impulse=$work/impulse" "impulsectl=$work/impulsectl" "ignition=$work/ignition" "kepler=$work/kepler" "launch=$work/launch" "orbit=$work/orbit" "horizon=$work/horizon" "nebula=$work/nebula" "${keymap[@]}" "fonts/DejaVuSansMono.ttf=$fonts/DejaVuSansMono.ttf" "fonts/DejaVuSans.ttf=$fonts/DejaVuSans.ttf" "${entries[@]}" "$work/bin/"
echo "ok   the kernel, the desktop, nebula and a boot image with Nebula.app build"

# What makes FILE a dynamically linked program (nothing: it is static).
linking_of() {
    readelf -lW "$1" > "$work/headers" 2> /dev/null || { echo "unreadable"; return; }
    readelf -dW "$1" > "$work/dynamic" 2> /dev/null || true
    local parts=""
    grep -Eq '^ +INTERP ' "$work/headers" && parts+="an interpreter, "
    grep -Eq '^ +DYNAMIC ' "$work/headers" && parts+="a dynamic section, "
    grep -q '(NEEDED)' "$work/dynamic" && parts+="libraries, "
    echo "${parts%, }"
}
if command -v readelf > /dev/null; then
    printf 'extern("c") fn getpid() -> i32\npub fn main() -> u8 {\n    if getpid() < 0 { return 1 }\n    return 13\n}\n' > "$work/probe.mlx"
    "$compiler" --quiet $brix "$work/probe.mlx" -o "$work/probe"
    [[ "$(linking_of "$work/probe")" == *interpreter*librar* ]] || fail "the negative control: a brixOS program calling a C function was not found dynamic"
    statics=0
    for program in flux impulse impulsectl ignition kepler launch orbit horizon nebula bin/cat bin/echo; do
        linking=$(linking_of "$work/$program")
        if [[ -n "$linking" ]]; then problem "$program on the image has $linking"; else statics=$((statics + 1)); fi
    done
    (( statics < 11 )) || echo "ok   the image's 11 programs are static (no interpreter, no dynamic section, no library; a probe calling C is found)"
else
    echo "skip the image's programs static: no readelf"
fi

# The QEMU monitor on a socket: screen dumps, keys, the mouse.
monitor() {
    python3 - "$work/monitor" "$@" <<'PY'
import socket, sys, time
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.connect(sys.argv[1])
s.settimeout(0.3)
def drain():
    try:
        while s.recv(4096): pass
    except socket.timeout:
        pass
drain()
for command in sys.argv[2:]:
    s.sendall((command + "\n").encode())
    time.sleep(0.15)
    drain()
PY
}

rm -f "$work/input"
mkfifo "$work/input"
: > "$work/serial.txt"
qemu-system-x86_64 -m 1G -display none -monitor "unix:$work/monitor,server,nowait" -no-reboot -cpu max -serial stdio \
    -kernel "$work/brix.img" < "$work/input" > "$work/serial.txt" 2>&1 &
qemu_pid=$!
exec 3> "$work/input"
output() { sed 's/\x1b\[K//g' "$work/serial.txt" | tr '\r' '\n'; }
count_of() { output | grep -c -- "$1" || true; }
# Waits for a line (x times); the run ends without it.
wait_for() {
    local tries=0 want=${2:-1}
    while (( $(count_of "$1") < want )); do
        (( tries++ < 900 )) || fail "no \"$1\" (x$want) on the serial line"
        kill -0 "$qemu_pid" 2> /dev/null || fail "QEMU ended"
        sleep 0.1
    done
}
# The cursor (in the screen's middle when the compositor starts) to a
# place on the 1024x768 screen: QEMU's mouse moves it by what is asked.
px=512
py=384
pointer() {
    local steps=() dx dy
    while (( px != $1 || py != $2 )); do
        dx=$(( $1 - px ))
        dy=$(( $2 - py ))
        (( dx > 40 )) && dx=40
        (( dx < -40 )) && dx=-40
        (( dy > 40 )) && dy=40
        (( dy < -40 )) && dy=-40
        steps+=("mouse_move $dx $dy")
        px=$((px + dx))
        py=$((py + dy))
    done
    (( ${#steps[@]} == 0 )) || monitor "${steps[@]}"
    sleep 0.4
}
shot() {
    monitor "screendump $work/$1.ppm"
    sleep 0.6
    [[ -s $work/$1.ppm ]] || fail "QEMU wrote no screen dump $1"
}

for (( i = 0; i < 100; i++ )); do [[ -S $work/monitor ]] && break; sleep 0.1; done
wait_for '^impulse: brixOS.s init$'
wait_for '^launch: orbit$'
wait_for '^layer: horizon 1024x30 at 0,0 in layer 2$'
wait_for '^root@brix:[^#]*# '
sleep 2
echo "ok   the desktop is up: the compositor, the launcher, the dock and the top bar"

# Nebula from the launcher: Super, the first letters, Enter.
maps=$(count_of '^map: ')
shown=$(count_of '^focus: launch$')
monitor "sendkey meta_l"
wait_for '^focus: launch$' $((shown + 1))
sleep 1
monitor "sendkey n" "sendkey e" "sendkey b" "sendkey ret"
wait_for 'nebula: drawing on the '
wait_for '^map: ' $((maps + 1))
sleep 4
echo "ok   nebula started from the launcher: $(output | grep -o 'nebula: drawing on the .*' | tail -n 1)"

# The window's size and place as the compositor says them (the last
# "window: WxH at X,Y" after its map).
geometry=$(output | awk -v skip="$maps" '/^map: / { seen++ } seen > skip && /^window: [0-9]+x[0-9]+ at -?[0-9]+,-?[0-9]+$/ { last = $0 } END { print last }')
read -r ww wh wx wy <<< "$(sed -E 's/^window: ([0-9]+)x([0-9]+) at (-?[0-9]+),(-?[0-9]+)$/\1 \2 \3 \4/' <<< "${geometry:-window: 0x0 at 0,0}")"
if [[ -z $geometry ]]; then
    problem "the compositor did not say the size of nebula's window"
elif (( ww > 0 && wh > 0 && wx >= 0 && wy >= 0 && wx + ww <= 1024 && wy + wh <= 768 )); then
    echo "ok   nebula's window is on the 1024 x 768 screen: ${ww}x${wh} at $wx,$wy (it asks for 1280 x 800)"
else
    problem "nebula's window is not on the 1024 x 768 screen: ${ww}x${wh} at $wx,$wy"
fi

# The canvas: the white image in the window, its middle and its extent.
shot start
read -r white cx cy left right <<< "$(python3 - "$work/start.ppm" "$wx" "$wy" "$ww" "$wh" <<'PY'
import sys
data = open(sys.argv[1], "rb").read()
parts = data.split(b"\n", 3)
width, height = map(int, parts[1].split())
pixels = parts[3]
wx, wy, ww, wh = map(int, sys.argv[2:6])
x0, y0 = max(wx, 0), max(wy, 0)
x1, y1 = min(wx + ww, width), min(wy + wh, height)
count = 0
sx = sy = 0
left, right = width, -1
for y in range(y0, y1):
    row = y * width * 3
    for x in range(x0, x1):
        i = row + x * 3
        if pixels[i] == 255 and pixels[i + 1] == 255 and pixels[i + 2] == 255:
            count += 1
            sx += x
            sy += y
            left = min(left, x)
            right = max(right, x)
if count == 0:
    print(0, 0, 0, 0, 0)
else:
    print(count, sx // count, sy // count, left, right)
PY
)"
if (( white > 20000 )); then
    echo "ok   the window shows the canvas with the new image ($white white pixels, its middle at $cx,$cy)"
else
    problem "the window does not show the white image ($white white pixels in it)"
fi

# The header along the window's top (44 pixels at scale 1): the prism
# line in its last row, from 12 pixels in to the window's right edge.
# On the desktop the header is glass over what lies behind the window,
# so the line is known by how it stands out of that glass: its pixels
# apart from the row above (the header's plain glass, which none of the
# header's parts reaches) and from the row under it (the brush bar's
# glass), the row left of where it starts like the glass above, and its
# two ends apart (the prism's first and third colours). (That its pixels
# are coloured says little there: the plain glass over brixOS's
# wallpaper is about as coloured.)
header_line() {
    python3 - "$1" "$2" "$3" "$4" <<'PY'
import sys
data = open(sys.argv[1], "rb").read()
parts = data.split(b"\n", 3)
width, height = map(int, parts[1].split())
pixels = parts[3]
wx, y, ww = map(int, sys.argv[2:5])
def at(x, y):
    i = (y * width + x) * 3
    return tuple(pixels[i:i + 3])
def apart(a, b): return sum(abs(p - q) for p, q in zip(a, b))
xs = [x for x in range(wx + 12, wx + ww) if 0 <= x < width]
before = [x for x in range(wx + 1, wx + 12) if 0 <= x < width]
if not xs or not 1 <= y < height - 1:
    print("not on the screen")
    sys.exit()
above = sum(1 for x in xs if apart(at(x, y), at(x, y - 1)) >= 60)
under = sum(1 for x in xs if apart(at(x, y), at(x, y + 1)) >= 60)
plain = sum(1 for x in before if apart(at(x, y), at(x, y - 1)) <= 12)
ends = apart(at(xs[0], y), at(xs[-1], y))
if above * 100 < len(xs) * 98: print("like the row above at %d of %d pixels" % (len(xs) - above, len(xs)))
elif under * 100 < len(xs) * 98: print("like the row under at %d of %d pixels" % (len(xs) - under, len(xs)))
elif plain < len(before): print("left of its start unlike the glass above at %d of %d pixels" % (len(before) - plain, len(before)))
elif ends < 80: print("its ends alike: %s and %s" % (at(xs[0], y), at(xs[-1], y)))
else: print("ok %d" % len(xs))
PY
}
header=$(header_line "$work/start.ppm" "$wx" $((wy + 43)) "$ww")
if [[ $header == ok* ]]; then
    echo "ok   the header's prism line along its bottom (${header#ok } pixels)"
else
    problem "the header's prism line: $header"
fi

# A stroke over the image's middle, then Ctrl+Z.
count_dark() {
    python3 - "$work/$1.ppm" "$cx" "$cy" <<'PY'
import sys
data = open(sys.argv[1], "rb").read()
parts = data.split(b"\n", 3)
width, height = map(int, parts[1].split())
pixels = parts[3]
cx, cy = int(sys.argv[2]), int(sys.argv[3])
dark = 0
for y in range(cy - 3, cy + 4):
    for x in range(cx - 50, cx + 51):
        i = (y * width + x) * 3
        if max(pixels[i], pixels[i + 1], pixels[i + 2]) < 90: dark += 1
print(dark)
PY
}
if (( white > 20000 )); then
    before=$(count_dark start)
    pointer $((cx - 60)) "$cy"
    monitor "mouse_button 1"
    pointer $((cx + 60)) "$cy"
    monitor "mouse_button 0"
    sleep 1.5
    shot stroke
    painted=$(count_dark stroke)
    if (( painted > before + 60 )); then
        echo "ok   a stroke dragged over the image paints ($painted dark pixels along it, $before before)"
    else
        problem "a stroke dragged over the image does not paint ($painted dark pixels along it, $before before)"
    fi
    monitor "sendkey ctrl-z"
    sleep 1.5
    shot undone
    left_over=$(count_dark undone)
    if (( left_over <= before + 5 )); then
        echo "ok   Ctrl+Z takes the stroke back ($left_over dark pixels there again)"
    else
        problem "Ctrl+Z does not take the stroke back ($left_over dark pixels there, $before before the stroke)"
    fi
fi

# The screen dumps kept, the one with the stroke as a PNG.
if [[ -n ${NEBULA_SHOTS:-} ]]; then
    mkdir -p "$NEBULA_SHOTS"
    for dump in start stroke; do [[ -f $work/$dump.ppm ]] && cp "$work/$dump.ppm" "$NEBULA_SHOTS/"; done
    if [[ -f $work/stroke.ppm ]]; then
        python3 - "$work/stroke.ppm" "$NEBULA_SHOTS/brixos.png" <<'PY'
import struct, sys, zlib
data = open(sys.argv[1], "rb").read()
parts = data.split(b"\n", 3)
width, height = map(int, parts[1].split())
pixels = parts[3][:width * height * 3]
rows = b"".join(b"\0" + pixels[y * width * 3:(y + 1) * width * 3] for y in range(height))
def chunk(kind, body):
    return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body) & 0xFFFFFFFF)
png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b"")
open(sys.argv[2], "wb").write(png)
PY
        echo "ok   the screen dumps in $NEBULA_SHOTS (brixos.png: the stroke)"
    fi
fi

printf 'impulsectl poweroff\r' >&3
wait_for '^impulse: poweroff$'
wait_for '^brixOS: powering off$'
for (( i = 0; i < 100; i++ )); do kill -0 "$qemu_pid" 2> /dev/null || break; sleep 0.1; done
kill -0 "$qemu_pid" 2> /dev/null && fail "QEMU did not power off"
qemu_pid=
if (( problems > 0 )); then
    echo "$problems of the checks failed"
    exit 1
fi
echo PASS
