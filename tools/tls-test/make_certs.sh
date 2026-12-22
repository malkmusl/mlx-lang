#!/usr/bin/env bash
# Makes the certificates tools/check_tls.sh serves with openssl s_server,
# in DIRECTORY: an RSA root (ca.pem), a P-256 intermediate it signed
# (intermediate.pem), and servers the intermediate signed for
# "localhost", "127.0.0.1" and "*.mlx.test": rsa (RSA 2048), p256, p384
# and ed25519 (NAME.pem, NAME.key, NAME-chain.pem with the intermediate).
#
# And in DIRECTORY/world, chains shaped as big sites send them (Google's:
# a server certificate for "*.google.test", its intermediate, and the
# root's copy cross-signed by an older root): an old root (old.pem, RSA
# 2048, in no store, as GlobalSign Root CA), a new root (new.pem, RSA
# 4096, the store's: store.pem; as GTS Root R1), new-cross.pem the new
# root's subject and key signed by the old root, new-cross-expired.pem
# the same expired in 2021 (as ISRG Root X1's by DST Root CA X3); the
# intermediates wr2 (RSA 2048, signed by the new root with RSA-PSS),
# we1 (P-384, the new root's) and we2 (P-256, we1's, ECDSA with SHA-384);
# servers leaf-rsa (wr2's), leaf-rsa4096 (wr2's, RSA-PSS with SHA-512),
# leaf-p256-pss (a P-256 key, wr2's RSA-PSS with SHA-384, salt 48),
# leaf-p256 and leaf-p384 (we2's), leaf-many (we2's, 283 names); and the
# chains they are sent with (chain-*.pem: in order, out of order with an
# unrelated root among them, the intermediate left out).
#
# And, when ISSUERS is given (the address of tools/tls-test/issuers.mlx's
# server, "http://127.0.0.1:PORT"), in DIRECTORY/aia a server that leaves
# its intermediate out and says where it is offered: the intermediate
# wa1 (P-256, the new root's; wa1.pem), and one server key (leaf.key)
# with a certificate of wa1's for each address its authorityInfoAccess
# names for the issuer (leaf-NAME.pem: found ISSUERS/wa1.crt, missing,
# large, slow, wrong, loop, circle, moved, p7, pem, user with a user and
# password in it, https). In DIRECTORY/aia/issuers what the server
# offers: wa1.crt (DER), wa1.pem, wa1.p7c (a certs-only PKCS #7 of the
# unrelated root and wa1), other.crt (the unrelated root), loop.crt
# (wa1's name and key issued by an authority nobody has, which names its
# own address for its issuer's).
#
#   tools/tls-test/make_certs.sh DIRECTORY [ISSUERS]
set -euo pipefail

directory=$1
issuers=${2:-}
mkdir -p "$directory"
cd "$directory"

cat > extensions.cnf <<'EOF'
[ca]
basicConstraints = critical, CA:TRUE
keyUsage = critical, keyCertSign, cRLSign
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid

[server]
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature, keyEncipherment
extendedKeyUsage = serverAuth
subjectAltName = DNS:localhost, IP:127.0.0.1, DNS:*.mlx.test
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid
EOF

openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.pem -days 3650 \
    -subj "/C=DE/O=Mlx TLS Test/CN=Mlx TLS Test Root" -addext "basicConstraints=critical,CA:TRUE" \
    -addext "keyUsage=critical,keyCertSign,cRLSign" 2> /dev/null
openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout intermediate.key -out intermediate.csr \
    -subj "/C=DE/O=Mlx TLS Test/CN=Mlx TLS Test Intermediate" 2> /dev/null
openssl x509 -req -in intermediate.csr -CA ca.pem -CAkey ca.key -CAcreateserial -out intermediate.pem -days 3000 \
    -extfile extensions.cnf -extensions ca 2> /dev/null

server() {
    local name=$1
    shift
    openssl req -new "$@" -nodes -keyout "$name.key" -out "$name.csr" -subj "/C=DE/O=Mlx TLS Test/CN=localhost" 2> /dev/null
    openssl x509 -req -in "$name.csr" -CA intermediate.pem -CAkey intermediate.key -CAcreateserial -out "$name.pem" \
        -days 365 -extfile extensions.cnf -extensions server 2> /dev/null
    cat "$name.pem" intermediate.pem > "$name-chain.pem"
}
server rsa -newkey rsa:2048
server p256 -newkey ec -pkeyopt ec_paramgen_curve:P-256
server p384 -newkey ec -pkeyopt ec_paramgen_curve:P-384
server ed25519 -newkey ed25519

