#!/usr/bin/env bash
# The Mlx port of WebKit, M6 (projects/webkit/PORT.md): pages over http
# and https. tools/http-test-server (Mlx, std.net) serves
# projects/webkit/tests/network/site on 127.0.0.1 with paths of its own (a
# redirect chain, cookies set and echoed, a form's POST echoed, JSON, gzip
# and chunked responses, a WebSocket echo); webcore-dump --text loads each
# page of projects/webkit/tests/network/pages.txt over http and prints its
# URL, title and text, which the page's scripts write what they saw into
# (cookies, fetch and XMLHttpRequest results, the WebSocket's messages);
# the output, its port written PORT, must be expected/NAME.txt.
#
# https: the same server serves the same over TLS 1.3 (std.tls.server) on a
# second port, with a certificate signed by a test root it makes at start
# (tools/http-test-server/certs.mlx: std.asn1, Ed25519) and writes as PEM;
# webcore-dump trusts that root through MLXWEB_CA_FILE. Pages whose path
# is written https:/PATH come that way (wss: for their WebSockets); then,
# without the root, the page must not come.
#
# Through a proxy: the server's third port tunnels by CONNECT (each tunnel
# noted in its requests.log); with https_proxy set to it, the https pages
# and their WebSocket come as before, each connection through a tunnel
# (the port's proxy.mlx, std.http.proxy).
#
# Internal schemes (the port's MlxSchemeHandler, Voyager's voyager:):
# pages whose name starts with "scheme" run with webcore-dump --scheme test,
# which serves test://page and lists what the scheme was asked. An http
# page (site/scheme.html) must reach it in no way (fetch, XMLHttpRequest,
# an image, a script, a style sheet, an iframe, a redirect, a link, a form,
# location: none asked); the scheme's own page (a path written test:...,
# loaded as it is) loads and fetches its own URLs, a 404 among them.
#
# Downloads and uploads (M7, PORT.md "Downloads", "Uploads"): pages named
# download* run with --downloads DIR of their own (a partial file
# NAME.download never left there): site/download.html's
# links (a download attribute twice: the second file kept apart as
# "note (1).txt"; a Blob's URL; a data: URL; then /download/attachment,
# Content-Disposition: attachment) and site/download-type.html
# (application/octet-stream, which no frame shows) land there, and the
# files are listed after the text with what is in them. Pages named
# upload* answer the page's file chooser with uploads/upload-a.txt (and
# upload-b.txt where it takes several: --upload): a form sent as
# multipart/form-data (the server's echo shows the file's part, its
# name, type and bytes), several files at once, and a script's
# File, FileReader, Blob.slice and a FormData of the file fetched.
#
# What a profile keeps (M7, PORT.md "Network"): webcore-dump runs twice
# with the same --profile. The HTTP cache on disk: site/cache.html fetches
# a response fresh for an hour (max-age), one validated each time (an ETag,
# no-cache) and one never stored (no-store), and shows what the server saw
# (/cache/requests: the server notes every request); the second run gets
# the first from the disk with no request, revalidates the second (a 304)
# and fetches the third again (expected/cache-first.txt,
# cache-second.txt). The cookie jar: site/persist-set.html is sent a
# cookie for a day, one for a second and a session cookie; two seconds
# later persist-read.html, in a second run, sends only the first
# (cookies-set.txt, cookies-kept.txt).
#
# Much memory (site/grown.html, PORT.md "Images"): a page that holds 3.25 GB
# while the process's memory is looked at each second does not end the
# browser. (It needs a machine with that much to spare.)
#
# Many requests (crowd.html, PORT.md "Network"): tools/http-test-server's
# crowd.mlx serves it over HTTP/1.1 (page crowd) and over HTTP/2 (page
# crowd-http2) with the servers of std.http.engine's tests: three hundred
# scripts, then sixty short answers while an endless one is read, which is
# aborted. The server's counters are in the text: HTTP/1.1 had six
# connections at most, HTTP/2 one, on which the aborted stream was
# cancelled.
#
#   tools/check_webkit_mlx_network.sh [--no-build] [PAGE...]
set -uo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
network=projects/webkit/tests/network
fail() { echo "FAIL $1" >&2; exit 1; }
build=1
chosen=()
while [[ $# -gt 0 ]]; do
    case $1 in
        --no-build) build=0 ;;
        -*) fail "unknown argument $1" ;;
        *) chosen+=("$1") ;;
    esac
    shift
