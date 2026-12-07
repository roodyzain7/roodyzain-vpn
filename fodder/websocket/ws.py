#!/usr/bin/env python3
"""ROODYZAIN - WebSocket -> SSH proxy (Python 3 stdlib saja).

Menerima handshake WebSocket di 127.0.0.1:10015, menjawab 101 Switching
Protocols dengan Sec-WebSocket-Accept yang benar (RFC 6455), lalu
meneruskan byte mentah dua arah ke Dropbear di 127.0.0.1:109.

Dipakai HAProxy untuk path /rzssh (SSH lewat WebSocket, mis. HTTP Custom).
Tidak ada framing WebSocket setelah handshake: byte diteruskan apa adanya,
persis seperti yang diharapkan klien SSH-WS.

Pemakaian:
    ws.py                        # dengar 127.0.0.1:10015
    ws.py 10015                  # argv[1] = daftar port, dipisah koma
    ws.py --addr 127.0.0.1 --port 10015
    ws.py --port 10015,10016
"""

import argparse
import base64
import hashlib
import os
import re
import select
import signal
import socket
import sys
import threading

WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
SSH_HOST = "127.0.0.1"
SSH_PORT = 109  # Dropbear (bukan OpenSSH 22) — lebih ringan, standar script VPN
BUFLEN = 16384
IDLE_TIMEOUT = 60

# Header tambahan opsional untuk respons 101 (diatur lewat editresponsews).
# File berisi SATU baris "Nama: Nilai". Dibaca sekali saat start; bila file
# tidak ada atau isinya tidak valid, diabaikan dan respons standar dikirim.
# Logika handshake RFC 6455 tidak berubah.
WS_EXTRA_HEADER_FILE = os.environ.get("RZ_WS_EXTRA_HEADER", "/etc/xray/ws-extra-header")
_FORBIDDEN_EXTRA = {
    "upgrade", "connection", "sec-websocket-accept", "sec-websocket-key",
    "sec-websocket-version", "host", "content-length", "transfer-encoding",
}
EXTRA_HEADER = ""  # diisi saat start oleh main()


def extra_ws_header():
    """Baca & validasi satu header tambahan. Kembalikan 'Nama: Nilai' atau ''."""
    try:
        with open(WS_EXTRA_HEADER_FILE, "r", encoding="ascii") as f:
            line = f.readline().strip()
    except (OSError, UnicodeDecodeError):
        return ""
    if not line or "\r" in line or "\n" in line or ":" not in line:
        return ""
    name, _, value = line.partition(":")
    name = name.strip()
    value = value.strip()
    if not name or not value:
        return ""
    if not re.fullmatch(r"[A-Za-z0-9-]+", name):
        return ""
    if name.lower() in _FORBIDDEN_EXTRA:
        return ""
    if not all(0x20 <= ord(c) <= 0x7E for c in value):
        return ""
    return "%s: %s" % (name, value)


def websocket_accept(key):
    """Hitung Sec-WebSocket-Accept sesuai RFC 6455."""
    digest = hashlib.sha1((key + WS_GUID).encode("ascii")).digest()
    return base64.b64encode(digest).decode("ascii")


def read_http_headers(conn):
    """Baca sampai akhir header HTTP (\\r\\n\\r\\n). Kembalikan bytes header."""
    data = b""
    while b"\r\n\r\n" not in data:
        chunk = conn.recv(BUFLEN)
        if not chunk:
            break
        data += chunk
        if len(data) > 65536:
            break
    return data


def header_value(headers, name):
    """Ambil nilai satu header HTTP (case-insensitive), '' bila tidak ada."""
    needle = name.lower() + ":"
    for line in headers.decode("iso-8859-1", "replace").split("\r\n"):
        if line.lower().startswith(needle):
            return line.split(":", 1)[1].strip()
    return ""


