#!/usr/bin/env python3
"""Compares what std.crypto answers (tests/support/crypto_answers.mlx,
compiled) with OpenSSL's answers through Python's `cryptography`, with
arithmetic done here, and with the vectors of Project Wycheproof.

    python3 -I tools/crypto/compare.py PROGRAM [--cases N] [--seed N]
    python3 -I tools/crypto/compare.py PROGRAM --wycheproof DIRECTORY

Every question is asked twice: of the code in the processor's own
instructions and of the Mlx code (`PROGRAM portable`). DIRECTORY has the
JSON files of Wycheproof's testvectors_v1 (none of it is in this
repository). Only a tool to test with: nothing here is part of what is
built.
"""
import argparse
import hashlib
import hmac
import json
import os
import random
import subprocess
import sys

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec, ed25519, padding, rsa, x25519
from cryptography.hazmat.primitives.asymmetric.utils import Prehashed, encode_dss_signature, decode_dss_signature
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
from cryptography.hazmat.primitives.ciphers.aead import AESGCM, ChaCha20Poly1305

HASH, HMAC, ECDSA, ECDH, EC_PUBLIC, EC_SIGN, EC_MULTIPLY = 1, 2, 3, 4, 5, 6, 7
X25519, X25519_BASE, ED_VERIFY, ED_PUBLIC, ED_SIGN = 8, 9, 10, 11, 12
RSA_PKCS1, RSA_PSS, GCM_SEAL, GCM_OPEN, CHACHA_SEAL, CHACHA_OPEN, AES, POWER = 13, 14, 15, 16, 17, 18, 19, 20
ARITHMETIC = 21

HASHES = {1: hashes.SHA1(), 2: hashes.SHA256(), 3: hashes.SHA384(), 4: hashes.SHA512()}
HASH_NAMES = {1: "sha1", 2: "sha256", 3: "sha384", 4: "sha512"}
HASH_CODES = {"SHA-1": 1, "SHA-256": 2, "SHA-384": 3, "SHA-512": 4}

YES, NO = b"\1", b"\0"


def generator(curve):
    encoded = curve.point(1)
    return int.from_bytes(encoded[1:1 + curve.size], "big"), int.from_bytes(encoded[1 + curve.size:], "big")


class Curve:
    def __init__(self, code, curve, size, order, prime):
        self.code, self.curve, self.size, self.n, self.p = code, curve, size, order, prime
        # The curve is y^2 = x^3 - 3x + b, and G is on it.
        x, y = generator(self)
        self.b = (y * y - x**3 + 3 * x) % prime

    def scalar(self, k):
        return k.to_bytes(self.size, "big")

    def point(self, k):
        """k G, 1 <= k < n."""
        return ec.derive_private_key(k, self.curve).public_key().public_bytes(
            serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint)


CURVES = [
    Curve(0, ec.SECP256R1(), 32, 0xffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551,
          2**256 - 2**224 + 2**192 + 2**96 - 1),
    Curve(1, ec.SECP384R1(), 48, int("f" * 48 + "c7634d81f4372ddf581a0db248b0a77aecec196accc52973", 16),
          2**384 - 2**128 - 2**96 + 2**32 - 1),
    Curve(2, ec.SECP521R1(), 66, int("1" + "f" * 64 + "fa51868783bf2f966b7fcc0148f709a5d03bb5c9b8899c47aebb6fb71e91386409", 16),
          2**521 - 1),
]


class Questions:
    def __init__(self):
        self.data = bytearray()
        self.expected = []

    def ask(self, name, operation, fields, expected):
        """`expected` the answer's bytes, or None when only the two
        implementations are compared with each other."""
        self.data += bytes([operation, len(fields)])
        for field in fields:
            self.data += len(field).to_bytes(4, "little") + field
        self.expected.append((name, expected, fields))

    def compare(self, program):
        failures = 0
        answers = []
        for arguments in ([], ["portable"]):
            run = subprocess.run([program] + arguments, input=bytes(self.data), capture_output=True)
            if run.returncode != 0:
                print("%s %s ended with %d: %s" % (program, " ".join(arguments), run.returncode, run.stderr.decode(errors="replace")[:2000]))
                return 1
            answers.append(split(run.stdout))
        for which, given in zip(("machine", "portable"), answers):
            if len(given) != len(self.expected):
                print("%s: %d answers to %d questions" % (which, len(given), len(self.expected)))
                return 1
            for (name, expected, fields), answer in zip(self.expected, given):
                if expected is not None and answer != expected:
                    failures += 1
                    if failures <= 10:
                        print("%s: %s: %s instead of %s\n    %s" % (which, name, answer.hex()[:200], expected.hex()[:200], " ".join(f.hex()[:300] for f in fields)))
        for (name, expected, fields), first, second in zip(self.expected, *answers):
            if first != second:
                failures += 1
                if failures <= 10:
                    print("%s: machine %s, portable %s\n    %s" % (name, first.hex()[:200], second.hex()[:200], " ".join(f.hex()[:300] for f in fields)))
        return failures


def split(data):
    answers, at = [], 0
    while at < len(data):
        length = int.from_bytes(data[at:at + 4], "little")
        answers.append(data[at + 4:at + 4 + length])
        at += 4 + length
    return answers


def whether(yes):
    return YES if yes else NO


# --- Random questions and corner cases --------------------------------

def ecdsa_from(curve, d, u, v):
    """A signature whose verification computes u G + v Q for Q = d G, and
    whether it holds: (digest, r, s, valid)."""
    n = curve.n
    k = (u + v * d) % n
    if k == 0:
        r = random.randrange(1, n)
    else:
        r = int.from_bytes(curve.point(k)[1:1 + curve.size], "big") % n
    s = r * pow(v, -1, n) % n
    e = u * s % n
    spare = curve.size * 8 - n.bit_length()
    return (e << spare).to_bytes(curve.size, "big"), curve.scalar(r), curve.scalar(s), k != 0


