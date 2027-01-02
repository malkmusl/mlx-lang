#!/usr/bin/env bash
# What Voyager saves and what it does not (PORT.md, "Downloads and
# uploads"), each on a page of projects/voyager/tests/downloads that its
# server.py answers, in Voyager on the compositor without a screen:
#   nothing   no content (204, 205) and answers of 0 bytes, with a type or
#             without, to frames: no file, no page changed;
#   untyped   answers without a Content-Type are shown or saved by what
#             their first bytes are;
#   frames    files sent to hidden, sandboxed and seen frames nobody asked
#             for, in a page nobody has touched: none saved; after a click
#             on the page only the seen ones that may;
#   click     a click that leads to a file through a hidden frame saves it,
#             through a sandboxed one it does not;
#   names     a name without an extension gets its type's.
#
#   tools/check_voyager_downloads.sh [--no-build] [--voyager PROGRAM] [--keep DIR] [PAGE...]
#     (--voyager: that program checked instead, not built; --keep: the logs
#     kept in DIR; PAGE: those alone)
set -uo pipefail
# (No ad lists fetched from their server: tools/check_voyager_filters.sh.)
export VOYAGER_BLOCK_ADS=0 VOYAGER_BLOCK_TRACKERS=0

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
build=1
keep=""
voyager=$repo_root/mlx-out/webkit/mlx/bin/voyager
chosen=()
while [[ $# -gt 0 ]]; do
    case $1 in
        --no-build) build=0 ;;
        --voyager) voyager=$(realpath "$2"); build=0; shift ;;
        --keep) keep=$2; shift ;;
        -*) echo "FAIL unknown argument $1" >&2; exit 1 ;;
        *) chosen+=("$1") ;;
    esac
    shift
