# Our Vulkan driver for the RX 580: its shader code

brixOS is to get a complete Vulkan driver of its own for the AMD Radeon
RX 580 (Polaris 10, the card generation GFX8), written in Mlx, no Mesa
port. It follows a study of the driver written for this work (the
driver's stages, the card's command streams, the shaders, the kernel's
side, each held against Mesa's and Linux's sources; the study is not
kept in the repository, its section numbers are given here where it is
followed). This directory holds the first part, the one that needs no
card: the card's instruction set, a compiler from SPIR-V to it, and an
interpreter that runs the compiler's output on the host; and the driver's
stages (a), the device found and listed, and (b), compute (below), which
programs on brixOS link in.

## What stands

| File | Lines | What it is |
| --- | ---: | --- |
| `isa.mlx` | 1492 | The instructions GFX8 has, with their formats and numbers: 946, generated (below) |
| `encode.mlx` | 479 | An instruction as a record, and its words for the card; the operand numbers, the inline constants, the wait word |
| `decode.mlx` | 765 | The words back into the record, and the record as text in LLVM's syntax (the disassembler) |
| `wave.mlx` | 2712 | The interpreter: a wave of 64 lanes, a compute dispatch started as the card starts it, or a wave of vertices or of pixels in their quads |
| `card_texture.mlx` | 446 | The card's texture unit: an image's and a sampler's descriptor read, a sample, gather, load or size answered |
| `shader_ir.mlx` | 5430 | The compiler's front: SPIR-V read into SSA values with block parameters, functions written out where they are called, division lowered, uniform and varying values marked |
| `shader_math.mlx` | 459 | GLSL.std.450 in the card's instructions |
| `shader_code.mlx` | 2848 | The compiler's back: selection, control flow on the exec mask, registers, waits, wait states, assembly, the shader's facts |
| `shader.mlx` | 97 | The compiler as the driver calls it: `shader.compileWith(spirv, &layout, allocator, words, &facts, &failure)`, `shader.compile` without a layout |

What the compiler takes is said at the head of `shader_ir.mlx`: compute,
vertex and fragment shaders of 32-bit integers, floats and booleans with
their vectors, matrices, structures and arrays; function calls; control
flow of any structured shape (switches, breaks, returns in the middle,
discard, OpPhi); uniform buffers by any index; up to four descriptor sets
and arrays in them; images sampled, gathered, fetched and asked for their
size; differences between pixels; GLSL.std.450 but for its doubles and its
interpolation at other places. That is what ANGLE
writes for WebGL 1, for WebKit's compositor and for its own work: the 212
modules in `tests/support/angle_shaders.bin`, taken from WebKit running
its test pages. Everything else is refused with the opcode and the word
where it stands: storage images, texel buffers, multisampled images,
inputs per sample, atomics, clip distances.
Registers are never spilled to memory. A shader that holds more values at
once than the card has vector registers for (256 less the entry ones: 44
vectors of four live at once fit, 80 do not) is refused; no module of
ANGLE's own comes near.
What a compile costs in memory: its tables, 24 MB, made at the first
compile and kept; at most 81 KB of values, given back when it is done; and
at most 640 KB of stack: a module nested deeper is refused.
Division and remainder by a variable are Mesa's reciprocal sequence
(nir_lower_idiv.c's emit_udiv and emit_idiv, about nineteen operations
with a float reciprocal in them), by a constant power of two a shift or a
mask, and by any other constant the high half of a product with the
divisor's fixed-point reciprocal and a shift (`planDivision`, after
Granlund and Montgomery's "Division by Invariant Integers using
Multiplication"): v_mul_hi_u32 and one shift for most divisors (255 is
0x80808081 and 7 places, 13 is 0x4EC4EC4F and 2), a shift before it for an
even divisor that needs one, three more operations where the multiplier
has 33 bits (7, 19, 21, ...); exact for every 32-bit dividend, and no
float in it. A signed division by a constant is the same on the absolute
value, with the sign put back.
What a kernel writes twice is computed once: a node that repeats an
earlier node of its list (the same operation on the same values; never a
load, whose word may have changed) is that node (`mergeRepeats`), and a
literal a VOP3 instruction cannot carry is moved into a vector register
once for its list and the lists inside it (`inVector`). The builders
write a pixel's place, a limit less one or a push constant wherever
they need it; for the warp kernel that was more than a quarter of its
instructions, for the blit a seventh.

The shader's entry state is the study's own choice for pointers (its
5.2, the second way out), so the driver must start a dispatch this way:

    s0, s1      the scratch descriptor (never read: nothing spills)
    s2, s3      descriptor set 0's 64-bit address; binding b's buffer
                descriptor (four words) at byte 16 * b
    s4, s5      the push constant block's 64-bit address
                (USER_SGPR 6)
    s6, s7, s8  the work group's id x, y, z (TGID_X_EN .. TGID_Z_EN all on)
    v0, v1, v2  the invocation's id in its group (TIDIG_COMP_CNT 2)

`shader.Facts` says the rest the driver writes into the dispatch's
registers: the number of words, the vector and scalar registers used, the
group size, the push words and bindings read.

## The contract of the driver and the compiler: layouts and registers

What the driver (pipeline.mlx, graphics.mlx, commands.mlx, render.mlx) and
the compiler (shader.mlx) both hold to. The head of `shader_code.mlx`
says the same at the code.

THE LAYOUT. `shader.compileWith(spirv, &layout, allocator, words, &facts,
&failure)` takes the pipeline layout as a table; `shader.compile` without
one is what it was (set 0 alone, binding b's buffer descriptor at byte 16 *
b), which std.gpu's compute pipelines and the driver's own shaders keep.

    pub const BindingKind = enum(u8) {
        uniformBuffer, storageBuffer,           // 4 words (16 bytes)
        combinedImageSampler,                   // 12 words (48 bytes)
        sampledImage, storageImage, inputAttachment,  // 8 words (32 bytes)
        sampler,                                // 4 words (16 bytes)
    }
    pub const Binding = struct {
        set: u32        // 0 to 3
        binding: u32
        count: u32      // the array's elements (1: no array)
        kind: BindingKind
        offset: u32     // of its first descriptor in the set's block, bytes
    }
    pub const Layout = struct { bindings: []const Binding }

