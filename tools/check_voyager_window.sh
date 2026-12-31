#!/usr/bin/env bash
# Voyager's window on its own thread under load (projects/voyager/README.md
# "Threads"): what tools/check_voyager.sh's part 30 shows once, played hard,
# with the thread runtime's checks on (MLX_THREAD_CHECK=1) and Voyager's
# exit status looked at. projects/voyager/tests/events.html says in its
# title what reached the page.
#
#   1. The toolbar answers while a page's script computes 300 of every
#      350 ms: Ctrl+Shift+B folds the sidebar, twelve times, and the
#      median time from the key to the window's next picture is under
#      100 ms (said).
#   2. No input is lost or changes its place behind such a script: ten
#      letters, ten clicks with motions between them, in their order.
#   3. A run of pointer motions, of which the page is told the last, is
#      not a page that does not answer.
#      Nor does a page end Voyager by a title of 200 kB, ten times a
#      second (a request to the compositor has 4096 bytes).
#   4. Ctrl+C and, before the page has answered, Ctrl+V: what was just
#      copied is pasted, in the page and in the address field (on our
#      compositor, which has the clipboard).
#   5. A storm of new, closed and changed tabs, sizes, wheel steps,
#      clicks and folds, a few ms apart, over a page that computes: the
#      window and the engine have the same tabs at the end, the last size
#      is the page's, and Voyager ends with status 0.
#   6. The window closed at eight moments of a page's start, and over
#      scripts that never end (a loop, promises, a loop that catches
#      everything): status 0 each time, the endless scripts ended by the
#      asking (not by leaving the page behind), nothing left running.
#
#   tools/check_voyager_window.sh [--voyager PROGRAM] [--keep DIR]
#     (Voyager built before: ./mlx build webkit-mlx-voyager. About two
#     minutes. --keep: the logs and pictures, kept in DIR)
set -uo pipefail
repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
voyager=$repo_root/mlx-out/webkit/mlx/bin/voyager
keep=""
while [[ $# -gt 0 ]]; do
    case $1 in
        --voyager) voyager=$(realpath "$2"); shift ;;
        --keep) keep=$2; shift ;;
        *) echo "FAIL unknown argument $1" >&2; exit 1 ;;
    esac
    shift
done
[[ -x "$voyager" ]] || { echo "FAIL $voyager is missing (./mlx build webkit-mlx-voyager)" >&2; exit 1; }
compiler=${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}

