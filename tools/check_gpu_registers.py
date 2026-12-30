#!/usr/bin/env python3
# Holds every register number and field mask of the kernel's Radeon display
# code (projects/brix/kernel/gpu_display.mlx and gpu_mode.mlx), every
# number of its video BIOS reading and table interpreter (gpu_rom.mlx and
# atom.mlx), and every offset and value of the parameter blocks its mode
# set gives the card's tables (gpu_blocks.mlx), against Linux's files, so
# that none is from memory:
#
#   tools/check_gpu_registers.py [--only audio] HEADERS
#
# HEADERS is a directory with the files of Linux 6.6 listed below (they
# are not in this repository), side by side in it; or drivers/gpu/drm/amd
# of Linux's own tree, or of a part of it such as mlx-out/linux-6.6, each
# file where Linux has it (found by its name below HEADERS; one "of the
# kernel's tree" by its path from that tree's root). `--only audio` holds
# the card's audio alone and ends: that group stands on its own files.
# The other groups build on one another, in the order printed. A group
# whose file is missing is passed over with a line saying so, and those
# that build on it with it: the lines say what was held.
#
# The files, from drivers/gpu/drm/amd/ of the kernel's tree:
#   include/asic_reg/dce/dce_11_2_d.h          the registers' numbers
#   include/asic_reg/dce/dce_11_2_sh_mask.h    their fields
#   include/asic_reg/gmc/gmc_8_1_d.h           MC_VM_FB_LOCATION
#   amdgpu/vid.h                               the controllers' and
#                                              encoders' offsets
# and for the video BIOS and its tables:
#   include/asic_reg/smu/smu_7_1_1_d.h         the ROM registers
#   amdgpu/atom.h amdgpu/atom.c                the interpreter's numbers,
#                                              its opcode table
#   include/atombios.h include/atomfirmware.h  the ROM's structures
#   amdgpu/ObjectID.h                          the objects' numbers
#   include/uapi/linux/pci_regs.h              (of the kernel's tree) the
#                                              PCI configuration's ROM word
# and for a TMDS output's mode set (gpu_mode.mlx's part of it and
# gpu_blocks.mlx):
#   include/asic_reg/bif/bif_5_0_d.h           the firmware's scratch words
#   display/dc/dce112/dce112_resource.c        the HDMI strap's number and
#                                              bit
#   display/include/signal_types.h             a TMDS link's clocks
#   display/dc/dce/dce_stream_encoder.c        where HDMI scrambles from
#   display/dc/dce/dce_link_encoder.c          where HDMI needs the ROM's
#                                              word
#   display/dc/inc/hw/clk_mgr_internal.h       the display clock's dividers
#   display/dc/clk_mgr/dce100/dce_clk_mgr.c    the clock generator's default
# and for the hot plug lines and the EDID over DDC (gpu_plug.mlx and
# gpu_ddc.mlx):
#   display/dc/link/protocols/link_hpd.c       the hot plug filter's times
#   display/dc/dce/dce_i2c_hw.h dce_i2c_hw.c   the I2C engine's numbers
#   display/dc/gpio/hw_ddc.c                   the pad's time to settle
#   drivers/gpu/drm/drm_edid.c                 (of the kernel's tree) the
#   include/drm/drm_edid.h                     EDID's addresses and tries
# and for the card's audio (gpu_audio.mlx, edid.mlx's `audio`):
#   include/asic_reg/dce/dce_11_0_d.h,
#   include/asic_reg/dce/dce_11_0_sh_mask.h    the endpoints' registers as
#                                              dce_audio.c is built with
#                                              them
#   display/dc/dce/dce_audio.c                 the audio DTO, the
#                                              endpoint's values
#   display/dc/dce/dce_stream_encoder.c        N and CTS, the packets'
#                                              values
#   display/dc/dce112/dce112_resource.c        how many endpoints
#   display/dc/dc_types.h                      the formats' codes, the
#                                              rates' and speakers' bits
#   display/dc/inc/hw/hw_shared.h              the channels' bits
#   display/include/audio_types.h              the name's length
#   drivers/gpu/drm/drm_edid.c, include/drm/drm_edid.h
#                                              (of the kernel's tree) the
#                                              EDID's audio blocks
# and for a DisplayPort link (gpu_aux.mlx, gpu_link.mlx):
#   include/drm/display/drm_dp.h               (of the kernel's tree) the
#                                              monitor's registers
#   include/drm/drm_edid.h, drivers/gpu/drm/drm_edid.c,
#   drivers/gpu/drm/display/drm_dp_helper.c    (of the kernel's tree) the
#                                              EDID's addresses, the tries
#   display/dc/dc_ddc_types.h                  the AUX commands
#   display/dc/dc_dp_types.h                   the rates, the drive's levels
#   display/dc/dce/dce_aux.c, dce_aux.h        who holds a channel, its wait
#   display/dc/link/protocols/link_dp_training.c, link_dp_training_8b_10b.h,
#   display/dc/link/link_dpms.c                the training's counts
#   display/include/link_service_types.h       a rate's 27 MHz
# and for the picture brought to and from a DisplayPort output and that
# output's hot plug line (gpu_mode.mlx's "A MOVE WITH A DISPLAYPORT END",
# gpu_dpwatch.mlx):
#   display/dc/inc/hw/stream_encoder.h         the stream's pixel depth
#   display/dc/dc_dp_types.h                   the short pulse's bytes
#   include/drm/display/drm_dp.h               (of the kernel's tree) the
#                                              sink count's bits
#   display/dc/link/protocols/link_dp_irq_handler.c  where they are read
# and for a passive adapter behind a DisplayPort connector (gpu_adapter.mlx):
#   drivers/gpu/drm/display/drm_dp_dual_mode_helper.c,
#   include/drm/display/drm_dp_dual_mode_helper.h  (of the kernel's tree)
#   display/dc/link/link_detection.c           how often the display core
#                                              reads an adapter's ID
#
# Checked: each `const NAME: usize = 0x...` that is a register is the
# header's mmNAME; a controller's register is at each controller's offset
# the header's per-instance register of that name; an encoder block's
# register likewise in all seven blocks; each `const REGISTER__FIELD` is
# the header's REGISTER__FIELD_MASK; the fields gpu_display.mlx decodes
# with numbers written in place (listed below) are the header's masks and
# shifts; every number of the raw dump's runs is a register in each
# controller's block. Of the video BIOS code: each constant named as
# Linux names it is Linux's number; each `STRUCT__field` is the field's
# offset in atombios.h's packed structure (`STRUCT__size` its size); the
# tables' places in the ROM's two lists are the fields' places in
# ATOM_MASTER_LIST_OF_COMMAND_TABLES and ..._DATA_TABLES; each opcode is
# where atom.c's opcode_table has its function, with the destinations,
# the jumps' conditions and the tables of parts in that file's order. Of
# a TMDS output's mode set: the words for each PHY's PLL and each hot plug
# line, with their fields the same in all six; the per-controller clock
# words' fields in all six; the scratch words and the strap; the bits of
# the scratch words, the link's clocks and the dividers as Linux's files
# have them; and gpu_blocks.mlx's `STRUCT__field` offsets and its values
# named as atombios.h names them. Of the hot plug lines and the EDID over
# DDC: each register of a hot plug line's block at all six blocks, the
# pins' mask bits, the filter's times; the I2C engine's registers (each
# line's words at all six lines, each message's word), every field (the
# same bits in each line's word and each message's), the pins' words,
# the engine's numbers, the EDID's addresses and how often Linux tries,
# and the ROM's table of DDC lines.
# Of a DisplayPort link: the six AUX
# channels' registers and fields, the pads' calibration words, the DDC
# lines' pin words and the hot plug lines' words in all six, the back
# end's link words in all seven blocks (the one that is not in the
# header by dce112_resource.c's numbers); every address and bit of the
# monitor's registers as drm_dp.h has it; the AUX commands, the tries
# and waits, the rates, the training's counts and the two values
# set_dp_phy_pattern_passthrough_mode writes, each as Linux's file has
# it. Of the picture brought to another output (gpu_mode.mlx's "THE
# PICTURE BROUGHT TO ANOTHER OUTPUT", the transmitter's "init" and the
# PLL's power-down in gpu_blocks.mlx): the words of each PHY's PLL and
# each PHY's symbol clock that are read around the power-down and the new
# clock, at all six. Of a move with a DisplayPort end and that output's
# hot plug line (gpu_dpwatch.mlx): the stream's pixel depth, each line's
# interrupt word at all six and its two bits, the sink count's bits as
# drm_dp.h takes them, the bytes read at a short pulse as dc_dp_types.h
# has them (the 2 s between looks at the lanes are ours, not Linux's).
# Of the card's engines (gpu_engines.mlx: the stages toward a card that
# takes commands): every register, SMC address and field against the
# memory controller's, the system's, the bus interface's, the graphics
# block's and the SMC's headers, Linux's numbers where its files have
# them (the GART's place and size, an entry's bits, the interrupt ring,
# the waits, the golden tables in their order, the firmware files' names
# and header versions), the display's runs of tests/support/
# engine_card.mlx made again from dce_11_2_d.h, and that no register a
# step writes is the display's (the files are named at that section); of
# the host path's surface words: the five of a record as
# gmc_v8_0_mc_program writes them (the sixth not among them, none read
# first), its order (the golden words, the 160, HDP_REG_COHERENCY_FLUSH_
# CNTL, the wait, the system aperture) and M2's the same, that word written
# whatever it holds (radeon's r7xx reads HDP_DEBUG1 in place of that write:
# it is a flush) and again after a way back, the picture and the
# processor's two ways looked at before and after the clear, the words
# outside the surfaces and the host path's control written by Linux only
# as a guest or back as read (and by no step here), the index window as
# amdgpu_device_mm_access takes it, the flush as vi_flush_hdp does and the
# read cache emptied before the aperture is read as
# amdgpu_device_aper_access does (vi_invalidate_hdp).
# Of stages 3 and 4 (gpu_smc_sdma.mlx: the SMC's firmware, the engines'
# firmware through it, the copy engines): every register, field, SMC
# address, message, kind and bit of the engines' list, packet word and
# Linux's value against the SMC's, the list's, the packets' and the
# copy engines' files, the list's order and the copies', the golden
# table, and that no register those steps write is the display's. Of
# F1's AVFS levels: the table's place in the firmware's header and the
# four pieces' places in the packed SMU74_Discrete_DpmTable, the levels'
# field widths and values against polaris10_smumgr.c's tables, VRConfig,
# the boot MVDD and its scale, the copies' order, the words
# smu7_copy_bytes_to_smc makes of them (tests/500's table), and what in
# Linux's source decides that they are written: the fuse and the
# default feature mask, smu7_init, the event manager inside
# polaris10_start_smu's branch before the load, the start not behind
# the dpm switch, PerformBtc's parameter never set.
# Of stage 5 (gpu_compute.mlx, gpu_ring.mlx, gpu_clear_state.mlx: the
# graphics block, the RLC, the KIQ and compute ring 0, the ring as an
# interface): every register, field, packet and macro's shift, the golden
# tables row for row, the tiling words and the raster configuration worked
# out from gfx_v8_0.c's macros, the queue descriptor's words from
# vi_structs.h, the KIQ's queue by amdgpu_gfx_kiq_acquire's rule, Linux's
# values where its files have them, the clear state value for value, and
# that no register stage 5 writes is the display's.
# Of stages 6 and 7 (gpu_graphics.mlx, gpu_space.mlx, gpu_first_space.mlx
# and gpu_ring.mlx's frame for a program's buffer: the graphics ring, the
# programs' address spaces as an interface, V1): every register, field,
# event and Linux's value (the first submission's size, the polls, the
# context control's words, the reserved bottom, the DMA's bits, the
# address spaces handed out), gpu_map's flags against the spec, the order
# of a job's frame in amdgpu_ib_schedule and amdgpu_vm_flush and the same
# in submitIn, the entries' bits and addresses as amdgpu_vm.c,
# amdgpu_ttm.c, amdgpu_vram_mgr.c and amdgpu_gmc.c make them, the fault
# taken as gmc_v8_0_process_interrupt takes it, and that no register
# these stages write is the display's but DMIF_ADDR_CALC, written only
# where it differs. (tools/check_gpu_clear_state.py holds the graphics
# ring's first submission, as tests/506 prints it, word for word.)
# Of the programs' work (gpu_work.mlx: the native calls 80 to 85) and of
# what a program's stream may hold (gpu_stream.mlx): the packets, every
# field the kernel reads of them, each select read whole up to the next
# field vid.h names (Mesa mesa-24.0.0's src/amd/common/sid.h, put beside
# the headers, for CONTEXT_CONTROL's), the values it takes as vid.h's
# comments name them, the packets' lengths as gfx_v8_0.c and vid.h give
# them, the events, Polaris 10's raster configuration, every register and
# field its table names that Linux names too, the word that ends an address
# space's waves, the watchdog's bound as Linux's job timeout, the fragment
# as amdgpu_vm_adjust_size's default for this card, the kernel's fill
# under the copy engine's 21 bits of bytes and the driver's most, and the
# calls' numbers, flags, states and record size against the spec and
# std.gpucard.
# THE ENGINES' REGISTERS ARE GENERATED (projects/brix/registers, made by
# tools/gpu_registers_generate.py from Linux's headers and Mesa's register
# database at fixed tags, and held against them by tests/519 and 520): in
# gpu_engines.mlx, gpu_smc_sdma.mlx, gpu_compute.mlx, gpu_graphics.mlx,
# gpu_first_space.mlx, gpu_power.mlx and gpu_power_memory.mlx (stage 8:
# their registers, the SMC's messages by number and the memory clock's
# switch; the other numbers, the SMC's tables and the ROM's, are held by
# tests/543 against a second writing) and tests/support/engine_card.mlx a
# register, field
# or enum value is `const NAME: usize = module.NAME`, and a golden table's
# register is `module.NAME`. This reads those modules for the numbers and
# holds what the generator cannot: that each such constant names the
# generated one of its own name in the block Linux's header has it in, that
# a golden table names Linux's row's register in Linux's order (by its name,
# never a number), that every register those files read or write is named
# where it is used, never a number written in its place, and, as
# for every number here, where the kernel uses it (the values written,
# their orders, the display's registers never written, Linux's numbers
# that are no register). The display's files (gpu_display.mlx and the
# others above) still type their numbers and are held as they were.
#
# Prints what it held and ends with 1 when anything differs, when nothing
# could be held, or when `--only audio` could not hold the audio.
import os, re, sys

arguments = sys.argv[1:]
only = None
if len(arguments) == 3 and arguments[0] == "--only":
    only = arguments[1]
    arguments = arguments[2:]
if len(arguments) != 1 or arguments[0].startswith("--") or only not in (None, "audio"):
    sys.exit("usage: check_gpu_registers.py [--only audio] HEADERS (see the file's head)")
hdr = arguments[0]
here = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "projects", "brix", "kernel")

# The generated register modules: "module.NAME" and "module.ENUM.NAME" to
# their numbers.
generated_dir = os.path.join(here, "..", "registers")
GENERATED = {}
for module_file in sorted(os.listdir(generated_dir)):
    if not module_file.endswith(".mlx"):
        continue
    inside = None
    for line in open(os.path.join(generated_dir, module_file)):
        m = re.match(r"pub const (\w+) = struct \{", line)
        if m:
            inside = m.group(1)
            continue
        if line.startswith("}"):
            inside = None
            continue
        m = re.match(r"\s*pub const (\w+) = (0x[0-9A-F]+|\d+)\s*(//.*)?$", line)
        if m:
            GENERATED[module_file[:-4] + "." + (inside + "." if inside else "") + m.group(1)] = int(m.group(2), 0)
# Each constant that names a generated one, as (name, what it names).
ALIASES = []

def item_number(item):
    # A number written, or a generated module's.
    item = item.strip()
    if re.match(r"0x[0-9A-Fa-f]+$|\d+$", item):
        return int(item, 0)
    if item not in GENERATED:
        sys.exit("%s: no generated register of that name (projects/brix/registers)" % item)
    return GENERATED[item]

# The files "of the kernel's tree", by their paths from that tree's root
# (as the head names them).
KERNEL_TREE = {
    "drm_edid.c": "drivers/gpu/drm/drm_edid.c",
    "drm_edid.h": "include/drm/drm_edid.h",
    "pci_regs.h": "include/uapi/linux/pci_regs.h",
    "drm_dp.h": "include/drm/display/drm_dp.h",
    "drm_dp_helper.c": "drivers/gpu/drm/display/drm_dp_helper.c",
    "drm_dp_dual_mode_helper.c": "drivers/gpu/drm/display/drm_dp_dual_mode_helper.c",
    "drm_dp_dual_mode_helper.h": "include/drm/display/drm_dp_dual_mode_helper.h",
}
AMD = os.path.join("drivers", "gpu", "drm", "amd")
below = None

def where(name):
    # Where the file `name` of HEADERS is: in the directory itself; in a
    # tree, the one file of that name below it; one of the kernel's tree,
    # when HEADERS is that tree's drivers/gpu/drm/amd, at its path from
    # the tree's root. (The directory's own path for a file that is
    # nowhere: it is not there.)
    global below
    flat = os.path.join(hdr, name)
    if os.path.exists(flat):
        return flat
    if below is None:
        below = {}
        for directory, _, files in os.walk(hdr):
            for file in files:
                below.setdefault(file, []).append(os.path.join(directory, file))
    found = below.get(name, [])
    if len(found) > 1:
        sys.exit("%s is more than once below %s: %s" % (name, hdr, " ".join(sorted(found))))
    if found:
        return found[0]
    if name in KERNEL_TREE and os.path.abspath(hdr).endswith(os.sep + AMD):
        there = os.path.join(os.path.abspath(hdr)[:-len(AMD)], KERNEL_TREE[name])
        if os.path.exists(there):
            return there
    return flat

def lacking(names):
    return [name for name in names if not os.path.exists(where(name))]

def defines(path):
    out = {}
    with open(path, errors="replace") as f:
        for line in f:
            m = re.match(r"#define\s+(\w+)\s+(0x[0-9a-fA-F]+|\d+)\b", line)
            if m:
                out[m.group(1)] = int(m.group(2), 0)
    return out

def source(name):
    return open(where(name), errors="replace").read()

def one(pattern, text):
    m = re.search(pattern, text)
    return int(m.group(1), 0) if m else None

bad = 0
held = 0
# What was wrong in the groups that are done (each counts from 0).
audio_bad = 0
display_bad = 0
rom_bad = 0
wrong = 0

def hold(what, got, want):
    global bad, held
    held += 1
    if got != want:
        bad += 1
        print("WRONG %s: the code has %#x, the header %s" % (what, got, "nothing" if want is None else hex(want)))

def table(text, name):
    m = re.search(r"const %s = \[_\]usize\{([^}]*)\}" % name, text)
    return [int(x, 0) for x in m.group(1).replace(" ", "").split(",")]

# Whether a group was held at all.
some_held = False

def leave(message):
    # A group whose file is missing is passed over with a line saying so.
    # The groups after the card's audio build on one another (each uses
    # what those before it read), so those after it are passed over with
    # it. The status is that of what was held; 1 when that is nothing.
    print(message)
    print("not looked at for that: the groups after it, which build on what it reads")
    sys.exit(1 if bad or rom_bad or wrong or display_bad or audio_bad or not some_held else 0)

# ---- The card's audio (gpu_audio.mlx; edid.mlx's `audio`): the registers
# and fields by their names in the headers, the endpoints' registers by
# their ix names as dce_audio.c is built (with dce_11_0's headers, and
# dce_11_2's where it has them), Linux's values by the lines they are in.
# It stands on its own files alone (the display's two headers among them,
# and gpu_display.mlx's front ends), so it is held with or without the
# other groups: `--only audio` ends after it.
AUDIO_NEEDED = ("dce_11_2_d.h", "dce_11_2_sh_mask.h", "dce_11_0_d.h", "dce_11_0_sh_mask.h", "dce_audio.c",
                "dce_stream_encoder.c", "dce112_resource.c", "dc_types.h", "hw_shared.h", "audio_types.h",
                "drm_edid.c", "drm_edid.h")

