#!/usr/bin/env bash
# The whole screen in Voyager (projects/voyager/README.md "The whole
# screen"): a page that asks for it, the user's F11, and every way back, in
# the nested compositor (which gives the screen: its panel and its frames go
# under the window). projects/voyager/tests/fullscreen.html says in its title
# who has the screen and how large the page's view is.
#
#   1. element.requestFullscreen: the page's view is as large as the screen,
#      the stage covers all of it (the screenshot), and
#      the line that says how to leave is there and goes; Escape leaves it,
#      the page does not get the key, and the view is as before.
#   2. document.exitFullscreen by the page's own script leaves it.
#   3. A <video>'s own way (webkitEnterFullscreen: the button of its
#      controls): the same.
#   4. F11 gives any page the screen and takes it back; Ctrl+L brings the
#      toolbar meanwhile.
#   5. Ctrl+T over a page that has the screen, and a page left while an
#      element of it has it: the window is as before.
#
#   tools/check_voyager_fullscreen.sh [--voyager PROGRAM] [--keep DIR]
#     (Voyager built before: ./mlx build webkit-mlx-voyager. Under a
#     minute: the parts run at the same time.)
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
    [[ -n "$keep" ]] && mkdir -p "$keep" && cp "$work"/*.log "$work"/*.ppm "$work"/*.script "$keep"/ 2> /dev/null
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

page=file://$repo_root/projects/voyager/tests/fullscreen.html
screen=1600x1000
pixel_of() {
    python3 -I - "$1" "$2" "$3" << 'PIXEL'
import sys
data = open(sys.argv[1], "rb").read()
parts = data.split(maxsplit=4)
at = (int(sys.argv[3]) * int(parts[1]) + int(sys.argv[2])) * 3
print(parts[4][at:at + 3].hex())
PIXEL
}
# start NAME: Voyager on the page in the nested compositor, played
# NAME.script; its trace in NAME.log.
start() {
    local name=$1
    cat > "$work/$name.run" << RUN
#!/bin/sh
export VOYAGER_TRACE=1
exec "$voyager" "$page" 2> "$work/$name.log"
RUN
    chmod +x "$work/$name.run"
    (
        "$work/test-host" "host-$name" "$work/us.xkb" "$work/$name.script" > "$work/$name-host.log" 2>&1 &
        host_pid=$!
        for _ in $(seq 1 100); do [[ -S "$XDG_RUNTIME_DIR/host-$name" ]] && break; sleep 0.05; done
        WAYLAND_DISPLAY="host-$name" timeout 90 "$work/kepler" --verbose --renderer cpu --size "$screen" --socket "nested-$name" --run "$work/$name.run" > "$work/$name-compositor.log" 2>&1
        wait "$host_pid"
    ) &
}
key() { echo "down $1"; echo "up $1"; }
ctrl() { echo "down 29"; echo "down $1"; echo "up $1"; echo "up 29"; }
click() { echo "pointer $1 $2"; echo "press 272"; echo "release 272"; }
# (Where the window stands: the page's first place in the nested compositor,
# as tools/check_voyager.sh finds it, from a first look.)
{ echo "wait 9000"; echo "shot $work/look.ppm"; echo "close"; } > "$work/look.script"
start look
wait
log=$work/look.log
read -r left top <<< "$(python3 -I - "$work/look.ppm" << 'BOX'
import sys
data = open(sys.argv[1], "rb").read()
parts = data.split(maxsplit=4)
width, at = int(parts[1]), 0
while True:
    at = parts[4].index(bytes.fromhex("3366cc"), at)
    if at % 3 == 0: break
    at += 1
print(at // 3 % width - 20, at // 3 // width - 20)
BOX
)"
[[ -n "${left:-}" ]] || fail "the page is not shown"
go="$(( left + 120 )) $(( top + 40 ))"
film="$(( left + 120 )) $(( top + 100 ))"
leave="$(( left + 120 )) $(( top + 160 ))"
{
    echo "wait 9000"; click $go; echo "wait 1500"; echo "shot $work/stage.ppm"; echo "wait 3500"; echo "shot $work/stage-later.ppm"
    key 1; echo "wait 1500"; echo "shot $work/after.ppm"
    click $go; echo "wait 1500"; click 800 700; echo "wait 1500"; echo "close"
} > "$work/stage.script"
{
    echo "wait 9000"; click $film; echo "wait 1500"; echo "shot $work/film.ppm"; key 1; echo "wait 1500"
    key 87; echo "wait 1500"; echo "shot $work/f11.ppm"; ctrl 38; echo "wait 1000"; echo "shot $work/f11-address.ppm"; key 1; echo "wait 800"; key 87; echo "wait 1500"; echo "close"
} > "$work/film.script"
{
    echo "wait 9000"; click $go; echo "wait 1500"; ctrl 20; echo "wait 1500"; ctrl 17; echo "wait 1000"
    click $leave; echo "wait 5000"; echo "shot $work/left.ppm"; echo "close"
} > "$work/left.script"
start stage
start film
start left
wait
view=$(sed -n '/^voyager: title full:none:/{s/^voyager: title full:none://p;q}' "$work/stage.log")
# 1 and 2
log=$work/stage.log
says() { grep -qx "voyager: title $1" "$log" || fail "$2 (no title $1)"; }
says "full:stage:$screen" "element.requestFullscreen did not give the page the screen"
[[ -n "$view" && "$view" != "$screen" ]] || fail "Escape did not take the page out of the screen"
for at in "2 2" "1597 2" "2 997" "1597 997"; do
    found=$(pixel_of "$work/stage.ppm" $at)
    [[ "$found" == 22aa44 ]] || fail "the stage does not cover the screen (#$found at $at)"
done
[[ "$(pixel_of "$work/stage.ppm" 800 40)" != 22aa44 || "$(pixel_of "$work/stage.ppm" 760 36)" != 22aa44 ]] || fail "the line that says how to leave is not shown"
[[ "$(pixel_of "$work/stage-later.ppm" 800 40)" == 22aa44 && "$(pixel_of "$work/stage-later.ppm" 760 36)" == 22aa44 ]] || fail "the line that says how to leave does not go"
! grep -q "key-Escape" "$log" || fail "the page got the Escape that left the screen"
echo "ok   element.requestFullscreen covers the screen ($screen), Escape leaves it (the view is $view again)"
[[ $(grep -c "^voyager: title full:none:$view$" "$log") -ge 2 ]] || fail "document.exitFullscreen did not leave the screen"
echo "ok   the page's own document.exitFullscreen leaves it"
# 3 and 4
log=$work/film.log
says "full:film:$screen" "the video did not get the screen"
says "full:none:$view" "Escape did not take the video out of the screen"
[[ "$(pixel_of "$work/film.ppm" 2 2)" == 000000 ]] || fail "the video's ground does not cover the screen"
echo "ok   a video's own way covers the screen"
[[ $(grep -c "^voyager: title size:none:$screen$" "$log") -ge 1 ]] || fail "F11 did not give the page the screen"
[[ "$(pixel_of "$work/f11.ppm" 40 40)" == 3366cc ]] || fail "the page is not at the screen's corner after F11"
[[ "$(pixel_of "$work/f11-address.ppm" $(( 220 + 40 )) $(( 40 + 40 )))" == 3366cc ]] || fail "Ctrl+L did not bring the toolbar over F11's screen"
[[ $(grep "^voyager: title size:none" "$log" | tail -1) == "voyager: title size:none:$view" ]] || fail "F11 did not give the screen back"
echo "ok   F11 gives a page the screen and takes it back; Ctrl+L brings the toolbar"
# 5
log=$work/left.log
says "full:none:$view" "Ctrl+T did not take the page out of the screen"
says "full:stage:$screen" "the page did not get the screen"
grep -q "title second" "$log" || fail "the other page was not loaded"
[[ "$(pixel_of "$work/left.ppm" $(( left + 5 )) $(( top - 10 )))" != "$(pixel_of "$work/left.ppm" $(( left + 5 )) $(( top + 5 )))" ]] || fail "the window kept the screen after the page was left"
[[ $(grep -c "^voyager: the whole screen left" "$log") -eq 2 ]] || fail "the window did not leave the screen twice"
echo "ok   another tab, and a page that is left, give the screen back"
echo "check_voyager_fullscreen.sh: all checks passed"
