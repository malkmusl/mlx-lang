#!/usr/bin/env bash
# Regenerates projects/brix/settings/certificates, the trust store brixOS
# ships (/system/settings/certificates, std.platform.CA_CERTIFICATES: what
# std.http.client, wget, Voyager's network layer and logpush trust), from
# Mozilla's certdata.txt: every root Mozilla trusts for TLS servers
# (CKA_TRUST_SERVER_AUTH CKT_NSS_TRUSTED_DELEGATOR), with its
# distrust-after date when it has one.
#
#   tools/update_ca_certificates.sh                 the NSS release Firefox ships
#   tools/update_ca_certificates.sh --tag NSS_3_134_RTM
#   tools/update_ca_certificates.sh --check         the committed file only, offline
#   ... --not-in FILE                               fails when a certificate of the
#                                                   PEM file FILE is in the result
#   ... --output FILE                               writes FILE instead
#
# The source is Mozilla's own: certdata.txt and nssckbi.h of an NSS
# release tag at hg.mozilla.org (projects/nss), by default the tag Firefox's
# release branch builds with (security/nss/TAG-INFO in mozilla-firefox/firefox).
# Nothing of the machine's own trust store is read: not /etc/ssl/certs, not
# a CA bundle the machine or a proxy put there. The file's header names
# the tag, its changeset and date, the builtin roots' version and
# certdata.txt's SHA-256; the same tag gives the same file, byte for byte.
#
# Then tools/ca-certificates checks the result (std.x509 reads every root
# through the store, as std.http.client does; each written fingerprint is
# its root's; each root's signature on itself checks, so no key type
# std.x509 lacks), and it is compared, by SHA-256 fingerprint, with a
# second extraction of the same data: curl's cacert.pem (curl.se, made from
# Firefox's release certdata.txt by mk-ca-bundle). A difference is listed,
# not fatal: curl may be at another revision. When the machine has Debian's
# extraction (/usr/share/ca-certificates/mozilla) it is listed against it
# too, for information.
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
store=projects/brix/settings/certificates
output=$store
tag=
check_only=0
not_in=()
while [[ $# -gt 0 ]]; do
    case $1 in
        --tag) tag=$2; shift 2 ;;
        --output) output=$2; shift 2 ;;
        --not-in) not_in+=("$2"); shift 2 ;;
        --check) check_only=1; shift ;;
        *) echo "usage: $0 [--tag NSS_X_Y_RTM] [--output FILE] [--not-in PEMFILE]... | --check" >&2; exit 2 ;;
    esac
done

