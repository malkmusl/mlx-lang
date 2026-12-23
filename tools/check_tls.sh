#!/usr/bin/env bash
# std.tls against OpenSSL's s_server on this machine (no network beyond
# 127.0.0.1): tools/tls-test/client.mlx connects to a server per case,
# with the certificates tools/tls-test/make_certs.sh makes (an RSA root,
# a P-256 intermediate, RSA, P-256, P-384 and Ed25519 servers), and
# prints what was negotiated, the chain's flags and the server's page;
# each case checks those lines, and the page s_server writes (which says
# what OpenSSL saw: "New, TLSv1.3, Cipher is ...").
#
#   - TLS 1.3 with each suite, each kind of server key (RSA-PSS, ECDSA
#     P-256 and P-384, Ed25519), X25519 and, through a HelloRetryRequest,
#     P-256 and P-384; the client's secrets compared with the server's key
#     log (NSS format);
#   - TLS 1.2 with ECDHE-ECDSA and ECDHE-RSA, AES-GCM and ChaCha20, on
#     X25519, P-256 and P-384, the extended master secret compared with
#     the server's;
#   - ALPN, a server asking for a client certificate, a megabyte file in
#     many records;
#   - chains that do not verify: another name (BAD_IDENTITY, 2), an
#     unknown authority (UNKNOWN_CA, 1), a time after the certificate's
#     (EXPIRED, 8), refused unless accepted;
#   - chains as big sites send them (make_certs.sh's world/): the root's
#     copy cross-signed by an older root after the intermediate (Google's
#     GTS Root R1 by GlobalSign), expired, with the old root, or only the
#     old root trusted; ECDSA P-256 and P-384 and RSA 4096 certificates,
#     PKCS #1 v1.5, RSA-PSS and ECDSA signatures; the chain out of order
#     with an unrelated certificate; the intermediate left out (refused
#     by a client that fetches no issuer); TLS 1.3-only and 1.2-only
#     servers on X25519 and P-256 (a HelloRetryRequest), a version not in
#     common (the alert named); a wildcard, 283 names, addresses; a clock
#     not set. The reasons as tls.explainCertificate words them;
#   - a server that sends only its own certificate, which names where
#     its issuer's is offered (authorityInfoAccess, caIssuers), and a
#     client that fetches it (tls.setIssuerFetcher with std.http.issuers;
#     the client's --aia), from tools/tls-test/issuers.mlx on 127.0.0.1,
#     whose requests are checked: the issuer found (DER, PEM, a PKCS #7,
#     behind a redirect), nothing asked without the switch or when the
#     chain is whole; missing, too large, slow, another certificate, a
#     certificate that names its own address again, a redirect in a
#     circle, an https:// address and one with a user and password
#     (neither asked), an address nearer than the server's (the client's
#     --far: not asked), each refused with its reason; the fetched
#     intermediate trusted for nothing when its root is not;
#   - wget (projects/wget, std.http.client) saying why the handshake
#     failed: the authority not trusted, named; the server's alert; and
#     fetching a missing intermediate with no change of its own;
#   - the other way round, openssl's s_client against std.tls.server
#     (tools/tls-test/server.mlx): both suites, the protocol the server
#     likes best, none in common (its alert), and its tickets taken back.
#
# Skips (exit 0) when openssl is not installed.
#
#   tools/check_tls.sh
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
if ! command -v openssl > /dev/null; then
    echo "skip std.tls against s_server: no openssl"
    exit 0
fi
work=$(mktemp -d "$repo_root/mlx-out/check-tls.XXXXXX")
server_pid=
issuers_pid=
cleanup() {
    if [[ -n "$server_pid" ]]; then kill "$server_pid" 2> /dev/null || true; fi
    if [[ -n "$issuers_pid" ]]; then kill "$issuers_pid" 2> /dev/null || true; fi
    rm -rf -- "$work"
}
trap cleanup EXIT
failures=0