def audio_group():
    # False: a file is missing, and nothing was held.
    missing = lacking(AUDIO_NEEDED)
    if missing:
        print("the card's audio is not held: not in %s: %s" % (hdr, " ".join(missing)))
        return False
    before_held = held
    before_bad = bad
    d = defines(where("dce_11_2_d.h"))
    sh = defines(where("dce_11_2_sh_mask.h"))
    digs = table(open(os.path.join(here, "gpu_display.mlx")).read(), "DIG")
    d0 = defines(where("dce_11_0_d.h"))
    sh0 = defines(where("dce_11_0_sh_mask.h"))
    audio_text = open(os.path.join(here, "gpu_audio.mlx")).read()
    aud = source("dce_audio.c")
    enc = source("dce_stream_encoder.c")
    types = source("dc_types.h")

    def enum_of(text, name):
        # An enum's members and their numbers, in order.
        m = re.search(r"enum %s \{(.*?)\};" % name, text, re.S)
        members = {}
        value = 0
        for item in re.sub(r"/\*.*?\*/", "", m.group(1), flags=re.S).split(","):
            item = item.strip()
            if not item:
                continue
            if "=" in item:
                item, expression = [part.strip() for part in item.split("=")]
                value = eval(expression, {}, dict(members))
            members[item] = value
            value += 1
        return members

    def bits_of(text, name):
        # A bit field struct's members, the lowest bit first.
        m = re.search(r"struct %s \{(.*?)\}" % name, text, re.S)
        return re.findall(r"\b(\w+):1;", m.group(1))

    codes = enum_of(types, "audio_format_code")
    phases = set(int(a) * int(b) for a, b in re.findall(r"audio_dto_phase\s*=\s*(\d+) \* (\d+);", aud))
    rooms = [int(x) for x in re.findall(r"samples < (\d+)\)", aud)]
    clocks = sorted(set(int(x) for x in re.findall(r"requested_pixel_clock_100Hz <= (\d+)\)", aud)))
    lines = set(int(x) for x in re.findall(r"v_active <= (\d+)\)", aud))
    AUDIO_VALUES = {
        "AUDIO_DTO_PHASE": phases.pop() if len(phases) == 1 else None,
        "DP_SEC_AUD_N_DEFAULT": one(r"#define\s+DP_SEC_AUD_N__DP_SEC_AUD_N__DEFAULT\s+(0x[0-9a-fA-F]+)", enc),
        "DP_SEC_TIMESTAMP_MODE_AUTO_CALC": one(r"#define\s+DP_SEC_TIMESTAMP__DP_SEC_TIMESTAMP_MODE__AUTO_CALC\s+(\d+)", enc),
        "AUDIO_INFO_LINE": one(r"HDMI_AUDIO_INFO_LINE,\s*VBI_LINE_0 \+ (\d+)\)", enc),
        "BLANKING_OTHER": one(r"for other hdmi features \*/\s*max_packets_per_line -= (\d+);", enc),
        "BLANKING_CONTROL": one(r"for Control Period \*/\s*max_packets_per_line -= (\d+);", enc),
        "PACKET_PIXELS": one(r"max_packets_per_line /= (\d+);", enc),
        "CHANNEL_NUMBER_L": one(r"AFMT_60958_CS_CHANNEL_NUMBER_L, (\d+)", enc),
        "CHANNEL_NUMBER_R": one(r"AFMT_60958_CS_CHANNEL_NUMBER_R, (\d+)", enc),
        "STREAM_FORMATS_AC3": one(r"AZALIA_F0_CODEC_FUNCTION_PARAMETER_STREAM_FORMATS,\s*(0x[0-9a-fA-F]+)\)", aud),
        "ENDPOINTS": one(r"polaris_10_resource_cap = \{[^}]*?\.num_audio = (\d+)", source("dce112_resource.c")),
        "ENDPOINT_STEP": d["mmAZF0ENDPOINT1_AZALIA_F0_CODEC_ENDPOINT_INDEX"] - d["mmAZF0ENDPOINT0_AZALIA_F0_CODEC_ENDPOINT_INDEX"],
        "NAME_MOST": one(r"#define\s+MAX_HW_AUDIO_INFO_DISPLAY_NAME_SIZE_IN_CHARS\s+(\d+)", source("audio_types.h")),
        "ROOM_88_2": rooms[0] if len(rooms) == 4 else None,
        "ROOM_96": rooms[1] if len(rooms) == 4 else None,
        "ROOM_176_4": rooms[2] if len(rooms) == 4 else None,
        "ROOM_192": rooms[3] if len(rooms) == 4 else None,
        "TABLE_CLOCK_LOW": clocks[0] if len(clocks) == 2 else None,
        "TABLE_CLOCK_HIGH": clocks[1] if len(clocks) == 2 else None,
        "TABLE_LINES": lines.pop() if len(lines) == 1 else None,
        "ACR_N_32": one(r"n_32khz = (\d+);", enc),
        "ACR_N_44": one(r"n_44khz = (\d+);", enc),
        "ACR_N_48": one(r"n_48khz = (\d+);", enc),
    }
    for code in ("LINEARPCM", "AC3", "1BITAUDIO", "DST", "COUNT"):
        AUDIO_VALUES["AUDIO_FORMAT_CODE_" + code] = codes.get("AUDIO_FORMAT_CODE_" + code)
    # (The same blanking and packet in dce_audio.c's count of samples.)
    hold("BLANKING_OTHER in dce_audio.c", AUDIO_VALUES["BLANKING_OTHER"], one(r"h_blank -= (\d+);\s*/\*for Control Period", aud))
    hold("BLANKING_CONTROL in dce_audio.c", AUDIO_VALUES["BLANKING_CONTROL"], one(r"/\*for Control Period \*/\s*h_blank -= (\d+);", aud))
    hold("PACKET_PIXELS in dce_audio.c", AUDIO_VALUES["PACKET_PIXELS"], one(r"samples /= (\d+);\s*samples \*= crtc_info->v_active", aud))
    audio_registers = 0
    audio_fields = 0
    audio_values = 0
    audio_constants = {}
    for m in re.finditer(r"^(?:pub )?const (\w+): usize = (0x[0-9A-Fa-f]+|\d+)\s*$", audio_text, re.M):
        name, value = m.group(1), int(m.group(2), 0)
        audio_constants[name] = value
        if name in ("WORD", "ACR_ROW"):
            continue
        if name in AUDIO_VALUES:
            audio_values += 1
            hold(name, value, AUDIO_VALUES[name])
            continue
        endpoint = name.startswith("AZALIA_F0_CODEC_PIN_CONTROL_")
        if "__" in name:
            audio_fields += 1
            if endpoint:
                hold(name + " (dce_11_0)", value, sh0.get(name + "_MASK"))
                if (name + "_MASK") in sh or "_ACP_DATA__" not in name:
                    hold(name + " (dce_11_2)", value, sh.get(name + "_MASK"))
            else:
                hold(name, value, sh.get(name + "_MASK"))
            continue
        audio_registers += 1
        if endpoint:
            hold("ix" + name + " (dce_11_0)", value, d0.get("ix" + name))
            if ("ix" + name) in d or not name.endswith("_ACP_DATA"):
                hold("ix" + name + " (dce_11_2)", value, d.get("ix" + name))
        elif value < 0x100:
            # In a front end's block.
            pre = "DIG" if ("mmDIG0_" + name) in d else "DP"
            for n in range(len(digs)):
                hold("%s%d_%s" % (pre, n, name), digs[n] + value, d.get("mm%s%d_%s" % (pre, n, name)))
        else:
            hold(name, value, d.get("mm" + name))
            if name.startswith("AZALIA_F0_CODEC_ENDPOINT_"):
                for e in range(audio_constants.get("ENDPOINTS", 0)):
                    hold("AZF0ENDPOINT%d_%s" % (e, name), value + audio_constants.get("ENDPOINT_STEP", 0) * e, d.get("mmAZF0ENDPOINT%d_%s" % (e, name)))
    hold("gpu_audio.mlx's Linux values not there", len(set(AUDIO_VALUES) - set(audio_constants)), 0)
    # The registers reached by a count from the first: the fourteen
    # descriptors, the name's five words and its eighteen characters, four a
    # word from the lowest eight bits.
    for n in range(14):
        hold("AUDIO_DESCRIPTOR%d" % n, audio_constants.get("AZALIA_F0_CODEC_PIN_CONTROL_AUDIO_DESCRIPTOR0", 0) + n, d0.get("ixAZALIA_F0_CODEC_PIN_CONTROL_AUDIO_DESCRIPTOR%d" % n))
    for n in range(18):
        word = "AZALIA_F0_CODEC_PIN_CONTROL_SINK_INFO%d" % (4 + n // 4)
        hold(word, audio_constants.get("AZALIA_F0_CODEC_PIN_CONTROL_SINK_INFO4", 0) + n // 4, d0.get("ix" + word))
        hold("%s__DESCRIPTION%d" % (word, n), 0xFF << (8 * (n % 4)), sh0.get("%s__DESCRIPTION%d_MASK" % (word, n)))
    # N and CTS by the clock.
    rows = re.search(r"audio_clock_info_table\[16\] = \{(.*?)\};", enc, re.S)
    linux_acr = [int(x) for x in re.findall(r"\d+", rows.group(1))]
    ours_acr = table(audio_text, "ACR_TABLE")
    hold("ACR_TABLE's length", len(ours_acr), len(linux_acr))
    hold("ACR_ROW", audio_constants.get("ACR_ROW"), len(linux_acr) // 16)
    for n in range(min(len(ours_acr), len(linux_acr))):
        hold("ACR_TABLE[%d]" % n, ours_acr[n], linux_acr[n])
    # The rates' bits, the speakers' and the channels' (gpu_audio.mlx's
    # `channelsFor` and edid.mlx take them in this order from bit 0).
    rates = [int(float(x.replace("_", ".")) * 1000) for x in re.findall(r"RATE_(\d+(?:_\d)?):1;", types)]
    ours_rates = table(audio_text, "RATES")
    hold("RATES' length", len(ours_rates), len(rates))
    for n in range(min(len(ours_rates), len(rates))):
        hold("RATES[%d]" % n, ours_rates[n], rates[n])
    hold("the speakers' bits in the order taken", int(bits_of(types, "audio_speaker_flags") == ["FL_FR", "LFE", "FC", "RL_RR", "RC", "FLC_FRC", "RLC_RRC", "SUPPORT_AI"]), 1)
    hold("the channels' bits in the order taken", int(bits_of(source("hw_shared.h"), "audio_cea_channels_bits") == ["FL", "FR", "LFE", "FC", "RL_RC", "RR", "RC_RLC_FLC", "RRC_FRC"]), 1)
    # edid.mlx's audio blocks.
    edid_text = open(os.path.join(here, "edid.mlx")).read()
    edid_values = {
        "SPEAKERS_DEFAULT": one(r"#define\s+DEFAULT_SPEAKER_LOCATION\s+(\d+)", types),
        "CTA_DB_AUDIO": one(r"#define\s+CTA_DB_AUDIO\s+(\d+)", source("drm_edid.c")),
        "CTA_DB_SPEAKER": one(r"#define\s+CTA_DB_SPEAKER\s+(\d+)", source("drm_edid.c")),
        "EDID_DETAIL_MONITOR_NAME": one(r"#define\s+EDID_DETAIL_MONITOR_NAME\s+(0x[0-9a-fA-F]+)", source("drm_edid.h")),
    }
    for name in sorted(edid_values):
        m = re.search(r"^(?:pub )?const %s: usize = (0x[0-9A-Fa-f]+|\d+)\s*$" % name, edid_text, re.M)
        hold("edid.mlx's " + name, int(m.group(1), 0) if m else None, edid_values[name])
    print("the card's audio: %d register, %d field and %d value constants of gpu_audio.mlx read; %d numbers of it and of edid.mlx's audio held against Linux's headers and files, %d wrong" % (audio_registers, audio_fields, audio_values, held - before_held, bad - before_bad))
    return True

audio_is_held = audio_group()
some_held = audio_is_held
audio_bad = bad
if only == "audio":
    sys.exit(1 if audio_bad or not audio_is_held else 0)
bad = 0
held = 0
display_needed = ("dce_11_2_d.h", "dce_11_2_sh_mask.h", "gmc_8_1_d.h", "vid.h")
display_missing = lacking(display_needed)
if display_missing:
    leave("the display's registers are not held: not in %s: %s" % (hdr, " ".join(display_missing)))
d = defines(where("dce_11_2_d.h"))
sh = defines(where("dce_11_2_sh_mask.h"))
gmc = defines(where("gmc_8_1_d.h"))
vid = open(where("vid.h")).read()

# Constants that are no registers: counts, an encoder's modes, waits, the
# placing of a surface, Linux's values.
NOT_REGISTERS = {"CONTROLLERS", "BACK_ENDS", "FRONT_ENDS", "MODE_DISPLAYPORT", "MODE_LVDS", "MODE_DVI", "MODE_HDMI",
    "MODE_DISPLAYPORT_MST", "FIRST_FRAME", "COUNTED", "FRAMES", "PLACED", "ROW", "MAX_WATERMARK", "VID_N", "TAKEN",
    "STREAM_GONE", "ENCODER_PRIMED", "STEPS", "SIGNAL_GONE", "BLOCKS", "NO_BLOCK", "TIMING_WORDS",
    "NO_CONNECTOR", "STILL",
    # (A move's pixel on a DisplayPort link: three colours of eight bits,
    # the depth the stream is told.)
    "MOVE_BITS"}

# What a TMDS output's mode set has from other files than the display's
# two headers: registers by their mm names, fields by their _MASK names,
# and plain values (the name in the code: what Linux's file gives).
tmds_needed = ("bif_5_0_d.h", "dce112_resource.c", "signal_types.h", "dce_stream_encoder.c", "dce_link_encoder.c",
               "clk_mgr_internal.h", "dce_clk_mgr.c", "atombios.h")
tmds_missing = lacking(tmds_needed)
if tmds_missing:
    leave("a TMDS output's mode set is not held: not in %s: %s" % (hdr, " ".join(tmds_missing)))

elsewhere = dict(defines(where("bif_5_0_d.h")))
elsewhere.update(defines(where("dce112_resource.c")))
scratch_bits = {}
for m in re.finditer(r"#define\s+(ATOM_S\d_\w+)\s+(0x[0-9a-fA-F]+)L?\b", source("atombios.h")):
    scratch_bits.setdefault(m.group(1), int(m.group(2), 0))
LINUX_VALUES = dict(scratch_bits)
LINUX_VALUES.update(defines(where("signal_types.h")))
for m in re.finditer(r"^\s*(DENTIST_\w+)\s*=\s*(0x[0-9a-fA-F]+|\d+)", source("clk_mgr_internal.h"), re.M):
    LINUX_VALUES[m.group(1)] = int(m.group(2), 0)
LINUX_VALUES["HDMI_SCRAMBLED"] = one(r"#define\s+HDMI_CLOCK_CHANNEL_RATE_MORE_340M\s+(\d+)", source("dce_stream_encoder.c"))
LINUX_VALUES["HDMI_FAST"] = one(r"HDMI_6GB_EN[^;]*?adjusted_pix_clk_khz >= (\d+)", source("dce_link_encoder.c"))
LINUX_VALUES["DP_COMPONENT_PIXEL_DEPTH_8BPC"] = one(r"DP_COMPONENT_PIXEL_DEPTH_8BPC\s*=\s*(0x[0-9a-fA-F]+|\d+)", source("stream_encoder.h"))
LINUX_VALUES["GENERATOR_DEFAULT"] = one(r"dentist_vco_freq_khz == 0\)\s*clk_mgr_dce->base\.dentist_vco_freq_khz = (\d+);", source("dce_clk_mgr.c"))

display = open(os.path.join(here, "gpu_display.mlx")).read()
offsets = table(display, "OFFSETS")
digs = table(display, "DIG")
for n in range(6):
    m = re.search(r"#define\s+CRTC%d_REGISTER_OFFSET\s+\(([^)]*)\)" % n, vid)
    hold("CRTC%d_REGISTER_OFFSET" % n, offsets[n], eval(m.group(1)))
for n in range(7):
    m = re.search(r"#define\s+DIG%d_REGISTER_OFFSET\s+\(([^)]*)\)" % n, vid)
    hold("DIG%d_REGISTER_OFFSET" % n, digs[n] - 0x4A00, eval(m.group(1)))
    hold("DIG%d_DIG_FE_CNTL" % n, digs[n], d.get("mmDIG%d_DIG_FE_CNTL" % n))
vga = table(display, "VGA_CONTROL")
for n in range(6):
    hold("D%dVGA_CONTROL" % (n + 1), vga[n], d.get("mmD%dVGA_CONTROL" % (n + 1)))

def instances(name, first):
    # The per-instance registers named ..._NAME whose instance 0 is at
    # `first`: (prefix, how many).
    for key, value in d.items():
        m = re.match(r"mm([A-Z_]+?)0_" + re.escape(name) + "$", key)
        if m and value == first:
            return m.group(1)
    return None

registers = 0
fields = 0
for path in ("gpu_display.mlx", "gpu_mode.mlx"):
    text = open(os.path.join(here, path)).read()
    for m in re.finditer(r"^(?:pub )?const (\w+): usize = (0x[0-9A-Fa-f]+|\d+)\s*$", text, re.M):
        name, value = m.group(1), int(m.group(2), 0)
        if name in NOT_REGISTERS:
            continue
        if name in LINUX_VALUES or name.startswith(("ATOM_S", "DENTIST_DIVIDER", "DENTIST_BASE", "DENTIST_MAX")):
            hold(name, value, LINUX_VALUES.get(name))
            continue
        if "__" in name:
            fields += 1
            hold(name, value, sh.get(name + "_MASK", elsewhere.get(name + "_MASK")))
            # A field of one of several words alike is at the same bits
            # in each: the PHYs' PLLs' (A to F), the controllers' clock
            # words (0 to 5).
            if name.startswith("PHYPLLA_"):
                for letter in "BCDEF":
                    hold(name.replace("PHYPLLA", "PHYPLL" + letter), value, sh.get(name.replace("PHYPLLA", "PHYPLL" + letter) + "_MASK"))
            if re.match(r"CRTC0_(PIXEL_RATE|PHYPLL_PIXEL_RATE)_CNTL__", name):
                for n in range(1, 6):
                    other = name.replace("CRTC0", "CRTC%d" % n).replace("DTO0", "DTO%d" % n)
                    hold(other, value, sh.get(other + "_MASK"))
            continue
        registers += 1
        if name == "MC_VM_FB_LOCATION":
            hold(name, value, gmc.get("mm" + name))
        elif name in ("CC_DC_HDMI_STRAPS", "BIOS_SCRATCH_2", "BIOS_SCRATCH_6"):
            hold(name, value, elsewhere.get("mm" + name))
        elif re.match(r"(CRTC0_|DP_DTO0_|PIPE0_)", name):
            # One register for each controller, not at the offsets: a
            # step of 4 (the clock words) or of 1 (the buffers).
            hold(name, value, d.get("mm" + name))
            step = 1 if name.startswith("PIPE0_") else 4
            for n in range(6):
                hold(name.replace("0_", "%d_" % n, 1), value + step * n, d.get("mm" + name.replace("0_", "%d_" % n, 1)))
        elif value < 0x100:
            # In an encoder's block.
            pre = "DIG" if ("mmDIG0_" + name) in d else "DP"
            for n in range(7):
                hold("%s%d_%s" % (pre, n, name), digs[n] + value, d.get("mm%s%d_%s" % (pre, n, name)))
        else:
            hold(name, value, d.get("mm" + name))
            pre = instances(name, value)
            if pre is not None:
                for n in range(6):
                    hold("%s%d_%s" % (pre, n, name), value + offsets[n], d.get("mm%s%d_%s" % (pre, n, name)))
            elif value >= 0x1A00 and value < 0x1C00:
                bad += 1
                print("WRONG %s: no register of each controller by that name" % name)

# The words that are one for each PHY's PLL, and for each hot plug line.
mode_text = open(os.path.join(here, "gpu_mode.mlx")).read()
for n, number in enumerate(table(mode_text, "PHYPLL_PIXCLK_RESYNC_CNTL")):
    hold("PHYPLL%s_PIXCLK_RESYNC_CNTL" % "ABCDEF"[n], number, d.get("mmPHYPLL%s_PIXCLK_RESYNC_CNTL" % "ABCDEF"[n]))
for n, number in enumerate(table(mode_text, "DC_HPD_INT_STATUS")):
    hold("HPD%d_DC_HPD_INT_STATUS" % n, number, d.get("mmHPD%d_DC_HPD_INT_STATUS" % n))
hold("the PHYs' PLLs' words", len(table(mode_text, "PHYPLL_PIXCLK_RESYNC_CNTL")), 6)
hold("the hot plug lines' words", len(table(mode_text, "DC_HPD_INT_STATUS")), 6)
# A move's PLL words (DC_COMBOPHYPLLREGS0_ to 5_) and symbol clock words
# (SYMCLKA_ to F_), by the back end's number.
for word in ("PLL_WRAP_CNTRL", "FREQ_CTRL0", "FREQ_CTRL3"):
    numbers = table(mode_text, "DC_COMBOPHYPLLREGS_" + word)
    hold("the PLLs' %s words" % word, len(numbers), 6)
    for n, number in enumerate(numbers):
        hold("DC_COMBOPHYPLLREGS%d_%s" % (n, word), number, d.get("mmDC_COMBOPHYPLLREGS%d_%s" % (n, word)))
symbols = table(mode_text, "SYMCLK_CLOCK_ENABLE")
hold("the symbol clocks' words", len(symbols), 6)
for n, number in enumerate(symbols):
    hold("SYMCLK%s_CLOCK_ENABLE" % "ABCDEF"[n], number, d.get("mmSYMCLK%s_CLOCK_ENABLE" % "ABCDEF"[n]))

# Every number of the raw dump's runs is a register, in each controller's
# block.
byval = {}
for k, v in d.items():
    if k.startswith("mm"):
        byval.setdefault(v, []).append(k)
for runs in ("SURFACE_RUNS", "SCALER_RUNS", "TIMING_RUNS"):
    numbers = table(display, runs)
    for k in range(0, len(numbers), 2):
        for number in range(numbers[k], numbers[k + 1] + 1):
            for n in range(6):
                held += 1
                if not byval.get(number + offsets[n]):
                    bad += 1
                    print("WRONG run number %#x at controller %d: no register" % (number, n))

# The fields gpu_display.mlx decodes with numbers in place: (register,
# field, mask before the shift, shift).
IN_PLACE = [
 ("CRTC_CONTROL", "CRTC_MASTER_EN", 0x1, 0),
 ("CRTC_H_TOTAL", "CRTC_H_TOTAL", 0x3FFF, 0),
 ("CRTC_V_TOTAL", "CRTC_V_TOTAL", 0x3FFF, 0),
 ("CRTC_H_BLANK_START_END", "CRTC_H_BLANK_START", 0x3FFF, 0),
 ("CRTC_H_BLANK_START_END", "CRTC_H_BLANK_END", 0x3FFF, 16),
 ("CRTC_V_BLANK_START_END", "CRTC_V_BLANK_START", 0x3FFF, 0),
 ("CRTC_V_BLANK_START_END", "CRTC_V_BLANK_END", 0x3FFF, 16),
 ("CRTC_H_SYNC_A", "CRTC_H_SYNC_A_START", 0x3FFF, 0),
 ("CRTC_H_SYNC_A", "CRTC_H_SYNC_A_END", 0x3FFF, 16),
 ("CRTC_V_SYNC_A", "CRTC_V_SYNC_A_START", 0x3FFF, 0),
 ("CRTC_V_SYNC_A", "CRTC_V_SYNC_A_END", 0x3FFF, 16),
 ("CRTC_H_SYNC_A_CNTL", "CRTC_H_SYNC_A_POL", 0x1, 0),
 ("CRTC_V_SYNC_A_CNTL", "CRTC_V_SYNC_A_POL", 0x1, 0),
 ("CRTC_BLANK_CONTROL", "CRTC_BLANK_DATA_EN", 0x1, 8),
 ("CRTC_INTERLACE_CONTROL", "CRTC_INTERLACE_ENABLE", 0x1, 0),
 ("CRTC_STATUS_FRAME_COUNT", "CRTC_FRAME_COUNT", 0xFFFFFF, 0),
 ("GRPH_ENABLE", "GRPH_ENABLE", 0x1, 0),
 ("GRPH_CONTROL", "GRPH_DEPTH", 0x3, 0),
 ("GRPH_CONTROL", "GRPH_FORMAT", 0x7, 8),
 ("GRPH_CONTROL", "GRPH_ARRAY_MODE", 0xF, 20),
 ("GRPH_PRIMARY_SURFACE_ADDRESS", "GRPH_PRIMARY_SURFACE_ADDRESS", 0xFFFFFF, 8),
 ("GRPH_PRIMARY_SURFACE_ADDRESS_HIGH", "GRPH_PRIMARY_SURFACE_ADDRESS_HIGH", 0xFF, 0),
 ("GRPH_PITCH", "GRPH_PITCH", 0x7FFF, 0),
 ("GRPH_X_START", "GRPH_X_START", 0x3FFF, 0),
 ("GRPH_Y_START", "GRPH_Y_START", 0x3FFF, 0),
 ("GRPH_X_END", "GRPH_X_END", 0x7FFF, 0),
 ("GRPH_Y_END", "GRPH_Y_END", 0x7FFF, 0),
 ("VIEWPORT_START", "VIEWPORT_X_START", 0x3FFF, 16),
 ("VIEWPORT_START", "VIEWPORT_Y_START", 0x3FFF, 0),
 ("VIEWPORT_SIZE", "VIEWPORT_WIDTH", 0x3FFF, 16),
 ("VIEWPORT_SIZE", "VIEWPORT_HEIGHT", 0x3FFF, 0),
 ("SCL_MODE", "SCL_MODE", 0x3, 0),
 ("SCL_MODE", "SCL_PSCL_EN", 0x1, 4),
 ("SCL_BYPASS_CONTROL", "SCL_BYPASS_MODE", 0x3, 0),
 ("SCL_TAP_CONTROL", "SCL_V_NUM_OF_TAPS", 0x7, 0),
 ("SCL_TAP_CONTROL", "SCL_H_NUM_OF_TAPS", 0xF, 8),
 ("SCL_HORZ_FILTER_SCALE_RATIO", "SCL_H_SCALE_RATIO", 0x3FFFFFF, 0),
 ("SCL_VERT_FILTER_SCALE_RATIO", "SCL_V_SCALE_RATIO", 0x3FFFFFF, 0),
 ("EXT_OVERSCAN_LEFT_RIGHT", "EXT_OVERSCAN_LEFT", 0x1FFF, 16),
 ("EXT_OVERSCAN_LEFT_RIGHT", "EXT_OVERSCAN_RIGHT", 0x1FFF, 0),
 ("EXT_OVERSCAN_TOP_BOTTOM", "EXT_OVERSCAN_TOP", 0x1FFF, 16),
 ("EXT_OVERSCAN_TOP_BOTTOM", "EXT_OVERSCAN_BOTTOM", 0x1FFF, 0),
 ("LB_MEMORY_CTRL", "LB_MEMORY_CONFIG", 0x3, 20),
 ("LB_MEMORY_CTRL", "LB_MEMORY_SIZE", 0x1FFF, 0),
 ("PIPE0_DMIF_BUFFER_CONTROL", "DMIF_BUFFERS_ALLOCATED", 0x7, 0),
 ("CRTC0_PIXEL_RATE_CNTL", "DP_DTO0_ENABLE", 0x1, 4),
 ("DIG_BE_EN_CNTL", "DIG_ENABLE", 0x1, 0),
 ("DIG_BE_CNTL", "DIG_FE_SOURCE_SELECT", 0x7F, 8),
 ("DIG_BE_CNTL", "DIG_MODE", 0x7, 16),
 ("DIG_FE_CNTL", "DIG_SOURCE_SELECT", 0x7, 0),
 ("DP_CONFIG", "DP_UDI_LANES", 0x3, 0),
 ("DP_LINK_CNTL", "DP_LINK_TRAINING_COMPLETE", 0x1, 4),
 ("DP_VID_STREAM_CNTL", "DP_VID_STREAM_ENABLE", 0x1, 0),
 # gpu_mode.mlx's shifts written in place.
 ("DPG_WATERMARK_MASK_CONTROL", "URGENCY_WATERMARK_MASK", 0x7, 8),
 ("DPG_PIPE_URGENCY_CONTROL", "URGENCY_HIGH_WATERMARK", 0xFFFF, 16),
 ("DP_VID_STREAM_CNTL", "DP_VID_STREAM_DIS_DEFER", 0x3, 8),
 ("DP_PIXEL_FORMAT", "DP_COMPONENT_DEPTH", 0x7, 24),
 ("CRTC_START_LINE_CONTROL", "CRTC_ADVANCED_START_LINE_POSITION", 0xFF, 12),
 ("CRTC_CONTROL", "CRTC_HBLANK_EARLY_CONTROL", 0x7, 20),
 ("CRTC0_PIXEL_RATE_CNTL", "DP_DTO0_ENABLE", 0x1, 4),
 ("VIEWPORT_SIZE", "VIEWPORT_WIDTH", 0x3FFF, 16),
]
wrong = 0
for register, field, mask, shift in IN_PLACE:
    mk = "%s__%s_MASK" % (register, field)
    sk = "%s__%s__SHIFT" % (register, field)
    if mk not in sh or sk not in sh:
        wrong += 1
        print("FIELD not in the header: %s" % mk)
    elif sh[mk] != (mask << shift) or sh[sk] != shift:
        wrong += 1
        print("FIELD differs %s: the header has mask %#x shift %d, the code mask %#x shift %d" % (mk, sh[mk], sh[sk], mask << shift, shift))

print("%d register constants and %d field constants read; %d numbers held against the headers, %d wrong; %d fields decoded in place held, %d differ" % (registers, fields, held, bad, len(IN_PLACE), wrong))
display_bad = bad
some_held = True
bad = 0
held = 0

# ---- The video BIOS reading and the table interpreter.
needed = ("smu_7_1_1_d.h", "atom.h", "atom.c", "atombios.h", "atomfirmware.h", "ObjectID.h", "pci_regs.h")
missing = lacking(needed)
if missing:
    leave("the video BIOS code is not held: not in %s: %s" % (hdr, " ".join(missing)))

def text_of(name):
    return open(where(name), errors="replace").read()

atom_h = defines(where("atom.h"))
atom_c = text_of("atom.c")
bios_h = text_of("atombios.h")
bios_defines = {}
for m in re.finditer(r"#define\s+(\w+)\s+(0x[0-9a-fA-F]+|\d+)L?\b", bios_h):
    bios_defines.setdefault(m.group(1), int(m.group(2), 0))
objects = defines(where("ObjectID.h"))
smu = defines(where("smu_7_1_1_d.h"))
pci = {}
for m in re.finditer(r"#define\s+(\w+)\s+\(?(~?)(0x[0-9a-fA-F]+|\d+)U?\)?", text_of("pci_regs.h")):
    pci.setdefault(m.group(1), (~int(m.group(3), 0) & 0xFFFFFFFF) if m.group(2) else int(m.group(3), 0))
image = {}
for m in re.finditer(r"^\s*(\w+)\s*=\s*(0x[0-9a-fA-F]+|\d+),", text_of("atomfirmware.h"), re.M):
    image.setdefault(m.group(1), int(m.group(2), 0))
for m in re.finditer(r"#define\s+(BIOS_STRING_LENGTH)\s+(\d+)", text_of("atomfirmware.h")):
    image[m.group(1)] = int(m.group(2))

def constants(text):
    # (name, value, the struct it stands in) of each number.
    out = []
    inside = None
    for line in text.split("\n"):
        m = re.match(r"pub const (\w+) = struct \{", line)
        if m:
            inside = m.group(1)
        elif line.startswith("}"):
            inside = None
        m = re.match(r"\s*(?:pub )?const (\w+): usize = (0x[0-9A-Fa-f]+|\d+)\b", line)
        if m:
            out.append((m.group(1), int(m.group(2), 0), inside))
        m = re.match(r"\s*(?:pub )?const (\w+): usize = (\w+\.(?:\w+\.)?\w+)\s*$", line)
        if m and m.group(2).split(".")[0] in set(k.split(".")[0] for k in GENERATED):
            out.append((m.group(1), item_number(m.group(2)), inside))
            ALIASES.append((m.group(1), m.group(2)))
    return out

def items(text, name):
    # A table's items: numbers written and generated registers.
    body = re.search(r"pub const %s = \[_\]usize\{([^}]*)\}" % name, text).group(1)
    return [x.strip() for x in body.replace("\n", " ").split(",") if x.strip()]

def named_as(item, row, what):
    # A golden table's register named as Linux's row names it, never a
    # number written in its place.
    named = not re.match(r"0x|\d", item)
    hold("%s names %s as Linux's row does" % (what, item), int(named and row.startswith("mm") and item.split(".")[-1] == row[2:]), 1)

# The packed structures of atombios.h: a field's offset, a structure's
# size.
bios_plain = re.sub(r"//[^\n]*", "", bios_h)
SIZES = {"UCHAR": 1, "USHORT": 2, "ULONG": 4, "ATOM_FIRMWARE_CAPABILITY_ACCESS": 2, "PRODUCT_BRANDING": 1, "ATOM_I2C_ID_CONFIG": 1,
         "ATOM_MODE_MISC_INFO_ACCESS": 2, "ATOM_I2C_ID_CONFIG_ACCESS": 1}

def body_of(name):
    # The text between the braces of `typedef struct ... { ... } name;`
    # (the braces of unions inside it counted).
    m = re.search(r"\}\s*%s\s*;" % name, bios_plain)
    if not m:
        return None
    depth, at = 0, m.start()
    while True:
        if bios_plain[at] == "}":
            depth += 1
        elif bios_plain[at] == "{":
            depth -= 1
            if depth == 0:
                break
        at -= 1
    if not re.search(r"typedef\s+struct\s*\w*\s*$", bios_plain[:at]):
        return None
    return bios_plain[at + 1:m.start()]

def members(text, at):
    # The fields of a structure's text from offset `at` on: (field,
    # offset, kind), and the offset behind them. The members of a union
    # without a name all lie where the union begins, which is as long as
    # its longest.
    fields = []
    while True:
        u = re.search(r"\bunion\s*\{", text)
        f = re.search(r"(\w+)\s+(\w+)\s*(?:\[\s*(\w*)\s*\])?\s*;", text)
        if u and (not f or u.start() < f.start()):
            depth, end = 1, u.end()
            while depth:
                depth += {"{": 1, "}": -1}.get(text[end], 0)
                end += 1
            longest = at
            for statement in text[u.end():end - 1].split(";"):
                inner, behind = members(statement + ";", at)
                fields += inner
                longest = max(longest, behind)
            at = longest
            text = text[end:].lstrip().lstrip(";")
            continue
        if not f:
            return fields, at
        kind, field, count = f.group(1), f.group(2), f.group(3)
        size = SIZES.get(kind)
        if size is None:
            size = layout(kind)[1]
        if count is not None:
            # (A count that is an expression of the header: the fields
            # before the array are placed all the same.)
            size *= 0 if count == "" else (int(count) if count.isdigit() else bios_defines.get(count, 1))
        fields.append((field, at, kind))
        at += size
        text = text[f.end():]

def layout(name):
    text = body_of(name)
    if text is None:
        return None
    return members(text, 0)

def offset_of(name, field):
    got = layout(name)
    if got is None:
        return None
    for one, at, kind in got[0]:
        if one == field:
            return at
    for one, at, kind in got[0]:
        if kind not in SIZES:
            inner = offset_of(kind, field)
            if inner is not None:
                return at + inner
    return None

def list_index(struct, field):
    got = layout(struct)
    for n, (one, at, kind) in enumerate(got[0]):
        if one == field:
            return n
    return None

# gpu_rom.mlx: numbers of its own (a ROM's most bytes, "none", how many
# connectors are kept, amdgpu_atombios_allocate_fb_scratch's 20 KiB).
OWN = {"ROOM", "NONE", "CONNECTORS", "DEFAULT_SCRATCH", "DDC_LINES", "DDC_LINE_STEP"}
rom_text = open(os.path.join(here, "gpu_rom.mlx")).read()
# The hot plug pins' register and the six lines' bits in it.
for n, shift in enumerate(table(rom_text, "HPD_PIN_SHIFTS")):
    hold("DC_GPIO_HPD%d_A's bit" % (n + 1), shift, sh.get("DC_GPIO_HPD_A__DC_GPIO_HPD%d_A__SHIFT" % (n + 1)))
hold("the hot plug pins", len(table(rom_text, "HPD_PIN_SHIFTS")), 6)
for name, value, inside in constants(rom_text):
    if name in OWN:
        continue
    if name == "DC_GPIO_HPD_A":
        hold(name, value, d.get("mm" + name))
    elif name == "DC_GPIO_DDC1_A":
        # The six DDC lines' clock pins' words, a step apart.
        step = dict((n, v) for n, v, i in constants(rom_text))["DDC_LINE_STEP"]
        for k in range(6):
            hold("DC_GPIO_DDC%d_A" % (k + 1), value + step * k, d.get("mmDC_GPIO_DDC%d_A" % (k + 1)))
    elif inside == "Command":
        hold("Command." + name, value, list_index("ATOM_MASTER_LIST_OF_COMMAND_TABLES", name))
    elif inside == "Data":
        hold("Data." + name, value, list_index("ATOM_MASTER_LIST_OF_DATA_TABLES", name))
    elif "__" in name:
        struct, field = name.split("__")
        hold(name, value, layout(struct)[1] if field == "size" else offset_of(struct, field))
    elif name.startswith("PCI_"):
        hold(name, value, pci.get(name))
    elif name.startswith("SMC_IND_"):
        hold(name, value, smu.get("mm" + name))
    elif name in ("ROM_INDEX", "ROM_DATA"):
        hold(name, value, smu.get("ix" + name))
    elif name.startswith("OFFSET_TO_") or name == "BIOS_STRING_LENGTH":
        hold(name, value, image.get(name))
    elif name == "STRLEN_LONG":
        hold(name, value, atom_h.get(name))
    elif name in objects:
        hold(name, value, objects[name])
    else:
        hold(name, value, bios_defines.get(name))

# gpu_blocks.mlx: the parameter structures' offsets and sizes, and the
# values named as atombios.h names them (its own numbers: the longest
# block's words and a TMDS link's lanes).
blocks_text = open(os.path.join(here, "gpu_blocks.mlx")).read()
blocks_held = held
for name, value, inside in constants(blocks_text):
    if name in ("WORDS", "LANES"):
        continue
    if name == "LINK_RATE_REF_FREQ_IN_KHZ":
        hold(name, value, one(r"LINK_RATE_REF_FREQ_IN_KHZ\s*=\s*(\d+)", source("link_service_types.h")))
        continue
    if "__" in name:
        struct, field = name.split("__")
        got = layout(struct)
        hold(name, value, None if got is None else (got[1] if field == "size" else offset_of(struct, field)))
    else:
        hold(name, value, bios_defines.get(name))
blocks_held = held - blocks_held
# (Each block's structure is as long as its bytes are laid out: nothing
# of a structure is behind what the code fills.)
for struct in sorted(set(name.split("__")[0] for name, value, inside in constants(blocks_text) if "__" in name)):
    got = layout(struct)
    filled = [value for name, value, inside in constants(blocks_text) if name.startswith(struct + "__") and not name.endswith("__size")]
    hold(struct + "'s fields lie inside it", int(got is not None and max(filled) < got[1]), 1)

# atom.mlx: atom.h's numbers and marks.
atom_text = open(os.path.join(here, "atom.mlx")).read()
ops = {}
for name, value, inside in constants(atom_text):
    if name.startswith("ATOM_"):
        hold(name, value, atom_h.get(name))
    elif name.startswith("OP_"):
        ops[name] = value
for name in ("ATOM_ATI_MAGIC", "ATOM_ROM_MAGIC"):
    ours = re.search(r'pub const %s = "([^"]*)"' % name, atom_text)
    theirs = re.search(r'#define\s+%s\s+"([^"]*)"' % name, text_of("atom.h"))
    held += 1
    if not ours or not theirs or ours.group(1) != theirs.group(1):
        bad += 1
        print("WRONG %s: not atom.h's text" % name)

# The opcodes: atom.c's opcode_table, entry by entry (function,
# argument).
body = atom_c[atom_c.index("opcode_table[ATOM_OP_CNT] = {"):]
body = body[:body.index("};")]
entries = re.findall(r"(NULL|atom_op_\w+)\s*,\s*(\w+)\s*\}", body)
hold("the opcode table's length", len(entries), atom_h.get("ATOM_OP_CNT"))
cond = dict((m.group(1), int(m.group(2))) for m in re.finditer(r"#define\s+(ATOM_COND_\w+)\s+(\d+)", atom_c))
SIX_ARGS = ["ATOM_ARG_REG", "ATOM_ARG_PS", "ATOM_ARG_WS", "ATOM_ARG_FB", "ATOM_ARG_PLL", "ATOM_ARG_MC"]
RUNS = {"SETPORT": ["ATOM_PORT_ATI", "ATOM_PORT_PCI", "ATOM_PORT_SYSIO"], "DELAY": ["ATOM_UNIT_MILLISEC", "ATOM_UNIT_MICROSEC"],
        "MUL32": ["ATOM_ARG_PS", "ATOM_ARG_WS"], "DIV32": ["ATOM_ARG_PS", "ATOM_ARG_WS"]}
destination = table(atom_text, "DESTINATION")
jumps = table(atom_text, "JUMP_CONDITION")
for name, first in sorted(ops.items(), key=lambda item: item[1]):
    function = "atom_op_" + name[3:].lower()
    count = sum(1 for entry in entries if entry[0] == function)
    held += 1
    if first >= len(entries) or entries[first][0] != function or entries[first - 1][0] == function:
        bad += 1
        print("WRONG %s: atom.c's opcode_table does not begin %s at %d" % (name, function, first))
        continue
    arguments = [entry[1] for entry in entries[first:first + count]]
    if count == 6:
        hold(name + "'s destinations", int(arguments == SIX_ARGS and destination == [atom_h[a] for a in SIX_ARGS]), 1)
    elif name == "OP_JUMP":
        hold("the jumps' conditions", int(jumps == [cond[a] for a in arguments]), 1)
    elif name[3:] in RUNS:
        hold(name + "'s run", int(arguments == RUNS[name[3:]]), 1)
    else:
        hold(name + " alone", count, 1)
hold("opcodes named", sum(sum(1 for entry in entries if entry[0] == "atom_op_" + name[3:].lower()) for name in ops), len(entries) - 1)

# The tables of parts.
def c_table(name):
    m = re.search(r"%s(?:\[\d*\])+\s*=\s*\{(.*?)\};" % name, atom_c, re.S)
    return [int(x, 0) for x in re.findall(r"0x[0-9A-Fa-f]+|\d+", re.sub(r"/\*.*?\*/", "", m.group(1), flags=re.S))]

for ours, theirs in (("PART_MASK", "atom_arg_mask"), ("PART_SHIFT", "atom_arg_shift"), ("DST_TO_SRC", "atom_dst_to_src"), ("DEF_DST", "atom_def_dst")):
    hold(ours, int(table(atom_text, ours) == c_table(theirs)), 1)
lengths = c_table("atom_iio_len")
steps = dict((atom_h[name], name) for name in atom_h if name.startswith("ATOM_IIO_"))
m = re.search(r"fn programStep\(step: usize\) -> usize \{(.*?)\n\}", atom_text, re.S)
def step_length(step):
    for line in m.group(1).split("\n"):
        f = re.match(r"\s*if (.*) \{ return (\d) \}", line)
        if not f:
            continue
        for clause in f.group(1).split("||"):
            g = re.match(r"\s*step (==|<=) (ATOM_IIO_\w+)\s*", clause)
            if (g.group(1) == "==" and atom_h[g.group(2)] == step) or (g.group(1) == "<=" and step <= atom_h[g.group(2)]):
                return int(f.group(2))
    return 0
hold("the indirect programs' step lengths", int([step_length(k) for k in range(len(lengths))] == lengths), 1)

print("video BIOS and tables: %d numbers of gpu_rom.mlx, gpu_blocks.mlx (%d of them) and atom.mlx held against Linux's files, %d wrong" % (held, blocks_held, bad))
rom_bad = bad
bad = 0
held = 0

# ---- The hot plug lines and the EDID over DDC (gpu_plug.mlx and
# gpu_ddc.mlx). Beside the display's two headers and atombios.h, from
# drivers/gpu/drm/amd/display/dc of the kernel's tree and drivers/gpu/drm:
#   link/protocols/link_hpd.c     the hot plug filter's times
#   dce/dce_i2c_hw.h dce_i2c_hw.c the I2C engine's numbers
#   gpio/hw_ddc.c                 the pad's time to settle
#   dce112/dce112_resource.c      the speed, how many DDC lines
#   drm_edid.c include/drm/drm_edid.h   the EDID's addresses and tries
plug_needed = ("link_hpd.c", "dce_i2c_hw.h", "dce_i2c_hw.c", "hw_ddc.c", "drm_edid.c", "drm_edid.h")
plug_missing = lacking(plug_needed)
if plug_missing:
    leave("the hot plug lines and the EDID over DDC are not held: not in %s: %s" % (hdr, " ".join(plug_missing)))
plug_text = open(os.path.join(here, "gpu_plug.mlx")).read()
ddc_text = open(os.path.join(here, "gpu_ddc.mlx")).read()

def number_of(text, name):
    m = re.search(r"^pub const %s: usize = (0x[0-9A-Fa-f]+|\d+)\s*$" % name, text, re.M)
    return int(m.group(1), 0) if m else None

# gpu_plug.mlx. Its own numbers: "none", the count of lines, the step
# from one line's block to the next (held below, block by block), its
# looks' times and counts.
PLUG_OWN = {"NONE", "LINES", "HPD_STEP", "INTERVAL", "BOOT_SETTLE", "BOOT_LOOKS", "ASK_AGAIN", "AGREE", "PIECES"}
m = re.search(r"case SIGNAL_TYPE_HDMI_TYPE_A:.*?delay_on_connect_in_ms = (\d+);\s*delay_on_disconnect_in_ms = (\d+);.*?"
              r"case SIGNAL_TYPE_DISPLAY_PORT_MST:.*?delay_on_connect_in_ms = (\d+);\s*delay_on_disconnect_in_ms = (\d+);", source("link_hpd.c"), re.S)
PLUG_LINUX = dict(zip(("CONNECT_TMDS", "DISCONNECT_TMDS", "CONNECT_DP", "DISCONNECT_DP"), [int(x) for x in m.groups()])) if m else {}
hpd_step = number_of(plug_text, "HPD_STEP")
for name, value, inside in constants(plug_text):
    if name in PLUG_OWN:
        continue
    if name in ("CONNECT_TMDS", "DISCONNECT_TMDS", "CONNECT_DP", "DISCONNECT_DP"):
        hold(name, value, PLUG_LINUX.get(name))
    elif "__" in name:
        hold(name, value, sh.get(name + "_MASK"))
    elif name == "DC_GPIO_HPD_MASK":
        hold(name, value, d.get("mm" + name))
    else:
        # A register of a hot plug line's block: at each of the six.
        hold(name, value, d.get("mm" + name))
        for n in range(6):
            hold("HPD%d_%s" % (n, name), value + hpd_step * n, d.get("mmHPD%d_%s" % (n, name)))
pin_masks = table(plug_text, "HPD_PIN_MASKS")
for n, mask in enumerate(pin_masks):
    hold("DC_GPIO_HPD%d_MASK" % (n + 1), mask, sh.get("DC_GPIO_HPD_MASK__DC_GPIO_HPD%d_MASK_MASK" % (n + 1)))
hold("the hot plug pins' mask bits", len(pin_masks), 6)
hold("LINES of gpu_plug.mlx", number_of(plug_text, "LINES"), 6)
# (The one shift gpu_plug.mlx writes in place, for the log.)
hold("DC_HPD_DISCONNECT_INT_DELAY's shift", 20, sh.get("DC_HPD_TOGGLE_FILT_CNTL__DC_HPD_DISCONNECT_INT_DELAY__SHIFT"))
hold("DC_HPD_CONNECT_INT_DELAY's shift", 0, sh.get("DC_HPD_TOGGLE_FILT_CNTL__DC_HPD_CONNECT_INT_DELAY__SHIFT"))

# gpu_ddc.mlx. Its own numbers: "none", how many blocks and bytes are
# kept, the reading's time, how many messages a transfer has.
DDC_OWN = {"NONE", "BLOCKS", "ROOM", "BUDGET", "MESSAGES"}
i2c_h = source("dce_i2c_hw.h")
i2c_c = source("dce_i2c_hw.c")
resource_c = source("dce112_resource.c")
edid_c = source("drm_edid.c")
edid_h = source("drm_edid.h")
DDC_LINUX = {}
for m in re.finditer(r"^\s*(I2C_\w+|TRANSACTION_TIMEOUT_IN_I2C_CLOCKS)\s*=\s*(\d+),", i2c_h, re.M):
    DDC_LINUX[m.group(1)] = int(m.group(2))
# (The status fields' values: an enum in its order.)
body = re.search(r"enum dc_i2c_status \{(.*?)\};", i2c_h, re.S).group(1)
at = 0
for entry in [e.strip() for e in body.split(",") if e.strip()]:
    m = re.match(r"(\w+)\s*(?:=\s*(\d+))?$", entry)
    if m.group(2) is not None:
        at = int(m.group(2))
    DDC_LINUX[m.group(1)] = at
    at += 1
DDC_LINUX["SPEED"] = one(r"dc->caps\.i2c_speed_in_khz = (\d+);", resource_c)
DDC_LINUX["LINES"] = one(r"polaris_10_resource_cap = \{[^}]*?\.num_ddc = (\d+)", resource_c)
DDC_LINUX["LINES_SMALL"] = one(r"polaris_11_resource_cap = \{[^}]*?\.num_ddc = (\d+)", resource_c)
DDC_LINUX["THRESHOLD"] = one(r"DC_I2C_DDC1_THRESHOLD\), (\d+),", i2c_c)
DDC_LINUX["START_STOP_TIMING"] = one(r"DC_I2C_DDC1_START_STOP_TIMING_CNTL\), speed > 50 \? (\d+):", i2c_c)
settle = one(r"clock_en_bit_present\)\s*(?:/\*.*?\*/\s*)?msleep\((\d+)\);", re.sub(r"\n", " ", source("hw_ddc.c")))
DDC_LINUX["PAD_SETTLE"] = None if settle is None else settle * 1000
DDC_LINUX["DDC_ADDR"] = one(r"#define\s+DDC_ADDR\s+(0x[0-9a-fA-F]+)", edid_h)
DDC_LINUX["DDC_SEGMENT_ADDR"] = one(r"#define\s+DDC_SEGMENT_ADDR\s+(0x[0-9a-fA-F]+)", edid_c)
DDC_LINUX["EDID_LENGTH"] = one(r"#define\s+EDID_LENGTH\s+(\d+)", edid_h)
DDC_LINUX["TRANSFER_TRIES"] = one(r"int ret, retries = (\d+);", edid_c)
DDC_LINUX["BLOCK_READS"] = one(r"for \(try = 0; try < (\d+); try\+\+\)", edid_c)
# (The table of DDC lines: an I2C record's byte is a union of one byte,
# and the table's count of lines is an expression in atombios.h:
# ATOM_DEVICE_RESERVEDF_INDEX+1.)
SIZES["ATOM_I2C_ID_CONFIG_ACCESS"] = 1
if re.search(r"#define\s+ATOM_MAX_SUPPORTED_DEVICE\s+\(ATOM_DEVICE_RESERVEDF_INDEX\+1\)", bios_h):
    bios_defines.setdefault("ATOM_MAX_SUPPORTED_DEVICE", bios_defines["ATOM_DEVICE_RESERVEDF_INDEX"] + 1)
ddc_registers = 0
for name, value, inside in constants(ddc_text):
    if name in DDC_OWN:
        continue
    if name in DDC_LINUX:
        hold(name, value, DDC_LINUX[name])
    elif name == "GPIO_I2C_Info":
        hold(name, value, list_index("ATOM_MASTER_LIST_OF_DATA_TABLES", name))
    elif name.startswith("ATOM_"):
        struct, field = name.split("__")
        hold(name, value, layout(struct)[1] if field == "size" else offset_of(struct, field))
    elif "__" in name:
        hold(name, value, sh.get(name + "_MASK"))
        # A field of a line's word is at the same bits in each line's
        # (the pad's mode bit is named after the line too); a message's
        # in each message's.
        if "DDC1" in name:
            for n in range(2, 7):
                other = name.replace("DDC1", "DDC%d" % n).replace("AUX_PAD1", "AUX_PAD%d" % n)
                hold(other, value, sh.get(other + "_MASK"))
        if name.startswith("DC_I2C_TRANSACTION0__"):
            for k in range(1, 4):
                other = "DC_I2C_TRANSACTION%d__%s%d" % (k, name.split("__")[1][:-1], k)
                hold(other, value, sh.get(other + "_MASK"))
    else:
        ddc_registers += 1
        hold(name, value, d.get("mm" + name))
        # One word for each line: a number apart (the hardware's status),
        # two (speed and setup), four (the pins').
        if "DDC1" in name:
            step = 4 if name.startswith("DC_GPIO_") else (1 if name.endswith("HW_STATUS") else 2)
            for n in range(1, 7):
                hold(name.replace("DDC1", "DDC%d" % n), value + step * (n - 1), d.get("mm" + name.replace("DDC1", "DDC%d" % n)))
        if name == "DC_I2C_TRANSACTION0":
            for k in range(4):
                hold("DC_I2C_TRANSACTION%d" % k, value + k, d.get("mmDC_I2C_TRANSACTION%d" % k))
print("hot plug lines and DDC: %d numbers of gpu_plug.mlx and gpu_ddc.mlx held against Linux's files, %d wrong" % (held, bad))

# ---- A DisplayPort link: gpu_aux.mlx and gpu_link.mlx.
link_needed = ("drm_dp.h", "drm_edid.h", "drm_edid.c", "drm_dp_helper.c", "dc_ddc_types.h", "dc_dp_types.h", "dce_aux.c", "dce_aux.h",
               "link_dp_training.c", "link_dp_training_8b_10b.h", "link_dpms.c", "link_service_types.h")
link_missing = lacking(link_needed)
if link_missing:
    leave("a DisplayPort link is not held: not in %s: %s" % (hdr, " ".join(link_missing)))
link_before = held
link_bad_before = bad

def values_of(name):
    # Every `#define NAME value` of a file and every member of its
    # enumerations (one without a value of its own is one more than the
    # member before it), the value a number, a shift `(a << b)`, a sum
    # `(a + b)` or another name of the file.
    out = {}
    text = re.sub(r"/\*.*?\*/", "", source(name), flags=re.S)
    text = re.sub(r"//[^\n]*", "", text)
    later = []

    def number(value):
        value = value.strip().strip("()").strip()
        f = re.match(r"^(0x[0-9a-fA-F]+|\d+)\s*(<<|\+)\s*(\d+)$", value)
        if f:
            return (int(f.group(1), 0) << int(f.group(3))) if f.group(2) == "<<" else int(f.group(1), 0) + int(f.group(3))
        if re.match(r"^(0x[0-9a-fA-F]+|\d+)[uUlL]*$", value):
            return int(re.match(r"^(0x[0-9a-fA-F]+|\d+)", value).group(1), 0)
        return out.get(value)

    for m in re.finditer(r"^\s*#\s*define\s+(\w+)\s+(.+?)\s*$", text, re.M):
        got = number(m.group(2))
        if got is not None:
            out.setdefault(m.group(1), got)
    for m in re.finditer(r"\benum\s*\w*\s*\{([^}]*)\}", text):
        last = -1
        for member in m.group(1).split(","):
            f = re.match(r"^\s*(\w+)\s*(?:=\s*(.+?))?\s*$", member, re.S)
            if not f:
                continue
            got = last + 1 if f.group(2) is None else number(f.group(2))
            if got is None:
                last = -1
                continue
            out.setdefault(f.group(1), got)
            last = got
    return out

dp = values_of("drm_dp.h")
link_values = {}
for name in ("drm_edid.h", "drm_edid.c", "drm_dp_helper.c", "dc_ddc_types.h", "dc_dp_types.h", "dce_aux.c", "dce_aux.h",
             "link_dp_training.c", "link_dp_training_8b_10b.h", "link_dpms.c"):
    for key, value in values_of(name).items():
        link_values.setdefault(key, value)
# (What set_dp_phy_pattern_passthrough_mode writes: that function's text.)
passthrough = source("dce_link_encoder.c")
passthrough = passthrough[passthrough.index("static void set_dp_phy_pattern_passthrough_mode("):]
passthrough = passthrough[:passthrough.index("\n}\n")]
link_values["IDLE_BS_INTERVAL"] = one(r"DP_IDLE_BS_INTERVAL,\s*(0x[0-9a-fA-F]+)", passthrough)
link_values["SCRAMBLER_BS_COUNT"] = one(r"DPHY_SCRAMBLER_BS_COUNT,\s*(0x[0-9a-fA-F]+)", passthrough)
for n in range(7):
    elsewhere["mmDP%d_DP_DPHY_INTERNAL_CTRL" % n] = one(r"#define\s+mmDP%d_DP_DPHY_INTERNAL_CTRL\s+(0x[0-9a-fA-F]+)" % n, source("dce112_resource.c"))
# Numbers that are this driver's own: counts of the card's parts, its own
# bounds and waits (the files' heads say what each is), the polling's
# 10 us (dce_aux.c's REG_WAIT), "none", and two bits that drm_dp.h has no
# name for (dc_dp_types.h has them as bit fields: bit 5 of 02h and bit 1
# of 204h; gpu_link.mlx says so where they stand).
LINK_OWN = {"CHANNELS", "DDC_STEP", "HPD_STEP", "HPD_LINES", "POLL", "TRIES", "I2C_TRIES", "I2C_DEFERS", "EDID_TRIES", "ACCESS_MOST",
            "NONE", "TRY_TIME", "STATE_TIME", "WOKEN", "HOLDS_AFTER", "WORDS", "POST_LT_ADJ_REQ_SUPPORTED", "POST_LT_ADJ_REQ_IN_PROGRESS",
            "I2C_SPEED_KHZ", "FALLBACKS", "PLANS_AGAIN"}
aux_text = open(os.path.join(here, "gpu_aux.mlx")).read()
link_text = open(os.path.join(here, "gpu_link.mlx")).read()
aux_offsets = table(aux_text, "AUX_OFFSETS")
hold("the AUX channels", len(aux_offsets), 6)
aux_names = dict((name, value) for name, value, inside in constants(aux_text))
for name, value, inside in constants(aux_text):
    if name in LINK_OWN:
        continue
    if "__" in name:
        hold(name, value, sh.get(name + "_MASK"))
        if name.startswith("DC_GPIO_DDC1_MASK__"):
            for k in range(2, 7):
                other = name.replace("DDC1", "DDC%d" % k).replace("PAD1", "PAD%d" % k)
                hold(other, value, sh.get(other + "_MASK"))
    elif name.startswith("AUX_") and ("mmDP_AUX0_" + name) in d:
        for n in range(6):
            hold("DP_AUX%d_%s" % (n, name), value + aux_offsets[n], d.get("mmDP_AUX%d_%s" % (n, name)))
    elif name in ("AUXP_IMPCAL", "AUXN_IMPCAL"):
        hold(name, value, d.get("mm" + name))
    elif name in ("DC_GPIO_DDC1_MASK", "DC_GPIO_DDC1_A"):
        for k in range(6):
            hold(name.replace("DDC1", "DDC%d" % (k + 1)), value + aux_names["DDC_STEP"] * k, d.get("mm" + name.replace("DDC1", "DDC%d" % (k + 1))))
    elif name.startswith("DP_"):
        hold(name, value, dp.get(name))
    else:
        hold(name, value, link_values.get(name))
# (The fields of the first channel's words are every channel's.)
for name, value, inside in constants(aux_text):
    if "__" in name and name.startswith("AUX_") and not name.startswith(("AUXP", "AUXN")):
        for n in range(6):
            hold("DP_AUX%d_%s" % (n, name), value, sh.get(name + "_MASK"))
link_names = dict((name, value) for name, value, inside in constants(link_text))
for name, value, inside in constants(link_text):
    if name in LINK_OWN:
        continue
    if "__" in name:
        hold(name, value, sh.get(name + "_MASK"))
    elif name in ("DC_HPD_INT_STATUS", "DC_HPD_CONTROL"):
        for n in range(6):
            hold("HPD%d_%s" % (n, name), value + link_names["HPD_STEP"] * n, d.get("mmHPD%d_%s" % (n, name)))
    elif name.startswith("DP_DPHY") or name == "DP_LINK_FRAMING_CNTL":
        # In a back end's block (the one word that is not in the header:
        # dce112_resource.c's numbers).
        for n in range(7):
            hold("DP%d_%s" % (n, name), digs[n] + value, d.get("mmDP%d_%s" % (n, name), elsewhere.get("mmDP%d_%s" % (n, name))))
    elif name.startswith("DP_"):
        hold(name, value, dp.get(name))
    else:
        hold(name, value, link_values.get(name))
rates = re.search(r"pub const RATES = \[_\]usize\{([^}]*)\}", link_text).group(1).replace(" ", "").split(",")
hold("the rates there are", int(rates == ["LINK_RATE_LOW", "LINK_RATE_HIGH", "LINK_RATE_HIGH2", "LINK_RATE_HIGH3"]), 1)
print("DisplayPort link: %d numbers of gpu_aux.mlx and gpu_link.mlx held against Linux's files, %d wrong" % (held - link_before, bad - link_bad_before))

# ---- The hot plug line of a DisplayPort output (gpu_dpwatch.mlx): the
# short pulse's latch and its acknowledgement in each line's words, the
# sink count's bits (DP_GET_SINK_COUNT), the six bytes read from 200h.
watch_before, watch_bad_before = held, bad
watch_text = open(os.path.join(here, "gpu_dpwatch.mlx")).read()
watch = dict((m.group(1), int(m.group(2), 0)) for m in re.finditer(r"^(?:pub )?const (\w+): usize = (0x[0-9A-Fa-f]+|\d+)\s*$", watch_text, re.M))
for name in ("DC_HPD_INT_CONTROL",):
    hold(name, watch[name], d.get("mm" + name))
    for n in range(6):
        hold("HPD%d_%s" % (n, name), watch[name] + hpd_step * n, d.get("mmHPD%d_%s" % (n, name)))
for name in ("DC_HPD_INT_CONTROL__DC_HPD_RX_INT_ACK", "DC_HPD_INT_STATUS__DC_HPD_RX_INT_STATUS"):
    hold(name, watch[name], sh.get(name + "_MASK"))
sink = re.search(r"#\s*define\s+DP_GET_SINK_COUNT\(x\)\s*\(\(\(\(x\) & (0x[0-9a-fA-F]+)\) >> 1\) \| \(\(x\) & (0x[0-9a-fA-F]+)\)\)", source("drm_dp.h"))
hold("DP_SINK_COUNT_HIGH", watch["DP_SINK_COUNT_HIGH"], int(sink.group(1), 16) if sink else None)
hold("DP_SINK_COUNT_MASK", watch["DP_SINK_COUNT_MASK"], int(sink.group(2), 16) if sink else None)
hold("the short pulse's bytes", int(re.search(r"var six: \[(\d+)\]u8", watch_text).group(1)), one(r"union hpd_irq_data \{.*?uint8_t raw\[(\d+)\];", re.sub(r"\n", " ", source("dc_dp_types.h"))))
# (From DisplayPort 1.4 on: the event status indicators, as
# link_dp_irq_handler.c's dp_read_hpd_rx_irq_data reads and takes them.)
if not os.path.exists(where("link_dp_irq_handler.c")):
    leave("the short pulse's bytes are not held: not in %s: link_dp_irq_handler.c" % hdr)
irq = re.sub(r"\s+", " ", source("link_dp_irq_handler.c"))
ESI = ("DP_SINK_COUNT_ESI", "DP_DEVICE_SERVICE_IRQ_VECTOR_ESI0", "DP_LANE0_1_STATUS_ESI", "DP_LANE2_3_STATUS_ESI", "DP_LANE_ALIGN_STATUS_UPDATED_ESI", "DP_SINK_STATUS_ESI")
for name in ("DP_DPCD_REV_14",) + ESI:
    hold(name, watch[name], dp.get(name))
    if name != "DP_DPCD_REV_14":
        hold("%s taken" % name, int(("esi[%s - DP_SINK_COUNT_ESI]" % name) in watch_text), int(("tmp[%s - DP_SINK_COUNT_ESI]" % name) in irq))
hold("the event status indicators read", int(re.search(r"var esi: \[(\d+)\]u8", watch_text).group(1)), dp["DP_SINK_STATUS_ESI"] - dp["DP_SINK_COUNT_ESI"] + 1 if "uint8_t tmp[DP_SINK_STATUS_ESI - DP_SINK_COUNT_ESI + 1]" in irq else None)
hold("read there from revision 1.4", int("if revision < DP_DPCD_REV_14 {" in watch_text), int("dpcd_rev.raw < DPCD_REV_14" in irq))
print("DisplayPort hot plug: %d numbers of gpu_dpwatch.mlx held against Linux's files, %d wrong" % (held - watch_before, bad - watch_bad_before))

# ---- A passive adapter behind a DisplayPort connector (gpu_adapter.mlx):
# its address and registers, the HDMI ID's text and the clocks
# (drivers/gpu/drm/display/drm_dp_dual_mode_helper.c and include/drm/
# display/drm_dp_dual_mode_helper.h of the kernel's tree).
adapter_before, adapter_bad_before = held, bad
adapter_missing = lacking(("drm_dp_dual_mode_helper.h", "drm_dp_dual_mode_helper.c", "link_detection.c"))
if adapter_missing:
    leave("a passive adapter is not held: not in %s: %s" % (hdr, " ".join(adapter_missing)))
adapter_text = open(os.path.join(here, "gpu_adapter.mlx")).read()
dual = values_of("drm_dp_dual_mode_helper.h")
for key, value in values_of("drm_dp_dual_mode_helper.c").items():
    dual.setdefault(key, value)
dual_c = re.sub(r"\s+", " ", source("drm_dp_dual_mode_helper.c"))
dual["TYPE1_MAX_TMDS_CLOCK"] = one(r"if \(type < DRM_DP_DUAL_MODE_TYPE2_DVI\) return (\d+);", dual_c)
# (How often the HDMI ID is read: once, and again while the display
# core's retry_count lasts, link_detection.c's query_dp_dual_mode_adaptor.)
retries = one(r"int retry_count = (\d+);", re.sub(r"\s+", " ", source("link_detection.c")))
dual["ID_READS"] = None if retries is None else retries + 1
for name, value, inside in constants(adapter_text):
    if name != "NONE":
        hold(name, value, dual.get(name))
hdmi_id = re.search(r'pub const HDMI_ID = "([^"]*)"', adapter_text)
want_id = re.search(r'dp_dual_mode_hdmi_id\[DP_DUAL_MODE_HDMI_ID_LEN\] = "([^"]*)"', dual_c)
hold("the HDMI ID's text", int(hdmi_id is not None and want_id is not None and hdmi_id.group(1) == want_id.group(1)), 1)
hold("a type 2 adapter's clock in 2.5 MHz", int("a.clockByte * 5000 / 2" in adapter_text), int("return max_tmds_clock * 5000 / 2;" in dual_c))
print("a passive adapter: %d numbers of gpu_adapter.mlx held against Linux's files, %d wrong" % (held - adapter_before, bad - adapter_bad_before))

# ---- The card's engines: gpu_engines.mlx (the stages toward a card that
# takes commands: S0, M1, M2, I1). Beside the files above, of Linux 6.6's
# drivers/gpu/drm/amd:
#   include/asic_reg/gmc/gmc_8_1_sh_mask.h, oss/oss_3_0_d.h,
#   oss/oss_3_0_sh_mask.h, bif/bif_5_0_sh_mask.h, gca/gfx_8_0_d.h,
#   gca/gfx_8_0_sh_mask.h, smu/smu_7_1_3_d.h, smu/smu_7_1_3_sh_mask.h
#                                       the registers, the SMC's, fields
#   amdgpu/cikd.h                       the memory's kind in MC_SEQ_MISC0
#   amdgpu/gmc_v8_0.c amdgpu/amdgpu_gmc.c amdgpu/amdgpu_gmc.h
#                                       the memory start, the GART's place
#                                       and enable, its golden words
#   amdgpu/amdgpu_vm.h amdgpu/amdgpu_gart.h amdgpu/amdgpu.h
#                                       an entry's bits, a page, the waits
#   amdgpu/tonga_ih.c amdgpu/amdgpu_ih.h the interrupt ring
#   amdgpu/gfx_v8_0.c amdgpu/sdma_v3_0.c the golden tables read at S0,
#                                       the address configuration
#   amdgpu/amdgpu_ucode.h               a firmware file's header
#   amdgpu/amdgpu_cgs.c                 which SMC file a card takes
#   pm/powerplay/smumgr/smu7_smumgr.c, polaris10_smumgr.c
#                                       the SMC running, its RAM, the fuse
#   amdgpu/amdgpu_device.c amdgpu/vi.c  the index window's access, the
#                                       host path's flush and its read
#                                       cache emptied (M2's look at the
#                                       card's memory around the host
#                                       path's clear)
#   radeon/rv770.c                      the register flush after the 160
#                                       (r7xx reads HDP_DEBUG1 instead)
# and the display's runs of tests/support/engine_card.mlx made again from
# dce_11_2_d.h; and that no register the steps write is the display's.
engines_needed = ("gmc_8_1_sh_mask.h", "oss_3_0_d.h", "oss_3_0_sh_mask.h", "bif_5_0_sh_mask.h", "gfx_8_0_d.h", "gfx_8_0_sh_mask.h",
                  "smu_7_1_3_d.h", "smu_7_1_3_sh_mask.h", "cikd.h", "gmc_v8_0.c", "amdgpu_gmc.c", "amdgpu_gmc.h", "amdgpu_vm.h",
                  "amdgpu_gart.h", "amdgpu.h", "tonga_ih.c", "amdgpu_ih.h", "gfx_v8_0.c", "sdma_v3_0.c", "amdgpu_ucode.h",
                  "amdgpu_cgs.c", "smu7_smumgr.c", "polaris10_smumgr.c", "amdgpu_device.c", "vi.c", "rv770.c")
engines_missing = lacking(engines_needed)
if engines_missing:
    leave("the card's engines are not held: not in %s: %s" % (hdr, " ".join(engines_missing)))
engines_before = held
engines_bad_before = bad
engines_text = open(os.path.join(here, "gpu_engines.mlx")).read()
regs = {}
for name in ("gmc_8_1_d.h", "oss_3_0_d.h", "bif_5_0_d.h", "gfx_8_0_d.h", "smu_7_1_3_d.h"):
    for key, value in defines(where(name)).items():
        regs.setdefault(key, value)
masks = {}
for name in ("gmc_8_1_sh_mask.h", "oss_3_0_sh_mask.h", "bif_5_0_sh_mask.h", "gfx_8_0_sh_mask.h", "smu_7_1_3_sh_mask.h", "dce_11_2_sh_mask.h"):
    for key, value in defines(where(name)).items():
        masks.setdefault(key, value)
DISPLAYS = {"VGA_RENDER_CONTROL", "VGA_HDP_CONTROL", "DMIF_STATUS", "DMIF_ADDR_CALC"}
cikd = defines(where("cikd.h"))
gmc_c = text_of("gmc_v8_0.c")
gmc_common = text_of("amdgpu_gmc.c")
ih_c = text_of("tonga_ih.c")
gfx_c = text_of("gfx_v8_0.c")
sdma_c = text_of("sdma_v3_0.c")
smu7_c = text_of("smu7_smumgr.c")
p10_c = text_of("polaris10_smumgr.c")
ucode_h = re.sub(r"/\*.*?\*/", "", text_of("amdgpu_ucode.h"), flags=re.S)

def bits(expression):
    # "(1ULL << 4)" and plain numbers.
    m = re.match(r"\(?\s*1ULL\s*<<\s*(\d+)\s*\)?$", expression.strip())
    if m:
        return 1 << int(m.group(1))
    return int(expression.strip().rstrip("ULl"), 0)

def define_in(name, define):
    m = re.search(r"#define\s+%s\s+([^/\n]+)" % define, text_of(name))
    return None if m is None else bits(m.group(1))

def ucode_offset(struct, field):
    # A field's offset in amdgpu_ucode.h's structures (uint32_t and
    # uint16_t fields, a struct common_firmware_header first).
    m = re.search(r"struct\s+%s\s*\{(.*?)\};" % struct, ucode_h, re.S)
    at = 0
    for kind, name in re.findall(r"(struct\s+\w+|uint32_t|uint16_t)\s+(\w+)\s*;", m.group(1)):
        if name == field:
            return at
        at += {"uint32_t": 4, "uint16_t": 2}.get(kind, 32)
    return at if field == "size" else None

# Linux's numbers that are no register, each where Linux has it.
blocks = re.search(r"amdgpu_vm_adjust_size\(adev,\s*(\d+),\s*(\d+),\s*(\d+),\s*(\d+)\)", gmc_c)
levels = 2  # what amdgpu_vm_adjust_size's tmp holds when it asks for the block size (the study's 2.5)
level_bits = (levels.bit_length() - 1) + 18
LINUX = {
    "MC_MASK": int(re.search(r"mc_mask = (0x[0-9a-fA-F]+)ULL", gmc_c).group(1), 0),
    "AMDGPU_GMC_HOLE_START": define_in("amdgpu_gmc.h", "AMDGPU_GMC_HOLE_START"),
    "GART_BYTES": int(re.search(r"case CHIP_POLARIS10:[^\n]*\n(?:[^\n]*\n)*?\s*adev->gmc.gart_size = (\d+)ULL << 20", gmc_c).group(1)) << 20,
    "FOUR_GB": int(re.search(r"four_gb = (0x[0-9a-fA-F]+)ULL", gmc_common).group(1), 0),
    "AMDGPU_GPU_PAGE_SIZE": define_in("amdgpu_gart.h", "AMDGPU_GPU_PAGE_SIZE"),
    "ENTRY_BYTES": int(re.search(r"table_size = adev->gart.num_gpu_pages \* (\d+)", gmc_c).group(1)),
    "PTE_ADDRESS": int(re.search(r"value = addr & (0x[0-9A-Fa-f]+)ULL", gmc_common).group(1), 0),
    "AMDGPU_MAX_USEC_TIMEOUT": define_in("amdgpu.h", "AMDGPU_MAX_USEC_TIMEOUT"),
    "MAX_PFN": int(blocks.group(2 - 1)) << 18,
    "FRAGMENT_SIZE": int(blocks.group(2)),
    "BLOCK_SIZE": level_bits - 9 if levels <= 8 else (level_bits + 3) // 2,
    "SYSTEM_ACCESS_MODE": int(re.search(r"SYSTEM_ACCESS_MODE, (\d+)\)", gmc_c).group(1)),
    "EFFECTIVE_L2_QUEUE_SIZE": int(re.search(r"EFFECTIVE_L2_QUEUE_SIZE, (\d+)\)", gmc_c).group(1)),
    "CONTEXT1_IDENTITY_ACCESS_MODE": int(re.search(r"CONTEXT1_IDENTITY_ACCESS_MODE, (\d+)\)", gmc_c).group(1)),
    "AGP_EMPTY": int(re.search(r"WREG32\(mmMC_VM_AGP_TOP, (0x[0-9A-Fa-f]+)\)", gmc_c).group(1), 0),
    "IH_RING_BYTES": eval(re.search(r"amdgpu_ih_ring_init\(adev, &adev->irq.ih, ([\d *]+), true\)", ih_c).group(1)),
    "IH_ENTRY_BYTES": int(re.search(r"ih->rptr \+= (\d+);", ih_c).group(1)),
    "AMDGPU_IH_MAX_NUM_IVS": define_in("amdgpu_ih.h", "AMDGPU_IH_MAX_NUM_IVS"),
    "SMC_RAM_RUNNING": int(re.search(r"(0x[0-9a-fA-F]+) <= cgs_read_ind_register\(hwmgr->device, CGS_IND_REG__SMC, ixSMC_PC_C\)", smu7_c).group(1), 0),
    "AVFS_FUSE_WORD": int(re.search(r"ixSMU_EFUSE_0 \+ \((\d+)\*4\)", p10_c).group(1)),
    "TONGA_GB_ADDR_CONFIG_GOLDEN": int(re.search(r"#define TONGA_GB_ADDR_CONFIG_GOLDEN (0x[0-9a-fA-F]+)", gfx_c).group(1), 0),
    "SMU7_SMC_SIZE": int(re.search(r"#define SMU7_SMC_SIZE (0x[0-9a-fA-F]+)", smu7_c).group(1), 0),
    "HDP_SURFACE_FIRST": int(re.search(r"WREG32\(\((0x[0-9a-fA-F]+) \+ j\), 0x00000000\);", gmc_c).group(1), 0),
    "HDP_SURFACE_STEP": int(re.search(r"i < \d+; i\+\+, j \+= (0x[0-9a-fA-F]+)\)", gmc_c).group(1), 0),
    "HDP_SURFACE_WORDS": len(re.findall(r"WREG32\(\(0x[0-9a-fA-F]+ \+ j\), 0x00000000\);", gmc_c)),
    "HDP_SURFACES": int(re.search(r"for \(i = 0, j = 0; i < (\d+); i\+\+, j \+= 0x6\)", gmc_c).group(1)),
    "GFX_Info": list_index("ATOM_MASTER_LIST_OF_DATA_TABLES", "GFX_Info"),
    "ATOM_GFX_INFO_V2_1__GfxIpMinVer": offset_of("ATOM_GFX_INFO_V2_1", "GfxIpMinVer"),
    "ATOM_GFX_INFO_V2_1__size": layout("ATOM_GFX_INFO_V2_1")[1],
    "ATOM_FIRMWARE_INFO_V2_2__ulDefaultEngineClock": offset_of("ATOM_FIRMWARE_INFO_V2_2", "ulDefaultEngineClock"),
    "ATOM_FIRMWARE_INFO_V2_2__ulDefaultMemoryClock": offset_of("ATOM_FIRMWARE_INFO_V2_2", "ulDefaultMemoryClock"),
    "HEADER__size_bytes": ucode_offset("common_firmware_header", "size_bytes"),
    "HEADER__header_version_major": ucode_offset("common_firmware_header", "header_version_major"),
    "HEADER__header_version_minor": ucode_offset("common_firmware_header", "header_version_minor"),
    "HEADER__ucode_version": ucode_offset("common_firmware_header", "ucode_version"),
    "HEADER__ucode_size_bytes": ucode_offset("common_firmware_header", "ucode_size_bytes"),
    "HEADER__ucode_array_offset_bytes": ucode_offset("common_firmware_header", "ucode_array_offset_bytes"),
    "HEADER__size": ucode_offset("common_firmware_header", "size"),
    "GFX_HEADER__jt_offset": ucode_offset("gfx_firmware_header_v1_0", "jt_offset"),
    "GFX_HEADER__jt_size": ucode_offset("gfx_firmware_header_v1_0", "jt_size"),
    "ATOM_S7_ASIC_INIT_COMPLETE_MASK": scratch_bits.get("ATOM_S7_ASIC_INIT_COMPLETE_MASK"),
    "MC_SEQ_MISC0__MT__MASK": cikd.get("MC_SEQ_MISC0__MT__MASK"),
    "MC_SEQ_MISC0__MT__GDDR5": cikd.get("MC_SEQ_MISC0__MT__GDDR5"),
}
for flag in ("VALID", "SYSTEM", "SNOOPED", "EXECUTABLE", "READABLE", "WRITEABLE"):
    LINUX["AMDGPU_PTE_" + flag] = define_in("amdgpu_vm.h", "AMDGPU_PTE_" + flag)
# The version the register list of polaris10_mc.bin leaves (its own
# ucode_version, read from the repository's file).
firmware_dir = os.path.join(here, "..", "firmware", "amdgpu")
with open(os.path.join(firmware_dir, "polaris10_mc.bin"), "rb") as f:
    mc = f.read()
LINUX["MC_LIST_VERSION"] = int.from_bytes(mc[16:20], "little")
# This driver's own numbers (the file's head says what each is), and
# DMA_PAGES, which is gpu.mlx's.
ENGINES_OWN = {"DRIVER_PART", "PROVED", "SCRATCH_TRIAL", "TABLE_AT", "DEFAULT_PAGE_AT", "BEYOND_AT", "SILENT_FOR", "LOOK_EVERY", "STORM",
               "RATE_SLACK", "KEPT", "NONE", "MEC_FILE", "ON_RING", "ON_COPY", "ON_QUEUES", "ON_PROCESSORS", "ON_RLC",
               "ON_DOORBELLS", "ON_GART", "ON_SMC"}
gpu_text = open(os.path.join(here, "gpu.mlx")).read()
hold("DMA_PAGES is gpu.mlx's", int(re.search(r"const DMA_PAGES: usize = (\d+)", engines_text).group(1)),
     int(re.search(r"const DMA_PAGES: usize = (\d+)", gpu_text).group(1)))
hold("DEFAULT_PAGE_AT is behind the GART's table", int(LINUX["GART_BYTES"] // LINUX["AMDGPU_GPU_PAGE_SIZE"] * LINUX["ENTRY_BYTES"]),
     LINUX["GART_BYTES"] // LINUX["AMDGPU_GPU_PAGE_SIZE"] * LINUX["ENTRY_BYTES"])
engine_names = {}
for name, value, inside in constants(engines_text):
    engine_names[name] = value
    if name in ENGINES_OWN or name == "DMA_PAGES":
        continue
    if name in LINUX:
        hold(name, value, LINUX[name])
    elif name.startswith("ix"):
        hold(name, value, regs.get(name))
    elif "__" in name:
        hold(name, value, masks.get(name + "_MASK"))
    elif name in DISPLAYS:
        hold(name, value, d.get("mm" + name))
    else:
        hold(name, value, regs.get("mm" + name))
# The golden tables, register for register in Linux's order.
def golden(text, table):
    body = re.search(r"static const u32 %s\[\] =\s*\{(.*?)\};" % table, text, re.S).group(1)
    rows = [row.strip() for row in body.replace("\n", " ").split(",") if row.strip()]
    return rows
def resolve(name):
    if name.startswith("mm"):
        return regs.get(name, d.get(name))
    return int(name, 0)
memory_rows = golden(gmc_c, "golden_settings_polaris10_a11")
code_memory = [int(x, 0) if x.startswith("0x") or x.isdigit() else engine_names.get(x) for x in
               re.search(r"pub const GOLDEN_MEMORY = \[_\]usize\{([^}]*)\}", engines_text).group(1).replace(" ", "").split(",")]
hold("the memory controller's golden words, as many", len(code_memory), len(memory_rows))
for k, row in enumerate(memory_rows[:len(code_memory)]):
    hold("golden memory word %d" % k, code_memory[k], resolve(row))
for table, source, mine in (("golden_settings_polaris10_a11", gfx_c, "GOLDEN_GRAPHICS"), ("polaris10_golden_common_all", gfx_c, "GOLDEN_COMMON"),
                            ("golden_settings_polaris10_a11", sdma_c, "GOLDEN_COPY")):
    rows = golden(source, table)
    wanted = [resolve(rows[k]) for k in range(0, len(rows), 3)]
    names = items(engines_text, mine)
    code = [item_number(x) for x in names]
    hold("%s's registers, as many" % mine, len(code), len(wanted))
    for k in range(min(len(code), len(wanted))):
        hold("%s %d" % (mine, k), code[k], wanted[k])
        named_as(names[k], rows[3 * k], "%s %d" % (mine, k))
# The firmware files' names as Linux asks for them, and the header
# versions the repository's files have.
names = re.findall(r'"(polaris10_\w+\.bin)"', re.search(r"pub const FILES = \[_\]\[\]const u8\{([^}]*)\}", engines_text).group(1))
linux_names = set(re.findall(r'"amdgpu/(polaris10_\w+\.bin)"', gfx_c + sdma_c + text_of("amdgpu_cgs.c")))
majors = [int(x) for x in re.search(r"pub const FILE_MAJOR = \[_\]usize\{([^}]*)\}", engines_text).group(1).replace(" ", "").split(",")]
minors = [int(x) for x in re.search(r"pub const FILE_MINOR = \[_\]usize\{([^}]*)\}", engines_text).group(1).replace(" ", "").split(",")]
for k, name in enumerate(names):
    hold("Linux asks for " + name, int(name in linux_names), 1)
    with open(os.path.join(firmware_dir, name), "rb") as f:
        head = f.read(12)
    hold(name + "'s header version", (majors[k] << 16) | minors[k], (int.from_bytes(head[8:10], "little") << 16) | int.from_bytes(head[10:12], "little"))
for name in re.findall(r'pub const SMC_\w+ = "(polaris10_\w+\.bin)"', engines_text):
    hold("Linux asks for " + name, int(name in linux_names), 1)
# The display's runs of the test's card, made again from the header (its
# numbers but for the audio controller's: below 0xc0, and the aliases).
display_numbers = sorted(set(v for k, v in d.items() if k.startswith("mm") and v >= 0xC0 and not k.endswith("_ALIAS")))
runs = []
first = last = display_numbers[0]
for v in display_numbers[1:]:
    if v - last > 16:
        runs += [first, last]
        first = v
    last = v
runs += [first, last]
card_text = open(os.path.join(here, "..", "..", "..", "tests", "support", "engine_card.mlx")).read()
generated_runs = [item_number(x) for x in re.search(r"pub const MMIO_RUNS = \[_\]usize\{([^}]*)\}", open(os.path.join(generated_dir, "dce_11_2.mlx")).read()).group(1).replace("\n", " ").split(",") if x.strip()]
hold("the display's runs (dce_11_2.mlx's MMIO_RUNS) are dce_11_2_d.h's", int(generated_runs == runs), 1)
hold("engine_card.mlx tells the display's registers by dce_11_2.MMIO_RUNS", int("number >= dce_11_2.MMIO_RUNS[k] && number <= dce_11_2.MMIO_RUNS[k + 1]" in card_text), 1)
# No register a step writes is the display's.
written_names = set(re.findall(r"\b(?:put|alter|set|whereDiffers|change)\(e, (\w+)", engines_text)) | set(re.findall(r"\bwr\(e, (\w+)", engines_text))
for name in sorted(written_names):
    if name not in engine_names:
        continue
    number = engine_names[name]
    in_display = any(runs[k] <= number <= runs[k + 1] for k in range(0, len(runs), 2))
    hold("%s (%#x) written by a step is no register of the display's" % (name, number), int(in_display), 0)
# The host path's surface words (S0 reads them, M2 clears them, guarded):
# what gmc_v8_0_mc_program writes, in which order, what it writes around
# them, what it leaves alone, and the same in gpu_engines.mlx.
def body(text, head):
    # A function's text from its head to the first line that is a lone
    # closing brace.
    at = text.index(head)
    return text[at:text.index("\n}", at) + 2]

def ordered(text, marks):
    # Each mark found after the one before it.
    at = 0
    for mark in marks:
        found = text.find(mark, at)
        if found < 0:
            return 0
        at = found + len(mark)
    return 1

mc_program = body(gmc_c, "static void gmc_v8_0_mc_program(struct amdgpu_device *adev)")
surface_writes = re.findall(r"WREG32\(\((0x[0-9a-fA-F]+) \+ j\), 0x00000000\);", mc_program)
hold("gmc_v8_0_mc_program writes a record's five words in order, one after the other",
     int([int(x, 0) for x in surface_writes] == [LINUX["HDP_SURFACE_FIRST"] + k for k in range(LINUX["HDP_SURFACE_WORDS"])]), 1)
hold("a record's sixth word (0xb0a + 6k) is not among them: the step is one more than the words",
     int(LINUX["HDP_SURFACE_STEP"] == LINUX["HDP_SURFACE_WORDS"] + 1 and "0xb0a" not in gmc_c.lower()), 1)
hold("Linux reads none of the 160 before writing them", int(re.search(r"RREG32\(\(?0xb0[5-9]", gmc_c) is None), 1)
hold("gmc_v8_0_mc_program: the 160, then HDP_REG_COHERENCY_FLUSH_CNTL 0, then the wait for idle, then the system aperture",
     ordered(mc_program, ["WREG32((0xb05 + j), 0x00000000);", "WREG32((0xb09 + j), 0x00000000);", "WREG32(mmHDP_REG_COHERENCY_FLUSH_CNTL, 0);",
                          "gmc_v8_0_wait_for_idle((void *)adev)", "WREG32(mmMC_VM_SYSTEM_APERTURE_LOW_ADDR,"]), 1)
hold("gmc_v8_0_hw_init: the golden words before gmc_v8_0_mc_program",
     ordered(body(gmc_c, "static int gmc_v8_0_hw_init(void *handle)"), ["gmc_v8_0_init_golden_registers(adev);", "gmc_v8_0_mc_program(adev);"]), 1)
clear_text = body(engines_text, "fn clearHostPath(e: *Engines, mark: usize) -> bool {")
gart_text = body(engines_text, "pub fn gart(e: *Engines) -> bool {")
hold("clearHostPath writes the 160 record by record, word by word, then HDP_REG_COHERENCY_FLUSH_CNTL, then the wait",
     ordered(clear_text, ["while surface < HDP_SURFACES {", "while w < HDP_SURFACE_WORDS {", "put(e, HDP_SURFACE_FIRST + surface * HDP_SURFACE_STEP + w, 0)",
                          "registerFlush(e)", "idle(e, true)"]), 1)
rv770_mc = body(text_of("rv770.c"), "static void rv770_mc_program(struct radeon_device *rdev)")
hold("radeon's rv770_mc_program reads HDP_DEBUG1 after the 160 \"rather than writing to HDP_REG_COHERENCY_FLUSH_CNTL\" (the write is a flush)",
     ordered(rv770_mc, ["WREG32((0x2c24 + j), 0x00000000);", "Read from HDP_DEBUG1 rather", "than writing to HDP_REG_COHERENCY_FLUSH_CNTL", "tmp = RREG32(HDP_DEBUG1);"]), 1)
flush_text = body(engines_text, "fn registerFlush(e: *Engines) -> void {")
hold("after the 160 HDP_REG_COHERENCY_FLUSH_CNTL is written 0 whatever it holds (kept only when it held something else)",
     int("whereDiffers(e, HDP_REG_COHERENCY_FLUSH_CNTL, 0)" in flush_text and "wr(e, HDP_REG_COHERENCY_FLUSH_CNTL, 0)" in flush_text), 1)
hold("a way back that wrote the 160 back flushes the host path's registers once more (the clear's refusal, a later failure of M2)",
     int("const back = putBack(e, mark)\n        reflush(e)" in clear_text and "if e.*.hostCleared != 0 { reflush(e) }" in gart_text
         and "wr(e, HDP_REG_COHERENCY_FLUSH_CNTL, rd(e, HDP_REG_COHERENCY_FLUSH_CNTL))" in engines_text), 1)
hold("M2: the golden words, the host path (the clear, or HDP_REG_COHERENCY_FLUSH_CNTL and the wait), then the system aperture",
     ordered(gart_text, ["whereDiffers(e, number, value)", "if !clearHostPath(e, mark) { return false }",
                         "whereDiffers(e, HDP_REG_COHERENCY_FLUSH_CNTL, 0)\n        idle(e, true)", "whereDiffers(e, MC_VM_SYSTEM_APERTURE_LOW_ADDR"]), 1)
hold("the picture and the processor's two ways looked at before the clear, again after it, the words put back on a difference and the memory emptied with them as found",
     ordered(clear_text, ["look(e, &before)", "var seen = view(e, from, bytes, false, true)", "put(e, HDP_SURFACE_FIRST", "look(e, &after)",
                          "seen = view(e, from, bytes, false, false)", "seen = view(e, from, bytes, true, true)", "const back = putBack(e, mark)", "reflush(e)", "emptied(e, from, bytes)"]), 1)
sriov = re.search(r"if \(amdgpu_sriov_vf\(adev\)\) \{(.*?)\n\t\}", mc_program, re.S)
hold("Linux writes HDP_NONSURFACE_BASE, _INFO, _SIZE only as a guest's virtual function",
     int(sriov is not None and all("WREG32(mmHDP_NONSURFACE_%s," % w in sriov.group(1) for w in ("BASE", "INFO", "SIZE"))
         and mc_program.count("mmHDP_NONSURFACE_") == 3), 1)
hold("Linux writes HDP_HOST_PATH_CNTL back as it reads it", int("tmp = RREG32(mmHDP_HOST_PATH_CNTL);\n\tWREG32(mmHDP_HOST_PATH_CNTL, tmp);" in mc_program), 1)
for name in ("HDP_HOST_PATH_CNTL", "HDP_NONSURFACE_BASE", "HDP_NONSURFACE_INFO", "HDP_NONSURFACE_SIZE"):
    hold("%s is read by S0 and written by no step" % name, int(("rd(e, %s)" % name) in engines_text and name not in written_names), 1)
hold("the host path's surface words are written only by the clear (its put and the way back)",
     int(len(re.findall(r"HDP_SURFACE_FIRST \+ [^\n]*, 0\)", engines_text)) == 1), 1)
mm_access = body(text_of("amdgpu_device.c"), "void amdgpu_device_mm_access(struct amdgpu_device *adev, loff_t pos,")
view_text = body(engines_text, "fn view(e: *Engines, from: usize, bytes: usize, inverse: bool, write: bool) -> Sight {")
hold("the index window as amdgpu_device_mm_access takes it: the offset with bit 31 for each word, MM_INDEX_HI only when it changes",
     int(ordered(mm_access, ["tmp = pos >> 31;", "WREG32_NO_KIQ(mmMM_INDEX, ((uint32_t)pos) | 0x80000000);", "if (tmp != hi) {", "WREG32_NO_KIQ(mmMM_INDEX_HI, tmp);", "*data++ = RREG32_NO_KIQ(mmMM_DATA);"]) == 1
         and ordered(view_text, ["wr(e, MM_INDEX, (offset & MM_INDEX__MM_OFFSET) | MM_INDEX__MM_APER)", "if (offset >> 31) != high {", "wr(e, MM_INDEX_HI, high)", "rd(e, MM_DATA)"]) == 1
         and engine_names.get("MM_INDEX__MM_APER") == 0x80000000), 1)
hold("the host path flushed after the processor's writes as vi_flush_hdp does: written 1 and read back",
     int(ordered(body(text_of("vi.c"), "static void vi_flush_hdp(struct amdgpu_device *adev, struct amdgpu_ring *ring)"), ["WREG32(mmHDP_MEM_COHERENCY_FLUSH_CNTL, 1);", "RREG32(mmHDP_MEM_COHERENCY_FLUSH_CNTL);"]) == 1
         and ordered(view_text, ["vramWrite(e, at, viewPattern(at, inverse))", "wr(e, HDP_MEM_COHERENCY_FLUSH_CNTL, 1)", "_ = rd(e, HDP_MEM_COHERENCY_FLUSH_CNTL)", "vramRead(e, at)"]) == 1), 1)
aper_access = body(text_of("amdgpu_device.c"), "size_t amdgpu_device_aper_access(struct amdgpu_device *adev, loff_t pos,")
hold("the read cache emptied before every read of the aperture's words, as amdgpu_device_aper_access does (vi_invalidate_hdp: HDP_DEBUG0 written 1 and read back)",
     int(ordered(aper_access, ["} else {", "amdgpu_device_invalidate_hdp(adev, NULL);", "mb();", "memcpy_fromio(buf, addr, count);"]) == 1
         and ordered(body(text_of("vi.c"), "static void vi_invalidate_hdp(struct amdgpu_device *adev,"), ["WREG32(mmHDP_DEBUG0, 1);", "RREG32(mmHDP_DEBUG0);"]) == 1
         and ordered(view_text, ["_ = rd(e, HDP_MEM_COHERENCY_FLUSH_CNTL)\n    }", "wr(e, HDP_DEBUG0, 1)", "_ = rd(e, HDP_DEBUG0)", "@fence(seq_cst)", "vramRead(e, at)"]) == 1
         and view_text.count("vramRead(") == 1), 1)
print("the card's engines: %d numbers of gpu_engines.mlx (and engine_card.mlx's display runs) held against Linux's files, %d wrong" % (held - engines_before, bad - engines_bad_before))
# ---- Stages 3 and 4: gpu_smc_sdma.mlx (the SMC's firmware, the engines'
# firmware loaded through it, the two copy engines). Beside the files
# above, of Linux 6.6's drivers/gpu/drm/amd:
#   pm/powerplay/inc/smu7_ppsmc.h       the SMC's messages and answers
#   pm/powerplay/inc/smu7.h, smu74.h    the firmware's place in the SMC's
#                                       RAM, its header, its soft registers
#   pm/powerplay/inc/smu_ucode_xfer_vi.h  the engines' kinds, their bits,
#                                       the list (struct SMU_DRAMData_TOC)
#   pm/powerplay/smumgr/smu7_smumgr.h   the SMC's RAM's end
#   pm/powerplay/hwmgr/hwmgr.c          how long the SMC's waits are
#   include/amd_shared.h                AMD_MAX_USEC_TIMEOUT
#   include/ivsrcid/ivsrcid_vislands30.h  the copy engines' trap
#   amdgpu/tonga_sdma_pkt_open.h        the copy engines' packets
#   amdgpu/amdgpu_doorbell.h            their doorbells
#   amdgpu/amdgpu_ib.c amdgpu/amdgpu_drv.c  the indirect buffer test's
#                                       time, the ring's submissions, the
#                                       phase quantum
# and that no register these steps write is the display's.
smc_sdma_needed = ("smu7_ppsmc.h", "smu7.h", "smu74.h", "smu_ucode_xfer_vi.h", "smu7_smumgr.h", "hwmgr.c", "amd_shared.h",
                   "ivsrcid_vislands30.h", "tonga_sdma_pkt_open.h", "amdgpu_doorbell.h", "amdgpu_ib.c", "amdgpu_drv.c", "vid.h")
smc_sdma_missing = lacking(smc_sdma_needed)
if smc_sdma_missing:
    leave("stages 3 and 4 are not held: not in %s: %s" % (hdr, " ".join(smc_sdma_missing)))
# And for F1's AVFS levels, of Linux 6.6's drivers/gpu/drm/amd:
#   pm/powerplay/inc/smu74_discrete.h   the SMC's DPM table and its levels
#   pm/powerplay/inc/hwmgr.h            VOLTAGE_SCALE
#   pm/powerplay/inc/pp_endian.h        PP_HOST_TO_SMC_US
#   pm/powerplay/amd_powerplay.c        pp_dpm_load_fw
#   pm/amdgpu_dpm.c                     amdgpu_pm_load_smu_firmware
#   amdgpu/amdgpu_device.c              amdgpu_device_fw_loading
avfs_needed = ("smu74_discrete.h", "hwmgr.h", "pp_endian.h", "amd_powerplay.c", "amdgpu_dpm.c", "amdgpu_device.c")
avfs_missing = lacking(avfs_needed)
if avfs_missing:
    leave("F1's AVFS levels are not held: not in %s: %s" % (hdr, " ".join(avfs_missing)))
loaded_before = held
loaded_bad_before = bad
loaded_text = open(os.path.join(here, "gpu_smc_sdma.mlx")).read()
ppsmc = {m.group(1): int(m.group(2), 0) for m in re.finditer(r"#define\s+(PPSMC_\w+)\s+\(\(uint16_t\)\s*(0x[0-9a-fA-F]+)\)", text_of("smu7_ppsmc.h"))}
xfer = defines(where("smu_ucode_xfer_vi.h"))
pkt = defines(where("tonga_sdma_pkt_open.h"))
vid = defines(where("vid.h"))
smu7_h = defines(where("smu7.h"))
smu7_smumgr_h = defines(where("smu7_smumgr.h"))
amd_shared = defines(where("amd_shared.h"))
ivsrc = defines(where("ivsrcid_vislands30.h"))
doorbell_h = text_of("amdgpu_doorbell.h")
ib_c = text_of("amdgpu_ib.c")
drv_c = text_of("amdgpu_drv.c")
def c_function(text, name):
    # A function's body in a C file (from its name to the next line that
    # is a lone closing brace).
    at = text.index(name + "(")
    return text[at:text.index("\n}\n", at)]

hdp_flush_c = c_function(sdma_c, "static void sdma_v3_0_ring_emit_hdp_flush")
smu74_h = re.sub(r"/\*.*?\*/", "", text_of("smu74.h"), flags=re.S)
xfer_text = re.sub(r"/\*.*?\*/", "", text_of("smu_ucode_xfer_vi.h"), flags=re.S)

def c_struct_offset(text, struct, field):
    # A field's offset in a structure of uint8_t, uint16_t and uint32_t
    # fields and arrays of them, each aligned to its size (as the host's
    # compiler lays them out); `size` the whole, rounded to the largest.
    m = re.search(r"struct\s+%s\s*\{(.*?)\};" % struct, text, re.S)
    body = m.group(1)
    body = re.sub(r"#else.*?#endif", "", body, flags=re.S)
    body = re.sub(r"#\w+[^\n]*", "", body)
    at = 0
    widest = 1
    for kind, name, count in re.findall(r"(uint8_t|uint16_t|uint32_t)\s+(\w+)\s*(?:\[(\w+)\])?\s*;", body):
        size = {"uint8_t": 1, "uint16_t": 2, "uint32_t": 4}[kind]
        widest = max(widest, size)
        at = (at + size - 1) // size * size
        if name == field:
            return at
        n = 1 if not count else (int(count, 0) if count[0].isdigit() else xfer[count])
        at += size * n
    if field == "size":
        return (at + widest - 1) // widest * widest
    return None

entry_size = c_struct_offset(xfer_text, "SMU_Entry", "size")
toc_m = re.search(r"struct\s+SMU_DRAMData_TOC\s*\{(.*?)\};", xfer_text, re.S)
toc_size = 8 + entry_size * xfer["SMU_MAX_ENTRIES"] if toc_m and "struct SMU_Entry entry[SMU_MAX_ENTRIES]" in toc_m.group(1) else None
golden_rows = golden(sdma_c, "golden_settings_polaris10_a11")
LOADED_LINUX = {
    "SMU7_FIRMWARE_HEADER_LOCATION": smu7_h.get("SMU7_FIRMWARE_HEADER_LOCATION"),
    "SMU74_Firmware_Header__Version": c_struct_offset(smu74_h, "SMU74_Firmware_Header", "Version"),
    "SMU74_Firmware_Header__SoftRegisters": c_struct_offset(smu74_h, "SMU74_Firmware_Header", "SoftRegisters"),
    "SMU74_SoftRegisters__UcodeLoadStatus": c_struct_offset(smu74_h, "SMU74_SoftRegisters", "UcodeLoadStatus"),
    "SMC_RAM_END": smu7_smumgr_h.get("SMC_RAM_END"),
    "AMD_MAX_USEC_TIMEOUT": amd_shared.get("AMD_MAX_USEC_TIMEOUT") if "hwmgr->usec_timeout = AMD_MAX_USEC_TIMEOUT;" in text_of("hwmgr.c") else None,
    "TEST_TRIGGER": int(re.search(r"PPSMC_MSG_Test, (0x[0-9a-fA-F]+), NULL", smu7_c).group(1), 0),
    "JUMP_ON_START": int.from_bytes(bytes(int(x, 0) for x in re.search(r"static const unsigned char data\[4\] = \{([^}]*)\}", smu7_c).group(1).split(",")), "big"),
    "SMC_HEADER__ucode_start_addr": ucode_offset("smc_firmware_header_v1_0", "ucode_start_addr"),
    "SMU_Entry__size": entry_size,
    "SMU_DRAMData_TOC__size": toc_size,
    "HEADER_BUFFER_BYTES": ((toc_size or 0) // 4096 + 1) * 4096 if "((sizeof(struct SMU_DRAMData_TOC) / 4096) + 1) * 4096" in smu7_c else None,
    "HEADER__ucode_feature_version": ucode_offset("sdma_firmware_header_v1_0", "ucode_feature_version") if ucode_offset("sdma_firmware_header_v1_0", "ucode_feature_version") == ucode_offset("gfx_firmware_header_v1_0", "ucode_feature_version") else None,
    "BURST_NOP_FEATURE": int(re.search(r"feature_version >= (\d+)\)\s*\n\s*adev->sdma.instance\[i\].burst_nop = true", sdma_c).group(1)),
    "POLL_HDP_FLUSH": int(re.search(r"SDMA_PKT_POLL_REGMEM_HEADER_HDP_FLUSH\((\d+)\)", hdp_flush_c).group(1)),
    "POLL_FUNC_EQUAL": int(re.search(r"SDMA_PKT_POLL_REGMEM_HEADER_FUNC\((\d+)\)", hdp_flush_c).group(1)),
    "POLL_RETRY_COUNT": int(re.search(r"SDMA_PKT_POLL_REGMEM_DW5_RETRY_COUNT\((0x[0-9a-fA-F]+)\)", hdp_flush_c).group(1), 0),
    "POLL_INTERVAL": int(re.search(r"SDMA_PKT_POLL_REGMEM_DW5_INTERVAL\((\d+)\)", hdp_flush_c).group(1)),
    "SRBM_WRITE_BYTES": int(re.search(r"SDMA_PKT_SRBM_WRITE_HEADER_BYTE_EN\((0x[0-9a-fA-F]+)\)", sdma_c).group(1), 0),
    "IB_BASE_ALIGN": int(re.search(r"lower_32_bits\(ib->gpu_addr\) & (0x[0-9a-fA-F]+)\);", sdma_c).group(1), 0),
    "TILING_FROM_ADDRESS": int(re.search(r"gb_addr_config & (0x[0-9a-fA-F]+)\);", sdma_c).group(1), 0),
    "PHASE_QUANTUM": int(re.search(r"uint amdgpu_sdma_phase_quantum = (\d+);", drv_c).group(1)),
    "RING_ALIGN": int(re.search(r"static const struct amdgpu_ring_funcs sdma_v3_0_ring_funcs = \{.*?\.align_mask = (0x[0-9a-fA-F]+),", sdma_c, re.S).group(1), 0) + 1,
    "IB_END_ALIGN": int(re.search(r"\(2 - lower_32_bits\(ring->wptr\)\) & (\d+)\);", sdma_c).group(1)) + 1,
    "AMDGPU_DOORBELL_sDMA_ENGINE0": int(re.search(r"AMDGPU_DOORBELL_sDMA_ENGINE0\s*=\s*(0x[0-9A-Fa-f]+)", doorbell_h).group(1), 0),
    "AMDGPU_DOORBELL_sDMA_ENGINE1": int(re.search(r"AMDGPU_DOORBELL_sDMA_ENGINE1\s*=\s*(0x[0-9A-Fa-f]+)", doorbell_h).group(1), 0),
    "VISLANDS30_IV_SRCID_SDMA_TRAP": ivsrc.get("VISLANDS30_IV_SRCID_SDMA_TRAP"),
    "TEST_BEFORE": int(re.search(r"tmp = (0x[0-9A-Fa-f]+);\s*\n\s*adev->wb.wb\[index\] = cpu_to_le32\(tmp\);\s*\n\s*\n?\s*r = amdgpu_ring_alloc", sdma_c).group(1), 0),
    "TEST_WRITTEN": int(re.search(r"amdgpu_ring_write\(ring, (0x[0-9A-Fa-f]+)\);\s*\n\s*amdgpu_ring_commit\(ring\);", sdma_c).group(1), 0),
    "IB_TEST_TIMEOUT_MS": int(re.search(r"#define AMDGPU_IB_TEST_TIMEOUT\s+msecs_to_jiffies\((\d+)\)", ib_c).group(1)),
    "IB_BYTES": int(re.search(r"amdgpu_ib_get\(adev, NULL, (\d+),\s*AMDGPU_IB_POOL_DIRECT, &ib\);", sdma_c).group(1)),
    "SDMA1_REGISTER_OFFSET": vid.get("SDMA1_REGISTER_OFFSET"),
}
for name in list(pkt):
    if name.startswith("SDMA_OP_") or name.startswith("SDMA_SUBOP_") or name.startswith("SDMA_PKT_"):
        LOADED_LINUX.setdefault(name, pkt[name])
for name, value in ppsmc.items():
    LOADED_LINUX.setdefault(name, value)
for name, value in xfer.items():
    if name.startswith("UCODE_") or name.startswith("SMU_"):
        LOADED_LINUX.setdefault(name, value)
# (Written as products, held below.)
LOADED_PRODUCTS = {"SMU_BUFFER_BYTES", "SDMA_RING_BYTES"}
# (FILL_DWORDS: Mesa 24.0.0's radv_sdma_fill_buffer's fill_size, no
# Linux file's: sdma_v3_0 tells the fill nothing of its size.)
LOADED_OWN = {"MARK", "LIST_AT", "SMU_BUFFER_AT", "TRIAL_BYTES", "FILL_VALUE", "FILL_DWORDS", "RECORD", "RPTR_SLOT", "WPTR_SLOT", "FENCE_SLOT",
              "RING_TEST_AT", "IB_TEST_AT", "IB_TEST", "IB_FILL", "IB_COPY", "KEPT", "TRAPS", "NONE", "IB_VMID", "CLOCK_LOOKS"}
# ---- F1's AVFS levels (polaris10_avfs_event_mgr): the numbers.
p10_plain = re.sub(r"/\*.*?\*/", "", p10_c, flags=re.S)
discrete_h = re.sub(r"/\*.*?\*/", "", text_of("smu74_discrete.h"), flags=re.S)
discrete_h = re.sub(r"//[^\n]*", "", discrete_h)
smu74_plain = re.sub(r"//[^\n]*", "", smu74_h)
PACKED_TEXT = smu74_plain + "\n" + discrete_h
PACKED_DEFINES = {}
for m in re.finditer(r"#define\s+(\w+)\s+(\w+)", PACKED_TEXT):
    PACKED_DEFINES.setdefault(m.group(1), m.group(2))
PRIMITIVES = {"uint8_t": 1, "int8_t": 1, "uint16_t": 2, "int16_t": 2, "uint32_t": 4, "int32_t": 4}
TYPEDEFS = {m.group(2): m.group(1) for m in re.finditer(r"typedef\s+(\w+)\s+(\w+)\s*;", PACKED_TEXT)}
TYPEDEFS.update({m.group(2): m.group(1) for m in re.finditer(r"typedef\s+struct\s+(\w+)\s+(\w+)\s*;", PACKED_TEXT)})

def packed_number(item):
    # An array's count: a number, or a define (of a define) of one.
    while not re.match(r"\d+$|0x[0-9a-fA-F]+$", item):
        item = PACKED_DEFINES[item]
    return int(item, 0)

def packed_fields(struct):
    # The fields of `struct NAME { ... };` as (type, name, count), and
    # whether the structure lies where #pragma pack(push, 1) holds.
    m = re.search(r"struct\s+%s\s*\{(.*?)\};" % struct, PACKED_TEXT, re.S)
    before = PACKED_TEXT[:m.start()]
    packed = before.count("#pragma pack(push, 1)") > before.count("#pragma pack(pop)")
    out = []
    for kind, name, dims in re.findall(r"(\w+)\s+(\w+)\s*((?:\[\s*\w+\s*\]\s*)*);", m.group(1)):
        count = 1
        for d in re.findall(r"\[\s*(\w+)\s*\]", dims):
            count *= packed_number(d)
        out.append((kind, name, count))
    return out, packed

PACKED_ALL = [True]
def packed_widths(kind):
    # The bytes of each primitive field of one `kind`, flattened in order.
    # (`typedef struct NAME NAME;` names the structure itself.)
    while kind in TYPEDEFS and TYPEDEFS[kind] != kind:
        kind = TYPEDEFS[kind]
    if kind in PRIMITIVES:
        return [PRIMITIVES[kind]]
    fields, packed = packed_fields(kind)
    PACKED_ALL[0] = PACKED_ALL[0] and packed
    out = []
    for sub, name, count in fields:
        out += packed_widths(sub) * count
    return out

def packed_offset(struct, field):
    fields, packed = packed_fields(struct)
    PACKED_ALL[0] = PACKED_ALL[0] and packed
    at = 0
    for kind, name, count in fields:
        if name == field:
            return at
        at += sum(packed_widths(kind)) * count
    return None

def c_values(name):
    # A table's initializer in polaris10_smumgr.c, its numbers in order.
    body = re.search(r"%s(?:\[\d+\])?\s*=\s*\{(.*?)\};" % name, p10_plain, re.S).group(1)
    return [int(x, 0) for x in re.findall(r"0x[0-9a-fA-F]+|\d+", body)]

setup_c = c_function(p10_plain, "static int polaris10_setup_graphics_level_structure")
event_c = c_function(p10_plain, "static int polaris10_avfs_event_mgr")
btc_c = c_function(p10_plain, "static int polaris10_perform_btc")
start_c = c_function(p10_plain, "static int polaris10_start_smu")
graphics_widths = packed_widths("SMU74_Discrete_GraphicsLevel")
memory_widths = packed_widths("SMU74_Discrete_MemoryLevel")
linux_graphics = c_values("avfs_graphics_level_polaris10")
linux_memory = c_values("avfs_memory_level_polaris10")
linux_levels = int(re.search(r"avfs_graphics_level_polaris10\[(\d+)\]", p10_plain).group(1))
pieces = re.findall(r"offsetof\(SMU74_Discrete_DpmTable, (\w+)\)", setup_c)
# The pieces' bytes as Linux copies them: a uint32_t, the levels' table,
# the memory level, the u16.
piece_bytes = {"VRConfig": 4 if "(uint8_t *)&vr_config, sizeof(uint32_t)" in setup_c else None,
               "GraphicsLevel": linux_levels * sum(graphics_widths) if "graphics_level_size = sizeof(avfs_graphics_level_polaris10);" in setup_c else None,
               "MemoryLevel": sum(memory_widths) if "sizeof(avfs_memory_level_polaris10)" in setup_c else None,
               "BootMVdd": 2 if "uint16_t u16_boot_mvdd;" in setup_c and "sizeof(u16_boot_mvdd)" in setup_c else None}
LOADED_LINUX.update({
    "SMU74_Firmware_Header__DpmTable": c_struct_offset(smu74_h, "SMU74_Firmware_Header", "DpmTable") if "SMU7_FIRMWARE_HEADER_LOCATION + offsetof(SMU74_Firmware_Header, DpmTable)" in setup_c else None,
    "SMU74_Discrete_DpmTable__VRConfig": packed_offset("SMU74_Discrete_DpmTable", "VRConfig"),
    "SMU74_Discrete_DpmTable__GraphicsLevel": packed_offset("SMU74_Discrete_DpmTable", "GraphicsLevel"),
    "SMU74_Discrete_DpmTable__MemoryLevel": packed_offset("SMU74_Discrete_DpmTable", "MemoryLevel"),
    "SMU74_Discrete_DpmTable__BootMVdd": packed_offset("SMU74_Discrete_DpmTable", "BootMVdd"),
    "AVFS_VR_CONFIG": int(re.search(r"vr_config = (0x[0-9a-fA-F]+);", setup_c).group(1), 0),
    "AVFS_BOOT_MVDD": int(re.search(r"u16_boot_mvdd = PP_HOST_TO_SMC_US\((\d+) \* VOLTAGE_SCALE\);", setup_c).group(1)),
    "VOLTAGE_SCALE": defines(where("hwmgr.h")).get("VOLTAGE_SCALE"),
    "AVFS_WORDS": sum(((piece_bytes[x] or 0) + 3) // 4 for x in pieces) if len(pieces) == 4 else None,
    "AVFS_LARGEST": max((piece_bytes[x] or 0) for x in pieces) if pieces else None,
    # haltEngines' idle waits (gfx_v8_0_is_idle, gfx_v8_0_rlc_is_idle).
    "IDLE_STATUS2": int(re.search(r"RREG32\(mmGRBM_STATUS2\) != (0x[0-9a-fA-F]+)\)", re.sub(r"/\*.*?\*/", "", gfx_c, flags=re.S)).group(1), 0),
})

loaded_names = {}
for name, value, inside in constants(loaded_text):
    loaded_names[name] = value
    if name in LOADED_OWN or name in LOADED_PRODUCTS:
        continue
    if name in LOADED_LINUX:
        hold(name, value, LOADED_LINUX[name])
    elif "__" in name:
        hold(name, value, masks.get(name + "_MASK"))
    else:
        hold(name, value, regs.get("mm" + name))
# The constants written as sums: the SMC's working memory (smu7_init), the
# ring's bytes (the 1024 words sdma_v3_0_sw_init asks, 4 bytes each, times
# amdgpu_sched_hw_submission), the load mask (smu7_request_smu_load_fw's
# fw_to_load past Topaz), the places in the driver's part of the aperture.
smu_buffer = re.search(r"smu_data->smu_buffer.data_size = (\d+)\*(\d+);", smu7_c)
hold("SMU_BUFFER_BYTES is smu7_init's", int(re.search(r"pub const SMU_BUFFER_BYTES: usize = (\d+) \* (\d+)", loaded_text).group(1)) * 4096, int(smu_buffer.group(1)) * int(smu_buffer.group(2)))
ring_words = int(re.search(r"r = amdgpu_ring_init\(adev, ring, (\d+), &adev->sdma.trap_irq,", sdma_c).group(1))
submissions = int(re.search(r"int amdgpu_sched_hw_submission = (\d+);", drv_c).group(1))
mine = re.search(r"pub const SDMA_RING_BYTES: usize = (\d+) \* (\d+) \* (\d+)", loaded_text)
hold("SDMA_RING_BYTES is amdgpu_ring_init's for 1024 words", int(mine.group(1)) * int(mine.group(2)) * int(mine.group(3)), 1 << (ring_words * 4 * submissions - 1).bit_length())
fw_to_load = re.search(r"if \(hwmgr->chip_id > CHIP_TOPAZ\) \{.*?fw_to_load = (.*?);", smu7_c, re.S).group(1)
linux_mask = sum(xfer[name] for name in re.findall(r"UCODE_ID_\w+_MASK", fw_to_load))
code_mask = sum(loaded_names.get(name, 0) for name in re.findall(r"UCODE_ID_\w+_MASK", re.search(r"pub const LOAD_MASK: usize = ([^\n]*)", loaded_text).group(1)))
hold("LOAD_MASK is smu7_request_smu_load_fw's", code_mask, linux_mask)
fill_at = loaded_names["LIST_AT"] + loaded_names["HEADER_BUFFER_BYTES"] + int(smu_buffer.group(1)) * int(smu_buffer.group(2))
proved = 1
for factor in re.search(r"pub const PROVED: usize = ([\d *]+)", engines_text).group(1).split("*"):
    proved *= int(factor)
hold("the SMC's list after the GART's table and the default page", int(loaded_names["LIST_AT"] >= LINUX["GART_BYTES"] // LINUX["AMDGPU_GPU_PAGE_SIZE"] * LINUX["ENTRY_BYTES"] + LINUX["AMDGPU_GPU_PAGE_SIZE"]), 1)
hold("the SMC's working memory after its list", int(loaded_names["SMU_BUFFER_AT"] >= loaded_names["LIST_AT"] + loaded_names["HEADER_BUFFER_BYTES"]), 1)
hold("the fill's and the copy's pages within what M1 proved", int(fill_at + 3 * 4096 <= proved and re.search(r"pub const FILL_AT: usize = LIST_AT \+ HEADER_BUFFER_BYTES \+ SMU_BUFFER_BYTES", loaded_text) is not None), 1)
# The copy engines' golden table, row for row in Linux's order.
golden_items = items(loaded_text, "GOLDEN_COPY_WORDS")
code_golden = [item_number(x) for x in golden_items]
hold("the copy engines' golden rows, as many", len(code_golden), len(golden_rows))
for k in range(min(len(code_golden), len(golden_rows))):
    hold("the copy engines' golden word %d" % k, code_golden[k], resolve(golden_rows[k]))
    if k % 3 == 0:
        named_as(golden_items[k], golden_rows[k], "the copy engines' golden word %d" % k)
# F2's coarse clock gating rows: golden_settings_polaris10_a11's rows of
# RLC_CGCG_CGLS_CTRL and RLC_CGCG_CGLS_CTRL_3D, row for row in its order.
gfx_rows = golden(gfx_c, "golden_settings_polaris10_a11")
gating_rows = []
for k in range(0, len(gfx_rows), 3):
    if gfx_rows[k] in ("mmRLC_CGCG_CGLS_CTRL", "mmRLC_CGCG_CGLS_CTRL_3D"):
        gating_rows += gfx_rows[k:k + 3]
gating_items = items(loaded_text, "CLOCK_GATING_OFF")
code_gating = [item_number(x) for x in gating_items]
hold("the coarse clock gating's golden rows, as many", len(code_gating), 6 if len(gating_rows) == 6 else -1)
for k in range(min(len(code_gating), len(gating_rows))):
    hold("the coarse clock gating's golden word %d" % k, code_gating[k], resolve(gating_rows[k]))
    if k % 3 == 0:
        named_as(gating_items[k], gating_rows[k], "the coarse clock gating's golden word %d" % k)
# The list's order (smu7_request_smu_load_fw) and each kind's file
# (gpu_engines.mlx's FILES: pfp, me, ce, mec, rlc, sdma, sdma1).
order = re.findall(r"smu7_populate_single_firmware_entry\(hwmgr,\s*(UCODE_ID_\w+), &toc->entry", smu7_c)
if "UCODE_ID_MEC_STORAGE" in order:
    order.remove("UCODE_ID_MEC_STORAGE")  # (a guest's virtual function only)
code_kinds = re.search(r"pub const LIST_KINDS = \[_\]usize\{([^}]*)\}", loaded_text).group(1).replace(" ", "").split(",")
hold("the list's kinds, as many", len(code_kinds), len(order))
for k in range(min(len(code_kinds), len(order))):
    hold("the list's entry %d is %s" % (k, order[k]), loaded_names.get(code_kinds[k], -1), xfer[order[k]])
kind_file = {"UCODE_ID_RLC_G": "rlc", "UCODE_ID_CP_CE": "ce", "UCODE_ID_CP_PFP": "pfp", "UCODE_ID_CP_ME": "me", "UCODE_ID_CP_MEC": "mec",
             "UCODE_ID_CP_MEC_JT1": "mec", "UCODE_ID_CP_MEC_JT2": "mec", "UCODE_ID_SDMA0": "sdma", "UCODE_ID_SDMA1": "sdma1"}
files_of = [re.sub(r"polaris10_(\w+?)(_2)?\.bin", r"\1", n) for n in names]
code_files = [int(x) for x in re.search(r"pub const LIST_FILES = \[_\]usize\{([^}]*)\}", loaded_text).group(1).replace(" ", "").split(",")]
for k in range(min(len(code_files), len(order))):
    hold("the list's entry %d's file is polaris10_%s" % (k, kind_file[order[k]]), int(files_of[code_files[k]] == kind_file[order[k]]), 1)
# The copies' order: enum AMDGPU_UCODE_ID's.
enum_body = re.search(r"enum AMDGPU_UCODE_ID \{(.*?)\};", ucode_h, re.S).group(1)
enum_order = re.findall(r"AMDGPU_UCODE_ID_(\w+)", enum_body)
file_enum = {"sdma": "SDMA0", "sdma1": "SDMA1", "ce": "CP_CE", "pfp": "CP_PFP", "me": "CP_ME", "mec": "CP_MEC1", "rlc": "RLC_G"}
code_copies = [int(x) for x in re.search(r"pub const COPY_ORDER = \[_\]usize\{([^}]*)\}", loaded_text).group(1).replace(" ", "").split(",")]
positions = [enum_order.index(file_enum[files_of[k]]) for k in code_copies]
hold("the copies in the order of enum AMDGPU_UCODE_ID", int(positions == sorted(positions) and len(code_copies) == 7), 1)
hold("MEC2's room between MEC's jump table and RLC (enum AMDGPU_UCODE_ID)", int(enum_order.index("CP_MEC1") < enum_order.index("CP_MEC2") < enum_order.index("RLC_G")), 1)
# The unhalt flag on RLC's and MEC's entries alone (smu7_populate_single_firmware_entry).
hold("the unhalt flag's engines", int(re.search(r"if \(\(fw_type == UCODE_ID_RLC_G\)\s*\|\| \(fw_type == UCODE_ID_CP_MEC\)\)\s*entry->flags = 1;", smu7_c) is not None and "kind == UCODE_ID_RLC_G || kind == UCODE_ID_CP_MEC { UCODE_FLAG_UNHALT_MASK }" in loaded_text), 1)
# No register these steps write is the display's (engine 1's as engine
# 0's + 0x200 as well).
written = set(re.findall(r"\b(?:put\(e, l,|wr\(e,|regField\(e,) (?:engines\.)?(\w+)", loaded_text))
for name in sorted(written):
    number = loaded_names.get(name, engine_names.get(name))
    if number is None:
        continue
    for at in (number, number + 0x200 if name.startswith("SDMA0") else number):
        in_display = any(runs[k] <= at <= runs[k + 1] for k in range(0, len(runs), 2))
        hold("%s (%#x) written by stage 3 or 4 is no register of the display's" % (name, at), int(in_display), 0)
# ---- F1's AVFS levels: the tables, the copies, the words, and what in
# Linux's source decides that they are written.
avfs_before = held
avfs_bad_before = bad
hold("the SMC's table and its levels lie where #pragma pack(push, 1) holds", int(PACKED_ALL[0]), 1)
hold("the graphics level's field widths (SMU74_Discrete_GraphicsLevel, SMU_SclkSetting within)", int([item_number(x) for x in items(loaded_text, "AVFS_GRAPHICS_FIELDS")] == graphics_widths), 1)
hold("the memory level's field widths (SMU74_Discrete_MemoryLevel)", int([item_number(x) for x in items(loaded_text, "AVFS_MEMORY_FIELDS")] == memory_widths), 1)
code_graphics = [item_number(x) for x in items(loaded_text, "AVFS_GRAPHICS_LEVELS")]
code_memory_level = [item_number(x) for x in items(loaded_text, "AVFS_MEMORY_LEVEL")]
hold("avfs_graphics_level_polaris10's values, as many (8 levels of their fields)", len(code_graphics), len(linux_graphics))
hold("avfs_graphics_level_polaris10 has a value for every field of its levels", len(linux_graphics), linux_levels * len(graphics_widths))
for k in range(min(len(code_graphics), len(linux_graphics))):
    hold("avfs_graphics_level_polaris10's value %d" % k, code_graphics[k], linux_graphics[k])
hold("avfs_memory_level_polaris10's values, as many", len(code_memory_level), len(linux_memory))
hold("avfs_memory_level_polaris10 has a value for every field", len(linux_memory), len(memory_widths))
for k in range(min(len(code_memory_level), len(linux_memory))):
    hold("avfs_memory_level_polaris10's value %d" % k, code_memory_level[k], linux_memory[k])
hold("the line's count of graphics levels is the table's", int("AVFS_GRAPHICS_LEVELS.length / AVFS_GRAPHICS_FIELDS.length" in loaded_text and len(code_graphics) // max(1, len(graphics_widths)) == linux_levels), 1)
hold("the copies in polaris10_setup_graphics_level_structure's order (VRConfig, GraphicsLevel, MemoryLevel, BootMVdd)", int(items(loaded_text, "AVFS_PLACES") == ["SMU74_Discrete_DpmTable__" + x for x in pieces] and pieces == ["VRConfig", "GraphicsLevel", "MemoryLevel", "BootMVdd"]), 1)
hold("each piece's bytes: VRConfig a uint32_t, the levels' table, the memory level, the u16 boot MVDD", int(None not in piece_bytes.values()), 1)
hold("PP_HOST_TO_SMC_US is big-endian (the boot MVDD's bytes the most significant first)", int(re.search(r"#define PP_HOST_TO_SMC_US\(X\) cpu_to_be16\(X\)", text_of("pp_endian.h")) is not None and "into.*[0] = @intCast(u8, (mvdd >> 8) & 0xFF)" in loaded_text), 1)
hold("the table's place read as smu7_read_smc_sram_dword reads it", int("smu7_read_smc_sram_dword(hwmgr,\n\t\t\t\tSMU7_FIRMWARE_HEADER_LOCATION + offsetof(SMU74_Firmware_Header, DpmTable)" in setup_c and "const table = sram(e, SMU7_FIRMWARE_HEADER_LOCATION + SMU74_Firmware_Header__DpmTable)" in loaded_text), 1)
copy_c = c_function(smu7_c, "int smu7_copy_bytes_to_smc")
address_c = c_function(smu7_c, "static int smu7_set_smc_sram_address")
hold("smu7_copy_bytes_to_smc writes four bytes the first the most significant, a short end into its word's top", int("data = src[0] * 0x1000000 + src[1] * 0x10000 + src[2] * 0x100 + src[3];" in copy_c and "extra_shift = 8 * (4 - byte_count);" in copy_c and "data <<= extra_shift;" in copy_c and "data |= (original_data & ~((~0UL) << extra_shift));" in copy_c and "const shift = 8 * (4 - (bytes.length - at))" in loaded_text), 1)
hold("smu7_copy_bytes_to_smc keeps the low bytes of a short end's word as the card holds them (data |= original & ~(~0 << shift))", int("data |= (original_data & ~((~0UL) << extra_shift));" in copy_c and "| (original & ((@intCast(usize, 1) << @intCast(u6, shift)) - 1))" in loaded_text), 1)
hold("its address checks: four bytes aligned, the bytes below the limit (0x40000)", int("(0 == (3 & smc_start_address))" in copy_c and "(limit > (smc_start_address + byte_count))" in copy_c and setup_c.count("0x40000") == 5 and "table & 3 == 0" in loaded_text and ">= SMC_RAM_END { fits = false }" in loaded_text), 1)
hold("a word chosen as smu7_set_smc_sram_address chooses it (the index, the auto increment off)", int("cgs_write_register(hwmgr->device, mmSMC_IND_INDEX_11, smc_addr);" in address_c and "PHM_WRITE_FIELD(hwmgr->device, SMC_IND_ACCESS_CNTL, AUTO_INCREMENT_IND_11, 0);" in address_c), 1)
# The words those copies give the table on the user's card, as tests/500
# writes them out (the host's structures little-endian, each four bytes
# read the first the most significant).
def laid(widths, values):
    out = b""
    for k, v in enumerate(values):
        out += v.to_bytes(widths[k % len(widths)], "little")
    return out
image_bytes = LOADED_LINUX["AVFS_VR_CONFIG"].to_bytes(4, "little") + laid(graphics_widths, linux_graphics) + laid(memory_widths, linux_memory)
linux_words = [int.from_bytes(image_bytes[i:i + 4], "big") for i in range(0, len(image_bytes), 4)]
test500 = open(os.path.join(here, "..", "..", "..", "tests", "500_gpu_engines_firmware_runtime.mlx")).read()
test_words = [int(x, 0) for x in re.search(r"const LEVEL_WORDS = \[_\]usize\{([^}]*)\}", test500).group(1).replace("\n", " ").split(",") if x.strip()]
hold("tests/500's words, as many", len(test_words), len(linux_words))
for k in range(min(len(test_words), len(linux_words))):
    hold("tests/500's word %d is smu7_copy_bytes_to_smc's" % k, test_words[k], linux_words[k])
with open(os.path.join(firmware_dir, "polaris10_k_smc.bin"), "rb") as f:
    smc_file = f.read()
smc_payload = smc_file[int.from_bytes(smc_file[24:28], "little"):]
hold("tests/500's table is polaris10_k_smc.bin's DpmTable word", int(re.search(r"const TABLE: usize = (0x[0-9A-F]+)", test500).group(1), 0), int.from_bytes(smc_payload[52:56], "little"))
hold("tests/500's boot MVDD is 1300 mV times VOLTAGE_SCALE", int("0x14500000 | (payloadWord(TABLE + 1592) & 0xFFFF)" in test500), int(LOADED_LINUX["AVFS_BOOT_MVDD"] * LOADED_LINUX["VOLTAGE_SCALE"] == 0x1450))
# What decides that the levels are written on this card at every start.
feature_mask = int(re.search(r"uint amdgpu_pp_feature_mask = (0x[0-9a-fA-F]+);", drv_c).group(1), 0)
avfs_mask = int(re.search(r"PP_AVFS_MASK = (0x[0-9a-fA-F]+),", text_of("amd_shared.h")).group(1), 0)
hold("the module's default feature mask has PP_AVFS_MASK", int(feature_mask & avfs_mask != 0), 1)
hold("neither hwmgr_early_init nor the device's start takes PP_AVFS_MASK out", int("PP_AVFS_MASK" not in c_function(text_of("hwmgr.c"), "int hwmgr_early_init") and "PP_AVFS_MASK" not in text_of("amdgpu_device.c")), 1)
hold("smu7_init: AVFS supported when the fuse says so and the mask has it", int(re.search(r"if \(smum_is_hw_avfs_present\(hwmgr\) &&\s*\(hwmgr->feature_mask & PP_AVFS_MASK\)\)\s*hwmgr->avfs_supported = true;", c_function(smu7_c, "int smu7_init")) is not None), 1)
hold("the fuse is bit 0 of SMU_EFUSE_0 + 49 * 4 (polaris10_is_hw_avfs_present)", int("efuse &= 0x00000001;" in c_function(p10_plain, "static bool polaris10_is_hw_avfs_present")), 1)
branch = start_c.find("if (!smu7_is_smc_ram_running(hwmgr) && hwmgr->not_vf) {")
order = [start_c.find(x) for x in ("polaris10_start_smu_in_protection_mode(hwmgr);", "if (result != 0)", "\t\tpolaris10_avfs_event_mgr(hwmgr);\n\t}", "offsetof(SMU74_Firmware_Header, SoftRegisters)", "result = smu7_request_smu_load_fw(hwmgr);")]
hold("polaris10_start_smu: the event manager inside its branch for an SMC not running, right after a start that passed, its result not looked at, then (outside) the load", int(branch >= 0 and all(x > branch for x in order) and order == sorted(order)), 1)
hold("the event manager: nothing without AVFS, then the four copies; the power virus only with avfs_btc_param above 1", int(event_c.find("if (!hwmgr->avfs_supported)\n\t\treturn 0;") < event_c.find("polaris10_setup_graphics_level_structure(hwmgr)") < event_c.find("if (smu_data->avfs_btc_param > 1) {") < event_c.find("smu7_setup_pwr_virus(hwmgr)")), 1)
hold("PerformBtc only with avfs_btc_param not 0", int(btc_c.find("if (0 != smu_data->avfs_btc_param) {") < btc_c.find("PPSMC_MSG_PerformBtc") and btc_c.find("if (0 != smu_data->avfs_btc_param) {") >= 0), 1)
hold("avfs_btc_param is never set (its structure made zero by kzalloc)", int(not any(re.search(r"avfs_btc_param\s*=[^=]", text_of(name)) for name in ("polaris10_smumgr.c", "smu7_smumgr.c", "smu7_smumgr.h", "hwmgr.c", "amd_powerplay.c", "smu7_hwmgr.c")) and "smu_data = kzalloc(sizeof(struct polaris10_smumgr), GFP_KERNEL);" in p10_plain), 1)
hold("F1 sends no PerformBtc", int("message(e, l, PPSMC_MSG_PerformBtc" not in loaded_text), 1)
hold("tests/500's PERFORM_BTC is smu7_ppsmc.h's PPSMC_MSG_PerformBtc", int(re.search(r"const PERFORM_BTC: usize = (0x[0-9A-Fa-f]+)", test500).group(1), 0), int(re.search(r"#define PPSMC_MSG_PerformBtc\s+\(\(uint16_t\)\s*(0x[0-9A-Fa-f]+)\)", text_of("smu7_ppsmc.h")).group(1), 0))
hold("the SMC is started by the firmware load, not behind the dpm switch (pp_dpm_load_fw, amdgpu_pm_load_smu_firmware, amdgpu_device_fw_loading; hwmgr_hw_init, the switch's, starts nothing)", int("hwmgr->smumgr_funcs->start_smu(hwmgr)" in c_function(text_of("amd_powerplay.c"), "static int pp_dpm_load_fw") and "pp_funcs->load_firmware(adev->powerplay.pp_handle);" in c_function(text_of("amdgpu_dpm.c"), "int amdgpu_pm_load_smu_firmware") and "amdgpu_dpm" not in c_function(text_of("amdgpu_dpm.c"), "int amdgpu_pm_load_smu_firmware").replace("amdgpu_dpm_", "") and re.search(r"if \(!amdgpu_sriov_vf\(adev\) \|\| adev->asic_type == CHIP_TONGA\)\s*r = amdgpu_pm_load_smu_firmware\(adev, &smu_version\);", c_function(text_of("amdgpu_device.c"), "static int amdgpu_device_fw_loading")) is not None and "start_smu" not in c_function(text_of("hwmgr.c"), "int hwmgr_hw_init") and "amdgpu_dpm" in c_function(text_of("hwmgr.c"), "int hwmgr_hw_init")), 1)
hold("F1 writes the levels only after a start of its own, with the fuse", int("if why.length == 0 && !l.*.running && f.*.fuse & 1 != 0 { why = defaultLevels(e, l, payload, &value) }" in loaded_text), 1)
print("F1's AVFS levels: %d numbers and facts of gpu_smc_sdma.mlx and tests/500 held against Linux's files, %d wrong" % (held - avfs_before, bad - avfs_bad_before))
# The clocks the card runs at (clocksNow): the two questions are the ones
# smu7_read_sensor asks for the engine's and the memory's clock (their
# numbers are held by name above), a question is sent as
# smu7_send_msg_to_smc sends one (the answer cleared, then the message),
# its value read where smu7_get_argument reads it, and the kernel's code
# asks them nowhere but there.
sensor_c = c_function(text_of("smu7_hwmgr.c"), "static int smu7_read_sensor")
hold("smu7_read_sensor asks GetSclkFrequency for the engine clock and GetMclkFrequency for the memory clock", int(re.search(r"case AMDGPU_PP_SENSOR_GFX_SCLK:\s*smum_send_msg_to_smc\(hwmgr, PPSMC_MSG_API_GetSclkFrequency, &sclk\);", sensor_c) is not None and re.search(r"case AMDGPU_PP_SENSOR_GFX_MCLK:\s*smum_send_msg_to_smc\(hwmgr, PPSMC_MSG_API_GetMclkFrequency, &mclk\);", sensor_c) is not None), 1)
send_c = c_function(text_of("smu7_smumgr.c"), "int smu7_send_msg_to_smc")
hold("smu7_send_msg_to_smc clears the answer, then writes the message", int(0 <= send_c.find("cgs_write_register(hwmgr->device, mmSMC_RESP_0, 0);") < send_c.find("cgs_write_register(hwmgr->device, mmSMC_MESSAGE_0, msg);")), 1)
hold("smu7_get_argument reads SMC_MSG_ARG_0", int("return cgs_read_register(hwmgr->device, mmSMC_MSG_ARG_0);" in c_function(text_of("smu7_smumgr.c"), "uint32_t smu7_get_argument")), 1)
ask_text = loaded_text[loaded_text.index("fn ask(e: *engines.Engines, number: usize, value: *usize) -> usize {"):loaded_text.index("// \"1340.00\" of a clock")]
hold("ask clears the answer, writes the message and reads the argument only after a yes", int(0 <= ask_text.find("wr(e, SMC_RESP_0, 0)") < ask_text.find("wr(e, SMC_MESSAGE_0, number)") < ask_text.find("if answer == PPSMC_Result_OK { value.* = rd(e, SMC_MSG_ARG_0) }")), 1)
hold("the two questions are asked once each, by ask", int(loaded_text.count("ask(e, PPSMC_MSG_API_GetSclkFrequency, &engine)") == 1 and loaded_text.count("ask(e, PPSMC_MSG_API_GetMclkFrequency, &memory)") == 1 and "message(e, l, PPSMC_MSG_API_Get" not in loaded_text), 1)
print("stages 3 and 4: %d numbers of gpu_smc_sdma.mlx held against Linux's files, %d wrong" % (held - loaded_before, bad - loaded_bad_before))
# ---- Stage 5: gpu_compute.mlx, gpu_ring.mlx, gpu_clear_state.mlx (the
# graphics block's settings, the RLC, the KIQ and compute ring 0, the ring
# as an interface, the clear state). Beside the files above, of Linux
# 6.6's drivers/gpu/drm/amd:
#   include/asic_reg/gca/gfx_8_0_enum.h  the tiling words' names, the
#                                       memory types, the shader memory
#                                       modes, the end of pipe's event
#   include/vi_structs.h                the queue descriptor (struct vi_mqd,
#                                       struct vi_mqd_allocation)
#   amdgpu/clearstate_vi.h              the clear state
#   amdgpu/amdgpu_gfx.c, amdgpu_ids.h   the KIQ's queue, the address spaces
#   amdgpu/amdgpu_ring.c                a ring's size and record
# and that no register these steps write is the display's.
stage5_needed = ("gfx_8_0_enum.h", "vi_structs.h", "clearstate_vi.h", "amdgpu_gfx.c", "amdgpu_ids.h", "amdgpu_ring.c", "vid.h",
                 "gfx_v8_0.c", "gmc_v8_0.c", "amdgpu_doorbell.h", "ivsrcid_vislands30.h", "amdgpu_drv.c")
stage5_missing = lacking(stage5_needed)
if stage5_missing:
    leave("stage 5 is not held: not in %s: %s" % (hdr, " ".join(stage5_missing)))
stage5_before = held
stage5_bad_before = bad
compute_text = open(os.path.join(here, "gpu_compute.mlx")).read()
ring_text = open(os.path.join(here, "gpu_ring.mlx")).read()
clear_text = open(os.path.join(here, "gpu_clear_state.mlx")).read()
enum8 = {m.group(1): int(m.group(2), 0) for m in re.finditer(r"^\s*(\w+)\s*=\s*(0x[0-9a-fA-F]+|\d+)\s*,", text_of("gfx_8_0_enum.h"), re.M)}
vid_text = re.sub(r"/\*.*?\*/", "", text_of("vid.h"), flags=re.S)
gfx_shifts = {m.group(1): int(m.group(2), 0) for m in re.finditer(r"#define\s+(\w+)__SHIFT\s+(0x[0-9a-fA-F]+|\d+)", text_of("gfx_8_0_sh_mask.h"))}
amdgpu_gfx_c = text_of("amdgpu_gfx.c")
ring_c = text_of("amdgpu_ring.c")
gmc8_c = text_of("gmc_v8_0.c")

def vid_value(name):
    # A define of vid.h: a number, (1 << n), (x << n) for a macro that takes
    # a value (its shift), PACKET3's opcodes.
    m = re.search(r"#\s*define\s+%s\(x\)\s+\(\(x\)\s*<<\s*(\d+)\)" % name, vid_text)
    if m:
        return int(m.group(1))
    m = re.search(r"#\s*define\s+%s\s+\((\d+)\s*<<\s*(\d+)\)" % name, vid_text)
    if m:
        return int(m.group(1)) << int(m.group(2))
    m = re.search(r"#\s*define\s+%s\s+(0x[0-9a-fA-F]+|\d+)\b" % name, vid_text)
    if m:
        return int(m.group(1), 0)
    return None

def function_body(text, name):
    at = text.index(name + "(")
    at = text.index("{", at)
    return text[at:text.index("\n}\n", at)]

# The descriptor's words (every field 32 bits) and the allocation's bytes.
structs_text = re.sub(r"/\*.*?\*/", "", text_of("vi_structs.h"), flags=re.S)
mqd_body = re.search(r"struct vi_mqd \{(.*?)\};", structs_text, re.S).group(1)
mqd_words = {}
at = 0
for name, count in re.findall(r"uint32_t\s+(\w+)\s*(?:\[(\d+)\])?\s*;", mqd_body):
    mqd_words[name] = at
    at += int(count) if count else 1
mqd_size = at * 4
allocation = {"size": mqd_size}
alloc_body = re.search(r"struct vi_mqd_allocation \{(.*?)\};", structs_text, re.S).group(1)
at = mqd_size
for name in re.findall(r"uint32_t\s+(\w+)\s*;", alloc_body):
    allocation[name] = at
    at += 4
allocation["size"] = at

gfx_c_plain = re.sub(r"/\*.*?\*/", "", gfx_c, flags=re.S)
mqd_init = function_body(gfx_c_plain, "static int gfx_v8_0_mqd_init")
early = re.search(r"case CHIP_POLARIS10:\n\tcase CHIP_VEGAM:\n(.*?)break;", function_body(gfx_c_plain, "static int gfx_v8_0_gpu_early_init"), re.S).group(1)
def config(name):
    return int(re.search(r"adev->gfx.config.%s = (0x[0-9a-fA-F]+|\d+);" % name, early).group(1), 0)
constants_init = function_body(gfx_c_plain, "static void gfx_v8_0_constants_init")
compute_funcs = re.search(r"static const struct amdgpu_ring_funcs gfx_v8_0_ring_funcs_compute = \{(.*?)\};", gfx_c_plain, re.S).group(1)
kiq_funcs = re.search(r"static const struct amdgpu_ring_funcs gfx_v8_0_ring_funcs_kiq = \{(.*?)\};", gfx_c_plain, re.S).group(1)
gfx_funcs = re.search(r"static const struct amdgpu_ring_funcs gfx_v8_0_ring_funcs_gfx = \{(.*?)\};", gfx_c_plain, re.S).group(1)
aligns = {int(re.search(r"\.align_mask = (0x[0-9a-fA-F]+)", f).group(1), 0) for f in (compute_funcs, kiq_funcs, gfx_funcs)}
nops = {re.search(r"\.nop = PACKET3\(PACKET3_NOP, (0x[0-9a-fA-F]+)\)", f).group(1) for f in (compute_funcs, kiq_funcs, gfx_funcs)}
hold("the three rings pad to one fetch size", len(aligns), 1)
hold("the three rings' NOP covers 0x3FFF", int(nops == {"0x3FFF"}), 1)
fence_kiq = function_body(gfx_c, "static void gfx_v8_0_ring_emit_fence_kiq")
fence_compute = function_body(gfx_c_plain, "static void gfx_v8_0_ring_emit_fence_compute")
hdp_flush = function_body(gfx_c, "static void gfx_v8_0_ring_emit_hdp_flush")
mem_sync = function_body(gfx_c, "static void gfx_v8_0_emit_mem_sync_compute")
cond_exec = function_body(gfx_c, "static unsigned gfx_v8_0_ring_emit_init_cond_exec")
kiq_kcq = function_body(gfx_c_plain, "static int gfx_v8_0_kiq_kcq_enable")
kcq_disable = function_body(gfx_c_plain, "static int gfx_v8_0_kcq_disable")
test_ib = function_body(gfx_c_plain, "static int gfx_v8_0_ring_test_ib")
gfx_start = function_body(gfx_c_plain, "static int gfx_v8_0_cp_gfx_start")
compute_vmid = function_body(gfx_c_plain, "static void gfx_v8_0_init_compute_vmid")
early_gmc = function_body(gmc8_c, "static int gmc_v8_0_early_init")
doorbell_text = text_of("amdgpu_doorbell.h")
ivsrc8 = defines(where("ivsrcid_vislands30.h"))

# The tiling words: the Polaris 10 case of gfx_v8_0_tiling_mode_table_init
# with its macros, the headers' shifts and the enum's names.
tiling_fn = function_body(gfx_c_plain, "static void gfx_v8_0_tiling_mode_table_init")
tiling_case = re.search(r"case CHIP_POLARIS10:\n(.*?)\n\t\tbreak;", tiling_fn, re.S).group(1)
tile_macros = {m.group(1): m.group(2) for m in re.finditer(r"#define\s+(ARRAY_MODE|PIPE_CONFIG|TILE_SPLIT|MICRO_TILE_MODE_NEW|SAMPLE_SPLIT|BANK_WIDTH|BANK_HEIGHT|MACRO_TILE_ASPECT|NUM_BANKS)\(x\)\s+\(\(x\) << (\w+)__SHIFT\)", gfx_c_plain)}
def tiling_value(expression):
    return eval(re.sub(r"(\w+)\((\w+)\)", lambda m: "((%d) << %d)" % (enum8[m.group(2)], gfx_shifts[tile_macros[m.group(1)]]), " ".join(expression.split())))
linux_tiles = [0] * 32
linux_macrotiles = [0] * 16
for which, index, expression in re.findall(r"(modearray|mod2array)\[(\d+)\] = \((.*?)\);", tiling_case, re.S):
    (linux_tiles if which == "modearray" else linux_macrotiles)[int(index)] = tiling_value(expression)
skipped = int(re.search(r"if \(reg_offset != (\d+)\)\s*\n\s*WREG32\(mmGB_MACROTILE_MODE0", tiling_case).group(1))

# The raster configuration of Polaris 10 (gfx_v8_0_raster_config) by
# vid.h's macros.
raster_fn = function_body(gfx_c_plain, "gfx_v8_0_raster_config")
raster_case = re.search(r"case CHIP_TONGA:\n\tcase CHIP_POLARIS10:\n(.*?)break;", raster_fn, re.S).group(1)
def raster_value(expression):
    return eval(re.sub(r"(\w+)\((\d+)\)", lambda m: "(%d << %d)" % (int(m.group(2)), vid_value(m.group(1))), " ".join(expression.split())))
raster0 = raster_value(re.search(r"\*rconf \|= (.*?);", raster_case, re.S).group(1))
raster1 = raster_value(re.search(r"\*rconf1 \|= (.*?);", raster_case, re.S).group(1))

# The KIQ's queue by amdgpu_gfx_kiq_acquire with compute ring 0 taken (its
# bit 0): the highest free bit whose queue is 0 and not on pipe 2 or 3 of
# the second processor, two processors of 4 pipes of 8 queues
# (gfx_v8_0_sw_init).
num_mec = 2 if re.search(r"case CHIP_POLARIS10:[^\n]*\n(?:[^\n]*\n)*?\s*adev->gfx.mec.num_mec = 2;", gfx_c_plain) else 1
pipes = int(re.search(r"adev->gfx.mec.num_pipe_per_mec = (\d+);", gfx_c_plain).group(1))
queues = int(re.search(r"adev->gfx.mec.num_queue_per_pipe = (\d+);", gfx_c_plain).group(1))
kiq_place = None
for bit in range(num_mec * pipes * queues - 1, -1, -1):
    if bit == 0:
        continue
    mec, rest = divmod(bit, pipes * queues)
    pipe, queue = divmod(rest, queues)
    if (mec == 1 and pipe > 1) or queue != 0:
        continue
    kiq_place = (mec + 1, pipe, queue)
    break
hold("the KIQ's queue rule in amdgpu_gfx.c is the one followed", int("(mec == 1 && pipe > 1) || queue != 0" in amdgpu_gfx_c), 1)

ring_words = int(re.search(r"r = amdgpu_ring_init\(adev, ring, (\d+), &adev->gfx.eop_irq, irq_type,", gfx_c_plain).group(1))
submissions = int(re.search(r"int amdgpu_sched_hw_submission = (\d+);", drv_c).group(1))
STAGE5_LINUX = {
    "RING_ALIGN": aligns.pop() + 1,
    "HDP_POLL_INTERVAL": int(re.search(r"amdgpu_ring_write\(ring, (0x[0-9a-fA-F]+)\); /\* poll interval \*/", hdp_flush).group(1), 0),
    "MEM_SYNC_POLL": int(re.search(r"amdgpu_ring_write\(ring, (0x[0-9a-fA-F]+)\);\s*/\* poll interval \*/", mem_sync).group(1), 0),
    "COND_EXEC_DUMMY": int(re.search(r"amdgpu_ring_write\(ring, (0x[0-9a-fA-F]+)\); /\* patch dummy value later \*/", cond_exec).group(1), 0),
    "CPC_INT_RAISE": int(re.search(r"amdgpu_ring_write\(ring, (0x[0-9a-fA-F]+)\); /\* src_id is 178 \*/", fence_kiq).group(1), 0),
    "DATA_32": int(re.search(r"DATA_SEL\(write64bit \? \d+ : (\d+)\)", fence_compute).group(1)),
    "INTERRUPT_CONFIRMED": int(re.search(r"INT_SEL\(int_sel \? (\d+) : 0\)", fence_compute).group(1)),
    "CACHE_FLUSH_AND_INV_TS_EVENT": enum8.get("CACHE_FLUSH_AND_INV_TS_EVENT"),
    "MTYPE_NC": enum8.get("MTYPE_NC"),
    "MTYPE_CC": enum8.get("MTYPE_CC"),
    "MTYPE_UC": enum8.get("MTYPE_UC"),
    "SH_MEM_ALIGNMENT_MODE_UNALIGNED": enum8.get("SH_MEM_ALIGNMENT_MODE_UNALIGNED"),
    "SH_MEM_ADDRESS_MODE_HSA64": enum8.get("SH_MEM_ADDRESS_MODE_HSA64"),
    "ACLK_DIVIDER": int(re.search(r"data \|= (0x[0-9a-fA-F]+) << CG_ACLK_CNTL__ACLK_DIVIDER__SHIFT;", gfx_c_plain).group(1), 0),
    "MACROTILE_SKIPPED": skipped,
    "RASTER_CONFIG": raster0,
    "RASTER_CONFIG_1": raster1,
    "SC_FRONTEND_PRIM_FIFO_SIZE": config("sc_prim_fifo_size_frontend"),
    "SC_BACKEND_PRIM_FIFO_SIZE": config("sc_prim_fifo_size_backend"),
    "SC_HIZ_TILE_FIFO_SIZE": config("sc_hiz_tile_fifo_size"),
    "SC_EARLYZ_TILE_FIFO_SIZE": config("sc_earlyz_tile_fifo_size"),
    "MAX_CONTEXT": config("max_hw_contexts") - 1 if "WREG32(mmCP_MAX_CONTEXT, adev->gfx.config.max_hw_contexts - 1);" in gfx_start else None,
    "PIPE_ORDER": int(re.search(r"SPI_ARB_PRIORITY, PIPE_ORDER_TS0, (\d+)\);", constants_init).group(1)),
    "SWIZZLE_ENABLE": int(re.search(r"SWIZZLE_ENABLE, (\d+)\);", constants_init).group(1)),
    "ELEMENT_SIZE": int(re.search(r"ELEMENT_SIZE, (\d+)\);", constants_init).group(1)),
    "INDEX_STRIDE": int(re.search(r"INDEX_STRIDE, (\d+)\);", constants_init).group(1)),
    "SHARED_APERTURE_BASES": int(re.search(r"adev->gmc.shared_aperture_start = (0x[0-9a-fA-F]+)ULL;", early_gmc).group(1), 0) >> 48 if "adev->gmc.shared_aperture_start >> 48" in constants_init else None,
    "DEFAULT_SH_MEM_BASES": int(re.search(r"#define DEFAULT_SH_MEM_BASES\s+\((0x[0-9a-fA-F]+)\)", gfx_c_plain).group(1), 0) if "DEFAULT_SH_MEM_BASES | (DEFAULT_SH_MEM_BASES << 16)" in compute_vmid else None,
    "FIRST_KFD_VMID": int(re.search(r"adev->vm_manager.first_kfd_vmid = (\d+);", gmc8_c).group(1)),
    "AMDGPU_NUM_VMID": defines(where("amdgpu_ids.h")).get("AMDGPU_NUM_VMID"),
    # (gpu_ring.mlx: the address spaces a buffer may name.)
    "SPACES": defines(where("amdgpu_ids.h")).get("AMDGPU_NUM_VMID"),
    "SPM_VMID": int(re.search(r"update_spm_vmid\(adev, (0x[0-9a-fA-F]+)\);", gfx_c_plain).group(1), 0),
    "KIQ_ME": kiq_place[0],
    "KIQ_PIPE": kiq_place[1],
    "KIQ_QUEUE": kiq_place[2],
    # gfx_v8_0_sw_init: ring 0 is the first processor's (ME 1), its first
    # pipe and queue.
    "RING0_ME": 1 if "ring->me = mec + 1;" in gfx_c_plain else None,
    "RING0_PIPE": 0,
    "RING0_QUEUE": 0,
    "GFX8_MEC_HPD_SIZE": int(re.search(r"#define GFX8_MEC_HPD_SIZE (\d+)", gfx_c_plain).group(1)),
    "MQD_HEADER": int(re.search(r"mqd->header = (0x[0-9a-fA-F]+);", mqd_init).group(1), 0),
    "PRELOAD_SIZE": int(re.search(r"PRELOAD_SIZE, (0x[0-9a-fA-F]+)\);", mqd_init).group(1), 0),
    "DEVICE_ID": int(re.search(r"WREG32\(mmCP_DEVICE_ID, (\d+)\);", gfx_start).group(1)),
    "CE_PARTITION": int(re.search(r"PACKET3_BASE_INDEX\(CE_PARTITION_BASE\)\);\s*\n\s*amdgpu_ring_write\(ring, (0x[0-9a-fA-F]+)\);", gfx_start).group(1), 0),
    "CONTEXT_CONTROL_WORD": int(re.search(r"PACKET3_CONTEXT_CONTROL, 1\)\);\s*\n\s*amdgpu_ring_write\(ring, (0x[0-9a-fA-F]+)\);", gfx_start).group(1), 0),
    "IDLE_STATUS2": int(re.search(r"RREG32\(mmGRBM_STATUS2\) != (0x[0-9a-fA-F]+)\)", gfx_c_plain).group(1), 0),
    "RESET_QUEUES": int(re.search(r"PACKET3_UNMAP_QUEUES_ACTION\((\d+)\) \| /\* RESET_QUEUES \*/", gfx_c).group(1)),
    "DST_MEMORY": int(re.search(r"ib.ptr\[1\] = WRITE_DATA_DST_SEL\((\d+)\) \| WR_CONFIRM;", test_ib).group(1)),
    "RING0_ID": (1 << 2) | 0 | (0 << 4) if "me_id = (entry->ring_id & 0x0c) >> 2;" in gfx_c_plain and "queue_id = (entry->ring_id & 0x70) >> 4;" in gfx_c_plain else None,
    "VISLANDS30_IV_SRCID_CP_END_OF_PIPE": ivsrc8.get("VISLANDS30_IV_SRCID_CP_END_OF_PIPE"),
    "VISLANDS30_IV_SRCID_CP_PRIV_REG_FAULT": ivsrc8.get("VISLANDS30_IV_SRCID_CP_PRIV_REG_FAULT"),
    "VISLANDS30_IV_SRCID_CP_PRIV_INSTR_FAULT": ivsrc8.get("VISLANDS30_IV_SRCID_CP_PRIV_INSTR_FAULT"),
}
for name in ("AMDGPU_DOORBELL_KIQ", "AMDGPU_DOORBELL_MEC_RING0", "AMDGPU_DOORBELL_MEC_RING7", "AMDGPU_DOORBELL_GFX_RING0"):
    STAGE5_LINUX[name] = int(re.search(r"%s\s*=\s*(0x[0-9A-Fa-f]+)" % name, doorbell_text).group(1), 0)
for name, word in mqd_words.items():
    STAGE5_LINUX["vi_mqd__" + name] = word
for name, offset in allocation.items():
    STAGE5_LINUX["vi_mqd_allocation__" + name] = offset
# (Their own: the records, the marks, the room.)
STAGE5_OWN = {"EOPS", "EARLY_US", "STOP_MARK", "WATCH_EVERY", "KEPT", "SPARED", "HEADERS", "LATE", "IDLE_LOOKS", "STALL_LOOKS", "KIQ_RECORD", "RING0_RECORD", "GRAPHICS_RECORD", "IB_TEST_AT", "MOST_ENGINES",
              "MOST_ARRAYS", "MOST_UNITS", "NONE", "RECORD", "RPTR_SLOT", "WPTR_SLOT", "FENCE_SLOT", "COND_SLOT", "FRAME_WORDS", "FAULTS",
              # (the packet's length field, bits 19:0: the study's 5.7; no header of Linux's names it)
              "IB_LENGTH_MOST"}
STAGE5_PRODUCTS = {"RING_BYTES"}
# (gpu_ring.mlx's numbers of stages 6 and 7: held in their section below.)
STAGE67_RING = {"VS_PARTIAL_FLUSH", "VGT_FLUSH", "VISLANDS30_IV_SRCID_GFX_PAGE_INV_FAULT", "VISLANDS30_IV_SRCID_GFX_MEM_PROT_FAULT", "PIPELINE_SYNC_POLL",
                "VM_FLUSH_POLL", "CONTEXT_LOAD_ENABLE", "CONTEXT_LOAD_GLOBAL", "CONTEXT_LOAD_CS_SH", "CONTEXT_LOAD_PER_CONTEXT", "SPACE_FRAME_WORDS"}
stage5_names = {}
for text in (compute_text, ring_text):
    for name, value, inside in constants(text):
        stage5_names[name] = value
        if name in STAGE5_OWN or name in STAGE5_PRODUCTS or name in STAGE67_RING:
            continue
        if name in STAGE5_LINUX:
            hold(name, value, STAGE5_LINUX[name])
        elif name.endswith("_SHIFT") or name.startswith("PACKET3_") or name.startswith("PACKET_") or name.startswith("EOP_") or name in ("WR_CONFIRM", "INDIRECT_BUFFER_VALID", "CE_PARTITION_BASE"):
            hold(name, value, vid_value(name[:-len("_SHIFT")] if name.endswith("_SHIFT") else name))
        elif name.startswith("GPU_HDP_FLUSH_DONE__"):
            hold(name, value, masks.get(name + "_MASK"))
        elif "__" in name:
            hold(name, value, masks.get(name + "_MASK"))
        else:
            hold(name, value, regs.get("mm" + name))
# The ring's bytes: amdgpu_ring_init's rule for the 1024 words the compute
# and graphics rings ask (twice over, a power of two).
mine = re.search(r"pub const RING_BYTES: usize = (\d+) \* (\d+) \* (\d+)", compute_text)
hold("RING_BYTES is amdgpu_ring_init's for the rings' 1024 words", int(mine.group(1)) * int(mine.group(2)) * int(mine.group(3)), 1 << (ring_words * 4 * submissions - 1).bit_length())
hold("the ring's record slots are 32 bytes apart as amdgpu_device_wb_get's", stage5_names["RECORD"], 32 if "*wb = offset << 3; /* convert to dw offset */" in text_of("amdgpu_device.c") else None)
# The golden tables, row for row.
for table_name, mine_name in (("golden_settings_polaris10_a11", "GOLDEN_GRAPHICS_WORDS"), ("polaris10_golden_common_all", "GOLDEN_COMMON_WORDS")):
    rows = golden(gfx_c, table_name)
    names = items(compute_text, mine_name)
    code = [item_number(x) for x in names]
    hold("%s's rows, as many" % mine_name, len(code), len(rows))
    for k in range(min(len(code), len(rows))):
        hold("%s word %d" % (mine_name, k), code[k], resolve(rows[k]))
        if k % 3 == 0:
            named_as(names[k], rows[k], "%s word %d" % (mine_name, k))
# The tiling words.
code_tiles = [int(x, 0) for x in re.search(r"pub const TILE_MODES = \[_\]usize\{([^}]*)\}", compute_text).group(1).replace(" ", "").split(",")]
code_macrotiles = [int(x, 0) for x in re.search(r"pub const MACROTILE_MODES = \[_\]usize\{([^}]*)\}", compute_text).group(1).replace(" ", "").split(",")]
hold("TILE_MODES, as many", len(code_tiles), len(linux_tiles))
hold("MACROTILE_MODES, as many", len(code_macrotiles), len(linux_macrotiles))
for k in range(min(len(code_tiles), 32)):
    hold("tile mode %d" % k, code_tiles[k], linux_tiles[k])
for k in range(min(len(code_macrotiles), 16)):
    hold("macrotile mode %d" % k, code_macrotiles[k], linux_macrotiles[k])
# gfx_v8_0_mqd_commit's ranges: the registers from CP_MQD_BASE_ADDR are
# the descriptor's words from cp_mqd_base_addr_lo, in the same order.
for name in ("CP_HQD_VMID", "CP_HQD_PERSISTENT_STATE", "CP_HQD_QUANTUM", "CP_HQD_PQ_DOORBELL_CONTROL", "CP_HQD_PQ_CONTROL", "CP_HQD_IB_CONTROL",
             "CP_HQD_IQ_TIMER", "CP_MQD_CONTROL", "CP_HQD_EOP_CONTROL", "CP_HQD_EOP_RPTR", "CP_HQD_EOP_WPTR", "CP_HQD_EOP_EVENTS",
             "CP_HQD_CTX_SAVE_BASE_ADDR_LO", "CP_HQD_CTX_SAVE_BASE_ADDR_HI", "CP_HQD_CTX_SAVE_CONTROL", "CP_HQD_CNTL_STACK_OFFSET",
             "CP_HQD_CNTL_STACK_SIZE", "CP_HQD_WG_STATE_OFFSET", "CP_HQD_CTX_SAVE_SIZE", "CP_HQD_ERROR", "CP_HQD_EOP_WPTR_MEM", "CP_HQD_EOP_DONES"):
    field_name = {"CP_HQD_EOP_EVENTS": "cp_hqd_eop_done_events"}.get(name, name.lower())
    hold("%s is the descriptor's %s" % (name, field_name), regs["mm" + name] - regs["mmCP_MQD_BASE_ADDR"] + mqd_words["cp_mqd_base_addr_lo"], mqd_words.get(field_name))
hold("gfx_v8_0_mqd_commit's first range ends at CP_HQD_EOP_CONTROL, its second is CP_HQD_EOP_EVENTS to CP_HQD_ERROR", int("for (mqd_reg = mmCP_HQD_VMID; mqd_reg <= mmCP_HQD_EOP_CONTROL; mqd_reg++)" in gfx_c and "for (mqd_reg = mmCP_HQD_EOP_EVENTS; mqd_reg <= mmCP_HQD_ERROR; mqd_reg++)" in gfx_c and "for (mqd_reg = mmCP_MQD_BASE_ADDR; mqd_reg <= mmCP_HQD_ACTIVE; mqd_reg++)" in gfx_c), 1)
# The KIQ's packets' words as gfx_v8_0_kiq_kcq_enable and _kcq_disable
# write them.
hold("SET_RESOURCES carries 6 words", int("PACKET3(PACKET3_SET_RESOURCES, 6)" in kiq_kcq and "6))" in ring_text + "PACKET3_SET_RESOURCES, 6))" ), 1)
hold("MAP_QUEUES carries 5 words, the micro engine 1 as 0", int("PACKET3(PACKET3_MAP_QUEUES, 5)" in kiq_kcq and "PACKET3_MAP_QUEUES_ME(ring->me == 1 ? 0 : 1)" in kiq_kcq and "PACKET3_MAP_QUEUES, 5))" in compute_text), 1)
hold("UNMAP_QUEUES carries 4 words", int("PACKET3(PACKET3_UNMAP_QUEUES, 4)" in kcq_disable and "PACKET3_UNMAP_QUEUES, 4))" in compute_text), 1)
hold("the queue bit is micro engine x 32 + pipe x 8 + queue (two processors of 4 pipes of 8)", int(pipes * queues == 32 and queues == 8 and "(r.*.me - 1) * 32 + r.*.pipe * 8 + r.*.queue" in compute_text), 1)
# The clear state, value for value.
cs_text = re.sub(r"//[^\n]*", "", re.sub(r"/\*.*?\*/", "", text_of("clearstate_vi.h"), flags=re.S))
cs_arrays = {m.group(1): [int(v, 0) for v in m.group(2).replace("\n", " ").split(",") if v.strip()]
             for m in re.finditer(r"static const unsigned int (vi_SECT_CONTEXT_def_\d+)\[\] =\s*\{(.*?)\};", cs_text, re.S)}
cs_runs = re.findall(r"\{\s*(vi_SECT_CONTEXT_def_\d+),\s*(0x[0-9a-fA-F]+),\s*(\d+)\s*\}", cs_text)
code_first = [int(x, 0) for x in re.search(r"pub const RUN_FIRST = \[_\]usize\{([^}]*)\}", clear_text).group(1).replace(" ", "").split(",")]
code_count = [int(x, 0) for x in re.search(r"pub const RUN_COUNT = \[_\]usize\{([^}]*)\}", clear_text).group(1).replace(" ", "").split(",")]
code_values = [int(x, 0) for x in re.search(r"pub const VALUES = \[_\]u32\{([^}]*)\}", clear_text).group(1).replace("\n", " ").replace(" ", "").split(",") if x]
linux_values = []
for name, first, count in cs_runs:
    linux_values += cs_arrays[name]
hold("the clear state's runs, as many", len(code_first), len(cs_runs))
for k in range(min(len(code_first), len(cs_runs))):
    hold("clear state run %d's first register" % k, code_first[k], int(cs_runs[k][1], 0))
    hold("clear state run %d's count" % k, code_count[k], int(cs_runs[k][2]))
hold("the clear state's values, as many", len(code_values), len(linux_values))
hold("the clear state's values, value for value", int(code_values == linux_values), 1)
# No register these steps write is the display's.
written5 = set(re.findall(r"\b(?:put|putField)\(e, c, (?:engines\.|loaded\.|ring\.)?(\w+)", compute_text)) | set(re.findall(r"\bwr\(e, (?:engines\.|loaded\.|ring\.)?(\w+)", compute_text + ring_text))
for name in sorted(written5):
    number = stage5_names.get(name, loaded_names.get(name, engine_names.get(name)))
    if number is None:
        continue
    in_display = any(runs[k] <= number <= runs[k + 1] for k in range(0, len(runs), 2))
    hold("%s (%#x) written by stage 5 is no register of the display's" % (name, number), int(in_display), 0)
for k in range(0, len(code_tiles)):
    number = regs["mmGB_TILE_MODE0"] + k
    hold("GB_TILE_MODE%d written by stage 5 is no register of the display's" % k, int(any(runs[j] <= number <= runs[j + 1] for j in range(0, len(runs), 2))), 0)
print("stage 5: %d numbers of gpu_compute.mlx, gpu_ring.mlx and gpu_clear_state.mlx held against Linux's files, %d wrong" % (held - stage5_before, bad - stage5_bad_before))
# ---- Stages 6 and 7: gpu_graphics.mlx (the graphics ring), gpu_space.mlx
# (the programs' address spaces as an interface), gpu_first_space.mlx
# (V1), gpu_ring.mlx's frame for a program's buffer and the memory
# controller's faults. Beside the files above, of Linux 6.6's
# drivers/gpu/drm/amd:
#   amdgpu/amdgpu_vm.h, amdgpu_vm.c, amdgpu_vm_pt.c, amdgpu_vm_cpu.c  the
#                  reserved bottom, the entries' bits, the flush's order
#   amdgpu/amdgpu_ib.c                 a job's frame, in its order
#   amdgpu/amdgpu_ids.c                the flush at every job of an address
#                                      space the processor writes
#   amdgpu/amdgpu_ttm.c, amdgpu_vram_mgr.c  the entries' flags
#   amdgpu/amdgpu_gmc.c                a directory entry's address
#   include/asic_reg/oss/oss_3_0_sh_mask.h  the interrupt ring's number
# (the spec's gpu_map flags from spec/04-stdlib/os/brix.xml), and that no
# register these steps write is the display's but DMIF_ADDR_CALC, written
# only where it differs.
stage67_needed = ("amdgpu_vm.h", "amdgpu_vm.c", "amdgpu_vm_pt.c", "amdgpu_vm_cpu.c", "amdgpu_ib.c", "amdgpu_ids.c", "amdgpu_ttm.c",
                  "amdgpu_vram_mgr.c", "amdgpu_gmc.c", "oss_3_0_sh_mask.h")
stage67_missing = lacking(stage67_needed)
if stage67_missing:
    leave("stages 6 and 7 are not held: not in %s: %s" % (hdr, " ".join(stage67_missing)))
stage67_before = held
stage67_bad_before = bad
graphics_text = open(os.path.join(here, "gpu_graphics.mlx")).read()
space_text = open(os.path.join(here, "gpu_space.mlx")).read()
first_text = open(os.path.join(here, "gpu_first_space.mlx")).read()
spec_text = open(os.path.join(here, "..", "..", "..", "spec", "04-stdlib", "os", "brix.xml")).read()
vm_h = text_of("amdgpu_vm.h")
vm_c = re.sub(r"/\*.*?\*/", "", text_of("amdgpu_vm.c"), flags=re.S)
ib_c = re.sub(r"/\*.*?\*/", "", text_of("amdgpu_ib.c"), flags=re.S)
ids_c = text_of("amdgpu_ids.c")
ttm_c = text_of("amdgpu_ttm.c")
vram_mgr_c = text_of("amdgpu_vram_mgr.c")
gmc_common_c = text_of("amdgpu_gmc.c")
oss_masks = defines(where("oss_3_0_sh_mask.h"))
csb_at = gfx_c.index("static u32 gfx_v8_0_get_csb_size(struct amdgpu_device *adev)\n{")
csb_size = gfx_c[csb_at:gfx_c.index("\n}\n", csb_at)]
pipeline_sync = function_body(gfx_c, "static void gfx_v8_0_ring_emit_pipeline_sync")
vm_flush = function_body(gfx_c, "static void gfx_v8_0_ring_emit_vm_flush")
cntxcntl = function_body(gfx_c, "static void gfx_v8_ring_emit_cntxcntl")
vgt_flush = function_body(gfx_c, "static void gfx_v8_0_ring_emit_vgt_flush")
eop_irq = function_body(gfx_c_plain, "static int gfx_v8_0_eop_irq")
gfx_eop_state = function_body(gfx_c_plain, "static void gfx_v8_0_set_gfx_eop_interrupt_state")
fault_state = function_body(gmc8_c, "static int gmc_v8_0_vm_fault_interrupt_state")
fault_process = function_body(gmc8_c, "static int gmc_v8_0_process_interrupt")
flush_tlb = function_body(gmc8_c, "static uint64_t gmc_v8_0_emit_flush_gpu_tlb")
ib_schedule = function_body(ib_c, "int amdgpu_ib_schedule")
vm_flush_common = function_body(vm_c, "int amdgpu_vm_flush")
csb_counts = [int(x) for x in re.findall(r"count \+= (\d+);", csb_size)]
STAGE67_LINUX = {
    # gfx_v8_0_get_csb_size's words that are no clear state's run's, and the
    # four cp_gfx_start asks for beyond it (SET_BASE).
    "CSB_FRAME_WORDS": sum(csb_counts) if "count += 2 + ext->reg_count;" in csb_size else None,
    "SET_BASE_WORDS": int(re.search(r"amdgpu_ring_alloc\(ring, gfx_v8_0_get_csb_size\(adev\) \+ (\d+)\);", gfx_start).group(1)),
    # gfx_v8_0_eop_irq: the graphics ring is micro engine 0, pipe 0, queue 0.
    "GRAPHICS_ID": 0 if "case 0:\n\t\tamdgpu_fence_process(&adev->gfx.gfx_ring[0]);" in eop_irq else None,
    "VS_PARTIAL_FLUSH": enum8.get("VS_PARTIAL_FLUSH"),
    "VGT_FLUSH": enum8.get("VGT_FLUSH"),
    "VISLANDS30_IV_SRCID_GFX_PAGE_INV_FAULT": ivsrc8.get("VISLANDS30_IV_SRCID_GFX_PAGE_INV_FAULT"),
    "VISLANDS30_IV_SRCID_GFX_MEM_PROT_FAULT": ivsrc8.get("VISLANDS30_IV_SRCID_GFX_MEM_PROT_FAULT"),
    "PIPELINE_SYNC_POLL": int(re.search(r"amdgpu_ring_write\(ring, (\d+)\); /\* poll interval \*/", pipeline_sync).group(1)),
    "VM_FLUSH_POLL": int(re.search(r"amdgpu_ring_write\(ring, (0x[0-9a-fA-F]+)\); /\* poll interval \*/", vm_flush).group(1), 0),
    "CONTEXT_LOAD_ENABLE": int(re.search(r"dw2 \|= (0x[0-9a-fA-F]+); /\* set load_enable", cntxcntl).group(1), 0),
    "CONTEXT_LOAD_GLOBAL": int(re.search(r"/\* set load_global_config & load_global_uconfig \*/\s*dw2 \|= (0x[0-9a-fA-F]+);", cntxcntl).group(1), 0),
    "CONTEXT_LOAD_CS_SH": int(re.search(r"/\* set load_cs_sh_regs \*/\s*dw2 \|= (0x[0-9a-fA-F]+);", cntxcntl).group(1), 0),
    "CONTEXT_LOAD_PER_CONTEXT": int(re.search(r"/\* set load_per_context_state & load_gfx_sh_regs for GFX \*/\s*dw2 \|= (0x[0-9a-fA-F]+);", cntxcntl).group(1), 0),
    "IH_VMID_0_LUT__PASID": oss_masks.get("IH_VMID_0_LUT__PASID_MASK"),
    "AMDGPU_VA_RESERVED_SIZE": (lambda m: int(m.group(1)) << int(m.group(2)))(re.search(r"#define AMDGPU_VA_RESERVED_SIZE\s+\((\d+)ULL << (\d+)\)", vm_h)),
    "DMA_BITS": int(re.search(r"dma_set_mask_and_coherent\(adev->dev, DMA_BIT_MASK\((\d+)\)\)", gmc8_c).group(1)),
    # gpu_map's flags as the spec names them.
    "READ": int(re.search(r"flags read (\d+), write \d+, execute \d+", spec_text).group(1)),
    "WRITE": int(re.search(r"flags read \d+, write (\d+), execute \d+", spec_text).group(1)),
    "EXECUTE": int(re.search(r"flags read \d+, write \d+, execute (\d+)", spec_text).group(1)),
    # Linux's own clients' address spaces: 1 to first_kfd_vmid less one.
    "HANDED": int(re.search(r"adev->vm_manager.first_kfd_vmid = (\d+);", gmc8_c).group(1)) - 1,
}
for name in ("PROTECTIONS", "MEMORY_CLIENT_ID", "MEMORY_CLIENT_RW", "VMID"):
    STAGE67_LINUX["VM_CONTEXT1_PROTECTION_FAULT_STATUS__" + name] = masks.get("VM_CONTEXT1_PROTECTION_FAULT_STATUS__%s_MASK" % name)
for name in ("RANGE", "DUMMY_PAGE", "PDE0", "VALID", "READ", "WRITE", "EXECUTE"):
    whole = "VM_CONTEXT1_CNTL__%s_PROTECTION_FAULT_ENABLE_INTERRUPT" % name
    STAGE67_LINUX[whole] = masks.get(whole + "_MASK")
    hold("gmc_v8_0_vm_fault_interrupt_state sets %s in both address spaces' words" % whole, int(whole + "_MASK" in fault_state and "tmp = RREG32(mmVM_CONTEXT0_CNTL);\n\t\ttmp |= bits;" in fault_state and "tmp = RREG32(mmVM_CONTEXT1_CNTL);\n\t\ttmp |= bits;" in fault_state), 1)
    hold("%s is the same bit in VM_CONTEXT0_CNTL" % whole, masks.get(whole + "_MASK"), masks.get(whole.replace("CONTEXT1", "CONTEXT0") + "_MASK"))
STAGE67_OWN = {"EARLY_US", "BUFFER_AT", "TEST_AT", "NONE", "UNHELD", "POOL_AT", "KERNEL", "KERNEL_PASID", "KEPT_FAULTS", "RINGS", "SLOTS", "SYSTEM_AT", "CARD_AT",
               "UNMAPPED_AT", "FIRST_AT", "SECOND_AT", "THIRD_AT", "WORD_AT", "FIRST_WORD", "CARD_WORD", "STRAY_WORD", "THIRD_WORD",
               "FAULT_LATER_MS", "SPACE_FRAME_WORDS"}
STAGE67_PRODUCTS = {"POOL_PAGES", "POOL_WORDS", "DIRECTORY_ENTRIES", "DIRECTORY_BYTES", "TABLE_ENTRIES", "TABLE_BYTES"}
stage67_names = {}
ring67 = [(name, value, inside) for name, value, inside in constants(ring_text) if name in STAGE67_RING]
for name, value, inside in constants(graphics_text) + constants(space_text) + constants(first_text) + ring67:
    stage67_names[name] = value
    if name in STAGE67_OWN or name in STAGE67_PRODUCTS:
        continue
    if name in STAGE67_LINUX:
        hold(name, value, STAGE67_LINUX[name])
    elif "__" in name:
        hold(name, value, masks.get(name + "_MASK"))
    else:
        hold(name, value, regs.get("mm" + name))
# The products and the frame's room.
hold("a directory's entries: MAX_PFN >> BLOCK_SIZE", int("DIRECTORY_ENTRIES: usize = engines.MAX_PFN >> @intCast(u6, engines.BLOCK_SIZE)" in space_text), 1)
hold("a table's entries: 2^BLOCK_SIZE (amdgpu_vm_pt_entries_mask)", int("TABLE_ENTRIES: usize = @intCast(usize, 1) << @intCast(u6, engines.BLOCK_SIZE)" in space_text), 1)
frame_words = 5 + 5 + 7 + 5 + 5 + 7 + 2 + 5 + 12 + 4 + 5 + 7 + 4 + 3 + 4 + 5 + 12 + 2
hold("the most a program's frame takes on the graphics ring (99 words) fits SPACE_FRAME_WORDS", int(frame_words <= stage67_names["SPACE_FRAME_WORDS"]), 1)
hold("the first submission: 916 words (gfx_v8_0_get_csb_size and SET_BASE)", STAGE67_LINUX["CSB_FRAME_WORDS"] + 2 * len(cs_runs) + len(linux_values) + STAGE67_LINUX["SET_BASE_WORDS"], 916)
# V1's addresses: above the kernel's bottom, inside the 64 GiB; its two
# pages in one table, the unmapped page in another.
for name in ("SYSTEM_AT", "CARD_AT", "UNMAPPED_AT"):
    hold("%s lies above the reserved bottom and inside the address space" % name, int(stage67_names[name] >= STAGE67_LINUX["AMDGPU_VA_RESERVED_SIZE"] and stage67_names[name] >> 12 < engine_names["MAX_PFN"]), 1)
hold("V1's two pages share a table", stage67_names["SYSTEM_AT"] >> (12 + engine_names["BLOCK_SIZE"]), stage67_names["CARD_AT"] >> (12 + engine_names["BLOCK_SIZE"]))
hold("V1's unmapped page is in no table it makes", int(stage67_names["UNMAPPED_AT"] >> (12 + engine_names["BLOCK_SIZE"]) != stage67_names["SYSTEM_AT"] >> (12 + engine_names["BLOCK_SIZE"])), 1)
# The order of the two words (gfx_v8_0_constants_init) and the graphics
# ring's end-of-pipe interrupt (gfx_v8_0_set_gfx_eop_interrupt_state).
hold("HDP_ADDR_CONFIG before DMIF_ADDR_CALC, as gfx_v8_0_constants_init writes them", int(constants_init.index("WREG32(mmHDP_ADDR_CONFIG") < constants_init.index("WREG32(mmDMIF_ADDR_CALC") and graphics_text.index("compute.put(e, c, engines.HDP_ADDR_CONFIG, config)") < graphics_text.index("compute.put(e, c, engines.DMIF_ADDR_CALC, config)")), 1)
hold("the graphics ring's end of pipe is CP_INT_CNTL_RING0's TIME_STAMP_INT_ENABLE", int("WREG32_FIELD(CP_INT_CNTL_RING0, TIME_STAMP_INT_ENABLE" in gfx_eop_state and "CP_INT_CNTL_RING0__TIME_STAMP_INT_ENABLE" in graphics_text), 1)
hold("the vertex grouper's flush: VS_PARTIAL_FLUSH index 4, VGT_FLUSH index 0", int("EVENT_TYPE(VS_PARTIAL_FLUSH) |\n\t\tEVENT_INDEX(4)" in vgt_flush and "EVENT_TYPE(VGT_FLUSH) |\n\t\tEVENT_INDEX(0)" in vgt_flush and "event(l, r, VS_PARTIAL_FLUSH, 4)" in ring_text and "event(l, r, VGT_FLUSH, 0)" in ring_text), 1)
# A job's frame in amdgpu_ib_schedule's and amdgpu_vm_flush's order, and
# submitIn's in the same.
def in_order(text, marks):
    places = [text.find(mark) for mark in marks]
    return int(all(p >= 0 for p in places) and places == sorted(places))
submit_in = ring_text[ring_text.index("pub fn submitIn"):]
hold("amdgpu_ib_schedule's order: memory sync, the address space's flush, the conditional execution, the host path's flush, the context control, the buffer, the invalidate, the fence, the count patched, the buffer switch",
     in_order(ib_schedule, ["ring->funcs->emit_mem_sync(ring);", "r = amdgpu_vm_flush(ring, job, need_pipe_sync);", "patch_offset = amdgpu_ring_init_cond_exec(ring);", "amdgpu_device_flush_hdp(adev, ring);", "amdgpu_ring_emit_cntxcntl(ring, status);", "amdgpu_ring_emit_ib(ring, job, ib, status);", "amdgpu_device_invalidate_hdp(adev, ring);", "r = amdgpu_fence_emit(ring, f, job, fence_flags);", "amdgpu_ring_patch_cond_exec(ring, patch_offset);", "amdgpu_ring_emit_switch_buffer(ring);"]), 1)
hold("submitIn's order is the same", in_order(submit_in, ["if s.*.sync { memSync(l, r) }", "pipelineSync(l, r)", "const second = if graphics { condExec(l, r) }", "hdpFlush(l, r)", "emit(l, r, packet3(PACKET3_CONTEXT_CONTROL, 1))", "indirect(l, r, address, length, s.*.space)", "writeRegister(l, r, loaded.HDP_DEBUG0, 1)", "fence(l, r, r.*.sent, true)\n    if graphics {\n        patchCondExec(l, r, second)", "        switchBuffer(l, r)\n    }\n    r.*.context"]), 1)
hold("amdgpu_vm_flush's order: the conditional execution, the wait for the last fence, the flush, the number, a fence, the count patched, two buffer switches",
     in_order(vm_flush_common, ["patch_offset = amdgpu_ring_init_cond_exec(ring);", "amdgpu_ring_emit_pipeline_sync(ring);", "amdgpu_ring_emit_vm_flush(ring, job->vmid, job->vm_pd_addr);", "amdgpu_gmc_emit_pasid_mapping(ring, job->vmid, job->pasid);", "r = amdgpu_fence_emit(ring, &fence, NULL, 0);", "amdgpu_ring_patch_cond_exec(ring, patch_offset);", "amdgpu_ring_emit_switch_buffer(ring);\n\t\tamdgpu_ring_emit_switch_buffer(ring);"]), 1)
hold("submitIn's flush part is in the same order", in_order(submit_in, ["const first = if graphics { condExec(l, r) }", "pipelineSync(l, r)", "writeRegister(l, r, baseRegister(s.*.space), s.*.directory >> 12)", "writeRegister(l, r, engines.VM_INVALIDATE_REQUEST,", "emit(l, r, packet3(PACKET3_PFP_SYNC_ME, 0))", "if s.*.lut { writeRegister(l, r, IH_VMID_0_LUT + s.*.space, s.*.pasid) }", "fence(l, r, r.*.sent, true)", "patchCondExec(l, r, first)", "switchBuffer(l, r)\n            switchBuffer(l, r)"]), 1)
hold("gmc_v8_0_emit_flush_gpu_tlb: the base register (0 to 7 from VM_CONTEXT0's, 8 to 15 from VM_CONTEXT8's) = the directory >> 12, then VM_INVALIDATE_REQUEST = 1 << n",
     int("reg = mmVM_CONTEXT0_PAGE_TABLE_BASE_ADDR + vmid;" in flush_tlb and "reg = mmVM_CONTEXT8_PAGE_TABLE_BASE_ADDR + vmid - 8;" in flush_tlb and "amdgpu_ring_emit_wreg(ring, reg, pd_addr >> 12);" in flush_tlb and "amdgpu_ring_emit_wreg(ring, mmVM_INVALIDATE_REQUEST, 1 << vmid);" in flush_tlb), 1)
hold("the wait for the flush: always, on VM_INVALIDATE_REQUEST; the pre-fetch parser's sync on the graphics ring", int("WAIT_REG_MEM_FUNCTION(0) |  /* always */" in vm_flush and "amdgpu_ring_write(ring, mmVM_INVALIDATE_REQUEST);" in vm_flush and "PACKET3(PACKET3_PFP_SYNC_ME, 0)" in vm_flush), 1)
hold("the wait for the last fence: memory, equal, the pre-fetch parser's on the graphics ring", int("WAIT_REG_MEM_MEM_SPACE(1) | /* memory */" in pipeline_sync and "WAIT_REG_MEM_FUNCTION(3) | /* equal */" in pipeline_sync and "WAIT_REG_MEM_ENGINE(usepfp)" in pipeline_sync), 1)
hold("Linux flushes at every job of an address space whose tables the processor writes", int("bool needs_flush = vm->use_cpu_for_update;" in ids_c and "job->vm_needs_flush = vm->use_cpu_for_update;" in ids_c and ".flush = true," in space_text), 1)
hold("a flush brings the wait for the last fence", int("if (job->vm_needs_flush || ring->has_compute_vm_bug)" in vm_c), 1)
# The entries (the study's 2.3, the source where it differs).
hold("a page of the card's memory: its offset in it (vram_base_offset 0 on a card that is no APU)", int("adev->vm_manager.vram_base_offset = 0;" in gmc8_c and "addr = vram_base + cursor.start;" in vm_c), 1)
hold("the card's memory is write-combined for a card not on XGMI: no snooped bit", int("vres->base.bus.caching = ttm_write_combined;" in vram_mgr_c and "mem->bus.caching == ttm_cached)\n\t\tflags |= AMDGPU_PTE_SNOOPED;" in ttm_c), 1)
hold("a system page: valid, system, snooped when cached (amdgpu_ttm_tt_pde_flags)", int("flags |= AMDGPU_PTE_SYSTEM;\n\n\t\tif (ttm->caching == ttm_cached)\n\t\t\tflags |= AMDGPU_PTE_SNOOPED;" in ttm_c), 1)
hold("readable, writeable as the mapping asks; executable from the mapping (amdgpu_vm_bo_update, gmc_v8_0_get_vm_pte)", int("update_flags &= ~AMDGPU_PTE_READABLE;" in vm_c and "update_flags &= ~AMDGPU_PTE_WRITEABLE;" in vm_c and "*flags |= mapping->flags & AMDGPU_PTE_EXECUTABLE;" in gmc8_c), 1)
hold("a directory entry: the table's card address (amdgpu_bo_gpu_offset) | valid", int("*addr = amdgpu_bo_gpu_offset(bo);" in gmc_common_c and "flags |= AMDGPU_PTE_VALID;" in ttm_c and "(s.*.vramStart + table) & engines.PTE_ADDRESS) | engines.AMDGPU_PTE_VALID" in space_text), 1)
hold("an entry written whole, its address & 0x0000FFFFFFFFF000 (amdgpu_gmc_set_pte_pde)", int("value = addr & 0x0000FFFFFFFFF000ULL;" in gmc_common_c and engine_names["PTE_ADDRESS"] == 0x0000FFFFFFFFF000), 1)
hold("the processor's writes then the host path flushed (amdgpu_vm_cpu_commit)", int("amdgpu_device_flush_hdp(p->adev, NULL);" in text_of("amdgpu_vm_cpu.c")), 1)
# Both kinds of fault interrupt in V1 (the study's 1.2, row 13): the
# memory's and the graphics block's (gfx_v8_0_late_init's priv_reg_irq and
# priv_inst_irq, a field each of CP_INT_CNTL_RING0).
hold("late_init's two graphics fault interrupts, each a field of CP_INT_CNTL_RING0, turned on by V1",
     int("r = amdgpu_irq_get(adev, &adev->gfx.priv_reg_irq, 0);" in gfx_c and "r = amdgpu_irq_get(adev, &adev->gfx.priv_inst_irq, 0);" in gfx_c and "WREG32_FIELD(CP_INT_CNTL_RING0, PRIV_REG_INT_ENABLE," in gfx_c and "WREG32_FIELD(CP_INT_CNTL_RING0, PRIV_INSTR_INT_ENABLE," in gfx_c and "compute.put(e, c, loaded.CP_INT_CNTL_RING0, rd(e, loaded.CP_INT_CNTL_RING0) | privateFaults())" in first_text), 1)
# A space runs on one ring at a time: this card flushes no address space
# another engine still uses (concurrent flushes only from Vega10 on; a space
# that needs a flush is taken idle on every other ring).
hold("no concurrent flush before Vega10 (amdgpu_vm_manager_init), a used space that needs a flush not taken (amdgpu_vmid_grab_used)",
     int("adev->vm_manager.concurrent_flush = !(adev->asic_type < CHIP_VEGA10 ||" in vm_c and "if (needs_flush && !adev->vm_manager.concurrent_flush)\n\t\t\tcontinue;" in ids_c and "if !idleBut(e, s, space, k) { return NONE }" in space_text), 1)
# A fault is the context's whose number its entry carries (Linux names the
# process by entry->pasid, the entry's bits 31:16 of its third word).
hold("a fault's process by the entry's number (gmc_v8_0_process_interrupt, tonga_ih_decode_iv)",
     int("amdgpu_vm_get_task_info(adev, entry->pasid, &task_info);" in gmc8_c and "entry->pasid = (dw[2] >> 16) & 0xffff;" in ih_c and "const number = (r.*.spaceWord[k] >> 16) & IH_VMID_0_LUT__PASID" in space_text and "pasidOf(s.*.owner[space]) != number" in space_text), 1)
# The fault taken as gmc_v8_0_process_interrupt takes it.
hold("a fault: page, status, client read, then VM_CONTEXT1_CNTL2 bit 0 set; nothing more when page and status are 0",
     int(in_order(fault_process, ["RREG32(mmVM_CONTEXT1_PROTECTION_FAULT_ADDR)", "RREG32(mmVM_CONTEXT1_PROTECTION_FAULT_STATUS)", "RREG32(mmVM_CONTEXT1_PROTECTION_FAULT_MCCLIENT)", "WREG32_P(mmVM_CONTEXT1_CNTL2, 1, ~1);", "if (!addr && !status)"]) == 1 and in_order(ring_text, ["rd(e, engines.VM_CONTEXT1_PROTECTION_FAULT_ADDR)", "rd(e, engines.VM_CONTEXT1_PROTECTION_FAULT_STATUS)", "rd(e, engines.VM_CONTEXT1_PROTECTION_FAULT_MCCLIENT)", "VM_CONTEXT1_CNTL2__CLEAR_PROTECTION_FAULT_STATUS_ADDR)", "if page == 0 && status == 0"]) == 1), 1)
hold("the client's four characters, byte 3 first", int("char block[5] = { mc_client >> 24," in gmc8_c), 1)
# No register these steps write is the display's but DMIF_ADDR_CALC.
written67 = set(re.findall(r"\b(?:put|putField)\(e, c, (?:engines\.|loaded\.|ring\.|compute\.)?(\w+)", graphics_text + first_text)) | set(re.findall(r"\bwr\(e, (?:engines\.|loaded\.|ring\.|compute\.)?(\w+)", graphics_text + space_text + first_text))
for name in sorted(written67):
    number = stage67_names.get(name, stage5_names.get(name, loaded_names.get(name, engine_names.get(name))))
    if number is None:
        continue
    in_display = any(runs[k] <= number <= runs[k + 1] for k in range(0, len(runs), 2))
    hold("%s (%#x) written by stage 6 or 7 is %s register of the display's" % (name, number, "the one" if name == "DMIF_ADDR_CALC" else "no"), int(in_display), int(name == "DMIF_ADDR_CALC"))
hold("DMIF_ADDR_CALC is written only where its fields differ", int("const dmifWrite = g.*.dmifWas & engines.DMIF_FIELDS != config & engines.DMIF_FIELDS" in graphics_text and "if dmifWrite {\n            compute.put(e, c, engines.DMIF_ADDR_CALC, config)" in graphics_text), 1)
# The two words held to the fields their registers have: DMIF_ADDR_CALC's
# two (dce_11_2_sh_mask.h), HDP_ADDR_CONFIG's nine (oss_3_0_sh_mask.h).
dmif_masks = defines(where("dce_11_2_sh_mask.h"))
hdp_masks = defines(where("oss_3_0_sh_mask.h"))
dmif_fields = 0
for k, v in dmif_masks.items():
    if k.startswith("DMIF_ADDR_CALC__") and k.endswith("_MASK"):
        dmif_fields |= v
hdp_fields = 0
for k, v in hdp_masks.items():
    if k.startswith("HDP_ADDR_CONFIG__") and k.endswith("_MASK"):
        hdp_fields |= v
hold("DMIF_ADDR_CALC's fields are the header's two (0x30000070)", int(dmif_fields == 0x30000070 and "pub const DMIF_FIELDS: usize = dce_11_2.DMIF_ADDR_CALC__ADDR_CONFIG_PIPE_INTERLEAVE_SIZE | dce_11_2.DMIF_ADDR_CALC__ADDR_CONFIG_ROW_SIZE" in engines_text), 1)
hold("HDP_ADDR_CONFIG's fields are the header's nine (0x73773777)", int(hdp_fields == 0x73773777 and engines_text.count("oss_3_0.HDP_ADDR_CONFIG__") == 9), 1)
print("stages 6 and 7: %d numbers of gpu_graphics.mlx, gpu_space.mlx, gpu_first_space.mlx and gpu_ring.mlx held against Linux's files, %d wrong" % (held - stage67_before, bad - stage67_bad_before))

# ---- The programs' work: gpu_work.mlx (the native calls 80 to 85). Beside
# the files above: Mesa mesa-24.0.0's src/amd/common/sid.h (as sid.h).
if not os.path.exists(where("sid.h")):
    leave("the programs' work is not held: not in %s: sid.h (Mesa mesa-24.0.0's src/amd/common/sid.h)" % hdr)
calls_before = held
calls_bad_before = bad
work_text = open(os.path.join(here, "gpu_work.mlx")).read()
gpucard_text = open(os.path.join(here, "..", "..", "..", "std", "src", "gpucard.mlx")).read()
driver_packets = open(os.path.join(here, "..", "vulkan", "packets.mlx")).read()
vid_text = open(where("vid.h")).read()
vid_values = defines(where("vid.h"))
gfx8_regs = defines(where("gfx_8_0_d.h"))
sid_h = text_of("sid.h")
device_c = text_of("amdgpu_device.c")

def work_value(name):
    m = re.search(r"pub const %s: \w+ = ([0-9A-Fa-fx *]+)\n" % name, work_text)
    return eval(m.group(1)) if m else None

def shift_of(macro):
    m = re.search(r"#\s*define\s+%s\(x\)\s+\(\(x\) << (\d+)\)" % macro, vid_text)
    return int(m.group(1)) if m else None

def bit_of(macro):
    m = re.search(r"#\s*define\s+%s\s+\(1 << (\d+)\)" % macro, vid_text)
    return int(m.group(1)) if m else None

def field(low, next_field):
    return ((1 << (next_field - low)) - 1) << low

# What a program's stream may hold: gpu_stream.mlx, its own constants.
stream_text = open(os.path.join(here, "gpu_stream.mlx")).read()

def stream_value(name):
    m = re.search(r"^(?:pub )?const %s(?:: \w+)? = ([0-9A-Fa-fx |*]+)(?: //.*)?\n" % name, stream_text, re.M)
    return eval(m.group(1)) if m else -1

# The packets it knows, each vid.h's; WAIT_REG_MEM, INDIRECT_BUFFER and the
# ones that take registers or words from memory not among them.
STREAM_PACKETS = ("NOP", "CLEAR_STATE", "DISPATCH_DIRECT", "DRAW_INDEX_2", "CONTEXT_CONTROL", "INDEX_TYPE", "DRAW_INDEX_AUTO", "NUM_INSTANCES", "WRITE_DATA", "PFP_SYNC_ME", "SURFACE_SYNC", "EVENT_WRITE", "EVENT_WRITE_EOP", "RELEASE_MEM", "DMA_DATA", "ACQUIRE_MEM", "SET_CONTEXT_REG", "SET_SH_REG", "SET_UCONFIG_REG")
for name in STREAM_PACKETS:
    hold("a stream's %s" % name, stream_value(name), vid_values.get("PACKET3_" + name))
hold("the packets a stream may have are those alone", int(sorted(set(re.findall(r"\bop == ([A-Z][A-Z_0-9]+)", stream_text))) == sorted(STREAM_PACKETS)), 1)
for block, name in (("SH", "SH_START"), ("CONTEXT", "CONTEXT_START"), ("UCONFIG", "UCONFIG_START")):
    hold("%s (vid.h's, in bytes)" % name, stream_value(name), 4 * vid_values.get("PACKET3_SET_%s_REG_START" % block))
    hold("the words of a SET_%s_REG's range" % block, stream_value("BLOCK_WORDS"), vid_values.get("PACKET3_SET_%s_REG_END" % block) - vid_values.get("PACKET3_SET_%s_REG_START" % block))
hold("COMPUTE_FIRST, the compute shaders' first register", stream_value("COMPUTE_FIRST"), 4 * gfx8_regs.get("mmCOMPUTE_DISPATCH_INITIATOR"))
hold("COMPUTE_VMID is named by no stream", int("COMPUTE_VMID" not in re.sub(r"//.*", "", stream_text)), 1)
for macro in ("CC0_UPDATE_LOAD_ENABLES", "CC1_UPDATE_SHADOW_ENABLES"):
    m = re.search(r"#define\s+%s\(x\)\s+\(\(\(unsigned\)\(x\)&(0x[0-9a-fA-F]+)\) << (\d+)\)" % macro, sid_h)
    hold("CC_UPDATE (sid.h's %s)" % macro, stream_value("CC_UPDATE"), int(m.group(1), 16) << int(m.group(2)) if m else None)
# WRITE_DATA's destination: bits 8 up to WR_ONE_ADDR; memory, L2, memory
# direct taken; a register and GDS not.
hold("WRITE_DST (vid.h's DST_SEL up to WR_ONE_ADDR)", stream_value("WRITE_DST"), field(shift_of("WRITE_DATA_DST_SEL"), bit_of("WR_ONE_ADDR")))
hold("WRITE_DST_SHIFT", stream_value("WRITE_DST_SHIFT"), shift_of("WRITE_DATA_DST_SEL"))
hold("WRITE_ALLOWED (DST_SEL, WR_ONE_ADDR, WR_CONFIRM)", stream_value("WRITE_ALLOWED"), 0xF << shift_of("WRITE_DATA_DST_SEL") | 1 << bit_of("WR_ONE_ADDR") | 1 << bit_of("WR_CONFIRM"))
write_doc = vid_text[vid_text.index("WRITE_DATA_DST_SEL(x)"):vid_text.index("WR_ONE_ADDR")]
hold("WRITE_DATA's destinations: 0 a register, 1 memory, 2 L2, 3 GDS, 5 memory direct", int(all(t in write_doc for t in ("0 - register", "1 - memory (sync - via GRBM)", "2 - gl2", "3 - gds", "5 - memory (async - direct)"))), 1)
hold("WRITE_MEMORY_ASYNC", stream_value("WRITE_MEMORY_ASYNC"), 5)
hold("WRITE_DATA: 1, 2 and 5 taken on the compute ring, 5 alone on the graphics ring", int("good = word & ~WRITE_ALLOWED == 0 && (target == 1 || target == 2 || target == WRITE_MEMORY_ASYNC)" in stream_text and "good = word & ~WRITE_ALLOWED == 0 && (word & WRITE_DST) >> WRITE_DST_SHIFT == WRITE_MEMORY_ASYNC" in stream_text), 1)
# DMA_DATA: the selects to the next field, the addresses taken and GDS not,
# the data word, the sync, the register address spaces; seven words with
# its header.
hold("DMA_DST (vid.h's DST_SEL up to DST_CACHE_POLICY)", stream_value("DMA_DST"), field(shift_of("PACKET3_DMA_DATA_DST_SEL"), shift_of("PACKET3_DMA_DATA_DST_CACHE_POLICY")))
hold("DMA_DST_L2", stream_value("DMA_DST_L2"), 3 << shift_of("PACKET3_DMA_DATA_DST_SEL"))
hold("DMA_SRC (vid.h's SRC_SEL up to CP_SYNC)", stream_value("DMA_SRC"), field(shift_of("PACKET3_DMA_DATA_SRC_SEL"), bit_of("PACKET3_DMA_DATA_CP_SYNC")))
hold("DMA_SRC_GDS", stream_value("DMA_SRC_GDS"), 1 << shift_of("PACKET3_DMA_DATA_SRC_SEL"))
dma_doc = vid_text[vid_text.index("#define\tPACKET3_DMA_DATA"):vid_text.index("PACKET3_DMA_DATA_CP_SYNC")]
hold("DMA_DATA's selects: an address 0 and 3, GDS 1, the data 2", int(all(t in dma_doc for t in ("0 - DST_ADDR using DAS", "1 - GDS", "3 - DST_ADDR using L2", "0 - SRC_ADDR using SAS", "2 - DATA", "3 - SRC_ADDR using L2"))), 1)
hold("DMA_SYNC", stream_value("DMA_SYNC"), 1 << bit_of("PACKET3_DMA_DATA_CP_SYNC"))
hold("DMA_DIS_WC", stream_value("DMA_DIS_WC"), 1 << bit_of("PACKET3_DMA_DATA_DIS_WC"))
hold("DMA_RAW_WAIT", stream_value("DMA_RAW_WAIT"), 1 << bit_of("PACKET3_DMA_DATA_CMD_RAW_WAIT"))
hold("DMA_BYTES (BYTE_COUNT, up to DIS_WC)", stream_value("DMA_BYTES"), (1 << bit_of("PACKET3_DMA_DATA_DIS_WC")) - 1 if "BYTE_COUNT [20:0]" in dma_doc else None)
hold("DMA_DATA's command on both rings: BYTE_COUNT, DIS_WC and RAW_WAIT, so no register's address (SAS, DAS)", int(stream_text.count("return n != 6 || word & ~(DMA_BYTES | DMA_DIS_WC | DMA_RAW_WAIT) == 0") == 1 and stream_text.count("good = copyWord(n, word)") == 2 and (stream_value("DMA_BYTES") | stream_value("DMA_DIS_WC") | stream_value("DMA_RAW_WAIT")) & (1 << bit_of("PACKET3_DMA_DATA_CMD_SAS") | 1 << bit_of("PACKET3_DMA_DATA_CMD_DAS")) == 0), 1)
hold("DMA_DATA_SRC_SEL_DATA, the kernel's fill", work_value("DMA_DATA_SRC_SEL_DATA"), 2 << shift_of("PACKET3_DMA_DATA_SRC_SEL"))
hold("DMA_DATA_CP_SYNC, the kernel's fill", work_value("DMA_DATA_CP_SYNC"), 1 << bit_of("PACKET3_DMA_DATA_CP_SYNC"))
hold("the kernel's fill a packet is under BYTE_COUNT's 21 bits and the driver's most", int(work_value("FILL_BYTES") < (1 << 21) and work_value("FILL_BYTES") <= eval(re.search(r"pub const DMA_MOST_BYTES: usize = (\d+)", driver_packets).group(1))), 1)
# RELEASE_MEM and EVENT_WRITE_EOP: the interrupt select (vid.h's INT_SEL, up
# to DATA_SEL) 0 in a program's; their lengths as gfx_v8_0.c writes them.
# RELEASE_MEM's event is the one gfx_v8_0_ring_emit_fence_compute writes,
# its caches vid.h's, its data select 0 to 3 and its destination 0 or 1.
hold("RELEASE_ALLOWED: DATA_SEL to 3, DST_SEL to 1, no INT_SEL", stream_value("RELEASE_ALLOWED"), 3 << shift_of("DATA_SEL") | 1 << shift_of("DST_SEL"))
hold("RELEASE_CACHES", stream_value("RELEASE_CACHES"), sum(1 << bit_of(name) for name in ("EOP_TCL1_VOL_ACTION_EN", "EOP_TC_VOL_ACTION_EN", "EOP_TC_WB_ACTION_EN", "EOP_TCL1_ACTION_EN", "EOP_TC_ACTION_EN")))
hold("INT_SEL's values: 1 an interrupt alone, 2 when the write is confirmed", int("1 - interrupt only (DATA_SEL = 0)" in vid_text and "2 - interrupt when data write is confirmed" in vid_text), 1)
hold("RELEASE_MEM, DMA_DATA: 6 words on the compute ring (gfx_v8_0.c, vid.h)", int("PACKET3(PACKET3_RELEASE_MEM, 5)" in gfx_c and "7. COMMAND [30:21] | BYTE_COUNT [20:0]" in dma_doc and "if op == RELEASE_MEM || op == DMA_DATA || op == ACQUIRE_MEM { return count == 6 }" in stream_text), 1)
hold("EVENT_WRITE_EOP: 5 words (gfx_v8_0.c)", int("PACKET3(PACKET3_EVENT_WRITE_EOP, 4)" in gfx_c and "if op == EVENT_WRITE_EOP { return count == 5 }" in stream_text), 1)
# The events: VGT_EVENT_TYPE's numbers, with the index vid.h's table of
# EVENT_INDEX gives a partial flush (4) and an end of pipe (5).
events = {}
for m in re.finditer(r"^\s*(\w+)\s*=\s*(0x[0-9a-f]+)", re.search(r"typedef enum VGT_EVENT_TYPE \{(.*?)\}", text_of("gfx_8_0_enum.h"), re.S).group(1), re.M):
    events[m.group(1)] = int(m.group(2), 16)
index_doc = vid_text[vid_text.index("EVENT_INDEX(x)"):vid_text.index("EVENT_INDEX(x)") + 700]
hold("EVENT_INDEX: 4 the partial flushes, 5 the ends of a pipe", int("4 - *S_PARTIAL_FLUSH" in index_doc and "5 - EOP events" in index_doc), 1)
def event_words(name):
    m = re.search(r"const %s = \[_\]u32\{([^}]*)\}" % name, stream_text)
    return [int(v, 0) for v in m.group(1).split(",")]
hold("EVENTS", int(event_words("EVENTS") == [4 << 8 | events["CS_PARTIAL_FLUSH"], 4 << 8 | events["VS_PARTIAL_FLUSH"], 4 << 8 | events["PS_PARTIAL_FLUSH"], events["PIPELINESTAT_START"], events["PIPELINESTAT_STOP"], events["FLUSH_AND_INV_DB_META"], events["FLUSH_AND_INV_CB_META"]]), 1)
hold("RELEASE_EVENT, the compute ring's end of pipe", stream_value("RELEASE_EVENT"), 5 << 8 | events["CACHE_FLUSH_AND_INV_TS_EVENT"])
hold("FLUSH_EVENT, the compute ring's one event", stream_value("FLUSH_EVENT"), 4 << 8 | events["CS_PARTIAL_FLUSH"])
hold("END_EVENTS", int(event_words("END_EVENTS") == [5 << 8 | events["FLUSH_AND_INV_CB_DATA_TS"], 5 << 8 | events["FLUSH_AND_INV_DB_DATA_TS"]]), 1)
# The raster configuration a stream may set is the one gfx_v8_0_raster_
# config gives Polaris 10.
raster = re.search(r"case CHIP_POLARIS10:\s*\*rconf \|= (.*?);\s*\*rconf1 \|= (.*?);", gfx_c, re.S)
def raster_word(text):
    total = 0
    for macro, value in re.findall(r"(\w+)\((\d+)\)", text):
        total |= int(value) << gfx8_masks.get("PA_SC_RASTER_CONFIG%s__%s__SHIFT" % ("_1" if macro.startswith("SE_PAIR") or macro.endswith("_1") else "", macro), 99)
    return total
gfx8_masks = defines(where("gfx_8_0_sh_mask.h"))
if raster is not None:
    hold("RASTER_CONFIG (gfx_v8_0.c's Polaris 10)", stream_value("RASTER_CONFIG"), raster_word(raster.group(1)))
    hold("RASTER_CONFIG_1", stream_value("RASTER_CONFIG_1"), raster_word(raster.group(2)))
else:
    hold("gfx_v8_0_raster_config's Polaris 10", 0, 1)
# The pixel's W and the weights it needs one of.
hold("PS_INPUTS_W", stream_value("PS_INPUTS_W"), gfx8_masks.get("SPI_PS_INPUT_ENA__POS_W_FLOAT_ENA_MASK"))
hold("PS_INPUTS_PERSPECTIVE", stream_value("PS_INPUTS_PERSPECTIVE"), sum(gfx8_masks.get("SPI_PS_INPUT_ENA__PERSP_%s_ENA_MASK" % name, 0) for name in ("SAMPLE", "CENTER", "CENTROID", "PULL_MODEL")))
# Every register and field the table names, against Linux's headers (the
# names are registers/gfx8.mlx's, generated from Mesa's database: tests/520
# holds those; what Linux names as well is held here a second time).
gfx8_module = open(os.path.join(here, "..", "registers", "gfx8.mlx")).read()
gfx8_named = dict((a, int(v, 0)) for a, v in re.findall(r"^pub const (\w+)(?:: \w+)? = (0x[0-9A-Fa-f]+|\d+)(?: //.*)?$", gfx8_module, re.M))
stream_names = sorted(set(re.findall(r"\bgfx\.([A-Z]\w*)", stream_text)))
mesa_only = 0
for name in stream_names:
    linux = gfx8_masks.get(name + "_MASK") if "__" in name else gfx8_regs.get("mm" + name)
    if linux is None:
        mesa_only += 1
        continue
    hold("a stream's %s" % name, gfx8_named.get(name, -1), linux if "__" in name else 4 * linux)
print("a program's stream: %d registers and fields of gpu_stream.mlx's table, %d of them held against Linux's headers, %d Mesa's names alone (tests/520)" % (len(stream_names), len(stream_names) - mesa_only, mesa_only))
# The end of the waves of one address space: gfx_v8_0_ring_soft_recovery's
# word.
recovery = gfx_c[gfx_c.index("static void gfx_v8_0_ring_soft_recovery("):]
recovery = recovery[:recovery.index("}\n")]
hold("SQ_CMD as gfx_v8_0_ring_soft_recovery writes it", int(all(t in recovery for t in ("SQ_CMD, CMD, 0x03", "SQ_CMD, MODE, 0x01", "SQ_CMD, CHECK_VMID, 1", "SQ_CMD, VM_ID, vmid", "WREG32(mmSQ_CMD, value)")) and "gfx_8_0.SQ_CMD, 3 | 1 << gfx_8_0.SQ_CMD__MODE__SHIFT | gfx_8_0.SQ_CMD__CHECK_VMID | number << gfx_8_0.SQ_CMD__VM_ID__SHIFT)" in work_text and gfx8_masks["SQ_CMD__CMD__SHIFT"] == 0), 1)
hold("FILL_PACKET_WORDS (DMA_DATA's header and six words)", work_value("FILL_PACKET_WORDS"), 7 if "7. COMMAND [30:21] | BYTE_COUNT [20:0]" in dma_doc else None)
# The watchdog: Linux's job timeout for the graphics (and copy) rings, the
# compute rings' longer one said beside it.
gfx_timeout = re.search(r"adev->gfx_timeout = msecs_to_jiffies\((\d+)\);", device_c)
compute_timeout = re.search(r"adev->compute_timeout =  msecs_to_jiffies\((\d+)\);", device_c)
hold("HANG_NS (Linux's gfx_timeout)", work_value("HANG_NS"), int(gfx_timeout.group(1)) * 1000000 if gfx_timeout else None)
hold("the compute rings' timeout said as Linux's 60 s", int(compute_timeout is not None and int(compute_timeout.group(1)) == 60000 and "its compute one is 60 s" in work_text), 1)
# The fragment: gmc_v8_0's amdgpu_vm_adjust_size(adev, 64, 9, ...), taken
# when amdgpu_vm_fragment_size is -1 (the default).
fragment = re.search(r"amdgpu_vm_adjust_size\(adev, \d+, (\d+), \d+, \d+\);", gmc8_c)
hold("FRAGMENT (gmc_v8_0's default fragment of 2^9 pages)", work_value("FRAGMENT"), (4096 << int(fragment.group(1))) if fragment and "adev->vm_manager.fragment_size = fragment_size_default;" in text_of("amdgpu_vm.c") else None)
# The calls against the spec and std.gpucard.
hold("FIRST_CALL (the spec's gpu_memory)", work_value("FIRST_CALL"), int(re.search(r'<Call n="(\d+)">gpu_memory\(', spec_text).group(1)))
hold("the six calls in the spec from it", int(all(re.search(r'<Call n="%d">%s\(' % (work_value("FIRST_CALL") + k, name), spec_text) is not None for k, name in enumerate(("gpu_memory", "gpu_memory_of", "gpu_map", "gpu_unmap", "gpu_submit", "gpu_fence")))), 1)
hold("STREAM_BYTES (the spec's record)", work_value("STREAM_BYTES"), int(re.search(r"each stream a record of (\d+) bytes", spec_text).group(1)))
memory_flags = re.search(r"card memory (\d+), the system's (\d+), either (\d+).*?may map it (0x[0-9a-f]+).*?write-combined (0x[0-9a-f]+), zeroed (0x[0-9a-f]+).*?4 GiB of the card's addresses (0x[0-9a-f]+).*?another process (0x[0-9a-f]+)", spec_text)
memory_struct = gpucard_text[gpucard_text.index("pub const Memory = struct"):]
for k, name in enumerate(("CARD", "SYSTEM", "EITHER", "PROCESSOR", "WRITE_COMBINED", "ZEROED", "LOW", "SHAREABLE")):
    hold("gpu_memory's %s (the spec)" % name, work_value(name), int(memory_flags.group(k + 1), 0))
    std_value = re.search(r"pub const %s: usize = ([0-9x<> ]+)\n" % name, memory_struct)
    hold("gpu_memory's %s (std.gpucard)" % name, work_value(name), eval(std_value.group(1)) if std_value else None)
engines_spec = re.search(r"engine u32 \(graphics (\d+), compute (\d+), copy (\d+)", spec_text)
for k, name in enumerate(("GRAPHICS", "COMPUTE", "COPY")):
    hold("a stream's engine %s (the spec)" % name, work_value(name), int(engines_spec.group(k + 1)))
for name in ("READ", "WRITE", "EXECUTE"):
    hold("gpu_map's %s (the spec)" % name, work_value(name), STAGE67_LINUX.get(name))
hold("WHY_RING_DOWN (the spec's why 4, std.gpucard)", work_value("WHY_RING_DOWN"), int(re.search(r"pub const RING_DOWN: u32 = (\d+)", gpucard_text).group(1)))
print("the programs' work: %d numbers of gpu_work.mlx held against Linux's and Mesa's files, the spec and std.gpucard, %d wrong" % (held - calls_before, bad - calls_bad_before))
# ---- Stage 8's messages, and the memory clock's switch (gpu_power.mlx,
# gpu_power_memory.mlx, against smu7_ppsmc.h, smu7.h, smu74.h,
# smu7_hwmgr.c and polaris10_smumgr.c): every message and answer by its
# number, the three soft registers' places, the handshakes' bits, the bit
# of the sequencer's word 13, the six words of the leakage's counters in
# their order, and the order of the switch: the handshakes off before the
# levels go on, the counters after them, the highest level's mask last; on
# the way back the boot level's mask, its clock, then the levels off. (What
# Linux's display code writes for its marks is in no file here.)
power_before = held
power_bad_before = bad
power_text = open(os.path.join(here, "gpu_power.mlx")).read()
messages = 0
for name, value in re.findall(r"^pub const (PPSMC_\w+): usize = (0x[0-9A-Fa-f]+)$", power_text, re.M):
    messages += 1
    hold("%s is smu7_ppsmc.h's" % name, int(value, 0), ppsmc.get(name))
hold("the messages of the memory clock's switch are among them", int(all("pub const %s: usize" % n in power_text for n in ("PPSMC_MSG_MCLKDPM_SetEnabledMask", "PPSMC_MSG_MCLKDPM_Enable", "PPSMC_MSG_MCLKDPM_Disable", "PPSMC_MSG_SetVBITimeout", "PPSMC_HasDisplay", "PPSMC_MSG_EnableFFC", "PPSMC_MSG_DisableFFC"))), 1)
for field_name in ("PreVBlankGap", "VBlankTimeout", "VoltageChangeTimeout", "HandshakeDisables"):
    hold("Soft__%s is SMU74_SoftRegisters'" % field_name, number_of(power_text, "Soft__" + field_name), c_struct_offset(smu74_h, "SMU74_SoftRegisters", field_name))
for name in ("SMU7_VCE_SCLK_HANDSHAKE_DISABLE", "SMU7_UVD_MCLK_HANDSHAKE_DISABLE", "SMU7_VCE_MCLK_HANDSHAKE_DISABLE"):
    hold("%s is smu7.h's" % name, number_of(power_text, name), smu7_h.get(name))
hold("smu7_check_mc_firmware asks bit 23 of the word 13", int("ixMC_IO_DEBUG_UP_13" in c_function(text_of("smu7_hwmgr.c"), "static int smu7_check_mc_firmware") and "if (tmp & (1 << 23)) {" in c_function(text_of("smu7_hwmgr.c"), "static int smu7_check_mc_firmware") and "pub const UP_13_FFC: usize = 1 << 23\n" in power_text), 1)
levels_c = c_function(text_of("smu7_hwmgr.c"), "static int smu7_enable_sclk_mclk_dpm")
polaris_c = levels_c[levels_c.index("} else {\n\t\t\tcgs_write_ind_register(hwmgr->device, CGS_IND_REG__SMC, ixLCAC_MC0_CNTL, 0x5);"):]
counters_c = [(a, int(v, 16)) for a, v in re.findall(r"CGS_IND_REG__SMC, (ixLCAC_\w+), (0x[0-9a-f]+)\)", polaris_c) if v != "0x400009"]
counters_ours = [(a, int(v, 16)) for a, v in re.findall(r"\[_\]usize\{ (ixLCAC_\w+), (0x[0-9a-f]+) \}", power_text[power_text.index("const LCAC = "):].split("\n")[0])]
hold("the six words of the leakage's counters are Linux's for Polaris 10, in its order", int(len(counters_c) == 6 and counters_ours == counters_c), 1)
hold("smu7_enable_sclk_mclk_dpm: the handshakes off, the levels on, the counters", int(in_order(levels_c, ["smu7_disable_handshake_uvd(hwmgr)", "PPSMC_MSG_MCLKDPM_Enable", "MC_SEQ_CNTL_3, CAC_EN, 0x1", "ixLCAC_MC0_CNTL, 0x5"])), 1)
switch_text = function_body(power_text, "fn memorySwitch")
hold("memorySwitch: the marks, the handshakes, the microcode's kind, the levels on, the boot level alone, the counters, the levels above it", int(in_order(switch_text, ["KEPT_MARK, place, mark", "SMU7_UVD_MCLK_HANDSHAKE_DISABLE | SMU7_VCE_MCLK_HANDSHAKE_DISABLE", "tell(e, p, p.*.memoryFfc, 0)", "tell(e, p, PPSMC_MSG_MCLKDPM_Enable, 0)", "memoryEnable(e, p, p.*.memoryBootLevel)", "memoryCounters(e, p)", "memoryEnable(e, p, level)", "memoryHolds(e, p)"])), 1)
# (memoryBack's way down begins at the mask; before it stands the short way
# for levels that are off already. The words are put back in memoryWas,
# which goes by the SMC's status first.)
way_down = function_body(power_text, "fn memoryBack")
way_down = way_down[way_down.index("PPSMC_MSG_MCLKDPM_SetEnabledMask"):]
hold("memoryBack: the boot level's mask, its clock, the levels off, the words", int(in_order(way_down, ["PPSMC_MSG_MCLKDPM_SetEnabledMask", "!memoryReached(e, p, p.*.memoryBootLevel)", "PPSMC_MSG_MCLKDPM_Disable", "return memoryWas(e, p)"]) and "memoryWords(" not in way_down and in_order(function_body(power_text, "fn memoryWas"), ["p.*.memoryLevels = memoryRuns(e)", "memoryWords(e, p)"])), 1)
print("stage 8's messages (%d) and the memory clock's switch: %d numbers and facts of gpu_power.mlx held against Linux's files, %d wrong" % (messages, held - power_before, bad - power_bad_before))
# ---- The engines' files on the generated modules: each constant that
# names a generated register, field or enum value names the one of its own
# name, in the block whose Linux header has that name with that number; no
# register, field or enum value of those headers is typed as a number in
# these files any more.
names_before = held
names_bad_before = bad
BLOCK_HEADERS = ("gmc_8_1", "oss_3_0", "bif_5_0", "gfx_8_0", "smu_7_1_3", "dce_11_2")
block_regs = dict((m, defines(where(m + "_d.h"))) for m in BLOCK_HEADERS)
block_masks = dict((m, defines(where(m + "_sh_mask.h"))) for m in BLOCK_HEADERS)
block_enums = {}
for m in re.finditer(r"typedef enum (\w+) \{(.*?)\} \w+;", text_of("gfx_8_0_enum.h"), re.S):
    block_enums[m.group(1)] = dict((a, int(v, 0)) for a, v in re.findall(r"(\w+)\s*=\s*(0x[0-9a-fA-F]+|\d+)", m.group(2)))

def header_number(module, enum, name):
    # What Linux's header of the block gives the name (None: nothing).
    if enum is not None:
        return block_enums.get(enum, {}).get(name) if module == "gfx_8_0" else None
    if name.startswith("ix"):
        return block_regs[module].get(name)
    if name.endswith("__SHIFT"):
        return block_masks[module].get(name)
    if "__" in name:
        return block_masks[module].get(name + "_MASK")
    return block_regs[module].get("mm" + name)

moved_files = ("gpu_engines.mlx", "gpu_smc_sdma.mlx", "gpu_compute.mlx", "gpu_graphics.mlx", "gpu_first_space.mlx", "gpu_power.mlx", "gpu_power_memory.mlx")
del ALIASES[:]
for name in moved_files:
    constants(open(os.path.join(here, name)).read())
named = list(ALIASES)
for name, target in named:
    parts = target.split(".")
    module, enum = parts[0], (parts[1] if len(parts) == 3 else None)
    hold("%s names the generated %s of its own name" % (name, target), int(parts[-1] == name and module in BLOCK_HEADERS), 1)
    hold("%s (%s) is the header's" % (name, target), GENERATED[target], header_number(module, enum, name) if module in BLOCK_HEADERS else None)
# (Two of stage 5's own values have a register's name of the bus interface,
# the values CP_DEVICE_ID and CP_MAX_CONTEXT are given: no register.)
VALUES_NAMED_AS_REGISTERS = {"DEVICE_ID", "MAX_CONTEXT"}
typed = 0
for name in moved_files + (os.path.join("..", "..", "..", "tests", "support", "engine_card.mlx"),):
    for const, value, inside in constants(open(os.path.join(here, name)).read()):
        if any(const == a for a, _ in named) or const in VALUES_NAMED_AS_REGISTERS:
            continue
        hits = [m for m in BLOCK_HEADERS if header_number(m, None, const) == value]
        hits += ["gfx_8_0 enum " + e for e in ("MTYPE", "SH_MEM_ALIGNMENT_MODE", "SH_MEM_ADDRESS_MODE") if block_enums[e].get(const) == value]
        if hits:
            typed += 1
            print("TYPED %s: %s = %#x is the header's (%s): name it through ../registers" % (name, const, value, ", ".join(hits)))
hold("no register, field or enum value typed as a number in the engines' files", typed, 0)
# The register a step reads or writes is named where it is used, never a
# number written in its place: the argument after the engines (and after
# the step's own state, for put) of every register access in these files.
ACCESS = re.compile(r"\b(?:rd|wr|set|smc|smcRead|smcWrite|smcField|smcWait|alter|whereDiffers)\(e, (\w+)|\bput\(e, (?:(?:c|l), )?(\w+)")
literal = 0
accesses = 0
for name in moved_files:
    for number, line in enumerate(open(os.path.join(here, name)), 1):
        if line.strip().startswith("//"):
            continue
        for m in ACCESS.finditer(line):
            accesses += 1
            first = m.group(1) or m.group(2)
            if re.match(r"\d", first):
                literal += 1
                print("TYPED %s:%d: register %s is a number written in its place: name it through ../registers" % (name, number, first))
hold("every register the engines' files read or write is named (%d accesses), none a number in its place" % accesses, literal, 0)
print("the engines' registers: %d constants of the engines' files name a generated register, field or enum value; %d numbers held, %d wrong" % (len(named), held - names_before, bad - names_bad_before))
sys.exit(1 if bad or rom_bad or wrong or display_bad or audio_bad else 0)
