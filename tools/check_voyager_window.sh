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
#   7. The wheel goes past the page's thread, a press does not: a click
#      right before and right after the wheel hits what was under the
#      pointer then, in the page and in a box that scrolls, on a page
#      that is idle, one that computes 300 of 350 ms and one that hangs;
#      a page that prevents the wheel is not scrolled, busy or not
#      (projects/voyager/tests/wheelpress.html).
#   8. A real wheel, 240 steps, 16 ms apart, over a page that computes 300
#      of every 350 ms, by the processor's compositor: at least 20 scrolled
#      pictures a second, and half of the steps seen within 120 ms (said;
#      tools/scroll_seen.py. Measured: 58 a second, 13 ms. Before the
#      scrolling had its thread: 8 a second, 190 ms).
#   9. The keys are the clicked frame's, on a page that is idle and on one
#      that computes 300 of every 350 ms (projects/voyager/tests/ruler.html):
#      End and Home go to the end and the beginning of the page, of a box
#      that scrolls and of an iframe, a field in the iframe is typed into,
#      and the page hears which keys are held at a wheel step.
#  10. A page that becomes shorter under the wheel, in an update that
#      computes for 400 ms while the wheel turns on: it ends at its new
#      end, not beyond it with nothing to see, and is scrolled back from
#      there (ruler.html?cut).
#  11. At rest, under a page that does nothing, the window's thread sleeps:
#      it wakes at most 25 times a second (said; its wakes tell it what
#      there is, and it looks by itself ten times a second).
#  12. The pages' thread gives back what each of its turns took: under a page
#      that computes and writes a title a second, the arena it runs in (the
#      256 MiB of voyager_run's export) grows by less than 30 kB in eight
#      seconds. (It grew by 5 kB a second at rest and by 17 under a busy page:
#      Voyager ended after hours.)
#  13. A tab behind another, with an animation that never ends, does not keep
#      the frame clock awake (it woke 60 times a second).
#  14. A frame of the page's that does not come holds a draw for a time and
#      the window not at all: the window is closed over a script that never
#      ends while its draw waits for that page (--no-compositing, where the
#      page paints its frame itself; a card that hangs holds it the same way),
#      and a frame that is late is shown when it is there.
#
#   tools/check_voyager_window.sh [--voyager PROGRAM] [--keep DIR]
#     (Voyager built before: ./mlx build webkit-mlx-voyager. About two
#     minutes and a half. --keep: the logs and pictures, kept in DIR)
set -uo pipefail
# (No ad lists fetched from their server: tools/check_voyager_filters.sh.)
export VOYAGER_BLOCK_ADS=0 VOYAGER_BLOCK_TRACKERS=0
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

# run NAME PAGE [OPTION]: Voyager right under the test host, which plays NAME.script;
# its status in `status`, its trace in NAME.log, the host's (each line with
# the monotonic clock's milliseconds before it) in NAME.host.
status=0
run() {
    local name=$1 target=$2 option=${3:-} host_pid
    log=$work/$name.log
    { "$work/test-host" "host-$name" "$work/us.xkb" "$work/$name.script" 2>&1; echo "host ends with $?"; } |
        python3 -I -c 'import sys, time
for line in sys.stdin:
    print("%.1f %s" % (time.monotonic() * 1000, line.rstrip()), flush=True)' > "$work/$name.host" &
    host_pid=$!
    for _ in $(seq 1 100); do [[ -S "$XDG_RUNTIME_DIR/host-$name" ]] && break; sleep 0.05; done
    status=0
    WAYLAND_DISPLAY="host-$name" VOYAGER_TRACE=1 MLX_THREAD_CHECK=1 timeout 90 "$voyager" $option "$target" > /dev/null 2> "$log" || status=$?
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

# 7: rows of 96 pixels, five steps of the wheel are 150; the pointer is 200
# from the page's top, on row2, then row3 (350), row5 (500); in the box, 160
# from its top, on item5, then item10 and item15.
turn() { for _ in 1 2 3 4 5; do echo "scroll 2560"; done; }
press_page=file://$repo_root/projects/voyager/tests/wheelpress.html
while read -r name query place script title what <&3; do
    {
        echo "title wp"; echo "wait 1200"
        if [[ $place == box ]]; then at 850 190; else at 400 200; fi
        for act in ${script//,/ }; do
            case $act in wheel) turn ;; click) click ;; *) echo "wait $act" ;; esac
        done
        echo "wait 2500"; echo "close"
    } > "$work/press-$name.script"
    run "press-$name" "$press_page?$query"
    ends_well "$what"
    last=$(grep "^voyager: title wp" "$log" | tail -1)
    grep -qx "voyager: title wp ${title//_/ }" <<< "$last" || fail "$what: the page saw \"$last\", not \"${title//_/ }\""
    echo "ok   $what: what was under the pointer is hit"
