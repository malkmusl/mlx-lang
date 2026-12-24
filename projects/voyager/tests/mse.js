// A media source's segments made by the page itself (mse.html and
// msepages.html, for tools/check_voyager.sh): H.264 and AAC in fragmented MP4, any second of
// a video of any length and in any size, so that a test may start an hour
// into one. Every picture says which it is: the first row of macroblocks
// is the second in binary (white and black, the lowest bit on the left),
// the last row is white as far as the picture's number within its
// second, the rest is one colour, the video's. The sound is silence.
'use strict';

const RATE = 25;           // pictures a second
const SOUND_RATE = 44100;  // Hz, 1024 frames a block

class Bits {
    constructor() { this.bytes = []; this.byte = 0; this.count = 0; }
    bit(value) {
        this.byte = this.byte << 1 | value;
        if (++this.count === 8) { this.bytes.push(this.byte); this.byte = 0; this.count = 0; }
    }
    u(size, value) { for (let i = size - 1; i >= 0; --i) this.bit(value >>> i & 1); }
    ue(value) {
        const size = 32 - Math.clz32(value + 1);
        this.u(size - 1, 0);
        this.u(size, value + 1);
    }
    align() { while (this.count) this.bit(0); }
    end() { this.bit(1); this.align(); return this.bytes; }
}

// The NAL unit of an RBSP: its header and the emulation prevention.
function nal(header, rbsp) {
    const out = [header];
    let zeros = 0;
    for (const byte of rbsp) {
        if (zeros >= 2 && byte <= 3) { out.push(3); zeros = 0; }
        out.push(byte);
        zeros = byte ? 0 : zeros + 1;
    }
    return out;
}

const WHITE = [235, 128, 128];
const BLACK = [16, 128, 128];

class Video {
    // `size` in macroblocks, `colour` as Y, Cb, Cr.
    constructor(columns, rows, colour) {
        this.columns = columns;
        this.rows = rows;
        this.colour = colour;
        // Baseline, level 3: one reference picture, output as decoded.
        const sps = new Bits();
        sps.u(8, 66); sps.u(8, 0xc0); sps.u(8, 30);
        sps.ue(0); sps.ue(0); sps.ue(2); sps.ue(1); sps.u(1, 0);
        sps.ue(columns - 1); sps.ue(rows - 1);
        sps.u(1, 1); sps.u(1, 1); sps.u(1, 0); sps.u(1, 0);
        this.sps = nal(0x67, sps.end());
        const pps = new Bits();
        pps.ue(0); pps.ue(0); pps.u(1, 0); pps.u(1, 0); pps.ue(0); pps.ue(0); pps.ue(0);
        pps.u(1, 0); pps.u(2, 0); pps.ue(0); pps.ue(0); pps.ue(0); pps.u(1, 1); pps.u(1, 0); pps.u(1, 0);
        this.pps = nal(0x68, pps.end());
    }
    // A macroblock of one colour, uncompressed (I_PCM).
    plain(bits, type, colour) {
        bits.ue(type);
        bits.align();
        for (let i = 0; i < 384; ++i) bits.u(8, colour[i < 256 ? 0 : i < 320 ? 1 : 2]);
    }
    picture(second, index) {
        const bits = new Bits();
        const all = this.columns * this.rows;
        bits.ue(0); bits.ue(index ? 5 : 7); bits.ue(0); bits.u(4, index & 15);
        if (!index) {
            bits.ue(second & 1);
            bits.u(1, 0); bits.u(1, 0);
            bits.ue(0); bits.ue(1);
            for (let i = 0; i < this.columns; ++i) this.plain(bits, 25, i < 31 && second >> i & 1 ? WHITE : BLACK);
            for (let i = 0; i < this.columns; ++i) this.plain(bits, 25, this.colour);
            // The rest predicted from its neighbours (Intra 16x16, DC)
            // with no residual; below the uncompressed ones another table
            // says so.
            for (let i = 2 * this.columns; i < all; ++i) {
                bits.ue(3); bits.ue(0); bits.ue(0);
                if (i < 3 * this.columns) bits.u(6, 3); else bits.u(1, 1);
            }
            return nal(0x65, bits.end());
        }
        // The picture before it, one macroblock of the last row now white.
        bits.u(1, 0); bits.u(1, 0); bits.u(1, 0);
        bits.ue(0); bits.ue(1);
        const at = all - this.columns + Math.min(index, this.columns) - 1;
        bits.ue(at);
        this.plain(bits, 5 + 25, WHITE);
        if (all - at - 1) bits.ue(all - at - 1);
        return nal(0x41, bits.end());
    }
}