compiler=$(tools/ensure_compiler.sh)
"$compiler" --quiet tools/tls-test/client.mlx -o "$work/client" || { echo "FAIL tools/tls-test/client.mlx does not compile"; exit 1; }
"$compiler" --quiet tools/tls-test/issuers.mlx -o "$work/issuers" || { echo "FAIL tools/tls-test/issuers.mlx does not compile"; exit 1; }
"$compiler" --quiet tools/tls-test/server.mlx -o "$work/server" || { echo "FAIL tools/tls-test/server.mlx does not compile"; exit 1; }
"$compiler" --quiet projects/wget/main.mlx -o "$work/wget" || { echo "FAIL projects/wget/main.mlx does not compile"; exit 1; }
certs=$work/certs
# The issuers' server first: the certificates name its port.
"$work/issuers" "$certs/aia/issuers" > "$work/issuers.log" 2> "$work/issuers.err" &
issuers_pid=$!
tries=0
until grep -q '^port ' "$work/issuers.log" 2> /dev/null; do
    tries=$((tries + 1))
    if [[ $tries -gt 100 ]]; then echo "FAIL tools/tls-test/issuers.mlx did not start"; cat "$work/issuers.err"; exit 1; fi
    sleep 0.05
done
issuers_port=$(sed -n '1s/^port //p' "$work/issuers.log")
tools/tls-test/make_certs.sh "$certs" "http://127.0.0.1:$issuers_port"
head -c 1048576 /dev/urandom > "$certs/big.bin"
big_sum=$(sha256sum < "$certs/big.bin" | cut -d' ' -f1)
port=$((20000 + RANDOM % 30000))

# Starts s_server for one connection with the arguments given, in the
# certificates' directory (for -WWW's files), logging to $work/server.log.
serve() {
    port=$((port + 1))
    # (Emptied here, not only by the server once it runs: the wait below
    # must not see the ACCEPT of the server before.)
    : > "$work/server.log"
    (cd "$certs" && exec openssl s_server -accept "$port" -naccept 1 -keylogfile "$work/server.keylog" "$@") > "$work/server.log" 2>&1 &
    server_pid=$!
    local tries=0
    while ! grep -q ACCEPT "$work/server.log" 2> /dev/null; do
        tries=$((tries + 1))
        if [[ $tries -gt 100 ]]; then echo "FAIL s_server did not start: $*"; cat "$work/server.log"; exit 1; fi
        sleep 0.05
    done
}

# The server ends with its one connection; one no client came to is
# stopped after ten seconds.
finish_server() {
    local tries=0
    while kill -0 "$server_pid" 2> /dev/null; do
        tries=$((tries + 1))
        if [[ $tries -gt 200 ]]; then kill "$server_pid" 2> /dev/null || true; break; fi
        sleep 0.05
    done
    wait "$server_pid" 2> /dev/null || true
    server_pid=
}

# check NAME "EXPECTED LINES" -- SERVER ARGUMENTS -- CLIENT ARGUMENTS
# The expected lines must each be among the client's output.
check() {
    local name=$1 expected=$2
    shift 2
    [[ $1 == -- ]] && shift
    local server_args=()
    while [[ $1 != -- ]]; do server_args+=("$1"); shift; done
    shift
    rm -f "$work/server.keylog" "$work/client.keylog"
    serve "${server_args[@]}"
    local status=0
    timeout 60 "$work/client" "$port" "$@" --keylog "$work/client.keylog" > "$work/out" 2> "$work/err" || status=$?
    finish_server
    local missing=0
    while IFS= read -r line; do
        [[ -z "$line" ]] && continue
        if ! grep -qxF -- "$line" "$work/out"; then
            echo "FAIL $name: no line \"$line\""
            missing=1
        fi
    done <<< "$expected"
    if [[ $missing -ne 0 ]]; then
        echo "--- client (exit $status):"; head -20 "$work/out"; cat "$work/err"
        echo "--- server:"; head -20 "$work/server.log"
        failures=$((failures + 1))
        return
    fi
    echo "ok   $name"
}