done

work=$(mktemp -d /tmp/mlx-webkit-network.XXXXXX)
server_pid=
crowd_pid=
cleanup() {
    [[ -n "$server_pid" ]] && kill -- -"$server_pid" 2> /dev/null
    [[ -n "$crowd_pid" ]] && kill -- -"$crowd_pid" 2> /dev/null
    [[ -n "${MLX_NETWORK_KEEP:-}" ]] && mkdir -p "$MLX_NETWORK_KEEP" && cp "$work"/*.txt "$MLX_NETWORK_KEEP"/ 2> /dev/null
    rm -rf -- "$work"
}
trap cleanup EXIT

if [[ $build -eq 1 ]]; then
    ./mlx build libc webkit-mlx-port webkit-mlx-webcore-dump > "$work/build.log" 2>&1 || { tail -20 "$work/build.log"; fail "./mlx build"; }
    echo "ok   ./mlx build libc webkit-mlx-port webkit-mlx-webcore-dump"
fi
program=$repo_root/mlx-out/webkit/mlx/bin/webcore-dump
[[ -x "$program" ]] || fail "$program is missing"
mlx-out/bin/compiler/mlx4 --quiet tools/http-test-server/main.mlx -o "$work/http-test-server" || fail "tools/http-test-server does not compile"

serif=$(find /usr/share/fonts /usr/local/share/fonts -name LiberationSerif-Regular.ttf 2> /dev/null | to_end head -1)
[[ -n "$serif" ]] || fail "no Liberation fonts (LiberationSerif-Regular.ttf) in /usr/share/fonts"
cat > "$work/fonts.conf" << EOF
<?xml version="1.0"?>
<fontconfig>
    <dir>$(dirname "$serif")</dir>
    <include>$repo_root/projects/webkit/tests/layout/fonts.conf</include>
</fontconfig>
EOF
mkdir -p "$work/home"

# The server, in a process group of its own (its children serve the
# connections).
setsid "$work/http-test-server" "$repo_root/$network/site" "$work/ca.pem" > "$work/port" 2> "$work/server.log" &
server_pid=$!
for _ in $(seq 1 50); do [[ $(wc -l < "$work/port") -ge 3 ]] && break; sleep 0.1; done
port=$(sed -n 1p "$work/port")
tls_port=$(sed -n 2p "$work/port")
proxy_port=$(sed -n 3p "$work/port")
[[ -n "$port" && -n "$tls_port" && -n "$proxy_port" && -s "$work/ca.pem" ]] || fail "the test server did not start: $(cat "$work/server.log")"
echo "ok   the test server listens on 127.0.0.1:$port (http), :$tls_port (https) and :$proxy_port (a CONNECT proxy)"

dump() {
    local url=$1
    shift
    env -i HOME="$work/home" FONTCONFIG_FILE="$work/fonts.conf" ${trusted:+MLXWEB_CA_FILE=$work/$root} ${proxied:+https_proxy=http://127.0.0.1:$proxy_port} timeout 120 "$program" --timeout 60 --text "$@" "$url" 2> "$work/err.txt"
}

failed=0
passed=0
trusted=1
root=ca.pem
proxied=
while read -r name path wait; do
    case $name in "#"*|"") continue ;; esac
    if [[ ${#chosen[@]} -gt 0 ]] && [[ ! " ${chosen[*]} " == *" $name "* ]]; then continue; fi
    url="http://127.0.0.1:$port$path"
    [[ $path == https:* ]] && url="https://127.0.0.1:$tls_port${path#https:}"
    [[ $path == test:* ]] && url=$path
    scheme=()
    [[ $name == scheme* ]] && scheme=(--scheme test)
    extra=()
    saved=""
    if [[ $name == download* ]]; then
        saved=$work/downloads-$name
        rm -rf -- "$saved"
        extra=(--downloads "$saved")
    fi
    case $name in
        download-large) extra+=(--download-pause-at 1048576) ;;
        download-cancel) extra+=(--download-cancel-at 1048576) ;;
        upload) extra=(--upload "$network/uploads/upload-a.txt") ;;
        grown) extra=(--memory-poll 1) ;;
        upload-*) extra=(--upload "$network/uploads/upload-a.txt" --upload "$network/uploads/upload-b.txt") ;;
    esac
    dump "$url" "${scheme[@]}" "${extra[@]}" ${wait:+--wait-title "$wait"} | sed -e "s/127\.0\.0\.1:\($port\|$tls_port\)/127.0.0.1:PORT/g" -e 's/WebKitFormBoundary[A-Za-z0-9]*/WebKitFormBoundary/g' -e 's/[[:space:]]*$//' > "$work/$name.txt"
    if [[ -n "$saved" ]]; then
        for file in "$saved"/*; do
            [[ -f "$file" ]] || continue
            if [[ $(stat -c %s "$file") -gt 4096 ]]; then
                echo "saved $(basename "$file"): $(stat -c %s "$file") bytes, cksum $(cksum < "$file" | cut -d' ' -f1)" >> "$work/$name.txt"
            else
                echo "saved $(basename "$file"): $(cat "$file")" >> "$work/$name.txt"
            fi
        done
    fi
    if cmp -s "$work/$name.txt" "$network/expected/$name.txt"; then
        passed=$(( passed + 1 ))
        echo "PASS $name ($path)"
    else
        failed=$(( failed + 1 ))
        echo "FAIL $name ($path):"
        diff "$network/expected/$name.txt" "$work/$name.txt" | to_end head -10 | sed 's/^/     /'
        grep -v '^  ' "$work/err.txt" | tail -2 | sed 's/^/     /'
    fi
done < "$network/pages.txt"

# Without the test root the https server's chain does not verify: no page.
if [[ ${#chosen[@]} -eq 0 ]]; then
    trusted=
    dump "https://127.0.0.1:$tls_port/secure.html" > "$work/untrusted.txt"
    if grep -q "^title secure" "$work/untrusted.txt"; then
        failed=$(( failed + 1 ))
        echo "FAIL untrusted (https): a chain of an unknown root was taken"
    else
        passed=$(( passed + 1 ))
        echo "PASS untrusted (https: a chain of an unknown root is refused)"
    fi
fi

# Through the proxy: an https page (wss: for its WebSocket) as it comes
# direct, and the tunnels the proxy opened to the TLS port for it (at
# least one for the page, two with its WebSocket).
tunnels() { local n; n=$(grep -c "^CONNECT 127\.0\.0\.1:$tls_port " "$work/requests.log" 2> /dev/null); echo "${n:-0}"; }
proxy_page() { # NAME PATH LEAST [WAIT]
    local name=$1 path=$2 least=$3 wait=${4:-} before opened
    before=$(tunnels)
    dump "https://127.0.0.1:$tls_port$path" ${wait:+--wait-title "$wait"} | sed -e "s/127\.0\.0\.1:$tls_port/127.0.0.1:PORT/g" -e 's/[[:space:]]*$//' > "$work/proxy-$name.txt"
    opened=$(( $(tunnels) - before ))
    if cmp -s "$work/proxy-$name.txt" "$network/expected/$name.txt" && [[ $opened -ge $least ]]; then
        passed=$(( passed + 1 ))
        echo "PASS proxy-$name (https_proxy: $opened tunnels by CONNECT)"
    else
        failed=$(( failed + 1 ))
        echo "FAIL proxy-$name (https_proxy: $opened tunnels by CONNECT, at least $least wanted):"
        diff "$network/expected/$name.txt" "$work/proxy-$name.txt" | to_end head -10 | sed 's/^/     /'
        grep -v '^  ' "$work/err.txt" | tail -2 | sed 's/^/     /'
    fi
}
if [[ ${#chosen[@]} -eq 0 ]]; then
    trusted=1
    proxied=1
    proxy_page secure /secure.html 1
    proxy_page secure-websocket /websocket.html 2 "websocket done"
    proxied=
fi

# The output in $work/NAME.txt against what is expected.
compare() { # NAME WHAT
    if cmp -s "$work/$1.txt" "$network/expected/$1.txt"; then
        passed=$(( passed + 1 ))
        echo "PASS $1 ($2)"
    else
        failed=$(( failed + 1 ))
        echo "FAIL $1 ($2):"
        diff "$network/expected/$1.txt" "$work/$1.txt" | to_end head -10 | sed 's/^/     /'
        grep -v '^  ' "$work/err.txt" | tail -2 | sed 's/^/     /'
    fi
}

# Many requests at once over HTTP/1.1 and HTTP/2, each from a server that
# counts what it is asked.
crowd_page() { # NAME LINE SCHEME
    local name=$1 crowd_port ports=$work/crowd-$1.port
    if [[ ${#chosen[@]} -gt 0 ]] && [[ ! " ${chosen[*]} " == *" $name "* ]]; then return; fi
    root=crowd.pem
    setsid "$work/http-crowd-server" "$repo_root/$network/crowd.html" "$work/$root" > "$ports" 2> "$work/crowd.log" &
    crowd_pid=$!
    for _ in $(seq 1 50); do [[ $(wc -l < "$ports") -ge 2 ]] && break; sleep 0.1; done
    crowd_port=$(sed -n "$2p" "$ports")
    [[ -n "$crowd_port" ]] || fail "the crowd server did not start: $(cat "$work/crowd.log")"
    dump "$3://127.0.0.1:$crowd_port/page" --wait-title "crowd done" | sed -e "s/127\.0\.0\.1:$crowd_port/127.0.0.1:PORT/g" -e 's/[[:space:]]*$//' > "$work/$name.txt"
    kill -- -"$crowd_pid" 2> /dev/null
    wait "$crowd_pid" 2> /dev/null
    crowd_pid=
    root=ca.pem
    compare "$name" "three hundred files, sixty answers beside an endless one, an abort"
}
if [[ ${#chosen[@]} -eq 0 || " ${chosen[*]} " == *" crowd"* ]]; then
    mlx-out/bin/compiler/mlx4 --quiet tools/http-test-server/crowd.mlx -o "$work/http-crowd-server" || fail "tools/http-test-server/crowd.mlx does not compile"
    trusted=1
    crowd_page crowd 1 http
    crowd_page crowd-http2 2 https
fi

# Two runs of one profile each: the HTTP cache, the cookies, the
# downloads' list (a POST's attachment downloaded, then listed by the
# second run, which downloads nothing).
persist() { # NAME PATH PROFILE [WAIT [OPTION...]]
    local name=$1 path=$2 profile=$3 wait=${4:-}
    shift 4 2> /dev/null || shift $#
    dump "http://127.0.0.1:$port$path" --profile "$work/$profile" ${wait:+--wait-title "$wait"} "$@" | sed -e "s/127\.0\.0\.1:$port/127.0.0.1:PORT/g" -e 's/[[:space:]]*$//' > "$work/$name.txt"
}
if [[ ${#chosen[@]} -eq 0 ]]; then
    trusted=1
    persist cache-first /cache.html profile-cache "cache done"
    compare cache-first "the HTTP cache: a first run stores"
    persist cache-second /cache.html profile-cache "cache done"
    compare cache-second "the HTTP cache: a second run of the profile: max-age from the disk, a 304, no-store fetched"
    persist cookies-set /persist-set.html profile-cookies
    compare cookies-set "cookies: a day's, a second's and a session's set"
    sleep 2
    persist cookies-kept /persist-read.html profile-cookies
    compare cookies-kept "cookies: a second run of the profile sends the day's only"
    persist downloads-first /download-post.html profile-downloads "" --downloads "$work/downloads-profile"
    compare downloads-first "downloads: a first run downloads"
    persist downloads-kept /index.html profile-downloads "" --downloads "$work/downloads-profile"
    compare downloads-kept "downloads: a second run of the profile lists what the first downloaded"
fi

echo "check_webkit_mlx_network.sh: $passed of $(( passed + failed )) pass"
[[ $failed -eq 0 ]] || fail "$failed failed"
echo "check_webkit_mlx_network.sh: all checks passed"