// ---- MP4 ----

const word = value => [value >>> 24 & 255, value >>> 16 & 255, value >>> 8 & 255, value & 255];
const half = value => [value >>> 8 & 255, value & 255];
const text = value => [...value].map(c => c.charCodeAt(0));
const zeros = count => new Array(count).fill(0);
const box = (name, ...parts) => { const body = parts.flat(); return [...word(body.length + 8), ...text(name), ...body]; };
const full = (name, version, flags, ...parts) => box(name, word(version << 24 | flags), ...parts);
const MATRIX = [...word(65536), ...zeros(12), ...word(65536), ...zeros(12), ...word(0x40000000)];

function movie(video, timescale, entry, width, height) {
    const table = box('stbl', full('stsd', 0, 0, word(1), entry), full('stts', 0, 0, word(0)), full('stsc', 0, 0, word(0)), full('stsz', 0, 0, word(0), word(0)), full('stco', 0, 0, word(0)));
    const data = box('dinf', full('dref', 0, 0, word(1), full('url ', 0, 1)));
    const media = box('mdia', full('mdhd', 0, 0, word(0), word(0), word(timescale), word(0), half(0x55c4), half(0)),
        full('hdlr', 0, 0, word(0), text(video ? 'vide' : 'soun'), zeros(12), text('mse\0')),
        box('minf', video ? full('vmhd', 0, 1, zeros(8)) : full('smhd', 0, 0, zeros(4)), data, table));
    return new Uint8Array([...box('ftyp', text('iso5'), word(512), text('iso5iso6mp41')),
        ...box('moov', full('mvhd', 0, 0, word(0), word(0), word(1000), word(0), word(65536), half(256), zeros(10), MATRIX, zeros(24), word(2)),
            box('trak', full('tkhd', 0, 7, word(0), word(0), word(1), word(0), word(0), zeros(8), half(0), half(0), half(video ? 0 : 256), half(0), MATRIX, word(width << 16), word(height << 16)), media),
            box('mvex', full('trex', 0, 0, word(1), word(1), word(0), word(0), word(0))))]);
}

function videoStart(video) {
    const width = video.columns * 16, height = video.rows * 16;
    const avcc = box('avcC', [1, video.sps[1], video.sps[2], video.sps[3], 0xff, 0xe1], half(video.sps.length), video.sps, [1], half(video.pps.length), video.pps);
    return movie(true, RATE, box('avc1', zeros(6), half(1), zeros(16), half(width), half(height), word(0x480000), word(0x480000), word(0), half(1), zeros(32), half(24), half(0xffff), avcc), width, height);
}

function soundStart() {
    // AAC-LC, 44100 Hz (4), one channel.
    const config = [2 << 3 | 4 >> 1, (4 & 1) << 7 | 1 << 3];
    const decoder = [4, 13 + 2 + config.length, 0x40, 0x15, ...zeros(11), 5, config.length, ...config];
    const esds = full('esds', 0, 0, [3, 3 + decoder.length + 3, 0, 1, 0, ...decoder, 6, 1, 2]);
    return movie(false, SOUND_RATE, box('mp4a', zeros(6), half(1), zeros(8), half(1), half(16), zeros(4), word(SOUND_RATE << 16 >>> 0), esds), 0, 0);
}

// A media segment of `samples` (their bytes), each `duration` long, from
// `start` in the track's timescale; the first alone is a key picture
// (`video`), or all are.
function fragment(start, duration, samples, video) {
    const run = samples.flatMap((sample, index) => [...word(duration), ...word(sample.length), ...word(video && index ? 0x01010000 : 0x02000000)]);
    const track = offset => box('traf', full('tfhd', 0, 0x20000, word(1)), full('tfdt', 1, 0, word(Math.floor(start / 4294967296)), word(start >>> 0)),
        full('trun', 0, 0x701, word(samples.length), word(offset), run));
    const head = offset => box('moof', full('mfhd', 0, 0, word(1)), track(offset));
    const offset = head(0).length + 8;
    const size = samples.reduce((sum, sample) => sum + sample.length, 0);
    const out = new Uint8Array(offset + size);
    out.set(head(offset));
    out.set([...word(size + 8), ...text('mdat')], offset - 8);
    let at = offset;
    for (const sample of samples) { out.set(sample, at); at += sample.length; }
    return out;
}

