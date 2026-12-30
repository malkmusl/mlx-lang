# Vulkan, SPIR-V and JSON

This expands [`VULKAN.md`](../VULKAN.md): how `std.vulkan` is materialized
from the Vulkan registry, what the generated API looks like, how
`std.vulkan.loader` reaches drivers, the SPIR-V modules, the driver-side
interface, our own driver for the RX 580, and how all of it is tested.

| Module | Source | Role |
| --- | --- | --- |
| `std.json` | `std/src/json.mlx` | allocation-free JSON pull tokenizer, string/number decoding, string escaping |
| `std.vulkan` | `std/src/vulkan.mlx` (generated) | the Vulkan API |
| `std.vulkan.registry` | `std/src/vulkan/registry.mlx` | reads `vk.xml` |
| `std.vulkan.materialize` | `std/src/vulkan/materialize.mlx` | writes `std.vulkan` |
| `std.vulkan.loader` | `std/src/vulkan/loader.mlx` | finds and opens drivers |
| `std.vulkan.icd` | `std/src/vulkan/icd.mlx` | the driver side of the loader interface |
| `std.spirv.core` | `std/src/spirv/core.mlx` (generated) | SPIR-V opcodes, operand kinds, enumerants, signatures |
| `std.spirv.materialize` | `std/src/spirv/materialize.mlx` | writes `std.spirv.core` |
| `std.spirv.builder` | `std/src/spirv/builder.mlx` | writes SPIR-V modules |
| `std.spirv.module` | `std/src/spirv/module.mlx` | reads and validates SPIR-V modules |
| `std.spirv.compute` | `std/src/spirv/compute.mlx` | compute kernels on the builder: invocation id, u32 push constants, storage buffers, select, one-sided ifs, color channels, GLSL.std.450 calls |
| `std.gpu` | `std/src/gpu.mlx` | one compute device and queue, shareable pixel buffers (dma-buf, host memory), kernels, dispatches |
| `std.gpu.shaders` | `std/src/gpu/shaders.mlx` (+ `paint_shader.mlx`, `warp_shader.mlx`) | the pattern, blit, text, blur, paint, warp and shrink compute shaders |
| `std.gpu.text` | `std/src/gpu/text.mlx` | `std.truetype` runs drawn by the text shader |
| `std.gpu.swapchain` | `std/src/gpu/swapchain.mlx` | presenting through `VK_KHR_swapchain` |

Each is imported by its own name and is not part of `std.mlx`.
`tests/276_spirv_compute_kit_runtime.mlx` builds a kernel with
`std.spirv.compute` and validates it with `std.spirv.module`.

## Canonical sources and materialization

`std/registry/vulkan/vk.xml` is Vulkan-Headers 1.4.362 and
`std/registry/spirv/spirv.core.grammar.json` is SPIRV-Headers
vulkan-sdk-1.4.309.0 (SPIR-V 1.6 revision 4); each directory's `SOURCES`
records the upstream URL and SHA-256, and its `materialize.sh` refuses a
modified file. `materialize.sh` builds the directory's `materialize.mlx`
tool and runs it; `--check` verifies the committed module instead of writing
it. Both generators are Mlx programs using `std.xml` and `std.json` — no
Python or C generator is involved.

The Vulkan selection (in `std/registry/vulkan/materialize.mlx`) is
`VK_VERSION_1_0` to `VK_VERSION_1_3` plus `VK_KHR_surface`,
`VK_KHR_swapchain`, `VK_KHR_display`, `VK_KHR_wayland_surface`,
`VK_KHR_android_surface`, `VK_EXT_debug_utils`,
`VK_KHR_portability_enumeration`, `VK_KHR_external_memory_fd`,
`VK_KHR_external_semaphore_fd`, `VK_KHR_external_fence_fd`,
`VK_EXT_external_memory_dma_buf`, `VK_EXT_image_drm_format_modifier`,
`VK_EXT_queue_family_foreign`, `VK_EXT_external_memory_host` and
`VK_EXT_headless_surface`. `std.vulkan.registry` records every
definition for the `vulkan` API (skipping `vulkansc` variants), the
requirements of the selected features (`VK_VERSION_1_n` with its
`VK_BASE_`, `VK_COMPUTE_` and `VK_GRAPHICS_` parts) and extensions, or of
every extension a platform-neutral header has (`Selection.everyExtension`:
mlx-vulkan's vulkan_core.h, compiler/libc/vulkan), evaluating `depends`
expressions (`,` or, `+` and, parentheses) and computing extension enumerant values from
`1000000000 + (extension - 1) * 1000 + offset`), and resolves the closure of
types the required commands and structures use.

## The generated API

