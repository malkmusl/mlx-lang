#!/usr/bin/env bash
# Video players made, sought and dropped while they decode, in Voyager on
# the compositor without a screen (projects/voyager/tests/players): two
# that play and seek at once, several dropped within a moment, frames and
# pages left with their players running, H.265 on the CPU's threads. The
# page must get through every round, without a crash report and without an
# end that says nothing.
#
# KIND `collected` (not among those run when none is said) counts the
# players' threads once the page's elements are collected: none may be left.
# It fails with an mlx-cc before CODEGEN_EPOCH 189, which leaves the members
# undestroyed when a destructor's body returns: WebCore's
# AttributeChangeInvalidation keeps its Ref<Element> then, and every element
# that got an attribute before it was in the page lives on, a video's player
# with its threads and its decoder among them.
#
#   tools/check_voyager_players.sh [--no-build] [--voyager PROGRAM] [--keep DIR] [--visits N] [KIND...]
#     (--voyager: that program checked instead, not built; --keep: the logs
#     kept in DIR; --visits: how often the page goes to itself, 2 when not
#     said; KIND: quick, dropped, two, frame, quality, hevc, again,
#     collected: those alone, a run for each)
# VOYAGER_ENVIRONMENT="NAME=VALUE ..." is set for Voyager alone (as
# MLX_LEAK_CHECK=1 or MLX_VIDEO_DECODER=cpu).
set -uo pipefail
# (No ad lists fetched from their server: tools/check_voyager_filters.sh.)
export VOYAGER_BLOCK_ADS=0 VOYAGER_BLOCK_TRACKERS=0

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
build=1
keep=""
visits=2
voyager=$repo_root/mlx-out/webkit/mlx/bin/voyager
kinds=()
while [[ $# -gt 0 ]]; do
    case $1 in
        --no-build) build=0 ;;
        --voyager) voyager=$(realpath "$2"); build=0; shift ;;
        --keep) keep=$2; shift ;;
        --visits) visits=$2; shift ;;
        -*) echo "FAIL unknown argument $1" >&2; exit 1 ;;
        *) kinds+=("$1") ;;
    esac
    shift
done
[[ ${#kinds[@]} -gt 0 ]] || kinds=(all)
work=$(mktemp -d)
server=""
cleanup() {
    [[ -n "$server" ]] && kill "$server" 2> /dev/null
    [[ -n "$keep" ]] && mkdir -p "$keep" && cp "$work"/*.log "$keep"/ 2> /dev/null
    rm -rf -- "$work"
}
trap cleanup EXIT
fail() { echo "FAIL $1" >&2; [[ -f "${2:-}" ]] && { grep -a "^voyager: title" "$2" | tail -2; grep -a -A 60 "crashed:" "$2" | cut -c1-240 | sed -n "1,70p"; tail -n 3 "$2"; } >&2; exit 1; }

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

(cd projects/voyager/tests && exec python3 -I -u -c '
import http.server
server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), http.server.SimpleHTTPRequestHandler)
print(server.server_address[1], flush=True)
server.serve_forever()') > "$work/port" 2> "$work/server.log" &
server=$!
for _ in $(seq 1 50); do [[ -s "$work/port" ]] && break; sleep 0.1; done
port=$(cat "$work/port")
[[ -n "$port" ]] || fail "the server did not start" "$work/server.log"

for kind in "${kinds[@]}"; do
    query="visits=$visits&rounds=12"
    [[ $kind == all ]] || query="$query&only=$kind"
    last="players done"
    [[ $kind == collected ]] && { query="visits=1&rounds=8&only=dropped&collect"; last="players collected"; }
    # The window closes long after the last round is wanted; the check
    # ends Voyager itself once the page says it is done.
    printf 'wait 170000\nclose\n' > "$work/script"
    cat > "$work/run" << END
#!/bin/sh
export HOME="$work/home" FONTCONFIG_FILE="$work/fonts.conf" XDG_DOWNLOAD_DIR="$work/downloads" VOYAGER_TRACE=1 MLX_WEBCORE_TRACE=1 ${VOYAGER_ENVIRONMENT:-}
"$voyager" "http://127.0.0.1:$port/players/index.html?$query" 2>> "$work/$kind.log" &
echo \$! > "$work/pid"
wait \$!
echo "voyager ended with status \$?" >> "$work/$kind.log"
END
    chmod +x "$work/run"
    rm -f "$work/pid"
    "$work/test-host" "host-$kind" "$work/us.xkb" "$work/script" > "$work/$kind-host.log" 2>&1 &
    host=$!
    for _ in $(seq 1 50); do [[ -S "$XDG_RUNTIME_DIR/host-$kind" ]] && break; sleep 0.1; done
    WAYLAND_DISPLAY="host-$kind" timeout 180 "$work/kepler" --verbose --renderer cpu --socket "nested-$kind" --run "$work/run" > "$work/$kind-compositor.log" 2>&1 &
    compositor=$!
    end=$((SECONDS + 170))
    done_=0
    while (( SECONDS < end )); do
        grep -aqx "voyager: title $last" "$work/$kind.log" 2> /dev/null && { done_=1; break; }
        grep -aq "^voyager ended" "$work/$kind.log" 2> /dev/null && break
        sleep 0.5
    done
    pid=$(cat "$work/pid" 2> /dev/null)
    threads=0
    memory=0
    kept=0
    if [[ $done_ -eq 1 ]]; then
        # The players are gone: so are their threads, within moments. (The
        # threads of a player, and the decoders' it started.)
        sleep 5
        threads=$(awk '/^Threads/ {print $2}' "/proc/$pid/status")
        memory=$(awk '/^VmRSS/ {print int($2 / 1024)}' "/proc/$pid/status")
        kept=$(cat /proc/"$pid"/task/*/comm 2> /dev/null | grep -c "Mlx \(video\|audio\)$")
        kill "$pid"
        for _ in $(seq 1 100); do grep -aq "^voyager ended" "$work/$kind.log" && break; sleep 0.1; done
    fi
    kill "$compositor" "$host" 2> /dev/null
    wait "$compositor" "$host" 2> /dev/null
    grep -aq "crashed:" "$work/$kind.log" && fail "$kind: Voyager crashed" "$work/$kind.log"
    [[ $done_ -eq 1 ]] || fail "$kind: the page did not get through its rounds" "$work/$kind.log"
    if [[ $kind == collected ]]; then
        [[ $kept -eq 0 ]] || fail "collected: $kept threads of players whose elements are gone"
        echo "ok   collected: 8 players dropped in 4 ways, and none of their threads left"
        continue
    fi
    echo "ok   $kind: $visits visits of 12 rounds, then $threads threads and $memory MB"
done