# The client's secrets are the server's: every line of the client's key
# log is in the server's.
same_secrets() {
    local name=$1
    if [[ -s "$work/client.keylog" ]] && ! grep -vxF -f "$work/server.keylog" "$work/client.keylog" > /dev/null; then
        echo "ok   $name: the $(wc -l < "$work/client.keylog") secrets are OpenSSL's"
        return
    fi
    echo "FAIL $name: the secrets differ from OpenSSL's"
    cat "$work/client.keylog" "$work/server.keylog"
    failures=$((failures + 1))
}

common=(-cert_chain intermediate.pem -www)
ca=(localhost "$certs/ca.pem")

check "TLS 1.3, ECDSA P-256 server, X25519, AES-128-GCM" "version: TLSv1.3
cipher: TLS_AES_128_GCM_SHA256
group: x25519
flags: 0
New, TLSv1.3, Cipher is TLS_AES_128_GCM_SHA256" -- -cert p256.pem -key p256.key "${common[@]}" -- "${ca[@]}"
same_secrets "TLS 1.3 key schedule"

check "TLS 1.3, RSA-PSS server, AES-256-GCM" "version: TLSv1.3
cipher: TLS_AES_256_GCM_SHA384
New, TLSv1.3, Cipher is TLS_AES_256_GCM_SHA384" -- -cert rsa.pem -key rsa.key -ciphersuites TLS_AES_256_GCM_SHA384 "${common[@]}" -- "${ca[@]}"
same_secrets "TLS 1.3 key schedule with SHA-384"

check "TLS 1.3, ECDSA P-384 server, ChaCha20-Poly1305" "version: TLSv1.3
cipher: TLS_CHACHA20_POLY1305_SHA256
New, TLSv1.3, Cipher is TLS_CHACHA20_POLY1305_SHA256" -- -cert p384.pem -key p384.key -ciphersuites TLS_CHACHA20_POLY1305_SHA256 "${common[@]}" -- "${ca[@]}"

check "TLS 1.3, Ed25519 server" "version: TLSv1.3
flags: 0
New, TLSv1.3, Cipher is TLS_AES_128_GCM_SHA256" -- -cert ed25519.pem -key ed25519.key "${common[@]}" -- "${ca[@]}"

check "TLS 1.3, HelloRetryRequest for P-256" "version: TLSv1.3
group: secp256r1
New, TLSv1.3, Cipher is TLS_AES_128_GCM_SHA256" -- -cert p256.pem -key p256.key -groups P-256 "${common[@]}" -- "${ca[@]}"
same_secrets "TLS 1.3 key schedule after a HelloRetryRequest"

check "TLS 1.3, HelloRetryRequest for P-384" "version: TLSv1.3
group: secp384r1" -- -cert rsa.pem -key rsa.key -groups P-384 "${common[@]}" -- "${ca[@]}"

check "TLS 1.2, ECDHE-ECDSA, ChaCha20-Poly1305" "version: TLSv1.2
cipher: TLS_ECDHE_ECDSA_WITH_CHACHA20_POLY1305_SHA256
New, TLSv1.2, Cipher is ECDHE-ECDSA-CHACHA20-POLY1305
    Extended master secret: yes" -- -tls1_2 -cert p256.pem -key p256.key -cipher ECDHE-ECDSA-CHACHA20-POLY1305 "${common[@]}" -- "${ca[@]}"
same_secrets "TLS 1.2 extended master secret"

check "TLS 1.2, ECDHE-RSA on P-384, AES-256-GCM" "version: TLSv1.2
cipher: TLS_ECDHE_RSA_WITH_AES_256_GCM_SHA384
group: secp384r1
New, TLSv1.2, Cipher is ECDHE-RSA-AES256-GCM-SHA384" -- -tls1_2 -cert rsa.pem -key rsa.key -cipher ECDHE-RSA-AES256-GCM-SHA384 -groups P-384 "${common[@]}" -- "${ca[@]}"
same_secrets "TLS 1.2 master secret with SHA-384"

