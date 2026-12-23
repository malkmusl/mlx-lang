# The server of tools/check_voyager_downloads.sh: this directory's pages,
# and the answers a page's frames get that are no page: nothing at all, no
# type, a file. Prints its port (127.0.0.1).
#   /204 /205                   no content
#   /empty/none /empty/type     200 of 0 bytes: no Content-Type, or
#   /empty/chunked              application/octet-stream (its length not said)
#   /untyped/WHAT/log           no Content-Type: html, text, png, zip, late (html
#                               after 600 ms, a byte before), nosniff (html,
#                               X-Content-Type-Options: nosniff)
#   /file/NAME.TYPE/log         an attachment without a name: zip or csv; NAME
#                               goes into its bytes
#   /named/NAME                 application/zip, no attachment
import http.server
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
HTML = b"<!DOCTYPE html><title>sniffed</title><p>a page without a type</p>"
PNG = bytes.fromhex("89504e470d0a1a0a0000000d49484452000000010000000108060000001f15c489"
                    "0000000d49444154789c6360606060000000050001a5f645400000000049454e44ae426082")
ZIP = b"PK\x05\x06" + bytes(18)
UNTYPED = {"html": HTML, "nosniff": HTML, "late": HTML, "png": PNG, "text": b"plain words\n", "zip": b"PK\x03\x04" + ZIP}


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def answer(self, body, *headers, status=200):
        self.send_response(status)
        for name, value in headers:
            self.send_header(name, value)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        path = self.path.split("?")[0]
        parts = path.strip("/").split("/")
        octets = ("Content-Type", "application/octet-stream")
        if path in ("/204", "/205"):
            self.send_response(int(parts[0]))
            if parts[0] == "205":
                self.send_header("Content-Length", "0")
            self.end_headers()
        elif path == "/empty/none":
            self.answer(b"")
        elif path == "/empty/type":
            self.answer(b"", octets)
        elif path == "/empty/chunked":
            self.send_response(200)
            self.send_header(*octets)
            self.send_header("Transfer-Encoding", "chunked")
            self.end_headers()
            self.wfile.write(b"0\r\n\r\n")
        elif parts[0] == "untyped" and parts[1] == "late":
            self.send_response(200)
            self.send_header("Connection", "close")
            self.end_headers()
            self.wfile.write(HTML[:1])
            self.wfile.flush()
            time.sleep(0.6)
            self.wfile.write(HTML[1:])
            self.close_connection = True
        elif parts[0] == "untyped":
            extra = [("X-Content-Type-Options", "nosniff")] if parts[1] == "nosniff" else []
            self.answer(UNTYPED[parts[1]], *extra)
        elif parts[0] == "file":
            kind = parts[1].rsplit(".", 1)[1]
            self.answer(parts[1].encode() + b"\n", ("Content-Type", {"zip": "application/zip", "csv": "text/csv"}[kind]), ("Content-Disposition", "attachment"))
        elif parts[0] == "named":
            self.answer(ZIP, ("Content-Type", "application/zip"))
        elif len(parts) == 1 and parts[0].endswith(".html") and os.path.isfile(os.path.join(HERE, parts[0])):
            with open(os.path.join(HERE, parts[0]), "rb") as page:
                self.answer(page.read(), ("Content-Type", "text/html; charset=utf-8"))
        else:
            self.answer(b"not here\n", ("Content-Type", "text/plain"), status=404)

    def log_message(self, form, *arguments):
        sys.stderr.write("%s\n" % (form % arguments))


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
print(server.server_address[1], flush=True)
server.serve_forever()