| Registry | Mlx | Example |
| --- | --- | --- |
| struct / union `VkX` | `vk.X`, C layout | `vk.InstanceCreateInfo` |
| dispatchable handle | `usize` | `vk.Instance`, `vk.CommandBuffer` |
| non-dispatchable handle | `u64` | `vk.Buffer`, `vk.Pipeline`; `vk.NULL_HANDLE` |
| enum `VkX` | `enum(i32, nonexhaustive)`, camelCase members | `vk.Result.errorOutOfDateKhr`, `vk.Format.r8g8b8a8Unorm`, `vk.ImageType.type2d` |
| bitmask `VkXFlags` / `VkXFlagBits` | `Flags` (`u32`) or `Flags64` | `vk.BufferUsageFlags` |
| flag bit `VK_X_BIT` | constant without `VK_` | `vk.BUFFER_USAGE_STORAGE_BUFFER_BIT` |
| API / extension constant | constant without `VK_` | `vk.WHOLE_SIZE`, `vk.KHR_SWAPCHAIN_EXTENSION_NAME` |
| `PFN_vkX` callback type | `usize` (a function address) | `vk.PFN_vkDebugUtilsMessengerCallbackEXT` |
| command `vkX` | `vk.PFN_vkX` (fn type), a dispatch-table slot, wrapper `vk.x` | `vk.createInstance(driver.global, ...)` |

Enumerant names drop the enum's prefix (`VK_STRUCTURE_TYPE_`, or `VK_` when
it does not match) and a repeated vendor tag, are camelCased, borrow the
prefix's last word when they would start with a digit (`type2d`), and get a
trailing `_` when they are keywords (`vk.Format.undefined_`); fields that are
keywords get one too (`vk.DescriptorPoolSize.type_`).

Every structure and union has `init()`, which zeroes it and sets `sType`
when the registry fixes it. Pointer members are optional (`?*const T`, or
`?[*]const T` when the registry gives a length) so a zeroed structure is
valid; so are array parameters of commands, since Vulkan allows null when
the count is zero:

```mlx
var info = vk.InstanceCreateInfo.init()
if info.sType != vk.StructureType.instanceCreateInfo || info.pNext != null || info.enabledExtensionCount != 0 { return 1 }
var application = vk.ApplicationInfo.init()
application.apiVersion = vk.API_VERSION_1_3
info.pApplicationInfo = &application
```

(`tests/251_vulkan_api_runtime.mlx`) Extension structures chain through
`pNext`, which takes any pointer (it converts to `*anyopaque`):
`info.pNext = &external`.

Commands are grouped by the object they dispatch on: `vk.GlobalCommands`
(`vkCreateInstance`, `vkEnumerateInstance*`, `vkGetInstanceProcAddr`),
`vk.InstanceCommands` (instance and physical-device commands, and
`vkGetDeviceProcAddr`) and `vk.DeviceCommands` (device, queue and command
buffer commands). Each table is a struct of addresses (0 when the driver
does not provide a command), filled by `vk.loadGlobalCommands`,
`vk.loadInstanceCommands` and `vk.loadDeviceCommands`, which fall back to
an extension's name for promoted commands (`vkGetPhysicalDeviceProperties2KHR`).
The instance and device tables are filled by one loop over a generated list
of names per table (`INSTANCE_COMMAND_NAMES`, `DEVICE_COMMAND_NAMES`: each
command's name and its other names), which keeps programs small: a call per
command made the device loader alone about 80 KB of aarch64 code.
Each wrapper takes its table first:

```mlx
var instance_commands: vk.InstanceCommands = undefined
vk.loadInstanceCommands(&instance_commands, instance, driver.getInstanceProcAddr)
...
var d: vk.DeviceCommands = undefined
vk.loadDeviceCommands(&d, device, instance_commands.vkGetDeviceProcAddr)
vk.cmdDispatch(&d, commands, COUNT / doubler.LOCAL_SIZE, 1, 1)
```

(`tests/254_spirv_compute_runtime.mlx`)

Device commands come straight from the driver's `vkGetDeviceProcAddr`, so
there is no loader trampoline between an application and its driver.

`tools/check_vulkan_layout.py` compiles a C program and an Mlx program that
print the size, alignment and member offsets of every generated structure
and union: all 322 aggregates and 2028 members match `<vulkan/vulkan.h>`
(the Android surface structure is skipped for lack of NDK headers).

## The loader

`std.vulkan.loader` opens a Vulkan implementation as a `loader.Driver`:
the library handle, its `getInstanceProcAddr`, the negotiated interface
version, its API version and its `global` command table.

**`findDrivers(&manifests, arguments, allocator)`** reads ICD manifests
(JSON) from the Khronos loader's Linux search path: `VK_DRIVER_FILES` (or
the older `VK_ICD_FILENAMES`) alone when set — manifest files or
directories, colon-separated — else `VK_ADD_DRIVER_FILES`, then `icd.d`
under `$XDG_CONFIG_HOME` (`~/.config`), each `$XDG_CONFIG_DIRS` entry
(`/etc/xdg`), `/etc/vulkan`, `$XDG_DATA_HOME` (`~/.local/share`) and each
`$XDG_DATA_DIRS` entry (`/usr/local/share:/usr/share`), manifests in name
order within a directory. Manifests for another architecture
(`library_arch` other than 64) or without `ICD.library_path` are skipped; a
relative library path is resolved against the manifest's directory.

