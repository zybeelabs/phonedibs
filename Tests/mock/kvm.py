"""A KVM in the style of PiKVM (cookie login) that writes down everything it receives. Usage: kvm.py PORT CERT KEY LOG [redirect]"""
import http.server
import json
import ssl
import sys

PORT, CERT, KEY, LOG = int(sys.argv[1]), *sys.argv[2:5]
REDIRECT = len(sys.argv) > 5


class Handler(http.server.BaseHTTPRequestHandler):
    def answer(self):
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0)).decode()
        with open(LOG, "a") as log:
            log.write(f"{self.command} {self.path} {body}\n")
        if REDIRECT:
            self.send_response(307)
            self.send_header("Location", "https://localhost:18444/api/auth/login")
            self.end_headers()
            return
        code, result, cookie = 200, {}, None
        if self.path == "/api/auth/login":
            if "passwd=p%26w%2B1%20x" in body:
                cookie = "auth_token=mock-session-1234"
            else:
                code = 403
        elif "auth_token=mock-session-1234" not in (self.headers.get("Cookie") or ""):
            code = 401
        elif self.path == "/api/hid":
            result = {"keyboard": {"online": True}}
        elif self.path == "/api/streamer":
            result = {"streamer": {"source": {"online": False}}}
        data = json.dumps({"ok": code == 200, "result": result}).encode()
        self.send_response(code)
        if cookie:
            self.send_header("Set-Cookie", cookie + "; HttpOnly; Path=/")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    do_GET = do_POST = answer

    def log_message(self, *args):
        pass


server = http.server.ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain(CERT, KEY)
server.socket = context.wrap_socket(server.socket, server_side=True)
server.serve_forever()
