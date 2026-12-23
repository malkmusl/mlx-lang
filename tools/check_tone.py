#!/usr/bin/env python3
"""Whether a WAVE file holds one tone, as long as it was played.

    tools/check_tone.py [--no-holes] WAV HZ MS
    tools/check_tone.py --self-test

The checks of brixOS's sound (tools/check_brix_audio.sh) and of the sound
server (tools/check_audio.sh, tools/check_voyager.sh) play a tone and look
at what came out: the file QEMU's `-audiodev wav` wrote for an emulated
sound card, or the file a sound server's file output wrote.

Exit 0 when all of this holds, 1 when one does not:

- the strongest frequency of the sound is within 1 % of HZ;
- the sound (from the first frame that is not silence to the last) is
  within 100 ms of MS long;
- with --no-holes: no silence of more than 5 ms lies inside it.

What was found is printed either way, and what failed after it. Exit 2 for
a file that cannot be read as sound or for wrong arguments.

The file: PCM of 8, 16, 24 or 32 bits or floats of 32 or 64 bits, any
number of channels at any rate (the channels are added up). A header whose
lengths are 0 or reach beyond the file's end is taken for what it is, the
header of a writer that was ended before it could finish it (QEMU killed
at a check's end): the sound is then everything after the header.

No module beyond Python's own.
"""
import cmath
import math
import struct
import sys

# A sample this close to zero is silence: one step of 16 bits.
SILENCE = 1.0 / 32768
TOLERANCE_HZ = 0.01
TOLERANCE_MS = 100
HOLE_MS = 5


class NotSound(Exception):
    pass


def read_wave(path):
    """(rate, channels, bits, frames): frames as one float in -1..1 each, the channels' mean."""
    with open(path, 'rb') as file:
        data = file.read()
    if len(data) < 12 or data[0:4] != b'RIFF' or data[8:12] != b'WAVE':
        raise NotSound('no RIFF/WAVE header')
    at = 12
    form = None
    while at + 8 <= len(data):
        name = data[at:at + 4]
        size = struct.unpack_from('<I', data, at + 4)[0]
        body = at + 8
        if name == b'data':
            if form is None:
                raise NotSound('the samples come before the format')
            # (0, or more than the file has: the writer did not finish.)
            if size == 0 or body + size > len(data):
                size = len(data) - body
            return decode(form, data[body:body + size])
        if body + size > len(data):
            raise NotSound('a chunk reaches beyond the end of the file')
        if name == b'fmt ':
            if size < 16:
                raise NotSound('a format chunk of %d bytes' % size)
            kind, channels, rate, _, block, bits = struct.unpack_from('<HHIIHH', data, body)
            # (WAVE_FORMAT_EXTENSIBLE: the kind is the sub-format's first two bytes.)
            if kind == 0xFFFE and size >= 26:
                kind = struct.unpack_from('<H', data, body + 24)[0]
            form = (kind, channels, rate, block, bits)
        at = body + size + (size & 1)
    raise NotSound('no samples (no data chunk)')


def decode(form, samples):
    kind, channels, rate, block, bits = form
    if channels == 0 or rate == 0:
        raise NotSound('%d channels at %d Hz' % (channels, rate))
    width = bits // 8
    if kind == 1 and bits in (8, 16, 24, 32):
        pass
    elif kind == 3 and bits in (32, 64):
        pass
    else:
        raise NotSound('format %d with %d bits is not PCM or float as this reads it' % (kind, bits))
    if block < channels * width:
        block = channels * width
    count = len(samples) // block
    values = []
    if kind == 3:
        values = struct.unpack_from('<%d%s' % (count * channels, 'f' if bits == 32 else 'd'), samples) if block == channels * width else None
    elif bits == 8:
        values = [(byte - 128) / 128 for byte in samples[:count * channels]] if block == channels else None
    elif bits == 16:
        values = [v / 32768 for v in struct.unpack_from('<%dh' % (count * channels), samples)] if block == channels * 2 else None
    elif bits == 32:
        values = [v / 2147483648 for v in struct.unpack_from('<%di' % (count * channels), samples)] if block == channels * 4 else None
    if bits == 24 or values is None:
        # (Three bytes a sample, or frames with bytes after their samples: one by one.)
        values = []
        for frame in range(count):
            for channel in range(channels):
                where = frame * block + channel * width
                piece = samples[where:where + width]
                if kind == 3:
                    values.append(struct.unpack('<f' if bits == 32 else '<d', piece)[0])
                elif bits == 8:
                    values.append((piece[0] - 128) / 128)
                else:
                    values.append(int.from_bytes(piece, 'little', signed=True) / (1 << (bits - 1)))
    if channels == 1:
        frames = list(values)
    else:
        frames = [sum(values[k:k + channels]) / channels for k in range(0, count * channels, channels)]
    # (Silence is every channel silent: a frame whose channels cancel out is sound.)
    loud = [any(abs(v) > SILENCE for v in values[k:k + channels]) for k in range(0, count * channels, channels)]
    return rate, channels, bits, frames, loud