**`openDriver(&driver, manifest, allocator)`** `dlopen`s the library
(through `std.vulkan.system`), calls
`vk_icdNegotiateLoaderICDInterfaceVersion` offering interface 5 and
requiring at least 3 (so the driver owns `VkSurfaceKHR` objects), takes
`vk_icdGetInstanceProcAddr` (and `vk_icdGetPhysicalDeviceProcAddr` from
interface 4) and loads the global commands. `openFirstDriver` tries each
manifest in order.

**`openSystemLoader(&driver, name, allocator)`** opens a library that is
itself a loader and takes its `vkGetInstanceProcAddr`:
`loader.SYSTEM_LOADER_ANDROID` (`libvulkan.so`, the only way in on Android)
or `loader.SYSTEM_LOADER_LINUX` (`libvulkan.so.1`, when layers are wanted).

`std.vulkan.system` (`std/src/vulkan/system.mlx`) declares C functions
for the one exception our programs have (the only other std module that
declares any is `std.android`, the NDK's bindings): the system's drivers (Mesa's
and other vendors' shared objects, linked against glibc) can be loaded
only by glibc's own `dlopen`, and Android's `libvulkan.so` only by
bionic's. A program links it, and so becomes a dynamically linked
executable naming the system's interpreter, only when it reaches one of
those calls: one that draws on the GPU (it offers std.ui's GPU canvas)
or opens Vulkan itself. Every other shared object is loaded by
`std.library`, which refuses one that needs a C library. On brixOS there
are no foreign drivers: the driver is linked into the programs that use
it (`offer`), `system.brixos.mlx` declares no C function,
`findDrivers` and `openDriver` find and open only the drivers linked into
the program (no manifest, no system library) and `openSystemLoader` opens
nothing, so every program there is static. `tools/check_program_linking.sh` holds
the programs to this, and `tools/check_c_declarations.sh` the sources.

A `Driver` is one implementation: unlike the Khronos loader, the ICD path
does not merge several drivers' physical devices into one instance and
inserts no layers. `examples/vulkan-info` lists every installed driver and
its devices; with lavapipe selected it prints

```text
driver libvulkan_lvp.so (/usr/share/vulkan/icd.d/lvp_icd.json)
    interface version 5, Vulkan 1.4.318
    device: llvmpipe (LLVM 20.1.2, 256 bits) (CPU, Vulkan 1.4.318)
      queue family 0: 1 queue(s), graphics compute transfer
      memory heap 0: 16095 MiB, device local
```

and all eight Mesa drivers installed in the test environment load and
negotiate interface 5 (only lavapipe finds a device there).
`tests/253_vulkan_loader_runtime.mlx` opens lavapipe, creates a device,
records `vkCmdFillBuffer` and `vkCmdCopyBuffer` into host-visible buffers,
submits, waits on a fence and checks the mapped result.

## The driver interface

`std.vulkan.icd` is the other side of the same contract, for a driver
written in Mlx: `icd.negotiate(&version, supported)` answers the loader's
negotiation, `icd.initDispatchable` writes `icd.LOADER_MAGIC`
(`0x01CDC0DE`) at the start of a dispatchable object, `icd.hasLoaderMagic`
checks one, and `icd.writeManifest` produces the JSON manifest a driver
installs (using `json.escapeString`). The entry-point names are
`icd.NEGOTIATE_ENTRY`, `icd.GET_INSTANCE_PROC_ADDR_ENTRY` and
`icd.GET_PHYSICAL_DEVICE_PROC_ADDR_ENTRY`.
`tests/256_vulkan_icd_runtime.mlx` writes a manifest for lavapipe with
`writeManifest`, reads it back with `loader.readManifestFile`, opens the
driver through it, and checks that the instance and physical device lavapipe
returns start with the loader magic.

## SPIR-V

**`std.spirv.core`** names every opcode as an `Op` member without the `Op`
prefix (`spv.Op.typeVoid`, `spv.Op.return_`), every value enumeration as an
enum (`spv.StorageClass.storageBuffer`, `spv.ExecutionModel.glCompute`,
`spv.Dim.dim2D`) and every bit enumeration as a mask type with constants
(`spv.FUNCTION_CONTROL_INLINE`). It also carries the grammar as data:
`operandSignature(opcode)` describes an instruction's operands (one byte per
operand kind, `!` before an optional one, `#` before a repeated one),
`enumerantParameters(kind, value)` the operands that follow an enumerant
(`Decoration.builtIn` takes a `BuiltIn`, `ExecutionMode.localSize` three
literals), `compositeSignature` the parts of pair operands, and
`opcodeName`/`kindName` the grammar's names.

**`std.spirv.builder`** collects instructions into the sections of the
logical layout in any order and writes the module with its header:

```mlx
builder.capability(b, spv.Capability.shader)
builder.memoryModel(b, spv.AddressingModel.logical, spv.MemoryModel.glsl450)
const uint = builder.typeInt(b, 32, false)
...
const doubled = builder.binary(b, spv.Op.iMul, uint, value, two)
const sum = builder.binary(b, spv.Op.iAdd, uint, doubled, index)
builder.store(b, element, sum)
```

(`tests/support/spirv/doubler.mlx`, a compute shader computing
`values[i] = values[i] * 2 + i`)

**`std.spirv.module`** walks a module (`readHeader`, `nextInstruction`) and
validates its structure: header (magic, version, bound, schema), word counts,
known opcodes, operands decoded exactly by signature (enumerant parameters
and composites included), result ids inside the bound and defined once,
every referenced id defined somewhere, the logical layout order, function
delimiting, exactly one memory model and at least one entry point, and the
block rules inside functions: every instruction after the parameters in a
block that starts with `OpLabel` and ends with its one branch or return,
`OpSelectionMerge` right before `OpBranchConditional` or `OpSwitch` and
`OpLoopMerge` right before `OpBranch` or `OpBranchConditional` (lavapipe
refuses a pipeline that breaks this without saying why), and function
variables first in the first block. It does not check typing or
execution-model rules — that is `spirv-val`'s job — but
it guarantees a driver can decode the module safely.

`tests/255_spirv_module_runtime.mlx` builds the shader, walks and validates
it, writes it out (`tests/run_vulkan.sh` then runs Khronos `spirv-val
--target-env vulkan1.1` on it, which accepts it) and checks that corrupted
copies fail with the right error: swapped magic, a future version, a zero
bound, a truncated instruction, an unterminated function, the memory model
before the capabilities, an extra operand, an unknown opcode, a zero word
count and an id at the bound; and that small shaders breaking one block
rule each fail too (an instruction between a merge and its branch, a block
without an end, an instruction after the last return, a function variable
after other instructions). `run_vulkan.sh` also compiles the sample
shaders in `tests/support/spirv/` (`features.comp`, `textures.frag`,
`camera.vert`) with glslang for Vulkan 1.0 and 1.3 and validates them.
`tests/254_spirv_compute_runtime.mlx` runs the builder's shader on lavapipe
through the loader: 256 invocations, all results checked.

## JSON

`std.json` is a pull tokenizer in the style of `std.xml`: `next` reports
object and array starts and ends, member keys, strings, numbers and the
three literals, checking the grammar (nesting, commas, colons, one top-level
value, 64 levels); `skipValue` passes over a subtree; `decodeString`
expands escapes including UTF-16 surrogate pairs; `parseInteger` and
`parseUnsigned` convert numbers with overflow checks; `escapeString` writes
a JSON string. (`tests/248_json_runtime.mlx`)

## std.gpu

`std.gpu` (`std/src/gpu.mlx`, with `std/src/gpu/`) is the small compute
renderer the Vulkan examples, the desktop (`projects/desktop`) and the
Observatory share:

- `std.gpu.shaders` (`shaders.mlx`, with `paint_shader.mlx` and
  `warp_shader.mlx`) builds the compute shaders with `std.spirv.builder`
  and `std.spirv.compute`:
  `pattern` (an animated pattern with a ring around the pointer, written as
  `0xAARRGGBB` or, for R8G8B8A8 targets, with red and blue swapped),
  `blit` (composites a premultiplied ARGB or opaque XRGB source into a
  target at an offset, clipped; a source stride of 0 fills a rectangle),
  `text` (draws a `std.truetype` run from a glyph atlas, with a loop over
  the run's glyphs per pixel; every pixel starts at a base coverage, 0 for
  text and 255 with no glyphs for a solid fill), `blurPass` and `blurMask`
  (the compositor's blur), `paint` (the desktop apps' canvas), `warp`
  (wobbly windows), `shrink` (window previews) and `nv12` (std.gpu.video's
  NV12 to BGRA).
  `tools/check-shaders` validates them and writes them out for `spirv-val`.
- `std.gpu.text` keeps a `std.truetype` atlas and the frame's glyph runs in
  GPU memory and records `text` dispatches; GPU text equals
  `std.truetype.drawRun`'s pixel for pixel and `text.fill` equals
  `std.ui.fillRect`'s (`tests/263_vulkan_text_runtime.mlx`, see
  [truetype.md](truetype.md) and [ui.md](ui.md)).
- `std.gpu` opens a device with one compute queue and, on request, the
  sharing extensions the driver supports: dma-buf import and export
  (`VK_EXT_external_memory_dma_buf`) and imported host memory
  (`VK_EXT_external_memory_host`), and the device's video decode queue
  (`wantVideo`: `VK_KHR_video_queue`, `VK_KHR_video_decode_queue`,
  `VK_KHR_video_decode_h264`/`h265` and synchronization2, a device with
  one chosen over one without). It creates, imports and destroys storage
  buffers (`createReadbackBuffer`: host-cached memory for results the CPU
  reads back), compiles kernels and records dispatches.
- `std.gpu.video` (`gpu/video.mlx`) decodes H.264 on that queue: a
  video session for the stream's SPS (profile, coded size, DPB slots;
  remade when a later SPS needs more), session parameters from every SPS
  and PPS `std.h264` holds (remade when one the picture uses changed),
  the DPB as one NV12 image with a layer per slot (`std.h264`'s slots
  mapped to layers as they are used; the reference and setup slots of
  each `vkCmdDecodeVideoKHR` from the picture's `StdVideoDecodeH264*`
  structures), the slices in a bitstream buffer with start codes. The
  decode is submitted and waited for, then the picture (the DPB layer,
  or the output image where the decoder keeps them apart) is copied on
  the compute queue (the images shared between the two families) into
  the layer's part of an NV12 buffer; `readFrame` converts a slot's NV12
  to BGRA with the `nv12` kernel (`std.gpu.shaders`, built by
  `video_shader.mlx`: BT.601 or BT.709 from the VUI, limited or full
  range, 16.16 fixed point) into a readback buffer, or on the host when
  the kernel cannot be made. `tests/419_gpu_video_runtime.mlx` checks
  the bitstream, the host's conversion, the kernel against it on
  lavapipe and that lavapipe (no decoder) is refused;
  `examples/vulkan-decode` decodes a file's H.264 track on a device that
  has one and saves a frame.
