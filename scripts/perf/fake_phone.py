"""A stand-in phone: fake_phone.py <port> [sound]. After 6 s of a still picture it plays build/perf/phone.stream at 60 pictures a
second, always the same ones, so two builds of the Mac app can be compared. fake-phone.sh makes its files and starts it."""
import os, socket, ssl, struct, sys, threading, time
from place import OUT
os.chdir(OUT)
b = open('phone.stream', 'rb').read(); at = 80; packets = []
while at < len(b):
    n = int.from_bytes(b[at+8:at+12], 'big'); packets.append(b[at+12:at+12+n]); at += 12 + n
SOUND = 'sound' in sys.argv
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); ctx.minimum_version = ssl.TLSVersion.TLSv1_3
ctx.load_cert_chain('keys/phone.crt', 'keys/phone.pem'); ctx.load_verify_locations('keys/mac.crt'); ctx.verify_mode = ssl.CERT_REQUIRED
def frame(kind, payload): return struct.pack('>HHI', kind, 0, len(payload)) + payload
def text(s): return struct.pack('>H', len(s)) + s.encode()
def serve(c):
    try:
        c = ctx.wrap_socket(c, server_side=True); lock = threading.Lock()
        def read(n):
            d = b''
            while len(d) < n:
                m = c.recv(n - len(d))
                if not m: raise EOFError
                d += m
            return d
        def message():
            k, _, n = struct.unpack('>HHI', read(8)); return k, read(n)
        k, hello = message(); channel = hello[2]
        c.sendall(frame(2, bytes([hello[0], hello[1]]) + text('fake') + text('Fake') + b'\0'))
        if channel == CONTROL:
            while True:
                k, p = message()
                if k == 4: c.sendall(frame(5, p + bytes(8)))
                if k == 16: c.sendall(frame(17, p[:16] + b'\0' + struct.pack('>IHH', 7, *struct.unpack('>HH', p[16:20]))))
                if k == 18: c.sendall(frame(19, p[:16] + b'\0')); return
        if channel == VIDEO:
            def video(i): return frame(33, struct.pack('>QBI', i * 16667, packets[i][4] >> 1 & 63 in (19, 20, 21), len(packets[i])) + packets[i])
            c.sendall(frame(32, b'%c' % H265 + struct.pack('>HHI', 1080, 2340, len(packets[0])) + packets[0])); c.sendall(video(1))
            time.sleep(6); due = time.monotonic(); i = 2
            while True:
                due += 1 / 60; time.sleep(max(0, due - time.monotonic())); c.sendall(video(i)); i = i + 1 if i + 1 < len(packets) else 1
        c.sendall(frame(48, (b'%c' % PCM) + struct.pack('>IBI', 48000, 2, 0)))
        if SOUND:
            due = time.monotonic()
            while True: due += .02; time.sleep(max(0, due - time.monotonic())); c.sendall(frame(49, struct.pack('>QI', 0, 3840) + bytes(3840)))
        time.sleep(1000)
    except (EOFError, OSError): pass
CONTROL, VIDEO, H265, PCM = 1, 2, 2, 1
l = socket.create_server(('127.0.0.1', int(sys.argv[1])))
while True:
    c, _ = l.accept(); c.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1); threading.Thread(target=serve, args=(c,), daemon=True).start()
