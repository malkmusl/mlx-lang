#!/usr/bin/env bash
# Voyager's blocker of ads and trackers (projects/voyager/README.md "Ads and
# trackers"):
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
#   6. A site led to from another, which it embeds (tests/trackers.html): the
#      link says nothing of who followed it, the tracker's script does not
#      come, the embedded site finds nothing it left elsewhere (cookies,
#      local storage, a database) and elsewhere nothing it left here, here it
#      finds that again; it hears the page's site, not its address, and that
#      the user does not want to be followed. SameSite cookies go where they
#      belong. The eye clicked: that site is left alone; Ctrl+Shift+P: no
#      site's trackers are blocked. block-trackers = off: all of it is as the
#      pages wanted it.
#   7. Where a link leads and what goes with it: an address typed loses its
#      trackers' names before it is asked for the first time; a site that
#      sends its page on to itself with such a name keeps it; one that sends
#      on to another site does not. A link of the site's own opened in a tab
#      behind (the middle button) is the site's own: its SameSite=Strict
#      cookies go with it, and where it comes from, if the link does not say
#      otherwise (rel=noreferrer). Trackers blocked again with Ctrl+Shift+P:
#      their list is fetched then.
#
#   tools/check_voyager_filters.sh [--voyager PROGRAM] [--keep DIR]
#     (Voyager built before: ./mlx build webkit-mlx-voyager. About a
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
import base64, hashlib, http.server, json, sys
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
TRACKERS = """[Adblock Plus 2.0]
! The check's list of trackers.
/track/*
"""
LINKS = """<!doctype html><title>links</title><style>a{position:fixed;left:0;right:0;height:33%;background:#dde}</style>
<a href="/says?own" style="top:0">own</a><a href="/says?silent" rel="noreferrer" style="top:33%">silent</a><a href="/out" style="top:66%">out</a>"""
tests = sys.argv[1].rpartition("/")[0]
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
        elif path == "/trackers.txt": self.give("text/plain", TRACKERS)
        elif path == "/track/first.js": self.give("text/javascript", "tracked = 1")
        elif path == "/heard.json":
            heard = json.dumps({name.lower(): value for name, value in self.headers.items()})
            self.give("application/json", heard, 200, [("Access-Control-Allow-Origin", self.headers.get("Origin", "*")), ("Access-Control-Allow-Credentials", "true")])
        elif path.startswith("/trackers"):
            # (Two sites, one server: the other one's address.)
            mine, _, port = self.headers["Host"].rpartition(":")
            other = "http://%s:%s" % ("localhost" if mine == "127.0.0.1" else "127.0.0.1", port)
            cookies = []
            if path == "/trackers-other.html" and who != "back":
                cookies = ["own=1; Max-Age=3600", "lax=1; Max-Age=3600; SameSite=Lax", "strict=1; Max-Age=3600; SameSite=Strict", "hidden=server; Max-Age=3600; HttpOnly"]
            text = open(tests + path).read().replace("OTHER", other).replace("COOKIE", self.headers.get("Cookie", ""))
            self.give("text/html", text, 200, [("Set-Cookie", cookie) for cookie in cookies])
        elif path == "/links.html":
            # (As sites do that count their visitors by their own addresses.)
            if "utm_source" not in who: self.give("text/plain", "", 302, [("Location", "/links.html?utm_source=direct")])
            else: self.give("text/html", LINKS, 200, [("Set-Cookie", "strict=1; SameSite=Strict")])
        elif path == "/out": self.give("text/plain", "", 302, [("Location", "http://localhost:%s/says?other&gclid=7" % self.headers["Host"].rpartition(":")[2])])
        elif path == "/says":
            print("said", who, self.headers.get("Cookie"), self.headers.get("Referer"), file=log)
            self.give("text/html", "<title>says</title>")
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
    { echo "block-lists = $host/list.txt"; echo "tracker-lists = $host/trackers.txt"; echo "${3:-}"; } > "$home/config/mlx/voyager.conf"
    cat > "$work/$name.run" << RUN