- `std.gpu.swapchain` presents to a window surface: each frame the pattern is
  rendered into a buffer, a callback may draw over it (the Android app's
  label), and the buffer is copied into the acquired image
  (`vkCmdCopyBufferToImage`) and presented (FIFO) with as few images as
  the surface allows. `present` submits with `gpu.submitFrame`, which does
  not wait: the next frame waits for it (`gpu.finishPending`) before
  acquiring an image and reusing the command buffer, and each image has
  its own present semaphore. `gpu.submit` still waits, for code that reads
  results back.

`tests/257_vulkan_sharing_runtime.mlx` runs the sharing paths on lavapipe:
the pattern rendered into a memfd imported as host memory, the blit
reading a memfd imported as a dma-buf (opaque copy, premultiplied blending,
stride-0 fill, target offset), and a dma-buf export when the driver can.
`tests/258_vulkan_swapchain_runtime.mlx` presents through a
`VK_EXT_headless_surface` swapchain, checks the rendered frame and
recreates the swapchain at a new size.

On top of it:

| Example | What it shows |
| --- | --- |
| `examples/vulkan-wayland-client` | A Wayland client (std.wayland) that renders with Vulkan and hands frames over zero-copy: dma-bufs through `zwp_linux_dmabuf_v1`, or rendering straight into its `wl_shm` pool (imported host memory); a copying fallback. |
| `projects/desktop/compositor --renderer vulkan` | The compositor composes on the GPU: client `wl_shm` pools and linux-dmabuf buffers are imported where they are, and the output is rendered in place: nested, into the host window's buffer; freestanding, into the DRM dumb buffer the monitor scans out (exported as a dma-buf), the shaders stepping rows by its pitch (`targetStride`). |
| `examples/vulkan-android` | A NativeActivity presenting through a `VK_KHR_android_surface` swapchain from the system `libvulkan.so`, with touch input moving the ring; built with `--target=aarch64-android` and checked by `tools/emulate_vulkan_android.py`. |

