#!/usr/bin/env python3
# Holds the words our Vulkan driver gives the card for a real page against
# the reference, one by one:
#
#   tools/check_voyager_driver.sh --run host PAGE.html MLX_VULKAN_CARD_DUMP=FILE
#   tools/check_vulkan_words.py MESA FILE [--list]
#
# MESA is a directory with src/amd/registers/gfx81.json of Mesa mesa-24.0.0
# at its path in the tree (https://gitlab.freedesktop.org/mesa/mesa/-/raw/
# mesa-24.0.0/PATH); it is not kept in this repository. FILE is what the
# test library writes (projects/brix/vulkan/library/host.mlx: the streams,
# as the driver gives them to the kernel).
#
# Checked, for every submit of the page:
#   1. the streams are whole packets of a kind the driver is known to write
#      (PACKETS, by engine), none running past its stream;
#   2. every register written is one the reference names at that address,
#      and no bit is set that no field of it has;
#   3. a register that has one right value on this card and in this driver
#      whatever is drawn has it (FIXED: each was held against the place in
#      RADV or Linux v6.6 named beside it, by reading);
#   4. before every draw: the exports' formats and masks fit each other (a
#      format for the first target always, no hole, a mask bit only where a
#      format is, a target written only where the shader has an output).
# --list prints every packet and every value that came, decoded: the list a
# change of the driver is read against.
import json
import struct
import sys

# The kinds of packets, by engine (0 graphics, 1 compute): name, whether a
# register range.
PACKETS = {
    0x10: ('NOP', 'GC'), 0x12: ('CLEAR_STATE', 'G'), 0x15: ('DISPATCH_DIRECT', 'GC'),
    0x27: ('DRAW_INDEX_2', 'G'), 0x28: ('CONTEXT_CONTROL', 'G'), 0x2A: ('INDEX_TYPE', 'G'),
    0x2D: ('DRAW_INDEX_AUTO', 'G'), 0x2F: ('NUM_INSTANCES', 'G'), 0x42: ('PFP_SYNC_ME', 'G'),
    0x43: ('SURFACE_SYNC', 'G'), 0x46: ('EVENT_WRITE', 'GC'), 0x47: ('EVENT_WRITE_EOP', 'G'),
    0x50: ('DMA_DATA', 'GC'), 0x58: ('ACQUIRE_MEM', 'C'),
    0x69: ('SET_CONTEXT_REG', 'G'), 0x76: ('SET_SH_REG', 'GC'), 0x79: ('SET_UCONFIG_REG', 'G'),
}
RANGES = {0x69: 0x28000, 0x76: 0xB000, 0x79: 0x30000}
PAD = 0xFFFF1000