// The seconds `from` to `to` of `video`'s pictures.
function videoPart(video, from, to) {
    const parts = [];
    for (let second = from; second < to; ++second) {
        const samples = [];
        for (let index = 0; index < RATE; ++index) {
            const bytes = video.picture(second, index);
            samples.push([...word(bytes.length), ...bytes]);
        }
        parts.push(fragment(second * RATE, 1, samples, true));
    }
    return joined(parts);
}

// The sound of the seconds `from` to `to`, in whole blocks.
function soundPart(from, to) {
    const first = Math.ceil(from * SOUND_RATE / 1024), end = Math.ceil(to * SOUND_RATE / 1024);
    // One channel element of a long block without a band, and the end.
    return fragment(first * 1024, 1024, new Array(end - first).fill([0, 0, 0, 7]), false);
}

function joined(parts) {
    const out = new Uint8Array(parts.reduce((sum, part) => sum + part.length, 0));
    let at = 0;
    for (const part of parts) { out.set(part, at); at += part.length; }
    return out;
}

// What a picture of `Video`s on the element says: its second and its
// number in it (as the last row tells: the numbers above the width in
// macroblocks look alike), its size and the colour of its middle.
const canvas = document.createElement('canvas');
function look(element) {
    const width = element.videoWidth, height = element.videoHeight;
    if (!width) return null;
    if (canvas.width !== width || canvas.height !== height) { canvas.width = width; canvas.height = height; }
    const context = canvas.getContext('2d', { willReadFrequently: true });
    context.drawImage(element, 0, 0, width, height);
    const pixels = context.getImageData(0, 0, width, height).data;
    const at = (column, y) => (y * width + column * 16 + 8) * 4;
    let second = 0, index = 0;
    for (let i = 0; i < width / 16; ++i) {
        if (i < 31 && pixels[at(i, 8)] > 128) second += 1 << i;
        const p = at(i, height - 8);
        if (pixels[p] > 200 && pixels[p + 1] > 200 && pixels[p + 2] > 200) ++index;
    }
    const p = at(width / 32 | 0, height / 2 | 0);
    return { time: second + index / RATE, second, index, width, height, colour: [pixels[p], pixels[p + 1], pixels[p + 2]] };
}

const later = ms => new Promise(done => setTimeout(done, ms));
const event = (element, name) => new Promise(done => element.addEventListener(name, done, { once: true }));

// A media source on `element`, with a source buffer for H.264 and one for
// AAC.
class Source {
    constructor(element, duration) {
        this.element = element;
        this.source = new MediaSource();
        this.duration = duration;
        element.src = URL.createObjectURL(this.source);
    }
    async open() {
        if (this.source.readyState !== 'open') await event(this.source, 'sourceopen');
        this.video = this.source.addSourceBuffer('video/mp4; codecs="avc1.42c01e"');
        this.sound = this.source.addSourceBuffer('audio/mp4; codecs="mp4a.40.2"');
        this.source.duration = this.duration;
        await this.append(this.sound, soundStart());
    }
    async append(buffer, bytes) {
        const settled = event(buffer, 'updateend');
        buffer.appendBuffer(bytes);
        await settled;
    }
    async remove(buffer, from, to) {
        const settled = event(buffer, 'updateend');
        buffer.remove(from, to);
        await settled;
    }
    // Another quality: its initialization segment.
    async use(video) {
        this.quality = video;
        await this.append(this.video, videoStart(video));
    }
    // In parts, as a player's network gives them: a segment is cut
    // anywhere.
    async part(from, to, sound = true) {
        const bytes = videoPart(this.quality, from, to);
        const cut = bytes.length * 2 / 5 | 0;
        await this.append(this.video, bytes.subarray(0, cut));
        await this.append(this.video, bytes.subarray(cut));
        if (sound) await this.append(this.sound, soundPart(from, to));
    }
}
