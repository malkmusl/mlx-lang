#!/usr/bin/env python3
"""An emulated sound output of brixOS for MLX Audio's checks (tools/check_audio.sh).

brixOS shows each sound output as a node /devices/sound/N
(spec/04-stdlib/os/brix.xml, Sound; projects/brix/kernel/sound.mlx): a read
gives its record, one handle opened for writing holds it and writes frames
into a ring of 1920 frames, the device takes them at its pace, and the
handle's state says when a period fits again. resonance plays to such a
node through projects/desktop/audio/brixsound.mlx. On Linux there is none,
so this plays one node, behind a Unix socket: resonance built for Linux
takes the socket N in the directory MLX_BRIX_SOUND names for the node N
(projects/desktop/audio/system.mlx, the sound* calls, which describe the
frames).

    connect:  the record, 128 bytes (the layout of sound.mlx's `record`),
              as it is now; a program that only wants to know the output
              reads it and closes
    hold:     u32 kind (1), u32 length (0); the reply u32 1, u32 8, i64 0,
              or -16 while another connection holds the output (--busy:
              until SIGUSR1); one its program closed holds it no more, as
              the kernel's close lets go before it returns
    write:    u32 kind (2), u32 length, the frames' bytes; the reply u32 2,
              u32 8, i64: the bytes taken (whole frames, as many as fit),
              -1 when the ring is full (would block), -2 when the device
              went (gone)
    wake:     u32 kind (3), u32 length (0), from here: a period fits (what
              the node's state WRITABLE says), or the device went

It behaves as the kernel's layer does: nothing is played before the holder
wrote; from then on the device takes a period (480 frames) every period's
time, silence for what the ring lacks. An underrun is a gap, counted once:
a take that finds too few frames when the output is not dry already counts
one, and the takes after it none until frames are written again. The
counts start again with each holder. What the device took goes into WAV
(16 bits, stereo), from the holder's first frames on.

Usage: fake_brix_sound.py SOCKET WAV [--rate HZ] [--kind none|usb|hdmi|displayport|analog]
                                     [--name NAME] [--bits N] [--busy] [--vanish-after MS]

    --rate HZ          the rate the record says (default 48000)
    --bits N           the bits of a sample the record says (default 16, the
                       one format this plays: another is for a server that
                       must not play to it)
    --busy             every hold is refused: another program has it, until
                       SIGUSR1 says that it let the output go
    --vanish-after MS  the device goes MS after its first frame of sound (a
                       frame that is not silence): the socket leaves its
                       directory, the holder's next write is answered gone,
                       and this program ends

It says what happens on its output (`fake_brix_sound: held`, `first sound
after N ms` since it started, `gone`, and when it ends `underruns: N`, the
most a holder had, silence included), finishes WAV's header every second
and on SIGTERM, and removes its socket when it ends.
"""
import os
import select
import signal
import socket
import struct
import sys
import threading
import time

HOLD, WRITE, WAKE = 1, 2, 3
BUSY, FULL, GONE = -16, -1, -2
PERIOD, RING = 480, 1920
FRAME = 4
KINDS = {'none': 0, 'usb': 1, 'hdmi': 2, 'displayport': 3, 'analog': 4}