done 3<< 'EOF_PRESSES'
idle x page wheel,click,wheel,click row3_up:row3_row5_up:row5_y:300_box:0 a click right after the wheel
before x page click,wheel row2_up:row2_y:150_box:0 a click right before the wheel
busy busy=200,20 page click,wheel,click,wheel,click row2_up:row2_row3_up:row3_row5_up:row5_y:300_box:0 clicks between turns of the wheel over a page that computes
hang hang=3000,1500 page 1000,click,wheel,300,click,wheel,2500 row2_up:row2_row3_up:row3_y:300_box:0 clicks between turns of the wheel over a page that hangs
box busy=300,50 box wheel,click,wheel,click item10_up:item10_item15_up:item15_y:0_box:300 clicks in a box that scrolls, in a page that computes
listens listen&busy=300,50 page wheel,click,wheel,click row3_up:row3_row5_up:row5_y:300_box:0 clicks and wheel over a page that computes and may prevent the wheel
prevents prevent&busy=300,50 page wheel,click,wheel,click \(w_\)*row2_up:row2_\(w_\)*row2_up:row2_y:0_box:0 clicks and wheel over a page that computes and prevents the wheel
EOF_PRESSES

# 8
{
    echo "title ts"; echo "wait 4000"; at 400 400; echo "display 60"; echo "times $work/roll.times"; echo "rows $work/roll.rows"
    echo "wait 200"; echo "roll 2560 240 16"; echo "wait 1500"; echo "times"; echo "close"
} > "$work/roll.script"
export MLX_COMPOSITING=cpu
run roll "file://$repo_root/projects/voyager/tests/threadscroll.html?spin=300&every=350"
unset MLX_COMPOSITING
ends_well "a real wheel over a page that computes"
seen=$(python3 tools/scroll_seen.py "$work/roll.times" "$work/roll.rows" --pixels 30) || fail "tools/scroll_seen.py failed: $seen"
echo "$seen"
read -r scrolled latency <<< "$(sed -nE 's/^shown .*\(([0-9.]+) scrolled further.*/\1/p; s/^latency [^0-9]*([0-9.]+).*/\1/p' <<< "$seen" | tr '\n' ' ')"
awk -v scrolled="${scrolled:-0}" -v latency="${latency:-9999}" 'BEGIN { exit !(scrolled >= 20 && latency <= 120) }' || fail "a real wheel over a page that computes 300 of every 350 ms: $seen"
echo "ok   a real wheel over a page that computes 300 of every 350 ms: $scrolled scrolled pictures a second, a step seen after $latency ms (the median)"

# 9
for busy in "" "&busy=300,50"; do
    {
        echo "title ruler y:0"; echo "wait 1000"
        at 100 700; click; echo "down 107"; echo "up 107"; echo "title ruler y:63140 "; echo "down 102"; echo "up 102"; echo "title ruler y:0 "
        at 400 300; click; echo "down 107"; echo "up 107"; echo "title box:7600 "
        at 800 300; click; echo "down 107"; echo "up 107"; echo "title frame:7792 "; echo "down 102"; echo "up 102"; echo "title frame:0 "
        at 800 515; click; echo "type framed"; echo "title typed:framed "
        at 100 700; echo "down 29"; echo "scroll 2560"; echo "title held:ctrl"; echo "up 29"
        echo "down 42"; echo "scroll 2560"; echo "title held:shift"; echo "up 42"; echo "scroll 2560"; echo "title held:none"
        echo "wait 700"; echo "close"
    } > "$work/keys.script"
    run keys "file://$repo_root/projects/voyager/tests/ruler.html?box&frame&field&held$busy"
    ends_well "keys in a page, a box and an iframe${busy:+ (it computes)}: the last title was \"$(grep "^voyager: title" "$log" | tail -1)\""
    grep -q "^voyager: title ruler y:90 box:7600 frame:0 .* typed:framed held:none$" "$log" || fail "keys in a page, a box and an iframe${busy:+ (it computes)}: the page is left at \"$(grep "^voyager: title" "$log" | tail -1)\""