# Registers with one right value: where it was read.
FIXED = {
    'CB_COLOR0_ATTRIB': (0x108, 'gfx_v8_0.c modearray[8]: linear aligned, one sample'),
    'CB_COLOR0_CMASK_SLICE': (0, 'radv_device.c radv_initialise_color_surface'),
    'CB_COLOR0_DCC_CONTROL': (0, 'radv_device.c: no DCC'),
    'CB_COLOR0_VIEW': (0, 'radv_device.c: layer 0, level 0'),
    'DB_COUNT_CONTROL': (1, 'radv_cmd_buffer.c 3744: ZPASS_INCREMENT_DISABLE'),
    'DB_DEPTH_INFO': (0x1D0C21, 'gfx_v8_0.c modearray[5], mod2array[0]'),
    'DB_EQAA': (0x130000, 'radv_cmd_buffer.c 4314'),
    'DB_HTILE_SURFACE': (0, 'radv_device.c: no HTILE'),
    'DB_RENDER_OVERRIDE': (0x28, 'si_cmd_buffer.c'),
    'DB_RENDER_OVERRIDE2': (0, 'si_cmd_buffer.c'),
    'IA_MULTI_VGT_PARAM': ((0x200C007F, 0x2010007F), 'radv_get_ia_multi_vgt_param; Polaris: PRIMGROUP 128, MAX_PRIMGRP_IN_WAVE 2'),
    'PA_CL_CLIP_CNTL': (0x1080000, 'radv_cmd_buffer.c 2512'),
    'PA_CL_VTE_CNTL': (0x43F, 'si_cmd_buffer.c'),
    'PA_SC_AA_CONFIG': (0, 'radv_cmd_buffer.c 4314'),
    'PA_SC_MODE_CNTL_0': (2, 'radv_cmd_buffer.c 4383: VPORT_SCISSOR_ENABLE'),
    'PA_SC_MODE_CNTL_1': (0x60201BC, 'radv_cmd_buffer.c 2725; OUT_OF_ORDER_WATER_MARK 0 for 7, of the rasterization the driver never turns on'),
    'PA_SC_RASTER_CONFIG': (0x16000012, 'ac_gpu_info.c 2016 (Polaris 10)'),
    'PA_SC_RASTER_CONFIG_1': (0x2A, 'ac_gpu_info.c 2016 (Polaris 10)'),
    'PA_SU_PRIM_FILTER_CNTL': (0xC0000000, 'si_cmd_buffer.c'),
    'PA_SU_VTX_CNTL': (0x2D, 'si_cmd_buffer.c: PIX_CENTER, ROUND_TO_EVEN, 1/256'),
    'SPI_BARYC_CNTL': (0x1000000, 'radv_cmd_buffer.c 2725: FRONT_FACE_ALL_BITS'),
    'SPI_INTERP_CONTROL_0': (0x86B, 'si_cmd_buffer.c'),
    'SPI_SHADER_LATE_ALLOC_VS': (28, 'ac_shader_util.c ac_compute_late_alloc, 9 units an array'),
    'SPI_SHADER_PGM_RSRC3_VS': (0x3FFFFE, 'ac_shader_util.c ac_compute_late_alloc'),
    'VGT_ES_PER_GS': (0x40, 'si_cmd_buffer.c 215'),
    'VGT_GS_MODE': (0, 'radv_pipeline_graphics.c'),
    'VGT_GS_ONCHIP_CNTL': (0x2040, 'si_cmd_buffer.c'),
    'VGT_GS_PER_ES': (0x80, 'si_cmd_buffer.c 215'),
    'VGT_HOS_MAX_TESS_LEVEL': (0x42800000, 'si_cmd_buffer.c 215'),
    'VGT_INSTANCE_STEP_RATE_0': (1, 'si_cmd_buffer.c 232'),
    'VGT_PRIMITIVEID_EN': (0, 'radv_pipeline_graphics.c'),
    'VGT_REUSE_OFF': (0, 'radv_pipeline_graphics.c'),
    'VGT_SHADER_STAGES_EN': (0, 'radv_pipeline_graphics.c: a vertex shader alone'),
    'VGT_VERTEX_REUSE_BLOCK_CNTL': (30, 'radv_pipeline_graphics.c (Polaris: 30)'),
}


def registers(path):
    table = json.load(open(path))
    named = {}
    for one in table['register_mappings']:
        fields = table['register_types'].get(one.get('type_ref') or '', {}).get('fields', [])
        named.setdefault(one['map']['at'], (one['name'], fields))
    return named, table['enums']


def decoded(fields, enums, value):
    known, words = 0, []
    for field in fields:
        first, last = field['bits']
        mask = (1 << (last - first + 1)) - 1
        known |= mask << first
        part = value >> first & mask
        if part:
            name = next((e['name'] for e in enums.get(field.get('enum_ref') or '', {}).get('entries', []) if e['value'] == part), hex(part))
            words.append('%s=%s' % (field['name'], name))
    return ' '.join(words), value & ~known if fields else 0