check "TLS 1.2, ECDHE-ECDSA on P-256, AES-128-GCM, a client offering TLS 1.2 only" "version: TLSv1.2
cipher: TLS_ECDHE_ECDSA_WITH_AES_128_GCM_SHA256
group: secp256r1" -- -cert p384.pem -key p384.key -groups P-256 "${common[@]}" -- "${ca[@]}" --tls12

check "ALPN" "alpn: http/1.1" -- -cert p256.pem -key p256.key -alpn http/1.1 "${common[@]}" -- "${ca[@]}" --alpn h2,http/1.1

check "a server asking for a client certificate (TLS 1.3)" "version: TLSv1.3
no client certificate available" -- -verify 1 -cert p256.pem -key p256.key "${common[@]}" -- "${ca[@]}"

check "a server asking for a client certificate (TLS 1.2)" "version: TLSv1.2
no client certificate available" -- -tls1_2 -verify 1 -cert rsa.pem -key rsa.key "${common[@]}" -- "${ca[@]}"

check "a wildcard name" "flags: 0" -- -cert p256.pem -key p256.key "${common[@]}" -- www.mlx.test "$certs/ca.pem"
check "an address" "flags: 0" -- -cert p256.pem -key p256.key "${common[@]}" -- 127.0.0.1 "$certs/ca.pem"

check "another name, refused" "flags: 2
failed: bad certificate" -- -cert p256.pem -key p256.key "${common[@]}" -- other.test "$certs/ca.pem"
check "another name, accepted" "flags: 2
version: TLSv1.3" -- -cert p256.pem -key p256.key "${common[@]}" -- other.test "$certs/ca.pem" --accept
check "an unknown authority" "flags: 1
failed: bad certificate" -- -cert p256.pem -key p256.key "${common[@]}" -- localhost /etc/ssl/certs/ca-certificates.crt
check "an expired certificate" "flags: 8
failed: bad certificate" -- -cert p256.pem -key p256.key "${common[@]}" -- "${ca[@]}" --time 4102444800