done
echo "ok   End and Home in the page, a box and an iframe, letters in the iframe's field, the held keys at the wheel: idle and over a page that computes"

# 10: 5000 pixels high, 2000 after the cut; the window shows 860 of them (part
# 5 left it smaller, and Voyager remembers that).
for steps in 16 40; do
    {
        echo "title ruler y:0"; echo "resize 1440 900"; echo "title size:1220x860"; echo "wait 500"; at 600 400; echo "roll 7680 $steps 16"; echo "wait 1200"
        echo "title ruler y:"; echo "scroll -7680"; echo "wait 700"; echo "close"
    } > "$work/cut.script"
    run cut "file://$repo_root/projects/voyager/tests/ruler.html?high=5000&fixed&cut=800,3000,400"
    ends_well "a page cut short under $steps steps of the wheel: the last title was \"$(grep "^voyager: title" "$log" | tail -1)\""
    grep -q "^voyager: title ruler y:1140 " "$log" || fail "a page cut short under $steps steps of the wheel is not brought to its new end, 1140: $(grep "^voyager: title" "$log" | tail -3)"
    grep -q "ruler y:1050 " <<< "$(grep "^voyager: title" "$log" | tail -1)" || fail "a page cut short under $steps steps of the wheel is not scrolled back from its end: $(grep "^voyager: title" "$log" | tail -3)"
done
echo "ok   a page that becomes shorter while the wheel turns on over its long update stands at its new end, and is scrolled back from there"

# 11: the thread's switches (what it slept and woke) over four seconds.
{ echo "title ruler y:0"; echo "wait 300"; at 600 400; echo "scroll 7680"; echo "wait 8500"; echo "close"; } > "$work/rest.script"
python3 -I - "$XDG_RUNTIME_DIR" > "$work/rest.wakes" << 'PYTHON' &
import glob, os, re, sys, time
def window():
    for task in glob.glob("/proc/[0-9]*/task/[0-9]*/comm"):
        try:
            if open(task).read() != "window\n": continue
            said = open(task.split("/task/")[0] + "/environ", "rb").read().split(b"\0")
            if b"WAYLAND_DISPLAY=host-rest" in said and b"XDG_RUNTIME_DIR=" + os.fsencode(sys.argv[1]) in said: return os.path.dirname(task)
        except OSError: pass
def wakes(task): return sum(int(n) for n in re.findall(r"ctxt_switches:\s+(\d+)", open(task + "/status").read()))
until = time.monotonic() + 30
while not (task := window()) and time.monotonic() < until: time.sleep(0.1)
time.sleep(4)
before, begun = wakes(task), time.monotonic()
time.sleep(4)
print(round((wakes(task) - before) / (time.monotonic() - begun)))
PYTHON
looks=$!
run rest "file://$repo_root/projects/voyager/tests/ruler.html"
wait "$looks" || fail "the window's thread at rest was not found"
ends_well "a page at rest"
wakes=$(cat "$work/rest.wakes")
[[ "$wakes" -le 25 ]] || fail "at rest the window's thread wakes $wakes times a second"
echo "ok   at rest the window's thread wakes $wakes times a second"

