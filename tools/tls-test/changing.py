# A TLS server whose sessions, certificates and versions change from one
# connection to the next, for tools/check_tls.sh's cases of resumption
# refused (OpenSSL's side, by Python's ssl): on 127.0.0.1, a port of the
# system's choosing.
#
#   changing.py DIRECTORY SERVER...
#
# It writes "port N", and serves a connection with each SERVER in turn:
# NAME:CERTIFICATE[:VERSION], CERTIFICATE one of DIRECTORY's
# (CERTIFICATE-chain.pem, CERTIFICATE.key), VERSION 1.2 or 1.3 for a
# server of that alone. The same NAME again is the same server, which
# knows its tickets; another one has keys of its own and does not. For
# each connection it writes "NAME new" or "NAME resumed", or "NAME
# failed" with why.
import socket
import ssl
import sys

directory = sys.argv[1]
contexts = {}
listener = socket.socket()
listener.bind(("127.0.0.1", 0))
listener.listen(8)
print("port", listener.getsockname()[1], flush=True)
for server in sys.argv[2:]:
    name, certificate, version = (server.split(":") + [""])[:3]
    if name not in contexts:
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(f"{directory}/{certificate}-chain.pem", f"{directory}/{certificate}.key")
        if version == "1.2":
            context.maximum_version = ssl.TLSVersion.TLSv1_2
        if version == "1.3":
            context.minimum_version = ssl.TLSVersion.TLSv1_3
        contexts[name] = context
    plain, _ = listener.accept()
    plain.settimeout(20)
    try:
        with contexts[name].wrap_socket(plain, server_side=True) as secure:
            print(name, "resumed" if secure.session_reused else "new", flush=True)
            secure.recv(4096)
            secure.sendall(b"HTTP/1.0 200 OK\r\n\r\npage of " + name.encode() + b"\n")
            secure.unwrap()
    except (ssl.SSLError, OSError) as error:
        print(name, "failed", error, flush=True)