`tools/check_vulkan_wayland.sh` runs the client inside the compositor with
both renderers and both client paths and compares the frames the host
receives pixel by pixel.

## Our own driver

`projects/brix/vulkan` is a Vulkan 1.1 driver for the AMD Radeon RX 580
(Polaris 10, the generation GFX8), written in Mlx: the instance and its
queries, memory, compute, images and draws, and a compiler from SPIR-V to
the card's instructions. A program links it in and offers it
(`driver.offer`); `std.vulkan.loader` then lists it first, as
`builtin:brix-radeon`, while it has a card.
[Its README](../../projects/brix/vulkan/README.md) says how it is built and
where the card's numbers come from.

The driver reaches the kernel through one record of functions (`card.mlx`)
with two implementations: brixOS's native calls 80 to 85 (`card_brix.mlx`),
and the *host card* (`card_host.mlx`), which answers the same calls inside
the process, executes a submit's packets and runs the compiled shaders in an
interpreter of the card's instructions (`wave.mlx`). The tests below run on
the host card or on a model of the same kind. They hold the driver to the
documents, to the Vulkan registry and to answers worked out on the
processor; they do not show what the card itself does. Most of them run in
`tests/run_std_modules.sh`.

### The host card

The host card has to refuse what would hang or mislead a real one, or the
driver's tests would prove little; so it has tests of its own.