class Dump:
    def __init__(self, path):
        self.file = open(path, 'rb')

    def take(self, count):
        data = self.file.read(count)
        if len(data) != count:
            raise EOFError
        return data

    def submits(self):
        while True:
            head = self.file.read(32)
            if len(head) < 32:
                return
            magic, number, engine, count = struct.unpack('<8s3Q', head)
            if magic != b'SUBMIT\0\0':
                sys.exit('not a dump of the test library (MLX_VULKAN_CARD_DUMP)')
            streams = []
            for _ in range(count):
                address, words = struct.unpack('<2Q', self.take(16))
                streams.append(struct.unpack('<%dI' % words, self.take(4 * words)))
            while struct.unpack('<Q', self.take(8))[0]:
                size, _ = struct.unpack('<2Q', self.take(16))
                self.take(size)
            yield number, engine, streams


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__ or 'usage: check_vulkan_words.py MESA FILE [--list]')
    named, enums = registers(sys.argv[1] + '/src/amd/registers/gfx81.json')
    listing = '--list' in sys.argv[3:]
    wrong, seen, packets, held, draws, submits = {}, {}, {}, set(), 0, 0

    def bad(what, where):
        wrong.setdefault(what, where)

    for number, engine, streams in Dump(sys.argv[2]).submits():
        submits += 1
        letter = 'G' if engine == 0 else 'C'
        state = {}
        for s, words in enumerate(streams):
            at = 0
            while at < len(words):
                where = 'submit %d, stream %d, word %d' % (number, s, at)
                header = words[at]
                if header == PAD:
                    at += 1
                    continue
                opcode, count = header >> 8 & 0xFF, (header >> 16 & 0x3FFF) + 1
                kind = PACKETS.get(opcode)
                if header >> 30 != 3 or kind is None or letter not in kind[1]:
                    bad('%s: header %#010x is no packet the driver is known to write there' % (letter, header), where)
                    break
                body = words[at + 1:at + 1 + count]
                if len(body) != count:
                    bad('%s: %s runs past its stream' % (letter, kind[0]), where)
                    break
                at += 1 + count
                if opcode not in RANGES:
                    packets.setdefault((letter, kind[0], body if opcode in (0x28, 0x2A, 0x43, 0x46, 0x47, 0x58) else ()), [0, where])[0] += 1
                    if opcode in (0x27, 0x2D):
                        draws += 1
                        exports(state, bad, where)
                    continue
                first = RANGES[opcode] + 4 * (body[0] & 0xFFFF)
                for k, value in enumerate(body[1:]):
                    address = first + 4 * k
                    if address not in named:
                        bad('%s: no register at %#x' % (letter, address), where)
                        continue
                    name, fields = named[address]
                    state[name] = value
                    text, loose = decoded(fields, enums, value)
                    if loose:
                        bad('%s %#010x: the bits %#x are no field\'s' % (name, value, loose), where)
                    if name in FIXED:
                        right = FIXED[name][0] if isinstance(FIXED[name][0], tuple) else (FIXED[name][0],)
                        held.add(name)
                        if value not in right:
                            bad('%s is %#x, not %s (%s)' % (name, value, ' or '.join(map(hex, right)), FIXED[name][1]), where)
                    seen.setdefault((letter, address, name, value), [0, where, text])[0] += 1
    if listing:
        for (letter, name, body), (count, where) in packets.items():
            print('%s %s %s | x%d, first %s' % (letter, name, ' '.join('%x' % w for w in body), count, where))
        for (letter, address, name, value), (count, where, text) in sorted(seen.items()):
            print('%s %05x %s %08x | %s | x%d, first %s' % (letter, address, name, value, text, count, where))
    for what, where in wrong.items():
        print('WRONG %s (%s)' % (what, where))
    print('%d submits, %d draws, %d values of registers, %d of %d with one right value seen: %s'
          % (submits, draws, len(seen), len(held), len(FIXED), '%d wrong' % len(wrong) if wrong else 'all as the reference has them'))
    sys.exit(1 if wrong or submits == 0 else 0)


def exports(state, bad, where):
    # radv_pipeline_graphics.c, radv_pipeline_init_blend_state (20.0: 620):
    # a format of 0 for the first target, and a hole below the last, hang
    # this generation.
    formats = state.get('SPI_SHADER_COL_FORMAT', 0)
    targets = [formats >> 4 * k & 15 for k in range(8)]
    last = max((k for k in range(8) if targets[k]), default=-1)
    if last < 0 and state.get('SPI_SHADER_Z_FORMAT', 0) == 0:
        bad('a draw whose pixel shader exports nothing', where)
    if any(targets[k] == 0 for k in range(last)):
        bad('SPI_SHADER_COL_FORMAT %#x has a hole' % formats, where)
    for k in range(8):
        shader, target = (state.get(name, 0) >> 4 * k & 15 for name in ('CB_SHADER_MASK', 'CB_TARGET_MASK'))
        if shader and not targets[k]:
            bad('CB_SHADER_MASK %#x has an output without a format' % state['CB_SHADER_MASK'], where)
        if target & ~shader:
            bad('CB_TARGET_MASK %#x writes what the shader does not give' % state['CB_TARGET_MASK'], where)


main()