class Node:
    def __init__(self, path, wav, rate, bits, kind, name, busy, vanish_after):
        self.path = path
        self.rate = rate
        self.bits = bits
        self.kind = kind
        self.name = name.encode()[:64]
        self.busy = busy
        # Connections that held the output, closed by their program, whose
        # last frames are still being read.
        self.left = set()
        self.vanish_after = vanish_after
        self.began = time.monotonic()
        self.lock = threading.Lock()
        self.sending = threading.Lock()
        self.holder = None
        self.started = False
        self.dry = False
        self.queue = bytearray()
        self.played = 0
        self.underruns = 0
        self.worst = 0
        self.sounded = None
        self.gone = False
        self.wav = open(wav, 'wb')
        self.wav.write(b'\0' * 44)
        self.written = 0
        if os.path.exists(path):
            os.unlink(path)
        self.listener = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.listener.bind(path)
        self.listener.listen(8)
        threading.Thread(target=self.accept, daemon=True).start()
        threading.Thread(target=self.clock, daemon=True).start()
        threading.Thread(target=self.headers, daemon=True).start()

    def log(self, line):
        print(f'fake_brix_sound: {line}', flush=True)

    def record(self):
        return struct.pack('<8I2Q16x64s', 1, self.kind, self.rate, 2, self.bits, PERIOD, RING, len(self.name),
                           self.played, self.underruns, self.name)

    def send(self, connection, kind, payload=b''):
        with self.sending:
            try:
                connection.sendall(struct.pack('<II', kind, len(payload)) + payload)
            except OSError:
                pass

    def accept(self):
        while True:
            try:
                connection, _ = self.listener.accept()
            except OSError:
                return
            with self.lock:
                record = self.record()
            try:
                connection.sendall(record)
            except OSError:
                connection.close()
                continue
            threading.Thread(target=self.serve, args=(connection,), daemon=True).start()

    def receive(self, connection, length):
        data = b''
        while len(data) < length:
            chunk = connection.recv(length - len(data))
            if not chunk:
                raise EOFError
            data += chunk
        return data

    def serve(self, connection):
        try:
            while True:
                kind, length = struct.unpack('<II', self.receive(connection, 8))
                payload = self.receive(connection, length)
                with self.lock:
                    result = self.request(connection, kind, payload)
                self.send(connection, kind, struct.pack('<q', result))
                if kind == HOLD and result == 0:
                    # (An empty ring: a period fits.)
                    self.send(connection, WAKE)
        except (EOFError, OSError):
            pass
        with self.lock:
            if self.holder is connection:
                self.release()
            self.left.discard(connection)
        connection.close()

    @staticmethod
    def closed(connection):
        # Whether the program closed its end, also with frames of its still
        # to be read.
        poll = select.poll()
        poll.register(connection, 0)
        return any(events & (select.POLLHUP | select.POLLNVAL) for _, events in poll.poll(0))

    def request(self, connection, kind, payload):
        if connection in self.left:
            return GONE
        if kind == HOLD:
            if self.gone:
                return GONE
            if self.holder is not None and self.closed(self.holder):
                # (Its own thread has not read that far yet.)
                self.left.add(self.holder)
                self.release()
            if self.busy or self.holder is not None:
                self.log('busy')
                return BUSY
            self.holder = connection
            self.log('held')
            return 0
        if kind == WRITE and self.holder is connection:
            if self.gone:
                return GONE
            room = RING - len(self.queue) // FRAME
            if room == 0:
                return FULL
            taken = min(len(payload) // FRAME, room)
            self.queue += payload[:taken * FRAME]
            if taken:
                self.started = True
                self.dry = False
            return taken * FRAME
        self.log(f'FAIL a frame of kind {kind} from a connection that does not hold the output')
        return GONE

    def release(self):
        # What the holder left is not played; the next one starts from nothing.
        self.log(f'released: {self.played} frames played, {self.underruns} underruns')
        self.worst = max(self.worst, self.underruns)
        self.holder = None
        self.started = False
        self.dry = False
        self.queue = bytearray()
        self.played = 0
        self.underruns = 0

    def take(self):
        with self.lock:
            if self.holder is None or not self.started or self.gone:
                return
            own = min(PERIOD, len(self.queue) // FRAME)
            data = bytes(self.queue[:own * FRAME])
            del self.queue[:own * FRAME]
            self.played += own
            if own < PERIOD and not self.dry:
                self.underruns += 1
                self.dry = True
            self.wav.write(data + b'\0' * ((PERIOD - own) * FRAME))
            self.written += PERIOD * FRAME
            if self.sounded is None and any(data):
                self.sounded = time.monotonic()
                self.log(f'first sound after {int((self.sounded - self.began) * 1000)} ms')
            holder = self.holder
            if self.vanish_after is not None and self.sounded is not None and time.monotonic() - self.sounded >= self.vanish_after / 1000:
                self.vanish()
        # (A period was taken: one fits.)
        self.send(holder, WAKE)

    def vanish(self):
        self.gone = True
        self.log('gone')
        self.listener.close()
        os.unlink(self.path)
        # The holder hears it at its next write; then this program ends.
        threading.Timer(1.0, self.finish).start()

    def clock(self):
        # A period every period's time by the clock, late ones made up for.
        period = PERIOD / self.rate
        due = time.monotonic() + period
        while True:
            wait = due - time.monotonic()
            if wait > 0:
                time.sleep(wait)
            self.take()
            due += period
            if time.monotonic() - due > 1:
                due = time.monotonic()

    def header(self):
        with self.lock:
            self.wav.seek(0)
            self.wav.write(b'RIFF' + struct.pack('<I', 36 + self.written) + b'WAVEfmt ' + struct.pack('<IHHIIHH', 16, 1, 2, self.rate, self.rate * FRAME, FRAME, 16) + b'data' + struct.pack('<I', self.written))
            self.wav.seek(0, 2)
            self.wav.flush()

    def headers(self):
        while True:
            time.sleep(1)
            self.header()

    def free(self, *_):
        self.busy = False

    def finish(self, *_):
        self.header()
        self.log(f'underruns: {max(self.worst, self.underruns)}')
        if not self.gone:
            try:
                os.unlink(self.path)
            except OSError:
                pass
        os._exit(0)


def option(name, fallback):
    if name in sys.argv:
        return sys.argv[sys.argv.index(name) + 1]
    return fallback


def main():
    if len(sys.argv) < 3 or sys.argv[1].startswith('--') or sys.argv[2].startswith('--'):
        print(__doc__)
        sys.exit(2)
    kind = option('--kind', 'analog')
    if kind not in KINDS:
        print(__doc__)
        sys.exit(2)
    vanish = option('--vanish-after', None)
    node = Node(sys.argv[1], sys.argv[2], int(option('--rate', '48000')), int(option('--bits', '16')), KINDS[kind], option('--name', 'Fake: speakers'),
                '--busy' in sys.argv, None if vanish is None else int(vanish))
    signal.signal(signal.SIGUSR1, node.free)
    signal.signal(signal.SIGTERM, node.finish)
    signal.signal(signal.SIGINT, node.finish)
    while True:
        time.sleep(3600)


if __name__ == '__main__':
    main()