- `tests/508_vulkan_host_card_runtime.mlx` holds the calls (memory,
  mappings, fences) and a compute submit whose streams the test builds by
  hand. Each packet, register or shader the card does not know is refused
  with its stream and word. The caches are modelled, so a missing
  invalidation, write-back or wait shows as a stale read or a race instead
  of passing by luck.
- `tests/515_vulkan_host_card_graphics_runtime.mlx` does the same for the
  graphics ring: the queue's preamble and a draw's packets word for word,
  the refusals (a compressed or tiled target, points, multisampling, no
  `CLEAR_STATE`), and the fixed part of the card, whose pixels are held
  against the reference rasterizer below.
- `tests/873_card_clipper_runtime.mlx` holds the clipper: triangles behind
  the eye, past the near or far plane or outside the guard band. Its
  reference decides each pixel in clip space and cuts nothing, so a wrong
  cut shows as a missing or doubled pixel.
- `tests/877_card_texture_runtime.mlx` holds the texture unit on descriptors
  written bit by bit from the public GCN3 document: where a texel lies, the
  formats, selects, wraps, borders and filter weights, against values worked
  out by hand.
- `tests/878_wave_graphics_runtime.mlx` holds the interpreter's part for
  vertex and pixel shaders: image results, quads and derivatives,
  interpolation, exports. A result read before its wait, or an instruction
  that comes too few wait states after another, is refused.

### Entry points, compute and limits

- `tests/503_vulkan_driver_entry_runtime.mlx` asks every command of `vk.xml`
  of each entry point: exactly the commands the driver has may answer, and
  only where the registry allows them. It also holds the result codes, the
  two-call pattern, the properties, and that no device is made on a card
  whose record lists no compute ring.
- `tests/509_vulkan_compute_driver_runtime.mlx` covers compute through the
  loader: memory, pipelines, descriptor pools, fences, and the words a
  dispatch and a barrier write. The nine kernels of `std.gpu` must give the
  processor's words. The self-test at `vkCreateDevice` must refuse a device
  whose compiler is wrong or whose reciprocal is a unit too high.
- `tests/871_vulkan_refusals_runtime.mlx` asks for what is not built, from
  cube maps and multisampling to logic operations and copies of depth
  images. Each request must give an error, no handle and a reason, leave no
  memory behind, and the next picture must be right.
- `tests/945_vulkan_numbers_of_any_size_runtime.mlx` gives sizes, offsets
  and counts at the ends of 31, 32, 63 and 64 bits. The driver's sums are
  checked, so a number it does not look at first would end the program; it
  has to refuse the command or the object instead, and what is bound past a
  buffer's end has no bytes.
- `tests/872_vulkan_command_rooms_runtime.mlx` measures what one command
  takes of the 1 MiB of values it has: a thousand copies, barriers or
  descriptors, sixteen pipelines or a hundred secondary command buffers in
  one call may take a quarter of it. A command that wants more than all of
  it ends the program.
- `tests/869_vulkan_threads_runtime.mlx` makes and drops pipelines, buffers,
  images and fences on four threads while a fifth draws, then draws with
  every pipeline that was kept: one that got another's code or state shows
  itself. It also holds the pipeline cache's data and header.
- `tests/885_vulkan_library_reason_runtime.mlx` holds the line
  `libmlxvulkan.so.1` gives on brixOS for a card that is missing, not
  served, not started, hung, without a graphics ring or switched off in the
  settings. The driver may be offered only on a card with both rings.

### Images and draws

`tests/support/vulkan_scene.mlx` is what most of these programs are written
with: a device, images, pipelines, one command buffer, and the expected
picture worked out on the processor beside what was drawn. With
`VK_DRIVER_FILES` naming another driver's manifest, the same calls run on
that driver, so that a wrong expectation shows itself:

```text
VK_DRIVER_FILES=/usr/share/vulkan/icd.d/lvp_icd.json TEST show
```