work=$(mktemp -d)
cleanup() {
    [[ -n "$keep" ]] && mkdir -p "$keep" && cp "$work"/*.log "$work"/*.host "$work"/*.script "$keep"/ 2> /dev/null
    rm -rf -- "$work"
}
trap cleanup EXIT
log=
fail() { [[ -n "$log" ]] && tail -60 "$log" >&2; echo "FAIL $1" >&2; exit 1; }
export XDG_RUNTIME_DIR="$work/runtime" XDG_CONFIG_HOME="$work/config" XDG_STATE_HOME="$work/state" HOME="$work/home"
mkdir -m 700 "$XDG_RUNTIME_DIR"
mkdir -p "$XDG_CONFIG_HOME/mlx" "$HOME"
echo "color-scheme = light" > "$XDG_CONFIG_HOME/mlx/appearance.conf"
# (No desktop's bus: no sound server, no media session.)
unset DBUS_SESSION_BUS_ADDRESS
serif=$(find /usr/share/fonts /usr/local/share/fonts -name LiberationSerif-Regular.ttf -print -quit 2> /dev/null)
[[ -n "$serif" ]] || fail "no Liberation fonts (LiberationSerif-Regular.ttf) in /usr/share/fonts"
cat > "$work/fonts.conf" << XML
<?xml version="1.0"?>
<fontconfig>
    <dir>$(dirname "$serif")</dir>
</fontconfig>
XML
export FONTCONFIG_FILE="$work/fonts.conf"
command -v xkbcli > /dev/null || fail "xkbcli is not installed"
xkbcli compile-keymap --layout us > "$work/us.xkb"
"$compiler" --quiet tools/wayland-test-host/main.mlx -o "$work/test-host" || fail "the test host does not compile"
"$compiler" --quiet projects/desktop/compositor/main.mlx -o "$work/kepler" || fail "the compositor does not compile"

page=file://$repo_root/projects/voyager/tests/events.html
# The page's place in Voyager's own window (1440 x 900, the sidebar open).
page_x=220
page_y=40
ctrl() { echo "down 29"; for key in "$@"; do echo "down $key"; done; for key in "$@"; do echo "up $key"; done; echo "up 29"; }
at() { echo "pointer $(( page_x + $1 )) $(( page_y + $2 ))"; }
click() { echo "press 272"; echo "release 272"; }

# run NAME PAGE: Voyager right under the test host, which plays NAME.script;
# its status in `status`, its trace in NAME.log, the host's (each line with
# the monotonic clock's milliseconds before it) in NAME.host.
status=0
run() {
    local name=$1 target=$2 host_pid
    log=$work/$name.log
    { "$work/test-host" "host-$name" "$work/us.xkb" "$work/$name.script" 2>&1; echo "host ends with $?"; } |
        python3 -I -c 'import sys, time
for line in sys.stdin:
    print("%.1f %s" % (time.monotonic() * 1000, line.rstrip()), flush=True)' > "$work/$name.host" &
    host_pid=$!
    for _ in $(seq 1 100); do [[ -S "$XDG_RUNTIME_DIR/host-$name" ]] && break; sleep 0.05; done
    status=0
    WAYLAND_DISPLAY="host-$name" VOYAGER_TRACE=1 MLX_THREAD_CHECK=1 timeout 90 "$voyager" "$target" > /dev/null 2> "$log" || status=$?
    wait "$host_pid"
    grep -q "host ends with 0$" "$work/$name.host" || fail "the test host failed ($name): $(tail -1 "$work/$name.host")"
}
ends_well() { [[ $status -eq 0 ]] || fail "$1: Voyager ended with status $status"; }

# 1
{
    echo "title events"; echo "wait 1500"; echo "display 60"; echo "times $work/fold.times"; echo "wait 500"
    for _ in $(seq 12); do ctrl 42 48; echo "wait 600"; done
    echo "times"; echo "close"
} > "$work/fold.script"
run fold "$page?busy=300,50"
ends_well "the sidebar folded over a page that computes"
folds=$(python3 -I - "$work/fold.host" "$work/fold.times" << 'PYTHON'
import sys
keys = [float(line.split()[0]) for line in open(sys.argv[1]) if line.rstrip().endswith("host: down 48")]
pictures, last = [], None
for line in open(sys.argv[2]):
    when, picture = line.split()
    if picture != last:
        pictures.append(float(when))
        last = picture
waits = sorted(min((p - key for p in pictures if p >= key - 1), default=1e9) for key in keys)
print(len(keys), round(waits[len(waits) // 2]), round(waits[-1]))
PYTHON
)
read -r keys median worst <<< "$folds"
[[ "$keys" == 12 && "$median" -lt 100 ]] || fail "the sidebar over a page that computes 300 of 350 ms: the next picture $median ms (the median of $keys) after the key, $worst at most"
echo "ok   over a page that computes 300 of every 350 ms the sidebar's fold is seen $median ms after its key (the median of 12; $worst at most)"

# 2
{
    echo "title events"; echo "wait 1000"; at 100 35; click; echo "wait 100"
    for key in 30 48 46 32 18 33 34 35 23 36; do echo "down $key"; echo "up $key"; echo "wait 30"; done
    for i in $(seq 10); do at $(( 30 + i * 5 )) 210; at $(( 32 + i * 5 )) 215; click; echo "wait 45"; done
    echo "wait 2500"; echo "close"
} > "$work/input.script"
run input "$page?busy=300,50"
ends_well "keys and clicks over a page that computes"
wanted="events field:abcdefghij clicks:10 seen:duabcdefghijdudududududududududu size:1220x860"
grep -qxF "voyager: title $wanted" "$log" || fail "keys and clicks over a page that computes: the page saw \"$(grep "^voyager: title" "$log" | tail -1)\", not \"$wanted\""
echo "ok   ten letters and ten clicks reach a page that computes, all of them, in their order"

# 3
{
    echo "title events"; echo "wait 1000"
    for i in $(seq 60); do at $(( 100 + i * 7 )) $(( 300 + i * 3 )); done
    echo "wait 2500"; echo "close"
} > "$work/motions.script"
run motions "$page"
ends_well "a run of motions"
if grep -q "does not answer" "$log" "$work/motions.host"; then fail "after a run of pointer motions the page is said not to answer"; fi
echo "ok   sixty motions in a run: the page, told the last, is not said not to answer"
printf 'title events 5\nwait 1500\nclose\n' > "$work/title.script"
run title "$page?title"
ends_well "a page with a title of 200 kB"
longest=$(python3 -I - "$work/title.host" << 'PYTHON'
import re, sys
print(max(len(found[1]) for line in open(sys.argv[1], "rb") if (found := re.search(rb"host: title (.*)$", line)) and found[1].decode()))
PYTHON
)
[[ "$longest" -gt 1000 && "$longest" -le 1024 ]] || fail "of a title of 200 kB the compositor is told $longest bytes, not the first 1024 at most"
echo "ok   a page with a title of 200 kB, another ten times a second: the window's title is its first $longest bytes, whole characters"

# 4: in the nested compositor, where the page is found by its blue box.
nested() {
    local name=$1 target=$2 host_pid
    log=$work/$name.log
    printf '#!/bin/sh\nVOYAGER_TRACE=1 MLX_THREAD_CHECK=1 exec "%s" "%s" 2> "%s"\n' "$voyager" "$target" "$log" > "$work/$name-run"
    chmod +x "$work/$name-run"
    "$work/test-host" "host-$name" "$work/us.xkb" "$work/$name.script" > "$work/$name.host" 2>&1 &
    host_pid=$!
    for _ in $(seq 1 100); do [[ -S "$XDG_RUNTIME_DIR/host-$name" ]] && break; sleep 0.05; done
    WAYLAND_DISPLAY="host-$name" timeout 120 "$work/kepler" --renderer cpu --size 1600x1000 --socket "nested-$name" --run "$work/$name-run" > "$work/$name-compositor.log" 2>&1
    wait "$host_pid" || fail "the test host failed ($name): $(tail -1 "$work/$name.host")"
}
printf 'wait 6000\nshot %s/find.ppm\nclose\n' "$work" > "$work/find.script"
nested find "$page"
found=$(python3 -I - "$work/find.ppm" << 'PYTHON'
import sys
data = open(sys.argv[1], "rb").read()
magic, width, height, most, pixels = data.split(maxsplit=4) if data[:2] == b"P6" else (b"", 0, 0, 0, b"")
width, height = int(width), int(height)
pixels = data[len(data) - width * height * 3:]
for y in range(height):
    row = pixels[y * width * 3:(y + 1) * width * 3]
    x = row.find(b"\x33\x66\xcc" * 100)
    if x >= 0 and x % 3 == 0:
        print(x // 3, y)
        break
PYTHON
)
read -r box_x box_y <<< "$found"
[[ -n "${box_y:-}" ]] || fail "the page's blue box is not seen on the compositor"
page_x=$(( box_x - 20 ))
page_y=$(( box_y - 200 ))
word() { at 80 "$1"; click; click; ctrl 46; }
mkdir -p "$work/words"
echo "<title>the second</title>" > "$work/words/secondword.html"
{
    echo "wait 5000"; word 92; echo "wait 1500"
    word 152; at 400 35; click; ctrl 47; echo "down 45"; echo "up 45"; echo "wait 2000"
    word 92; echo "wait 1500"
    word 152; ctrl 38; echo "type file://$work/words/"; ctrl 47; echo "type .html"; echo "enter"
    echo "wait 3500"; echo "close"
} > "$work/copy.script"
nested copy "$page?busy=300,50"
grep -q "^voyager: title events field:secondwordx " "$log" || fail "Ctrl+C and at once Ctrl+V over a page that computes: \"$(grep -o "title events field:[^ ]*" "$log" | tail -1)\", not the word just copied, then the x"
grep -q "^voyager: url file://$work/words/secondword.html$" "$log" || fail "Ctrl+C, Ctrl+L and at once Ctrl+V: the address was not the word just copied"
echo "ok   Ctrl+C and at once Ctrl+V over a page that computes: the word just copied is pasted, into the page and into the address field"
page_x=220
page_y=40

# 5
python3 -I - "$work/storm.script" "$repo_root/projects/voyager/tests" << 'PYTHON'
import random, sys
random.seed(20261231)
lines = ["title events", "wait 500"]
def ctrl(*keys):
    lines.extend(["down 29"] + ["down %d" % k for k in keys] + ["up %d" % k for k in keys] + ["up 29"])
tabs = 1
for _ in range(200):
    dice = random.random()
    if dice < .2 and tabs < 7:
        ctrl(20)
        tabs += 1
    elif dice < .38 and tabs > 1:
        ctrl(17)
        tabs -= 1
    elif dice < .55:
        ctrl(15)
    elif dice < .65:
        ctrl(42, 48)
    elif dice < .75:
        lines.append("resize %d %d" % (random.randint(500, 1900), random.randint(300, 1000)))
    elif dice < .87:
        lines.extend(["pointer %d %d" % (random.randint(230, 480), random.randint(50, 290)), "scroll %d" % random.choice([2560, -2560, 5120]), "press 272", "release 272"])
    elif dice < .92:
        ctrl(38)
        lines.extend(["type file://%s/%s" % (sys.argv[2], random.choice(["animation.html", "start.html", "events.html", "hang.html"])), "enter"])
    else:
        lines.append("type a")
    lines.append("wait %d" % random.choice([0, 5, 20, 60, 150]))
ctrl(38)
lines.extend(["type file://%s/events.html" % sys.argv[2], "enter", "resize 1240 700", "wait 5000", "close"])
open(sys.argv[1], "w").write("\n".join(lines) + "\n")
PYTHON
run storm "$page?busy=100,30"
ends_well "the storm"
tabs=$(python3 -I - "$log" << 'PYTHON'
import re, sys
window, engine = set(), set()
for line in open(sys.argv[1], errors="replace"):
    if found := re.match(r"voyager: tab (\d+) (opened|closed)$", line):
        (window.add if found[2] == "opened" else window.discard)(found[1])
    if found := re.match(r"voyager: engine (made|closes) tab (\d+)$", line):
        (engine.add if found[1] == "made" else engine.discard)(found[2])
print(len(window) if window and window == engine else "%s and %s" % (sorted(window), sorted(engine)))
PYTHON
)
[[ "$tabs" =~ ^[0-9]+$ ]] || fail "after the storm the window and the engine have other tabs: $tabs"
last=$(grep "^voyager: title events field" "$log" | tail -1)
[[ "$last" =~ size:(1020|1192)x660$ ]] || fail "after the storm the page has not the window's last size (1240x700): \"$last\""
echo "ok   200 tabs, sizes, folds, wheel steps and clicks a few ms apart over a page that computes: the window and the engine have the same tabs ($tabs), the page the last size, status 0"

# 6
for moment in 0 40 150 350 600 900 1400 2100; do
    printf 'wait %d\nclose\n' "$moment" > "$work/close-$moment.script"
    run "close-$moment" "$page?busy=300,20"
    ends_well "the window closed after $moment ms"
done
echo "ok   the window closed at eight moments of a page's start: status 0 each time"
for kind in forever microtasks catching; do
    printf 'title events:begins\nwait 1200\nclose\n' > "$work/$kind.script"
    run "$kind" "$page?$kind"
    ends_well "the window closed over a script that never ends ($kind)"
    grep -q "^voyager: the script that runs is ended$" "$log" || fail "the script that never ends ($kind) was not asked to end"
    if grep -q "Voyager leaves it$" "$log"; then fail "the script that never ends ($kind) did not end when asked"; fi
done
if left=$(pgrep -f "tests/events.html?"); then log=; fail "Voyager is still running: $left"; fi
echo "ok   the window closed over a loop, over promises and over a loop that catches everything, none of which ends: the script is ended a second later, status 0, nothing left"
log=
echo "check_voyager_window.sh: all checks passed"