def goertzel(frames, rate, hz):
    """The power of `hz` in `frames` (Goertzel's filter: one frequency, one pass)."""
    coefficient = 2 * math.cos(2 * math.pi * hz / rate)
    before = 0.0
    last = 0.0
    for value in frames:
        before, last = last, value + coefficient * last - before
    return before * before + last * last - coefficient * before * last


def transform(values):
    """The discrete Fourier transform of `values` (a power of two of them)."""
    count = len(values)
    out = list(values)
    swap = 0
    for index in range(1, count):
        bit = count >> 1
        while swap & bit:
            swap ^= bit
            bit >>= 1
        swap |= bit
        if index < swap:
            out[index], out[swap] = out[swap], out[index]
    size = 2
    while size <= count:
        step = cmath.exp(-2j * math.pi / size)
        for start in range(0, count, size):
            turn = 1 + 0j
            for k in range(start, start + size // 2):
                low = out[k]
                high = out[k + size // 2] * turn
                out[k] = low + high
                out[k + size // 2] = low - high
                turn *= step
        size *= 2
    return out


def strongest(frames, rate):
    """The frequency with the most power in `frames`, in Hz."""
    # Where about: a transform of a window from the middle (16384 frames
    # at the most), each bin rate / size Hz wide.
    size = 1
    while size * 2 <= min(len(frames), 16384):
        size *= 2
    if size < 64:
        return 0.0
    first = (len(frames) - size) // 2
    window = [frames[first + k] * (0.5 - 0.5 * math.cos(2 * math.pi * k / size)) for k in range(size)]
    spectrum = transform(window)
    peak = max(range(1, size // 2), key=lambda k: abs(spectrum[k]))
    # Then exactly: Goertzel's filter over the whole sound, at the
    # frequencies of that bin and its neighbours, narrowed three times.
    low = (peak - 1) * rate / size
    high = (peak + 1) * rate / size
    best = peak * rate / size
    for _ in range(3):
        steps = 8
        candidates = [low + (high - low) * k / steps for k in range(steps + 1)]
        best = max(candidates, key=lambda hz: goertzel(frames, rate, hz) if 0 < hz < rate / 2 else -1.0)
        width = (high - low) / steps
        low, high = best - width, best + width
    return best


def look(path):
    """What the file holds: a dict, or NotSound."""
    rate, channels, bits, frames, loud = read_wave(path)
    found = {'rate': rate, 'channels': channels, 'bits': bits, 'frames': len(frames), 'sound_ms': 0.0, 'start_ms': 0.0, 'hz': 0.0, 'hole_ms': 0.0, 'hole_at_ms': 0.0}
    if True not in loud:
        return found
    first = loud.index(True)
    last = len(loud) - 1 - loud[::-1].index(True)
    found['start_ms'] = first * 1000 / rate
    found['sound_ms'] = (last - first + 1) * 1000 / rate
    found['hz'] = strongest(frames[first:last + 1], rate)
    run = 0
    longest = 0
    longest_at = first
    for index in range(first, last + 1):
        if loud[index]:
            run = 0
        else:
            run += 1
            if run > longest:
                longest = run
                longest_at = index - run + 1
    found['hole_ms'] = longest * 1000 / rate
    found['hole_at_ms'] = longest_at * 1000 / rate
    return found


def judge(found, hz, ms, no_holes):
    """What is wrong with what was found: a list of sentences, empty when nothing is."""
    wrong = []
    if found['sound_ms'] == 0:
        return ['the file is silent']
    if abs(found['hz'] - hz) > hz * TOLERANCE_HZ:
        wrong.append('the strongest frequency is %.1f Hz, not within 1 %% of %g Hz' % (found['hz'], hz))
    if abs(found['sound_ms'] - ms) > TOLERANCE_MS:
        wrong.append('the sound is %.0f ms long, not within %d ms of %g ms' % (found['sound_ms'], TOLERANCE_MS, ms))
    if no_holes and found['hole_ms'] > HOLE_MS:
        wrong.append('%.1f ms of silence inside the sound, at %.0f ms of the file (more than %d ms)' % (found['hole_ms'], found['hole_at_ms'], HOLE_MS))
    return wrong


def check(path, hz, ms, no_holes):
    try:
        found = look(path)
    except (OSError, NotSound, struct.error) as error:
        print('check_tone: %s: %s' % (path, error))
        return 2
    print('check_tone: %s: %d Hz, %d channels, %d bits, %d frames; sound from %.0f ms on for %.0f ms, strongest at %.1f Hz, longest silence inside %.1f ms'
          % (path, found['rate'], found['channels'], found['bits'], found['frames'], found['start_ms'], found['sound_ms'], found['hz'], found['hole_ms']))
    wrong = judge(found, hz, ms, no_holes)
    for sentence in wrong:
        print('check_tone: FAIL %s' % sentence)
    return 1 if wrong else 0


def tone_file(path, hz, ms, rate=48000, channels=2, lead_ms=0, hole=None, finished=True, bits=16):
    """A WAVE file of a tone at half scale after `lead_ms` of silence; `hole`: (at ms, for ms) of zeros in it."""
    frames = bytearray()
    silent = rate * lead_ms // 1000
    count = rate * ms // 1000
    for n in range(silent + count + silent):
        value = 0.0
        if silent <= n < silent + count:
            value = 0.5 * math.sin(2 * math.pi * hz * (n - silent) / rate)
            if hole is not None and hole[0] * rate // 1000 <= n - silent < (hole[0] + hole[1]) * rate // 1000:
                value = 0.0
        if bits == 8:
            frames += bytes([128 + int(round(value * 127))]) * channels
        else:
            frames += struct.pack('<h', int(round(value * 32767))) * channels
    width = bits // 8
    lengths = (36 + len(frames), len(frames)) if finished else (0, 0)
    with open(path, 'wb') as file:
        file.write(b'RIFF' + struct.pack('<I', lengths[0]) + b'WAVEfmt ' + struct.pack('<IHHIIHH', 16, 1, channels, rate, rate * channels * width, channels * width, bits) + b'data' + struct.pack('<I', lengths[1]))
        file.write(frames)


def self_test():
    import os
    import tempfile
    failures = 0

    def expect(what, status, wanted):
        nonlocal failures
        if status == wanted:
            print('ok   %s' % what)
        else:
            print('FAIL %s: exit %d, expected %d' % (what, status, wanted))
            failures += 1

    with tempfile.TemporaryDirectory() as directory:
        whole = os.path.join(directory, 'whole.wav')
        tone_file(whole, 440, 2000)
        expect('2 s of 440 Hz pass, with --no-holes too', check(whole, 440, 2000, True), 0)
        expect('the same file is not 2 s of 1000 Hz', check(whole, 1000, 2000, False), 1)
        expect('the same file is not 3 s of 440 Hz', check(whole, 440, 3000, False), 1)
        holed = os.path.join(directory, 'holed.wav')
        tone_file(holed, 440, 2000, hole=(700, 50))
        expect('2 s of 440 Hz with 50 ms of zeros in them fail with --no-holes', check(holed, 440, 2000, True), 1)
        expect('and pass without it', check(holed, 440, 2000, False), 0)
        cut = os.path.join(directory, 'cut.wav')
        tone_file(cut, 440, 2000, lead_ms=300, finished=False)
        expect('a header whose lengths are 0 (the writer was killed), silence before and after the tone', check(cut, 440, 2000, True), 0)
        long = os.path.join(directory, 'long.wav')
        tone_file(long, 440, 2000)
        with open(long, 'r+b') as file:
            file.seek(4)
            file.write(struct.pack('<I', 0x7FFFFFF0))
            file.seek(40)
            file.write(struct.pack('<I', 0x7FFFFF00))
        expect('a header whose lengths reach beyond the file', check(long, 440, 2000, True), 0)
        mono = os.path.join(directory, 'mono.wav')
        tone_file(mono, 1000, 500, rate=44100, channels=1, bits=8)
        expect('500 ms of 1000 Hz, one channel of 8 bits at 44100 Hz', check(mono, 1000, 500, True), 0)
        silent = os.path.join(directory, 'silent.wav')
        tone_file(silent, 440, 0, lead_ms=500)
        expect('a silent file fails', check(silent, 440, 2000, False), 1)
        expect('a file that is not there', check(os.path.join(directory, 'none.wav'), 440, 2000, False), 2)
    print('PASS check_tone.py tells a tone from another, a hole and silence' if failures == 0 else 'FAIL check_tone.py: %d of its own cases' % failures)
    return 0 if failures == 0 else 1


def main(arguments):
    if arguments == ['--self-test']:
        return self_test()
    no_holes = '--no-holes' in arguments
    rest = [word for word in arguments if word != '--no-holes']
    try:
        if len(rest) != 3:
            raise ValueError
        hz = float(rest[1])
        ms = float(rest[2])
    except ValueError:
        print('usage: check_tone.py [--no-holes] WAV HZ MS | --self-test', file=sys.stderr)
        return 2
    return check(rest[0], hz, ms, no_holes)


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
