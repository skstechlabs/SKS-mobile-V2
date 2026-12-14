#!/usr/bin/env python3
"""Minimal Dart VM Service client (RFC6455 subset, no third-party packages).

Written to read frame timings out of the running app for the scroll-smoothness
check. It never connected: the DDS port `flutter run` advertised accepted TCP
connections but answered neither the WebSocket upgrade nor an HTTP RPC (plain
`curl` to the same `/getVM` path hangs the same way), which is why that check is
recorded as NOT VERIFIED in runtime-verification.md. Kept so the next pass does
not have to rediscover that the port is reachable but mute.

Usage:
  vmsvc.py <ws-uri> <method> [json-params]
  vmsvc.py <ws-uri> --ext <extension-method> [json-params]   # adds isolateId
"""
import base64
import json
import os
import socket
import struct
import sys
from urllib.parse import urlparse


class WS:
    def __init__(self, uri):
        u = urlparse(uri)
        self.sock = socket.create_connection((u.hostname, u.port), timeout=30)
        key = base64.b64encode(os.urandom(16)).decode()
        path = u.path or '/'
        req = (
            'GET %s HTTP/1.1\r\nHost: %s:%d\r\nUpgrade: websocket\r\n'
            'Connection: Upgrade\r\nSec-WebSocket-Key: %s\r\n'
            'Sec-WebSocket-Version: 13\r\n\r\n' % (path, u.hostname, u.port, key)
        )
        self.sock.sendall(req.encode())
        buf = b''
        while b'\r\n\r\n' not in buf:
            buf += self.sock.recv(4096)
        if b'101' not in buf.split(b'\r\n')[0]:
            raise RuntimeError('handshake failed: %s' % buf.split(b'\r\n')[0])
        self.buf = buf.split(b'\r\n\r\n', 1)[1]
        self.rpc_id = 0

    def _recv(self, n):
        while len(self.buf) < n:
            chunk = self.sock.recv(65536)
            if not chunk:
                raise RuntimeError('socket closed')
            self.buf += chunk
        out, self.buf = self.buf[:n], self.buf[n:]
        return out

    def send(self, payload):
        data = payload.encode()
        header = struct.pack('!B', 0x81)
        mask = os.urandom(4)
        n = len(data)
        if n < 126:
            header += struct.pack('!B', 0x80 | n)
        elif n < 65536:
            header += struct.pack('!BH', 0x80 | 126, n)
        else:
            header += struct.pack('!BQ', 0x80 | 127, n)
        masked = bytes(b ^ mask[i % 4] for i, b in enumerate(data))
        self.sock.sendall(header + mask + masked)

    def recv(self):
        while True:
            b1, b2 = struct.unpack('!BB', self._recv(2))
            opcode, length = b1 & 0x0F, b2 & 0x7F
            if length == 126:
                length = struct.unpack('!H', self._recv(2))[0]
            elif length == 127:
                length = struct.unpack('!Q', self._recv(8))[0]
            payload = self._recv(length)
            if opcode == 0x1:
                return payload.decode()
            if opcode == 0x8:
                raise RuntimeError('closed by peer')

    def call(self, method, params=None):
        self.rpc_id += 1
        rid = str(self.rpc_id)
        self.send(json.dumps({'jsonrpc': '2.0', 'id': rid,
                              'method': method, 'params': params or {}}))
        while True:
            msg = json.loads(self.recv())
            if msg.get('id') == rid:
                return msg


def main():
    uri, method = sys.argv[1], sys.argv[2]
    ws = WS(uri)
    if method == '--ext':
        method = sys.argv[3]
        params = json.loads(sys.argv[4]) if len(sys.argv) > 4 else {}
        vm = ws.call('getVM')['result']
        params['isolateId'] = vm['isolates'][0]['id']
    else:
        params = json.loads(sys.argv[3]) if len(sys.argv) > 3 else {}
    print(json.dumps(ws.call(method, params)))


if __name__ == '__main__':
    main()