# Chains as big sites send them (make_certs.sh's world/): the store has
# the new root only (as GTS Root R1), the server sends its intermediate
# and the root's copy cross-signed by the old root (as GlobalSign's).
world=$certs/world
on_world() { local cert=$1 chain=$2; shift 2; echo -cert "world/$cert.pem" -key "world/$cert.key" -cert_chain "world/$chain.pem" -www "$@"; }
google=(mail.google.test "$world/store.pem")
# shellcheck disable=SC2046
check "a root's cross-signed copy after the intermediate, the root trusted" "flags: 0
version: TLSv1.3" -- $(on_world leaf-rsa chain-cross) -- "${google[@]}"
# shellcheck disable=SC2046
check "the cross-signed copy expired (as DST Root CA X3's of ISRG Root X1)" "flags: 0" -- $(on_world leaf-rsa chain-cross-expired) -- "${google[@]}"
# shellcheck disable=SC2046
check "the cross-signed copy and the old root sent too" "flags: 0" -- $(on_world leaf-rsa chain-cross-old) -- "${google[@]}"
# shellcheck disable=SC2046
check "only the old root trusted: the path through the cross-signed copy" "flags: 0" -- $(on_world leaf-rsa chain-cross) -- mail.google.test "$world/store-old.pem"
# shellcheck disable=SC2046
check "P-256 server < P-256 (ECDSA SHA-384) < P-384 < RSA 4096 root" "flags: 0" -- $(on_world leaf-p256 chain-ec) -- "${google[@]}"
# shellcheck disable=SC2046
check "P-384 server certificate (ECDSA SHA-384)" "flags: 0" -- $(on_world leaf-p384 chain-ec) -- "${google[@]}"
# shellcheck disable=SC2046
check "RSA 4096 server certificate signed with RSA-PSS SHA-512" "flags: 0" -- $(on_world leaf-rsa4096 chain-cross) -- "${google[@]}"
# shellcheck disable=SC2046
check "P-256 server certificate signed with RSA-PSS SHA-384, salt 48" "flags: 0" -- $(on_world leaf-p256-pss chain-cross) -- "${google[@]}"
# shellcheck disable=SC2046
check "the chain out of order, an unrelated root among it" "flags: 0" -- $(on_world leaf-p384 chain-ec-shuffled) -- "${google[@]}"
# shellcheck disable=SC2046
check "the intermediate left out, a client that fetches no issuer" "flags: 1
reason: unknown authority (WR2)
failed: bad certificate" -- $(on_world leaf-rsa chain-missing) -- "${google[@]}"
# shellcheck disable=SC2046
check "a TLS 1.3 server, X25519" "version: TLSv1.3
group: x25519
flags: 0" -- $(on_world leaf-p256 chain-ec -tls1_3 -groups X25519) -- "${google[@]}"
# shellcheck disable=SC2046
check "a TLS 1.2 server, ECDHE-RSA on X25519" "version: TLSv1.2
group: x25519
flags: 0" -- $(on_world leaf-rsa chain-cross -tls1_2 -groups X25519) -- "${google[@]}"
# shellcheck disable=SC2046
check "a TLS 1.3 server of P-256 alone (HelloRetryRequest), RSA" "version: TLSv1.3
group: secp256r1
flags: 0" -- $(on_world leaf-rsa chain-cross -tls1_3 -groups P-256) -- "${google[@]}"
# shellcheck disable=SC2046
check "a TLS 1.2 server, ECDHE-ECDSA on P-256" "version: TLSv1.2
group: secp256r1
flags: 0" -- $(on_world leaf-p256 chain-ec -tls1_2 -groups P-256) -- "${google[@]}"
# shellcheck disable=SC2046
check "a TLS 1.3 server, a client of TLS 1.2 only: the alert named" "failed: alert received 70 protocol_version" -- $(on_world leaf-p256 chain-ec -tls1_3) -- "${google[@]}" --tls12
# shellcheck disable=SC2046
check "*.google.test for mail.google.test" "flags: 0" -- $(on_world leaf-p256 chain-ec) -- mail.google.test "$world/store.pem"
# shellcheck disable=SC2046
check "google.test, a name of its own" "flags: 0" -- $(on_world leaf-p256 chain-ec) -- google.test "$world/store.pem"
# shellcheck disable=SC2046
check "*.google.test is not for a.b.google.test" "flags: 2
reason: not for a.b.google.test but for *.google.test, google.test, localhost and 3 more" -- $(on_world leaf-p256 chain-ec) -- a.b.google.test "$world/store.pem"
# shellcheck disable=SC2046
check "283 names: site77.google.test" "flags: 0" -- $(on_world leaf-many chain-ec) -- site77.google.test "$world/store.pem"
# shellcheck disable=SC2046
check "283 names: x.site140.google.test" "flags: 0" -- $(on_world leaf-many chain-ec) -- x.site140.google.test "$world/store.pem"
# shellcheck disable=SC2046
check "283 names: mail.google.test, the last" "flags: 0" -- $(on_world leaf-many chain-ec) -- mail.google.test "$world/store.pem"
# shellcheck disable=SC2046
check "283 names, not site141.google.test" "flags: 2" -- $(on_world leaf-many chain-ec) -- site141.google.test "$world/store.pem"
# shellcheck disable=SC2046
check "an address among the names (10.0.2.2)" "flags: 0" -- $(on_world leaf-p256 chain-ec) -- 10.0.2.2 "$world/store.pem"
# shellcheck disable=SC2046
check "an IPv6 address among the names (::1)" "flags: 0" -- $(on_world leaf-p256 chain-ec) -- ::1 "$world/store.pem"
# shellcheck disable=SC2046
check "an address not among them" "flags: 2" -- $(on_world leaf-p256 chain-ec) -- 10.0.2.3 "$world/store.pem"
# shellcheck disable=SC2046
check "a clock before the certificate (unset)" "flags: 4
failed: bad certificate" -- $(on_world leaf-p256 chain-ec) -- "${google[@]}" --time 1

