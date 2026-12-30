# mlx-vulkan (libmlxvulkan.so)

Vulkan's C API for the C and C++ code compiled here (ANGLE's Vulkan
backend, WebKit's WebGL): `vulkan/vulkan.h`, `vulkan/vulkan_core.h` and
`vulkan/vk_platform.h`, made by mlx-cheaders of `api/`, and
`libmlxvulkan.so`, which a program links in place of Khronos's
libvulkan.so.1. There is no Khronos loader: the driver is found and
opened by std.vulkan.loader.

```sh
./mlx build vulkan                       # the headers (mlx-out/include/mlx-vulkan) and the library
compiler/libc/vulkan/generate.sh         # api/vulkan_core.mlx and commands.mlx again, from the registry
tools/check_mlx_vulkan.sh                # the headers in C and C++, a buffer filled on the GPU
```

- **The headers**: `api/vulkan_core.mlx` is generated from
  std/registry/vulkan/vk.xml (Vulkan-Headers 1.4.362) by `generate.mlx`
  with std.vulkan.registry: Vulkan 1.4 and every extension of no window
  system, not provisional, not of video coding, as Vulkan-Headers'
  vulkan_core.h has them (the handles, the enumerations with their
  `_MAX_ENUM`, 64-bit flag bits as constants, the structures in
  dependency order, a run of bit-fields as one `uint32_t` named after its
  fields, every command's `PFN_` type and prototype); the macros
  (`VK_DEFINE_HANDLE`, `VK_NULL_HANDLE`, `VK_MAKE_API_VERSION`...) are its
  `c_macros`. The window systems' headers (vulkan_wayland.h...) are not
  made.
- **The driver**: the first, in the Khronos loader's search order
  (`VK_DRIVER_FILES`, `VK_ICD_FILENAMES`, `VK_ADD_DRIVER_FILES`, the
  icd.d directories), that loads and has a physical device; it is opened
  with `RTLD_LAZY`, as that loader opens drivers (lavapipe's
  dependencies name glibc functions mlxlibc binds lazily). No layers.
  Before any of them comes a driver the library carries itself
  (`library.carry(offer, why)`, called by a root module of
  projects/brix/vulkan/library): on brixOS, whose library is built of
  brix.mlx there, our own for the RX 580, and no manifest is looked for;
  where it cannot be offered, one line says the kernel's reason (the card
  not started, hung, without a graphics ring, switched off). The library
  for Linux carries none.
  `mlxVulkanOwnDriver()` says whether the driver in use is our own.
  `mlxVulkanFigures(numbers, room)` gives what that driver counted since
  the library was loaded (submits, words, time in the card's submit, waits
  and their time, draws, passes, copies and their bytes, submits without
  room): `library.carryFigures(read)` of the same root module.
- **The dispatch**: objects are the driver's, unwrapped; the first word of
  each dispatchable one (left to the loader by the loader/driver
  interface) points to its instance's or its device's table (`dispatch.mlx`),
  filled from the driver's `vk_icdGetInstanceProcAddr` and
  `vkGetDeviceProcAddr` (an alias's target when the driver lacks the
  name). `commands.mlx` (generated) exports every command under its C name,
  calling through the table; `vulkan.mlx` the commands that make, find or
  end dispatchable objects (instances, physical devices, devices, queues,
  command buffers) and those only a loader answers (versions, layers,
  instance extensions). `vkGetInstanceProcAddr` and `vkGetDeviceProcAddr`
  give a system's driver's own functions but for those. Of our own driver
  they give this library's exports: it is Mlx code that wants an arena, and
  each thread has a room of 1 MiB for it, taken for the length of a
  command. A name the driver has no command of is null, and a missing one
  called by its C name says so once and answers an error; it never ends the
  process.
- **What failed**: the first error each command answers is a line
  (`mlx-vulkan: vkQueueSubmit answered VkResult -4`).
- **Tracing**: with `MLX_VULKAN_TRACE` set, each command called through
  the tables is written on the standard error with its first argument
  (`vulkan: vkCmdDraw 0x...`): what a crash in the driver came after.
  Then `vkGetDeviceProcAddr` gives this library's functions too, so that
  the commands a program calls through pointers it asked for are said
  as well.
- **Checks**: tests/885 (what is said of each state of the card),
  tests/own.c and tools/check_voyager_driver.sh (WebKit's pages through our
  own driver on a card of the host).
