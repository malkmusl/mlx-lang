#!/usr/bin/env bash
# Voyager's automatic dark mode as its window shows it (projects/webkit/
# PORT.md, "Forced dark mode"; what a page's colours become:
# tools/check_webkit_mlx_dark.sh). Voyager runs as the client of
# tools/wayland-test-host itself, which records every frame it commits:
#
#   1. voyager.conf's rules (projects/voyager/tests/darkness.mlx);
#   2. no white flash: on a dark desktop, from the start on a light page
#      through a new tab, a page whose answer takes a second and its rest
#      another (http-test-server's /slow.html), a reload, back, scrolling
#      and two sizes of the window, no frame has more than 2 percent of
#      bright blocks (dark_measure.py --frames); the same with all sites
#      switched off for what comes before a page's own first painting;
#   3. it is on without a setting; the moon in the toolbar: its tip, a
#      click leaves the site as it is at once, without a reload, and is
#      written into voyager.conf, whose other lines stay; Voyager started
#      again keeps to it (the moon an outline), a click darkens it again
#      and takes the line out;
#   4. Ctrl+Shift+D: all sites as they are ("force-dark = off"), the moon
#      then on for one site; again: all dark;
#   5. the desktop turned light, then dark, while the page is shown: it
#      follows at once, without a reload;
#   6. voyager:// pages keep their own dark design and have no moon, nor
#      has any page on a light desktop; a page dark by its own design
#      (projects/voyager/tests/night.html) keeps its colours, its one
#      light card is darkened, for which there is a moon;
#   7. a page's script finds nothing out (projects/webkit/tests/dark/
#      spy.html);
#   8. a view transition (projects/voyager/tests/transition.html): the
#      pictures it takes of the page are dark as the page is, no frame of
#      it is bright;
#   9. frosted bars that come and go (projects/voyager/tests/glass.html):
#      the layer behind each goes with it. It stayed, with a pointer to a
#      layer that was freed, and the dark mode's next look at the layers
#      ended Voyager.
#
#   tools/check_voyager_dark.sh [--no-build] [--voyager PROGRAM]
#                               [--keep DIR] [PART...]
#     (--voyager: that program, not built; --keep: the pictures, records
#     and logs, kept in DIR; PART: 1 to 9, all by default)
set -uo pipefail
# (No ad lists fetched from their server: tools/check_voyager_filters.sh.)
export VOYAGER_BLOCK_ADS=0 VOYAGER_BLOCK_TRACKERS=0

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
fail() { echo "FAIL $1" >&2; exit 1; }
build=1
keep=""
voyager=$repo_root/mlx-out/webkit/mlx/bin/voyager
parts=()
while [[ $# -gt 0 ]]; do
    case $1 in
        --no-build) build=0 ;;
        --voyager) voyager=$(realpath "$2"); build=0; shift ;;
        --keep) keep=$2; shift ;;
        [1-9]) parts+=("$1") ;;
        *) fail "unknown argument $1" ;;
    esac
    shift