work=$(mktemp -d "$repo_root/mlx-out/ca-certificates.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
compiler=$(tools/ensure_compiler.sh)
"$compiler" --quiet tools/ca-certificates/main.mlx -o "$work/ca-certificates"
tool=$work/ca-certificates

# not_in_check FILE: none of the --not-in certificates is in FILE.
not_in_check() {
    local file=$1 status=0 list
    "$tool" fingerprints "$file" | cut -d' ' -f1 | sort -u > "$work/store.fp"
    for list in "${not_in[@]}"; do
        "$tool" fingerprints "$list" | cut -d' ' -f1 | sort -u > "$work/not.fp"
        if [[ ! -s "$work/not.fp" ]]; then
            echo "FAIL $list has no certificate to compare" >&2
            status=1
        elif [[ -n "$(comm -12 "$work/store.fp" "$work/not.fp")" ]]; then
            echo "FAIL a certificate of $list is in $file:" >&2
            comm -12 "$work/store.fp" "$work/not.fp" >&2
            status=1
        else
            echo "not in it: any of the $(wc -l < "$work/not.fp") certificate(s) of $list"
        fi
    done
    return "$status"
}

if [[ $check_only == 1 ]]; then
    "$tool" check "$store"
    not_in_check "$store"
    exit 0
fi

hg=https://hg.mozilla.org/projects/nss
if [[ -z $tag ]]; then
    tag=$(curl -fsSL https://raw.githubusercontent.com/mozilla-firefox/firefox/release/security/nss/TAG-INFO | tr -d '[:space:]')
    tag_why="the release Firefox's release branch builds with (its security/nss/TAG-INFO)"
else
    tag_why="the release asked for"
fi
if [[ ! $tag =~ ^NSS_[0-9_]+_(RTM|BETA[0-9]*)$ ]]; then
    echo "FAIL $tag is not an NSS release tag" >&2
    exit 1
fi
curl -fsSL -o "$work/certdata.txt" "$hg/raw-file/$tag/lib/ckfw/builtins/certdata.txt"
curl -fsSL -o "$work/nssckbi.h" "$hg/raw-file/$tag/lib/ckfw/builtins/nssckbi.h"
curl -fsSL -o "$work/rev.json" "$hg/json-rev/$tag"
node=$(sed -n 's/^"node": "\([0-9a-f]\{40\}\)",$/\1/p' "$work/rev.json")
seconds=$(sed -n 's/^"date": \[\([0-9]*\)\.[0-9]*, .*$/\1/p' "$work/rev.json")
version=$(sed -n 's/^#define NSS_BUILTINS_LIBRARY_VERSION "\(.*\)"$/\1/p' "$work/nssckbi.h")
if [[ -z $node || -z $seconds || -z $version ]]; then
    echo "FAIL $tag: no changeset, date or builtin roots version" >&2
    exit 1
fi
date=$(date -u -d "@$seconds" +%Y-%m-%d)
sum=$(sha256sum < "$work/certdata.txt" | cut -d' ' -f1)

# A first pass for the counts the header states.
printf '' > "$work/empty"
counts=$("$tool" generate "$work/certdata.txt" "$work/empty" "$work/count.pem")
roots=$(sed -n 's/^.*, \([0-9]*\) trusted for servers, .*$/\1/p' <<< "$counts")
distrusted=$(sed -n 's/^.* \([0-9]*\) of them with a distrust-after date$/\1/p' <<< "$counts")

cat > "$work/header" <<EOF
The trust store of brixOS: the certificate authorities Mozilla trusts
for websites. On brixOS this file is /system/settings/certificates
(std.platform.CA_CERTIFICATES); std.http.client, wget, Voyager's
network layer and logpush verify servers against it. std.x509 reads the
PEM blocks and, in the lines before a block, its distrust-after date;
the other text is for people.

What it is: every certificate of Mozilla's certdata.txt whose trust
object has CKA_TRUST_SERVER_AUTH CKT_NSS_TRUSTED_DELEGATOR, the roots
Firefox trusts for TLS servers, in certdata.txt's order: $roots roots.
Each has its label, its SHA-256 fingerprint and its end of validity
above it. $distrusted of them have Mozilla's distrust-after date
(CKA_NSS_SERVER_DISTRUST_AFTER): a server certificate issued under
such a root after that date (its notBefore) is not trusted, while
the ones issued before stay good until they expire.

Source: Mozilla's NSS at tag $tag
  ($tag_why):
  $hg/raw-file/$tag/lib/ckfw/builtins/certdata.txt
  changeset $node of $date
  builtin roots version $version (nssckbi.h)
  certdata.txt SHA-256 $sum

To regenerate: tools/update_ca_certificates.sh (or --tag NSS_X_Y_RTM),
which fetches that certdata.txt, writes this file with
tools/ca-certificates and checks it; tools/update_ca_certificates.sh
--check checks this file offline. Do not edit it by hand, and do not
add a root to it: a test that needs its own authority adds it to a copy
(MLXWEB_CA_FILE for Voyager's network layer, an image built with the
copy as settings/certificates).
EOF
"$tool" generate "$work/certdata.txt" "$work/header" "$work/certificates"
"$tool" check "$work/certificates"
status=0
if [[ ${#not_in[@]} -gt 0 ]]; then not_in_check "$work/certificates" || status=1; fi

# The same data extracted by others. LIST: "FINGERPRINT FILE" lines.
compare() {
    local name=$1 list=$2 fp
    cut -d' ' -f1 "$list" | sort -u > "$work/theirs.fp"
    if cmp -s "$work/ours.fp" "$work/theirs.fp"; then
        echo "$name: the same $(wc -l < "$work/theirs.fp") roots"
        return
    fi
    echo "$name: $(comm -12 "$work/ours.fp" "$work/theirs.fp" | wc -l) of the same roots"
    for fp in $(comm -23 "$work/theirs.fp" "$work/ours.fp"); do
        echo "  only there: $(grep -m1 "^$fp " "$list")"
    done
    for fp in $(comm -13 "$work/theirs.fp" "$work/ours.fp"); do
        echo "  only here:  $fp $(grep -B1 "^  SHA-256 $fp\$" "$work/certificates" | to_end head -1)"
    done
}
"$tool" fingerprints "$work/certificates" | cut -d' ' -f1 | sort -u > "$work/ours.fp"
if curl -fsSL -o "$work/cacert.pem" https://curl.se/ca/cacert.pem; then
    "$tool" fingerprints "$work/cacert.pem" > "$work/curl.list"
    compare "curl's cacert.pem (Mozilla's data as of $(sed -n 's/^## Certificate data from Mozilla as of: //p' "$work/cacert.pem"))" "$work/curl.list"
else
    echo "curl's cacert.pem: not fetched, not compared"
fi
if compgen -G '/usr/share/ca-certificates/mozilla/*.crt' > /dev/null; then
    "$tool" fingerprints /usr/share/ca-certificates/mozilla/*.crt > "$work/debian.list"
    compare "this machine's /usr/share/ca-certificates/mozilla" "$work/debian.list"
fi

if [[ $status != 0 ]]; then exit "$status"; fi
cp "$work/certificates" "$output"
echo "wrote $output: $roots roots of $tag"
