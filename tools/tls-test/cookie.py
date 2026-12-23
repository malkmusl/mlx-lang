# A TLS 1.3 server that answers every first ClientHello with a
# HelloRetryRequest with a cookie, for tools/check_tls.sh (openssl
# s_server's -stateless gives up after sending it, to its own s_client
# too): OpenSSL's SSL_stateless, by ctypes, on 127.0.0.1, a port of the
# system's choosing.
#
#   cookie.py CHAIN.pem KEY.pem COUNT [GROUPS] [SUITES]
#
# It writes "port N", serves COUNT connections one after another, and
# writes "new" or "resumed" for each, or "failed". (It takes no ticket
# back behind a cookie, not from OpenSSL's s_client either: the binder is
# wrong to it.)
import ctypes
import ctypes.util
import os
import socket
import sys

ssl = ctypes.CDLL(ctypes.util.find_library("ssl"))
for name in ("TLS_server_method", "SSL_CTX_new", "SSL_new"):
    getattr(ssl, name).restype = ctypes.c_void_p
pointer, number, text = ctypes.c_void_p, ctypes.c_int, ctypes.c_char_p
ssl.SSL_CTX_new.argtypes = [pointer]
ssl.SSL_new.argtypes = [pointer]
ssl.SSL_free.argtypes = [pointer]
ssl.SSL_CTX_use_certificate_chain_file.argtypes = [pointer, text]
ssl.SSL_CTX_use_PrivateKey_file.argtypes = [pointer, text, number]
ssl.SSL_CTX_set_ciphersuites.argtypes = [pointer, text]
ssl.SSL_CTX_ctrl.argtypes = [pointer, number, ctypes.c_long, pointer]
ssl.SSL_CTX_set_session_id_context.argtypes = [pointer, text, ctypes.c_uint]
for name in ("SSL_stateless", "SSL_accept", "SSL_shutdown", "SSL_session_reused"):
    getattr(ssl, name).argtypes = [pointer]
ssl.SSL_set_fd.argtypes = [pointer, number]
ssl.SSL_read.argtypes = [pointer, pointer, number]
ssl.SSL_write.argtypes = [pointer, text, number]

COOKIE = os.urandom(48)


@ctypes.CFUNCTYPE(number, pointer, pointer, ctypes.POINTER(ctypes.c_size_t))
def make(_, out, length):
    ctypes.memmove(out, COOKIE, len(COOKIE))
    length[0] = len(COOKIE)
    return 1


@ctypes.CFUNCTYPE(number, pointer, pointer, ctypes.c_size_t)
def check(_, cookie, length):
    return 1 if ctypes.string_at(cookie, length) == COOKIE else 0


chain, key, count = sys.argv[1].encode(), sys.argv[2].encode(), int(sys.argv[3])
context = ssl.SSL_CTX_new(ssl.TLS_server_method())
assert ssl.SSL_CTX_use_certificate_chain_file(context, chain) == 1
assert ssl.SSL_CTX_use_PrivateKey_file(context, key, 1) == 1
ssl.SSL_CTX_set_session_id_context(context, b"cookie", 6)
if len(sys.argv) > 4 and sys.argv[4]:
    # SSL_CTX_set1_groups_list
    assert ssl.SSL_CTX_ctrl(context, 92, 0, ctypes.cast(ctypes.c_char_p(sys.argv[4].encode()), pointer)) == 1
if len(sys.argv) > 5:
    assert ssl.SSL_CTX_set_ciphersuites(context, sys.argv[5].encode()) == 1
ssl.SSL_CTX_set_stateless_cookie_generate_cb.argtypes = [pointer, pointer]
ssl.SSL_CTX_set_stateless_cookie_verify_cb.argtypes = [pointer, pointer]
ssl.SSL_CTX_set_stateless_cookie_generate_cb(context, make)
ssl.SSL_CTX_set_stateless_cookie_verify_cb(context, check)
listener = socket.socket()
listener.bind(("127.0.0.1", 0))
listener.listen(8)
print("port", listener.getsockname()[1], flush=True)
for _ in range(count):
    plain, _ = listener.accept()
    connection = ssl.SSL_new(context)
    ssl.SSL_set_fd(connection, plain.fileno())
    # 0: a hello without a cookie, answered with one; 1: with it. (All
    # the server knows of the first is in the cookie: a new SSL.)
    asked = 0
    while ssl.SSL_stateless(connection) == 0 and asked < 3:
        asked += 1
        ssl.SSL_free(connection)
        connection = ssl.SSL_new(context)
        ssl.SSL_set_fd(connection, plain.fileno())
    if asked != 1 or ssl.SSL_accept(connection) != 1:
        print("failed", flush=True)
    else:
        print("resumed" if ssl.SSL_session_reused(connection) else "new", flush=True)
        room = ctypes.create_string_buffer(4096)
        ssl.SSL_read(connection, room, 4096)
        page = b"HTTP/1.0 200 OK\r\n\r\nbehind a cookie\n"
        ssl.SSL_write(connection, page, len(page))
        ssl.SSL_shutdown(connection)
    ssl.SSL_free(connection)
    plain.close()