# A server that sends only its own certificate (make_certs.sh's aia/),
# which names tools/tls-test/issuers.mlx's server for its issuer's, and a
# client that fetches it (--aia MILLISECONDS, 0 the default time).
#
# asked NAME "REQUEST LINES": what the issuers' server was asked since
# the last look, exactly.
asked_lines=1
asked() {
    local name=$1 expected=$2 got
    got=$(tail -n +$((asked_lines + 1)) "$work/issuers.log")
    asked_lines=$(wc -l < "$work/issuers.log")
    if [[ "$got" != "$expected" ]]; then
        echo "FAIL $name: the issuers' server was asked \"$got\", not \"$expected\""
        failures=$((failures + 1))
        return
    fi
    echo "ok   $name"
}
on_aia() { local cert=$1; shift; echo -cert "aia/leaf-$cert.pem" -key aia/leaf.key -www "$@"; }
from="127.0.0.1:$issuers_port"
# shellcheck disable=SC2046
check "only the server's certificate sent, a client that fetches no issuer" "flags: 1
reason: unknown authority (WA1)
failed: bad certificate" -- $(on_aia found) -- "${google[@]}"
asked "nothing asked without the switch" ""
# shellcheck disable=SC2046
check "the issuer fetched from where the certificate names it" "chain: 1
issuers: 1
flags: 0
version: TLSv1.3" -- $(on_aia found) -- "${google[@]}" --aia 0
asked "one request for it" "GET /wa1.crt"
# shellcheck disable=SC2046
check "the chain whole: no issuer fetched" "chain: 2
issuers: 0
flags: 0" -- $(on_aia found -cert_chain aia/wa1.pem) -- "${google[@]}" --aia 0
asked "nothing asked for a chain that is whole" ""
# shellcheck disable=SC2046
check "the issuer as PEM" "issuers: 1
flags: 0" -- $(on_aia pem) -- "${google[@]}" --aia 0
# shellcheck disable=SC2046
check "the issuer in a PKCS #7, another certificate before it" "issuers: 1
flags: 0" -- $(on_aia p7) -- "${google[@]}" --aia 0
# shellcheck disable=SC2046
check "the issuer behind a redirect" "issuers: 1
flags: 0" -- $(on_aia moved) -- "${google[@]}" --aia 0
asked "the redirect followed to http://, one request more" "GET /wa1.pem
GET /wa1.p7c
GET /moved/wa1.crt
GET /wa1.crt"
# shellcheck disable=SC2046
check "the fetched intermediate trusted for nothing: its root not in the store" "issuers: 1
flags: 1
reason: unknown authority (Mlx Root R1)
failed: bad certificate" -- $(on_aia found) -- mail.google.test "$world/store-old.pem" --aia 0
# shellcheck disable=SC2046
check "the issuer missing" "issuers: 0
flags: 1
reason: unknown authority (WA1); the issuer could not be fetched from $from (status 404)
failed: bad certificate" -- $(on_aia missing) -- "${google[@]}" --aia 0
# shellcheck disable=SC2046
check "the issuer too large" "flags: 1
reason: unknown authority (WA1); the issuer could not be fetched from $from (more than 64 KiB)
failed: bad certificate" -- $(on_aia large) -- "${google[@]}" --aia 0
# shellcheck disable=SC2046
check "the issuer slow (three seconds, half a second given)" "flags: 1
reason: unknown authority (WA1); the issuer could not be fetched from $from (no answer in time)
failed: bad certificate" -- $(on_aia slow) -- "${google[@]}" --aia 500
# shellcheck disable=SC2046
check "another certificate where the issuer's should be" "issuers: 0
flags: 1
reason: unknown authority (WA1); the certificate fetched from $from is not the issuer
failed: bad certificate" -- $(on_aia wrong) -- "${google[@]}" --aia 0
asked "one request each" "GET /wa1.crt
GET /nothing.crt
GET /large
GET /slow/wa1.crt
GET /other.crt"
# shellcheck disable=SC2046
check "a fetched certificate that names its own address for its issuer's" "issuers: 1
flags: 1
reason: unknown authority (Mlx Loop CA)
failed: bad certificate" -- $(on_aia loop) -- "${google[@]}" --aia 0
asked "asked once, not again" "GET /loop.crt"
# shellcheck disable=SC2046
check "a redirect in a circle" "issuers: 0
flags: 1
reason: unknown authority (WA1); the issuer's address redirects to one asked already
failed: bad certificate" -- $(on_aia circle) -- "${google[@]}" --aia 0
asked "asked once, not again" "GET /circle"
# shellcheck disable=SC2046
check "an https:// address for the issuer" "issuers: 0
flags: 1
reason: unknown authority (WA1); the issuer's address is not http://
failed: bad certificate" -- $(on_aia https) -- "${google[@]}" --aia 0
# shellcheck disable=SC2046
check "an address with a user and password" "issuers: 0
flags: 1
reason: unknown authority (WA1); the issuer's address has a user or password in it
failed: bad certificate" -- $(on_aia user) -- "${google[@]}" --aia 0
asked "neither asked" ""
# shellcheck disable=SC2046
check "an issuer on this machine, named by a server that is not (as if)" "issuers: 0
flags: 1
reason: unknown authority (WA1); the issuer is not fetched from $from (an address nearer to this machine than the server's)
failed: bad certificate" -- $(on_aia found) -- "${google[@]}" --aia 0 --far
asked "nothing asked there" ""

# wget (std.http.client) says why: check_wget NAME "TEXT" -- SERVER
# ARGUMENTS; TEXT must be in what it says. Its trust store is the
# machine's (std.platform's CA_CERTIFICATES), which has none of these
# throwaway roots; no proxy.
check_wget() {
    local name=$1 expected=$2
    shift 3
    serve "$@"
    env -u https_proxy -u HTTPS_PROXY -u http_proxy -u HTTP_PROXY -u no_proxy -u NO_PROXY \
        timeout 60 "$work/wget" "https://127.0.0.1:$port/" -O "$work/wget.out" > /dev/null 2> "$work/err" || true
    finish_server
    if ! grep -qF -- "$expected" "$work/err"; then
        echo "FAIL $name: not \"$expected\""
        cat "$work/err"
        failures=$((failures + 1))
        return
    fi
    echo "ok   $name"
}
# shellcheck disable=SC2046
check_wget "wget: the root not trusted, named" ": the TLS handshake failed (certificate: unknown authority (Mlx Old Root CA))" -- $(on_world leaf-rsa chain-cross)
# shellcheck disable=SC2046
check_wget "wget: the server's alert, named" ": the TLS handshake failed (the server sent alert 40 handshake_failure)" -- $(on_world leaf-rsa chain-cross -tls1_3 -ciphersuites TLS_AES_128_CCM_SHA256)
# A missing intermediate is fetched by wget as it is (std.http.client's
# sessions do): what it then lacks is the root, which this machine's
# store does not have.
# shellcheck disable=SC2046
check_wget "wget: the missing intermediate fetched, its root not trusted" ": the TLS handshake failed (certificate: unknown authority (Mlx Root R1))" -- $(on_aia found)
asked "wget asked for the issuer" "GET /wa1.crt"
# shellcheck disable=SC2046
check_wget "wget: the issuer missing, said" ": the TLS handshake failed (certificate: unknown authority (WA1); the issuer could not be fetched from $from (status 404))" -- $(on_aia missing)

# std.tls.server with openssl's s_client: check_server NAME "EXPECTED
# LINES" "THE SERVER'S LINE" -- S_CLIENT ARGUMENTS.
rm -f "$work/server.out"
"$work/server" "$work/root.pem" 6 --alpn h2,http/1.1 --tickets 2 > "$work/server.out" 2>&1 &
server_pid=$!
tries=0
until grep -q '^port ' "$work/server.out" 2> /dev/null; do
    tries=$((tries + 1))
    if [[ $tries -gt 100 ]]; then echo "FAIL tools/tls-test/server.mlx did not start"; cat "$work/server.out"; exit 1; fi
    sleep 0.05
done
server_port=$(sed -n '1s/^port //p' "$work/server.out")
served=1
check_server() {
    local name=$1 expected=$2 said=$3 missing=0 line tries=0
    shift 4
    # (The input stays open a while: s_client reads the tickets and the
    # page until then.)
    sleep 0.5 | timeout 20 openssl s_client -connect "127.0.0.1:$server_port" -servername localhost -CAfile "$work/root.pem" "$@" > "$work/out" 2>&1 || true
    served=$((served + 1))
    until [[ $(wc -l < "$work/server.out") -ge $served ]]; do
        tries=$((tries + 1))
        if [[ $tries -gt 100 ]]; then break; fi
        sleep 0.05
    done
    while IFS= read -r line; do
        if ! grep -qF -- "$line" "$work/out"; then echo "FAIL $name: no line \"$line\""; missing=1; fi
    done <<< "$expected"
    if [[ "$(sed -n "${served}p" "$work/server.out")" != "$said" ]]; then echo "FAIL $name: the server did not say \"$said\""; missing=1; fi
    if [[ $missing -ne 0 ]]; then
        echo "--- s_client:"; head -40 "$work/out"
        echo "--- server:"; cat "$work/server.out"
        failures=$((failures + 1))
        return
    fi
    echo "ok   $name"
}
check_server "std.tls.server: a full handshake, the server's first protocol" "Verification: OK
New, TLSv1.3, Cipher is TLS_AES_128_GCM_SHA256
ALPN protocol: h2
std.tls.server's page" "new h2" -- -alpn http/1.1,h2 -sess_out "$work/session"
check_server "std.tls.server: its ticket taken back" "Reused, TLSv1.3, Cipher is TLS_AES_128_GCM_SHA256
ALPN protocol: http/1.1
std.tls.server's page" "resumed http/1.1" -- -alpn http/1.1 -sess_in "$work/session"
check_server "std.tls.server: no protocol in common" "SSL alert number 120" "failed" -- -alpn mlx
check_server "std.tls.server: ChaCha20-Poly1305" "New, TLSv1.3, Cipher is TLS_CHACHA20_POLY1305_SHA256
std.tls.server's page" "new -" -- -ciphersuites TLS_CHACHA20_POLY1305_SHA256 -sess_out "$work/session"
check_server "std.tls.server: its ticket taken back, ChaCha20-Poly1305" "Reused, TLSv1.3, Cipher is TLS_CHACHA20_POLY1305_SHA256" "resumed -" -- -ciphersuites TLS_CHACHA20_POLY1305_SHA256 -sess_in "$work/session"
check_server "std.tls.server: a full handshake after them" "New, TLSv1.3, Cipher is TLS_AES_128_GCM_SHA256" "new h2" -- -alpn h2
finish_server

# A megabyte in many records, with its digest compared.
serve -cert p384.pem -key p384.key -cert_chain intermediate.pem -WWW
start=$(date +%s.%N)
timeout 120 "$work/client" "$port" "${ca[@]}" --request 'GET /big.bin HTTP/1.0\r\n\r\n' > "$work/big.out" 2> "$work/err" || true
finish_server
elapsed=$(echo "$(date +%s.%N) - $start" | bc 2> /dev/null || echo "?")
got_sum=$(python3 -c '
import sys, hashlib
data = open(sys.argv[1], "rb").read()
body = data.split(b"\r\n\r\n", 1)[1] if b"\r\n\r\n" in data else b""
print(hashlib.sha256(body).hexdigest())' "$work/big.out")
if [[ "$got_sum" == "$big_sum" ]]; then
    echo "ok   a megabyte over TLS 1.3, its SHA-256 the file's (${elapsed}s)"
else
    echo "FAIL a megabyte over TLS 1.3: the digest differs"
    head -c 600 "$work/big.out"; cat "$work/err"
    failures=$((failures + 1))
fi

if [[ $failures -ne 0 ]]; then
    echo "$failures failed"
    exit 1
fi
echo "ok   std.tls against openssl s_server"
