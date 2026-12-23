# A TLS 1.2 server for tools/check_tls.sh's cases of a false start (RFC
# 7918: OpenSSL's side, by Python's ssl over memory), on 127.0.0.1, a port
# of the system's choosing.
#
#   early.py CHAIN.pem KEY.pem [--spoiled]
#
# It writes "port N", serves one connection, and writes "early" when the
# request came before its own Finished went out, "late" when not. With
# --spoiled the last byte of its Finished is another one: as from somebody
# in the middle who changed the handshake.
import socket
import ssl
import sys

context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain(sys.argv[1], sys.argv[2])
context.maximum_version = ssl.TLSVersion.TLSv1_2
context.set_alpn_protocols(["http/1.1"])
listener = socket.socket()
listener.bind(("127.0.0.1", 0))
listener.listen(1)
print("port", listener.getsockname()[1], flush=True)
plain, _ = listener.accept()
plain.settimeout(20)
incoming, outgoing = ssl.MemoryBIO(), ssl.MemoryBIO()
secure = context.wrap_bio(incoming, outgoing, server_side=True)


def more():
    data = plain.recv(65536)
    if not data:
        sys.exit(0)
    incoming.write(data)


while True:
    try:
        secure.do_handshake()
        break
    except ssl.SSLWantReadError:
        plain.sendall(outgoing.read())
        more()
last = bytearray(outgoing.read())
try:
    # (Its Finished is still here: the request came without it.)
    plain.settimeout(1)
    while True:
        try:
            secure.read(4096)
            print("early", flush=True)
            early = True
            break
        except ssl.SSLWantReadError:
            more()
except socket.timeout:
    print("late", flush=True)
    early = False
plain.settimeout(20)
if "--spoiled" in sys.argv:
    last[-1] ^= 1
plain.sendall(last)
while not early:
    try:
        secure.read(4096)
        early = True
    except ssl.SSLWantReadError:
        more()
secure.write(b"HTTP/1.0 200 OK\r\n\r\nthe page\n")
try:
    secure.unwrap()
except ssl.SSLWantReadError:
    pass
plain.sendall(outgoing.read())
try:
    plain.recv(4096)
except OSError:
    pass