def relay(src, dst, stop):
    """Teruskan byte dari src ke dst sampai salah satu putus."""
    try:
        while not stop.is_set():
            ready, _, _ = select.select([src], [], [], 1.0)
            if not ready:
                continue
            data = src.recv(BUFLEN)
            if not data:
                break
            dst.sendall(data)
    except (OSError, ValueError):
        pass
    finally:
        stop.set()


def handle_client(client, addr):
    """Satu koneksi: handshake 101, lalu relay mentah ke Dropbear 109."""
    target = None
    stop = threading.Event()
    try:
        client.settimeout(IDLE_TIMEOUT)
        headers = read_http_headers(client)
        if not headers:
            return
        key = header_value(headers, "Sec-WebSocket-Key")
        if not key:
            client.sendall(b"HTTP/1.1 400 Bad Request\r\n\r\n")
            return

        target = socket.create_connection((SSH_HOST, SSH_PORT), timeout=10)
        target.settimeout(None)
        client.settimeout(None)

        response = (
            "HTTP/1.1 101 Switching Protocols\r\n"
            "Upgrade: websocket\r\n"
            "Connection: Upgrade\r\n"
            "Sec-WebSocket-Accept: " + websocket_accept(key) + "\r\n"
            + (EXTRA_HEADER + "\r\n" if EXTRA_HEADER else "")
            + "\r\n"
        )
        client.sendall(response.encode("ascii"))

        t1 = threading.Thread(target=relay, args=(client, target, stop), daemon=True)
        t2 = threading.Thread(target=relay, args=(target, client, stop), daemon=True)
        t1.start()
        t2.start()
        t1.join()
        t2.join()
    except (OSError, ValueError):
        pass
    finally:
        stop.set()
        for sock in (client, target):
            if sock is not None:
                try:
                    sock.shutdown(socket.SHUT_RDWR)
                except OSError:
                    pass
                try:
                    sock.close()
                except OSError:
                    pass


def serve(addr, ports, stop):
    """Dengar di (addr, port) untuk setiap port, tangani tiap klien di thread."""
    listeners = []
    for port in ports:
        sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        sock.bind((addr, port))
        sock.listen(128)
        sock.settimeout(1.0)
        listeners.append(sock)
        print("ws.py: listening on %s:%d -> Dropbear %s:%d" % (addr, port, SSH_HOST, SSH_PORT),
              flush=True)

    try:
        while not stop.is_set():
            for sock in listeners:
                try:
                    client, client_addr = sock.accept()
                except socket.timeout:
                    continue
                except OSError:
                    break
                thread = threading.Thread(target=handle_client,
                                          args=(client, client_addr), daemon=True)
                thread.start()
    finally:
        for sock in listeners:
            try:
                sock.close()
            except OSError:
                pass


def parse_args(argv):
    """Dukung gaya lama (argv[1] = daftar port) dan --addr/--port."""
    parser = argparse.ArgumentParser(description="ROODYZAIN WebSocket -> SSH proxy")
    parser.add_argument("--addr", default="127.0.0.1",
                        help="alamat listen (default 127.0.0.1)")
    parser.add_argument("--port", default="10015",
                        help="port listen, boleh beberapa dipisah koma (default 10015)")
    parser.add_argument("ports", nargs="?", default=None,
                        help="daftar port dipisah koma (gaya lama, mis. 10015)")
    args = parser.parse_args(argv)
    raw = args.ports if args.ports is not None else args.port
    ports = [int(p.strip()) for p in raw.split(",") if p.strip()]
    if not ports:
        parser.error("tidak ada port listen yang diberikan")
    return args.addr, ports


def main(argv=None):
    addr, ports = parse_args(sys.argv[1:] if argv is None else argv)
    global EXTRA_HEADER
    EXTRA_HEADER = extra_ws_header()
    stop = threading.Event()

    def _shutdown(signum, frame):
        stop.set()

    signal.signal(signal.SIGINT, _shutdown)
    signal.signal(signal.SIGTERM, _shutdown)
    serve(addr, ports, stop)
    return 0


if __name__ == "__main__":
    sys.exit(main())