rm -f ./*.csr ./*.srl

# Real-world chain shapes, in world/.
mkdir -p world
cd world
cat > extensions.cnf <<'EOF'
[ca]
basicConstraints = critical, CA:TRUE
keyUsage = critical, keyCertSign, cRLSign
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid

[inter]
basicConstraints = critical, CA:TRUE, pathlen:0
keyUsage = critical, digitalSignature, keyCertSign, cRLSign
extendedKeyUsage = serverAuth, clientAuth
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid
certificatePolicies = 2.23.140.1.2.1
authorityInfoAccess = caIssuers;URI:http://pki.test/inter.crt
crlDistributionPoints = URI:http://crl.test/inter.crl

[server]
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature, keyEncipherment
extendedKeyUsage = serverAuth
subjectAltName = DNS:*.google.test, DNS:google.test, DNS:localhost, IP:127.0.0.1, IP:10.0.2.2, IP:::1
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid
certificatePolicies = 2.23.140.1.2.1
authorityInfoAccess = OCSP;URI:http://ocsp.test, caIssuers;URI:http://pki.test/inter.crt
crlDistributionPoints = URI:http://crl.test/inter.crl
EOF
# (openssl ca for a validity in the past: OpenSSL 3.0's x509 has no
# -not_before.)
mkdir -p db
: > db/index.txt
echo 78 > db/serial
cat > ca.cnf <<'EOF'
[ca]
default_ca = test
[test]
database = db/index.txt
serial = db/serial
new_certs_dir = db
default_md = sha256
policy = any
unique_subject = no
[any]
countryName = optional
organizationName = optional
commonName = supplied
EOF
quiet() { "$@" 2> /dev/null; }
quiet openssl req -x509 -newkey rsa:2048 -nodes -keyout old.key -out old.pem -days 7300 -subj "/C=BE/O=Mlx Old Trust/CN=Mlx Old Root CA" \
    -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign"
quiet openssl req -x509 -newkey rsa:4096 -sha384 -nodes -keyout new.key -out new.pem -days 7300 -subj "/C=US/O=Mlx Trust Services LLC/CN=Mlx Root R1" \
    -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign"
quiet openssl req -new -key new.key -out new-cross.csr -subj "/C=US/O=Mlx Trust Services LLC/CN=Mlx Root R1"
quiet openssl x509 -req -in new-cross.csr -CA old.pem -CAkey old.key -set_serial 0x77 -out new-cross.pem -days 3000 -extfile extensions.cnf -extensions ca
quiet openssl ca -batch -config ca.cnf -cert old.pem -keyfile old.key -in new-cross.csr -out new-cross-expired.pem \
    -startdate 20200101000000Z -enddate 20210101000000Z -extfile extensions.cnf -extensions ca -notext
quiet openssl req -new -newkey rsa:2048 -nodes -keyout wr2.key -out wr2.csr -subj "/C=US/O=Mlx Trust Services/CN=WR2"
quiet openssl x509 -req -in wr2.csr -CA new.pem -CAkey new.key -set_serial 0x1001 -out wr2.pem -days 2000 -extfile extensions.cnf -extensions inter \
    -sigopt rsa_padding_mode:pss -sigopt rsa_pss_saltlen:32 -sha256
quiet openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:P-384 -nodes -keyout we1.key -out we1.csr -subj "/C=US/O=Mlx Trust Services/CN=WE1"
quiet openssl x509 -req -in we1.csr -CA new.pem -CAkey new.key -set_serial 0x1002 -out we1.pem -days 2000 -extfile extensions.cnf -extensions ca -sha384
quiet openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout we2.key -out we2.csr -subj "/C=US/O=Mlx Trust Services/CN=WE2"
quiet openssl x509 -req -in we2.csr -CA we1.pem -CAkey we1.key -set_serial 0x1003 -out we2.pem -days 2000 -extfile extensions.cnf -extensions inter -sha384
# world_server NAME ISSUER SERIAL KEY-OPTIONS... -- SIGNING-OPTIONS...
world_server() {
    local name=$1 issuer=$2 serial=$3
    shift 3
    local key=()
    while [[ $1 != -- ]]; do key+=("$1"); shift; done
    shift
    quiet openssl req -new "${key[@]}" -nodes -keyout "$name.key" -out "$name.csr" -subj "/CN=*.google.test"
    quiet openssl x509 -req -in "$name.csr" -CA "$issuer.pem" -CAkey "$issuer.key" -set_serial "$serial" -out "$name.pem" -days 90 \
        -extfile extensions.cnf -extensions server "$@"
}
world_server leaf-rsa wr2 0x2001 -newkey rsa:2048 -- -sha256
world_server leaf-rsa4096 wr2 0x2002 -newkey rsa:4096 -- -sigopt rsa_padding_mode:pss -sigopt rsa_pss_saltlen:-1 -sha512
world_server leaf-p256-pss wr2 0x2003 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -- -sigopt rsa_padding_mode:pss -sigopt rsa_pss_saltlen:48 -sha384
world_server leaf-p256 we2 0x2004 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -- -sha256
world_server leaf-p384 we2 0x2005 -newkey ec -pkeyopt ec_paramgen_curve:P-384 -- -sha384
# A server certificate with many names, as Google's has (some 130).
{
    printf '[server]\nbasicConstraints = critical, CA:FALSE\nkeyUsage = critical, digitalSignature\nextendedKeyUsage = serverAuth\n'
    printf 'subjectKeyIdentifier = hash\nauthorityKeyIdentifier = keyid\nsubjectAltName = '
    for site in $(seq 1 140); do printf 'DNS:*.site%d.google.test, DNS:site%d.google.test, ' "$site" "$site"; done
    printf 'DNS:mail.google.test, IP:127.0.0.1, IP:10.0.2.2\n'
} > many.cnf
quiet openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout leaf-many.key -out leaf-many.csr -subj "/CN=*.google.test"
quiet openssl x509 -req -in leaf-many.csr -CA we2.pem -CAkey we2.key -set_serial 0x2006 -out leaf-many.pem -days 90 -extfile many.cnf -extensions server -sha256
quiet openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout other.key -out other.pem -days 3650 -subj "/CN=Mlx Unrelated Root"
cat wr2.pem new-cross.pem > chain-cross.pem
cat wr2.pem new-cross-expired.pem > chain-cross-expired.pem
cat wr2.pem new-cross.pem old.pem > chain-cross-old.pem
cat we2.pem we1.pem > chain-ec.pem
cat we1.pem other.pem we2.pem > chain-ec-shuffled.pem
cp other.pem chain-missing.pem
cp new.pem store.pem
cp old.pem store-old.pem

if [[ -n "$issuers" ]]; then
    aia=../aia
    mkdir -p "$aia/issuers"
    quiet openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout "$aia/wa1.key" -out wa1.csr -subj "/C=US/O=Mlx Trust Services/CN=WA1"
    quiet openssl x509 -req -in wa1.csr -CA new.pem -CAkey new.key -set_serial 0x1004 -out "$aia/wa1.pem" -days 2000 -extfile extensions.cnf -extensions ca -sha256
    cp "$aia/wa1.pem" "$aia/issuers/wa1.pem"
    quiet openssl x509 -in "$aia/wa1.pem" -outform DER -out "$aia/issuers/wa1.crt"
    quiet openssl x509 -in other.pem -outform DER -out "$aia/issuers/other.crt"
    quiet openssl crl2pkcs7 -nocrl -certfile other.pem -certfile "$aia/wa1.pem" -outform DER -out "$aia/issuers/wa1.p7c"
    # wa1's name and key once more, issued by an authority nobody has,
    # at the address it names for its own issuer's.
    quiet openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout loop.key -out loop.pem -days 3650 -subj "/CN=Mlx Loop CA" \
        -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign"
    {
        printf '[ca]\nbasicConstraints = critical, CA:TRUE\nkeyUsage = critical, keyCertSign, cRLSign\n'
        printf 'subjectKeyIdentifier = hash\nauthorityKeyIdentifier = keyid\n'
        printf 'authorityInfoAccess = caIssuers;URI:%s/loop.crt\n' "$issuers"
    } > loop.cnf
    quiet openssl x509 -req -in wa1.csr -CA loop.pem -CAkey loop.key -set_serial 0x1005 -outform DER -out "$aia/issuers/loop.crt" -days 2000 \
        -extfile loop.cnf -extensions ca -sha256
    quiet openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout "$aia/leaf.key" -out aia-leaf.csr -subj "/CN=*.google.test"
    serial=$((0x3000))
    # aia_server NAME ADDRESS: the server's certificate with ADDRESS for
    # its issuer's.
    aia_server() {
        local name=$1 address=$2
        serial=$((serial + 1))
        sed "s|caIssuers;URI:http://pki.test/inter.crt|caIssuers;URI:$address|" extensions.cnf > aia.cnf
        quiet openssl x509 -req -in aia-leaf.csr -CA "$aia/wa1.pem" -CAkey "$aia/wa1.key" -set_serial "$serial" -out "$aia/leaf-$name.pem" -days 90 \
            -extfile aia.cnf -extensions server -sha256
    }
    aia_server found "$issuers/wa1.crt"
    aia_server missing "$issuers/nothing.crt"
    aia_server large "$issuers/large"
    aia_server slow "$issuers/slow/wa1.crt"
    aia_server wrong "$issuers/other.crt"
    aia_server loop "$issuers/loop.crt"
    aia_server circle "$issuers/circle"
    aia_server moved "$issuers/moved/wa1.crt"
    aia_server p7 "$issuers/wa1.p7c"
    aia_server pem "$issuers/wa1.pem"
    aia_server user "${issuers/:\/\//:\/\/user:secret@}/wa1.crt"
    aia_server https "https://${issuers#*://}/wa1.crt"
    rm -f loop.key loop.pem loop.cnf aia.cnf
fi
rm -rf ./*.csr ./*.srl db