done
wanted() { [[ ${#parts[@]} -eq 0 || " ${parts[*]} " == *" $1 "* ]]; }
command -v xkbcli > /dev/null || fail "xkbcli is not installed"
if [[ $build -eq 1 ]]; then
    ./mlx build libc webkit-mlx-voyager > /dev/null 2>&1 || fail "./mlx build webkit-mlx-voyager"
    echo "ok   ./mlx build webkit-mlx-voyager"
fi
compiler=${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}

work=$(mktemp -d /tmp/mlx-voyager-dark.XXXXXX)
export XDG_RUNTIME_DIR="$work/runtime" XDG_CONFIG_HOME="$work/config" XDG_STATE_HOME="$work/state" HOME="$work/home"
mkdir -m 700 "$XDG_RUNTIME_DIR"
mkdir -p "$XDG_CONFIG_HOME/mlx" "$HOME"
server_pid=""
finish() {
    [[ -n "$keep" ]] && mkdir -p "$keep" && cp "$work"/*.ppm "$work"/*.rec "$work"/*.log "$keep"/ 2> /dev/null
    [[ -n "$server_pid" ]] && kill -- -"$server_pid" 2> /dev/null
    rm -rf -- "$work"
}
trap finish EXIT

# 1
if wanted 1; then
    "$compiler" --quiet projects/voyager/tests/darkness.mlx -o "$work/darkness" || fail "projects/voyager/tests/darkness.mlx does not compile"
    held=$("$work/darkness") || fail "voyager.conf's rules: $held"
    echo "ok   voyager.conf's rules ($held)"
fi

[[ -x "$voyager" ]] || fail "$voyager is missing"
"$compiler" --quiet tools/wayland-test-host/main.mlx -o "$work/test-host" || fail "the test host does not compile"
"$compiler" --quiet tools/http-test-server/main.mlx -o "$work/http-test-server" || fail "tools/http-test-server does not compile"
xkbcli compile-keymap --layout us > "$work/us.xkb"
serif=$(find /usr/share/fonts /usr/local/share/fonts -name LiberationSerif-Regular.ttf 2> /dev/null | { IFS= read -r first; cat > /dev/null; echo "$first"; })
[[ -n "$serif" ]] || fail "no Liberation fonts (LiberationSerif-Regular.ttf) in /usr/share/fonts"
cat > "$work/fonts.conf" << END
<?xml version="1.0"?>
<fontconfig><dir>$(dirname "$serif")</dir></fontconfig>
END
setsid "$work/http-test-server" "$repo_root/projects/webkit/tests/network/site" > "$work/server.port" 2> "$work/server.log" &
server_pid=$!
for _ in $(seq 1 50); do [[ -s "$work/server.port" ]] && break; sleep 0.1; done
port=$(head -1 "$work/server.port")
[[ -n "$port" ]] || fail "the test server did not start: $(cat "$work/server.log")"

light=$repo_root/projects/voyager/tests/light.html
config=$XDG_CONFIG_HOME/mlx/voyager.conf
desktop() { echo "color-scheme = $1" > "$XDG_CONFIG_HOME/mlx/appearance.conf"; }

# show NAME PAGE [VARIABLE=VALUE...]: Voyager on PAGE under the test host,
# playing $work/NAME.script; its words in NAME.log.
show() {
    local name=$1 page=$2 host_pid
    shift 2
    rm -f "$XDG_RUNTIME_DIR/dark-$name"
    "$work/test-host" "dark-$name" "$work/us.xkb" "$work/$name.script" > "$work/$name-host.log" 2>&1 &
    host_pid=$!
    for _ in $(seq 1 50); do [[ -S "$XDG_RUNTIME_DIR/dark-$name" ]] && break; sleep 0.1; done
    env WAYLAND_DISPLAY="dark-$name" FONTCONFIG_FILE="$work/fonts.conf" VOYAGER_TRACE=1 "$@" timeout 180 "$voyager" "$page" > /dev/null 2> "$work/$name.log"
    wait "$host_pid" || { cat "$work/$name-host.log" "$work/$name.log" >&2; fail "the test host failed ($name)"; }
}
said() { grep -qxF -- "voyager: $2" "$work/$1.log" || { cat "$work/$1.log" >&2; fail "$3"; }; }
unsaid() { ! grep -qxF -- "voyager: $2" "$work/$1.log" || { cat "$work/$1.log" >&2; fail "$3"; }; }
# (The window is 1440 by 900: the sidebar 220 wide, the toolbar above the
# page 42 high, the moon at its right end.)
page_x=220
page_y=42
moon="1420 21"
click() { printf 'pointer %s\npress 272\nrelease 272\n' "$1"; }
keys() { local key; for key in "$@"; do printf 'down %s\n' "$key"; done; for (( key = $#; key > 0; --key )); do printf 'up %s\n' "${!key}"; done; }
# The pixel at (X, Y) of the page in a picture, as RRGGBB; whether it is dark.
pixel() {
    python3 -I - "$1" $(( page_x + $2 )) $(( page_y + $3 )) << 'END'
import sys
data = open(sys.argv[1], "rb").read()
parts = data.split(maxsplit=4)
at = (int(sys.argv[3]) * int(parts[1]) + int(sys.argv[2])) * 3
print(data[-int(parts[1]) * int(parts[2]) * 3:][at:at + 3].hex())
END
}
dark() { (( 16#${1:0:2} < 0x50 && 16#${1:2:2} < 0x50 && 16#${1:4:2} < 0x50 )); }
ground() { pixel "$work/$1.ppm" 400 400; }

# 2
if wanted 2; then
    desktop dark
    visits() {
        printf 'record %s\nwait 7000\nshot %s\n' "$work/$1.rec" "$work/$1-start.ppm"
        printf 'pointer 600 300\nscroll 5120\nwait 700\nscroll -5120\nwait 700\n'
        keys 29 20                                  # Ctrl+T
        printf 'wait 1200\ntype http://127.0.0.1:%s/slow.html\nenter\nwait 4500\nshot %s\n' "$port" "$work/$1-slow.ppm"
        keys 29 19                                  # Ctrl+R
        printf 'wait 4000\nresize 1300 900\nwait 1200\nresize 800 500\nwait 1200\nresize 1440 900\nwait 800\n'
        keys 29 38                                  # Ctrl+L
        printf 'wait 300\ntype file://%s\nenter\nwait 2500\n' "$light"
        keys 56 105                                 # Alt+Left
        printf 'wait 4500\nclose\n'
    }
    rm -f "$config"
    visits flash > "$work/flash.script"
    show flash "$light"
    said flash "title light" "Voyager did not show light.html"
    said flash "title slow, done" "Voyager did not show /slow.html"
    shown=$(ground flash-start)
    dark "$shown" || fail "light.html is not dark on a dark desktop without a setting (#$shown)"
    python3 tools/dark_measure.py --frames 2 "$work/flash.rec" > "$work/flash.txt" || { cat "$work/flash.txt" >&2; fail "a white flash"; }
    echo "ok   no white flash: $(sed "s|^.*rec: ||" "$work/flash.txt")"
    # (All sites off: the page's own white comes with its first line; the
    # window, a new tab and what waits for an answer stay dark.)
    echo "force-dark = off" > "$config"
    {
        printf 'record %s\nwait 1\n' "$work/wait.rec"
        printf 'wait 6000\n'
        keys 29 38
        printf 'wait 300\ntype http://127.0.0.1:%s/slow.html\nenter\nwait 700\nrecord\nwait 3500\nshot %s\nclose\n' "$port" "$work/wait.ppm"
    } > "$work/wait.script"
    show wait voyager://about
    said wait "title slow, done" "Voyager did not show /slow.html"
    [[ $(ground wait) == ffffff ]] || fail "/slow.html is not as it is with force-dark = off (#$(ground wait))"
    python3 tools/dark_measure.py --frames 2 "$work/wait.rec" > "$work/wait.txt" || { cat "$work/wait.txt" >&2; fail "a white flash before a page's own white"; }
    echo "ok   nor before a page that is left as it is: $(sed "s|^.*rec: ||" "$work/wait.txt")"
    rm -f "$config"
fi

# 3
if wanted 3; then
    desktop dark
    printf '# Meine Einstellungen\nother-key = 7\n\n[other]\nexample.org = off\n' > "$config"
    cp "$config" "$work/before.conf"
    {
        printf 'wait 6000\nshot %s\npointer %s\nwait 1500\nshot %s\n' "$work/moon.ppm" "$moon" "$work/tip.ppm"
        click "$moon"
        printf 'wait 1200\npointer 600 400\nwait 300\nshot %s\nclose\n' "$work/left.ppm"
    } > "$work/moon.script"
    show moon "$light"
    said moon "tab 1 moon full" "no moon on a page that was darkened"
    dark "$(ground moon)" || fail "light.html is not dark (#$(ground moon))"
    said moon "the moon's tip shown" "no tip when the pointer rests on the moon"
    cmp -s "$work/moon.ppm" "$work/tip.ppm" && fail "the moon's tip is not to be seen"
    said moon "left as it is: file" "a click on the moon did not leave the site as it is"
    [[ $(ground left) == ffffff ]] || fail "the page is not white after a click on the moon (#$(ground left))"
    [[ $(grep -c "^voyager: url " "$work/moon.log") -eq 1 ]] || fail "the page was loaded again for the moon"
    grep -qx "file = off" "$config" && [[ $(head -5 "$config") == "$(cat "$work/before.conf")" ]] || { cat "$config" >&2; fail "voyager.conf does not hold the site, or lost what else was in it"; }
    echo "ok   on without a setting; the moon, its tip; a click leaves the site as it is at once and is kept in voyager.conf"
    { printf 'wait 6000\nshot %s\n' "$work/kept.ppm"; click "$moon"; printf 'wait 1200\npointer 600 400\nwait 300\nshot %s\nclose\n' "$work/again.ppm"; } > "$work/kept.script"
    show kept "$light"
    said kept "tab 1 moon outline" "no outline of the moon on a site that is left as it is"
    [[ $(ground kept) == ffffff ]] || fail "Voyager started again darkened the site (#$(ground kept))"
    said kept "darkened: file" "a click on the moon's outline did not darken the site"
    dark "$(ground again)" || fail "the page is not dark after the second click (#$(ground again))"
    ! grep -qx "file = off" "$config" && [[ $(head -5 "$config") == "$(cat "$work/before.conf")" ]] || { cat "$config" >&2; fail "the site's line is still in voyager.conf, or other lines went with it"; }
    echo "ok   Voyager started again keeps to it; another click darkens the site and takes its line out"
    rm -f "$config"
fi

# 4
if wanted 4; then
    desktop dark
    {
        printf 'wait 6000\n'
        keys 29 42 32                               # Ctrl+Shift+D
        printf 'wait 1200\nshot %s\n' "$work/all-off.ppm"
        click "$moon"
        printf 'wait 1200\npointer 600 400\nwait 300\nshot %s\n' "$work/one-on.ppm"
        click "$moon"
        printf 'wait 1200\n'
        keys 29 42 32
        printf 'wait 1200\nshot %s\nclose\n' "$work/all-on.ppm"
    } > "$work/all.script"
    show all "$light"
    said all "force dark off" "Ctrl+Shift+D did not switch all sites off"
    [[ $(ground all-off) == ffffff ]] || fail "the page is not white with all sites off (#$(ground all-off))"
    said all "darkened: file" "the moon does not darken one site while all are off"
    dark "$(ground one-on)" || fail "the one site is not dark (#$(ground one-on))"
    said all "force dark on" "Ctrl+Shift+D did not switch all sites on again"
    dark "$(ground all-on)" || fail "the page is not dark with all sites on again (#$(ground all-on))"
    grep -qx "force-dark = on" "$config" || { cat "$config" >&2; fail "Ctrl+Shift+D did not write voyager.conf"; }
    echo "ok   Ctrl+Shift+D: all sites off, one of them on by its moon, all on again"
    rm -f "$config"
fi

# 5
if wanted 5; then
    desktop dark
    printf 'wait 6000\nshot %s\nwait 3000\nshot %s\nwait 3000\nshot %s\nclose\n' "$work/night.ppm" "$work/day.ppm" "$work/night-again.ppm" > "$work/desktop.script"
    ( for _ in $(seq 1 600); do [[ -f "$work/night.ppm" ]] && break; sleep 0.1; done; sleep 0.5; desktop light
      for _ in $(seq 1 600); do [[ -f "$work/day.ppm" ]] && break; sleep 0.1; done; sleep 0.5; desktop dark ) &
    switcher=$!
    show desktop "$light"
    wait "$switcher"
    dark "$(ground night)" && [[ $(ground day) == ffffff ]] && dark "$(ground night-again)" || fail "the page does not follow the desktop (dark #$(ground night), light #$(ground day), dark #$(ground night-again))"
    [[ $(grep -c "^voyager: url " "$work/desktop.log") -eq 1 ]] || fail "the page was loaded again for the desktop's switch"
    echo "ok   the desktop turned light and dark again: the page follows at once, without a reload"
fi

# 6
if wanted 6; then
    desktop dark
    printf 'wait 5000\nshot %s\nclose\n' "$work/own.ppm" > "$work/own.script"
    show own voyager://about
    said own "tab 1 forced dark no" "voyager://about is painted in forced dark"
    unsaid own "tab 1 moon full" "voyager://about has a moon"
    [[ $(pixel "$work/own.ppm" 5 5) == 1a1c24 ]] || fail "voyager://about is not on the theme's dark background (#$(pixel "$work/own.ppm" 5 5))"
    desktop light
    printf 'wait 5000\nshot %s\nclose\n' "$work/bright.ppm" > "$work/bright.script"
    show bright "$light"
    [[ $(ground bright) == ffffff ]] || fail "light.html is not white on a light desktop (#$(ground bright))"
    ! grep -q "moon" "$work/bright.log" || fail "a moon on a light desktop"
    echo "ok   voyager:// pages in their own dark design, a light desktop's pages as they are, both without a moon"
    desktop dark
    printf 'wait 5000\nshot %s\nclose\n' "$work/night.ppm" > "$work/night.script"
    show night "$repo_root/projects/voyager/tests/night.html"
    [[ $(ground night) == 0f172a ]] || fail "night.html, dark by its own design, is not as it is (#$(ground night))"
    dark "$(pixel "$work/night.ppm" 250 400)" || fail "night.html's light card is not dark (#$(pixel "$work/night.ppm" 250 400))"
    said night "tab 1 moon full" "no moon for night.html, whose light card is darkened"
    echo "ok   a page dark by its own design as it is, its one light card darkened, with a moon"
fi

# 7
if wanted 7; then
    desktop dark
    printf 'wait 7000\nshot %s\nclose\n' "$work/spy.ppm" > "$work/spy.script"
    show spy "$repo_root/projects/webkit/tests/dark/spy.html"
    said spy "title nothing found" "the page found the dark mode out"
    dark "$(ground spy)" || fail "spy.html is not dark (#$(ground spy))"
    echo "ok   the page's script finds nothing: styles, media queries, a canvas read back, a picture drawn into it"
fi

# 8
if wanted 8; then
    desktop dark
    {
        printf 'record %s\nwait 9000\nshot %s\nclose\n' "$work/transition.rec" "$work/transition.ppm"
    } > "$work/transition.script"
    show transition "$repo_root/projects/voyager/tests/transition.html"
    said transition "title after" "transition.html's view transition did not end"
    python3 tools/dark_measure.py --frames 2 "$work/transition.rec" > "$work/transition.txt" || { cat "$work/transition.txt" >&2; fail "a view transition flashes white"; }
    dark "$(ground transition)" || fail "transition.html is not dark (#$(ground transition))"
    echo "ok   a view transition stays dark: $(sed "s|^.*rec: ||" "$work/transition.txt")"
fi

# 9
if wanted 9; then
    desktop dark
    printf 'wait 14000\nshot %s\nclose\n' "$work/glass.ppm" > "$work/glass.script"
    show glass "$repo_root/projects/voyager/tests/glass.html"
    ! grep -q "crashed" "$work/glass.log" || { cat "$work/glass.log" >&2; fail "Voyager crashed as frosted bars went"; }
    said glass "title all bars gone" "glass.html did not end"
    dark "$(ground glass)" || fail "glass.html is not dark (#$(ground glass))"
    echo "ok   frosted bars come and go"
fi
echo "check_voyager_dark.sh: all checks passed"
