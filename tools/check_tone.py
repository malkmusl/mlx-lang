#!/usr/bin/env python3
"""Whether a WAVE file holds one tone, as long as it was played.

    tools/check_tone.py [--no-holes] [--within MS] WAV HZ MS
    tools/check_tone.py --self-test

The checks of brixOS's sound (tools/check_brix_audio.sh) and of the sound
server (tools/check_audio.sh, tools/check_voyager.sh) play a tone and look
at what came out: the file QEMU's `-audiodev wav` wrote for an emulated
sound card, or the file a sound server's file output wrote.

Exit 0 when all of this holds, 1 when one does not:

- the strongest frequency of the sound is within 1 % of HZ;
- the sound (from the first frame that is not silence to the last) is
  within 100 ms of MS long, or within as many as --within says (a whole
  number, 0 or more);
- with --no-holes: no silence of more than 5 ms lies inside it, and the
  tone goes on: nowhere inside the sound is the sine not the continuation
  of what came before it.

What was found is printed either way, and what failed after it, a line
that begins with `check_tone: FAIL` for each thing. Exit 2 for a file that
cannot be read as sound or for wrong arguments. The options stand before
the file, in either order.

Where the tone does not go on: a stretch of it is missing and the rest
follows at once (QEMU's `-audiodev wav` writes nothing for time in which
its card had nothing to play), a stretch is there twice (a driver played
an old period again), or something else is in its place, silence of any
length too. The tone followed is the one that was found, not HZ. Such a
place fails whatever its size: the samples do not tell how much time is
missing. It is told in ms of the file, to a few ms; places less than four
to six periods of the tone apart count as one.

What that cannot hear:

- a missing or doubled stretch of whole periods of the tone (at 48000 Hz a
  period of 480 Hz is 100 frames, and 1000 missing ones cannot be seen):
  it leaves the sine exactly as it was. Only the length shows it, so a
  check that wants the whole tone asks --no-holes --within 5;
- a jump of less than about a fifteenth of a period (at 48000 Hz seven
  frames of 440 Hz are heard wherever they are missing, fewer may not be);
- anything in a sound shorter than four periods, and in the first and last
  moments of a sound in which the tone is not yet or no longer at half its
  height (four periods at the most: a codec lets a tone fade).

And a tone of no more than three steps of its samples is so rough that
--no-holes takes it for one that does not go on.

The file: PCM of 8, 16, 24 or 32 bits or floats of 32 or 64 bits, any
number of channels at any rate (the channels are added up). A header whose
lengths are 0 or reach beyond the file's end is taken for what it is, the
header of a writer that was ended before it could finish it (QEMU killed
at a check's end): the sound is then everything after the header.

No module beyond Python's own.
"""
import cmath
import math
import random
import struct
import sys
from operator import mul

# A sample this close to zero is silence: one step of 16 bits.
SILENCE = 1.0 / 32768
TOLERANCE_HZ = 0.01
TOLERANCE_MS = 100
HOLE_MS = 5
# The tone is laid against a sine over this many periods at a time, and what
# is left when the sine is taken off may be this part of the tone's level.
# Measured: clean tones leave up to 0.008 of it, a lossy codec's 0.04, the
# faults of the self-test 0.43 and more wherever they lie.
FIT_PERIODS = 4
FIT_REST = 0.16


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


