"""iPhone access: a second, encrypted listener that exists only while the owner turns it on.

The phone receives the certificate's fingerprint and a token in the pairing link. Turning
access off closes the port and deletes the token, which revokes every paired phone.
"""

import hashlib
import json
import os
import secrets
import socket
import socketserver
import ssl
import subprocess
import sys
import threading
from http.server import ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlencode

from .paths import data_dir

SHARE_PORT = int(os.environ.get("VOCULA_SHARE_PORT", "47822"))
# Anyone on the network can open a socket, so strangers get few of them and little time.
MAX_CONNECTIONS = 16
AUTH_SECONDS = 10


def local_hostname() -> str:
    """The Bonjour name other devices on the network can reach this Mac by."""
    result = subprocess.run(["/usr/sbin/scutil", "--get", "LocalHostName"], capture_output=True, text=True)
    name = result.stdout.strip() or socket.gethostname().split(".")[0]
    return f"{name}.local"


def certificate(host: str) -> tuple[Path, Path, str]:
    """Return (certificate, key, SHA-256 fingerprint), creating the pair on first use."""
    cert, key = data_dir() / "share-cert.pem", data_dir() / "share-key.pem"
    if not cert.exists() or not key.exists():
        old_mask = os.umask(0o077)
        try:
            # 825 days and serverAuth are what Apple's clients accept for a TLS certificate.
            subprocess.run(
                ["/usr/bin/openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-sha256",
                 "-days", "825", "-subj", "/CN=Vocula", "-addext", f"subjectAltName=DNS:{host}",
                 "-addext", "extendedKeyUsage=serverAuth", "-keyout", str(key), "-out", str(cert)],
                check=True,
                capture_output=True,
            )
        finally:
            os.umask(old_mask)
    der = ssl.PEM_cert_to_DER_cert(cert.read_text())
    return cert, key, hashlib.sha256(der).hexdigest()


def _cut(connection) -> None:
    try:
        # The plain socket's shutdown: the TLS one would leave the stream readable unencrypted.
        socket.socket.shutdown(connection, socket.SHUT_RDWR)
    except OSError:
        pass  # Already closed.


class QuickServer(ThreadingHTTPServer):
    def server_bind(self):
        # HTTPServer looks up this machine's name here, which can take half a minute. Nothing uses it.
        socketserver.TCPServer.server_bind(self)
        self.server_name, self.server_port = self.server_address[:2]


class _TLSServer(QuickServer):
    daemon_threads = True

    def __init__(self, address, handler, context: ssl.SSLContext):
        self.context = context
        self._open: dict = {}  # connection -> the timer that drops it unless it signs in
        self._open_lock = threading.Lock()
        super().__init__(address, handler)

    def get_request(self):
        connection, address = self.socket.accept()
        with self._open_lock:
            if len(self._open) >= MAX_CONNECTIONS:
                connection.close()
                raise OSError("Too many connections.")  # socketserver skips this one.
        connection.settimeout(60)
        # Handshake in the request's own thread, so a slow client cannot stall the others.
        wrapped = self.context.wrap_socket(connection, server_side=True, do_handshake_on_connect=False)
        timer = threading.Timer(AUTH_SECONDS, _cut, [wrapped])
        timer.daemon = True
        with self._open_lock:
            self._open[wrapped] = timer
        timer.start()
        return wrapped, address

    def authenticated(self, connection) -> None:
        with self._open_lock:
            if timer := self._open.get(connection):
                timer.cancel()

    def shutdown_request(self, request) -> None:
        with self._open_lock:
            if timer := self._open.pop(request, None):
                timer.cancel()
        super().shutdown_request(request)

    def handle_error(self, request, client_address) -> None:
        # Failed handshakes and cut connections are expected from strangers; log only our own bugs.
        if not isinstance(sys.exc_info()[1], OSError):
            super().handle_error(request, client_address)

    def cut_all(self) -> None:
        with self._open_lock:
            for connection in self._open:
                _cut(connection)


class Sharing:
    def __init__(self, make_handler, on_disable=lambda: None, port: int = SHARE_PORT):
        self._make_handler = make_handler
        self._on_disable = on_disable
        self.port = port
        self._server: _TLSServer | None = None
        self._link: str | None = None
        self._lock = threading.Lock()

    @property
    def _file(self) -> Path:
        return data_dir() / "share.json"

    def status(self) -> dict:
        return {"enabled": self._server is not None, "link": self._link}

    def resume(self) -> None:
        if self._file.exists():
            try:
                self.enable()
            except Exception:
                # Fail closed: a switch that shows Off must not turn itself on at the next start.
                self._file.unlink(missing_ok=True)
                raise

    def enable(self) -> dict:
        with self._lock:
            if self._server is None:
                if self._file.exists():
                    token = json.loads(self._file.read_text())["token"]
                else:
                    token = secrets.token_urlsafe(32)
                host = local_hostname()
                cert, key, fingerprint = certificate(host)
                context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
                context.load_cert_chain(cert, key)
                server = _TLSServer(("0.0.0.0", self.port), self._make_handler(token), context)
                self.port = server.server_address[1]
                fd = os.open(self._file, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
                with os.fdopen(fd, "w") as handle:
                    json.dump({"token": token}, handle)
                threading.Thread(target=server.serve_forever, daemon=True).start()
                self._server = server
                query = urlencode({"host": host, "port": self.port, "token": token, "cert": fingerprint})
                self._link = f"vocula://pair?{query}"
            return self.status()

    def disable(self) -> dict:
        with self._lock:
            if self._server is not None:
                self._server.shutdown()
                self._server.server_close()
                self._server.cut_all()  # Requests already in flight lose access too.
                self._on_disable()
                self._server, self._link = None, None
            self._file.unlink(missing_ok=True)
            return self.status()