Only what is ours alone (tests 871 and 945, what the host card reports) is
left out there.

- `tests/516_vulkan_graphics_driver_runtime.mlx` draws the first triangles:
  with and without indices, as lists and strips, culled, flat, blended, in a
  render pass and in dynamic rendering. A copy without the barrier that
  flushes the colour block must lose the device. The graphics queue family
  and extensions are offered only on a card with a graphics ring. The
  Vulkan 1.1 device commands are held here too.
- `tests/865_vulkan_images_runtime.mlx` takes the 8-bit colour formats
  (R8G8B8A8, B8G8R8A8, R8, R8G8) through clears, uploads with a row length
  and an offset, copies, passes that load or clear, blending and write
  masks, at 50 by 37 pixels.
- `tests/874_vulkan_packed_formats_runtime.mlx` does so for R5G6B5 and
  A1R5G5B5, which WebGL's RGB565 and RGBA5551 need, also sampled, and draws
  to a D16 depth image that the next pass samples. A channel in the wrong
  bits fails it.
- `tests/866_vulkan_depth_stencil_runtime.mlx` holds depth and stencil:
  every comparison and stencil operation, each face's own state, the dynamic
  masks and references, the depth bias, clears inside and outside of a pass,
  and shaders that export a depth or drop pixels.
- `tests/867_vulkan_draws_runtime.mlx` holds how draws are recorded:
  triangle fans (for which the driver writes an index buffer), secondary
  command buffers, viewports turned over or beginning outside the target,
  several vertex buffers, push constants, instances, `gl_FragCoord` and
  `gl_FrontFacing`, and submits larger than one of the kernel's.
- `tests/886_vulkan_figures_runtime.mlx` holds what the driver counts of
  its own work (`mlxVulkanFigures` of the library): a submit and its words
  when the card takes them, draws, passes and copies as they are recorded,
  a command buffer never given, a reading into less room.
- `tests/939_vulkan_long_command_buffers_runtime.mlx` holds command buffers
  of any length: 9000 draws in one render pass, each with another pipeline,
  viewport and colour, in the primary and in a secondary, copies of 4096 rows
  sixteen times and sets bound 40000 times. They take more words than the
  kernel copies for one submit (1 MiB), so `vkQueueSubmit` gives them in
  parts, and the picture must be what the draws one after the other make it.
  A draw whose state is as it was must take three words. On a card with
  room for two submits the driver has to sleep on the fences of its earlier
  work until there is room, never on the clock.
- `tests/868_vulkan_descriptors_runtime.mlx` holds descriptor sets: uniform
  buffers in sets 0 to 3, one of the sets empty and one with dynamic offsets,
  two hundred draws with an offset each, sets written between submits,
  copies, update templates, full and reset pools, and textures by every
  filter and wrap.
- `tests/870_vulkan_vertex_formats_runtime.mlx` reads every vertex format
  the driver reports that a shader reads as floats, at an offset, a stride
  and a stride of 0, against the specification's conversion. Of the colour
  formats of Vulkan 1.0 that are not compressed, a pipeline must take these
  and refuse each one that is not reported.
- `tests/879_vulkan_export_formats_runtime.mlx` holds what a fragment shader
  exports against the formats the card is told: more outputs than targets,
  an unused target before a used one, a depth alone; and two targets of one
  draw with a blending and a write mask each (independentBlend, the one
  feature the driver reports). On the card an export to
  a target without a format never ends, and a target without a format before
  one that has one stops it; the host card refuses both.

The triangles of tests 515 and 516 are held against rasterizers written from
the specification's rules, not from the host card's model, so that a mistake
in the model cannot confirm itself. `tests/support/reference_raster.mlx` snaps
the vertices to the grid of 1/256 of a pixel, culls, covers a pixel by its
centre with the top-left rule and interpolates with perspective.
`tests/support/raster_rules.mlx` was written apart from it and judges 600
triangles of test 516: perspective, moved and upside-down viewports, scissors,
every cull mode, edges through pixel centres. A case whose rounding the
specification leaves open is left out.

### The shader compiler

- `tests/875_shader_modules_runtime.mlx` compiles the 212 SPIR-V modules of
  `tests/support/angle_shaders.bin`, which ANGLE made for WebKit's test
  pages and for two pages written for the test, and runs them on the
  interpreter. What they export or write is held against an interpreter of
  the SPIR-V itself, except for four modules: two that sample cube maps,
  which the model does not have, one whose numbers are the last bits of a
  sine, and one that needs more registers than there are and must be
  refused.
- `tests/876_shader_refusals_runtime.mlx` changes words of those modules a
  hundred times each. The compiler runs in the browser's process on what a
  page brings, so a module it cannot take, however deeply nested, must be
  refused with a reason and never crash it; a compile may take 128 KiB of a
  command's values.