def breaks(frames, rate, hz):
    """The places at which the tone of `hz` in `frames` does not go on: frame numbers.

    A sine of `hz` is fitted to each window of FIT_PERIODS periods, the
    windows overlapping by half. A tone that goes on is that sine and leaves
    nothing. A window with a jump in it holds two sines, one with something
    else in it is no sine: neither fits, wherever in the window it is."""
    size = round(FIT_PERIODS * rate / hz) if hz > 0 else 0
    if size == 0 or len(frames) < size:
        return []
    level = math.sqrt(sum(map(mul, frames, frames)) / len(frames))
    # (The tone from half its height on to half its height: see the head.)
    half = level * math.sqrt(2) / 2
    first = next((k for k in range(size) if abs(frames[k]) > half), 0)
    end = len(frames) - next((k for k in range(size) if abs(frames[-1 - k]) > half), 0)
    if end - first < size:
        return []
    turn = 2 * math.pi * hz / rate
    cosine = [math.cos(turn * n) for n in range(size)]
    sine = [math.sin(turn * n) for n in range(size)]
    cc = sum(map(mul, cosine, cosine))
    ss = sum(map(mul, sine, sine))
    cs = sum(map(mul, cosine, sine))
    places = []
    fits = True
    heard = first
    for start in [*range(first, end - size, max(size // 2, 1)), end - size]:
        window = frames[start:start + size]
        c = sum(map(mul, window, cosine))
        s = sum(map(mul, window, sine))
        # (Least squares: the sine a * cosine + b * sine nearest to the window.)
        a = (c * ss - s * cs) / (cc * ss - cs * cs)
        b = (s * cc - c * cs) / (cc * ss - cs * cs)
        rest = sum(map(mul, window, window)) - a * c - b * s
        fitted = fits
        fits = rest <= (FIT_REST * level) ** 2 * size
        if fitted and not fits:
            # (Between what still fitted and this window's end.)
            places.append((heard + start + size) // 2)
        heard = start + size
    return places


def look(path, no_holes):
    """What the file holds: a dict, or NotSound. Where the tone does not go on only for `no_holes`."""
    rate, channels, bits, frames, loud = read_wave(path)
    found = {'rate': rate, 'channels': channels, 'bits': bits, 'frames': len(frames), 'sound_ms': 0.0, 'start_ms': 0.0, 'hz': 0.0, 'hole_ms': 0.0, 'hole_at_ms': 0.0, 'breaks_ms': []}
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
    if no_holes:
        found['breaks_ms'] = [(first + place) * 1000 / rate for place in breaks(frames[first:last + 1], rate, found['hz'])]
    return found


def judge(found, hz, ms, no_holes, within):
    """What is wrong with what was found: a list of sentences, empty when nothing is. `within`: None is TOLERANCE_MS."""
    wrong = []
    if found['sound_ms'] == 0:
        return ['the file is silent']
    if abs(found['hz'] - hz) > hz * TOLERANCE_HZ:
        wrong.append('the strongest frequency is %.1f Hz, not within 1 %% of %g Hz' % (found['hz'], hz))
    if within is not None:
        if abs(found['sound_ms'] - ms) > within:
            wrong.append('the sound is %.1f ms long, not within %d ms of %g ms' % (found['sound_ms'], within, ms))
    elif abs(found['sound_ms'] - ms) > TOLERANCE_MS:
        wrong.append('the sound is %.0f ms long, not within %d ms of %g ms' % (found['sound_ms'], TOLERANCE_MS, ms))
    if no_holes and found['hole_ms'] > HOLE_MS:
        wrong.append('%.1f ms of silence inside the sound, at %.0f ms of the file (more than %d ms)' % (found['hole_ms'], found['hole_at_ms'], HOLE_MS))
    if found['breaks_ms']:
        more = len(found['breaks_ms']) - 1
        wrong.append('the tone does not go on at %.0f ms of the file%s' % (found['breaks_ms'][0], ', nor at %d more' % more if more else ''))
    return wrong


def check(path, hz, ms, no_holes, within=None):
    try:
        found = look(path, no_holes)
    except (OSError, NotSound, struct.error) as error:
        print('check_tone: %s: %s' % (path, error))
        return 2
    goes_on = ''
    if no_holes:
        goes_on = ', places where the tone does not go on: %d' % len(found['breaks_ms'])
        if found['breaks_ms']:
            goes_on += ', the first at %.0f ms' % found['breaks_ms'][0]
    print('check_tone: %s: %d Hz, %d channels, %d bits, %d frames; sound from %.0f ms on for %.0f ms, strongest at %.1f Hz, longest silence inside %.1f ms%s'
          % (path, found['rate'], found['channels'], found['bits'], found['frames'], found['start_ms'], found['sound_ms'], found['hz'], found['hole_ms'], goes_on))
    wrong = judge(found, hz, ms, no_holes, within)
    for sentence in wrong:
        print('check_tone: FAIL %s' % sentence)
    return 1 if wrong else 0


def tone_file(path, hz, ms, rate=48000, channels=2, lead_ms=0, hole=None, finished=True, bits=16, cut=None, again=None, noise=None, played_at=None):
    """A WAVE file of a tone at half scale after `lead_ms` of silence.

    `hole`: (at ms, for ms) of zeros in it. The other faults are (at ms, for
    frames): `cut` is missing, the frames after it follow at once; `again`
    is there twice, the second time right after the first; `noise` has noise
    of the tone's level in its place. `played_at`: the rate the tone was
    made at, turned into `rate` between neighbouring samples (as QEMU does)."""
    made = rate if played_at is None else played_at
    tone = [0.5 * math.sin(2 * math.pi * hz * n / made) for n in range(made * ms // 1000)]
    if hole is not None:
        for n in range(hole[0] * made // 1000, (hole[0] + hole[1]) * made // 1000):
            tone[n] = 0.0
    if cut is not None:
        at = cut[0] * made // 1000
        del tone[at:at + cut[1]]
    if again is not None:
        at = again[0] * made // 1000
        tone[at:at] = tone[at:at + again[1]]
    if noise is not None:
        at = noise[0] * made // 1000
        dice = random.Random(1)
        for n in range(at, at + noise[1]):
            tone[n] = dice.uniform(-0.5, 0.5)
    if made != rate:
        tone.append(0.0)
        between = []
        for n in range((len(tone) - 1) * rate // made):
            before, part = divmod(n * made, rate)
            between.append(tone[before] + (tone[before + 1] - tone[before]) * part / rate)
        tone = between
    silent = [0.0] * (rate * lead_ms // 1000)
    frames = bytearray()
    for value in silent + tone + silent:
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
    import contextlib
    import io
    import os
    import re
    import tempfile
    failures = 0

    def expect(what, status, wanted):
        nonlocal failures
        if status == wanted:
            print('ok   %s' % what)
        else:
            print('FAIL %s: exit %d, expected %d' % (what, status, wanted))
            failures += 1

    def said(arguments):
        """(exit status, what was printed) of the tool called with `arguments`."""
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            status = main(arguments)
        print(out.getvalue(), end='')
        return status, out.getvalue()

    def goes_on(what, path, hz, ms):
        expect(what, said(['--no-holes', path, hz, ms])[0], 0)

    def breaks_off(what, path, hz, ms, at):
        """The file fails with --no-holes for one place, near `at` ms, and for nothing else."""
        nonlocal failures
        status, text = said(['--no-holes', path, hz, ms])
        places = re.findall(r'FAIL the tone does not go on at (\d+) ms of the file$', text, re.M)
        expect(what, status, 1)
        if status == 1 and not (text.count('FAIL') == 1 and len(places) == 1 and abs(int(places[0]) - at) <= 5):
            print('FAIL %s: not told as the one place at %d ms' % (what, at))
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

        # A tone that does not go on.
        made = os.path.join(directory, 'made.wav')
        tone_file(made, 440, 1000, cut=(700, 480))
        breaks_off('10 ms of the tone are missing', made, '440', '1000', 700)
        expect('and pass without --no-holes', check(made, 440, 1000, False), 0)
        tone_file(made, 440, 1000, cut=(700, 48))
        breaks_off('1 ms of the tone is missing (a packet of a USB card)', made, '440', '1000', 700)
        tone_file(made, 440, 1000, rate=44100, cut=(700, 448))
        breaks_off('448 frames at 44100 Hz are missing (an entry of the HD Audio driver\'s buffer)', made, '440', '1000', 700)
        tone_file(made, 440, 1000, again=(700, 480))
        breaks_off('10 ms of the tone are there twice', made, '440', '1000', 710)
        tone_file(made, 440, 1000, noise=(700, 96))
        breaks_off('2 ms of noise in the tone\'s place', made, '440', '1000', 700)
        tone_file(made, 440, 1000, lead_ms=100, cut=(3, 48))
        breaks_off('1 ms missing right after the tone\'s beginning', made, '440', '1000', 103)
        tone_file(made, 440, 1000, lead_ms=100, cut=(996, 48))
        breaks_off('1 ms missing right before its end', made, '440', '1000', 1096)

        # What is not such a place.
        tone_file(made, 440, 990, lead_ms=100)
        goes_on('the tone\'s own beginning and end, silence before and after them', made, '440', '990')
        tone_file(made, 440, 987)
        goes_on('and with none, the end in the middle of a period', made, '440', '987')
        goes_on('8 bits, one channel, 1000 Hz at 44100 Hz', mono, '1000', '500')
        tone_file(made, 440, 1000, rate=44100, played_at=48000)
        goes_on('a tone of 48000 Hz turned into 44100 Hz between neighbouring samples', made, '440', '1000')
        tone_file(made, 442, 1000)
        goes_on('442 Hz asked as 440', made, '440', '1000')

        # The limit: whole periods leave the sine as it was, only the length shows them.
        tone_file(made, 480, 1000, cut=(700, 1000))
        goes_on('ten whole periods missing cannot be seen in the samples', made, '480', '1000')
        expect('and fail with --within 5', said(['--no-holes', '--within', '5', made, '480', '1000'])[0], 1)
        tone_file(made, 480, 1000, again=(700, 1000))
        goes_on('nor ten whole periods that are there twice', made, '480', '1000')
        expect('and they fail with --within 5', said(['--no-holes', '--within', '5', made, '480', '1000'])[0], 1)

        # The length to the millisecond.
        expect('2000 ms pass with --within 5', said(['--within', '5', whole, '440', '2000'])[0], 0)
        expect('and with both options, in the other order', said(['--within', '5', '--no-holes', whole, '440', '2000'])[0], 0)
        tone_file(made, 440, 1960)
        expect('1960 ms asked as 2000 pass without --within', said([made, '440', '2000'])[0], 0)
        status, text = said(['--within', '5', made, '440', '2000'])
        expect('and fail with --within 5, which the line names', status if 'within 5 ms of 2000 ms' in text else -1, 1)
        for wrong in (['--within', 'x', whole, '440', '2000'], ['--within', '-1', whole, '440', '2000'], ['--within', '2.5', whole, '440', '2000'], ['--within']):
            expect('wrong arguments: %s' % ' '.join(wrong[:2]), said(wrong)[0], 2)
    print('PASS check_tone.py tells a tone from another, a hole, a tone that does not go on, one cut short and silence' if failures == 0 else 'FAIL check_tone.py: %d of its own cases' % failures)
    return 0 if failures == 0 else 1


def main(arguments):
    if arguments == ['--self-test']:
        return self_test()
    no_holes = '--no-holes' in arguments
    rest = [word for word in arguments if word != '--no-holes']
    within = None
    try:
        if '--within' in rest:
            at = rest.index('--within')
            bound = rest[at + 1] if at + 1 < len(rest) else ''
            if not (bound.isascii() and bound.isdigit()):
                raise ValueError
            within = int(bound)
            del rest[at:at + 2]
        if len(rest) != 3:
            raise ValueError
        hz = float(rest[1])
        ms = float(rest[2])
    except ValueError:
        print('usage: check_tone.py [--no-holes] [--within MS] WAV HZ MS | --self-test', file=sys.stderr)
        return 2
    return check(rest[0], hz, ms, no_holes, within)


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
