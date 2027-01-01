#!/usr/bin/env bash
# Voyager's ad blocker (projects/voyager/README.md "Ads and trackers"):
#
#   1. projects/voyager/tests/filters.mlx and darkness.mlx: the lists' format,
#      what a rule says of an address, the switches in voyager.conf.
#   2. A page of a server of this script's, in the nested compositor
#      (tests/filters.html, whose title says what it got), with a list from
#      the same server (voyager.conf's block-lists): the list is fetched and
#      kept in the profile; loaded again, the page gets none of what the list
#      names (script, image, iframe, fetch, a redirect's end, a synchronous
#      XMLHttpRequest, a WebSocket, a beacon, a window), all of it known from
#      the server's side too, and what it hides is not shown; an exception's
#      script comes.
#   3. The shield clicked: the site is left alone, the page is whole.
#      Ctrl+Shift+A: no site's ads are blocked, and again they are.
#   4. block-ads = off: nothing is asked of a list's server.
#   5. What YouTube's pages are told is given to them without its ads (the
#      script blocklists.mlx has for them, here in the page itself).
#
#   tools/check_voyager_filters.sh [--voyager PROGRAM] [--keep DIR]
#     (Voyager built before: ./mlx build webkit-mlx-voyager. Under a
#     minute: the parts run at the same time.)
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
server=
cleanup() {
    [[ -n "$server" ]] && kill "$server" 2> /dev/null
    [[ -n "$keep" ]] && mkdir -p "$keep" && cp "$work"/*.log "$work"/*.ppm "$work"/*.script "$keep"/ 2> /dev/null
    rm -rf -- "$work"
}
trap cleanup EXIT
log=
fail() { [[ -n "$log" ]] && tail -60 "$log" >&2; echo "FAIL $1" >&2; exit 1; }
unset DBUS_SESSION_BUS_ADDRESS
export XDG_RUNTIME_DIR="$work/runtime"
mkdir -m 700 "$XDG_RUNTIME_DIR"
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

# 1
for test in filters darkness; do
    "$compiler" --quiet "projects/voyager/tests/$test.mlx" -o "$work/$test" || fail "tests/$test.mlx does not compile"
    "$work/$test" > "$work/$test.out" || { cat "$work/$test.out" >&2; fail "tests/$test.mlx"; }
done
echo "ok   the lists' rules and the switches in voyager.conf"

"$compiler" --quiet tools/wayland-test-host/main.mlx -o "$work/test-host" || fail "the test host does not compile"
"$compiler" --quiet projects/desktop/compositor/main.mlx -o "$work/kepler" || fail "the compositor does not compile"
"$work/filters" --script https://www.youtube.com/watch > "$work/youtube.js"
[[ -s "$work/youtube.js" ]] || fail "there is no script for YouTube"

cat > "$work/server.py" << 'SERVER'
import base64, hashlib, http.server, sys
page, youtube, log = open(sys.argv[1]).read(), open(sys.argv[2]).read(), open(sys.argv[3], "w", buffering=1)
LIST = """[Adblock Plus 2.0]
! The check's list.
/ads/*
@@/ads/allowed.js$script
/ads/popup.html$popup
##.ad-box
##.ad-kept
127.0.0.1##.own-ad
127.0.0.1#@#.ad-kept
"""
class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *_): pass
    def give(self, kind, text, status=200, more=()):
        data = text.encode()
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        for name, value in more: self.send_header(name, value)
        self.end_headers()
        self.wfile.write(data)
    def do_POST(self):
        self.rfile.read(int(self.headers.get("Content-Length", 0)))
        self.do_GET()
    def do_GET(self):
        who = self.path.partition("?")[2]
        path = self.path.partition("?")[0]
        print(path, who, file=log)
        if path == "/page.html": self.give("text/html", page)
        elif path == "/youtube.html": self.give("text/html", page.replace("/*FIRST*/", youtube).replace("/*SECOND*/", "var ytInitialPlayerResponse = {videoDetails: 1, adSlots: [1], adPlacements: [1]};"))
        elif path == "/inner.html": self.give("text/html", "<style>div{height:9px}</style><div id=a class=ad-box></div><script>shown = getComputedStyle(a).display !== 'none'</script>")
        elif path == "/still.html": self.give("text/html", "<!doctype html><style>div{height:90px}</style><div class=ad-box></div>")
        elif path == "/list.txt": self.give("text/plain", LIST)
        elif path == "/go": self.give("text/plain", "", 302, [("Location", "/ads/after")])
        elif path == "/ads/banner.js": self.give("text/javascript", "banner = 1")
        elif path == "/ads/allowed.js": self.give("text/javascript", "allowed = 1")
        elif path == "/ads/socket" and "Sec-WebSocket-Key" in self.headers:
            key = self.headers["Sec-WebSocket-Key"] + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
            self.send_response(101)
            self.send_header("Upgrade", "websocket")
            self.send_header("Connection", "Upgrade")
            self.send_header("Sec-WebSocket-Accept", base64.b64encode(hashlib.sha1(key.encode()).digest()).decode())
            self.end_headers()
            self.close_connection = True
        elif path == "/ads/pixel.svg": self.give("image/svg+xml", "<svg xmlns='http://www.w3.org/2000/svg' width='1' height='1'/>")
        elif path.endswith((".html", ".png")) or path.startswith(("/ads/", "/data")): self.give("text/html", "<body>here")
        else: self.give("text/plain", "none", 404)
server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
print(server.server_port, flush=True)
server.serve_forever()
SERVER
python3 -I "$work/server.py" projects/voyager/tests/filters.html "$work/youtube.js" "$work/server.log" > "$work/port" &
server=$!
for _ in $(seq 1 100); do [[ -s "$work/port" ]] && break; sleep 0.05; done
host=http://127.0.0.1:$(cat "$work/port")

# start NAME PAGE [LINE]: Voyager on the page in the nested compositor, with
# a profile of its own and LINE in its voyager.conf, played NAME.script.
start() {
    local name=$1 page=$2
    local home=$work/home-$name
    mkdir -p "$home/config/mlx"
    echo "color-scheme = light" > "$home/config/mlx/appearance.conf"
    { echo "block-lists = $host/list.txt"; echo "${3:-}"; } > "$home/config/mlx/voyager.conf"
    cat > "$work/$name.run" << RUN
#!/bin/sh
export VOYAGER_TRACE=1
exec "$voyager" "$host/$page" 2> "$work/$name.log"
RUN
    chmod +x "$work/$name.run"
    (
        export HOME=$home XDG_CONFIG_HOME=$home/config XDG_STATE_HOME=$home/state XDG_DATA_HOME=$home/data XDG_CACHE_HOME=$home/cache
        "$work/test-host" "host-$name" "$work/us.xkb" "$work/$name.script" > "$work/$name-host.log" 2>&1 &
        host_pid=$!
        for _ in $(seq 1 100); do [[ -S "$XDG_RUNTIME_DIR/host-$name" ]] && break; sleep 0.05; done
        WAYLAND_DISPLAY="host-$name" timeout 90 "$work/kepler" --verbose --renderer cpu --size 1600x1000 --socket "nested-$name" --run "$work/$name.run" > "$work/$name-compositor.log" 2>&1
        wait "$host_pid"
    ) &
}
reload() { echo "down 29"; echo "down 19"; echo "up 19"; echo "up 29"; }
all_sites() { echo "down 29"; echo "down 42"; echo "down 30"; echo "up 30"; echo "up 42"; echo "up 29"; }
enter() { echo "down 28"; echo "up 28"; }
# (The shield is the toolbar's last button, as the window opens there.)
shield="1437 43"
{
    echo "wait 9000"; reload; echo "wait 3000"; enter; echo "wait 1000"
    echo "pointer $shield"; echo "wait 1500"; echo "shot $work/tip.ppm"; echo "press 272"; echo "release 272"; echo "wait 3500"; echo "shot $work/alone.ppm"
    enter; echo "wait 2000"; echo "close"
} > "$work/site.script"
{ echo "wait 9000"; all_sites; echo "wait 3500"; all_sites; echo "wait 3500"; echo "close"; } > "$work/all.script"
{ echo "wait 9000"; echo "close"; } > "$work/off.script"
{ echo "wait 9000"; reload; echo "wait 3000"; echo "close"; } > "$work/youtube.script"
start site "page.html?site"
start all "page.html?all"
start off "page.html?off" "block-ads = off"
start youtube "youtube.html?youtube"
wait $(jobs -p | grep -vx "$server")

whole="script1 allowed1 image1 frame1 fetch1 redirect1 plain1 sync1 socket1 beacon1 generic1 own1 kept1 inner1 still1"
without="script0 allowed1 image0 frame0 fetch0 redirect0 plain1 sync0 socket0 beacon0 generic0 own0 kept1 inner0 still0"
# titles NAME: what the page said it got, load by load.
titles() { sed -n 's/^voyager: title filters: *//p' "$work/$1.log"; }
# 2
log=$work/site.log
grep -q "^voyager: list $host/list.txt kept" "$log" || fail "the list was not fetched and kept"
[[ -s $(find "$work/home-site" -path '*filters/127-0-0-1-*-list.txt' -print -quit) ]] || fail "the list is not in the profile"
titles site > "$work/site.titles"
# (The first load may come before the list; the last of these is the reload.)
said=$(sed -n '/^no window$/q;p' "$work/site.titles" | tail -1)
[[ "$said" == "$without"* ]] || fail "the page with its ads blocked says $said"
grep -qx "no window" "$work/site.titles" || fail "a window for an ad was opened"
echo "ok   a page gets none of what the list names"
# 3
said=$(sed -n '/^no window$/,$p' "$work/site.titles" | sed -n 2p)
[[ "$said" == "$whole"* ]] || fail "the page of a site left alone says $said"
grep -qx "voyager: tab 1 title filters: a window" "$log" || fail "a site left alone cannot open a window"
[[ "$(sed -n '/^\[block-ads\]/{n;p}' "$work/home-site/config/mlx/voyager.conf")" == "127.0.0.1 = off" ]] || fail "voyager.conf does not keep the site"
log=$work/all.log
titles all > "$work/all.titles"
[[ "$(tail -2 "$work/all.titles" | sed -n 1p)" == "$whole"* ]] || fail "Ctrl+Shift+A did not stop the blocking"
[[ "$(tail -1 "$work/all.titles")" == "$without"* ]] || fail "Ctrl+Shift+A did not begin it again"
echo "ok   the shield leaves one site alone, Ctrl+Shift+A all"
# 4
log=$work/off.log
[[ "$(titles off | tail -1)" == "$whole"* ]] || fail "block-ads = off blocks"
! grep -q "^voyager: list " "$log" || fail "block-ads = off fetches a list"
[[ "$(grep -c '^/list.txt' "$work/server.log")" == 3 ]] || fail "the list was asked for $(grep -c '^/list.txt' "$work/server.log") times by three windows"
echo "ok   block-ads = off: nothing blocked, no list asked for"
# 5
log=$work/youtube.log
[[ "$(titles youtube | tail -1)" == "$without player1 first1 pixel0 data1" ]] || fail "YouTube's page is told of ads: $(titles youtube | tail -1)"
[[ "$(titles off | tail -1)" == "$whole player3 first0 pixel1 data1" ]] || fail "another page is told less: $(titles off | tail -1)"
echo "ok   YouTube's pages are told of no ads"
echo "all checks passed"