# 12 and 13: looked at from beside: LOOK NAME BEFORE SPAN: after BEFORE seconds
# of a run under host-NAME, over SPAN seconds, what its largest arena of 256 MiB
# grew by (kB) and how often a second its frame clock woke.
look() {
    python3 -I - "$XDG_RUNTIME_DIR" "$1" "$2" "$3" > "$work/$1.look" << 'PYTHON'
import glob, os, re, sys, time
runtime, name, before, span = sys.argv[1], sys.argv[2], float(sys.argv[3]), float(sys.argv[4])
def voyager():
    for task in glob.glob("/proc/[0-9]*/task/[0-9]*/comm"):
        try:
            if open(task).read() != "window\n": continue
            said = open(task.split("/task/")[0] + "/environ", "rb").read().split(b"\0")
            if b"WAYLAND_DISPLAY=host-" + name.encode() in said and b"XDG_RUNTIME_DIR=" + os.fsencode(runtime) in said: return task.split("/task/")[0]
        except OSError: pass
def arenas(process):
    found, at = {}, None
    for line in open(process + "/smaps"):
        head = re.match(r"([0-9a-f]+)-([0-9a-f]+) rw\S* \S+ \S+ \d+\s*$", line)
        if head: at = head[1] if 200 << 20 <= int(head[2], 16) - int(head[1], 16) <= 300 << 20 else None
        elif re.match(r"[0-9a-f]+-[0-9a-f]+ ", line): at = None
        elif at and line.startswith("Rss:"): found[at] = int(line.split()[1])
    return found
def clock(process):
    wakes = 0
    for task in glob.glob(process + "/task/*"):
        if open(task + "/comm").read().startswith("MlxDisplayLink"):
            wakes += sum(int(n) for n in re.findall(r"ctxt_switches:\s+(\d+)", open(task + "/status").read()))
    return wakes
until = time.monotonic() + 30
while not (process := voyager()) and time.monotonic() < until: time.sleep(0.1)
time.sleep(before)
grown, woke, begun = arenas(process), clock(process), time.monotonic()
time.sleep(span)
after = arenas(process)
print(len(after), max((after[at] - grown.get(at, 0) for at in after), default=-1), round((clock(process) - woke) / (time.monotonic() - begun)))
PYTHON
}

# 12
printf 'title events\nwait 13500\nclose\n' > "$work/arena.script"
look arena 4 8 &
looks=$!
run arena "$page?busy=30,20"
wait "$looks" || fail "the pages' thread was not looked at"
ends_well "a page that computes, looked at for eight seconds"
read -r arenas grown _ < "$work/arena.look"
[[ "$arenas" -ge 1 ]] || fail "no arena of 256 MiB was found: look at what the pages' thread runs in now"
[[ "$grown" -lt 30 ]] || fail "the arena of the pages' thread grew by $grown kB in eight seconds"
echo "ok   the pages' thread gives back what its turns took: its arena grew by $grown kB in eight seconds"

# 13
{ echo "title animation"; echo "wait 1000"; ctrl 20; echo "wait 9000"; echo "close"; } > "$work/behind.script"
look behind 5 3 &
looks=$!
run behind "file://$repo_root/projects/voyager/tests/animation.html"
wait "$looks" || fail "the frame clock was not looked at"
ends_well "an animation in a tab behind"
read -r _ _ woke < "$work/behind.look"
[[ "$woke" -le 20 ]] || fail "an animation in a tab behind wakes the frame clock $woke times a second"
echo "ok   an animation in a tab behind: the frame clock wakes $woke times a second"

# 14
{ echo "title hang:ready"; echo "wait 500"; echo "down 30"; echo "up 30"; echo "wait 1200"; ctrl 42 48; echo "wait 1500"; echo "close"; } > "$work/latedraw.script"
run latedraw "file://$repo_root/projects/voyager/tests/hang.html?forever" --no-compositing
grep -q "^voyager: the page's frame is late$" "$log" || fail "no draw waited for a page that hangs (--no-compositing)"
ends_well "the window closed while its draw waits for a page that hangs"
{ echo "title hang:ready"; echo "wait 500"; echo "down 30"; echo "up 30"; echo "wait 1200"; ctrl 42 48; echo "wait 7500"; echo "close"; } > "$work/lateshown.script"
run lateshown "file://$repo_root/projects/voyager/tests/hang.html" --no-compositing
ends_well "a frame that comes late"
grep -q "^voyager: the late frame is there$" "$log" || fail "the frame that was late never came"
echo "ok   a page's frame that is late, and one that never comes: the window goes on, is closed, status 0"
log=
echo "check_voyager_window.sh: all checks passed"
