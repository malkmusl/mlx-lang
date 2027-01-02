#!/usr/bin/env bash
# Voyager, M5 of the Mlx port of WebKit (projects/webkit/PORT.md): a page in
# a window on our compositor. Voyager (projects/voyager: the engine,
# WebCore in the process, and its std.ui.host window, drawn into wl_shm
# buffers) runs as the nested compositor's client under
# tools/wayland-test-host, which plays keys and the pointer from a script
# and takes screenshots (as tools/check_wayland_compositor.sh does).
# Voyager writes each new title and URL of its page to standard error;
# projects/voyager/tests/start.html shows in its title what was done:
#
#   1. the page is shown: the screenshot has the page's blue link box
#      (which also says where the page is on the screen), its user agent
#      WebKit's with "Voyager/0.1 (WebKit 2.54.1; Wayland)" after the platform;
#   2. the wheel scrolls it ("scrolled:N", then back to "scrolled:0");
#   3. a click focuses the text field and typing goes in ("typed:hello");
#   4. a double click selects the word, Ctrl+C copies it to the
#      compositor's clipboard, End and Ctrl+V paste it ("typed:hellohello");
#   5. a click on the link loads second.html (its title, its file: URL);
#   6. the screenshot shows second.html as webcore-dump paints it: blue
#      with a white square of 100 pixels at (50, 50) of the page;
#   7. Alt+Left goes back to start.html, Alt+Right forward to second.html;
#   8. Ctrl+L, an address typed and Enter load it;
#   9. the toolbar (std.ui's widgets) is drawn in the desktop's colour
#      scheme: light in the scenarios above (appearance.conf), dark with
#      MLX_COLOR_SCHEME=dark, where projects/voyager/tests/scheme.html,
#      which allows dark (color-scheme), is drawn dark: its canvas, its
#      prefers-color-scheme box, its text field (the theme's), its title
#      "scheme:dark";
#  10. the desktop switched from light to dark while Voyager runs
#      (appearance.conf rewritten): the toolbar and the page follow, the
#      page without a reload;
#  11. a URL of more than 512 bytes (std.ui.field has no fixed size) is
#      loaded whole, and the address field, focused by Ctrl+L, holds all
#      of it, scrolled so that its end is in view;
#  12. tabs (projects/voyager/tests/tabs.html): a `target=_blank` link and
#      window.open each open second.html in a new tab, shown; a middle
#      click on the link opens it in a tab behind, which loads while
#      another is shown and shows its page once it is chosen; Ctrl+1,
#      Ctrl+4, Ctrl+Tab and Ctrl+Shift+Tab show tabs, Ctrl+T opens one with the address field taking the keys,
#      Ctrl+W closes them, the last one closing the window; Ctrl+Shift+B
#      folds the sidebar to its narrow strip and opens it again (the page
#      moves left by the difference and back);
#  13. forced dark mode (more of it: tools/check_voyager_dark.sh): on a
#      dark desktop start.html, which is light, is painted dark without a
#      setting, its blue link kept a blue; the desktop switched to light
#      while it runs, it is painted as it is again; on a dark desktop
#      Ctrl+Shift+D leaves all pages as they are and keeps that in
#      voyager.conf (force-dark = off);
#  14. Voyager's internal pages (the voyager: scheme): voyager://about,
#      started with, is "About Voyager" on the theme's light background,
#      with Voyager's version (0.1.BUILD: projects/voyager/VERSION and the
#      build number, docs/reference/build-system.md) and the engine's;
#      about:version typed into the address field is voyager://version,
#      "Voyager Version", whose text has the versions, a Build row
#      "0.1.BUILD (COMMIT)" of HEAD's commit, and the whole user agent
#      (which keeps Voyager/0.1, no build number) (with VOYAGER_TRACE
#      the engine writes an internal page's text); about:about is
#      voyager://about again, an unknown voyager://nothing a 404 page
#      ("Not Found"), voyager:// the index ("Voyager Pages"),
#      voyager://gpu "Voyager Graphics" with how pages are composed and,
#      once a page has moved, a frame's figures (looked at in 23b), which
#      VOYAGER_TRACE also says as a line every three seconds ("voyager:
#      gpu: composed ..."); on a dark
#      desktop voyager://about is in its own dark design (the theme's dark
#      background), not forced dark; voyager://version shows the
#      profile Voyager keeps its data in ($XDG_DATA_HOME/voyager, here
#      ~/.local/share/voyager of the check's home) and its cache;
#  15. the profile: projects/voyager/tests/storage.html counts its visits
#      in localStorage and notes one in sessionStorage; Voyager closed and
#      started again on it, the count goes on ("visits:2", read from the
#      profile's local storage database) and the session's note is gone;
#  16. downloads: projects/voyager/tests/download.html saves a Blob and a
#      file's link (download attributes) into the download folder
#      (XDG_DOWNLOAD_DIR, a temporary one), each kept with what it holds;
#      voyager://downloads (typed into the address field) shows each one
#      done, its size and where it is;
#  17. an upload: a click on projects/voyager/tests/upload.html's
#      <input type=file> opens the file chooser (std.ui.chooser) over the
#      page in the home folder; Down chooses the only file there, Enter
#      opens it, and the page reads it (FileReader: "uploaded:NAME:TEXT");
#  18. the downloads button and popover (Safari's): a page of the
#      network check's test server (tools/http-test-server, here too)
#      starts a slow download (2 MiB in 8 s): the toolbar's downloads
#      button appears with a progress ring round it (the screenshot has
#      the accent there) and the download drops into it; a click opens
#      the popover, which lists it with its progress ("... of 2.0 MB —
#      ... remaining"), then "2.0 MB — Done" (traced, and the popover's
#      screenshots); the file is whole;
#  19. the list survives a restart (the profile's downloads.sqlite):
#      Voyager started again on another page shows the button at once (no
#      drop), its popover the download done; Clear empties it (the button
#      hides, the file stays);
#  20. on a dark desktop the popover of finished downloads is dark;
#  21. the file chooser's places and path field: from a home of folders,
#      a click on the place "Downloads" goes there, "~/Docu" typed and Tab
#      complete "~/Documents/", Enter goes there, Down and Enter choose
#      its file, which the page reads; the chooser started again opens in
#      Documents (the folder Voyager last chose in, kept).
#
#  22. composited scrolling (M8): projects/voyager/tests/long.html scrolled
#      by the wheel: frames composed (the scrolling thread moves the
#      layers), no layer painted again on the main thread (VOYAGER_TRACE's
#      "voyager: compositor paints P frames F fps R"), the page's scroll
#      events seen (its title); then by a drag of the scrollbar, Page Down
#      and Down (a line a key): far down, only what comes into view
#      painted (the layers' recordings, MLX_TRACE_LAYER_PAINTS);
#  22b. a page scrolled while its main thread computes
#      (projects/voyager/tests/threadscroll.html, the wheel turned and the
#      frames taken by the port's stand-in for a window on its own thread,
#      MLX_TEST_WHEEL): a script of five seconds, scripts that take 300 of
#      every 350 ms, a listener that may prevent on a page that does not
#      answer in 50 ms, a listener of 60 ms a step, a fixed background on
#      a silent page: the steps are scrolled by the scrolling thread and
#      their frames composed and taken meanwhile, the page told afterwards;
#      a page that prevents hears every step first;
#  23. accelerated animations (M8): projects/voyager/tests/animation.html's
#      CSS animations of transform and opacity composed at the display's
#      rate on the compositor thread (its frames a second, 90% of the rate
#      at least) with no paint; requestAnimationFrame at the same rate;
#      repaint.html, a box moved by script each animation frame, runs
#      near the display's rate too (three quarters at least: the update,
#      its tiles and its frame within one tick); unseen.html, whose
#      animation frames change nothing in view, rests at a third of the
#      rate at most, and runs faster again after a click; on a display of
#      120 and of 240 frames a second (MLX_REFRESH_RATE) a page whose
#      main thread is busy (busy.html) keeps its animation frames, and on
#      a desktop that asks for the window's frames 60 times a second
#      WebCore's loop never turns over a frame that waits to be drawn, nor
#      waits for the window more than twice;
#      projects/voyager/tests/steps.html, whose frames change one square
#      each, in a window whose shown buffer stays with the compositor (so
#      that the frames go out in two buffers in turn): every square is
#      seen, the frames copied by the processor and by the card;
#  24. WebGL (M8): projects/voyager/tests/webgl.html's canvas, a triangle
#      turning on green drawn from requestAnimationFrame (ANGLE on Vulkan,
#      the drawing buffer read back into the canvas' layer each frame),
#      runs on the frame clock, at half the display's rate at least (its
#      title; on lavapipe and the CPU compositor about 38 of 60 frames a
#      second, PORT.md "WebGL"), each frame composed; the screenshot has
#      the canvas (its green, 300x300 where the page puts it) and the
#      triangle's red in it; what webgllate.html draws after its update
#      is not seen before the next one. Skipped, said, on a machine
#      without a Vulkan driver.
#  25. on the GPU's compositor (the default; skipped with MLX_COMPOSITING=cpu),
#      tabs of the animation page opened, then closed (the first of them
#      too): the textures of the compositors' share group (the engine's
#      "textures T") come back to one tab's (BitmapTexturePool's unused
#      textures released on the main thread's run loop, whichever page
#      asked for them first).
#  25b. a page that changes beside a video that plays (beside.html): all
#      of its changes are shown, though the video's pictures make frames
#      of their own between an update of the page and that update's.
#  26. videos: a file played by itself to its end, H.264 (media.html) and
#      H.265 (hevc.html), decoded on the CPU here; and a page that plays
#      through a media source (mse.html): a script's play() far inside the
#      video, seeks in and out of the buffer, another size, the end, a
#      second video and a second element (on the sound server of 26d;
#      how far the picture was behind the clock at most is said); and
#      videos under a reader's clicks (msepages.html): the next one
#      without a load, a second tab's, the first's again, another page
#      while it plays; and six
#      videos that start and stop on one page, seeks during seeks, a
#      source buffer taken away as it is read, videos without sound and
#      sound without a video, a source without an end, a fragmented file
#      (mseplayers.html).
#  26d. a video's sound is heard (tone.html: 4 s of pictures with a
#      440 Hz tone): on a session bus and a sound server of the check's
#      own (synapse and resonance; its mix goes into a file and to no
#      sound card) Voyager's stream is on MLX Audio, and the mix has 4 s
#      of 440 Hz (tools/check_tone.py).
#  28. what a page is told of its window (window.html): the first page is
#      loaded when the window has its size, and from its first script on
#      innerWidth, outerWidth, screen.width, availWidth, the width media
#      queries and the pointer's are a desktop window's (1440 x 900 on
#      the check's desktop of 1600 x 1000), the same for the page after
#      and a new tab; on a desktop of 1024 x 768 the sidebar starts
#      folded; the size the window is given is kept in voyager.conf and
#      used the next time; what is no address is refused before a window
#      opens.
#  29. what a page is told of the browser (features.html): a desktop's
#      platform, no touch, the interfaces WebKit's browsers have switched
#      on (visualViewport, sendBeacon, userActivation, permissions,
#      CompressionStream), H.264 through a media source, WebP; and
#      pictures with loading=lazy are fetched when they come near the
#      window, not with the page.
#
#   tools/check_voyager.sh [--no-build] [--voyager PROGRAM] [--keep DIR]
#     (--keep: the screenshots, Voyager's log, and the sound server's log
#     and mix, kept in DIR)
#     (--voyager: that program checked instead, not built)
set -uo pipefail
# (No ad lists fetched from their server: tools/check_voyager_filters.sh.)
export VOYAGER_BLOCK_ADS=0 VOYAGER_BLOCK_TRACKERS=0
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
fail() { echo "FAIL $1" >&2; exit 1; }
build=1
keep=""
voyager=$repo_root/mlx-out/webkit/mlx/bin/voyager
while [[ $# -gt 0 ]]; do
    case $1 in
        --no-build) build=0 ;;
        # (Another program checked, linked by hand: implies --no-build.)
        --voyager) voyager=$(realpath "$2"); build=0; shift ;;
        --keep) keep=$2; shift ;;
        *) echo "FAIL unknown argument $1" >&2; exit 1 ;;
    esac
    shift
done
command -v xkbcli > /dev/null || fail "xkbcli is not installed"

if [[ $build -eq 1 ]]; then
    ./mlx build libc webkit-mlx-voyager > /dev/null 2>&1 || fail "./mlx build webkit-mlx-voyager"
    echo "ok   ./mlx build webkit-mlx-voyager"
fi
[[ -x "$voyager" ]] || fail "$voyager is missing"
compiler=${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}

