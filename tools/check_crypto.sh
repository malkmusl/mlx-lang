#!/usr/bin/env bash
# Checks std.crypto (std/src/crypto, std.aes, std.sha1, std.sha2) against
# OpenSSL and published vectors, each question asked twice: of the code in
# the processor's own instructions (std.crypto.machine) and of the Mlx code
# beside it, which other processors run.
#
#   - what is written by tools/crypto/generate.py (the machine code of
#     tools/crypto/*.s as string literals, the tables of points) is what
#     its sources give; skipped without GNU as;
#   - tests/support/crypto_answers.mlx answers tools/crypto/compare.py's
#     questions as Python's cryptography (OpenSSL) and Python's integers
#     do: ECDSA, ECDH and signing on P-256, P-384 and P-521 with the
#     corners of their formulas and what must be refused, X25519, Ed25519,
#     RSA verification of 1024 to 5120 bits, powers modulo any odd number,
#     hashes, HMAC, AES, AES-GCM and ChaCha20-Poly1305. Also what no
#     random question comes to: products, sums and differences of numbers
#     whose limbs lie on the edge of a carry; numbers right modulo the
#     order or the prime and one too large; RSA blocks and Ed25519 keys
#     wrong in one place that is otherwise signed as it should be; a GCM
#     counter and a Poly1305 sum that go over their end. The seed is said,
#     to ask the same again;
#   - no branch and no address depends on a secret: key pairs, ECDH,
#     signing, X25519, Ed25519, a private power, the ciphers and HMAC run
#     under valgrind on secrets it takes for undefined
#     (tests/support/crypto_secrets.mlx); skipped without valgrind;
#   - with --wycheproof DIRECTORY, the vectors of Project Wycheproof lying
#     there (its testvectors_v1/*.json; they are not in this repository).
#
# python3 with `cryptography`, GNU as and valgrind are only tools to test
# with.
#
#   tools/check_crypto.sh [--cases N] [--seed N] [--wycheproof DIRECTORY] [--compiler COMPILER]
#
# Exit status: 0 all as it should be; 1 something differs; 2 it could not
# run.
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
compiler=""
cases=40
seed=()
vectors=""
while [[ $# -gt 0 ]]; do
    case $1 in
        --cases) cases=$2; shift 2 ;;
        --seed) seed=(--seed "$2"); shift 2 ;;
        --wycheproof) vectors=$(cd "$2" && pwd); shift 2 ;;
        --compiler) compiler=$(realpath "$2"); shift 2 ;;
        *) echo "check_crypto.sh: unknown argument $1" >&2; exit 2 ;;
    esac
done
cd "$repo_root"
command -v python3 > /dev/null || { echo "check_crypto.sh: needs python3" >&2; exit 2; }
python3 -c "import cryptography" 2> /dev/null || { echo "check_crypto.sh: python3 has no cryptography module (OpenSSL to compare with)" >&2; exit 2; }
[[ -n $compiler ]] || compiler=$(tools/ensure_compiler.sh)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
failures=0

if command -v as > /dev/null && command -v objcopy > /dev/null; then
    if python3 tools/crypto/generate.py --check; then
        echo "ok   the machine code and the tables are what tools/crypto gives"
    else
        echo "FAIL std/src/crypto has other machine code or tables than tools/crypto gives (tools/crypto/generate.py writes them)"
        failures=$((failures + 1))
    fi
else
    echo "skip the machine code against its sources: no GNU as here"
fi

"$compiler" --quiet tests/support/crypto_answers.mlx -o "$work/crypto_answers"
if python3 tools/crypto/compare.py "$work/crypto_answers" --cases "$cases" "${seed[@]}"; then
    echo "ok   the same answers as OpenSSL, both ways"
else
    echo "FAIL other answers than OpenSSL's"
    failures=$((failures + 1))
fi

# What memcheck has to say of a part of crypto_secrets: the functions whose
# branches or addresses depend on a secret, with how many of each.
depends() {
    local log=$work/memcheck.log
    if ! valgrind --error-limit=no --log-file="$log" "$work/crypto_secrets" "$@"; then
        echo "did not run"
        return
    fi
    { grep -A1 -E "Conditional jump|uninitialised" "$log" || true; } | sed -n 's/^.* at 0x[0-9A-F]*: [^ ]*:\([A-Za-z0-9_]*\) (.*$/\1/p' \
        | sort | uniq -c | awk '{ printf "%s%s %s", (NR > 1 ? ", " : ""), $2, $1 }'
}

if command -v valgrind > /dev/null && [[ $(uname -m) == x86_64 ]]; then
    "$compiler" --quiet tests/support/crypto_secrets.mlx -o "$work/crypto_secrets"
    # A scalar of 0 or past the order, infinity, r or s of 0: looked for,
    # and never so for a proper key.
    refusals="affine 3, ecdh 1, ecdsaSignWith 4, publicKey 1, scalarFromBytes 4"
    wrong=0
    for way in "" portable; do
        for part in control p256 p384 p521 curve25519 power ciphers; do
            case $part in
                control) expected="control 3" ;;
                p*[0-9]) expected=$refusals ;;
                *) expected="" ;;
            esac
            found=$(depends "$part" ${way:+"$way"})
            if [[ $found != "$expected" ]]; then
                echo "$part${way:+ ($way)}: depends on a secret: ${found:-nothing}; expected: ${expected:-nothing}"
                wrong=1
            fi
        done
    done
    if [[ $wrong -eq 0 ]]; then
        echo "ok   no branch and no address depends on a secret, both ways"
    else
        echo "FAIL a branch or an address depends on a secret"
        failures=$((failures + 1))
    fi
else
    echo "skip secrets under valgrind: none here"
fi

if [[ -n $vectors ]]; then
    if python3 -I tools/crypto/compare.py "$work/crypto_answers" --wycheproof "$vectors"; then
        echo "ok   Project Wycheproof's vectors, both ways"
    else
        echo "FAIL Project Wycheproof's vectors"
        failures=$((failures + 1))
    fi
fi

if [[ $failures -ne 0 ]]; then
    echo "$failures checks of std.crypto failed"
    exit 1
fi
echo "all checks of std.crypto passed"