An array's descriptors stand one after the other, each as long as its
kind says. A dynamic uniform or storage buffer is a uniformBuffer or
storageBuffer here: the driver writes the moved descriptor where the set
the shader sees has it. A combined image sampler is the image's eight
words (T#), then the sampler's four (S#). Every offset is a multiple of
16, and a set's block starts at a multiple of 32. A binding the shader
uses and the table does not have, or has as another kind, refuses the
pipeline (`Failure.interface`).

THE REGISTERS. Every address is 64 bits in an even pair, low word first.
The first registers are the ones the compute path has used on the card
from the start; sets 1 to 3 come after them, and only a shader that reads
one of them has them (`facts.userSgprs` is the USER_SGPR field: the
greater number then).

    compute     s0, s1    unused (the scratch descriptor's place)
                s2, s3    set 0's address
                s4, s5    the push constants' address
                s6 .. s11 sets 1, 2, 3 (userSgprs 12), else not there (6)
                then      the work group's id x, y, z (s6, s7, s8 with
                          userSgprs 6; s12, s13, s14 with 12)
                v0 .. v2  the invocation's id in its group
    vertex      s0, s1    unused
                s2, s3    the vertex buffers' descriptors' address,
                          binding b's at byte 16 * b
                s4, s5    the base vertex, the first instance
                s6, s7    set 0's address
                s8, s9    the push constants' address
                s10 .. s15  sets 1, 2, 3 (userSgprs 16), else 10
                v0, v1    the vertex's index, its instance
    fragment    s0, s1    unused
                s2, s3    set 0's address
                s4, s5    the push constants' address
                s6 .. s11 sets 1, 2, 3 (userSgprs 12), else 6
                then      the primitive's mask (s6 or s12), put there by
                          the card after the user registers
                v0 ..     what SPI_PS_INPUT_ENA names, in the register's
                          order (below)

So user data register n of the stage is s[n]: set 1's address goes to
USER_DATA_6 and 7 of compute and fragment and to 10 and 11 of vertex. The
driver may write the addresses of all the layout's sets always: registers
above USER_SGPR are not loaded, and `facts.sets` (bit s) says which are
read. An address of a set nobody bound may be 0: the shader does not read
it, or the program is wrong by Vulkan's rules.

WHAT `shader.Facts` SAYS beside what it said before:

- `sets`: bit s when the shader reads set s; `setBindings[s]`: bit b when
  it reads binding b of set s (`bindings` is still set 0's).
- fragment: `psInputEna`, the word for SPI_PS_INPUT_ENA and
  SPI_PS_INPUT_ADDR alike (PERSP_CENTER_ENA always; POS_X_FLOAT_ENA ..
  POS_W_FLOAT_ENA for gl_FragCoord, FRONT_FACE_ENA for gl_FrontFacing);
  `entryVgprs`, the vector registers that loads (for RSRC1's count);
  `kills`: the shader may drop pixels (DB_SHADER_CONTROL.KILL_ENABLE);
  `writesDepth`: it exports a depth to MRTZ (SPI_SHADER_Z_FORMAT 32_R and
  DB_SHADER_CONTROL.Z_EXPORT_ENABLE). Every colour target is exported as
  SPI_SHADER_32_ABGR, as before, but only the pipeline's own targets
  (`ir.targets`, compile.mlx): the card has no room for an export to a
  target without a format. `colourTargets` says which are written; a target
  below the highest of them that is not written gets SPI_SHADER_32_R all the
  same, since a format with none before it stops the card.
  `pointCoord`: bit n when interpolated input n is gl_PointCoord: its
  SPI_PS_INPUT_CNTL needs PT_SPRITE_TEX (its `interpLocation` is NONE).
  SPI_BARYC_CNTL is to be FRONT_FACE_ALL_BITS with POS_FLOAT_LOCATION 0
  (the pixel's centre), and SPI_PS_IN_CONTROL's NUM_INTERP is
  `interpolated` as before.
- vertex: `positionExports`, 1, or 2 when the shader writes gl_PointSize
  (`pointSize`: then PA_CL_VS_OUT_CNTL has USE_VTX_POINT_SIZE,
  VS_OUT_MISC_VEC_ENA and VS_OUT_MISC_SIDE_BUS_ENA and SPI_SHADER_POS_
  FORMAT a second 4COMP; the last position export is the one that is done).

IMAGES are sampled at level 0 (the driver makes one level): the
descriptor's BASE_LEVEL and LAST_LEVEL are 0 and the sampler's LODs are not
looked at beyond that.

## The driver, stage (a): the device is found and listed

| File | What it is |
| --- | --- |
| `card.mlx` | The driver's one interface to the kernel (the study's 8.1): the calls of brixOS's native interface for a card, as a record of functions |
| `card_brix.mlx` | Its brixOS implementation: the native calls through `std.gpucard` |
| `card_host.mlx` | A card on the host, its second implementation: the same statuses, handles and record (the kernel's own encoder, `projects/brix/kernel/gpu_record.mlx`), answered in the process; later stages run its streams and shaders here |
| `driver.mlx` | The Vulkan driver: the loader/driver interface, the instance, the physical device's queries, the device and its queue |

The kernel's side (spec/04-stdlib/os/brix.xml, `<GpuDevices>`, calls 80
to 85; `std.gpucard`): the card is `/devices/gpu0`, whose read gives its
record (what it is, where it sits on PCI, its memory, the ROM's counts of
its graphics block, the rings that take commands and why there are none);
opening it to write gives a handle of the kind gpu, which is the
process's context on the card. Memory for the card, its addresses,
submits and fences are served at a boot whose card came up to stage 7
(compute ring 0 takes programs' work then) and refused at any other
(unsupported).

How a program reaches the driver: x86_64 writes no shared objects, so the
driver is a module of the program (the study's decision 3). The program
offers it (`driver.offer(card_brix.interface())`), and
`std.vulkan.loader`'s native path lists it first, as `builtin:brix-radeon`,
while it has a card, and opens it by its entry points with the interface
negotiated as for any driver. `vkinfo` (projects/brix/tools/vkinfo, in the
image), the compositor (its `card.brixos.mlx`) and the desktop's programs
(one line each, `projects/desktop/shared/card.brixos.mlx`'s `offer`) do
so. The compiler's large tables (shader_ir.mlx's and shader_code.mlx's,
24 MB together) are made at the first compile, not kept in the
program's data: a program that carries the driver and finds no card
holds 0.4 MiB of zeroed data for it, not 24.

What it answers: the instance is Vulkan 1.1 and answers every
instance-level command of 1.0 and 1.1 (all of them queries); at stage
(a) the device had `vkDestroyDevice` and `vkGetDeviceQueue` alone (stage
(b), below, adds its commands); every other command is not exported
(the loader gets 0, never a wrong function).
What the device says is only what works: every feature false but
independentBlend where there is a graphics ring (also
robustBufferAccess, 1.0's one required feature, until the card shows it
checks a buffer's range: the study's 11.5), no format feature and no
image format until stage (c), one queue family (compute and transfer, one
queue, no timestamps), the memory from the card's record in the
reference's types on up to three heaps (the system's memory only while
the card's GART is on, no heap without bytes), the reference's limits for this
generation, and the stage in the driver's information string.
`vkCreateDevice` is refused (VK_ERROR_INITIALIZATION_FAILED) while the
card's record lists no compute ring; on the host card that lists one it
opens a context on the card, which the device holds.

On the user's machine `vkinfo` lists the RX 580 (its name, ids, memory,
compute units) and says whether a device can be made: at a boot that
came up to stage 7 it is made when its self-test passed, at any other
no engine takes commands. The compositor makes its choice between the
card and the processor at its start and says it, in its log and in the
kernel's (projects/brix/README.md). Without the card (QEMU) both say
there is no Vulkan device. `gpucheck` (projects/brix/tools/gpucheck) is
the check to run on the card itself: std.gpu's nine kernels, each
dispatched on the device and held word for word against the processor,
its verdict in the kernel's log; `tests/524_gpucheck_runtime.mlx` runs
it on the host card, right and with a wrong reciprocal.

The proof: `tests/502_gpu_card_interface_runtime.mlx` (the interface's
calls and statuses, and the record against the spec, on the host card),
`tests/503_vulkan_driver_entry_runtime.mlx` (every entry point against
what the registry, std/registry/vulkan/vk.xml, requires of it), and
`tools/check_brix_vulkan.sh` (brixOS in QEMU, without the card). The
driver's numbers (the limits, the Polaris 10 device numbers) are held
against Mesa's radv_physical_device.c and radv_constants.h and Linux's
amdgpu_drv.c by `tools/check_vulkan_driver.py MESA LINUX`, a development
check that needs those files fetched.

## The driver, stage (b): compute

std.gpu's commands (the study's 8.2 (b)): its kernels run through our
driver, proven on the host card, whose submits are executed.

| File | What it is |
| --- | --- |
| `device.mlx` | What the parts share: the card interface, the device and queue objects, host memory, the card's memory the driver makes for itself and the card addresses it chooses (code below 4 GiB, everything else above); every block of the kernel's memory the device holds, so that vkDestroyDevice gives back what a program left undestroyed (its memory, pipelines and pools would stay the process's in the kernel until it ends) |
| `memory.mlx` | vkAllocateMemory (a memory handle of the card, mapped at the device's address, zeroed), vkMapMemory (the processor's mapping, kept), vkFreeMemory; buffers and their binding |
| `pipeline.mlx` | Shader modules, descriptor set layouts, pools and sets (16-byte buffer descriptors in the card's memory, binding b at 16 * b), pipeline layouts, compute pipelines (our compiler; the code below 4 GiB at 256 bytes; the 15 register words of the study's 4.3 A) |
| `commands.mlx` | Command pools and buffers as growing streams of packets; bind, push, dispatch, barrier, copy and fill as RADV writes them on a compute ring of GFX8 |
| `queue.mlx` | The preamble (the study's 4.2, its cache invalidation at every submit), submits, fences, the queue and device idle |
| `selftest.mlx`, `doubler.mlx`, `divider.mlx` | The doubler and then the division by a variable (64 quotients and remainders) at every vkCreateDevice, held against the processor's; a mismatch refuses the device and says the first wrong word |
| `packets.mlx` | The packets and registers of a compute stream |
| `card_run.mlx`, `card_cache.mlx` | The host card's engine: a submit's streams executed and their shaders run in `wave.mlx`; the card's caches modelled |

The device is Vulkan 1.1 (as the study has it from stage (b)) and exports
the stage's 46 device commands; every other command answers 0. Its own
1.1 commands (vkGetDeviceQueue2 and the others) are not among them yet.

WHAT A DISPATCH WRITES (the study's 4.3): the pipeline's 15 words when it
changed, the flush a barrier left owing, set 0's address into user data 2
and 3 and the push constants' block into 4 and 5 (64-bit pointers in even
pairs: 5.2's second way out, which the compiler expects), and
DISPATCH_DIRECT with the initiator 0x45. COMPUTE_RESOURCE_LIMITS is the
card's record's: the user's card has 36 compute units in 4 engines, 9 an
engine, so FORCE_SIMD_DIST for a group of one wave (0x00800000); a record
that does not count them refuses the device. A barrier writes nothing
where it stands but the copy engine's wait; its flush (RADV's stage and
access rules, the graphics ones dropped on a compute queue) is owed to the
next dispatch, copy or the end: std.gpu's barrier becomes CS_PARTIAL_FLUSH
and ACQUIRE_MEM 0x08C40000. Copies and fills are the processor's copy
engine of the compute queue (DMA_DATA, 7.6) in packets of at most
2 097 120 bytes, RAW_WAIT on the first after a flush, CP_SYNC on a fill's
last packet and at the end of a command buffer that copied.

THE HOST CARD (card_host.mlx) answers calls 80 to 85 when its record lists
a compute ring, and executes a submit: card_run.mlx walks the packets,
keeps the registers (for one submit: the preamble sets them every time),
does the preamble's and the barriers' cache actions, runs each dispatch's
shader in the interpreter wave by wave with the entry state of 4.3 and
5.2, and the copy packets; anything it does not know (a packet, a register
outside the four ranges, a register the dispatch reads that no stream set,
a value it does not model, code not mapped executable, a stream not padded
to 8 words) loses the context with the stream and word where it stands.
card_cache.mlx models the instruction, scalar and vector caches and L2: a
read whose cached word is older than memory's is refused as stale, a word
a dispatch wrote is in flight until a CS_PARTIAL_FLUSH, a word the copy
engine wrote until a CP_SYNC or RAW_WAIT, and the kernel's fence writes L2
back. So a missing invalidation or wait shows on the host. V stands for
every compute unit's L1 at once: a word one dispatch stored and a later
one reads before TCL1 lets the L1s go is stale (its waves may run on
another unit); a word a dispatch may still be writing stays in flight
when L2 is let go (ACQUIRE_MEM without CS_PARTIAL_FLUSH before it is a
race); and of the scalar registers RSRC1 gives, the last two are VCC's
(ACO's get_addr_sgpr_from_waves).

The self-test divides too (divider.mlx): the desktop's kernels divide by
variables on their first frame, our compiler does it with Mesa's
reciprocal sequence, and the card's v_rcp_f32 is not the host's (the
study's 11.14): a reciprocal one unit high gives wrong quotients, and the
device is refused with the first one.

What the tests found against the study: std.gpu's own frames do not need
the preamble's scalar cache invalidation, because each of its dispatches
is followed by a barrier with a shader read, whose flush (RADV's
radv_dst_access_flush: ACO loads storage buffers by SMEM) invalidates the
scalar cache at the frame's end, before the processor writes the next
frame's sets; a frame without such a barrier at its end does need it
(tests/509). The preamble keeps it at every submit, as RADV does.

On brixOS the kernel's record lists no compute ring until its calls 80 to
85 are served (a boot that came up to stage 7), so vkCreateDevice is
refused at any other boot: vkinfo says "not yet: no engine of the card
takes commands" and the compositor composes on the processor. Where a
device opens (its self-test passed), the compositor starts its Vulkan
renderer on it, composes the first frame on the card and holds it
against the processor's, pixel for pixel: the same, and every frame is
composed on the card and read back into the frame that goes to
/devices/framebuffer; else the processor composes, as before
(projects/desktop/compositor/card.brixos.mlx).

THE DESKTOP'S PROGRAMS draw on the card the same way: each offers the
driver before its first window, std.ui's canvas (std.ui.gpu_canvas)
opens a device of its own (a context on the card, the self-test run
once more), records a frame's commands and has the card paint them
straight into the window's shared memory, where the compositor reads
the frame (the panel's "gpu, into shared memory"): the driver takes the
window's two buffers, pages of the program's own, as memory
(VK_EXT_external_memory_host; the kernel holds the pages for the card
while the memory lives, gpu_memory_of, which takes pages the caller may
write). The panel first has the card paint the canvas's test picture
into a shared page and holds it against the processor's; a card that
paints another picture there, or a window whose pages the system does
not take, has the card paint into a buffer in the system's memory and
copies the frame from there ("gpu, copied into shared memory"), and the
program's log says why (`MLX_VULKAN_NO_HOST_IMPORT=1` keeps one
program's frames copied). A frame holds its commands against those of the
frame painted before: one that changed nothing asks nothing of the card
and gives the compositor nothing, one that changed a part has that part
alone painted (and named to the compositor as its damage). The
compositor still copies a client's frame into memory of its own (its
renderer's upload): it maps a client's pool to be read
(projects/desktop/compositor/shell.mlx), and the kernel holds for the
card only pages the caller may write (gpucalls.mlx's pin: the card may
write what it is given), so the renderer's import of a pool is refused
and it uploads as before. What is missing for that copy to go: a
gpu_memory_of that holds pages the caller may only read (a flag of the
call; the pin without the write test and without making a shared page
the caller's own; gpu_map refusing WRITE on such an object), and the
driver asking for it when the hold to write is refused. A program's log
says which device draws, `canvas: AMD Radeon RX 580 (Polaris 10)`, or
why it draws on the processor: `no card` (QEMU; a boot below the stage
that serves programs says the record's reason), the self-test with its
account, no memory for the canvas's buffers, `the card's contexts are
all taken by other programs` (the kernel hands out seven address
spaces, gpu_space.mlx: the compositor and six programs draw on the card
at once, one more on the processor), or `kept off the card by
/system/settings/desktop.conf` (its line `canvas = cpu` keeps every
program on the processor; MLX_CANVAS=cpu one program's run). A refusal
of the driver's goes to the kernel's log too. A frame the card does not
finish (the wait's five seconds) closes the program's device, and the
program draws on the processor from then on and says so. What a program
holds of the system's memory for the card: 24.6 MiB for the canvas (its
lists and tiles, 4.6 MiB; four glyph atlases and the images, 20 MiB)
and its window's frame twice (a 1200x800 window: 3.8 MiB each; the
window's own pages count as the buffers in the system's memory did).
`tests/540_canvas_card_runtime.mlx` runs this path over the kernel's
code and the card's model: frames of a window against the processor's
canvas pixel for pixel, the kernel's counts from frame to frame, two
programs at once, frames that change nothing or a part, frames painted
into the window's own pages, a hang in a frame, the reasons;
`tests/518_gpu_calls_driver_runtime.mlx` the driver's side of the
program's own pages (what is taken, what is refused, what is given
back).

The proof: `tests/508_vulkan_host_card_runtime.mlx` (the host card: the
calls, streams built by hand word for word as the study's 4.2 and 4.3
give them, every refusal with its stream and word, the caches, the copy
packets) and `tests/509_vulkan_compute_driver_runtime.mlx` (the driver
through the loader: each command against the registry's codes, the words
a dispatch and a barrier write, the six silent needs of the second
reading, std.gpu's nine kernels through std.gpu word for word against the
processor with tests/497's cases, tests 253, 254 and 263 over our driver,
the self-test passing and failing on a wrong compiler output and on a
reciprocal a unit high). The
numbers of `packets.mlx` and the address spaces are held against Mesa's
and Linux's files by `tools/check_vulkan_driver.py MESA LINUX` (its
head names the files).

## The driver, stage (c): graphics, and what ANGLE asks of it

| File | What it is |
| --- | --- |
| `shader_ir.mlx`, `shader_code.mlx`, `shader_math.mlx` | The compiler's vertex and fragment stages beside compute (the contract above) |
| `wave.mlx`, `card_texture.mlx` | The interpreter's float instructions, the typed fetch, the interpolation, the exports, and the card's texture unit |
| `graphics_packets.mlx` | The graphics ring's packets, registers and descriptor words (Mesa's sid.h and gfx8.json, Linux's vid.h and gfx_8_0_*.h) |
| `card_run.mlx`, `card_draw.mlx`, `card_cache.mlx` | The host card's graphics ring: CONTEXT_CONTROL, CLEAR_STATE (the kernel's table), SURFACE_SYNC, the EOP colour flush, the draws; a model of the fixed part (vertices, triangle lists, strips and fans, the clipper's six planes, viewport, the 1/256 grid, culling, the top-left tie rule, barycentrics, the pixel waves, linear targets of one, two and four bytes, 5-6-5 and 1-5-5-5 among them, blending, depth and stencil in micro tiles, depth bias, kill and exported depth); the colour block's cache, past L2 |
| `formats.mlx`, `tiling.mlx` | The images' formats and where a pixel is |
| `image.mlx` | Images, views (with the usage structure ANGLE chains), samplers, render passes of one subpass and framebuffers |
| `graphics.mlx`, `compile.mlx` | Graphics pipelines: a VS and a FS compiled, one shader at a time, the pipeline's register words as radv_pipeline_emit_pm4 orders them, vertex formats, blending, depth and stencil, the dynamic states |
| `render.mlx`, `clear.mlx` | Render passes and dynamic rendering, vertex and index buffers, viewport, scissor and the other dynamic states, draws, clears in a pass as drawn rectangles, copies and clears of whole images by the ring's DMA |
| `commands.mlx`, `queue.mlx` | Command buffers of both levels, descriptor sets bound with dynamic offsets, the graphics queue's flush (radv_cs_emit_cache_flush's !is_mec form), its preamble (radv_emit_graphics for GFX8 with a clear state), submits |
| `refuse.mlx` | What is not built says so in the log, once with its reason |

**Images.** `VK_IMAGE_TILING_OPTIMAL` is reported and every colour image is
laid out linearly inside, which Vulkan allows and which leaves the card's
tiling out: the row a multiple of 256 bytes, as Mesa lays its own linear
images out. R8G8B8A8, B8G8R8A8, R8, R8G8, R5G6B5 and A1R5G5B5 UNORM, one
level, one layer, one sample; sampled, drawn to, copied. A format without an
alpha says to the colour block that its alpha is 1. (The two packed ones are
no luxury: a page's RGB565 texture has no other format in ANGLE's table, and
ANGLE without it ended the browser.)

**Depth and stencil.** The depth block of GFX8 takes no linear surface. It
needs a tiled one, but no more than the simplest: one-dimensional thin micro
tiles, 8 by 8 pixels in the order x0 y0 x1 y1 x2 y2, no bank or pipe
swizzled. HTILE is off. The depth plane (32-bit float) comes first, the
stencil plane (8 bits) behind it with the same pitch. So D32_SFLOAT,
S8_UINT, D32_SFLOAT_S8_UINT and D16_UNORM (16 bits a pixel, its bias in
65536ths) are built in full: every comparison, every
stencil operation, both faces, the masks and references by command, the
bias, clears in a pass and outside of one. What is refused, loudly: a copy
of such an image, the depth bounds test, depth clamp.

**Triangle fans** without indices (ANGLE's clears and rectangles) are drawn
as lists of their triangles by indices the driver writes beside the stream;
indexed ones by the card itself (DI_PT_TRIFAN with WD_SWITCH_ON_EOP, as radv
draws them on GFX8).

**Descriptor sets.** Up to four, each a block of the pool's memory; a set
with dynamic buffers is copied into a block of the command buffer's own with
the offsets of the draw added.

**Threads.** What several threads may do at once by Vulkan's rules holds:
the device's memory and address space (`device.mlx`), the compiler
(`compile.mlx`, one shader at a time) and the pipelines of the clears
(`render.mlx`) each have a lock word. A pipeline cache keeps nothing: the
compiler is quick.

**Rooms.** A command of the shipped library has 1 MiB of its thread's arena
for the values it hands on by address (`compiler/libc/vulkan/dispatch.mlx`);
nothing in it comes back before the command ends, and one that wants more
ends the program. What repeats within a command must not leave any there:
what a compile took is given back (`compile.mlx`), the copies, barriers and
draws take none; `tests/872` holds the heavy commands to a quarter of it.

**What is reported is what is built.** ANGLE believes the features, limits
and formats it is told; `tests/870` asks for every vertex format of Vulkan
1.0 and holds the answer against what a pipeline takes, `tests/871` asks for
54 things that are not built and holds the refusals. ANGLE gives a context
of OpenGL ES 2.0 on this driver, with all that WebKit's compositor asks;
what it wants for ES 3.0 is listed below ("What OpenGL ES 3.0 asks").

Vulkan 1.0 demands more than is built, and there is no word in it to say so:
the limits of an image's levels, layers and sizes are the specification's
least, vkGetPhysicalDeviceImageFormatProperties answers one level, layer and
sample, and what goes past that is refused where it is made (an image, a
pipeline of points or lines), once in the log with the reason. ANGLE does
not ask. It takes mipmaps, cube maps, points and lines for given, which a
page's WebGL wants and WebKit's compositor does not: so WebKit's port offers
no WebGL on this driver (`MLX_WEBGL=1` does, for the tests; projects/webkit/
PORT.md, "What stands on our own driver").

The graphics queue family (graphics, compute and transfer: family 1),
the extensions and every format feature are offered only when the card's
record lists a graphics ring; brixOS's kernel lists one at a boot where
its own first work on that ring passed and /system/settings/graphics-ring
does not say `off`. Tests 515 (the host card's graphics ring, word for word)
and 516 (the driver through the loader, pixel for pixel against
`tests/support/reference_raster.mlx`, and against a second reference
written apart by the stage's reviewer, `tests/support/raster_rules.mlx`,
over 600 triangles with perspective, viewports, scissors and every cull
mode) are the first triangle's proof.

Tests 865 to 874 are the proof of the rest: small Vulkan programs that draw
and hold every pixel against an answer worked out on the processor (images
and blending, depth and stencil, draws, descriptor sets and textures,
threads, vertex formats, refusals, the room a command may take, the packed
formats; 873 is the model's clipper on the host card alone). The same
programs run on Mesa's lavapipe with the same answers:

    VK_DRIVER_FILES=/usr/share/vulkan/icd.d/lvp_icd.json TEST show

`tools/check_voyager_driver.sh` runs WebKit's own pages through the real
ANGLE on this driver over the host card and holds the pictures against
lavapipe's. `tools/check_vulkan_words.py MESA DUMP` reads the words of such
a run (MLX_VULKAN_CARD_DUMP): every packet, every register by name, no bit
that no field has, and the registers that have one right value on this card
against it, each with the place in the reference it was read at.

**Held against radv.** The host card's model was written by the same hands
as the driver, so a register both have wrong would pass. Mesa's radv
(25.2.8, on a machine without a card, its null winsys taught to answer) was
therefore given the programs of 865 to 868 for a Polaris 10, and the words
it records were held against ours, draw by draw: every context, shader and
user config register, the flushes between draws, the image and sampler
descriptors. They agree but for differences without an effect (more late
allocation waves, a color export of 32 bits a channel where radv packs 16,
components a shader does not read). Three things were found that way and
taken over: PA_SC_MODE_CNTL_1, DB_EQAA and DB_COUNT_CONTROL in the
preamble, the alpha of formats without one, the row of 256 bytes. No code
of Mesa's is in the driver, and nothing of this is needed to build it.

## What OpenGL ES 3.0 asks

Skia's painter on the card (Ganesh, which would paint a page's tiles there
instead of the processor) is given a context by WebKit's port only when
ANGLE makes one of OpenGL ES 3 (`contextIsES3`, projects/webkit/port/
platform/graphics/mlx/PlatformDisplayMlx.cpp). ANGLE's Vulkan back end
decides the version in `Renderer::getMaxSupportedESVersion`
(src/libANGLE/renderer/vulkan/vk_renderer.cpp), from the features, limits
and extensions of the device; its limits come from vk_caps_utils.cpp, its
formats from vk_format_table_autogen.cpp. Read there, against driver.mlx.
The estimates are working days of one who knows the driver, with the host
card's model and a test each, without the card's own answer; they are
judgement, not measurement.

**The gates.** Without any one of them ANGLE answers ES 2.0.

| What ANGLE asks | Here | What it takes | Days |
| --- | --- | --- | ---: |
| `provokingVertexLast` of VK_EXT_provoking_vertex (flat shading by GL's rule) | lacks | the extension's name, feature and property structures, the pipeline's chained structure, PA_SU_SC_MODE_CNTL's PROVOKING_VTX_LAST, the model's flat inputs taken from the last vertex. ANGLE then asks for the last vertex in every pipeline, ES 2.0's too: every pipeline's word changes, so the card's own answer is wanted first | 2 |
| `standardSampleLocations` | has | | |
| `independentBlend` | has | each target had its own CB_BLENDn_CONTROL and its nibble of CB_TARGET_MASK already; reported with a graphics ring, taken by vkCreateDevice (`tests/879`, 90) | done |
| transform feedback: `transformFeedback` of VK_EXT_transform_feedback, or the feature `vertexPipelineStoresAndAtomics`, by which ANGLE emulates it (the vertex shader stores the captured outputs into storage buffers) | lacks both | the emulation: the compiler takes a store to a storage buffer in a vertex shader (a compute shader's alone today), the wave writes it a vertex, the model does; no atomics are in ANGLE's emulation. The extension instead is the card's stream-out (VGT_STRMOUT registers, buffer filled sizes, a query): three times that. Neither the compositor nor Ganesh captures anything: it is the gate alone | 4 |
| 12 uniform blocks a stage (`maxPerStageDescriptorUniformBuffers` less ANGLE's one) | has (16) | | |
| 64 vertex output components (`maxVertexOutputComponents`, less 4 with the transform feedback extension) | has (64; 68 with the extension, the card takes 128) | | |

ES 3.1 above it wants 12 storage buffers a stage (the driver says 8) and
compute shaders through ANGLE; nothing here asks for it.

**What a context of ES 3.0 then uses.** ANGLE does not ask for these: it
takes them for given, as it takes mipmaps and cube maps at ES 2.0. The
driver refuses each where it is made, with a line.

| What | Here | What it takes | Days |
| --- | --- | --- | ---: |
| Mip levels: images of more than one level, views of a range of levels, the samplers' LODs, `textureLod`, `textureGrad` and a bias in shaders | one level; the compiler samples at level 0 | image.mlx and tiling.mlx's levels, the descriptor's BASE_LEVEL and LAST_LEVEL, copies a level, the level chosen from the differences between pixels (which the compiler has), the model's texture unit. Ganesh draws scaled-down images through mipmaps | 8 |
| `glGenerateMipmap`, `glBlitFramebuffer` | no vkCmdBlitImage, no format says it can be blitted | ANGLE blits level to level when the format's features say so and scales on the processor when not (TextureVk::generateMipmap), and draws a framebuffer's blit itself when it cannot be blitted (FramebufferVk::blit): right without, slow. vkCmdBlitImage as a drawn rectangle with a sampler | 3 |
| Array images, images of three dimensions, cube maps (ES 2.0's already) | two dimensions, one layer | where a pixel lies (tiling.mlx), the view types, the descriptor's type and depth; the compiler compiles them and they were never run. The compositor and Ganesh use none | 8 |
| Views of another format than the image's, and a view's component mapping (texture swizzle) | refused, identity | the descriptor's swizzle words | 2 |
| Multisampling: renderbuffers of 4 samples, their resolve (vkCmdResolveImage, VK_KHR_depth_stencil_resolve's modes) | one sample; ANGLE then says MAX_SAMPLES 1 and does not lower the version; Ganesh antialiases by coverage | the card's tiled multisampled surfaces, sample masks and locations, resolves | 15 |
| Formats of colour images (below) | 6 of ES 3.0's | | 9 |
| Samplers that compare (shadow samplers) | refused; a sampler's LOD bounds are not looked at | the sampler's DEPTH_COMPARE_FUNC; the compiler's compare is there | 2 |
| Primitive restart (ES 3.0's fixed index) | refused | VGT_MULTI_PRIM_IB_RESET_EN and _INDX, the model | 1 |
| Points and lines (ES 2.0's already) | triangles alone | the topologies, point size and line width in the setup block, the model's rules for both | 5 |
| Rasterizer discard | refused | a bit of PA_CL_CLIP_CNTL | 1 |
| Integer vertex attributes, and inputs at the centroid (the centre, with one sample) | float-read formats and R32_UINT; centroid refused | graphics.mlx's `vertexFormat`, a decoration | 2 |
| Occlusion queries (ANY_SAMPLES_PASSED): vkCreateQueryPool, vkDestroyQueryPool, vkCmdBeginQuery, vkCmdEndQuery, vkCmdResetQueryPool, vkGetQueryPoolResults | none of the commands | DB_COUNT_CONTROL, the ZPASS_DONE events and their memory, the results | 4 |
| Copies and blits of depth and stencil images (`glBlitFramebuffer` with depth, read-backs of depth) | refused | the micro-tiled planes copied by address | 3 |
| Eight colour targets, uniform buffers with dynamic offsets, instanced draws with a rate by instance, 32-bit indices, pixel buffers (buffer to image and back), flat inputs, integers, `texelFetch`, size queries, switches in shaders | has | | |

ES 3.0's sized colour formats, by ANGLE's table (the first Vulkan format of
each that the device has is taken, and a texture none of whose formats it
has cannot be made):

- there: R8, RG8, RGB8 (as RGBA8), RGB565, RGBA4 (as RGBA8), RGB5_A1,
  RGBA8, DEPTH_COMPONENT16, 24 and 32F, DEPTH24_STENCIL8 and
  DEPTH32F_STENCIL8 (as D32_SFLOAT and D32_SFLOAT_S8_UINT), ETC2 RGB8,
  RGB8 with punch-through alpha and RGBA8 (ANGLE decodes them to RGBA8);
- missing, each a format of the colour block and of the texture unit with
  its number type, its export word and the model: the signed normalized
  R8, RG8 and RGBA8 (1 day); RGB10_A2 and RGB10_A2UI (1); SRGB8_ALPHA8,
  SRGB8 and the three sRGB ETC2 formats through it (2: the curve in the
  colour block and in sampling); R16F, RG16F, RGBA16F, R32F, RG32F, RGBA32F
  and RGB16F and RGB32F through them (2); R11F_G11F_B10F and RGB9_E5,
  sampled alone (1); the integer formats R, RG and RGBA of 8, 16 and 32
  bits, signed and unsigned, the RGB ones through RGBA (2: targets that do
  not blend, integer exports and fetches); EAC R11 and RG11, signed and
  unsigned, which ANGLE decodes to R16 and RG16 UNORM and SNORM or to 16F
  (with those).

Together about 70 days, of which the two gates left are 6 and what Ganesh
would use first beside them (mip levels, the blit, sRGB and float formats)
another 15. A context of ES 3.0 that lacks the rest would be
offered to pages' WebGL 2 as well, which the port keeps from this driver
today as it keeps WebGL 1 (PORT.md, "What stands on our own driver").
The shorter way to tiles painted on the card is not ES 3.0: Skia's GL
backend also runs on ES 2.0 with the extensions ANGLE gives there. With
`MLX_PAINTING=gpu` the port makes Ganesh on that context: on the card's
model nothing of it is refused by the driver, and seven paint pages are
the pictures of the processor's tiles (tools/check_voyager_driver.sh).
It is no default: a flush a tile makes 9 to 42 submits a frame of a real
page against 1 to 2, and it was never run on the card
(projects/webkit/PORT.md).

## The driver in the Vulkan library (library/)

Voyager's ANGLE calls Vulkan through libmlxvulkan.so.1
(compiler/libc/vulkan). Three root modules make that library with this
driver in it:

- `library/brix.mlx`: brixOS's, over the kernel's card (card_brix.mlx). The
  driver is offered only when the card has both rings for programs and the
  driver has every command of `needs.mlx`; else `reason.mlx` gives the one
  line for the log.
- `library/host.mlx`: a test build (`./mlx build vulkan-host-card`), over the
  host's card, described as the kernel describes one that serves programs
  and held to its bounds for a process. `MLX_VULKAN_CARD` chooses it; it is
  in nothing that ships. It fails on demand as the card and the kernel can:
  a submit lost (`MLX_VULKAN_CARD_LOSE=N`, and `N:M` the M-th of each device
  that follows), submits refused (`MLX_VULKAN_CARD_REFUSE=N:M`) and memory
  that is not there (`MLX_VULKAN_CARD_NO_MEMORY=N:M`), so that a program's
  way on is seen without a card (the settings are at the file's top). It
  draws while a submit is made, so a fence has signalled when the submit
  returns; `MLX_VULKAN_CARD_SLOW=N` signals each N microseconds after the
  one before, as a card that draws beside the processor does: what a
  program does while it waits is seen with it.
- `library/borrowed.mlx`: in the test build, a system's driver offered as if
  it were ours, to lose its device at a submit of one's choice.

The driver counts its own work (`figures.mlx`: submits the card took and
their words, the time in the card's submit, waits for the card and their
time, draws, render passes and copy packets as they are recorded, the
bytes copied, submits the card had no room for at first), with an atomic
add each and two readings of the clock around a submit and a wait, the
same whatever a program does. Every root module carries the reader into
the library (`library.carryFigures`), which gives it to programs as
`mlxVulkanFigures`: Voyager's line of its frames and `voyager://gpu` are
made of two readings. `tests/886_vulkan_figures_runtime.mlx` holds the
counts.

`tools/check_voyager_driver.sh` draws WebKit's pages through it, against
lavapipe; how to run one page is at its top. A command ANGLE comes to need
goes into `needs.mlx`.

## Where the numbers come from

Every number of the card in these files is from Mesa at the tag
mesa-24.0.0 (src/amd/compiler's aco_opcodes.py, aco_assembler.cpp,
aco_ir.h, aco_ir.cpp, aco_insert_NOPs.cpp, aco_insert_waitcnt.cpp,
aco_validate.cpp; src/compiler/nir's nir_lower_idiv.c and nir_opcodes.py;
src/amd/registers/gfx8.json), none from memory. Mesa's files are not kept
in the repository; they are fetched into a directory of one's own from
`https://gitlab.freedesktop.org/mesa/mesa/-/raw/mesa-24.0.0/PATH`.

`isa.mlx` is made by `tools/gcn_isa_generate.py` from aco_opcodes.py
(parsed, never run): the GFX8 column only, never the GFX9 one or ACO's
merged one. 946 instructions: the study's corrected 762 rows of the table
(832 with a GFX8 number, less GLOBAL's 48 and SCRATCH's 22, which ACO
emits only from GFX9 on) less FLAT's 8 d16 forms (FLAT has only the
file's shared "GFX89" column; MUBUF's own GFX8 column has no d16 form,
and llvm-mc for this generation refuses them), and the 192 comparisons
the file makes in loops.
The file's header carries the tag and the sha256 of the aco_opcodes.py it
was made from.

    python3 -I tools/gcn_isa_generate.py MESA/src/amd/compiler/aco_opcodes.py

Two development checks hold the files against their sources; neither is
needed to build:

- `tools/check_gcn_isa.py MESA` reads Mesa's files by its own means and
  holds `isa.mlx` (every instruction, its format and number, the count,
  the hash), `encode.mlx`'s constants (each format's fixed bits, the
  special registers, the inline constants, the VOP3 offsets, the wait
  word) and `wave.mlx`'s and `shader_ir.mlx`'s numbers (the wait-state
  counts, the division's scale) against them.
- `tools/check_gcn_encoding.sh [compiler]` gives LLVM's assembler for the
  card (`llvm-mc -triple=amdgcn -mcpu=tonga`, the same generation as
  Polaris) every instruction the compiler emits for the nine kernels and
  for ANGLE's 212 modules, and every one its selection can emit in a few
  operand patterns (`tools/gcn-encoding/main.mlx` lists them; the images',
  the interpolation's, the typed loads', the exports' and the
  permutations' too), some 11700 in all: LLVM must make our words of our text,
  and our text of our words. Where llvm-mc is not installed it says so and
  passes.

## How the proof works

For the compute stage five tests, for the graphics stages four more
(below), each built for the host by `tests/run_std_modules.sh`:

- `tests/495_gcn_encoding_runtime.mlx`: an instruction of every format
  the card has (SOP2 to EXP, VOP3 with its modifiers and the carry forms,
  DPP and SDWA) encoded and held against the words llvm-mc gave for it,
  written into the test as numbers; decoded and named back; every one of
  the 946 encoded and decoded again; the inline constants' edges; what may
  not be written (a number GFX8 lacks, a literal in VOP3, a scalar
  register as a VOP2 instruction's second source, a scalar load's base at
  an odd register, a buffer descriptor not at a multiple of four, offsets
  too large) and words that are no instruction.
- `tests/496_gcn_interpreter_runtime.mlx`: each instruction's effect on a
  wave, with the carries and flags at their edges, exec and the saveexec
  forms, a comparison's lanes that are off, the loads and stores, a work
  group's start; and what the interpreter must refuse: each of the ten
  wait-state rules of GFX8 one state short (and passed with its s_nop), a
  loaded register read before its wait, two scalar values on one vector
  instruction, a buffer access past its range or outside memory, a
  register nothing wrote, a value the sources do not give, an instruction
  not modelled.
- `tests/497_gcn_compiler_runtime.mlx`: std.gpu's nine kernels built as
  SPIR-V by std.spirv.builder, compiled here, and run in the interpreter on
  real inputs, every work group and lane, held pixel for pixel against the
  processor: the text against std.truetype.drawRun, nv12 against
  std.gpu.video.convertNv12, paint against std.ui.canvas, blit against the
  compositor's CPU renderer (scene.mlx); pattern, both blurs, warp and
  shrink, which the processor renderer draws another way, against the
  kernels' arithmetic written out plainly. Then divisions at the edges and
  at chance, signed and unsigned, by variables, by powers of two and of two
  uniform values, against the processor's; what a loop's header makes,
  read after the loop (a word: each lane keeps its own; a boolean:
  refused, its lane mask is made whole in every round); each of the ten
  comparisons on a lane's values and on the wave's, and an if on a lane's
  value whose two sides give the wave's values; and the wait states the
  compiler's pass inserts.
- `tests/542_gcn_constant_division_runtime.mlx`: the division by a
  constant. Each divisor's plan (the multiplier, the shifts, the form)
  against the books' numbers and, worked out with the processor's 64-bit
  product, against the processor's division at both sides of the
  divisor's multiples (all of them for 255 and 13, the kernels' divisors:
  a quotient that never falls and is right there is right at every
  dividend); then kernels that divide by constants, signed and unsigned,
  compiled and run in the interpreter over the edge dividends and two
  million spread ones for the kernels' divisors, every quotient and
  remainder against the processor's, with no reciprocal and no float
  conversion among their instructions.
- `tests/543_gcn_repeated_work_runtime.mlx`: work written twice. Kernels
  that repeat themselves on purpose, run in the interpreter against the
  processor with their instructions counted: one instruction for what a
  list writes two, three and eight times, and what differs in one thing
  stays apart; a word read, stored and read again is loaded twice; the
  two sides of an if and what follows it each make their own, on the
  wave's value (a side that does not run makes nothing) and on a lane's;
  a literal moved before an if and a loop holds through them; a loop's
  round makes its values anew.

The graphics stages' shaders, 875 to 878:

- `tests/875_shader_modules_runtime.mlx`: ANGLE's 212 modules, each
  compiled with the layout it declares, run on the model with made-up
  vertices, quads, blocks, textures and samplers, and every number it
  exports held against an interpreter of the SPIR-V itself
  (`tools/gcn-shader/reference.mlx`, written apart from the compiler).
  Results to a few units in the last place, the functions the
  specification gives room (sine, powers, logarithms) within that room.
- `tests/876_shader_refusals_runtime.mlx`: the same modules with words
  changed at chance, refused or compiled and never a crash; the values a
  compile takes; nesting past the stack; what is refused by name.
- `tests/877_card_texture_runtime.mlx`: the texture unit on descriptors
  written bit by bit from the GCN3 document, against texels worked out by
  hand.
- `tests/878_wave_graphics_runtime.mlx`: the interpreter's part of the
  graphics stages: images with their waits, whole quads and DPP, the
  interpolation, the exports, what the document says of infinities, NaNs
  and buffers read past their end (`wave.byDocument`, which the host
  card's draws set).

`tools/gcn-shader` does the first two for any SPIR-V file: `-c FILE.spv`
runs it against the interpreter of the SPIR-V, `-f FILE.spv` changes words
of it 2000 times, `-d` prints the code. And through the real ANGLE:
WebKit's WebGL pages and 36 programs of GLSL written to reach every path
(`tools/gcn-shader/programs.html` and `programs-large.html`: loops,
arrays, matrices, derivatives, points, a sphere tracer, four lights, a blur
with an array of 180 vectors), drawn over the host card and over lavapipe:

    ./mlx build vulkan-host-card
    tools/check_voyager_driver.sh --size 340x260 --run host tools/gcn-shader/programs.html
    tools/check_voyager_driver.sh --size 340x260 --run lavapipe tools/gcn-shader/programs.html

Of 76800 pixels 128 in the first and 311 in the second are further apart
than two steps of 255 (85 and 189 further than eight): those looked at
stand exactly on a texel's edge or on a discontinuity of the program, or
are differences between neighbours, where a last bit is much.

The interpreter runs the words, not the compiler's records, and refuses
rather than guesses: what the sources do not say of the card stops a run
and names the place (wave.mlx's head lists each case). It also keeps the
rules the card does not check: the waits for loads, the ten wait-state
rules, the constant bus. So a test that passes says the words obey them.

The tests were checked for teeth: 62 deliberate mistakes were put into
copies of these files (wrong bits in each format, wrong flags and edges in
the interpreter, each wait-state rule one short, the division's signs and
refinements, the compiler's selection, control flow, registers and
branch distances, and the two bugs the tests found while this was
written). 58 are found. The four that are not change nothing the tests
can reach: a conversion bound that rounds to the same float; the
division's first refinement on `>` instead of `>=` (the second catches
it); the division's scale 2^32 - 256 instead of 2^32 - 512 (it differs
only for a reciprocal more than half and less than one unit off, which
the interpreter's whole units cannot show); and the constant-bus guard of
the selection, which no value of this stage reaches (only a multiply-high
of two uniform values would, and the reader never makes one).

## What the card must answer

The sources leave these open; each is a question of the study's section
11, to be asked of the card with a log line before its kernels are
trusted:

- The division (11.14): the reciprocal sequence holds with the host's
  v_rcp_f32 and with one or two units in the last place below it, but one
  unit above breaks it (2 / 3 gives 3, and 1 / 1 reaches 2^32, which
  v_cvt_u32_f32 must then convert: what the card gives for that is not
  in the sources). The card's v_rcp_f32 must not round up; the self-test
  must include 2 / 3 and divisors of 1.
- The entry state (11.2): the probe must be written for the layout above
  (the group ids from s6, not s4).
- Buffer ranges (11.5): the interpreter stops at an access past the
  descriptor's range; that the card gives 0 and drops the store is the
  probe's to show.
- What a comparison writes in the lanes that are off: not said; the
  interpreter writes ones there, so that code counting on zeros fails
  here first.
- Whether s_endpgm waits for outstanding stores by itself: not said; the
  compiler always waits explicitly.
- The texture unit's filter: the model weighs four texels in 256ths; how
  the card rounds the sum is not in the sources. Nor is which of the two
  filters a sample at level 0 takes when the sampler has both (the model:
  the magnification's).
- v_fract_f32 of a negative number nearer to 0 than 2^-25: the model gives
  1.0, the document's formula rounded; the card may keep it below 1.
- A DPP instruction that reads a lane that is off: not said, and never
  done: a difference taken inside a condition or after a discard goes
  through a register that is 0 in such lanes.
- Stage (c). `gpucheck graphics` asks for a target drawn to and read back
  by the ring's DMA after the colour block's flush, the pixels on an edge
  two triangles share (PA_SC_EDGERULE's bits are not in the sources: the
  model has the top-left rule), a fan, a texture nearest and linear (the
  filter's fraction is 8 bits in the model), depth and stencil on micro
  tiles without HTILE. All of it into R8G8B8A8: the other targets
  (B8G8R8A8's channel order, R8, R8G8 and their alpha) and a texture that
  was drawn to before are asked only by the browser's own trial, for what
  it uses.

## Next

The study's section 8 has the stages; this directory is the compiler and
the interpreter of stage (b), built ahead of it.

- (a) The driver is found and its device listed: built (above).
- (b) Compute: the driver's side built (above), proven on the host card.
  What remains: the kernel's calls 80 to 85 on a compute ring (after its
  stages 5 to 7), then the card's own answers to the study's section 11
  (the entry state, the division's reciprocal, the buffer range check)
  with a log line each, and the brixOS backend offering the Vulkan
  renderer its output. Test 257 needs memory shared as dma-bufs and host
  memory imported, stage (d)'s; 256 is the manifest's path, which a
  driver linked in does not take; 276 builds a module and runs no
  driver.
- (c) Graphics: built (above) as far as ANGLE and WebKit's compositor
  ask, proven on the host card. What remains: the card's own answers, then
  what ES 3.0 asks (the list above: two gates, mip levels, array and 3D
  images, more formats, blits, points and lines, primitive restart,
  queries).
- (d) What std.gpu's clients use beyond compute: sharing, the display in
  place, timestamps, floats in compute, swapchains.
- (e) Vulkan 1.0 as required: textures, tiling, every mandatory format,
  the conformance suite; the compiler grown to SPIR-V 1.0's whole shader
  subset (spilling, storage images, atomics, levels of detail).
- (f) 1.1 to 1.3.