### Canvases on the card

But for the kernels' own test (890), these run a whole path: a canvas over
`std.gpu`, our driver, the kernel's own code for calls 80 to 85 and a model
of the card that runs the shaders.

- `tests/540_canvas_card_runtime.mlx` draws a desktop program's window with
  `std.ui`'s canvas (see [ui.md](ui.md)). Its frames must be the processor's
  pixel for pixel, whether painted whole, in part, or into the window's own
  pages; nothing may pile up in the kernel from frame to frame. With a card
  that is late, hung, short of memory or taken by other programs, the
  program must go on drawing on the processor and say why.
- `tests/890_card_canvas_kernels_runtime.mlx` holds the kernels with which
  Voyager, the browser, composes a page on a card without a graphics ring
  (sprite, quad and blur, `projects/webkit/port/mlx/card/kernels.mlx`):
  compiled by our driver's compiler and run in the interpreter, they must
  give every pixel of the processor's reference.
- `tests/891_card_canvas_painter_runtime.mlx` composes pages with them:
  tiles scrolled, faded and changed in part must match the processor's and
  be uploaded only when they changed; what reaches past a surface is
  refused, and a closed painter leaves nothing in the kernel.
- `tests/892_card_canvas_memory_runtime.mlx` holds the painter's use of the
  card's memory: a video with a new picture each frame stays within two
  blocks, and a frame that needs more than there is is refused alone, the
  next one painted as before.

### The conformance suite

[`projects/cts`](../../projects/cts/README.md) builds Khronos' Vulkan
conformance suite with this repository's toolchain and runs it against the
driver over the host card. The suite's sources are fetched, not kept here,
so both tests are skipped by the runner until `tools/check_cts.sh` has left
its results.

- `tests/521_cts_framework_runtime.mlx` has the suite's framework built and
  its self-tests run. It fails when one of them does, or when the program
  holds an object of another compiler.
- `tests/522_cts_cases_runtime.mlx` reads the suite's result file: each case
  of `projects/cts/check-cases.txt` must be there once, ended and passed,
  by the right release and against our driver. Its reading is first held
  against made-up files with a crash, a cut-off run or another library in
  them.

## Tests

`tests/run_vulkan.sh [compiler]` runs `tests/248_json_runtime.mlx`,
`tests/251_vulkan_api_runtime.mlx`, `tests/255_spirv_module_runtime.mlx`
and `tests/262_truetype_runtime.mlx` everywhere; `tests/253_vulkan_loader_runtime.mlx`,
`tests/254_spirv_compute_runtime.mlx` and
`tests/256_vulkan_icd_runtime.mlx`, `tests/257_vulkan_sharing_runtime.mlx`,
`tests/258_vulkan_swapchain_runtime.mlx`,
`tests/263_vulkan_text_runtime.mlx` and `tests/419_gpu_video_runtime.mlx`
when lavapipe (package
`mesa-vulkan-drivers`) is installed; `tools/check_vulkan_wayland.sh` when
lavapipe and `xkbcli` are; the `spirv-val` and glslang cross-checks
(including the examples' shaders) when those tools are present; the layout
check when gcc and `vulkan/vulkan.h` are; and verifies that
`examples/vulkan-info`, `examples/vulkan-decode`,
`examples/vulkan-wayland-client` and `projects/desktop/compositor` build and that both generated modules are
current.

## Limits

- Methods with a `*const Self` receiver cannot be called on a value yet, so
  commands are free functions taking their dispatch table.
- A struct's methods may only name types declared earlier, and a pointer
  member may only point to a type declared earlier, so aggregates are
  emitted in dependency order and a pointer that would close a cycle is
  `*anyopaque`.
- `VK_KHR_wayland_surface` needs a libwayland `wl_display`; with the native
  std.wayland, Vulkan frames reach Wayland as dma-bufs (linux-dmabuf) or
  through `wl_shm` pools imported as host memory, as
  `examples/vulkan-wayland-client` does.
- lavapipe imports dma-bufs but cannot export them (that needs a kernel
  exporter such as `/dev/udmabuf`), so on it the client's dma-buf path is
  exercised with `--test-memfd-dmabuf`: shared memory offered as a dma-buf,
  which Mesa's import accepts.
- Android: `std.vulkan.loader` uses `dlopen`/`dlsym` (`std.vulkan.system`)
  from `libdl.so`, which the aarch64-android target links. Enum results such as `VkResult` are
  sign-extended after calls through function pointers on both backends
  (`tests/252_negative_enum_runtime.mlx` covers the in-memory part;
  `tools/emulate_vulkan_android.py` checks `VK_ERROR_OUT_OF_DATE_KHR` on
  aarch64).