done
work=$(mktemp -d)
server=""
cleanup() {
    [[ -n "$server" ]] && kill "$server" 2> /dev/null
    [[ -n "$keep" ]] && mkdir -p "$keep" && cp "$work"/*.log "$keep"/ 2> /dev/null
    rm -rf -- "$work"
}
trap cleanup EXIT
fail() { echo "FAIL $1" >&2; [[ -f "${2:-}" ]] && grep -a "^voyager: \(download\|title\|tab\)\|CONSOLE\|refused\|crashed" "$2" >&2; exit 1; }

if [[ $build -eq 1 ]]; then
    ./mlx build libc webkit-mlx-voyager > /dev/null 2>&1 || fail "./mlx build webkit-mlx-voyager"
    echo "ok   ./mlx build webkit-mlx-voyager"
fi
[[ -x "$voyager" ]] || fail "$voyager is missing"
command -v xkbcli > /dev/null || fail "xkbcli is not installed"
compiler=${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}

export XDG_RUNTIME_DIR="$work/runtime" XDG_CONFIG_HOME="$work/config" XDG_STATE_HOME="$work/state"
mkdir -m 700 "$XDG_RUNTIME_DIR"
mkdir -p "$XDG_CONFIG_HOME/mlx" "$work/home"
"$compiler" --quiet projects/desktop/compositor/main.mlx -o "$work/kepler" || fail "the compositor does not compile"
"$compiler" --quiet tools/wayland-test-host/main.mlx -o "$work/test-host" || fail "the test host does not compile"
xkbcli compile-keymap --layout us > "$work/us.xkb"
serif=$(find /usr/share/fonts /usr/local/share/fonts -name LiberationSerif-Regular.ttf 2> /dev/null | sed -n 1p)
[[ -n "$serif" ]] || fail "no Liberation fonts (LiberationSerif-Regular.ttf) in /usr/share/fonts"
printf '<?xml version="1.0"?>\n<fontconfig>\n    <dir>%s</dir>\n    <include>%s</include>\n</fontconfig>\n' "$(dirname "$serif")" "$repo_root/projects/webkit/tests/layout/fonts.conf" > "$work/fonts.conf"
echo "color-scheme = light" > "$XDG_CONFIG_HOME/mlx/appearance.conf"

python3 -I projects/voyager/tests/downloads/server.py > "$work/port" 2> "$work/server.log" &
server=$!
for _ in $(seq 1 50); do [[ -s "$work/port" ]] && break; sleep 0.1; done
port=$(cat "$work/port")
[[ -n "$port" ]] || fail "the server did not start" "$work/server.log"

# PAGE SCRIPT...: Voyager on the page, the host doing the script's lines;
# its log in PAGE.log, what it saved in PAGE/.
visit() {
    local page=$1
    shift
    printf '%s\n' "$@" close > "$work/$page.script"
    cat > "$work/run-$page" << END
#!/bin/sh
export HOME="$work/home" FONTCONFIG_FILE="$work/fonts.conf" XDG_DOWNLOAD_DIR="$work/$page" VOYAGER_TRACE=1 MLX_WEBCORE_TRACE=1
exec "$voyager" "http://127.0.0.1:$port/$page.html" 2>> "$work/$page.log"
END
    chmod +x "$work/run-$page"
    "$work/test-host" "host-$page" "$work/us.xkb" "$work/$page.script" > "$work/$page-host.log" 2>&1 &
    local host=$!
    for _ in $(seq 1 50); do [[ -S "$XDG_RUNTIME_DIR/host-$page" ]] && break; sleep 0.1; done
    WAYLAND_DISPLAY="host-$page" timeout 100 "$work/kepler" --verbose --renderer cpu --socket "nested-$page" --run "$work/run-$page" > "$work/$page-compositor.log" 2>&1
    wait "$host" || fail "$page: the test host failed" "$work/$page-host.log"
    grep -q "crashed:" "$work/$page.log" && fail "$page: Voyager crashed" "$work/$page.log"
    return 0
}
# PAGE TITLE: the page got that far.
titled() { grep -qxF "voyager: title $2" "$work/$1.log" || fail "$1: the page's title was not \"$2\"" "$work/$1.log"; }
# PAGE NAME...: exactly those files were saved.
saved() {
    local page=$1 have
    shift
    have=$(cd "$work/$page" 2> /dev/null && ls -A | sort | tr '\n' ' ')
    [[ "$have" == "$(printf '%s\n' "$@" | sort | tr '\n' ' ' | sed 's/^ $//')" ]] || fail "$page: saved \"$have\", not \"$*\"" "$work/$page.log"
}
# PAGE NAME REASON: the frame's file was refused, and said why.
refused() { grep -q "Download of [^ ]*/$2 refused: $3" "$work/$1.log" || fail "$1: $2 was not refused ($3)" "$work/$1.log"; }
wanted() { [[ ${#chosen[@]} -eq 0 || " ${chosen[*]} " == *" $1 "* ]]; }

if wanted nothing; then
    visit nothing "wait 12000"
    titled nothing "nothing 0 0 0 0 0, the page stays"
    saved nothing
    grep -q "^voyager: download of" "$work/nothing.log" && fail "nothing: a download was made" "$work/nothing.log"
    echo "ok   204, 205 and answers of 0 bytes save nothing, in frames and as the page"
fi
if wanted untyped; then
    visit untyped "wait 12000"
    titled untyped "untyped text/html text/html text/plain image/png text/plain"
    saved untyped log.zip
    echo "ok   answers without a type are read by their first bytes; a ZIP file among them is saved as log.zip"
fi
if wanted frames; then
    visit frames "wait 9000" "pointer 640 420" "press 272" "release 272" "wait 7000"
    titled frames "frames made"
    titled frames "frames made again"
    for name in undisplayed pixel invisible beside; do
        refused frames "untouched-$name" "the frame is hidden"
        refused frames "touched-$name" "the frame is hidden"
    done
    refused frames untouched-seen "nobody has clicked"
    refused frames untouched-allowed "nobody has clicked"
    refused frames untouched-sandboxed "the frame is sandboxed"
    refused frames touched-sandboxed "the frame is sandboxed"
    saved frames touched-allowed.zip touched-seen.zip
    echo "ok   files sent to frames nobody asked for are refused, but to a seen one in a page that was clicked"
fi
if wanted click; then
    visit click "wait 9000" "pointer 640 420" "press 272" "release 272" "wait 4000"
    titled click clicked
    refused click sandboxed "the frame is sandboxed"
    saved click clicked.zip
    echo "ok   a click's download through a hidden frame is saved, through a sandboxed one refused"
fi
if wanted names; then
    visit names "wait 13000"
    titled names "names asked"
    saved names log.csv log.zip "release 1.2.zip" chosen.zip
    grep -q "The server has no content there (204)" "$work/names.log" || fail "names: the link to nothing is no failed download" "$work/names.log"
    echo "ok   names without an extension get their type's; a download of no content fails and leaves no file"
fi