#!/bin/sh
export VOYAGER_TRACE=1
exec "$voyager" "$([[ $page == http* ]] && echo "$page" || echo "$host/$page")" 2> "$work/$name.log"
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
all_trackers() { echo "down 29"; echo "down 42"; echo "down 25"; echo "up 25"; echo "up 42"; echo "up 29"; }
# (The eye is the toolbar's last button, as the window opens there, the
# shield the one before it.)
eye="1437 43"
shield="1400 43"
{
    echo "wait 9000"; reload; echo "wait 3000"; enter; echo "wait 1000"
    echo "pointer $shield"; echo "wait 1500"; echo "shot $work/tip.ppm"; echo "press 272"; echo "release 272"; echo "wait 3500"; echo "shot $work/alone.ppm"
    enter; echo "wait 2000"; echo "close"
} > "$work/site.script"
{ echo "wait 9000"; all_sites; echo "wait 3500"; all_sites; echo "wait 3500"; echo "close"; } > "$work/all.script"
{ echo "wait 9000"; echo "close"; } > "$work/off.script"
{ echo "wait 9000"; reload; echo "wait 3000"; echo "close"; } > "$work/youtube.script"
{
    echo "wait 16000"; echo "pointer $eye"; echo "wait 1500"; echo "shot $work/eye.ppm"; echo "press 272"; echo "release 272"; echo "wait 4000"
    echo "press 272"; echo "release 272"; echo "wait 4000"; all_trackers; echo "wait 4000"; echo "close"
} > "$work/trackers.script"
{ echo "wait 16000"; all_trackers; echo "wait 4000"; echo "close"; } > "$work/followed.script"
{
    echo "wait 6000"
    for y in 250 520 850; do echo "pointer 800 $y"; echo "wait 300"; echo "press 274"; echo "release 274"; echo "wait 2000"; done
    echo "close"
} > "$work/links.script"
other=http://localhost:${host##*:}
start trackers "$other/trackers-other.html"
start followed "$other/trackers-other.html" "block-trackers = off"
start links "links.html?gclid=3"
start site "page.html?site"
start all "page.html?all"
start off "page.html?off" "block-ads = off"$'\n'"block-trackers = off"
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
[[ "$(grep -c '^/list.txt' "$work/server.log")" == 6 ]] || fail "the list was asked for $(grep -c '^/list.txt' "$work/server.log") times by six windows"
[[ "$(grep -c '^/trackers.txt' "$work/server.log")" == 6 ]] || fail "the trackers' list was asked for $(grep -c '^/trackers.txt' "$work/server.log") times by six windows"
echo "ok   both off: nothing blocked, no list asked for"
# 5
log=$work/youtube.log
[[ "$(titles youtube | tail -1)" == "$without player1 first1 pixel0 data1" ]] || fail "YouTube's page is told of ads: $(titles youtube | tail -1)"
[[ "$(titles off | tail -1)" == "$whole player3 first0 pixel1 data1" ]] || fail "another page is told less: $(titles off | tail -1)"
echo "ok   YouTube's pages are told of no ads"
# 6
log=$work/trackers.log
said=$(sed -n 's/^voyager: title trackers: *//p' "$log")
apart="tracker0 named0 kept1 gpc1 screen1 noise1 steady1 whole0 site1 asked1 ownSent0 laxSent0 ownRead0 ownStored0 ownBase0"
known="tracker1 named0 kept1 gpc0 screen0 noise0 steady1 whole1 site1 asked0 ownSent1 laxSent0 ownRead1 ownStored1 ownBase0"
line() { sed -n "$1p" <<< "$said"; }
[[ "$(line 1)" == "$apart hereSent0 hereStored0 hereBase0 laxHere0 from0" ]] || fail "a page and a site embedded in it know of each other: $(line 1)"
[[ "$(line 2)" == "back own1 lax1 strict0 strictRead1 hidden1 here0" ]] || fail "the other site by itself: $(line 2)"
[[ "$(line 3)" == "$apart hereSent1 hereStored1 hereBase1 laxHere0 from0" ]] || fail "what the embedded site left there is not there again: $(line 3)"
! grep -qx '/ping keep=1&back' "$work/server.log" || fail "an <a ping> was sent"
python3 -I - "$work/home-trackers" << 'STORED' || fail "the profile does not keep the stores apart"
import pathlib, sqlite3, sys
home = pathlib.Path(sys.argv[1])
file = next(home.rglob("cookies.sqlite"))
rows = sqlite3.connect(f"file:{file}?mode=ro", uri=True).execute("SELECT name, host, site FROM moz_partitioned").fetchall()
# (One for its own site only is not taken there; the script's `hidden` is not
# the server's, which it may not write over and cannot know of.)
assert sorted(rows) == [("here", "localhost", "127.0.0.1"), ("hidden", "localhost", "127.0.0.1")], rows
assert [one.parent.name for one in home.rglob("LocalStorage/*/*.localstorage")] == ["127.0.0.1"], list(home.rglob("*.localstorage"))
STORED
echo "ok   a site embedded in another's page does not know the user from elsewhere, nor from a link"
[[ "$(line 4)" == "$known "*" from1" ]] || fail "the page of a site left alone says $(line 4)"
[[ "$(line 5)" == "$apart "* ]] || fail "the eye clicked again did not begin it again: $(line 5)"
[[ "$(line 6)" == "$known "* ]] || fail "Ctrl+Shift+P did not stop it: $(line 6)"
log=$work/followed.log
said=$(sed -n 's/^voyager: title trackers: *//p' "$log")
[[ "$(line 1)" == "${known/named0/named1} hereSent0 hereStored0 hereBase0 laxHere0 from1" ]] || fail "block-trackers = off blocks: $(line 1)"
[[ "$(line 2)" == "back own1 lax1 strict0 strictRead1 hidden1 here1" ]] || fail "block-trackers = off, the other site by itself: $(line 2)"
grep -q '^/ping keep=1&back&fbclid' "$work/server.log" || fail "block-trackers = off sends no <a ping>"
echo "ok   the eye leaves one site alone, Ctrl+Shift+P and block-trackers = off all"
# 7
grep -q "^voyager: list $host/trackers.txt kept" "$log" || fail "trackers blocked again with Ctrl+Shift+P: their list is not fetched"
log=$work/links.log
[[ "$(grep '^/links.html' "$work/server.log")" == "/links.html "$'\n'"/links.html utm_source=direct" ]] || fail "a typed address, and a page sent on to itself: $(grep '^/links.html' "$work/server.log")"
said=$(grep '^said ' "$work/server.log" | sort)
[[ "$said" == "said other None $host/"$'\n'"said own strict=1 $host/links.html?utm_source=direct"$'\n'"said silent strict=1 None" ]] || fail "links opened in tabs behind: $said"
echo "ok   addresses are made plain between sites only, a tab behind is asked for as the link is"
echo "all checks passed"