work=$(mktemp -d)
export XDG_RUNTIME_DIR="$work/runtime"
export XDG_CONFIG_HOME="$work/config"
export XDG_STATE_HOME="$work/state"
mkdir -m 700 "$XDG_RUNTIME_DIR"
mkdir -p "$XDG_CONFIG_HOME/mlx" "$work/home"
# No session bus: started from a shell of a desktop, the caller's
# DBUS_SESSION_BUS_ADDRESS would lead Voyager (its sound through std.audio,
# its media session) to that desktop's bus and sound server. Without it
# the bus is looked for in XDG_RUNTIME_DIR, where there is none. The two
# parts that want a bus (26c, 26d) have one of the check's own, which is
# named to their Voyager.
unset DBUS_SESSION_BUS_ADDRESS
# One cleanup for the whole check, wherever it ends (one EXIT trap: a
# second one set later would replace it). It ends what the parts leave
# running in the background, each named by its variable from the moment
# its part starts it: the sound server of parts 26c and 26d (by KILL: one
# that does not end when it is told to would go on writing its mix into
# the removed directory) and their session bus, and the network pages'
# server of parts 18 to 21 (its process group).
sound_bus=
sound_server=
server_pid=
cleanup() {
    [[ -n "$sound_server" ]] && kill -KILL "$sound_server" 2> /dev/null
    [[ -n "$sound_bus" ]] && kill "$sound_bus" 2> /dev/null
    [[ -n "$keep" ]] && mkdir -p "$keep" && cp "$work"/*.ppm "$work"/voyager.log "$work"/sound-bus.log "$work"/voyager-mix.wav "$keep"/ 2> /dev/null
    [[ -n "$server_pid" ]] && kill -- -"$server_pid" 2> /dev/null
    rm -rf -- "$work"
}
trap cleanup EXIT

"$compiler" --quiet projects/desktop/compositor/main.mlx -o "$work/kepler" || fail "the compositor does not compile"
"$compiler" --quiet tools/wayland-test-host/main.mlx -o "$work/test-host" || fail "the test host does not compile"
xkbcli compile-keymap --layout us > "$work/us.xkb"

# The fonts: Liberation (the settings' families), Ahem.
serif=$(find /usr/share/fonts /usr/local/share/fonts -name LiberationSerif-Regular.ttf 2> /dev/null | to_end head -1)
[[ -n "$serif" ]] || fail "no Liberation fonts (LiberationSerif-Regular.ttf) in /usr/share/fonts"
cat > "$work/fonts.conf" << EOF
<?xml version="1.0"?>
<fontconfig>
    <dir>$(dirname "$serif")</dir>
    <include>$repo_root/projects/webkit/tests/layout/fonts.conf</include>
</fontconfig>
EOF
# The desktop's scheme: light (std.ui.appearance reads it; without the
# file it would be dark).
echo "color-scheme = light" > "$XDG_CONFIG_HOME/mlx/appearance.conf"
# RUNNER: Voyager on PAGE (a file of projects/voyager/tests), with the
# assignments after it in its environment.
write_runner() {
    local runner=$1 page=$2
    shift 2
    # (A URL with a scheme, voyager://about, as it is.)
    local target=$repo_root/projects/voyager/tests/$page
    [[ $page == *:* ]] && target=$page
    cat > "$runner" << EOF
#!/bin/sh
export HOME="$work/home" FONTCONFIG_FILE="$work/fonts.conf"
export VOYAGER_TRACE=1 $*
exec "$voyager" "$target" 2>> "$work/voyager.log"
EOF
    chmod +x "$runner"
}
write_runner "$work/voyager-run" start.html

# The check's desktop: the nested compositor's output, on which Voyager's
# window opens at its own first size, 1440 x 900 (the sidebar open, the
# page 1220 x 860); part 28 has a smaller one as well.
desktop=1600x1000
page_w=1220
page_h=860
run_scenario() {
    local name=$1 script=$2 runner=${3:-$work/voyager-run}
    : > "$work/voyager.log"
    "$work/test-host" "host-$name" "$work/us.xkb" "$script" > "$work/$name-host.log" 2>&1 &
    local host_pid=$!
    for _ in $(seq 1 50); do [[ -S "$XDG_RUNTIME_DIR/host-$name" ]] && break; sleep 0.1; done
    WAYLAND_DISPLAY="host-$name" timeout 180 "$work/kepler" --verbose --renderer cpu --size "$desktop" --socket "nested-$name" --run "$runner" > "$work/$name-compositor.log" 2>&1
    wait "$host_pid" || { cat "$work/$name-host.log" >&2; fail "the test host failed ($name)"; }
}

# The bounding box of the pixels of one colour in a PPM screenshot:
# "X Y WIDTH HEIGHT", or nothing.
box_of() {
    python3 -I - "$1" "$2" << 'EOF'
import sys
path, colour = sys.argv[1], bytes.fromhex(sys.argv[2])
data = open(path, "rb").read()
fields, at = [], 0
while len(fields) < 4:
    while data[at:at + 1].isspace():
        at += 1
    if data[at:at + 1] == b"#":
        at = data.index(b"\n", at)
        continue
    end = at
    while data[end:end + 1].strip():
        end += 1
    if end == at:
        sys.exit(path + ": no picture (" + str(len(data)) + " bytes; a full disk?)")
    fields.append(data[at:end])
    at = end
width, height = int(fields[1]), int(fields[2])
pixels = data[at + 1:]
xs, ys = [], []
for y in range(height):
    row = pixels[y * width * 3:(y + 1) * width * 3]
    start = row.find(colour)
    while start >= 0:
        if start % 3 == 0:
            xs.append(start // 3)
            ys.append(y)
        start = row.find(colour, start + 1)
if xs:
    print(min(xs), min(ys), max(xs) - min(xs) + 1, max(ys) - min(ys) + 1)
EOF
}

# The colour of pixel (X, Y) of a PPM screenshot, as hex ("1e1e1e").
pixel_of() {
    python3 -I - "$1" "$2" "$3" << 'EOF'
import sys
data = open(sys.argv[1], "rb").read()
parts = data.split(maxsplit=4)
width = int(parts[1])
x, y = int(sys.argv[2]), int(sys.argv[3])
at = (y * width + x) * 3
print(parts[4][at:at + 3].hex())
EOF
}

# Whether a hex colour is light (every channel above 0xc0) or dark (every
# channel below 0x40): "light", "dark" or "neither".
lightness_of() {
    local r=$((16#${1:0:2})) g=$((16#${1:2:2})) b=$((16#${1:4:2}))
    if (( r > 0xc0 && g > 0xc0 && b > 0xc0 )); then echo light
    elif (( r < 0x40 && g < 0x40 && b < 0x40 )); then echo dark
    else echo neither; fi
}

# Whether a hex colour of the window's glass is dark. The toolbar is the
# glass (since ae253c859) in the desktop's colours (since e61cbe1b3, the
# compositor writes them to appearance.conf): std.ui.scheme.glassOf, the
# desktop's tint at an HSL lightness of 22.5% (its saturation up to 32%)
# by night, 92.5% by day, 214/255 over the blurred desktop. The default
# accent's blue tint puts the dark glass's blue channel above 0x40
# (#304258 over the check's desktop), so the glass is dark by its
# lightness ((max + min) / 2): below 0x50.
glass_is_dark() {
    local r=$((16#${1:0:2})) g=$((16#${1:2:2})) b=$((16#${1:4:2}))
    local max=$r min=$r
    (( g > max )) && max=$g; (( b > max )) && max=$b
    (( g < min )) && min=$g; (( b < min )) && min=$b
    (( (max + min) / 2 < 0x50 ))
}

# 1: where the page is (its link box, 200x40 at (20, 20) of the page).
cat > "$work/show.script" << EOF
wait 12000
shot $work/start.ppm
close
EOF
run_scenario show "$work/show.script"
grep -q "^voyager: title start$" "$work/voyager.log" || { cat "$work/voyager.log" >&2; fail "Voyager did not show start.html"; }
grep -q "^voyager: user agent Mozilla/5.0 (X11; Linux [^)]*) Voyager/0.1 (WebKit 2.54.1; Wayland) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/60.5 Safari/605.1.15$" "$work/voyager.log" || { cat "$work/voyager.log" >&2; fail "Voyager's user agent is not WebKit's with Voyager/0.1 (WebKit 2.54.1; Wayland) after the platform"; }
read -r link_x link_y link_width link_height <<< "$(box_of "$work/start.ppm" 3366cc)"
[[ "${link_width:-0}x${link_height:-0}" == "200x40" ]] || fail "the screenshot has no 200x40 link box of start.html (found: ${link_x:-} ${link_y:-} ${link_width:-}x${link_height:-})"
x0=$(( link_x - 20 ))
y0=$(( link_y - 20 ))
page_x0=$x0
page_y0=$y0
echo "ok   Voyager shows start.html (the page at $x0,$y0 of the screen)"
# The toolbar above the page: its background (under the window's top,
# right of the buttons, above the address field) light.
toolbar=$(pixel_of "$work/start.ppm" $(( x0 + 300 )) $(( y0 - 38 )))
[[ $(lightness_of "$toolbar") == light ]] || fail "the toolbar is not drawn light for a light desktop (found #$toolbar)"
echo "ok   the toolbar is drawn in the desktop's light scheme"

# 2-6: the session.
field_x=$(( x0 + 60 ))
field_y=$(( y0 + 115 ))
cat > "$work/session.script" << EOF
wait 12000
pointer $(( x0 + 400 )) $(( y0 + 300 ))
scroll 2560
wait 1500
scroll -2560
wait 1500
pointer $field_x $field_y
press 272
release 272
wait 800
type hello
wait 1500
pointer $(( x0 + 40 )) $field_y
press 272
release 272
press 272
release 272
wait 800
down 29
down 46
up 46
up 29
wait 800
down 107
up 107
wait 300
down 29
down 47
up 47
up 29
wait 2000
pointer $(( x0 + 120 )) $(( y0 + 40 ))
press 272
release 272
wait 6000
pointer $(( x0 + 700 )) $(( y0 + 550 ))
wait 500
shot $work/second.ppm
down 56
down 105
up 105
up 56
wait 4000
down 56
down 106
up 106
up 56
wait 4000
down 29
down 38
up 38
up 29
wait 300
type file://$repo_root/projects/voyager/tests/start.html?typed
enter
wait 5000
close
EOF
run_scenario session "$work/session.script"
log=$work/voyager.log
grep -q "^voyager: title scrolled:[1-9]" "$log" || { cat "$log" >&2; fail "the wheel did not scroll the page"; }
grep -q "^voyager: title scrolled:0$" "$log" || { cat "$log" >&2; fail "the wheel did not scroll the page back"; }
echo "ok   the wheel scrolls the page"
grep -q "^voyager: title typed:hello$" "$log" || { cat "$log" >&2; fail "typing did not reach the text field"; }
echo "ok   a click focuses the text field and the keys type into it"
grep -q "^voyager: title typed:hellohello$" "$log" || { cat "$log" >&2; fail "the copied word was not pasted (Ctrl+C, Ctrl+V)"; }
echo "ok   Ctrl+C copies the selection to the clipboard, Ctrl+V pastes it"
grep -q "^voyager: title second$" "$log" && grep -q "^voyager: url file://.*/projects/voyager/tests/second.html$" "$log" || { cat "$log" >&2; fail "the link was not followed"; }
echo "ok   a click on the link loads second.html"
read -r page_x page_y page_width page_height <<< "$(box_of "$work/second.ppm" 3366cc)"
[[ "${page_x:-}" == "$x0" && "${page_y:-}" == "$y0" && "${page_width:-0}" -ge 730 && "${page_height:-0}" -ge 590 ]] || fail "the screenshot does not show second.html's blue page at $x0,$y0 (found: ${page_x:-} ${page_y:-} ${page_width:-}x${page_height:-})"
python3 -I - "$work/second.ppm" "$(( x0 + 50 ))" "$(( y0 + 50 ))" << 'EOF' || fail "the screenshot does not show second.html's white square at (50, 50)"
import sys
data = open(sys.argv[1], "rb").read()
parts = data.split(maxsplit=4)
width = int(parts[1])
pixels = parts[4]
x0, y0 = int(sys.argv[2]), int(sys.argv[3])
def pixel(x, y):
    at = (y * width + x) * 3
    return pixels[at:at + 3]
inside = all(pixel(x, y) == b"\xff\xff\xff" for y in range(y0, y0 + 100) for x in range(x0, x0 + 100))
around = all(pixel(x, y) == b"\x33\x66\xcc" for x, y in ((x0 - 1, y0), (x0 + 100, y0), (x0, y0 - 1), (x0, y0 + 100)))
sys.exit(0 if inside and around else 1)
EOF
echo "ok   the screenshot shows second.html as it is painted"
titles=$(grep "^voyager: title \(start\|second\)$" "$log" | sed 's/^voyager: title //' | tr '\n' ' ')
[[ "$titles" == "start second start second start "* ]] || { cat "$log" >&2; fail "back and forward did not go back to start.html and forward to second.html (titles: $titles)"; }
echo "ok   Alt+Left goes back, Alt+Right forward"
grep -q "^voyager: url file://.*/projects/voyager/tests/start.html?typed$" "$log" || { cat "$log" >&2; fail "an address typed into the address field did not load"; }
echo "ok   an address typed into the address field loads"

# 11: a URL longer than 512 bytes: second.html with a long query.
long_query=$(printf 'segment%04d/' $(seq 1 64))end
long_url="file://$repo_root/projects/voyager/tests/second.html?$long_query"
cat > "$work/voyager-long" << EOF
#!/bin/sh
export HOME="$work/home" FONTCONFIG_FILE="$work/fonts.conf" VOYAGER_TRACE=1
exec "$voyager" "$long_url" 2>> "$work/voyager.log"
EOF
chmod +x "$work/voyager-long"
cat > "$work/long.script" << EOF
wait 10000
down 29
down 38
up 38
up 29
wait 1500
shot $work/long.ppm
close
EOF
run_scenario long "$work/long.script" "$work/voyager-long"
log=$work/voyager.log
grep -qxF "voyager: url $long_url" "$log" || { cat "$log" >&2; fail "the URL of ${#long_url} bytes was not loaded whole"; }
grep -qxF "voyager: address focused, ${#long_url} bytes, its end in view" "$log" || { cat "$log" >&2; fail "the address field does not hold the URL of ${#long_url} bytes with its end in view"; }
echo "ok   a URL of ${#long_url} bytes: loaded whole, the address field holds it and shows its end"

# 12: tabs.
write_runner "$work/voyager-tabs" tabs.html
x0=$page_x0
y0=$page_y0
ctrl() { printf 'down 29\n'; for key in "$@"; do printf 'down %s\n' "$key"; done; for key in "$@"; do printf 'up %s\n' "$key"; done; printf 'up 29\nwait 1500\n'; }
{
    echo "wait 10000"
    echo "pointer $(( x0 + 120 )) $(( y0 + 40 ))"
    echo "press 272"; echo "release 272"; echo "wait 5000"
    ctrl 2
    echo "pointer $(( x0 + 120 )) $(( y0 + 100 ))"
    echo "press 272"; echo "release 272"; echo "wait 5000"
    ctrl 2
    echo "pointer $(( x0 + 120 )) $(( y0 + 40 ))"
    echo "press 274"; echo "release 274"; echo "wait 5000"
    echo "shot $work/tabs.ppm"
    ctrl 5
    echo "shot $work/behind.ppm"
    ctrl 2
    ctrl 15
    ctrl 42 15
    ctrl 20
    echo "type file://$repo_root/projects/voyager/tests/second.html?typed"
    echo "enter"; echo "wait 4000"
    ctrl 17
    ctrl 42 48
    echo "shot $work/folded.ppm"
    ctrl 42 48
    echo "shot $work/unfolded.ppm"
    ctrl 10
    ctrl 17; ctrl 17; ctrl 17; ctrl 17
    echo "wait 2000"
    echo "close"
} > "$work/tabs.script"
run_scenario tabs "$work/tabs.script" "$work/voyager-tabs"
log=$work/voyager.log
grep -q "^voyager: tab 2 title second$" "$log" && grep -q "^voyager: tab 2 shown$" "$log" || { cat "$log" >&2; fail "a target=_blank link did not open second.html in a new tab, shown"; }
echo "ok   a target=_blank link opens a new tab, shown"
grep -q "^voyager: tab 3 url file://.*/projects/voyager/tests/second.html?opened$" "$log" && grep -q "^voyager: tab 3 shown$" "$log" || { cat "$log" >&2; fail "window.open did not open a new tab, shown"; }
echo "ok   window.open opens a new tab, shown"
loaded=$(grep -n "^voyager: tab 4 title second$" "$log" | to_end head -1 | cut -d: -f1)
shown=$(grep -n "^voyager: tab 4 shown$" "$log" | to_end head -1 | cut -d: -f1)
[[ -n "$loaded" && -n "$shown" && "$loaded" -lt "$shown" ]] || { cat "$log" >&2; fail "a middle click on the link did not open it in a tab behind that loads while another is shown"; }
echo "ok   a middle click opens the link in a tab behind, which loads (background tabs keep running)"
# (The page changes nothing once it has loaded: what it painted while it
# was behind, or did not, is all there is.)
box=$(box_of "$work/behind.ppm" 3366cc)
[[ -n "$box" ]] || fail "the tab that loaded behind shows nothing of its page (Ctrl+4)"
echo "ok   that tab shows its page when it is chosen (its box: $box)"
# (A new tab is shown before its page has a title: the empty ones left out.)
titles=$(grep "^voyager: title ." "$log" | sed 's/^voyager: title //' | tr '\n' '|')
[[ "$titles" == "tabs|second|tabs|second|tabs|second|tabs|second|tabs|second|"* ]] || { cat "$log" >&2; fail "Ctrl+1, Ctrl+4, Ctrl+Tab, Ctrl+Shift+Tab and Ctrl+T did not show the tabs expected (titles: $titles)"; }
# (A tab the window opens has an id of the window's own, 1048576 and up:
# it is in the sidebar before the engine has heard of it.)
typed_tab=$(grep "^voyager: tab [0-9]* url file://.*/projects/voyager/tests/second.html?typed$" "$log" | to_end head -1 | cut -d' ' -f3)
[[ -n "$typed_tab" && "$typed_tab" -ge 1048576 ]] && grep -q "^voyager: tab $typed_tab closed$" "$log" && grep -q "^voyager: engine closes tab $typed_tab$" "$log" || { cat "$log" >&2; fail "Ctrl+T and an address typed did not load in a new tab, or Ctrl+W did not close it"; }
echo "ok   Ctrl+1, Ctrl+Tab, Ctrl+Shift+Tab show tabs; Ctrl+T opens one for an address, Ctrl+W closes it"
grep -q "^voyager: sidebar width 48$" "$log" && grep -q "^voyager: sidebar width 220$" "$log" || { cat "$log" >&2; fail "Ctrl+Shift+B did not fold the sidebar and open it again"; }
read -r folded_x _ <<< "$(box_of "$work/folded.ppm" 3366cc)"
read -r unfolded_x _ <<< "$(box_of "$work/unfolded.ppm" 3366cc)"
[[ -n "${folded_x:-}" && -n "${unfolded_x:-}" && $(( unfolded_x - folded_x )) -eq 172 ]] || fail "the page did not move with the sidebar (folded at ${folded_x:-?}, open at ${unfolded_x:-?})"
echo "ok   Ctrl+Shift+B folds the sidebar to its strip (the page 172 pixels further left) and opens it again"
grep -q "^voyager: the last tab was closed$" "$log" || { cat "$log" >&2; fail "closing every tab did not close the window"; }
echo "ok   closing the last tab closes the window"

# 9: a dark desktop (MLX_COLOR_SCHEME=dark), a page that allows dark.
write_runner "$work/voyager-dark" scheme.html MLX_COLOR_SCHEME=dark
cat > "$work/dark.script" << EOF
wait 12000
shot $work/dark.ppm
close
EOF
run_scenario dark "$work/dark.script" "$work/voyager-dark"
log=$work/voyager.log
read -r link_x link_y link_width link_height <<< "$(box_of "$work/dark.ppm" 3366cc)"
[[ "${link_width:-0}x${link_height:-0}" == "200x40" ]] || { cat "$log" >&2; fail "the dark screenshot has no 200x40 box of scheme.html (found: ${link_x:-} ${link_y:-} ${link_width:-}x${link_height:-})"; }
x0=$(( link_x - 20 ))
y0=$(( link_y - 20 ))
grep -q "^voyager: title scheme:dark$" "$log" || { cat "$log" >&2; fail "the page does not see prefers-color-scheme: dark"; }
toolbar=$(pixel_of "$work/dark.ppm" $(( x0 + 300 )) $(( y0 - 38 )))
glass_is_dark "$toolbar" || fail "the toolbar is not drawn dark for a dark desktop (found #$toolbar)"
canvas=$(pixel_of "$work/dark.ppm" $(( x0 + 500 )) $(( y0 + 300 )))
[[ $canvas == 1a1c24 ]] || fail "the page's canvas is not the dark Canvas #1a1c24 (std.ui.theme's dark background; found #$canvas)"
scheme=$(pixel_of "$work/dark.ppm" $(( x0 + 70 )) $(( y0 + 100 )))
[[ $scheme == 0080ff ]] || fail "the page's prefers-color-scheme: dark box is not #0080ff (found #$scheme)"
input=$(pixel_of "$work/dark.ppm" $(( x0 + 250 )) $(( y0 + 155 )))
[[ $(lightness_of "$input") == dark ]] || fail "the page's text field is not drawn dark (found #$input)"
echo "ok   a dark desktop: the toolbar and the page (canvas, prefers-color-scheme, text field) are dark"

# 10: the desktop switched to dark while Voyager shows the page.
write_runner "$work/voyager-live" scheme.html
echo "color-scheme = light" > "$XDG_CONFIG_HOME/mlx/appearance.conf"
cat > "$work/live.script" << EOF
wait 12000
shot $work/live-light.ppm
wait 4000
shot $work/live-dark.ppm
close
EOF
( for _ in $(seq 1 600); do [[ -f "$work/live-light.ppm" ]] && break; sleep 0.1; done
  sleep 0.5
  echo "color-scheme = dark" > "$XDG_CONFIG_HOME/mlx/appearance.conf" ) &
switcher=$!
run_scenario live "$work/live.script" "$work/voyager-live"
wait "$switcher"
log=$work/voyager.log
titles=$(grep "^voyager: title scheme:" "$log" | sed 's/^voyager: title //' | tr '\n' ' ')
[[ "$titles" == "scheme:light scheme:dark " ]] || { cat "$log" >&2; fail "the page did not see the scheme change from light to dark (titles: $titles)"; }
[[ $(grep -c "^voyager: url " "$log") -eq 1 ]] || { cat "$log" >&2; fail "the page was loaded again for the scheme change"; }
read -r link_x link_y link_width link_height <<< "$(box_of "$work/live-light.ppm" 3366cc)"
[[ "${link_width:-0}x${link_height:-0}" == "200x40" ]] || fail "the screenshot has no 200x40 box of scheme.html (found: ${link_x:-} ${link_y:-} ${link_width:-}x${link_height:-})"
x0=$(( link_x - 20 ))
y0=$(( link_y - 20 ))
for shot in light dark; do
    file=$work/live-$shot.ppm
    canvas=$(pixel_of "$file" $(( x0 + 500 )) $(( y0 + 300 )))
    toolbar=$(pixel_of "$file" $(( x0 + 300 )) $(( y0 - 38 )))
    scheme=$(pixel_of "$file" $(( x0 + 70 )) $(( y0 + 100 )))
    [[ $(lightness_of "$canvas") == "$shot" && $(lightness_of "$toolbar") == "$shot" ]] || fail "the page's canvas (#$canvas) and the toolbar (#$toolbar) are not $shot"
    expected=$([[ $shot == dark ]] && echo 0080ff || echo ff8000)
    [[ $scheme == "$expected" ]] || fail "the prefers-color-scheme box is #$scheme, not #$expected, when $shot"
done
echo "ok   a switch of the desktop's scheme: the toolbar and the page follow it, without a reload"
# 13: forced dark mode, on without a setting, following the desktop.
write_runner "$work/voyager-forced" start.html
rm -f "$XDG_CONFIG_HOME/mlx/voyager.conf"
echo "color-scheme = dark" > "$XDG_CONFIG_HOME/mlx/appearance.conf"
x0=$page_x0
y0=$page_y0
cat > "$work/forced.script" << EOF
wait 12000
shot $work/forced.ppm
wait 4000
shot $work/unforced.ppm
close
EOF
( for _ in $(seq 1 600); do [[ -f "$work/forced.ppm" ]] && break; sleep 0.1; done
  sleep 0.5
  echo "color-scheme = light" > "$XDG_CONFIG_HOME/mlx/appearance.conf" ) &
switcher=$!
run_scenario forced "$work/forced.script" "$work/voyager-forced"
wait "$switcher"
log=$work/voyager.log
grep -q "^voyager: tab 1 forced dark yes$" "$log" || { cat "$log" >&2; fail "start.html, which is light, was not painted in forced dark on a dark desktop"; }
canvas=$(pixel_of "$work/forced.ppm" $(( x0 + 500 )) $(( y0 + 300 )))
blue=$(pixel_of "$work/forced.ppm" $(( x0 + 40 )) $(( y0 + 30 )))
[[ $(lightness_of "$canvas") == dark ]] || fail "the white canvas of start.html is not dark in forced dark (#$canvas)"
r=$((16#${blue:0:2})); b=$((16#${blue:4:2}))
(( b > r + 40 )) || fail "the blue of start.html is not kept a blue in forced dark (#$blue)"
echo "ok   forced dark: on a dark desktop a light page is painted dark without a setting (white #$canvas, its blue #$blue)"
grep -q "^voyager: tab 1 forced dark no$" "$log" || { cat "$log" >&2; fail "the page stayed in forced dark when the desktop turned light"; }
canvas=$(pixel_of "$work/unforced.ppm" $(( x0 + 500 )) $(( y0 + 300 )))
[[ $canvas == ffffff ]] || fail "the canvas is not white again on a light desktop (#$canvas)"
echo "ok   the desktop switched to light: the page is painted as it is again"
# 13b: Ctrl+Shift+D: every page as it is on a dark desktop too, kept in
# voyager.conf.
echo "color-scheme = dark" > "$XDG_CONFIG_HOME/mlx/appearance.conf"
printf 'wait 12000\ndown 29\ndown 42\ndown 32\nup 32\nup 42\nup 29\nwait 4000\nshot %s\nclose\n' "$work/toggled.ppm" > "$work/toggle.script"
run_scenario toggle "$work/toggle.script" "$work/voyager-forced"
canvas=$(pixel_of "$work/toggled.ppm" $(( x0 + 500 )) $(( y0 + 300 )))
[[ $canvas == ffffff ]] || { cat "$work/voyager.log" >&2; fail "start.html is not as it is after Ctrl+Shift+D (#$canvas)"; }
grep -q "^force-dark = off$" "$XDG_CONFIG_HOME/mlx/voyager.conf" 2> /dev/null || fail "Ctrl+Shift+D did not write force-dark = off to voyager.conf"
rm -f "$XDG_CONFIG_HOME/mlx/voyager.conf"
echo "color-scheme = light" > "$XDG_CONFIG_HOME/mlx/appearance.conf"
echo "ok   Ctrl+Shift+D leaves the pages as they are and keeps that in voyager.conf"
# 14: the internal pages.
write_runner "$work/voyager-internal" voyager://about
address_script() {
    printf 'down 29\ndown 38\nup 38\nup 29\nwait 300\ntype %s\nenter\nwait 4000\n' "$1"
}
{
    printf 'wait 10000\nshot %s\n' "$work/about.ppm"
    address_script about:version
    address_script about:about
    address_script voyager://nothing
    address_script voyager://
    address_script voyager://gpu
    printf 'close\n'
} > "$work/internal.script"
run_scenario internal "$work/internal.script" "$work/voyager-internal"
log=$work/voyager.log
grep -q "^voyager: title About Voyager$" "$log" && grep -q "^voyager: url voyager://about$" "$log" || { cat "$log" >&2; fail "voyager://about was not shown as About Voyager"; }
voyager_version=$(sed -n 's/^voyager: tab 1 text Version //p' "$log" | to_end head -1)
[[ $voyager_version =~ ^0\.1\.[0-9]+$ ]] && grep -q "^voyager: tab 1 text WebKit 2.54.1$" "$log" || { cat "$log" >&2; fail "voyager://about does not show Voyager's version and engine"; }
background=$(pixel_of "$work/about.ppm" $(( page_x0 + 5 )) $(( page_y0 + 5 )))
[[ $background == f6f6f8 ]] || fail "voyager://about is not on the theme's light background (found #$background)"
echo "ok   voyager://about: About Voyager, its version ($voyager_version) and engine, in the theme's light colours"
grep -q "^voyager: url voyager://version$" "$log" && grep -q "^voyager: title Voyager Version$" "$log" || { cat "$log" >&2; fail "about:version did not load voyager://version"; }
user_agent=$(sed -n 's/^voyager: user agent //p' "$log" | to_end head -1)
grep -qxF "voyager: tab 1 text User agent	$user_agent" "$log" || { cat "$log" >&2; fail "voyager://version does not show the user agent ($user_agent)"; }
grep -qx "voyager: tab 1 text Engine	WebKit 2.54.1" "$log" && grep -qxF "voyager: tab 1 text Voyager	$voyager_version" "$log" || { cat "$log" >&2; fail "voyager://version does not show Voyager's ($voyager_version) and the engine's versions"; }
grep -qxF "voyager: tab 1 text Build	$voyager_version ($(git rev-parse HEAD))" "$log" || { cat "$log" >&2; fail "voyager://version does not show the build $voyager_version of HEAD's commit"; }
echo "ok   about:version is voyager://version: Voyager Version, the versions and the whole user agent"
grep -qxF "voyager: tab 1 text Profile	$work/home/.local/share/voyager (local storage, IndexedDB, cookies)" "$log" && grep -qxF "voyager: tab 1 text Cache	$work/home/.cache/voyager (the HTTP cache)" "$log" || { cat "$log" >&2; fail "voyager://version does not show the profile's directories"; }
echo "ok   voyager://version shows the profile: ~/.local/share/voyager and ~/.cache/voyager"
[[ $(grep -c "^voyager: url voyager://about$" "$log") -ge 2 ]] || { cat "$log" >&2; fail "about:about did not load voyager://about"; }
echo "ok   about:about is voyager://about"
grep -q "^voyager: url voyager://nothing$" "$log" && grep -q "^voyager: title Not Found$" "$log" || { cat "$log" >&2; fail "an unknown voyager: page is no 404 page"; }
grep -q "^voyager: title Voyager Pages$" "$log" || { cat "$log" >&2; fail "voyager:// is not the index of the pages"; }
echo "ok   voyager://nothing is a 404 page, voyager:// the index"
grep -q "^voyager: title Voyager Graphics$" "$log" && grep -q "^voyager: tab 1 text Pages composed	by the " "$log" && grep -q "^voyager: tab 1 text Figures	none yet" "$log" || { cat "$log" >&2; fail "voyager://gpu does not show how pages are composed, and that none has moved"; }
grep -q "^voyager: gpu: composed by the .*; about, [0-9.]* s: fps [0-9.]* .*; a frame: update [0-9.]* tiles [0-9.]* flush [0-9.]* compose [0-9.]* wait [0-9.]* ms; a frame taken: " "$log" || { cat "$log" >&2; fail "VOYAGER_TRACE has no line of the frames' figures (voyager: gpu: ...)"; }
echo "ok   voyager://gpu shows how pages are composed; VOYAGER_TRACE says a frame's figures as a line"
write_runner "$work/voyager-internal-dark" voyager://about MLX_COLOR_SCHEME=dark
printf 'wait 10000\nshot %s\nclose\n' "$work/about-dark.ppm" > "$work/internal-dark.script"
run_scenario internal-dark "$work/internal-dark.script" "$work/voyager-internal-dark"
grep -q "^voyager: tab 1 forced dark no$" "$work/voyager.log" || { cat "$work/voyager.log" >&2; fail "voyager://about was painted in forced dark"; }
background=$(pixel_of "$work/about-dark.ppm" $(( page_x0 + 5 )) $(( page_y0 + 5 )))
[[ $background == 1a1c24 ]] || fail "voyager://about is not on the theme's dark background on a dark desktop (found #$background)"
echo "ok   a dark desktop: voyager://about in its own dark design (not forced dark)"
# 15: the profile kept between runs.
write_runner "$work/voyager-storage" storage.html
printf 'wait 8000\nclose\n' > "$work/storage.script"
run_scenario storage-first "$work/storage.script" "$work/voyager-storage"
grep -q "^voyager: title visits:1 session:none$" "$work/voyager.log" || { cat "$work/voyager.log" >&2; fail "storage.html did not count its first visit"; }
[[ -f "$work/home/.local/share/voyager/LocalStorage/file__0.localstorage" ]] || fail "no local storage database in the profile (~/.local/share/voyager/LocalStorage)"
run_scenario storage-second "$work/storage.script" "$work/voyager-storage"
grep -q "^voyager: title visits:2 session:none$" "$work/voyager.log" || { cat "$work/voyager.log" >&2; fail "localStorage did not survive Voyager's restart with the same profile"; }
echo "ok   localStorage survives a restart of Voyager with the same profile, sessionStorage does not"
# 16: downloads, into a download folder of the check's.
downloads=$work/downloads
write_runner "$work/voyager-downloads" download.html XDG_DOWNLOAD_DIR="$downloads"
{
    printf 'wait 10000\nshot %s\n' "$work/downloads-sidebar.ppm"
    address_script voyager://downloads
    printf 'wait 1000\nshot %s\nclose\n' "$work/downloads-page.ppm"
} > "$work/downloads.script"
run_scenario downloads "$work/downloads.script" "$work/voyager-downloads"
log=$work/voyager.log
grep -qxF "voyager: downloads go to $downloads" "$log" || { cat "$log" >&2; fail "Voyager's downloads do not go to XDG_DOWNLOAD_DIR ($downloads)"; }
grep -qxF "voyager: download done $downloads/voyager-blob.txt (29 bytes)" "$log" && grep -qxF "voyager: download done $downloads/voyager-note.txt (44 bytes)" "$log" || { cat "$log" >&2; fail "download.html's two downloads were not saved"; }
[[ "$(cat "$downloads/voyager-blob.txt")" == "saved from a Blob by Voyager" ]] && cmp -s "$downloads/voyager-note.txt" projects/voyager/tests/download-note.txt || fail "the downloaded files do not hold what was downloaded"
echo "ok   a Blob and a file's link (download attributes) are saved into XDG_DOWNLOAD_DIR"
grep -q "^voyager: title Voyager Downloads$" "$log" && grep -qxF "voyager: tab 1 text voyager-note.txt	done, 44 bytes" "$log" && grep -qxF "voyager: tab 1 text voyager-blob.txt	done, 29 bytes" "$log" && grep -qxF "voyager: tab 1 text $downloads/voyager-blob.txt" "$log" || { cat "$log" >&2; fail "voyager://downloads does not list the downloads"; }
echo "ok   voyager://downloads lists them: done, their sizes, where they are"
# 17: an upload through the file chooser, from a home of one file.
mkdir -p "$work/upload-home"
echo "hello from the chooser" > "$work/upload-home/upload-me.txt"
write_runner "$work/voyager-upload" upload.html HOME="$work/upload-home"
{
    printf 'wait 10000\npointer %d %d\npress 272\nrelease 272\nwait 2000\nshot %s\n' $(( x0 + 120 )) $(( y0 + 50 )) "$work/chooser.ppm"
    printf 'down 108\nup 108\nwait 500\ndown 28\nup 28\nwait 3000\nclose\n'
} > "$work/upload.script"
run_scenario upload "$work/upload.script" "$work/voyager-upload"
log=$work/voyager.log
grep -qxF "voyager: file chooser in $work/upload-home" "$log" || { cat "$log" >&2; fail "a click on the page's <input type=file> did not open the file chooser in the home folder"; }
grep -qx "voyager: chose 1 files" "$log" && grep -qxF "voyager: title uploaded:upload-me.txt:hello from the chooser" "$log" || { cat "$log" >&2; fail "the file chosen did not reach the page"; }
echo "ok   the file chooser (std.ui.chooser) gives the file chosen to the page, which reads it"
# 18-21: the server of the network check's pages (their slow download).
"$compiler" --quiet tools/http-test-server/main.mlx -o "$work/http-test-server" || fail "tools/http-test-server does not compile"
setsid "$work/http-test-server" "$repo_root/projects/webkit/tests/network/site" > "$work/server.port" 2> "$work/server.log" &
server_pid=$!
for _ in $(seq 1 50); do [[ -s "$work/server.port" ]] && break; sleep 0.1; done
port=$(head -1 "$work/server.port")
[[ -n "$port" ]] || fail "the test server did not start: $(cat "$work/server.log")"
# The button at the toolbar's right end, the popover under it (the
# window 1440 wide: the page 1220), its Clear.
button_x=$(( x0 + page_w - 20 )); button_y=$(( y0 - 21 ))
clear_x=$(( x0 + page_w - 43 )); clear_y=$(( y0 + 88 ))
# 18: a slow download, the button's ring, the popover running then done.
mkdir -p "$work/dl-home"
dl_downloads=$work/dl-downloads
write_runner "$work/voyager-dl" "http://127.0.0.1:$port/download-slow.html" HOME="$work/dl-home" XDG_DOWNLOAD_DIR="$dl_downloads"
printf 'wait 4500\nshot %s\npointer %d %d\npress 272\nrelease 272\nwait 800\nshot %s\nwait 9000\nshot %s\nclose\n' "$work/downloads-ring.ppm" $button_x $button_y "$work/downloads-popover-running.ppm" "$work/downloads-popover-done.ppm" > "$work/dl.script"
run_scenario dl "$work/dl.script" "$work/voyager-dl"
log=$work/voyager.log
grep -qx "voyager: downloads button shown" "$log" && grep -qx "voyager: download dropped into the button" "$log" || { cat "$log" >&2; fail "the downloads button did not appear with the download dropping into it"; }
accent=$(python3 -I -c '
import sys
data = open(sys.argv[1], "rb").read()
parts = data.split(maxsplit=4)
width = int(parts[1])
x0, y0 = int(sys.argv[2]), int(sys.argv[3])
count = 0
for y in range(y0, y0 + 28):
    for x in range(x0, x0 + 28):
        r, g, b = parts[4][(y * width + x) * 3:(y * width + x) * 3 + 3]
        if b > 180 and r < 140 and b > r + 60:
            count += 1
print(count)' "$work/downloads-ring.ppm" $(( button_x - 14 )) $(( button_y - 14 )))
(( accent >= 8 )) || fail "no progress ring round the downloads button while it downloads ($accent pixels of the accent)"
echo "ok   a download shows the toolbar's downloads button, a progress ring round it ($accent pixels), the download dropped into it"
grep -q "^voyager: downloads popover open$" "$log" && grep -Eq "^voyager: download row slow.bin: [0-9.]+ [kM]?B of 2.0 MB — [0-9]+ (s|min) remaining$" "$log" && grep -qx "voyager: download row slow.bin: 2.0 MB — Done" "$log" || { cat "$log" >&2; fail "the popover does not list the download with its progress, then done"; }
popover=$(pixel_of "$work/downloads-popover-done.ppm" $(( x0 + page_w - 340 )) $(( y0 + 20 )))
[[ $(lightness_of "$popover") == light ]] || fail "the popover is not shown under the button (found #$popover)"
[[ $(stat -c %s "$dl_downloads/slow.bin") == 2097152 && ! -e "$dl_downloads/slow.bin.download" ]] || fail "the slow download is not whole in $dl_downloads"
echo "ok   the popover lists the download with its progress, then 2.0 MB — Done; the file is whole"
# 19: the list after a restart; Clear.
write_runner "$work/voyager-dl-again" start.html HOME="$work/dl-home" XDG_DOWNLOAD_DIR="$dl_downloads"
printf 'wait 9000\npointer %d %d\npress 272\nrelease 272\nwait 800\nshot %s\npointer %d %d\npress 272\nrelease 272\nwait 1000\nshot %s\nclose\n' $button_x $button_y "$work/downloads-popover-kept.ppm" $clear_x $clear_y "$work/downloads-cleared.ppm" > "$work/dl-again.script"
run_scenario dl-again "$work/dl-again.script" "$work/voyager-dl-again"
log=$work/voyager.log
grep -qx "voyager: downloads button shown" "$log" && ! grep -q "dropped into the button" "$log" && grep -qx "voyager: download row slow.bin: 2.0 MB — Done" "$log" || { cat "$log" >&2; fail "the downloads were not listed after a restart"; }
echo "ok   the downloads' list survives a restart: the button and its popover show the download done"
grep -qx "voyager: downloads cleared" "$log" && grep -qx "voyager: downloads button hidden" "$log" && [[ -f "$dl_downloads/slow.bin" ]] || { cat "$log" >&2; fail "Clear did not empty the list (or took the file)"; }
echo "ok   Clear takes the finished downloads off the list (the button hides), their files stay"
# 20: the popover on a dark desktop.
mkdir -p "$work/dark-dl-home"
write_runner "$work/voyager-dl-dark" download.html HOME="$work/dark-dl-home" XDG_DOWNLOAD_DIR="$work/dark-downloads" MLX_COLOR_SCHEME=dark
printf 'wait 7000\npointer %d %d\npress 272\nrelease 272\nwait 800\nshot %s\nclose\n' $button_x $button_y "$work/downloads-popover-dark.ppm" > "$work/dl-dark.script"
run_scenario dl-dark "$work/dl-dark.script" "$work/voyager-dl-dark"
grep -qx "voyager: download row voyager-note.txt: 44 B — Done" "$work/voyager.log" || { cat "$work/voyager.log" >&2; fail "the dark popover does not list the downloads done"; }
popover=$(pixel_of "$work/downloads-popover-dark.ppm" $(( x0 + page_w - 340 )) $(( y0 + 20 )))
[[ $(lightness_of "$popover") == dark ]] || fail "the popover is not dark on a dark desktop (found #$popover)"
echo "ok   on a dark desktop the popover is dark (#$popover)"
# 21: the chooser's places and path field.
chooser_home=$work/chooser-home
mkdir -p "$chooser_home/Documents" "$chooser_home/Downloads" "$chooser_home/Pictures"
echo "a report for the chooser" > "$chooser_home/Documents/report.txt"
echo "hello" > "$chooser_home/hello.txt"
write_runner "$work/voyager-chooser" upload.html HOME="$chooser_home" XDG_STATE_HOME="$work/chooser-state"
{
    printf 'wait 9000\npointer %d %d\npress 272\nrelease 272\nwait 2000\nshot %s\n' $(( x0 + 120 )) $(( y0 + 50 )) "$work/chooser-places.ppm"
    # (The chooser, 720 by 440, is in the page's middle; Downloads is its
    # third place.)
    printf 'pointer %d %d\npress 272\nrelease 272\nwait 800\n' $(( x0 + (page_w - 720) / 2 + 66 )) $(( y0 + (page_h - 440) / 2 + 121 ))
    printf 'type ~/Docu\nwait 300\ndown 15\nup 15\nwait 500\nshot %s\n' "$work/chooser-path.ppm"
    printf 'down 28\nup 28\nwait 800\ndown 108\nup 108\nwait 300\ndown 28\nup 28\nwait 3000\nclose\n'
} > "$work/chooser.script"
run_scenario chooser "$work/chooser.script" "$work/voyager-chooser"
log=$work/voyager.log
grep -qxF "voyager: file chooser in $chooser_home" "$log" && grep -qxF "voyager: chooser in $chooser_home/Downloads" "$log" || { cat "$log" >&2; fail "a click on the chooser's place Downloads did not go there"; }
echo "ok   the chooser's places: a click on Downloads goes there"
grep -qxF "voyager: chooser in $chooser_home/Documents" "$log" && grep -qxF "voyager: title uploaded:report.txt:a report for the chooser" "$log" || { cat "$log" >&2; fail "~/Docu, Tab and Enter in the path field did not go to Documents, or its file was not chosen"; }
echo "ok   the chooser's path field: ~/Docu and Tab complete ~/Documents/, Enter goes there, its file is chosen"
printf 'wait 9000\npointer %d %d\npress 272\nrelease 272\nwait 2000\ndown 1\nup 1\nwait 800\nclose\n' $(( x0 + 120 )) $(( y0 + 50 )) > "$work/chooser-again.script"
run_scenario chooser-again "$work/chooser-again.script" "$work/voyager-chooser"
grep -qxF "voyager: file chooser in $chooser_home/Documents" "$work/voyager.log" || { cat "$work/voyager.log" >&2; fail "the chooser did not open in the folder Voyager last chose in"; }
echo "ok   the chooser opens in the folder the app last chose in (kept in XDG_STATE_HOME)"
# 22 and 23: compositing (M8). The engine writes its compositor's counts
# ("voyager: compositor paints P frames F fps R": the layers painted on the
# main thread, the frames composed, the frames a second on the compositor
# thread) when they change.
counts_at() { # LOG [PATTERN]: the last counts line (before PATTERN's first line, when given)
    awk -v stop="${2:-}" 'stop != "" && index($0, stop) == 1 { exit } /^voyager: compositor paints / { line = $0 } END { print line }' "$1"
}
field_of() { # LINE NAME: the number after NAME
    awk -v name="$2" '{ for (i = 1; i < NF; i++) if ($i == name) print $(i + 1) }' <<< "$1"
}
# 22: the wheel scrolls a long page on the scrolling thread: frames are
# composed, nothing is painted again on the main thread, which hears of
# the scroll (the title). Then a drag of the overlay scrollbar's thumb (at
# the page's right edge, 1220 pixels wide), Page Down twice and Down three
# times: the page goes far down, and what is painted meanwhile
# (MLX_TRACE_LAYER_PAINTS: each layer's recording and its rectangle) is
# only what comes into view, below what had been painted, never again what
# was (nor the scrollbar's layer).
write_runner "$work/voyager-longpage" long.html MLX_TRACE_LAYER_PAINTS=1
{
    printf 'wait 9000\npointer %d %d\n' $(( x0 + 400 )) $(( y0 + 300 ))
    for delta in 5120 5120 5120 5120 -5120 -5120; do printf 'scroll %d\nwait 300\n' $delta; done
    printf 'wait 1500\npointer %d %d\nwait 300\npress 272\nwait 100\n' $(( x0 + page_w - 7 )) $(( y0 + 16 ))
    for y in 56 96 136; do printf 'pointer %d %d\nwait 100\n' $(( x0 + page_w - 7 )) $(( y0 + y )); done
    printf 'wait 200\nrelease 272\nwait 1000\n'
    printf 'down 109\nup 109\nwait 800\ndown 109\nup 109\nwait 2000\n'
    for _ in 1 2 3; do printf 'down 108\nup 108\nwait 500\n'; done
    printf 'wait 1500\nshot %s\nclose\n' "$work/longpage.ppm"
} > "$work/longpage.script"
run_scenario longpage "$work/longpage.script" "$work/voyager-longpage"
log=$work/voyager.log
before=$(counts_at "$log" "voyager: wheel ")
after=$(counts_at "$log" "voyager: pointer press ")
[[ -n "$before" && -n "$after" ]] || { cat "$log" >&2; fail "the engine wrote no compositor counts for the long page"; }
paints_before=$(field_of "$before" paints); frames_before=$(field_of "$before" frames)
paints_after=$(field_of "$after" paints); frames_after=$(field_of "$after" frames)
grep -q "^voyager: title long:[1-9]" "$log" || { cat "$log" >&2; fail "the wheel did not scroll the long page (the page's scroll events)"; }
(( frames_after >= frames_before + 4 )) || { cat "$log" >&2; fail "scrolling composed no frames ($frames_before, then $frames_after)"; }
(( paints_after == paints_before )) || { cat "$log" >&2; fail "scrolling painted on the main thread ($paints_before layer paints before, $paints_after after)"; }
echo "ok   the wheel scrolls a long page on the scrolling thread: $(( frames_after - frames_before )) frames composed, no layer painted again on the main thread ($paints_after paints in all)"
scrolled=$(grep -o "^voyager: title long:[0-9]*" "$log" | tail -1 | cut -d: -f3)
(( ${scrolled:-0} >= 2000 )) || { cat "$log" >&2; fail "the scrollbar's drag and Page Down did not scroll the long page (to ${scrolled:-nothing})"; }
# Down: a line a key (WebKit's 40 pixels) from where Page Down left it.
paged=$(awk '/^voyager: key 108 / { exit } /^voyager: title long:/ { split($3, at, ":"); value = at[2] } END { print value }' "$log")
(( ${scrolled:-0} >= ${paged:-0} + 100 )) || { cat "$log" >&2; fail "Down did not scroll the long page a line a key (${paged:-nothing}, then ${scrolled:-nothing})"; }
# (The recordings after the click: each below the bottom of all painted
# before it, the page's layer only.)
again=$(awk '
    /^voyager: pointer press / { keys = 1 }
    /^layer paint / {
        split($(NF - 1), at, ","); split($NF, size, "x")
        top = at[2] + 0; bottom = top + size[2]
        if (keys && ($3 != "RenderView" || top < painted)) { print; exit }
        if ($3 == "RenderView" && bottom > painted) painted = bottom
    }' "$log")
[[ -z "$again" ]] || { cat "$log" >&2; fail "the scrollbar's drag or the keys painted again what was painted ($again)"; }
echo "ok   a drag of the scrollbar, Page Down and Down scroll the page to $paged and $scrolled: only what comes into view is painted, nothing again"
# 22b: a page is scrolled while its main thread computes (threadscroll.html;
# the wheel turned by the port's stand-in for a window on a thread of its
# own, MLX_TEST_WHEEL, which also takes every frame as that window does and
# says what came of it: "test wheel: ..."). Each line: the page, what its
# main thread does, after how long the window is closed, the steps the
# scrolling thread must have scrolled at least, the questions asked of the
# page, those the deadline answered, the title afterwards (events heard,
# those that could be prevented, the position, how far the wheel turned in
# all it heard, the scroll events: the page is told when it is there again,
# all of the wheel's 3600 pixels, the steps that waited for it joined, so
# that a page that takes 60 ms for each is through a moment after the
# wheel's last). "moves": the page's rows in every frame taken
# (MLX_TEST_WHEEL_COLUMN), an update under way most of the time and a scroll
# moved by both threads: never further up than the frame before. And the
# window's picture at the end, after each.
thread_wheel=5000,120,16,30,400,300,1,204060
while read -r name query wait scrolled asked by_deadline title what <&3; do
    # (The first as Voyager composes here, by a Vulkan device where there is
    # one, the rest by the processor: what is looked at is the scroll, not
    # how many frames a processor that plays a graphics card has time for.)
    by=MLX_COMPOSITING=cpu
    [[ $name == hung ]] && by=
    write_runner "$work/voyager-threadscroll" "file://$repo_root/projects/voyager/tests/threadscroll.html?$query" MLX_TEST_WHEEL=$thread_wheel MLX_TEST_WHEEL_COLUMN="$work/threadscroll.columns" MLX_TRACE_COMPOSITOR=1 $by
    printf 'wait %d\nshot %s\nclose\n' "$wait" "$work/threadscroll.ppm" > "$work/threadscroll.script"
    rm -f "$work/threadscroll.columns"
    run_scenario "threadscroll-$name" "$work/threadscroll.script" "$work/voyager-threadscroll"
    log=$work/voyager.log
    line=$(grep "^test wheel: 120 steps" "$log")
    [[ -n "$line" ]] || { cat "$log" >&2; fail "the test's wheel said nothing ($what)"; }
    took=$(grep "^test wheel: [0-9]* frames taken" "$log")
    read -r got_scrolled got_asked got_deadline got_frames got_moved <<< "$(sed -E 's/.*: ([0-9]+) scrolled by the scrolling thread, ([0-9]+) asked of the page, ([0-9]+) let pass by the deadline; ([0-9]+) frames composed \([0-9.]+ a second\), ([0-9]+) of them.*/\1 \2 \3 \4 \5/' <<< "$line")"
    got_taken=$(sed -E 's/^test wheel: ([0-9]+) frames taken.*/\1/' <<< "$took")
    (( got_scrolled >= scrolled && got_asked == asked && got_deadline == by_deadline )) || { cat "$log" >&2; fail "$what: $line"; }
    grep -q "^voyager: title $title\$" "$log" || { cat "$log" >&2; fail "$what: the page was not told (no title $title afterwards)"; }
    if (( scrolled )); then
        # (120 steps in two seconds, a frame each at 60 a second. Twenty
        # of them at least composed and taken: on a machine that is busy
        # besides (26 at a load of 16 on four processors), a frame composed
        # by a CPU's Vulkan device takes longer than a tick. Before, such a
        # page showed none, or five a second.)
        (( got_moved >= 20 && ${got_taken:-0} >= 20 )) || { cat "$log" >&2; fail "$what: the scroll was not shown ($line; $took)"; }
        echo "ok   $what: $got_scrolled of 120 steps scrolled by the scrolling thread, $got_moved frames composed for them and $got_taken taken meanwhile, the page told afterwards"
    else
        (( got_moved == 0 )) || { cat "$log" >&2; fail "$what: something scrolled ($line)"; }
        echo "ok   $what: nothing scrolls, the page hears every step first"
    fi
    # (What the window shows then: the page's rows from top to bottom where
    # its script says it is, none of its ground nor of the window's.)
    shown=$(python3 -I - "$work/threadscroll.ppm" "$page_x0" "$page_y0" "$page_h" "$(( scrolled ? 3600 : 0 ))" "$name" << 'EOF'
import colorsys, sys
data = open(sys.argv[1], "rb").read()
width, height = (int(part) for part in data.split(b"\n", 2)[1].split())
pixels = data[len(data) - width * height * 3:]
left, top, tall, position, fixed = *(int(part) for part in sys.argv[2:6]), sys.argv[6] == "fixed"
wrong = []
for line in range(top, top + tall, 4):
    place = line - top + position - (200 if fixed else 0)
    if place % 96 < 2 or place % 96 > 93:
        continue
    row = place // 96
    wanted = [round(255 * part) for part in colorsys.hls_to_rgb(row * 37 % 360 / 360, (45 + row % 3 * 10) / 100, 0.7)]
    at = (line * width + left + 700) * 3
    if max(abs(a - b) for a, b in zip(wanted, pixels[at:at + 3])) > 3:
        wrong.append((line - top, pixels[at:at + 3].hex(), bytes(wanted).hex()))
if wrong:
    print(f"{len(wrong)} of {tall // 4} places wrong, the first {wrong[:3]} (from the page's top, shown, wanted)")
else:
    print("whole")
EOF
)
    [[ "$shown" == whole ]] || { cat "$log" >&2; fail "$what: the window does not show the page where it is ($shown)"; }
    if [[ $name == moves ]]; then
        back=$(python3 -I - "$work/threadscroll.columns" << 'EOF'
import colorsys, sys
rows = [tuple(round(255 * part) for part in colorsys.hls_to_rgb(row * 37 % 360 / 360, (45 + row % 3 * 10) / 100, 0.7)) for row in range(120)]
def row_of(colour):
    value = (colour >> 16, colour >> 8 & 255, colour & 255)
    away = [sum((a - b) ** 2 for a, b in zip(value, row)) for row in rows]
    return away.index(min(away)) if min(away) < 8 else None
last, frames, back, torn = -1, 0, [], []
for line in open(sys.argv[1]):
    fields = line.split()
    places, seen = [], set()
    for field in fields[1:]:
        top, colour = field.split(":")
        row = row_of(int(colour, 16))
        if row is None or row in seen:
            continue
        seen.add(row)
        if int(top):
            places.append(row * 96 - int(top))
    if not places:
        continue
    frames += 1
    place = max(places, key=places.count)
    if places.count(place) < len(places) - 1:
        torn.append((fields[0], places))
    if place < last:
        back.append((fields[0], last, place))
    last = place
if frames < 15 or last < 3000 or back or torn:
    print(f"{frames} frames, the last at {last}; further up than before: {back[:5]}; rows not in step: {torn[:5]}")
EOF
)
        [[ -z "$back" ]] || { cat "$log" >&2; fail "$what: $back"; }
    fi
    if [[ $name == fixed ]]; then
        grep -q "only the main thread scrolls right" "$log" || { cat "$log" >&2; fail "$what: the compositor did not say that this page's scrolling waits for the page"; }
    fi
done 3<< 'EOF_PAGES'
hung hang=5000&start=3000 11000 120 0 0 ts:0:0:3600:0:[0-9]* a page whose script runs for five seconds is scrolled meanwhile
blocked spin=300&every=350 11000 110 0 0 ts:0:0:3600:0:[0-9]* a page whose scripts take 300 of every 350 ms is scrolled
moves frame=20 9000 120 0 0 ts:0:0:3600:0:[0-9]* a page whose every animation frame computes 20 ms never jumps back
listener listen=1&hang=5000&start=3000 11000 119 1 1 ts:[0-9]:0:3600:3600:[0-9]* a listener that may prevent, on a page that does not answer in its time, lets the wheel pass
slow listen=60 9500 119 1 0 ts:[0-9]*:1:3600:3600:[0-9]* a listener that takes 60 ms a step holds up nothing but the page
prevents listen=prevent 9000 0 1 0 ts:\([0-9]*\):\1:0:3600:0 a page that prevents the wheel's steps
busyprevents listen=prevent&spin=300&every=350 11000 0 1 0 ts:\([0-9]*\):\1:0:3600:0 a page that prevents them and computes 300 of every 350 ms
fixed fixed=1&hang=5000&start=3000 11000 120 0 0 ts:0:0:3600:0:[0-9]* a page with a fixed background whose main thread is silent
EOF_PAGES
# A script's smooth scroll: the scrolling thread's to animate, a step at
# every tick, the page told of the way there and not of the end alone (it
# stood still and jumped).
write_runner "$work/voyager-threadscroll" "file://$repo_root/projects/voyager/tests/threadscroll.html?smooth=4000&start=1000" MLX_COMPOSITING=cpu
printf 'wait 6000\nclose\n' > "$work/threadscroll.script"
run_scenario threadscroll-smooth "$work/threadscroll.script" "$work/voyager-threadscroll"
places=$(sed -nE 's/^voyager: title ts:0:0:4000:0:([0-9]+)$/\1/p' "$work/voyager.log" | tail -1)
(( ${places:-0} >= 4 )) || { cat "$work/voyager.log" >&2; fail "a script's smooth scroll to 4000 was not animated (${places:-no} positions on the way)"; }
echo "ok   a script's smooth scroll is animated ($places positions on the way)"
# The wheel over a page that is left for the next one and that one for the
# next: each brings the tree another root, put in by the main thread while
# the wheel asks it what is under the pointer (Voyager crashed in four runs of
# six, reading a root that had no layer yet).
write_runner "$work/voyager-threadscroll" "file://$repo_root/projects/voyager/tests/threadscroll.html?listen=1&again=400" MLX_COMPOSITING=cpu MLX_TEST_WHEEL=1500,9000,1,3,400,300
printf 'wait 12000\nclose\n' > "$work/threadscroll.script"
run_scenario threadscroll-again "$work/threadscroll.script" "$work/voyager-threadscroll"
pages=$(grep -c "^voyager: tab 1 loaded: .*threadscroll.html" "$work/voyager.log" || true)
line=$(grep "^test wheel: 9000 steps" "$work/voyager.log" || true)
[[ -n "$line" ]] && (( pages >= 20 )) || { cat "$work/voyager.log" >&2; fail "the wheel over a page that goes to the next again and again: $pages pages ($line)"; }
echo "ok   the wheel turns while the page goes to the next again and again ($pages pages, 9000 steps)"
# 23: CSS animations of transform and opacity run on the compositor's
# clock: frames at the display's rate, no paint; requestAnimationFrame on
# the same clock (the page's title: animation frames a second).
write_runner "$work/voyager-animation" animation.html
printf 'wait 7000\nshot %s\nwait 4000\nclose\n' "$work/animation.ppm" > "$work/animation.script"
run_scenario animation "$work/animation.script" "$work/voyager-animation"
log=$work/voyager.log
lines=$(grep "^voyager: compositor paints " "$log")
count=$(wc -l <<< "$lines")
(( count >= 8 )) || { cat "$log" >&2; fail "the engine wrote too few compositor counts for the animation ($count)"; }
# (The counts of the last four seconds: past the load.)
first=$(sed -n "$(( count - 7 ))p" <<< "$lines")
last=$(tail -1 <<< "$lines")
frames=$(( $(field_of "$last" frames) - $(field_of "$first" frames) ))
(( $(field_of "$last" paints) == $(field_of "$first" paints) )) || { cat "$log" >&2; fail "the animation painted on the main thread"; }
rate=${MLX_REFRESH_RATE:-60}
slowest=$(sed -n "$(( count - 7 )),\$p" <<< "$lines" | awk '{ print $NF }' | sort -n | to_end head -1)
awk -v fps="$slowest" -v rate="$rate" 'BEGIN { exit !(fps >= rate * 0.9) }' || { cat "$log" >&2; fail "the compositor thread fell below the frame rate ($slowest frames a second, the display's $rate)"; }
raf=$(grep -o "^voyager: title raf:[0-9]*" "$log" | tail -1 | cut -d: -f3)
(( ${raf:-0} >= rate * 9 / 10 )) || { cat "$log" >&2; fail "requestAnimationFrame did not run at the display's rate (${raf:-no} frames a second)"; }
echo "ok   CSS animations of transform and opacity run on the compositor thread: $frames frames in the last counts, no paint, at least $slowest frames a second; requestAnimationFrame $raf a second"
# 23b: a page that repaints from script each animation frame: the update,
# its tiles and its frame within one tick of the clock. (Three ticks a
# frame, a third of the rate, when the clock gave a tick only to those that
# had asked before its sleep.)
write_runner "$work/voyager-repaint" repaint.html
{ printf 'wait 9000\n'; ctrl 20; printf 'type voyager://gpu\nenter\nwait 4000\nshot %s\nclose\n' "$work/gpu.ppm"; } > "$work/repaint.script"
run_scenario repaint "$work/repaint.script" "$work/voyager-repaint"
log=$work/voyager.log
raf=$(grep -o "^voyager: title raf:[0-9]*" "$log" | tail -3 | cut -d: -f3 | sort -n | tail -1)
(( ${raf:-0} >= rate * 3 / 4 )) || { cat "$log" >&2; fail "a page repainting from script did not run near the display's rate (${raf:-no} frames a second, the display's $rate)"; }
composed=$(sed '/^voyager: tab 1048576 opened/,$d' "$log" | grep "^voyager: compositor paints " | tail -3 | awk '{ print $NF }' | sort -n | tail -1)
awk -v fps="$composed" -v rate="$rate" 'BEGIN { exit !(fps >= rate * 0.75) }' || { cat "$log" >&2; fail "the repainting page's frames were not composed near the display's rate ($composed frames a second, $raf animation frames)"; }
echo "ok   a page repainting from script runs at the display's rate: $raf animation frames a second, $composed frames composed"
# (Then voyager://gpu in a tab of its own: that page's frames, in full and
# as rows of three seconds each, not voyager://gpu's own.)
grep -q "^voyager: tab 1048576 text Page	file$" "$log" && grep -q "^voyager: tab 1048576 text Frames shown a second	[1-9][0-9.]*$" "$log" && grep -q "^voyager: tab 1048576 text Composing, a frame	[0-9.]* ms$" "$log" && grep -q "^voyager: tab 1048576 text When	Page	Shown a second	" "$log" && grep -q "^voyager: tab 1048576 text [0-9]* s ago	file	[1-9]" "$log" && ! grep -q "^voyager: tab 1048576 text [0-9]* s ago	gpu	" "$log" || { cat "$log" >&2; fail "voyager://gpu does not show the frames of the page that moved in the tab before"; }
echo "ok   voyager://gpu, opened after it, shows what that page's frames cost, a row for every three seconds"
# 23b2: a wheel over a page whose listener may prevent the scrolling. The
# first step of the wheel's sequence is the page's to prevent; when the
# page lets it pass, the steps that follow within a quarter of a second
# scroll on the scrolling thread at once and the listener hears them
# afterwards, no longer able to prevent them. A page that prevents hears
# every step first, and nothing scrolls. (The title: events heard, steps
# that waited for the page joined; those that could be prevented; the
# position; how far the wheel turned in all of them: 20 steps of 30.)
for prevent in 0 1; do
    write_runner "$work/voyager-wheel" "file://$repo_root/projects/voyager/tests/wheel.html?prevent=$prevent"
    {
        printf 'wait 3000\npointer %d %d\n' "$(( page_x0 + 300 ))" "$(( page_y0 + 300 ))"
        for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do printf 'scroll 2560\nwait 20\n'; done
        printf 'wait 2000\nclose\n'
    } > "$work/wheel.script"
    run_scenario wheel "$work/wheel.script" "$work/voyager-wheel"
    log=$work/voyager.log
    wheel=$(grep -o "^voyager: title wheel:[0-9:]*" "$log" | tail -1 | cut -d: -f3-)
    IFS=: read -r heard cancelable position turned <<< "${wheel:-0:0:0:0}"
    if (( prevent )); then
        (( heard >= 2 && turned == 600 && cancelable == heard && position == 0 )) || { cat "$log" >&2; fail "a page that prevents the wheel did not hear every step first (heard $heard, $turned in all, to prevent $cancelable, scrolled to $position)"; }
    else
        (( heard >= 2 && turned == 600 && cancelable >= 1 && cancelable * 2 <= heard && position == 600 )) || { cat "$log" >&2; fail "the wheel's steps after one the page let pass still waited for the page (heard $heard, $turned in all, to prevent $cancelable, scrolled to $position)"; }
    fi
done
echo "ok   a wheel over a listener that may prevent it: the first step is the page's and the rest scroll at once; a page that prevents hears every step first ($cancelable of $heard) and nothing scrolls"
# 23b3: a display faster than the page's updates (MLX_REFRESH_RATE: 60
# updates a second with every second tick, with every fourth), and a main
# thread other tasks keep busy (busy.html): a tick that is not one of the
# page's uses up no request of its, one that is and finds the main thread
# busy is not the last, or no animation frame ever comes again.
for display in 120 240; do
    write_runner "$work/voyager-display" busy.html MLX_REFRESH_RATE=$display MLX_TRACE_COMPOSITOR=2
    printf 'display 60\nwait 9000\nclose\n' > "$work/display.script"
    run_scenario display "$work/display.script" "$work/voyager-display"
    log=$work/voyager.log
    seconds=$(grep -o "^voyager: title busy:[0-9]*" "$log" | cut -d: -f3 | tr '\n' ' ')
    least=$(tr ' ' '\n' <<< "$seconds" | sed '/^$/d' | sort -n | to_end head -1)
    (( $(wc -w <<< "$seconds") >= 3 && ${least:-0} >= 5 )) || { cat "$log" >&2; fail "the page stood still on a display of $display frames a second (animation frames in each second: ${seconds:-none})"; }
    echo "ok   on a display of $display frames a second a page with a busy main thread keeps its animation frames (in each second: ${seconds% })"
done
# (The trace of the last, on a desktop that asks for the window's frames 60
# times a second: the window takes the compositor's frames on its own
# thread, from the engine's frames thread, and WebCore's loop neither
# hands them over nor waits for the window to have drawn: it turned many
# times between two frames taken.)
read -r handed taken turns <<< "$(awk '
    /^chain .* compositor +frame: handed to the window/ { handed++ }
    /^chain .* window +takes the frame$/ { taken++ }
    /^chain .* loop turn begins/ { turns++ }
    END { print handed + 0, taken + 0, turns + 0 }' "$log")"
(( taken >= 30 && turns > taken )) || { cat "$log" >&2; fail "the window took $taken of the compositor's $handed frames (the page's loop turned $turns times)"; }
! grep -q "the window draws first" "$log" || { cat "$log" >&2; fail "the page's loop still waits for the window to draw"; }
echo "ok   the window takes the compositor's frames on its own thread ($taken new ones of $handed handed over; the page's loop turned $turns times and waited for none)"
# 23c: an animation nobody can see rests (its frames change no pixel:
# ten a second after a second and a half), and runs again while somebody
# waits: a click.
write_runner "$work/voyager-unseen" unseen.html
printf 'wait 9000\npointer %d %d\npress 272\nrelease 272\nwait 2600\nclose\n' "$(( page_x0 + 300 ))" "$(( page_y0 + 300 ))" > "$work/unseen.script"
run_scenario unseen "$work/unseen.script" "$work/voyager-unseen"
log=$work/voyager.log
rested=$(awk '/^voyager: pointer press /{ exit } /^voyager: title raf:/{ split($0, part, ":"); last = part[3] } END { print last }' "$log")
(( ${rested:-999} <= rate / 3 && ${rested:-0} >= 3 )) || { cat "$log" >&2; fail "an animation out of sight did not rest (${rested:-no} animation frames a second, the display's $rate)"; }
woken=$(awk '/^voyager: pointer press /{ after = 1 } after && /^voyager: title raf:/{ split($0, part, ":"); if (part[3] + 0 > most) most = part[3] + 0 } END { print most + 0 }' "$log")
(( woken > rested )) || { cat "$log" >&2; fail "the animation out of sight did not run faster after a click ($woken animation frames a second, $rested at rest)"; }
echo "ok   an animation out of sight rests at $rested animation frames a second, and runs at $woken after a click"
# 23d: a compositor that shows a window's buffers in place, as ours does on
# the graphics card, keeps the shown one until the next frame (the test
# host's `hold`): the window draws in two buffers in turn, and each has to
# get what the frames in the other one changed. Forty squares become blue,
# one a frame (steps.html), and all are seen: the frames copied into the
# buffers by the processor, and with a Vulkan driver by the card.
held_blue() { # NAME [ENV=VALUE]...: the pixels of the squares' blue in the last picture
    local name=$1
    shift
    printf 'hold\ntitle steps done\nwait 2000\nshot %s\nclose\n' "$work/$name.ppm" > "$work/$name.script"
    : > "$work/voyager.log"
    write_runner "$work/voyager-$name" steps.html "$@"
    "$work/test-host" "host-$name" "$work/us.xkb" "$work/$name.script" 1000x700 > "$work/$name-host.log" 2>&1 &
    local host_pid=$!
    for _ in $(seq 1 50); do [[ -S "$XDG_RUNTIME_DIR/host-$name" ]] && break; sleep 0.1; done
    WAYLAND_DISPLAY="host-$name" timeout 60 "$work/voyager-$name" > /dev/null
    wait "$host_pid" || { cat "$work/$name-host.log" >&2; fail "the test host failed ($name)"; }
    grep -q "^voyager: title steps done$" "$work/voyager.log" || { cat "$work/voyager.log" >&2; fail "steps.html did not come to its end ($name)"; }
    python3 -I -c 'import sys
data = open(sys.argv[1], "rb").read()
width, height = map(int, data.split(maxsplit=3)[1:3])
pixels = data[-width * height * 3:]
print(sum(pixels[k:k + 3] == b"\0\0\xff" for k in range(0, len(pixels), 3)))' "$work/$name.ppm"
}
squares=$(( 40 * 20 * 20 ))
blue=$(held_blue steps MLX_COMPOSITING=cpu) || exit 1
(( blue == squares )) || fail "a window of two buffers in turn does not show what every frame changed (blue $blue pixels, not $squares)"
by="the processor"
if [[ ${MLX_COMPOSITING:-} != cpu && ${MLX_COMPOSITING:-} != card && -n "$(ls /usr/share/vulkan/icd.d/*.json /etc/vulkan/icd.d/*.json 2> /dev/null)${VK_DRIVER_FILES:-}" ]]; then
    blue=$(held_blue steps-card MLX_COMPOSITING=gpu MLX_COMPOSITOR_PRESENT=gpu MLX_TRACE_COMPOSITOR=1) || exit 1
    grep -q "^presenter: import " "$work/voyager.log" || { cat "$work/voyager.log" >&2; fail "MLX_COMPOSITOR_PRESENT=gpu: no frame was copied into the window by the card"; }
    (( blue == squares )) || fail "a window of two buffers in turn does not show what every frame changed, copied by the card (blue $blue pixels, not $squares)"
    by="the processor and by the card"
fi
echo "ok   a window whose shown buffer is held shows what each of forty frames changed, copied by $by"
# 24: WebGL on the frame clock (no Vulkan driver manifest: said, and skipped).
if [[ -z "$(ls /usr/share/vulkan/icd.d/*.json /etc/vulkan/icd.d/*.json 2> /dev/null)" && -z "${VK_DRIVER_FILES:-}" ]]; then
    echo "skip WebGL: no Vulkan driver manifest (install mesa-vulkan-drivers for lavapipe)"
else
    write_runner "$work/voyager-webgl" webgl.html
    printf 'wait 7000\nshot %s\nwait 3000\nclose\n' "$work/webgl.ppm" > "$work/webgl.script"
    run_scenario webgl "$work/webgl.script" "$work/voyager-webgl"
    log=$work/voyager.log
    lines=$(grep "^voyager: compositor paints " "$log")
    count=$(wc -l <<< "$lines")
    (( count >= 4 )) || { cat "$log" >&2; fail "the engine wrote too few compositor counts for the WebGL page ($count)"; }
    rate=${MLX_REFRESH_RATE:-60}
    drawn=$(grep -o "^voyager: title webgl:[0-9]*" "$log" | tail -1 | cut -d: -f3)
    (( ${drawn:-0} >= rate / 2 )) || { cat "$log" >&2; fail "the WebGL page did not draw at half the display's rate at least (${drawn:-no} frames a second)"; }
    # (The compositor's frames a second in the last counts: each frame
    # drawn composed.)
    composed=$(tail -3 <<< "$lines" | awk '{ print $NF }' | sort -n | to_end head -1)
    awk -v fps="$composed" -v rate="$rate" 'BEGIN { exit !(fps >= rate / 2) }' || { cat "$log" >&2; fail "the WebGL page's frames were not composed ($composed frames a second, $drawn drawn)"; }
    canvas=$(box_of "$work/webgl.ppm" 10a040)
    read -r cx cy cw ch <<< "$canvas"
    [[ -n "$canvas" ]] && (( cw == 300 && ch == 300 )) || fail "the screenshot has no WebGL canvas of 300x300 (its green: ${canvas:-none})"
    triangle=$(box_of "$work/webgl.ppm" ff0000)
    read -r tx ty tw th <<< "$triangle"
    [[ -n "$triangle" ]] && (( tx > cx && ty > cy && tx + tw < cx + cw && ty + th < cy + ch )) || fail "the screenshot has no triangle in the WebGL canvas (its red: ${triangle:-none})"
    echo "ok   WebGL draws a frame each animation frame, $drawn a second, composed ($composed frames a second): the canvas at $cx,$cy, the triangle in it"
    # 24b: what a page draws with WebGL after its update (webgllate.html:
    # red, then green, over and over) is not seen in that update's frame,
    # which the compositor may still be painting: forty pictures of the
    # screen, none with red.
    write_runner "$work/voyager-webgllate" webgllate.html
    {
        echo "wait 6000"
        for shot in {01..40}; do printf 'shot %s\nwait 70\n' "$work/webgllate-$shot.ppm"; done
        echo "close"
    } > "$work/webgllate.script"
    run_scenario webgllate "$work/webgllate.script" "$work/voyager-webgllate"
    log=$work/voyager.log
    late=0
    for shot in "$work"/webgllate-??.ppm; do [[ -z "$(box_of "$shot" ff0000)" ]] || late=$(( late + 1 )); done
    [[ -n "$(box_of "$work/webgllate-40.ppm" 00bf00)" ]] || { cat "$log" >&2; fail "the screenshot has no canvas of webgllate.html (its green)"; }
    (( late == 0 )) || { cat "$log" >&2; fail "what WebGL drew after the page's update was seen before the next one ($late of 40 pictures)"; }
    rm -f "$work"/webgllate-??.ppm
    echo "ok   what WebGL draws after an update of the page is not seen before the next one (40 pictures of a canvas drawn all the time)"
    # 25: on the GPU's compositor, BitmapTexturePool's textures outlive no
    # page: three more tabs of the animation page opened, then the first
    # (whose compositor asked for textures first) and two others closed;
    # the textures in the share group ("textures T" in the engine's
    # counts) come back to the one tab's. On the card canvas (which has no
    # textures): the card's memory that is held, which its frames say; a
    # picture that no frame names goes after 240 of them.
    if [[ ${MLX_COMPOSITING:-} != cpu ]]; then
        write_runner "$work/voyager-pool" animation.html $([[ ${MLX_COMPOSITING:-} == card ]] && echo MLX_TRACE_COMPOSITOR=1)
        {
            echo "wait 8000"
            for _ in 1 2 3; do ctrl 20; echo "type file://$repo_root/projects/voyager/tests/animation.html"; echo "enter"; echo "wait 5000"; done
            ctrl 2
            for _ in 1 2 3; do ctrl 17; echo "wait 1000"; done
            echo "wait $([[ ${MLX_COMPOSITING:-} == card ]] && echo 14000 || echo 8000)"; echo "close"
        } > "$work/pool.script"
        run_scenario pool "$work/pool.script" "$work/voyager-pool"
        log=$work/voyager.log
        if [[ ${MLX_COMPOSITING:-} == card ]]; then
            grep -q "card canvas is off" "$log" && { cat "$log" >&2; fail "the card canvas went off with the tabs"; }
            idle=$(awk '/^voyager: tab 1048576 opened/ { exit } /^card frame composed: .* of the card.s held/ { for (i = 3; i < NF; i++) if ($i == "MB") t = $(i - 3) } END { print t }' "$log")
            most=$(awk '/^card frame composed: .* of the card.s held/ { for (i = 3; i < NF; i++) if ($i == "MB" && $(i - 3) + 0 > m) m = $(i - 3) + 0 } END { print m + 0 }' "$log")
            last=$(awk '/^card frame composed: .* of the card.s held/ { for (i = 3; i < NF; i++) if ($i == "MB") t = $(i - 3) } END { print t }' "$log")
            [[ -n "$idle" && -n "$last" ]] && (( most > idle && last <= idle )) || { cat "$log" >&2; fail "the card's memory did not come back to one tab's after its others closed (${idle:-none} MB with one tab, $most with four, ${last:-none} after)"; }
            echo "ok   tabs of layers opened and closed (the first among them): the card's memory $idle MB, $most, then $last again"
        else
            idle=$(awk '/^voyager: tab 1048576 opened/ { exit } /^voyager: compositor paints .* textures / { for (i = 1; i < NF; i++) if ($i == "textures") t = $(i + 1) } END { print t }' "$log")
            most=$(grep -o " textures [0-9]*" "$log" | awk '$2 > m { m = $2 } END { print m + 0 }')
            last=$(grep -o " textures [0-9]*" "$log" | tail -1 | awk '{ print $2 }')
            [[ -n "$idle" && -n "$last" ]] && (( most > idle && last <= idle )) || { cat "$log" >&2; fail "the textures did not come back to one tab's after its others closed (${idle:-none} with one tab, $most with four, ${last:-none} after)"; }
            echo "ok   tabs of layers opened and closed (the first among them): the share group's textures $idle, $most, then $last again"
        fi
    fi
fi
# 25b: a page that changes beside a video that plays (beside.html): the
# video's pictures make frames between an update of the page and that
# update's own, which is to show all the update changed.
write_runner "$work/voyager-beside" beside.html
printf 'wait 14000\nshot %s\nclose\n' "$work/beside.ppm" > "$work/beside.script"
run_scenario beside "$work/beside.script" "$work/voyager-beside"
log=$work/voyager.log
grep -qxF "voyager: title beside:done" "$log" || { cat "$log" >&2; fail "the page beside a video did not come to its end"; }
[[ -n "$(box_of "$work/beside.ppm" 0000c0)" ]] || { cat "$log" >&2; fail "the page beside a video is not on the screen"; }
[[ -z "$(box_of "$work/beside.ppm" c00000)$(box_of "$work/beside.ppm" a00000)" ]] || { cat "$log" >&2; fail "beside a video that plays the page kept old pixels ($(box_of "$work/beside.ppm" c00000), $(box_of "$work/beside.ppm" a00000))"; }
echo "ok   beside a video that plays the page's changes are all shown"
# 26: a video playing by itself (media.html: WebKit's test.mp4 of 6 s,
# H.264 with a silent AAC track, through the port's media engine; no
# sound server here, so the clock runs by the wall, and no GPU decoder
# on lavapipe, so std.h264.decode decodes the pictures on the CPU): the
# page reports playing and the end through its title and its
# background, and the video's box shows its pictures (test.mp4 is
# black with white text, a white disc and colour bars).
# Voyager takes a second or ten to start: a picture of the screen every
# two seconds, the first with the video playing (green) is looked at.
playing_shot() {
    local shot
    for shot in "$work/$1"-playing?.ppm; do
        [[ -n "$(box_of "$shot" 00c000)" ]] && cp "$shot" "$work/$1-playing.ppm" && return 0
    done
    return 1
}
write_runner "$work/voyager-media" media.html
printf 'wait 5000\nshot %s\nwait 2000\nshot %s\nwait 2000\nshot %s\nwait 2000\nshot %s\nwait 8000\nshot %s\nclose\n' "$work"/media-{playing1,playing2,playing3,playing4,ended}.ppm > "$work/media.script"
run_scenario media "$work/media.script" "$work/voyager-media"
log=$work/voyager.log
grep -q "^voyager: title media:playing" "$log" || { cat "$log" >&2; fail "the video did not start playing (no media:playing title)"; }
grep -q "^voyager: title media:again" "$log" || { cat "$log" >&2; fail "a second player of the same file did not get it (no media:again title)"; }
ended=$(grep -o "^voyager: title media:ended:[0-9]*" "$log" | tail -1 | cut -d: -f4)
[[ -n "$ended" ]] && (( ended >= 5 && ended <= 7 )) || { cat "$log" >&2; fail "the video did not end at its 6 s (${ended:-no end})"; }
playing_shot media || fail "the page was not green while the video played"
ended_box=$(box_of "$work/media-ended.ppm" 0000c0)
[[ -n "$ended_box" ]] || fail "the page was not blue after the video ended"
frame=$(box_of "$work/media-playing.ppm" 000000)
read -r fx fy fw fh <<< "$frame"
[[ -n "$frame" ]] && (( fw >= 300 && fh >= 220 )) || fail "no video box of 320x240 in the screenshot (its black: ${frame:-none})"
decoded=$(python3 -I - "$work/media-playing.ppm" "$fx" "$fy" "$fw" "$fh" << 'EOF'
import sys
path = sys.argv[1]
x0, y0, w, h = (int(v) for v in sys.argv[2:6])
data = open(path, "rb").read()
fields, at = [], 0
while len(fields) < 4:
    while data[at:at + 1].isspace():
        at += 1
    if data[at:at + 1] == b"#":
        at = data.index(b"\n", at)
        continue
    end = at
    while not data[end:end + 1].isspace():
        end += 1
    fields.append(data[at:end])
    at = end
width = int(fields[1])
pixels = data[at + 1:]
white = yellow = 0
for y in range(y0, y0 + h):
    for x in range(x0, x0 + w):
        r, g, b = pixels[(y * width + x) * 3:(y * width + x) * 3 + 3]
        if r > 200 and g > 200 and b > 200:
            white += 1
        elif r > 150 and g > 150 and b < 90:
            yellow += 1
print(white, yellow)
EOF
)
read -r white yellow <<< "$decoded"
(( white >= 1000 && yellow >= 100 )) || fail "the video's box does not show its pictures (${white:-?} white and ${yellow:-?} yellow pixels; the CPU's decoder did not run?)"
echo "ok   a video plays by itself and ends at $ended s: the page green then blue, the video's box ${fw}x${fh} showing its pictures (decoded on the CPU)"
# 26b: an H.265 video playing by itself (hevc.html: 3 s of testsrc,
# 320x240, hvc1; no GPU decoder on lavapipe, so std.h265.decode decodes
# it on the CPU): the page reports playing and the end through its title
# and its background, and the video's box shows its colour bars (red and
# blue pixels in the page, which is green while it plays).
write_runner "$work/voyager-hevc" hevc.html
printf 'wait 3000\nshot %s\nwait 1200\nshot %s\nwait 1200\nshot %s\nwait 1200\nshot %s\nwait 1200\nshot %s\nwait 1200\nshot %s\nwait 8000\nshot %s\nclose\n' "$work"/hevc-{playing1,playing2,playing3,playing4,playing5,playing6,ended}.ppm > "$work/hevc.script"
run_scenario hevc "$work/hevc.script" "$work/voyager-hevc"
log=$work/voyager.log
grep -q "^voyager: title hevc:playing" "$log" || { cat "$log" >&2; fail "the H.265 video did not start playing (no hevc:playing title)"; }
ended=$(grep -o "^voyager: title hevc:ended:[0-9]*" "$log" | tail -1 | cut -d: -f4)
[[ -n "$ended" ]] && (( ended >= 2 && ended <= 4 )) || { cat "$log" >&2; fail "the H.265 video did not end at its 3 s (${ended:-no end})"; }
playing_shot hevc || fail "the page was not green while the H.265 video played"
read -r px py pw ph <<< "$(box_of "$work/hevc-playing.ppm" 00c000)"
[[ -n "$(box_of "$work/hevc-ended.ppm" 0000c0)" ]] || fail "the page was not blue after the H.265 video ended"
decoded=$(python3 -I - "$work/hevc-playing.ppm" "$px" "$py" "$pw" "$ph" << 'EOF'
import sys
path = sys.argv[1]
x0, y0, w, h = (int(v) for v in sys.argv[2:6])
data = open(path, "rb").read()
fields, at = [], 0
while len(fields) < 4:
    while data[at:at + 1].isspace():
        at += 1
    if data[at:at + 1] == b"#":
        at = data.index(b"\n", at)
        continue
    end = at
    while not data[end:end + 1].isspace():
        end += 1
    fields.append(data[at:end])
    at = end
width = int(fields[1])
pixels = data[at + 1:]
red = blue = 0
for y in range(y0, y0 + h):
    for x in range(x0, x0 + w):
        r, g, b = pixels[(y * width + x) * 3:(y * width + x) * 3 + 3]
        if r > 180 and g < 80 and b < 80:
            red += 1
        elif b > 180 and r < 80 and g < 80:
            blue += 1
print(red, blue)
EOF
)
read -r red blue <<< "$decoded"
(( red >= 500 && blue >= 500 )) || fail "the H.265 video's box does not show its pictures (${red:-?} red and ${blue:-?} blue pixels; the CPU's H.265 decoder did not run?)"
echo "ok   an H.265 video plays by itself and ends at $ended s: the page green then blue, the video showing its colour bars (decoded on the CPU by std.h265.decode)"
# 26c: a page that plays through a media source as the large video sites
# do (mse.html, whose segments its own mse.js makes: H.264 pictures that
# say their second and their number, and silent AAC): play() by the
# page's script an hour into the video, the picture kept at the clock,
# pause and play, a seek in what is buffered and one out of it, another
# size without a seek, the buffer replaced while it plays, the end, a
# second video on the same element and a second element beside it. The
# page looks at its pictures itself (a canvas) and says each step in its
# title, or the first thing wrong; the screenshot has both videos where
# the page puts them, blue 640x480 and red 160x120. Its sound is a stream
# on MLX Audio, whose pace the clock follows, and the page says on its
# console how far the picture was behind that clock at most in its five
# seconds of `sync` (it fails beyond 0.6 s).
#
# This part and the next have a sound server, the check's own: a session
# bus (synapse) at an address only their Voyager is told, and resonance on
# it, which mixes into a file: no sound card (the output a file, no
# input), no PulseAudio socket, so what they play is heard by the check
# alone. The bus looks for services in the check's directory only
# (XDG_DATA_DIRS, HOME), where there are none: resonance is started here,
# before Voyager, whose player waits one second for a stream (a server
# started on the first use may take longer on a busy machine, and the
# sound's beginning is lost). The part after them has none again, and the
# file, some 200 kB a second, stays small.
"$compiler" --quiet projects/desktop/ipc/main.mlx -o "$work/synapse" || fail "the session bus does not compile"
"$compiler" --quiet projects/desktop/audio/main.mlx -o "$work/resonance" || fail "the sound server does not compile"
mkdir -p "$work/services"
# (One log for the two, each adding to its end.)
: > "$work/sound-bus.log"
HOME="$work/home" XDG_DATA_DIRS="$work/services" "$work/synapse" --verbose --address "$work/sound-bus" --services "$work/services" >> "$work/sound-bus.log" 2>&1 &
sound_bus=$!
for _ in $(seq 1 50); do [[ -S "$work/sound-bus" ]] && break; sleep 0.1; done
[[ -S "$work/sound-bus" ]] || { cat "$work/sound-bus.log" >&2; fail "the check's session bus did not start"; }
HOME="$work/home" DBUS_SESSION_BUS_ADDRESS="unix:path=$work/sound-bus" "$work/resonance" --verbose --output "file:$work/voyager-mix.wav" --input none --no-pulse >> "$work/sound-bus.log" 2>&1 &
sound_server=$!
for _ in $(seq 1 100); do grep -q "^audio: org.mlx.Audio at " "$work/sound-bus.log" && break; sleep 0.1; done
grep -q "^audio: org.mlx.Audio at " "$work/sound-bus.log" || { cat "$work/sound-bus.log" >&2; fail "the check's sound server did not start (no \"audio: org.mlx.Audio at\" in 10 s)"; }
write_runner "$work/voyager-mse" mse.html "MLX_TRACE_MEDIA=1" "DBUS_SESSION_BUS_ADDRESS=unix:path=$work/sound-bus"
printf 'wait 45000\nshot %s\nclose\n' "$work/mse.ppm" > "$work/mse.script"
run_scenario mse "$work/mse.script" "$work/voyager-mse"
log=$work/voyager.log
wrong=$(grep "^voyager: title mse:failed" "$log" | to_end head -1)
[[ -z "$wrong" ]] || { cat "$log" >&2; fail "a media source page: ${wrong#voyager: title }"; }
for step in start sync hold inside outside size replaced end second done; do
    grep -q "^voyager: title mse:$step\$" "$log" || { cat "$log" >&2; fail "a media source page did not come to its step \"$step\" in 45 s"; }
done
blue=$(box_of "$work/mse.ppm" 0000ff)
red=$(box_of "$work/mse.ppm" fe0000)
read -r bx by bw bh <<< "$blue"
read -r rx ry rw rh <<< "$red"
[[ -n "$blue" && -n "$red" ]] && (( bw >= 600 && bh >= 400 && rw >= 150 && rh >= 90 && rx == bx && ry > by + bh )) || fail "the two videos are not on the screen (blue: ${blue:-none}, red: ${red:-none})"
grep -q "^media: sound of 44100 Hz, 1 channels: a stream on MLX Audio$" "$log" || { cat "$log" "$work/sound-bus.log" >&2; fail "a media source page: its sound is not a stream on MLX Audio (the trace's \"media: sound of\" line)"; }
behind=$(sed -n 's/.* CONSOLE .* at most \(-\{0,1\}[0-9.]*\) s behind the clock.*/\1/p' "$log" | tail -n 1)
[[ -n "$behind" ]] || { cat "$log" >&2; fail "a media source page did not say how far its picture is behind the clock"; }
echo "ok   a media source page plays: a start an hour in, seeks in and out of the buffer, another size, the end, a second video and a second element (its sound a stream on MLX Audio, the picture at most $behind s behind the clock)"
# 26d: a video's sound is heard (tone.html: tone.mp4, 4 s of H.264 with a
# 440 Hz sine at half scale in AAC, stereo at 44100 Hz), on the bus and
# the sound server of the part above. The page reports playing and the end
# through its title, the trace says where the sound goes, resonance's log
# names the stream (the part above played one channel, this one has two),
# and the mix has the tone, 440 Hz, 4 s of it: the part above played
# silence.
write_runner "$work/voyager-tone" tone.html "MLX_TRACE_MEDIA=1" "DBUS_SESSION_BUS_ADDRESS=unix:path=$work/sound-bus"
printf 'wait 16000\nclose\n' > "$work/tone.script"
run_scenario tone "$work/tone.script" "$work/voyager-tone"
log=$work/voyager.log
tone_failed() { cat "$log" "$work/sound-bus.log" >&2; fail "$1"; }
# The server ended first, which writes the file's final header; then the bus.
kill "$sound_server" 2> /dev/null
for _ in $(seq 1 30); do kill -0 "$sound_server" 2> /dev/null || break; sleep 0.1; done
kill -0 "$sound_server" 2> /dev/null && tone_failed "the check's sound server has not ended 3 s after it was told to: its mix has no final header"
sound_server=
kill "$sound_bus" 2> /dev/null
wait "$sound_bus" 2> /dev/null
sound_bus=
grep -q "^voyager: title tone:playing" "$log" || tone_failed "the video with the tone did not start playing (no tone:playing title)"
ended=$(grep -o "^voyager: title tone:ended:[0-9]*" "$log" | tail -1 | cut -d: -f4)
[[ -n "$ended" ]] && (( ended >= 3 && ended <= 5 )) || tone_failed "the video with the tone did not end at its 4 s (${ended:-no end})"
late=
grep -q "^media: the sound server has not answered yet" "$log" && late=" (the video began before its stream was there: \"the sound server has not answered yet\" in Voyager's trace)"
grep -q "^media: sound of 44100 Hz, 2 channels: a stream on MLX Audio$" "$log" || tone_failed "the video's sound is not a stream on MLX Audio (the trace's \"media: sound of\" line)$late"
# (Not from the line's start: the bus and the sound server write one log, a
# line of the one now and then in the middle of the other's.)
grep -q ' plays "Voyager" to .* (44100 Hz, 2 channels)$' "$work/sound-bus.log" || tone_failed "the check's sound server did not get Voyager's stream"
[[ -s "$work/voyager-mix.wav" ]] || tone_failed "the check's sound server wrote no mix"
[[ -f tools/check_tone.py ]] || fail "tools/check_tone.py is missing: it measures the tone in the mix (tools/check_brix_audio.sh's helper)"
heard=$(python3 -I tools/check_tone.py "$work/voyager-mix.wav" 440 4000 2>&1) || tone_failed "the mix does not have the video's tone, 440 Hz for 4 s$late: $heard"
echo "ok   a video's sound is heard: the video ends at $ended s, its sound a stream on MLX Audio, the check's own server's mix with the tone (${heard//$'\n'/; })"
# 26e: videos through media sources, and a reader who clicks
# (msepages.html): the next video in the place of the one that plays, the
# address changed and the page not loaded again; a second tab with a video
# of its own, while the first's plays on behind it; back in the first;
# another page while it plays. The page says in its title what plays, by
# its clock and its pictures.
write_runner "$work/voyager-pages" msepages.html "MLX_TRACE_MEDIA=1"
{
    echo "wait 14000"
    echo "pointer $(( page_x0 + 120 )) $(( page_y0 + 40 ))"
    echo "press 272"; echo "release 272"; echo "wait 9000"
    echo "pointer $(( page_x0 + 340 )) $(( page_y0 + 40 ))"
    echo "press 272"; echo "release 272"; echo "wait 20000"
    echo "shot $work/pages-tab.ppm"
    printf 'down 29\ndown 2\nup 2\nup 29\nwait 11000\n'
    echo "shot $work/pages-again.ppm"
    echo "pointer $(( page_x0 + 560 )) $(( page_y0 + 40 ))"
    echo "press 272"; echo "release 272"; echo "wait 4000"
    echo "close"
} > "$work/pages.script"
run_scenario pages "$work/pages.script" "$work/voyager-pages"
log=$work/voyager.log
wrong=$(grep "^voyager: tab [0-9]* title pages:failed" "$log" | to_end head -1)
[[ -z "$wrong" ]] || { cat "$log" >&2; fail "videos and tabs: ${wrong#voyager: }"; }
for step in "1 title pages:first" "1 title pages:next" "2 title pages:tab" "1 title pages:again" "1 title second"; do
    grep -q "^voyager: tab $step\$" "$log" || { cat "$log" >&2; fail "videos and tabs: no \"tab $step\""; }
done
red=$(box_of "$work/pages-tab.ppm" fe0000)
blue=$(box_of "$work/pages-again.ppm" 0000ff)
[[ -n "$red" && -n "$blue" ]] || fail "videos and tabs: the tabs do not show their own video (red: ${red:-none}, blue: ${blue:-none})"
echo "ok   videos and tabs: the next video by a click, a second tab's while the first plays on, back again, and away while it plays"
# 26f: several players on one page and what goes wrong with them
# (mseplayers.html; its head says the steps): six that start and stop,
# then stand, when only the last three keep their threads and decoder
# (the trace's "parked"), and go on from where they stood; seeks during
# seeks; a source buffer taken away as its segment is read; a duration
# that grows; no sound track, no video track, no end; the segments as one
# file (its last step, whose title "done" replaces at once). The page
# looks at its pictures and its clocks itself.
write_runner "$work/voyager-players" mseplayers.html "MLX_TRACE_MEDIA=1"
printf 'wait 75000\nclose\n' > "$work/players.script"
run_scenario players "$work/players.script" "$work/voyager-players"
log=$work/voyager.log
wrong=$(grep "^voyager: title players:failed" "$log" | to_end head -1)
[[ -z "$wrong" ]] || { cat "$log" >&2; fail "several players: ${wrong#voyager: title }"; }
for step in six parked seeks removed grows silent sound endless done; do
    grep -q "^voyager: title players:$step\$" "$log" || { cat "$log" >&2; fail "several players: the page did not come to its step \"$step\" in 75 s"; }
done
parked=$(grep -c "^media: parked at" "$log")
(( parked >= 3 )) || { cat "$log" >&2; fail "several players: $parked of six videos that stand gave back their threads, not 3"; }
echo "ok   several players: six start and stop, the ones that stand give back their decoders ($parked times), seeks during seeks, a buffer removed as it is read, without sound, without a video, without an end, a fragmented file"
# 27: typing into text areas (edit.html) and a Backspace in each: the
# delete command copies the computed font-family into the typing style,
# which asks the CSS value pool for each family. The top area's font is
# sans-serif, as Google's search box (WebCore's name tables must be
# initialized: a generic family that was a null string was the pool's
# key, Voyager dying on the first Backspace in Google's search box); the
# bottom one's -webkit-body, as YouTube's (the page settings' standard
# family: empty, it was a null family, Voyager dying on a Backspace in
# YouTube's search box). The page's title tells the text after each
# change.
write_runner "$work/voyager-edit" edit.html
printf 'wait 5000\npointer %d %d\npress 272\nrelease 272\nwait 800\ntype ab\nwait 800\ndown 14\nup 14\nwait 1500\npointer %d %d\npress 272\nrelease 272\nwait 800\ntype cd\nwait 800\ndown 14\nup 14\nwait 1500\nclose\n' $(( page_x0 + 300 )) $(( page_y0 + 100 )) $(( page_x0 + 300 )) $(( page_y0 + 500 )) > "$work/edit.script"
run_scenario edit "$work/edit.script" "$work/voyager-edit"
log=$work/voyager.log
grep -q "^voyager: title edit:top:ab$" "$log" || { cat "$log" >&2; fail "typing into the top text area did not reach it (no edit:top:ab title)"; }
grep -q "^voyager: title edit:top:a$" "$log" || { cat "$log" >&2; fail "Backspace did not delete the top area's last character (no edit:top:a title)"; }
grep -q "^voyager: title edit:bottom:cd$" "$log" || { cat "$log" >&2; fail "typing into the bottom (-webkit-body) text area did not reach it (no edit:bottom:cd title)"; }
grep -q "^voyager: title edit:bottom:c$" "$log" || { cat "$log" >&2; fail "Backspace did not delete the bottom (-webkit-body) area's last character (no edit:bottom:c title)"; }
echo "ok   typing into text areas of a generic family and of -webkit-body and a Backspace in each (the typing style's font-family)"
# 28: what a page is told of its window and its screen (window.html says
# it on the console at each moment of its load, and goes on to a second
# page by itself). On the check's desktop the window opens 1440 x 900 with
# the sidebar open: from the first script of the first page on (which is
# loaded only when the window has its size) the page is 1220 x 860, the
# window 1440 x 900 (outerWidth), the screen the output's and the part the
# desktop leaves to windows (screen.width, availWidth), no narrow media
# query holds, the pointer is a mouse; the second page and a new tab's
# (Ctrl+T) are told the same, and none ever sees another size (no resize
# event). On a desktop of 1024 x 768 the window is the size the desktop
# leaves it and the sidebar starts folded (the page 972 wide, not 800). On
# the test host alone (no output described: the screen is the window's
# size) the window made 1300 x 800 is told to the page, kept in
# voyager.conf, and the size Voyager starts with the next time (not the
# size of a maximized window); a press is told its place in the window
# (event.screenX), the sidebar open or folded. What is no address is refused before a window opens.
facts_of() { grep -o "window-facts $2 $3 .*" "$1" | to_end head -1 | sed "s/^window-facts $2 $3 //"; }
write_runner "$work/voyager-window" window.html
{
    echo "wait 9000"
    ctrl 20
    echo "type file://$repo_root/projects/voyager/tests/window.html?n=2"
    echo "enter"; echo "wait 4000"
    echo "close"
} > "$work/window.script"
run_scenario window "$work/window.script" "$work/voyager-window"
log=$work/voyager.log
grep -q "^voyager: first load at 1220x860 in a window of 1440x900$" "$log" || { cat "$log" >&2; fail "the first page was not loaded at the window's first size (1220x860 in 1440x900)"; }
wanted="inner 1220x860 outer 1440x900 screen 1600x1000 free 1596x976 client 1220 narrow false device-narrow false hover true fine true touch 0"
for moment in "0 head" "0 dom" "0 load" "0 later" "1 head" "1 load" "2 head" "2 later"; do
    told=$(facts_of "$log" $moment)
    [[ "$told" == "$wanted" ]] || { cat "$log" >&2; fail "the window's page ($moment) is told \"$told\", not \"$wanted\""; }
done
grep -q "window-facts [0-9] resize" "$log" && { cat "$log" >&2; fail "a page saw the window change its size while it opened"; }
echo "ok   a page is told a desktop's window from its first script on: the page 1220x860, the window 1440x900, the screen 1600x1000 (1596x976 free), a mouse; the next page and a new tab the same"
desktop=1024x768
printf 'wait 5000\nclose\n' > "$work/window-small.script"
run_scenario window-small "$work/window-small.script" "$work/voyager-window"
desktop=1600x1000
log=$work/voyager.log
grep -q "^voyager: sidebar starts folded$" "$log" || { cat "$log" >&2; fail "on a desktop of 1024x768 the sidebar did not start folded"; }
wanted="inner 972x704 outer 1020x744 screen 1024x768 free 1020x744 client 972 narrow false device-narrow false hover true fine true touch 0"
for moment in "0 head" "0 later" "1 head"; do
    told=$(facts_of "$log" $moment)
    [[ "$told" == "$wanted" ]] || { cat "$log" >&2; fail "on a desktop of 1024x768 the page ($moment) is told \"$told\", not \"$wanted\""; }
done
echo "ok   on a desktop of 1024x768 the window is 1020x744 and the sidebar starts folded: the page 972 wide"
# (On the host alone, with a configuration of its own: the kept size is
# this part's.)
mkdir -p "$work/window-config/mlx"
echo "color-scheme = light" > "$work/window-config/mlx/appearance.conf"
run_on_host() {
    local name=$1 script=$2 runner=$3
    : > "$work/voyager.log"
    "$work/test-host" "host-$name" "$work/us.xkb" "$script" > "$work/$name-host.log" 2>&1 &
    local host_pid=$!
    for _ in $(seq 1 50); do [[ -S "$XDG_RUNTIME_DIR/host-$name" ]] && break; sleep 0.1; done
    WAYLAND_DISPLAY="host-$name" XDG_CONFIG_HOME="$work/window-config" timeout 60 "$runner" > /dev/null 2>&1
    wait "$host_pid" || { cat "$work/$name-host.log" >&2; fail "the test host failed ($name)"; }
}
printf 'wait 4000\nresize 1300 800\nwait 2000\nclose\n' > "$work/window-size.script"
run_on_host window-size "$work/window-size.script" "$work/voyager-window"
log=$work/voyager.log
told=$(facts_of "$log" 0 head)
[[ "$told" == "inner 1220x860 outer 1440x900 screen 1440x900 free 1440x900 "* ]] || { cat "$log" >&2; fail "on a host that describes no output the page is told \"$told\" (the screen is to be the window's size)"; }
told=$(facts_of "$log" 1 resize)
[[ "$told" == "inner 1080x760 outer 1300x800 screen 1300x800 free 1300x800 "* ]] || { cat "$log" >&2; fail "the window made 1300x800: the page is told \"$told\""; }
grep -qx "window = 1300x800" "$work/window-config/mlx/voyager.conf" || fail "the window's size (1300x800) is not kept in voyager.conf"
# A press is told where it is in the page and in the window, with the
# sidebar open and once it is folded (Ctrl+Shift+B); and a window that is
# maximized when it closes keeps the size it had before.
printf 'wait 4000\npointer 400 300\npress 272\nrelease 272\nwait 500\ndown 29\ndown 42\ndown 48\nup 48\nup 42\nup 29\nwait 1500\npress 272\nrelease 272\nwait 500\nmaximize 1700 1000\nwait 1500\nclose\n' > "$work/window-press.script"
run_on_host window-press "$work/window-press.script" "$work/voyager-window"
log=$work/voyager.log
for told in "at 180,260 on the screen 400,300" "at 352,260 on the screen 400,300"; do
    grep -q "window-facts 1 press $told$" "$log" || { cat "$log" >&2; fail "a press is not told $told"; }
done
[[ $(facts_of "$log" 1 resize) != "" ]] && grep -q "window-facts 1 resize inner [0-9]*x960 outer 1700x1000 " "$log" || { cat "$log" >&2; fail "the maximized window (1700x1000) is not told to the page"; }
grep -qx "window = 1300x800" "$work/window-config/mlx/voyager.conf" || fail "voyager.conf keeps the size of a maximized window: $(grep window "$work/window-config/mlx/voyager.conf")"
echo "ok   a press is told its place in the window, the sidebar open or folded; a maximized window's size is not kept"
printf 'wait 3000\nclose\n' > "$work/window-again.script"
run_on_host window-again "$work/window-again.script" "$work/voyager-window"
log=$work/voyager.log
told=$(facts_of "$log" 0 head)
[[ "$told" == "inner 1080x760 outer 1300x800 "* ]] || { cat "$log" >&2; fail "started again, the window is not the size it was last given: the page is told \"$told\""; }
grep -q "window-facts [0-9] resize" "$log" && { cat "$log" >&2; fail "started again, the page saw the window change its size"; }
echo "ok   the size the window was given (1300x800) is told to the page, kept in voyager.conf, and the window's the next time"
refused=$("$voyager" "http://[" 2>&1)
[[ $? -eq 2 && "$refused" == *"voyager: http://[ is no URL"* ]] || fail "what is no address was not refused before a window opened: $refused"
echo "ok   what is no address is refused before a window opens"
# 29: what a page is told of the browser (features.html says it on the
# console once it is loaded): a desktop's answers, the interfaces WebKit's
# own browsers switch on (MlxChromeClient::configure), and of two pictures
# with loading=lazy the one in the window is there, the one twenty screens
# below it not fetched.
write_runner "$work/voyager-features" features.html
printf 'wait 6000\nclose\n' > "$work/features.script"
run_scenario features "$work/features.script" "$work/voyager-features"
log=$work/voyager.log
told=$(grep -o "browser-facts .*" "$log" | to_end head -1)
wanted="browser-facts platform=Linux_x86_64 vendor=AppleComputerInc userAgentData=undefined touchPoints=0 touchEvents=false orientation=undefined language=true cookies=true visualViewport=true sendBeacon=function userActivation=false permissions=function compression=function indexedDB=object mediaSource=true h264=probably webp=1 lazy-near=1 lazy-far=waits"
[[ "$told" == "$wanted" ]] || { cat "$log" >&2; fail "a page is told \"$told\", not \"$wanted\""; }
echo "ok   a page is told a desktop browser: no touch, visualViewport, sendBeacon, permissions, H.264 through a media source, WebP; a picture with loading=lazy far below is not fetched"
# 30: the window has a thread of its own (voyager.mlx on a Safe Thread, the
# pilot and WebCore on the first: projects/voyager/README.md "Threads"). A
# page whose script computes for six seconds (hang.html, a key starts it)
# holds nothing of the window: the compositor's frames are shown (the
# square moves between two pictures), the sidebar folds, a tab opens and
# its address field takes what is typed, and the window says that the page
# does not answer, all before the script is done.
line_of() { grep -n "$2" "$1" | to_end head -1 | cut -d: -f1; }
write_runner "$work/voyager-hang" hang.html
{
    echo "wait 8000"
    echo "pointer $(( page_x0 + 300 )) $(( page_y0 + 400 ))"
    echo "press 272"; echo "release 272"; echo "wait 500"
    echo "down 30"; echo "up 30"; echo "wait 1500"
    echo "shot $work/hang-a.ppm"
    echo "wait 700"
    echo "shot $work/hang-b.ppm"
    ctrl 42 48
    echo "shot $work/hang-folded.ppm"
    ctrl 20
    echo "type hello"
    echo "wait 400"
    echo "shot $work/hang-tab.ppm"
    echo "wait 6000"
    echo "close"
} > "$work/hang.script"
run_scenario hang "$work/hang.script" "$work/voyager-hang"
log=$work/voyager.log
begins=$(line_of "$log" "^voyager: title hang:begins$")
done_at=$(line_of "$log" "^voyager: tab 1 title hang:done$")
[[ -n "$begins" && -n "$done_at" ]] || { cat "$log" >&2; fail "hang.html did not compute for its six seconds (no title hang:begins, or none hang:done)"; }
between() { local at; at=$(line_of "$log" "$1"); [[ -n "$at" && "$at" -gt "$begins" && "$at" -lt "$done_at" ]]; }
read -r hang_a _ <<< "$(box_of "$work/hang-a.ppm" 3366cc)"
read -r hang_b _ <<< "$(box_of "$work/hang-b.ppm" 3366cc)"
[[ -n "${hang_a:-}" && -n "${hang_b:-}" && "$hang_a" -ne "$hang_b" ]] || { cat "$log" >&2; fail "the compositor's frames were not shown while the page's script ran (the square at ${hang_a:-?} and, 0.7 s later, at ${hang_b:-?})"; }
between "^voyager: sidebar width 48$" || { cat "$log" >&2; fail "the sidebar did not fold while the page's script ran"; }
between "^voyager: tab 1048576 opened$" || { cat "$log" >&2; fail "Ctrl+T did not open a tab while the page's script ran"; }
between "^voyager: address focused, 5 bytes" || { cat "$log" >&2; fail "the address field did not take what was typed while the page's script ran"; }
between "^voyager: the page does not answer$" || { cat "$log" >&2; fail "the window did not say that the page does not answer"; }
[[ -z "$(box_of "$work/hang-tab.ppm" 3366cc)" ]] || fail "the new tab was not shown while the page's script ran (the busy page's square is still seen)"
grep -q "^voyager: the page answers again$" "$log" || { cat "$log" >&2; fail "the window did not say that the page answers again"; }
grep -q "^voyager: engine made tab 1048576$" "$log" || { cat "$log" >&2; fail "the tab opened meanwhile did not reach the engine once the script was done"; }
echo "ok   while a page's script computes for six seconds the window answers: the compositor's frames are shown (the square from $hang_a to $hang_b), the sidebar folds, Ctrl+T opens a tab, its address takes the keys; the page is said not to answer, and the commands reach it afterwards"
# 30b: the window closed over a script that never ends (hang.html?forever;
# the nested compositor ends, and the window's connection with it): the
# script is ended after a second (the process would end without the page
# after four). Six seconds after the close no Voyager is left.
# (tools/check_voyager_window.sh plays the window's thread hard.)
write_runner "$work/voyager-forever" "file://$repo_root/projects/voyager/tests/hang.html?forever"
{
    echo "wait 8000"
    echo "pointer $(( page_x0 + 300 )) $(( page_y0 + 400 ))"
    echo "press 272"; echo "release 272"; echo "wait 500"
    echo "down 30"; echo "up 30"; echo "wait 2000"
    echo "close"
} > "$work/forever.script"
run_scenario forever "$work/forever.script" "$work/voyager-forever"
log=$work/voyager.log
grep -q "^voyager: title hang:begins$" "$log" || { cat "$log" >&2; fail "hang.html?forever did not begin its loop"; }
sleep 6
left=$(pgrep -f "tests/hang.html?forever" | tr '\n' ' ')
[[ -z "$left" ]] || { cat "$log" >&2; kill -KILL $left 2> /dev/null; fail "Voyager is still there six seconds after its window closed over a script that never ends"; }
grep -q "^voyager: the page does not end; its script is asked to$" "$log" || { cat "$log" >&2; fail "the window closed over a script that never ends did not ask it to end"; }
if grep -q "^voyager: the page did not end; Voyager leaves it$" "$log"; then cat "$log" >&2; fail "the script that never ends did not end when it was asked to: the process left the page behind"; fi
echo "ok   the window closed over a script that never ends: the script ended when asked, no Voyager is left six seconds later"
echo "check_voyager.sh: all checks passed"