# Points as pairs of numbers, None the one at infinity (slow, and only for
# points nobody knows a scalar of).
def lifted(curve, x):
    """The point with this x, if there is one."""
    p = curve.p
    square = (x**3 - 3 * x + curve.b) % p
    y = pow(square, (p + 1) // 4, p)
    if y * y % p != square:
        return None
    return x, random.choice([y, p - y])


def plus(curve, first, second):
    p = curve.p
    if first is None or second is None:
        return first or second
    if first[0] == second[0]:
        if (first[1] + second[1]) % p == 0:
            return None
        slope = (3 * first[0]**2 - 3) * pow(2 * first[1], -1, p) % p
    else:
        slope = (second[1] - first[1]) * pow(second[0] - first[0], -1, p) % p
    x = (slope**2 - first[0] - second[0]) % p
    return x, (slope * (first[0] - x) - first[1]) % p


def times(curve, scalar, point):
    total = None
    while scalar:
        if scalar & 1:
            total = plus(curve, total, point)
        point = plus(curve, point, point)
        scalar >>= 1
    return total


def one_too_large(q, curve, d, key):
    n, c = curve.n, bytes([curve.code])
    # Signatures (a digest, r, s) that hold but for a number that is one
    # order or one prime too large: right modulo it, and refused.
    def signed(r, nonce, s):
        """A digest whose signature with NONCE has this R and S."""
        e = (s * nonce - r * d) % n
        return (e << (curve.size * 8 - n.bit_length())).to_bytes(curve.size, "big")
    past = 2**(8 * curve.size)
    for nonce in [1, 2, random.randrange(1, n)]:
        x = int.from_bytes(curve.point(nonce)[1:1 + curve.size], "big")
        low = random.randrange(1, min(n, past - n))
        e = signed(x % n, nonce, low)
        q.ask("ecdsa, a small s", ECDSA, [c, key, e, curve.scalar(x % n), curve.scalar(low)], YES)
        q.ask("ecdsa s + n", ECDSA, [c, key, e, curve.scalar(x % n), curve.scalar(low + n)], NO)
        # r + n is the point's x only while it is below the prime: here it
        # is that x and the prime.
        far = x + curve.p - n
        if 0 < far < n and far != x % n:
            q.ask("ecdsa r + n = x + p", ECDSA, [c, key, signed(far, nonce, low), curve.scalar(far), curve.scalar(low)], NO)
    # A point whose x lies between the order and the prime: r is x - n and
    # not x. (No key's owner finds a nonce for such a point; a key made for
    # the signature does: Q = (s R - e G) / r.)
    if n < curve.p:
        found = 0
        x = n
        while found < 3:
            x += random.randrange(1, 1000)
            point = lifted(curve, x)
            if point is None:
                continue
            found += 1
            s = random.randrange(1, n)
            e = random.randrange(1, n)
            r = x - n
            made = plus(curve, times(curve, s * pow(r, -1, n) % n, point), times(curve, -e * pow(r, -1, n) % n, generator(curve)))
            digest_e = (e << (curve.size * 8 - n.bit_length())).to_bytes(curve.size, "big")
            bent = b"\4" + curve.scalar(made[0]) + curve.scalar(made[1])
            q.ask("ecdsa r = x - n", ECDSA, [c, bent, digest_e, curve.scalar(r), curve.scalar(s)], YES)
            q.ask("ecdsa r = x above n", ECDSA, [c, bent, digest_e, curve.scalar(x), curve.scalar(s)], NO)
    # Points of the curve with the prime added to a coordinate.
    small = 0
    x = 0
    while small < 3:
        x += random.randrange(1, 50)
        point = lifted(curve, x)
        if point is None:
            continue
        small += 1
        for scalar in [1, 2, n - 1]:
            wanted = times(curve, scalar, point)
            q.ask("ecdh with a small x", ECDH, [c, curve.scalar(scalar), b"\4" + curve.scalar(x) + curve.scalar(point[1])], YES + curve.scalar(wanted[0]))
        q.ask("ecdh x + p", ECDH, [c, curve.scalar(1), b"\4" + curve.scalar(x + curve.p) + curve.scalar(point[1])], NO)
        q.ask("ecdh compressed x + p", ECDH, [c, curve.scalar(1), bytes([2 + (point[1] & 1)]) + curve.scalar(x + curve.p)], NO)
        if point[1] + curve.p < past:
            q.ask("ecdh y + p", ECDH, [c, curve.scalar(1), b"\4" + curve.scalar(x) + curve.scalar(point[1] + curve.p)], NO)


def elliptic(q, curve, cases):
    n, c = curve.n, bytes([curve.code])
    # The ladder's corners: small and large scalars, keys that are small
    # multiples of the generator, so that equal and opposite points and
    # infinity meet in it.
    small = [1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 128, 129, 255, 256, 257]
    edges = small + [n - x for x in small] + [(n + 1) // 2, (n - 1) // 2, 2**(n.bit_length() - 1), 2**128, 2**128 - 1, 2**64]
    count = max(40, cases * 2)
    for index in range(count):
        d = random.choice(edges)
        u = random.choice(edges + [0] * 6)
        v = random.choice(edges)
        if index % 4 == 0:
            # Infinity, or a last step that doubles.
            u = (random.choice([0, 1, 2]) - v * d) % n if index % 8 else v * d % n
        digest, r, s, valid = ecdsa_from(curve, d, u, v)
        q.ask("ecdsa corner d=%x u=%x v=%x" % (d, u, v), ECDSA, [c, curve.point(d), digest, r, s], whether(valid))
    for index in range(cases):
        private = ec.generate_private_key(curve.curve)
        d = private.private_numbers().private_value
        key = curve.point(d)
        code = random.choice([1, 2, 3, 4])
        digest = random.randbytes(HASHES[code].digest_size)
        r, s = decode_dss_signature(private.sign(digest, ec.ECDSA(Prehashed(HASHES[code]))))
        if index % 3 == 1:
            key = private.public_key().public_bytes(serialization.Encoding.X962, serialization.PublicFormat.CompressedPoint)
        fields = [c, key, digest, curve.scalar(r), curve.scalar(s)]
        q.ask("ecdsa", ECDSA, fields, YES)
        # One bit of something else.
        which = random.choice([1, 2, 3, 4])
        bad = bytearray(fields[which])
        bad[random.randrange(len(bad))] ^= 1 << random.randrange(8)
        fields[which] = bytes(bad)
        valid = False
        try:
            public = ec.EllipticCurvePublicKey.from_encoded_point(curve.curve, fields[1])
            public.verify(encode_dss_signature(int.from_bytes(fields[3], "big"), int.from_bytes(fields[4], "big")), fields[2], ec.ECDSA(Prehashed(HASHES[code])))
            valid = True
        except (InvalidSignature, ValueError):
            pass
        q.ask("ecdsa with a bit turned", ECDSA, fields, whether(valid))
        peer = ec.generate_private_key(curve.curve)
        q.ask("ecdh", ECDH, [c, curve.scalar(d), curve.point(peer.private_numbers().private_value)], YES + private.exchange(ec.ECDH(), peer.public_key()))
        q.ask("public key", EC_PUBLIC, [c, curve.scalar(d)], YES + curve.point(d))
        nonce = random.randrange(1, n)
        e = int.from_bytes(digest[:curve.size], "big")
        r = int.from_bytes(curve.point(nonce)[1:1 + curve.size], "big") % n
        s = pow(nonce, -1, n) * (e + r * d) % n
        q.ask("ecdsa signing", EC_SIGN, [c, curve.scalar(d), digest, curve.scalar(nonce)], YES + curve.scalar(r) + curve.scalar(s))
    # Scalars past the order, and every digit: any number of the curve's
    # limbs times a point.
    limbs = (curve.size + 7) // 8 * 8
    top = 2**(8 * limbs)
    scalars = [0, 1, 2, 7, 8, 9, 15, 16, 17, n - 1, n, n + 1, 2 * n % top, top - 1, top - 8, top // 2, top // 2 - 1, int("8" * 2 * limbs, 16), int("7" * 2 * limbs, 16), int("9" * 2 * limbs, 16)]
    scalars += [n + x for x in range(-9, 10)] + [random.randrange(top) for _ in range(cases)]
    for k in scalars:
        k %= top
        d = random.choice([1, 2, n - 1, random.randrange(1, n)])
        product = k * d % n
        q.ask("multiple %x of %x" % (k, d), EC_MULTIPLY, [c, k.to_bytes(limbs, "big"), curve.point(d)], YES + (curve.point(product) if product else NO))
    # What must be refused: r and s of 0, n and more, scalars out of
    # range, points off the curve, coordinates not below the prime.
    d = random.randrange(1, n)
    key = curve.point(d)
    digest, r, s, _ = ecdsa_from(curve, d, 5, 7)
    q.ask("ecdsa before the refusals", ECDSA, [c, key, digest, r, s], YES)
    for bad in [0, n, n + 1, 2**(8 * curve.size) - 1, curve.p % 2**(8 * curve.size)]:
        q.ask("ecdsa r=%x" % bad, ECDSA, [c, key, digest, curve.scalar(bad), s], NO)
        q.ask("ecdsa s=%x" % bad, ECDSA, [c, key, digest, r, curve.scalar(bad)], NO)
    q.ask("ecdsa -s", ECDSA, [c, key, digest, r, curve.scalar(n - int.from_bytes(s, "big"))], YES)
    if int.from_bytes(r, "big") + n < 2**(8 * curve.size):
        q.ask("ecdsa r + n", ECDSA, [c, key, digest, curve.scalar(int.from_bytes(r, "big") + n), s], NO)
    one_too_large(q, curve, d, key)
    for bad in [0, n, n + 1, 2**(8 * curve.size) - 1]:
        q.ask("ecdh scalar %x" % bad, ECDH, [c, curve.scalar(bad), key], NO)
        q.ask("public key of %x" % bad, EC_PUBLIC, [c, curve.scalar(bad)], NO)
    x, y = key[1:1 + curve.size], key[1 + curve.size:]
    one = curve.scalar(1)
    y1 = curve.scalar((int.from_bytes(y, "big") + 1) % curve.p)
    points = [b"\4" + x + y1, b"\4" + y + x, b"\4" + bytes(2 * curve.size), b"\0", b"", b"\5" + x + y, b"\4" + x, b"\4" + x + y + b"\0",
              b"\2" + x + y, b"\4" + curve.scalar(curve.p) + y, b"\4" + x + curve.scalar(curve.p)]
    if curve.p + 5 < 2**(8 * curve.size):
        points.append(b"\2" + curve.scalar(curve.p + 5))
    for bad in points:
        q.ask("point " + bad.hex(), ECDH, [c, one, bad], NO)
        q.ask("point " + bad.hex(), ECDSA, [c, bad, digest, r, s], NO)
    for _ in range(max(8, cases // 4)):
        # Compressed points: half of all x are on no point.
        x = random.randrange(curve.p)
        encoded = bytes([random.choice([2, 3])]) + curve.scalar(x)
        try:
            point = ec.EllipticCurvePublicKey.from_encoded_point(curve.curve, encoded).public_bytes(serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint)
            expected = YES + point[1:1 + curve.size]
        except ValueError:
            expected = NO
        q.ask("compressed point", ECDH, [c, one, encoded], expected)


def edwards_encodings(q):
    """Keys of a point in another dress than its one: y with the prime added,
    0 with a sign (RFC 8032 5.1.3 refuses both). Of a key whose point has
    order 1, 2 or 4 signatures can be made without any secret: R = s B
    holds where the hash is a multiple of 4. So each question is asked for
    the right encoding too, which holds."""
    prime, order = 2**255 - 19, 2**252 + 27742317777372353535851937790883648493
    root = pow(2, (prime - 1) // 4, prime)
    # (s B out of the library: the public key of a seed, whose scalar is
    # known. That is clamped, so it is taken modulo the order.)
    seed = random.randbytes(32)
    clamped = bytearray(hashlib.sha512(seed).digest()[:32])
    clamped[0] &= 248
    clamped[31] = clamped[31] & 127 | 64
    scalar = int.from_bytes(clamped, "little") % order
    r = ed25519.Ed25519PrivateKey.from_private_bytes(seed).public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)
    signature = r + scalar.to_bytes(32, "little")

    def encoded(y, sign):
        return (y | sign << 255).to_bytes(32, "little")
    odd = root & 1
    for name, key, answer in [("order 1", encoded(1, 0), YES), ("order 1, y + p", encoded(1 + prime, 0), NO), ("order 1, -0", encoded(1, 1), NO), ("order 1, y + p, -0", encoded(1 + prime, 1), NO),
                              ("order 2", encoded(prime - 1, 0), YES), ("order 2, -0", encoded(prime - 1, 1), NO),
                              ("order 4", encoded(0, odd), YES), ("order 4, the other", encoded(0, 1 - odd), YES), ("order 4, y + p", encoded(prime, odd), NO), ("order 4, y + p, the other", encoded(prime, 1 - odd), NO)]:
        message = b""
        while int.from_bytes(hashlib.sha512(r + key + message).digest(), "little") % order % 4:
            message = random.randbytes(8)
        q.ask("ed25519, a key of " + name, ED_VERIFY, [key, message, signature], answer)


def edwards(q, cases):
    edwards_encodings(q)
    raw = (serialization.Encoding.Raw, serialization.PublicFormat.Raw)
    for index in range(cases):
        scalar, other = random.randbytes(32), x25519.X25519PrivateKey.from_private_bytes(random.randbytes(32))
        private = x25519.X25519PrivateKey.from_private_bytes(scalar)
        q.ask("x25519 base", X25519_BASE, [scalar], private.public_key().public_bytes(*raw))
        q.ask("x25519", X25519, [scalar, other.public_key().public_bytes(*raw)], YES + private.exchange(other.public_key()))
        # Any 32 bytes are a coordinate, on the curve or its twist.
        u = random.choice([random.randbytes(32), (2**255 - random.randrange(1, 40)).to_bytes(32, "little"), random.randrange(40).to_bytes(32, "little"), (2**256 - random.randrange(1, 60)).to_bytes(32, "little")])
        try:
            expected = YES + private.exchange(x25519.X25519PublicKey.from_public_bytes(u))
        except ValueError:
            expected = NO
        q.ask("x25519 of " + u.hex(), X25519, [scalar, u], expected)
        seed = random.randbytes(32)
        message = random.randbytes(random.choice([0, 1, 32, 63, 64, 100, 200]))
        key = ed25519.Ed25519PrivateKey.from_private_bytes(seed)
        public = key.public_key().public_bytes(*raw)
        signature = key.sign(message)
        q.ask("ed25519 public", ED_PUBLIC, [seed], public)
        q.ask("ed25519 sign", ED_SIGN, [seed, message], signature)
        q.ask("ed25519 verify", ED_VERIFY, [public, message, signature], YES)
        bad = bytearray(signature)
        bad[random.randrange(64)] ^= 1 << random.randrange(8)
        q.ask("ed25519 with a bit turned", ED_VERIFY, [public, message, bytes(bad)], NO)
        order = 2**252 + 27742317777372353535851937790883648493
        s = int.from_bytes(signature[32:], "little") + order
        q.ask("ed25519 s + L", ED_VERIFY, [public, message, signature[:32] + s.to_bytes(32, "little")], NO)


# DigestInfo up to the digest (RFC 8017 9.2, note 1).
DIGEST_INFO = {1: "3021300906052b0e03021a05000414", 2: "3031300d060960864801650304020105000420",
               3: "3041300d060960864801650304020205000430", 4: "3051300d060960864801650304020305000440"}


def mask_of(code, seed, length):
    name = HASH_NAMES[code]
    return b"".join(hashlib.new(name, seed + index.to_bytes(4, "big")).digest() for index in range(length // 20 + 1))[:length]


def pss_block(bits, code, digest, salt, zero=0, one=1, end=0xbc, top=0):
    """RFC 8017 9.1.1's block for a modulus of BITS bits, as an integer; the
    rest says what is wrong with it: a byte of the zeroes, the 1 after
    them, the last byte, the bits above the block's."""
    name, size = HASH_NAMES[code], len(digest)
    length = (bits - 1 + 7) // 8
    hashed = hashlib.new(name, bytes(8) + digest + salt).digest()
    db = bytearray(length - size - len(salt) - 2) + bytes([one]) + salt
    if zero:
        db[random.randrange(1, length - size - len(salt) - 2)] = zero
    block = bytearray(a ^ b for a, b in zip(db, mask_of(code, hashed, len(db))))
    spare = 8 * length - (bits - 1)
    block[0] &= 0xff >> spare
    if top:
        block[0] |= 0x80
    return int.from_bytes(bytes(block) + hashed + bytes([end]), "big")


def rsa_forged(q, private, bits, n, e):
    """Blocks with one thing wrong, signed with the key as right ones are:
    what a verifier that looks at a part of the block only takes."""
    secret, modulus = private.private_numbers(), private.public_key().public_numbers().n
    size = len(n)

    def signed(block):
        """block^d, by way of the two primes."""
        first, second = pow(block, secret.dmp1, secret.p), pow(block, secret.dmq1, secret.q)
        return (second + (first - second) * secret.iqmp % secret.p * secret.q).to_bytes(size, "big")
    code = random.choice([1, 2, 3])
    digest = random.randbytes(HASHES[code].digest_size)
    info = bytes.fromhex(DIGEST_INFO[code]) + digest
    without = bytes([info[0], info[1] - 2, info[2], info[3] - 2]) + info[4:info[3] + 2] + info[info[3] + 4:]
    fill = size - 3 - len(info)
    ask = lambda name, block, answer: q.ask("rsa pkcs1, " + name, RSA_PKCS1, [n, e, bytes([code]), digest, signed(int.from_bytes(block, "big"))], answer)
    right = b"\0\1" + b"\xff" * fill + b"\0" + info
    ask("built here", right, YES)
    ask("of type 2", b"\0\2" + right[2:], NO)
    ask("of type 0", b"\0\0" + right[2:], NO)
    ask("a byte of the padding", right[:10] + b"\xfe" + right[11:], NO)
    ask("no zero after the padding", right[:2 + fill] + b"\1" + info, NO)
    ask("short padding and bytes at the end", b"\0\1" + b"\xff" * 8 + b"\0" + info + random.randbytes(fill - 8), NO)
    ask("short padding and bytes before", b"\0\1" + b"\xff" * 8 + b"\0" + random.randbytes(fill - 8) + info, NO)
    ask("without the NULL", b"\0\1" + b"\xff" * (fill + 2) + b"\0" + without, NO)
    ask("another hash's name", right.replace(bytes.fromhex(DIGEST_INFO[code]), bytes.fromhex(DIGEST_INFO[code])[:-6] + b"\x7f" + bytes.fromhex(DIGEST_INFO[code])[-5:]), NO)
    good = signed(int.from_bytes(right, "big"))
    for name, bent in [("a zero before it", b"\0" + good), ("a zero after it", good + b"\0"), ("a byte short", good[1:]), ("nothing", b""), ("its last byte cut", good[:-1]), ("many zeroes before it", bytes(600) + good)]:
        q.ask("rsa pkcs1, " + name, RSA_PKCS1, [n, e, bytes([code]), digest, bent], NO)
    # (A signature that begins with a zero, without it.)
    if bits == 1024:
        while True:
            other = random.randbytes(HASHES[code].digest_size)
            short = signed(int.from_bytes(right[:-len(digest)] + other, "big"))
            if short[0] == 0:
                break
        q.ask("rsa pkcs1, begins with a zero", RSA_PKCS1, [n, e, bytes([code]), other, short], YES)
        q.ask("rsa pkcs1, that zero cut off", RSA_PKCS1, [n, e, bytes([code]), other, short[1:]], NO)
    salt = random.randbytes(random.choice([0, 20, HASHES[code].digest_size]))
    for name, wrong in [("built here", {}), ("a zero is none", {"zero": 1}), ("a zero is none", {"zero": 0x80}), ("no 1", {"one": 0}), ("a 2 for the 1", {"one": 2}), ("0xbd at the end", {"end": 0xbd}), ("0 at the end", {"end": 0}), ("a bit above", {"top": 1})]:
        if "top" in wrong and bits % 8 == 1:
            continue
        for _ in range(20):
            block = pss_block(bits, code, digest, salt, **wrong)
            if block < modulus:
                break
            salt = random.randbytes(len(salt)) if salt else salt
        else:
            continue
        # (Where the block is a byte shorter than the modulus what it is
        # signed as is the same number.)
        q.ask("rsa pss, " + name, RSA_PSS, [n, e, bytes([code]), digest, signed(block), bytes([len(salt)])], NO if wrong else YES)
        if not wrong:
            for other in {0, 20, 32, 48, len(salt) + 1} - {len(salt)}:
                if size >= HASHES[code].digest_size + other + 2:
                    q.ask("rsa pss, another length of salt", RSA_PSS, [n, e, bytes([code]), digest, signed(block), bytes([other])], NO)


def rsa_signatures(q, cases):
    for bits in (1024, 2048, 3072, 4096, 2056, 5120):
        for exponent in (65537, 3):
            if bits > 4096 and exponent == 3:
                continue
            private = rsa.generate_private_key(exponent, bits)
            numbers = private.public_key().public_numbers()
            n, e = numbers.n.to_bytes((bits + 7) // 8, "big"), exponent.to_bytes(3, "big").lstrip(b"\0")
            for _ in range(max(2, cases // 20)):
                code = random.choice([1, 2, 3, 4])
                digest = random.randbytes(HASHES[code].digest_size)
                signature = private.sign(digest, padding.PKCS1v15(), Prehashed(HASHES[code]))
                fields = [n, e, bytes([code]), digest, signature]
                q.ask("rsa %d pkcs1" % bits, RSA_PKCS1, fields, YES)
                bad = bytearray(signature)
                bad[random.randrange(1, len(bad))] ^= 1 << random.randrange(8)
                q.ask("rsa pkcs1 with a bit turned", RSA_PKCS1, fields[:4] + [bytes(bad)], NO)
                larger = int.from_bytes(signature, "big") + numbers.n
                if larger < 256**len(signature):
                    q.ask("rsa s + n", RSA_PKCS1, fields[:4] + [larger.to_bytes(len(signature), "big")], NO)
                salt = random.choice([0, 20, HASHES[code].digest_size])
                if bits == 1024 and code == 4:
                    salt = 0
                signature = private.sign(digest, padding.PSS(padding.MGF1(HASHES[code]), salt), Prehashed(HASHES[code]))
                fields = [n, e, bytes([code]), digest, signature, bytes([salt])]
                q.ask("rsa %d pss" % bits, RSA_PSS, fields, YES)
                bad = bytearray(digest)
                bad[random.randrange(len(bad))] ^= 1 << random.randrange(8)
                q.ask("rsa pss of another digest", RSA_PSS, fields[:3] + [bytes(bad)] + fields[4:], NO)
            rsa_forged(q, private, bits, n, e)


def powers(q, cases):
    for index in range(cases):
        limbs = random.choice([1, 2, 3, 4, 4, 5, 6, 7, 8, 9, 12, 16, 17, 33])
        if index % 50 == 0:
            limbs = random.choice([64, 65, 100, 256])
        bits = 64 * limbs - random.choice([0, 0, 0, 1, 7, 8, 55, 63]) if index % 5 else 64 * limbs
        modulus = random.getrandbits(bits) | 1 | 1 << (bits - 1)
        if index % 7 == 0:
            modulus = 2**bits - random.choice([1, 3, 5, 189])
        modulus = max(modulus, 3) | 1
        size = (modulus.bit_length() + 7) // 8
        base = random.choice([random.randbytes(random.randrange(1, 2 * size + 1)), modulus.to_bytes(size, "big"), (modulus - 1).to_bytes(size, "big"), bytes(size), b"\xff" * (2 * size)])
        length = 2 if limbs > 60 else random.choice([1, 3, 3, 8, 32])
        exponent = random.choice([random.randbytes(length), (65537).to_bytes(3, "big"), b"\0", b"\1", b"\0\0\3"])
        b = int.from_bytes(base, "big") % modulus
        expected = pow(b, int.from_bytes(exponent, "big"), modulus)
        q.ask("power of %d bits" % modulus.bit_length(), POWER, [modulus.to_bytes(size, "big"), base, exponent], YES + b.to_bytes(size, "big") + expected.to_bytes(size, "big"))
    for even in (b"\2", b"\1", b"\0", (2**256 - 2).to_bytes(32, "big")):
        q.ask("a modulus that is none", POWER, [even, b"\1", b"\3"], NO)


# Limbs on the edge of a carry: by chance alone some carries are wanted
# once in 2^32 numbers and less, and a signature with one of them wrong is
# not found by asking for signatures.
EDGES = [0, 1, 2, 0xffffffff, 2**32, 2**64 - 2**32, 2**64 - 2**32 + 1, 0xfffffffeffffffff, 2**64 - 2, 2**64 - 1, 2**63, 2**63 - 1]


def edged(modulus, limbs):
    """A number below the modulus, most of its limbs on an edge."""
    way = random.randrange(12)
    if way == 0:
        return random.choice([0, 1, 2, modulus - 1, modulus - 2, 2**(64 * limbs) % modulus, modulus // 2, modulus // 2 + 1])
    if way == 1:
        return random.randrange(modulus)
    if way == 2:
        return (modulus - 1 - random.getrandbits(random.randrange(1, 64 * limbs))) % modulus
    return sum(random.choice(EDGES + [random.getrandbits(64)] * 3) << (64 * i) for i in range(limbs)) % modulus


def arithmetic(q, cases):
    for index in range(100 * cases):
        which = index % 3
        if which < 2:
            modulus = CURVES[which].p
        else:
            limbs = random.choice([1, 2, 3, 4, 4, 4, 5, 6, 6, 8, 9, 16, 33, 64])
            modulus = sum(random.choice(EDGES + [random.getrandbits(64)] * 3) << (64 * i) for i in range(limbs)) | 1 | 2**(64 * limbs - random.randrange(1, 64))
        limbs = (modulus.bit_length() + 63) // 64
        size, r = 8 * limbs, 2**(64 * limbs)
        a, b = edged(modulus, limbs), edged(modulus, limbs)
        if index % 8 == 0 and a:
            # A product (of numbers as they are kept, times R) of a wanted value.
            if which < 2:
                b = edged(modulus, limbs) * r * pow(a, -1, modulus) % modulus
        inverse = pow(r, -1, modulus)
        results = [a * b * inverse % modulus, a * a * inverse % modulus, (a + b) % modulus, (a - b) % modulus]
        q.ask("arithmetic, %d limbs" % limbs, ARITHMETIC, [bytes([which])] + [x.to_bytes(size, "big") for x in (modulus, a, b)],
              YES + b"".join(x.to_bytes(size, "big") for x in results))


def ghash_times(x, y):
    """The product of two of GHASH's numbers, the first bit the highest."""
    product = 0
    for bit in range(127, -1, -1):
        if x >> bit & 1:
            product ^= y
        y = y >> 1 ^ (0xe1 << 120 if y & 1 else 0)
    return product


def wrapping_nonce(key, left):
    """A nonce of 16 bytes with which GCM's 32-bit counter comes to its
    end `left` blocks after the first."""
    zero = Cipher(algorithms.AES(key), modes.ECB()).encryptor().update(bytes(16))
    h = int.from_bytes(zero, "big")
    inverse, power = 1 << 127, h
    for _ in range(127):
        power = ghash_times(power, power)
        inverse = ghash_times(inverse, power)
    first = random.getrandbits(96) << 32 | 2**32 - left
    return ghash_times(ghash_times(first, inverse) ^ 128, inverse).to_bytes(16, "big")


POLY = 2**130 - 5


def text_of_sum(key, nonce, wanted):
    """A text of 48 bytes whose Poly1305 sum, before the key's second half
    is added, is `wanted` modulo 2^130 - 5: the last reduction's cases."""
    stream = Cipher(algorithms.ChaCha20(key, bytes(4) + nonce), None).encryptor().update(bytes(128))
    r = int.from_bytes(stream[:16], "little") & 0x0ffffffc0ffffffc0ffffffc0fffffff
    back = pow(r, -1, POLY)
    while True:
        start = random.randbytes(32)
        total = 0
        for at in (0, 16):
            total = (total + int.from_bytes(start[at:at + 16], "little") + 2**128) * r % POLY
        last = ((wanted * back - 2**128 - (48 << 64)) * back - total - 2**128) % POLY
        if last < 2**128:
            sealed = start + last.to_bytes(16, "little")
            return bytes(a ^ b for a, b in zip(sealed, stream[64:112]))


def symmetric_corners(q, cases):
    for index in range(max(4, cases // 4)):
        key = random.randbytes(random.choice([16, 24, 32]))
        iv = wrapping_nonce(key, random.choice([1, 2, 3, 7, 8, 9, 10, 16, 17, 30]))
        text = random.randbytes(random.choice([16, 160, 500, 1000]))
        sealed = AESGCM(key).encrypt(iv, text, b"")
        q.ask("aes-gcm seal over the counter's end", GCM_SEAL, [key, iv, b"", text], YES + sealed)
        q.ask("aes-gcm open over the counter's end", GCM_OPEN, [key, iv, b"", sealed[:-16], sealed[-16:]], YES + text)
    for wanted in list(range(6)) + [POLY - 1, POLY - 2, 2**128, 2**128 - 1, 2**64, 2**129]:
        for _ in range(max(1, cases // 20)):
            key, nonce = random.randbytes(32), random.randbytes(12)
            text = text_of_sum(key, nonce, wanted)
            sealed = ChaCha20Poly1305(key).encrypt(nonce, text, b"")
            q.ask("chacha20-poly1305 seal, sum %d" % wanted, CHACHA_SEAL, [key, nonce, b"", text], sealed)
            q.ask("chacha20-poly1305 open, sum %d" % wanted, CHACHA_OPEN, [key, nonce, b"", sealed[:-16], sealed[-16:]], YES + text)


def symmetric(q, cases):
    symmetric_corners(q, cases)
    lengths = [0, 1, 15, 16, 17, 31, 32, 33, 47, 48, 63, 64, 65, 111, 112, 113, 119, 127, 128, 129, 143, 191, 192, 193, 255, 256, 257, 383, 384, 385, 1000, 1024, 16384]
    for index in range(cases):
        length = lengths[index] if index < len(lengths) else random.randrange(random.choice([40, 300, 3000]))
        text = random.randbytes(length)
        if index % 11 == 3:
            text = b"\xff" * length
        aad = random.randbytes(random.choice([0, 5, 13, 16, 17, 40, 200]))
        for code in HASHES:
            q.ask("hash of %d" % length, HASH, [bytes([code]), text], hashlib.new(HASH_NAMES[code], text).digest())
        key = random.randbytes(random.choice([0, 1, 20, 32, 63, 64, 65, 128, 129, 200]))
        code = random.choice(list(HASHES))
        q.ask("hmac", HMAC, [bytes([code]), key, text], hmac.new(key, text, HASH_NAMES[code]).digest())
        for size in (16, 24, 32):
            key = random.randbytes(size)
            blocks = text[:length // 16 * 16]
            cipher = Cipher(algorithms.AES(key), modes.ECB())
            q.ask("aes", AES, [key, blocks], cipher.encryptor().update(blocks) + cipher.decryptor().update(blocks))
            iv = random.randbytes(random.choice([12, 12, 12, 8, 16, 60]))
            sealed = AESGCM(key).encrypt(iv, text, aad)
            q.ask("aes-gcm seal %d" % length, GCM_SEAL, [key, iv, aad, text], YES + sealed)
            q.ask("aes-gcm open", GCM_OPEN, [key, iv, aad, sealed[:-16], sealed[-16:]], YES + text)
            bad = bytearray(sealed)
            bad[random.randrange(len(bad))] ^= 1 << random.randrange(8)
            q.ask("aes-gcm open with a bit turned", GCM_OPEN, [key, iv, aad, bytes(bad[:-16]), bytes(bad[-16:])], NO)
        key, nonce = random.randbytes(32), random.randbytes(12)
        sealed = ChaCha20Poly1305(key).encrypt(nonce, text, aad)
        q.ask("chacha20-poly1305 seal %d" % length, CHACHA_SEAL, [key, nonce, aad, text], sealed)
        q.ask("chacha20-poly1305 open", CHACHA_OPEN, [key, nonce, aad, sealed[:-16], sealed[-16:]], YES + text)
        bad = bytearray(sealed)
        bad[random.randrange(len(bad))] ^= 1 << random.randrange(8)
        q.ask("chacha20-poly1305 open with a bit turned", CHACHA_OPEN, [key, nonce, aad, bytes(bad[:-16]), bytes(bad[-16:])], NO)


# --- Project Wycheproof -------------------------------------------------

def signature_numbers(der, size):
    """(r, s) of a strictly encoded ECDSA-Sig-Value, as std.x509 reads it;
    None for any other encoding."""
    def integer(at):
        if len(der) < at + 2 or der[at] != 2 or der[at + 1] == 0 or der[at + 1] > 127:
            return None
        body = der[at + 2:at + 2 + der[at + 1]]
        if len(body) != der[at + 1] or body[0] & 128 or (len(body) > 1 and body[0] == 0 and not body[1] & 128):
            return None
        return body, at + 2 + len(body)
    at = 2
    if len(der) < 2 or der[0] != 48:
        return None
    length = der[1]
    if length == 0x81 and len(der) > 2 and der[2] > 127:
        length, at = der[2], 3
    elif length > 127:
        return None
    if at + length != len(der):
        return None
    first = integer(at)
    second = integer(first[1]) if first else None
    if not second or second[1] != len(der):
        return None
    numbers = [n.lstrip(b"\0") for n in (first[0], second[0])]
    return None if any(len(n) > size for n in numbers) else [n or b"\0" for n in numbers]


def wycheproof(q, directory):
    """Asks each file's cases; returns what was read."""
    read = []
    for name in sorted(os.listdir(directory)):
        if not name.endswith(".json"):
            continue
        with open(os.path.join(directory, name)) as file:
            suite = json.load(file)
        before = len(q.expected)
        for group in suite["testGroups"]:
            group["algorithm"] = suite["algorithm"]
            ask = ASKERS.get(group["type"])
            if ask is None:
                continue
            for test in group["tests"]:
                label = "%s %d (%s)" % (name, test["tcId"], test["comment"] or ",".join(test["flags"]))
                result = test["result"]
                question = ask(group, {k: bytes.fromhex(v) if isinstance(v, str) and k not in ("result", "comment", "jwk") else v for k, v in test.items()}, result)
                if question is not None:
                    q.ask(label, *question)
        read.append((name, len(q.expected) - before, suite["numberOfTests"]))
    return read


def curve_named(name):
    return {"secp256r1": CURVES[0], "secp384r1": CURVES[1], "secp521r1": CURVES[2]}.get(name)


def ask_ecdsa(group, test, result):
    curve = curve_named(group["publicKey"]["curve"])
    if curve is None or group["sha"] not in HASH_CODES:
        return None
    numbers = signature_numbers(test["sig"], curve.size)
    if group["type"] == "EcdsaP1363Verify":
        numbers = [test["sig"][:curve.size], test["sig"][curve.size:]] if len(test["sig"]) == 2 * curve.size else None
    if numbers is None:
        # Refused where the encoding is read, before std.crypto.
        assert result != "valid", test
        return None
    digest = hashlib.new(HASH_NAMES[HASH_CODES[group["sha"]]], test["msg"]).digest()
    return ECDSA, [bytes([curve.code]), bytes.fromhex(group["publicKey"]["uncompressed"]), digest] + numbers, whether(result == "valid")


def ask_ecdh(group, test, result):
    curve = curve_named(group["curve"])
    if curve is None or group.get("encoding") != "ecpoint":
        return None
    private = test["private"].lstrip(b"\0").rjust(curve.size, b"\0")
    # "acceptable": compressed points, which may be taken.
    return ECDH, [bytes([curve.code]), private, test["public"]], NO if result == "invalid" else YES + test["shared"]


def ask_x25519(group, test, result):
    return X25519, [test["private"], test["public"]], NO if not any(test["shared"]) else YES + test["shared"]


def ask_eddsa(group, test, result):
    if group["publicKey"]["curve"] != "edwards25519":
        return None
    # "acceptable": keys of a small or mixed order, whose signatures
    # OpenSSL takes as well (RFC 8032 does not ask to refuse them).
    return ED_VERIFY, [bytes.fromhex(group["publicKey"]["pk"]), test["msg"], test["sig"]], whether(result != "invalid")


def ask_rsa(group, test, result):
    if group["sha"] not in HASH_CODES or group.get("mgfSha", group["sha"]) != group["sha"]:
        return None
    n, e = bytes.fromhex(group["publicKey"]["modulus"]).lstrip(b"\0"), bytes.fromhex(group["publicKey"]["publicExponent"])
    code = HASH_CODES[group["sha"]]
    fields = [n, e, bytes([code]), hashlib.new(HASH_NAMES[code], test["msg"]).digest(), test["sig"]]
    if group["type"] == "RsassaPssVerify":
        return RSA_PSS, fields + [bytes([group["sLen"]])], whether(result == "valid")
    # "acceptable": DigestInfo without its NULL, which RFC 8017 lets a
    # verifier take and std.crypto.rsa does not.
    return RSA_PKCS1, fields, whether(result == "valid")


def ask_aead(group, test, result):
    if group["tagSize"] != 128:
        return None
    if group["type"] == "AeadTest" and group["ivSize"] != 96 and len(group["algorithm"]) > 9:
        return None
    operation = CHACHA_OPEN if group["algorithm"].startswith("CHACHA") else GCM_OPEN
    if operation == CHACHA_OPEN and group["ivSize"] != 96:
        return None
    return operation, [test["key"], test["iv"], test["aad"], test["ct"], test["tag"]], YES + test["msg"] if result == "valid" else NO


def ask_mac(group, test, result):
    if group["algorithm"] not in HMACS:
        return None
    code = HMACS[group["algorithm"]]
    full = hmac.new(test["key"], test["msg"], HASH_NAMES[code]).digest()
    assert (full[:len(test["tag"])] == test["tag"]) == (result == "valid"), test
    return HMAC, [bytes([code]), test["key"], test["msg"]], full


HMACS = {"HMACSHA1": 1, "HMACSHA256": 2, "HMACSHA384": 3, "HMACSHA512": 4}
ASKERS = {
    "EcdsaVerify": ask_ecdsa, "EcdsaP1363Verify": ask_ecdsa, "EcdhEcpointTest": ask_ecdh, "XdhComp": ask_x25519,
    "EddsaVerify": ask_eddsa, "RsassaPkcs1Verify": ask_rsa, "RsassaPssVerify": ask_rsa, "AeadTest": ask_aead, "MacTest": ask_mac,
}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("program")
    parser.add_argument("--cases", type=int, default=100)
    parser.add_argument("--seed", type=int, default=None)
    parser.add_argument("--wycheproof")
    parser.add_argument("--only", default="")
    options = parser.parse_args()
    program = os.path.abspath(options.program)
    failures = 0
    if options.wycheproof:
        q = Questions()
        for name, asked, there in wycheproof(q, options.wycheproof):
            print("  %-48s %5d of %5d asked" % (name, asked, there))
        failures = q.compare(program)
        print("wycheproof: %d questions, %d wrong" % (len(q.expected), failures))
        return 1 if failures or not q.expected else 0
    seed = options.seed if options.seed is not None else random.randrange(2**32)
    print("seed %d" % seed)
    random.seed(seed)
    cases = options.cases
    parts = [("P-256", lambda q: elliptic(q, CURVES[0], cases)), ("P-384", lambda q: elliptic(q, CURVES[1], cases)),
             ("P-521", lambda q: elliptic(q, CURVES[2], max(4, cases // 8))), ("curve25519", lambda q: edwards(q, cases)),
             ("rsa", lambda q: rsa_signatures(q, cases)), ("powers", lambda q: powers(q, cases)),
             ("arithmetic", lambda q: arithmetic(q, cases)),
             ("symmetric", lambda q: symmetric(q, cases))]
    for name, part in parts:
        if options.only and name not in options.only.split(","):
            continue
        q = Questions()
        part(q)
        wrong = q.compare(program)
        print("%s: %d questions, %d wrong" % (name, len(q.expected), wrong))
        failures += wrong
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
