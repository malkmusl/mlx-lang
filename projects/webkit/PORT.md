# PlatformMlx: WebKit's port to Mlx

Voyager, our browser, first runs on WebKit, the reference engine. Our
own engine, Lattice, comes later: WebKit translated to Mlx by the C++ to
Mlx translator, then reshaped. This page is the design of the WebKit port
that comes first, **PlatformMlx**: what WebKit 2.54.1's sources
(`WEBKIT_SOURCE`, by default projects/webkit/upstream, the release as
it is: UPSTREAM.md) are built as, what the port supplies, in what order, and what of this
repository's older plan (the WPE port on C library emulations) it retires.

## The principle: not a fork

WebKit's sources stay as they are. No WebKit file is patched, copied in
modified form or kept on a branch: WebKit is the bootstrap of Voyager,
and its daughter Lattice takes over from it, so all work done here must
be work on *our* side of WebKit's platform abstractions. The port is made
of these alone:

- **The build description** (projects/webkit/build.mlx and its modules):
  which of WebKit's files are compiled, in which source lists, with which
  defines and include directories, and the generators' outputs
  (generators/, already WebKit's to the byte).
- **The configuration**: the port's `cmakeconfig.h` lines and feature
  defines (config.mlx), the `USE_*`, `ENABLE_*` and `HAVE_*` choices a
  CMake port makes in its `Options<PORT>.cmake`.
- **The port's own sources** (projects/webkit/port/, to come): C++ files
  that implement what WebKit leaves to a platform (a `ResourceHandle`, a
  `FontCache`'s platform half, `GraphicsLayer::create`, image decoders
  of WebKit's decoder classes, the embedder's clients), and the headers
  WebKit expects a port directory to have (`ResourceRequest.h`,
  `ResourceResponse.h`, `CertificateInfo.h` of `platform/network/<port>`).
- **Mlx**: the standard library (std.http, std.tls, std.png, std.unicode
  and the rest), reached from the port's C++ through `export` functions
  with the C ABI that the port's headers declare `extern "C"`; and the
  Mlx side of the port (projects/webkit/port/*.mlx, one plugin, to come)
  where std needs a C-callable face shaped for WebKit.

Four ways to choose without patching, in this order of preference:

1. **Configuration**: a `USE_*`/`ENABLE_*` off where WebKit supports it
   (video, WebRTC, XSLT), on where WebKit's generic code is enough.
2. **Source selection**: compiling WebKit's generic files and the
   platform files of another port that fit (Skia's graphics, the BMP
   and ICO decoders, the Adwaita theme, the PlayStation port's
   accessibility stubs, `platform/unix`), and not compiling the ones that
   do not (the soup network code, `FontCacheSkia.cpp`).
3. **Same-name replacement**: a port file defining the functions or the
   class WebKit's generic code names, where WebKit's own definition is a
   file we do not compile (`PNGImageDecoder.h`/`.cpp` of our own over
   std.png, found first on the include path; `FontCache`'s platform
   functions in `FontCacheMlx.cpp`). The replaced class's header stays
   WebKit's whenever other WebKit files include it.
4. **An open point**, written below, where an abstraction cannot be met
   that way. Nothing is patched to get past it.

### The toolchain, not WebKit

The tree is projects/webkit/upstream, the release tarball as it is
(UPSTREAM.md; tools/check_webkit_upstream.sh fails on any change to it).
What WebKit's sources need of a compiler that ours lacks is added to the
toolchain, never patched around in them. The tree used until M8,
/home/user/csrc/wpe/wpewebkit-2.54.1, had two headers patched by hand;
mlx-cc compiles both as released now:

- **libpas's double-free check** (pas_segregated_page_inlines.h,
  `pas_segregated_page_deallocate_with_page`): x86-64 inline assembly
  that clears the bit and, when it was clear, calls
  `pas_segregated_page_deallocation_did_fail` (`btrl; jc 0f; movq ...,
  %rdi; call ...; 0:`). The patch left the check out for `__mlxcc__`
  (the C fallback of ARM and RISC-V instead). mlx-cc's inline assembler
  now calls a symbol out of the text as GNU as does (a relocation for
  the linker, the stack 16-byte aligned at the call):
  compiler/cc/tests/inlineasm.c.
- **WTF's SIMD helpers** (SIMDHelpers.h: `isNonZero`,
  `findFirstNonZeroIndex`, `findLastNonZeroIndex`): on `CPU(X86_64)`
  they convert SIMDe's NEON-style vectors to `__m128i` and test them with
  SSE2 (`simde_uint8x16_to_m128i`, `_mm_test_all_zeros`,
  `_mm_movemask_epi8`), which SIMDe defines only on its native x86 path
  (`SIMDE_X86_SSE2_NATIVE`). The patch took the generic code unless that
  path was there. SSE2 is x86-64's baseline: every compiler for it has
  the intrinsics and SIMDe takes that path, as WebKit expects. mlx-cc's
  <mmintrin.h>, <xmmintrin.h> and <emmintrin.h> now have all of MMX's,
  SSE's and SSE2's intrinsics (compiler/cc/tests/ssebaseline.c and
  tests/cpp/ssebaseline.cpp), and the port tells SIMDe so with
  `-DSIMDE_X86_SSE2_NATIVE` beside `-DSIMDE_NO_VECTOR` (build.mlx): a
  command-line define of SIMDe's own configuration that turns a code
  path on, to what it is with any x86-64 compiler. mlx-cc now has GCC's
  vector types too (`vector_size`, compiler/cc/vector.mlx; `__m128`,
  `__m128d` and `__m128i` are such types, kept in memory) and predefines
  `__MMX__`, `__SSE__` and `__SSE2__` as GCC does on x86-64: WTF's
  `CPU(X86_SSE2)` paths, fast_float's and Skia's SSE2 paths (the
  blitters, SkSwizzler_opts.inc's `__m128` divided and compared with the
  operators) are compiled as with any x86-64 compiler. Skia's SkVx
  compiles on the vector types too, but `-DSKVX_DISABLE_SIMD` stays in
  Skia's flags: a vector is kept in memory, and SkVx's arrays, whose
  lanes are slots in registers since split.mlx, are two to five times
  faster in SkM44 and SkMatrix (skia.mlx has the figures and says what
  else stays portable). With `__SSE2__` and GCC 12 SIMDe would take
  `_Float16` for its half floats, a type mlx-cc has not: the port keeps
  them portable with `-DSIMDE_FLOAT16_API=1` (SIMDe's own configuration
  macro, its `SIMDE_FLOAT16_API_PORTABLE`), which WebKit does not use.

## Where it stands

- **M1, done**: the JSCOnly port's jsc (`./mlx build webkit-jsc-shell`,
  mlx-out/webkit/bin/jsc) runs on mlxlibc alone. Its interpreter is
  mlxlibc's loader (`mlx-out/libc/libmlxc.so.1`, `Port.mlxlibc` in
  build.mlx), `libc.so.6` is that loader, `libm.so.6` mlxlibc's beside
  it, mlxlibcpp its C++ library, mlx-unicode its ICU; a running jsc maps
  nothing of glibc. What it took (tools/check_jsc_mlxlibc.sh,
  tools/check_regex.sh):
  - `regcomp`/`regexec` (JavaScriptCore's configuration files,
    runtime/ConfigFile.cpp): the last C library functions jsc took from
    glibc. mlxlibc has POSIX regular expressions now
    (compiler/libc/regex.mlx), and mlx-cc's `<regex.h>` glibc's layout.
  - `pthread_getattr_np` of the main thread: mlxlibc described a stack
    at address 0, so WTF's `StackBounds` gave JavaScriptCore a limit that
    every script overflowed before its first statement. It describes the
    kernel's stack now, as glibc does.
  - `ldexpl` was already there (the x87 page of the loader); threads,
    TLS, `dlopen`, signals, time, `mmap`/`madvise`, `sysconf`,
    `getauxval` and the rest were enough as they were.
  - The loader looks for libraries in its own directory (after
    `LD_LIBRARY_PATH`, before the system's), where `libm.so.6` is.

  The test scripts (projects/webkit/tests/jsc: Intl as node prints it,
  the core language, number formatting, a stress of the runtime, sorting,
  typed arrays) print what the glibc-linked jsc printed, byte for byte,
  also with `--collectContinuously=true`, `--useConcurrentGC=false` and
  `--useSamplingProfiler=true` (the collector's thread suspending the
  main thread with signals). One known problem is the same on both C
  libraries and not mlxlibc's: `$262.agent` (several threads running
  scripts) crashes jsc.
- WebCore: about 35 of 52 sampled files compile with WPE's flags
  (WEBCORE.md); the WPE targets (`webkit-wpe-*`) build WTF and
  JavaScriptCore on mlx-glib.
- **M2, done**: the port is described and builds. `config.MLX`
  (JSCOnly's configuration with WebCore's choices above), the source
  selection (webcore.mlx's `mlx()`: Sources.txt, the Skia and Adwaita
  lists, lists/webcore-mlx-sources.txt of other ports' files that fit,
  port/SourcesMlx.txt, without lists/webcore-mlx-skipped.txt), what
  WebCore's build generates for those feature defines
  (`webkit-mlx-webcore-derived`), and the targets: `webkit-mlx-pal`
  (libPAL.a, built), `webkit-mlx-webcore` (libWebCore.a),
  `webkit-mlx-port` (libmlxwebport.so, built) and
  `webkit-mlx-webcore-test`, the program of tests/webcore-mlx.cpp
  linked with all of them on mlxlibc (tools/check_webkit_mlx_port.sh).
  The port's sources are in projects/webkit/port (below: what each
  replaces); those that only stand in for later milestones say so with
  a `// STUB (Mn: ...)` line, which the check lists. What remains is
  mlx-cc's: the units it does not compile yet are listed in WEBCORE.md,
  each with its first error.
- **M3, done**: webcore-dump (tests/webcore-dump.cpp,
  `./mlx build webkit-mlx-webcore-dump`) loads a page with the port's
  clients and WebKitTestRunner's settings (hinting off, mock scrollbars,
  its GLib fonts.conf over Liberation and DejaVu, Ahem as a test font),
  lays it out at 800x600 and prints the render tree. 37 of the 44 layout
  tests of tests/layout pass against the GLib/WPE baselines at 2.54.1
  (tools/check_webkit_mlx_layout.sh); the 7 others are listed with their
  causes in tests/layout/failures.txt, all mlx-cc bugs already fixed in
  epoch 5 (a braced assignment `p = { x, y }` through the wrong
  constructor, an enum argument not promoted to int) and to pass after
  the next full rebuild. The bugs M3 found were mlx-cc's code generation
  (CODEGEN_EPOCH 3 to 5: casts to classes, branch temporaries, elided
  braced temporaries, 128-bit constants, constexpr pointers into
  globals), mlx-unicode's UText API, and the port's font cache. A full
  rebuild of WebCore, the port and webcore-dump takes about 18 minutes
  (`-j 4`, memory-aware); a port-only change relinks. With epoch 5 and 6
  all 44 pass.
- **M4, done**: `webcore-dump --png OUT.png` paints the view into a Skia
  raster surface (CPU, N32) through GraphicsContextSkia and writes it
  with std.png (the port's `mlxweb_image_write_png`); `--reference`
  compares it with a PNG. tools/check_webkit_mlx_paint.sh paints the
  pages of tests/paint (boxes and a translucent background, borders and
  an outline, Ahem text, linear gradients, a PNG image through the port's
  std.png decoder at its size and scaled) against references that
  make_references.py computes from what each page draws: 5 of 5 match to
  the pixel (a channel off by 1 at most; the gradient page crashed until
  mlx-cc's decltype(auto) fix of epoch 8). M4 found mlx-cc's class template instance
  made through a reference while its argument was only declared (no size:
  BorderEdges returned in registers, epoch 6).
- **M5, done**: Voyager (projects/voyager, `./mlx build
  webkit-mlx-voyager`, mlx-out/webkit/mlx/bin/voyager). engine.cpp is
  WebCore in the process (the port's clients, a chrome client that notes
  repaints, an editor client that lets text be edited, the keys' editing
  commands and WPE's key identifiers, by which WebCore's EventHandler
  scrolls a line on Down and moves the focus on Tab) and calls
  libvoyager.so: the pilot (pilot.mlx), which turns WTF's RunLoop on the
  process's first thread and starts the window (voyager.mlx) on a Safe
  Thread of its own, a std.ui.host window on the compositor drawn into
  wl_shm buffers ("Voyager's threads" below; at first the window's loop
  was the first thread's, and a page's script held the window). Each
  frame the engine's frames thread copies the shown tab's composited
  frame into the buffer's pixels; the pointer, keys with their text and
  the window's size go to the engine as commands, the wheel to its input
  thread; Ctrl+C and Ctrl+V go through the compositor's clipboard. tools/check_voyager.sh runs it
  under tools/wayland-test-host: the page shows, the wheel scrolls it, a
  click focuses a text field and keys type into it, a word copied and
  pasted, a link followed to another file: page, and the screenshot shows
  that page as painted. mlx-cc now refuses a call whose result is a class
  only declared (Voyager's first engine took EventHandler's results so).
- **M6, done**: http and https. The port's loader (embed/MlxNetwork.cpp)
  runs each request on the Mlx side (port/mlx/http.mlx: at first with
  std.http's client, one request a thread; now all of them on one
  std.http.engine, "Network" below; gzip and deflate;
  https with std.tls, the chain checked by std.x509 against the system's
  CA bundle, std.platform's `CA_CERTIFICATES` (/system/settings/certificates
  on brixOS), and `MLXWEB_CA_FILE`: port/mlx/trust.mlx, one store for
  http.mlx and websocket.mlx; an intermediate certificate a server
  leaves out fetched from the http:// address its certificate names, as
  browsers do, but from none nearer to this machine than the server
  (its own network, itself), std.http.issuers: the loader's connections
  by std.http.secure, websocket.mlx by
  tls.setIssuerFetcher; https and wss through the system's proxy
  by CONNECT when there is one, port/mlx/proxy.mlx: std.http.proxy's
  settings, https_proxy and no_proxy, on brixOS /system/settings/proxy
  first) and gives the response, the data and
  the end to WebCore's ResourceLoader on the main thread (a load with no
  response a ResourceError of org.mlx.network whose description ends
  with the Mlx side's reason: "The secure connection
  failed: certificate: unknown authority (GTS Root R1)"; the frame loader
  client keeps the last, lastError, for the embedder); redirects are
  WebCore's (`willSendRequest`, 303 and a POST's 301/302 made GETs), the
  cookie jar std.http's (with its public suffix list) behind
  NetworkStorageSessionMlx and the page's CookieJar. Forms (GET, POST,
  urlencoded and multipart), `fetch` and XHR go the same way;
  synchronous loads too. Caching is WebCore's memory cache with the
  response's headers (no disk cache: M7). WebSockets (embed/MlxWebSocket.cpp,
  the page's SocketProvider; port/mlx/websocket.mlx) do the handshake,
  frames, permessage-deflate and wss: (std.tls) on a reading thread of
  their own. Voyager has a toolbar: an address field (Ctrl+L or a click,
  Enter loads, http: when no scheme is typed), back and forward (the
  buttons, Alt+Left and Alt+Right). tools/check_webkit_mlx_network.sh
  starts tools/http-test-server (Mlx: a redirect chain, cookies set and
  echoed, a form's POST echoed, JSON, gzip, chunked, a WebSocket echo,
  and the same over https from std.tls's new server side,
  std/src/tls/server.mlx, with a test root and certificate it makes at
  start with std.asn1's DER writer and Ed25519) and compares what
  webcore-dump prints of 16 pages (the user agent's among them), then
  that an unknown root is refused: 17 of 17 (later also the https pages
  through the server's CONNECT proxy, https_proxy set, each connection
  a tunnel). tools/check_voyager.sh types an address and goes back and
  forward. https://example.com loads headless (its text printed) when
  this machine reaches it; no check depends on the network. M6 found
  mlx-cc's generic lambda converted to a function pointer (the closure's
  address taken: epoch 7).
- **M7, part 1, done** (storage and the HTTP cache): a profile
  (embed/MlxProfile: Voyager's ~/.local/share/voyager and
  ~/.cache/voyager, `--profile DIR`; webcore-dump's a temporary one unless
  `--profile` is given), localStorage persisted per origin in SQLite and
  sessionStorage per tab (embed/MlxStorage), WebKit's IDB server in the
  process over SQLiteIDBBackingStore (embed/MlxIndexedDB), the HTTP cache
  on disk (port/mlx/httpcache.mlx) and the cookie jar kept in SQLite
  (port/mlx/cookies.mlx): "Storage" and "Network" below. Frames are made
  now (MlxFrameLoaderClient::createFrame, as WebKit2's
  WebFrame::createSubframe), window.open's page has its opener and a copy
  of its session storage, and webcore-dump runs WebKit's dumpAsText tests
  (`--test`). Checks: tools/check_webkit_mlx_storage.sh (62 of 62 layout
  tests of storage/domstorage and storage/indexeddb),
  check_webkit_mlx_network.sh (24 of 24: the cache's max-age, ETag and
  no-store across two runs of a profile, cookies kept with their expiry),
  check_voyager.sh (localStorage across a restart, the profile on
  voyager://version). M7 found in mlx-cc (epochs 11 and 12, each with a
  test in compiler/cc/tests/cpp): a scoped enum converted implicitly to
  an integer in overload ranking (WTF::Persistence::Encoder wrote an
  enum's tag as one byte where the decoder reads eight: no IndexedDB key
  path could be read back; scopedenumoverload), and a bit-field of an
  `enum class : bool` read back sign-extended (ScriptElement's
  ParserInserted: no external script blocked the parser, so a page's
  inline scripts ran before the scripts they use; boolenumbitfield).
- **M7, part 2, done** (WebCrypto, downloads, uploads): WebCrypto's
  platform half is the port's `crypto/mlx` over std.crypto, std.aes,
  std.asn1 and std.random (port/mlx/crypto.mlx): SHA-1 and the SHA-2s,
  HMAC, AES-CBC, AES-CTR, AES-GCM, AES-KW, PBKDF2, HKDF, ECDSA and ECDH
  on P-256, P-384 and P-521, Ed25519, X25519, RSASSA-PKCS1-v1_5,
  RSA-PSS and RSA-OAEP, keys imported and exported raw, as JWK, SPKI and
  PKCS #8 ("Crypto" below); getRandomValues and randomUUID take the
  kernel's random bytes. Downloads (embed/MlxDownloads: an attachment, a
  link's download attribute, a blob:, data: or file: URL, a type no frame
  shows) go to the embedder's folder, Voyager's XDG_DOWNLOAD_DIR, listed
  in its sidebar and on voyager://downloads; `<input type=file>` opens
  std.ui.chooser in Voyager (webcore-dump `--upload PATH`), and the files
  reach forms (multipart bodies read from the files), FormData, File,
  FileReader and Blob (blob: URLs are loaded now: "Downloads and
  uploads" below). Checks: tools/check_webkit_mlx_crypto.sh (152 layout
  tests of crypto/subtle and crypto/, a third of each large group: 354
  of the 355 that need no worker pass), check_webkit_mlx_network.sh (30
  of 30: Ed25519, X25519 and ECDSA known answers, downloads of each kind
  with the files' contents, uploads by form, several files, script),
  check_voyager.sh (a download into a temporary XDG_DOWNLOAD_DIR shown on
  voyager://downloads; an upload through the chooser), storage 63 of 63:
  keypath-basics's abort was mlx-cc's (epoch 13, datamemberhides): a
  data member named unqualified in a member function was taken for a
  base's member function of the same name, so ConcurrentPtrHashSet's
  Table read TrailingArray's `size()` as its size, never grew, and the
  collector found its opaque roots' table full. std.crash now reports
  one thread's crash while another thread crashes (the collector's
  markers both failed the check: two half reports, no frame named).
- **M7, part 3, done** (its open points closed): mlx-cc's two "gaps" of
  part 2 were the port's own mistakes (WTF's Vector has a
  `(FillWith, size, value)` constructor, no `(size, value)` one;
  `blobRegistry()` gives a CheckedRef, reached with `->`), found by
  compiling the unit with the original lines; the workarounds are gone
  and mlx-cc's messages now say so (the class and the arguments' types
  spelled as C++ writes them, "did you mean '->'?";
  compiler/cc/tests/cpp/diagnostics). RSA takes keys of up to 16384 bits
  and of a few (rsa-import-spki-small-key), and of more primes; pairs
  are made off the main thread; the crypto check runs crypto/workers'
  78 tests too (231 of 231). Downloads come from the load WebCore made
  (a POST's attachment with one request), streamed to
  "NAME.EXT.download", paused and resumed with Range, cancelled, and
  kept in the profile; Voyager shows them as Safari does (the toolbar's
  button, its ring and popover; the sidebar's list is gone), and its
  file chooser has a path field and places, opening where the app last
  chose. Checks: network 37 of 37 (a POST's attachment, a large
  download paused, resumed and cancelled, the list across two runs),
  check_voyager.sh's scenarios 18 to 21.
- **M8, part 1, done** (composited layers on the CPU: scrolling,
  animations; "Compositing" below): accelerated compositing on, with
  WebKit's coordinated graphics (GraphicsLayerCoordinated, tiled backing
  stores painted on demand, SkiaCompositingLayer) and its threaded
  scrolling tree; the port's MlxLayerTreeHost composites on a thread of
  its own at the display's rate (synchronously in webcore-dump), with
  damage passed down to the wl_shm buffer's; wheel, Page Down and a
  scrollbar's drag scroll without painting again; CSS animations of
  transform and opacity run on the compositor's clock, as
  requestAnimationFrame does (MlxDisplayRefreshMonitor); forced dark
  and the port's theme as before. mlx-cc (epochs 15 and 16, tests
  nestedfriendadl and implicitcopyvptr): argument-dependent lookup for
  an operand of a nested class started in the class around it
  (ScrollingStateNode's Variant comparisons), and an implicit copy
  constructor did not store the class's vtable pointer (a copied
  GraphicsLayerKeyframeValueList's values called through address 0 when
  an animation started). mlx-profile samples a thread by name
  (`--thread MlxCompositor`), lets the program run while it names a
  sample's addresses, and names them by a binary search of an index of
  each file's functions (Voyager, 1.5 GB: seconds an address before).
  Its profiles: the compositor painted an animated 200x200 layer in
  90 ms a frame (Skia's portable blends and its raster pipeline for a
  tile's damaged parts); with the port's row blends and fills
  (SkiaRoutinesMlx.cpp) and the compositing canvas's sprites, 3.5 ms
  (60 frames a second). Scrolling a saved copy of
  en.wikipedia.org/wiki/WebKit by 40 wheel events of 60 pixels, the
  main thread (mlx-profile, from 60 s on, once laid out): without
  compositing busy 3.2 s of the 5.5 s, 89% of it painting the view
  again; composited 1.1 s, 33% of it recording the 10 tiles that come
  into view, 31 frames composed. Checks: check_webkit_mlx_paint.sh 15 of
  15 (composited.html, fixed.html, overflow.html, perspective.html,
  composited.html@forcedark), check_webkit_mlx_compositing.sh 103 of
  103 (WebKit's compositing/ layer trees), check_voyager.sh's
  scenarios 22 and 23.
- **M8, part 2, done** (WebGL; "WebGL" below): WebGL 1 and 2 on ANGLE's
  Vulkan backend (`webkit-angle`, as WebKit's Linux ports configure it,
  with its SPIR-V translator, no GL or EGL library of the system), whose
  Vulkan is the port's own libmlxvulkan.so (compiler/libc/vulkan: Vulkan's
  C API over std.vulkan's loader, its headers by mlx-cheaders from
  Vulkan-Headers' registry) over the system's driver, lavapipe where there
  is no GPU. The port's GraphicsContextGLMlx draws into a texture of a
  context without a window and reads each frame back into the canvas'
  layer for the CPU compositor. What it took: in mlx-cc (epochs 17 to
  25, each with its test in compiler/cc/tests/cpp) decltype through
  qualified template arguments, a data member hiding a type, anonymous
  structs in unions, a specialized conversion operator, `{}` for a union,
  piecewise pairs, a partial specialization's members defined late, the
  address of an overloaded function template's instance, a file's own
  unnamed namespace, unions copied as bytes (bison's YYSTYPE in ANGLE's
  GLSL parser), a class template's copy constructor defaulted outside the
  class (ANGLE's FixedVector copied empty: lavapipe drew with garbage
  image views), rvalue streams (`(std::ostringstream() << x).str()`),
  `std::min<double>` as a pointer, a conversion to a base through `Ref`'s
  `operator T &`, class template argument deduction beside a
  constructor template's pack, and a braced pointer for one of two
  initializer_list constructors (ANGLE's SeparateDeclarations: `float c
  = a, s = b;` crashed its translator); in mlxlibc, `RTLD_LAZY` and
  glibc's names for lavapipe's libraries (LLVM, libstdc++), a failed
  dlopen unloaded, `sysconf(_SC_PHYS_PAGES)`, which read the wrong fields
  of `struct sysinfo` (lavapipe's heap was 48 KiB), and its loader's own
  hash index of the Mlx compiler's libraries' symbols, which they chain
  in one bucket (a WebGL context's first start, LLVM's relocations
  looked up, took 13 s; 2.5 s now). MlxLayerTreeHost composes a rendering
  update as soon as it is committed, as WebKit2's ThreadedCompositor
  does (left to the clock's next tick, a page changing each frame ran at
  a quarter of the display's rate). Checks: tools/check_mlx_vulkan.sh,
  tools/check_webkit_mlx_webgl.sh 62 of 62 (WebKit's fast/canvas/webgl and
  webgl tests, conformance wrappers among them), check_webkit_mlx_paint.sh's
  WebGL pages (a triangle, a texture from an image, uniforms, WebGL 2's
  instancing), check_voyager.sh's scenario 24 (a WebGL canvas animated
  on the frame clock: about 38 frames a second on lavapipe in Voyager).
- **M8, part 3, done** (compositing on the GPU; "Compositing" below):
  the layers are composed by WebKit's TextureMapper (its GL painter,
  BitmapTexture, texmap's backing stores, as WPE composes them) over
  ANGLE's GLES on the same surfaceless Vulkan display as WebGL, on the
  compositor thread's own GL context, into a framebuffer whose damaged
  bounds are read back into the wl_shm frame; tiles are still painted on
  the CPU (Skia raster, worker threads) and uploaded into textures
  (Ganesh over ANGLE is not trivial here: WebKit's GPU painting engine is
  SkiaPaintingEngine.cpp's atlases and per-thread GL contexts); WebGL
  canvases are textures shared with the compositor (no read back). The
  CPU's compositor stays for no Vulkan device (there the card's compute
  kernels compose first: "Compositing on the card without a graphics
  ring"), `MLX_COMPOSITING=cpu` and Voyager's `--no-gpu-compositing`. On lavapipe (no GPU in the machine
  measured; ms of the compositor's frame from `MLX_TRACE_COMPOSITOR`,
  busy samples of mlx-profile from 8 s on, CPU's then GPU's): the
  animation of check_voyager.sh's scenario 23 at 60 frames a second both
  ways, 3.9 then 5.2 ms a frame, the compositor thread 271 then 216
  samples, the main thread 727 then 702, the process 14.2 then 16.0 s
  of processor time (lavapipe's threads); a long page scrolled by 24
  wheel events (the whole view damaged each frame) 6.6 then 15 ms a frame,
  11 ms of it the read back of the whole frame waiting for lavapipe's
  rendering, compositor 36 then 48 samples, main thread 158 then 169;
  scenario 24's WebGL canvas 38 then 50 frames a second. Reading BGRA
  had ANGLE convert on the GPU: 15.5 ms an animation frame, 41 frames a
  second, before reads were RGBA swapped on the CPU. Checks:
  check_webkit_mlx_compositing.sh 103 of 103, check_webkit_mlx_paint.sh
  19 of 19 (composited.html@forcedark among them), check_webkit_mlx_webgl.sh
  62 of 62, check_webkit_mlx_layout.sh 44 of 44, check_voyager.sh all,
  on the GPU path; the CPU's path (`MLX_COMPOSITING=cpu`) paints the
  same pixels as the GPU's for composited, forced dark and WebGL pages.
- **M8, part 4, done** (tiles painted on the GPU, frames presented
  directly; "Compositing" below): with the GPU's compositor, Ganesh over
  ANGLE paints the layers' tiles into textures by default
  (`MLX_PAINTING=cpu` for the CPU's painting and uploads), after mlx-cc's
  epochs 27 to 31 fixed what Skia's GPU code met (remove_if copying
  unique_ptrs, deleted assignments taken as bytes, `new (n) T` with a
  size, a `T &` bound to a temporary of another type, a member function's
  result instantiated while its class was laid out, a member template's
  definition applied twice, an overloaded name for a function reference);
  ANGLE has its share context lock. On a GPU the frame is copied by the
  device into the window's wl_shm buffer; on a CPU's device it is read
  back (`MLX_COMPOSITOR_PRESENT=gpu|read`). On lavapipe (ms a frame of
  the compositor thread, then of the embedder's take, from
  `MLX_TRACE_COMPOSITOR`, medians past the load), CPU painting with read
  back, GPU painting with read back, GPU painting presented directly:
  check_voyager.sh's animation 1.4 + 1.7, 1.4 + 1.7, 1.2 + 3.9; a long
  page scrolled by whole views (wheel and Page Down) 4.0 + 1.9,
  3.3 + 1.9, 3.0 + 3.7; the WebGL page 1.3 + 1.7, 1.3 + 1.7,
  1.0 + 4.8 (60, 60 and 56 frames a second). Checks, on the GPU path and
  with `MLX_COMPOSITING=cpu`: check_webkit_mlx_compositing.sh 103 of
  103, check_webkit_mlx_paint.sh 19 of 19, check_webkit_mlx_webgl.sh 62
  of 62, check_webkit_mlx_layout.sh 44 of 44, storage 63 of 63, network
  37 of 37, crypto 231 of 231, check_voyager.sh (also with
  `MLX_COMPOSITOR_PRESENT=gpu`), tools/check_cpp.sh.
- **M8, part 5, done** (JavaScriptCore's LLInt in assembly, the Baseline
  JIT and the DFG): JSCOnly and Mlx build JavaScriptCore with
  `ENABLE_C_LOOP` off and `ENABLE_JIT` and `ENABLE_DFG_JIT` on (FTL and
  WebAssembly off; WPE keeps the C loop). offlineasm's X86_64 back end
  is the port's (generators/offlineasm/x86.mlx, a port of x86.rb and of
  asm.rb's assembler, LLIntAssembly.h byte for byte as the Ruby one
  writes it), and mlx-cc assembles LowLevelInterpreter.cpp's top-level
  asm statement (and MacroAssemblerX86_64.cpp's probe trampolines) as
  GNU as does: relaxed jumps, sections, `.globl`/`.type`/`.size`/
  `.p2align`, data directives, symbolic displacements, RIP-relative,
  GOTPCREL and PLT relocations, VEX moves (epoch 32, tests fileasm and
  typedefenumalias). The JIT's code is mlx-cc's to compile: epochs 33
  to 39 fixed what JavaScriptCore's JIT, DFG and YARR met, each with a
  test in compiler/cc/tests/cpp (using-declarations of using-declared
  functions, a static member hiding a using-declared overload, a class's
  own overloads before its using-declaration's, a base instance's
  template parameter taken as a member, default arguments looked up where
  they were used, a generic lambda in a lambda without `this`, template
  moves of noncopyable classes, `= default` moves beside declared copies
  (the DFG's switch tables were copies its code did not point into),
  a derived object copied through a deleted conversion template,
  std::array<T, 0> returned in xmm0 over the caller's saved rbp,
  log-deep make_index_sequence and calls of 4096 arguments for WTF's
  enumNames, partial ordering, CTAD of the template's own class, empty
  folds, unary operators of classes, and more: compiler/cc/epoch.mlx).
  The extractors and the jsc shell take JavaScriptCorePrefix.h as the
  library does (InlineCacheCompiler.h names `CCallHelpers::Jump` of a
  class it only declares), and port/JavaScriptCoreMlxPrefix.h gives the
  JIT without WebAssembly its CompilationResult.h. mlxlibc needed
  nothing new: the executable allocator's RWX `mmap`, the VM traps'
  signals and `ucontext_t` (a watchdog stops a JIT-compiled loop) were
  there. std.sql freed an INSERT's values as wide as its table was at
  finalization, past them when IndexedDB's store finalized its statements
  after its tables changed (storage/indexeddb/key-generator.html crashed
  one run in five with the JIT's timing; compiler/libc/sqlite3/tests/
  writes.c). Numbers (C loop, LLInt in assembly, Baseline and DFG):
  projects/webkit/tests/bench/bench.js in jsc 8.4 s, 2.35 s, 1.05 s
  (loops 2.6 s, 20 ms, 20 ms; objects 1.7 s, 0.8 s, 0.15 s; arrays 2.8 s,
  0.6 s, 0.23 s; strings 0.4 s, 0.15 s, 0.08 s; regexp 0.19 s, 0.17 s,
  0.11 s; JSON 0.6 s, 0.5 s, 0.45 s); bench.html in webcore-dump 10.0 s,
  3.6 s, 1.05 s; the saved en.wikipedia.org/wiki/WebKit page loads in
  56 s, 56 s, 32 s (without scripts 25 s before, 12.5 s now). jsc's scripts
  print what they did with `--forceEagerCompilation=true`,
  `--useConcurrentJIT=false` and low tier-up thresholds too. Checks:
  check_jsc_mlxlibc.sh (it runs bench.js), check_cpp.sh, check_cc.sh,
  check_sqlite.sh,
  layout 44 of 44, paint 19 of 19, storage 63 of 63, network 37 of 37,
  crypto 231 of 231, compositing 103 of 103, webgl 62 of 62,
  check_voyager.sh, check_webkit_upstream.sh.
- **M8, part 6** (JavaScriptCore's JIT finished): WebCore's CSS selector
  JIT is on (`ENABLE_CSS_SELECTOR_JIT`, as WebKit has it with the JIT on
  x86-64). The selector it compiled for `:root::view-transition` crashed
  on the saved en.wikipedia.org/wiki/WebKit page, a pointer read a byte
  off: the compiler's StackAllocator (cssjit/StackAllocator.h) computes
  `stackReference - stackUnitInBytes()`, a StackReference converting to
  unsigned, and mlx-cc took LayoutUnit's `operator-(int, const
  LayoutUnit &)` for it (the class through its conversion, the unsigned
  through LayoutUnit's converting constructor) instead of the built-in
  subtraction: popAndDiscardUpTo's offsets came out in LayoutUnit's
  sixty-fourths, the generated code addressed its stack slots wrongly.
  mlx-cc weighs the built-in operator as a candidate now
  ([over.match.oper]; epoch 40, test builtinoperatorcandidate), with the
  fixes B3, Air, the FTL and WebAssembly's sources needed (the epoch's
  list in compiler/cc/epoch.mlx). The Wikipedia page lays out with the
  selector JIT as without the JIT (its render tree the same), in 40 s.
  Checks: layout 44 of 44, paint 19 of 19, storage 63 of 63, network 37
  of 37, crypto 231 of 231, compositing 103 of 103, webgl 62 of 62,
  check_voyager.sh, check_cpp.sh (585 programs), check_jsc_mlxlibc.sh,
  check_webkit_upstream.sh.

  An exception thrown in JIT code escaped its `try` (a direct eval's, a
  `replace` callback's, a JSON reviver's, a sort comparator's once the
  caller was compiled): mlx-cc made every JIT operation's
  `ExceptionOperationResult` through ExceptionOperationImplicitResult's
  conversion to a bare `T` (the value alone, the exception flag lost)
  instead of its conversion to `ExceptionOperationResult<T>`; and
  `c ? T(a) : T(b)` moved the branch's temporary into the result by its
  bytes, so the DFG's `Vector<CallVariant, 1>` of a call's status
  pointed into a dead temporary's inline buffer and libpas freed it
  (handleArraySort). Epoch 41 (conversiontemplateordering,
  conditionalinlinebuffer); tests/jsc/exceptions.js
  (check_jsc_mlxlibc.sh) throws each 3000 times.

  The rare stop of webcore-dump on a CheckedPtr to a dead ScheduledTask
  of the generic RunLoop's timer tree (about one run in 30 of crypto's
  RSA key generation, with or without the JIT) is WebKit's, not a
  miscompilation: RedBlackTree::remove takes a node out but leaves its
  m_left and m_right, CheckedPtrs, at the children it had; when one of
  those children's timer is destroyed, WTF_OVERRIDE_DELETE_FOR_CHECKED_PTR
  finds it still counted (scribbles and leaks it), and the removed task's
  next insert releases the dead child. Three timers do it every time
  (tests/wtf-runloop.cpp, built as `webkit-wtf-runloop`; WebKit's main
  branch has the same `remove`). port/wtf/RunLoopGenericMlx.cpp compiles
  RunLoopGeneric.cpp with an explicit specialization of the tree's
  `remove` for the run loop's tasks (WebKit's body, then the node's
  reset), declared before its first use; wtf-runloop's 20000 random
  timer steps pass (check_jsc_mlxlibc.sh), and crypto's five RSA
  key-generation tests passed 150 runs of 150.

  fast/selectors: tools/check_webkit_mlx_selectors.sh runs the
  dumpAsText tests of WebKit's fast/selectors that pass
  (tests/layout/selectors.txt: 219 of the 251 that dump text) with the
  selector JIT. The other 32 fail with or without the JIT, for what
  webcore-dump's test runner lacks: eventSender (:hover, :active, access
  keys), UIHelper, internals' style invalidation counters and selector
  filter hashes, an active and focused window (:focus-within,
  :focus-visible, setWindowIsKey, read-only inputs), a harness file of
  imported/w3c (selector-aliases.html); three print a blank line or a
  word apart from the expected text. A test has 180 s there:
  case-insensitive-attribute-register-requirement-1.html, right but
  slow, takes about 56 s (the runner's default is 60) because each of
  its 973 checks adds a line to the document and its next
  getComputedStyle resolves the style of the whole, longer document:
  seven tenths of a profile in Style::TreeResolver, three tenths of
  all the samples libpas' allocation (below, "What M8's fifth part
  leaves").

  The FTL (B3 and Air) and WebAssembly are on (`ENABLE_FTL_JIT`,
  `ENABLE_WEBASSEMBLY`, `_BBQJIT`, `_OMGJIT`, as WPE has them on x86-64;
  WebKit's B3 needs WebAssembly's headers, so the two go together): the
  in-place interpreter (IPInt, offlineasm's X86_64 back end with its
  SIMD), BBQ and OMG, bounds checks by the fault handler (a signal on
  the 4 GB reservation). What it took, epoch 42 (each with a test of
  compiler/cc/tests): the inline assembler's VEX.128 packed instructions
  and SSE4.1's pmovsx/pmovzx (every form of LLIntAssembly.h's encoded as
  GNU as encodes it; asmavx); offlineasm's 64-bit truncation constants
  as Ruby has them; directives among a macro call's arguments
  (WasmBBQJIT.cpp's `#if CPU(X86_64)` in EMIT_BINARY); a constrained
  parameter's concept by its namespace's name (FTLLowerDFGToB3.cpp's
  `isFunction Func1` beside a member function isFunction); a constexpr
  local made by a class's constexpr conversion (`std::is_signed<T>()`);
  a function by value against a template's `const T &` for an rvalue;
  `extern "C"` kept beside C++ overloads (runWebAssemblySuspendingFunction,
  which IPInt calls); no code after a return, break or goto up to a label
  (B3LowerMacros.cpp calls the 32-bit ARM's Math::i64_div_u after `if
  constexpr (!isARM_THUMB2()) break;`); a qualified call weighs its
  namespace's functions only (simdutf's scalar UTF-8 length called
  itself through `using namespace simdutf;` in an unnamed namespace);
  a lambda in a lambda holds the class's `this` (OMG's patchpoint
  generators ran after their outer lambdas); `reinterpret_cast<void *&>
  ((uintptr_t &) gregs[REG_RIP]) = ...` writes the register (the fault
  handler returned to the faulting load for ever); a generic lambda's
  parameters hide the function's locals from `[=]` (B3's CheckSpecial
  copied the CCallHelpers and freed its buffer twice); a const integer
  local's speculative read leaves no temporaries (the FTL's OSR exit
  destroyed a RefPtr never made); mlxlibcpp's ranges projections through
  pointer elements (Air sorted its stack slots unsorted, and spills took
  the callee saves' places). tests/jsc/wasm.js (modules made byte by
  byte: the tiers, traps, the fault handler, memory.grow, tables,
  imports, SIMD) prints what node does; check_jsc_mlxlibc.sh runs every
  script again with the tiers early (the FTL after 40 runs, BBQ after 10
  calls, OMG after 20) and with eager compilation. Numbers: bench.js
  1.2 to 1.3 s with the FTL as without it (each section is too short for the FTL to pay; 1.05 s at M8's fifth part, the noise of this machine since); a hot numeric kernel 260 ms with the DFG, 214 ms with the FTL;
  bench.html in webcore-dump 1.1 to 1.4 s; the saved Wikipedia page in 48 s with the FTL as without it, its render tree the same (40 s at the selector JIT; style, layout and libpas' allocation are its time, JavaScript a fifth). Checks: layout 44 of 44, paint 19 of 19,
  storage 63 of 63, network 37 of 37, crypto 231 of 231, compositing 103
  of 103, webgl 62 of 62, selectors 219 of 219, check_voyager.sh,
  check_cpp.sh (597 programs), check_cc.sh, check_jsc_mlxlibc.sh,
  check_webkit_upstream.sh.

  mlx-codemap knew little of JavaScriptCore's JIT: a header's shard of
  the index is written by the first unit that reads it, and the first
  to read LinkBuffer.h had the assembler off (one `#if
  ENABLE(ASSEMBLER)` line of it). mlx-cc counts what each file's false
  groups leave out (an `S` record) and writes a shard again when a unit
  leaves out less (tools/check_codemap_cpp.sh, arcs.h).
- **Real sites** (after M6): news.ycombinator.com, en.wikipedia.org,
  www.wikipedia.org, info.cern.ch, example.com, google.com and
  lite.duckduckgo.com load and paint at webcore-dump's 1280x800 (the
  layout and paint checks give `--size 800x600`), and Voyager shows
  example.com. They found in mlx-cc (epochs 8 and 9, each with a test in
  compiler/cc/tests/cpp): a class returned from a `decltype(auto)`
  function copied by its bytes (WTF::switchOn, std::apply: a gradient's
  color stops pointing into a dead temporary; decltypeautoclass);
  `c ? f() : g()` of a class moved into its result by its bytes (a
  GlyphBuffer cached with its inline vectors pointing at the stack;
  conditionalselfpointer); `Vector<T> v { n }` taken as a list of one
  element (pagination's line adjustments; listctornumber); `++it` of a
  class whose only increment is its `operator unsigned &()` (GridSpan's
  range-for ran past its span; conversionincrement); in mlxlibcpp, a
  ranges projection's reference copied (a WebAnimation destroyed while
  referenced; rangesprojectionref). std.crash's report now has 64 frames
  with long C++ names shortened on stderr (whole in crashes.log), and an
  abort says abort() was called.
- **Voyager's chrome on std.ui, dark pages** (after real sites):
  Voyager's toolbar is std.ui's widgets (std.ui.view laid out each
  frame): back and forward as std.ui.controls' chevron buttons, reload
  (stop while the page loads) as plain icon buttons with std.ui.glyphs'
  marks (a circular arrow, new there; the cross), the address field
  std.ui.field (its editing, selection, caret; Ctrl+C, Ctrl+X, Ctrl+V
  with the compositor's clipboard; a first click selects all of it), its
  colours std.ui.theme's for the desktop's scheme (std.ui.appearance:
  the panel's Watch, std.ui.host.lightness), fading with it. The page
  gets the scheme too: `ENABLE_DARK_MODE_CSS` is on (config.MLX; GTK and
  WPE have it on: the `color-scheme` property, `<meta
  name="color-scheme">`, the Page's dark appearance), and the engine's
  setDark calls `Page::setUseColorAppearance` as the GLib ports' web
  views do when the desktop prefers dark, at once when it changes (the
  media queries evaluated again, the styles and the view's background
  resolved again, no reload). `prefers-color-scheme: dark` matches then,
  and a page that allows dark (`color-scheme: light dark`) is drawn in
  its dark variant: RenderThemeAdwaita's system colours for dark
  (Canvas, CanvasText, Field, FieldText, ButtonText, GrayText), its form
  controls, ScrollbarThemeAdwaita's scrollbars and the view's base
  background (Window, the dark Canvas). `MLX_COLOR_SCHEME=dark|light`
  overrides the desktop's. `webcore-dump --dark` paints a page so;
  tools/check_webkit_mlx_paint.sh paints tests/paint/scheme.html light
  and dark (`scheme.html@dark` in pages.txt), and tools/check_voyager.sh
  starts Voyager on a dark desktop once (the toolbar, the page's canvas,
  its prefers-color-scheme box and its text field dark) and switches a
  light one to dark while it runs (both follow, the page is not loaded
  again).
- **Tabs, the port's theme, forced dark** (Voyager as a browser):
  std.ui.field holds text of any length (a block of std.heap that grows,
  wiped when given up; found by halving where a click or the view falls,
  so a field of kilobytes stays quick), so the address field takes long
  URLs whole and scrolls to the caret. Voyager has tabs, each a Page of
  its own in the engine (the bridge's functions take a tab's id: open,
  close, select, and each tab's title, URL, loading, reload and stop;
  only the tab shown is painted and gets the events, every tab's loads,
  timers and rendering updates go on), in a sidebar of std.ui.sidebar
  (title, a dot while loading, close button; a row for a new tab) that
  folds to a strip of the tabs' initials, gliding (Ctrl+Shift+B);
  Ctrl+T, Ctrl+W, Ctrl+Tab, Ctrl+Shift+Tab, Ctrl+1 to 9; window.open and
  `target=_blank` (MlxFrameLoaderClient's dispatchCreatePage, then the
  chrome client's createWindow) open a tab shown, a middle click or
  Ctrl+click a link's tab behind; closing the last tab closes the window.
  The port's theme ("The theme") and forced dark mode ("Forced dark
  mode") are below; Voyager has no setting of its own for the scheme, it
  follows the desktop's (std.ui.appearance; MLX_COLOR_SCHEME, std.ui's
  override, for tests). They found in
  mlx-cc (epoch 10, condreference): a condition declaring a reference
  (`if (auto& entry = cache[key])`, SystemFontDatabase's cache of a
  std::optional) tested the reference, never null, instead of the object
  (its `operator bool`): the system font of every form control was the
  empty one of 0px, so text fields, buttons and selects had no size and
  no text. tools/check_voyager.sh opens, shows and closes tabs (a
  `target=_blank` link, window.open, a middle click whose tab loads
  behind, the keys), folds the sidebar, loads a URL of 875 bytes and
  checks forced dark following the desktop; check_webkit_mlx_paint.sh paints a
  button, a check box, a select and selected text in both schemes, and
  forced dark.

### The user agent

`Mozilla/5.0 (X11; Linux x86_64) Voyager/0.1 (WebKit 2.54.1; Wayland)
AppleWebKit/605.1.15 (KHTML, like Gecko) Version/60.5 Safari/605.1.15`:
WebKit's compatibility string exactly as the GLib ports build it
(UserAgentGLib.cpp's buildUserAgentString, Version/60.5 on purpose: sites
turn away low and some high Safari versions; the first parentheses stay
"X11; Linux ..." whatever shows the windows, as servers read the platform
there), with the embedder's product right after the platform, as
Ladybird puts its own, and a comment naming the engine and
the window system (`MlxFrameLoaderClient::setApplicationNameForUserAgent`:
Voyager's "Voyager", "0.1", "Wayland"; webcore-dump's "webcore-dump/0.1
(WebKit 2.54.1)", no windows). The engine is the one constant `ENGINE` in
port/platform/mlx/UserAgentMlx.cpp: Lattice makes it "Lattice 0.0.1", the
compatibility string staying as it is (as Blink kept "AppleWebKit/537.36").
navigator.userAgent and the requests'
User-Agent header are the same string (the client's userAgent(); std.http's
client sends the request's own User-Agent instead of its default).
Per-site quirks are WebKit's platform/glib/UserAgentQuirks.cpp, compiled
unmodified (lists/webcore-mlx-sources.txt; the port defines
WTF::chassisType(), desktop, which GLib's reads from /etc/machine-info):
a quirk's string is built as buildUserAgentString builds it, without the
embedder's part. tools/check_webkit_mlx_network.sh's
user-agent page checks the header and navigator.userAgent;
tools/check_voyager.sh Voyager's string.

### What a page is told of its window

Sites choose between their desktop and their telephone pages by what the
first script finds: `innerWidth`, the width media queries, `outerWidth`,
`screen.width`, whether the pointer is a mouse. Each has one source:

- *The chrome client* is the port's own, whole:
  `port/embed/MlxChromeClient` derives from `ChromeClient` itself and
  answers every one of its pure functions (WebCore's `EmptyChromeClient`
  declares its answers `final`, and a page with one is a "utility page":
  `Page::isUtilityPage`, which leaves it out of the memory pressure
  handler's count of pages and of the performance monitor). The embedder
  says where its window and its page are with `setWindow(window, page)`,
  both in the screen's coordinates as far as it knows them: `windowRect`
  (`outerWidth`, `outerHeight`, `screenX`), `pageRect`, and the way from
  the root view to the screen and back are answered of them. The pointer
  is a mouse (`hoverSupportedByPrimaryPointingDevice`,
  `pointerCharacteristicsOfPrimaryPointingDevice` fine, and of all
  devices: the `hover` and `pointer` media queries), Tab goes to links.
  What it does not show yet, it refuses plainly: `alert`, `confirm` and
  `prompt` return at once (false, no text), there is no pop-up menu of
  the platform's (the theme draws `<select>` itself), no colour or date
  picker, no printing. Voyager's client derives from it and adds its
  tabs, its file chooser, its compositor; webcore-dump's is still an
  `EmptyChromeClient` whose `final` members it overrides, which mlx-cc
  accepts and a conforming compiler would not.
- *The screen* is `PlatformScreenMlx.cpp`'s: `setMlxScreen` (the screen
  and the part of it windows may use, in CSS pixels) from the embedder,
  `screen.width`, `height`, `availWidth`, `availHeight` and the
  `device-width` media queries from it (`Page::screenPropertiesDidChange`
  when it changes). Until it is set the view's own size is answered, as a
  view has no other (webcore-dump).
- *Voyager* gives both from its window (std.ui.host): the engine's table
  has `place(window, page's corner, screen, free area)`, called at the
  window's every size, and `begin()`, called once, at the first size the
  compositor gave the window, which is when the first page's load starts
  (the address on the command line is checked before the window opens:
  what is no address ends Voyager with a message and status 2). A tab
  made later has the page's size from its making. The screen is the
  output's (`std.ui.host.screen`: wl_output's current mode by its scale,
  and the part the desktop leaves to windows, xdg_toplevel's
  configure_bounds); a compositor that describes no output leaves the
  screen the window's own size, so that `outerWidth` is never more than
  `screen.width`. The window opens 1440 by 900 (the size it was last
  given, kept in voyager.conf, the next time), within the desktop's
  bounds, and the sidebar starts folded where the open one would leave
  the page less than 1000 pixels (projects/voyager/window.mlx).

tools/check_voyager.sh's part 28 holds a page (projects/voyager/tests/
window.html) to these from its first script on, on a desktop of 1600 by
1000 and one of 1024 by 768.

*What WebKit's browsers switch on.* WebCore's settings start as an
embedder with no browser round it would want them; WebKit's own layer
sets some two hundred preferences over them
(UnifiedWebPreferences.yaml's `WebKit` defaults), and a page in an
embedder that sets none finds a browser of some years ago.
`MlxChromeClient::configure(settings)` sets those that need nothing of
the embedder: `loading=lazy` for pictures and frames (a news site's two
hundred pictures are fetched as they come within a window's height of
the window, not all with the page), `window.visualViewport`,
`navigator.sendBeacon`, `navigator.userActivation`,
`navigator.permissions` (WebCore's own controller: everything is still
to be asked for), `DataTransfer.items`, `CompressionStream`, WebKit's
quirks for the sites it knows, resizable text areas, and for a page
nobody sees timers once a second and CSS animations at rest. Compared
with Epiphany (WebKitGTK 2.52) by a page that asks some 180 such
questions, what still differs: no service workers, Cache API, shared
workers, notifications, `navigator.clipboard`, geolocation, media
devices, wake lock, `OffscreenCanvas`, WebCodecs, Web Audio and PDF
viewer (each needs a part of the embedder or of the
port that is not there), and VP8, VP9, Opus, Vorbis, FLAC and MP3 do not
play where H.264, H.265 and AAC do; Voyager answers a mouse and no touch
events, Epiphany on a seat without a pointer the opposite.
tools/check_voyager.sh's part 29 (projects/voyager/tests/features.html)
holds what is switched on.

An element over the whole window (`element.requestFullscreen`) is WebCore's
DocumentFullscreen with Voyager's chrome client: `enterFullScreenForElement`
keeps the promise's handlers in the tab, the window takes its toolbar away
and asks the compositor for the screen, and its answer
(`engineSetFullscreen`, after the page's new size) runs them in WebKit2's
order: `willEnterFullscreen`, the promise, the event. A `<video>`'s own way
(`enterVideoFullscreenForVideoElement`) is turned into the same request.
Nothing waits for a window that does not answer longer than a second.

What an embedder does not want loaded is asked of it by
`port/embed/MlxContentFilter.h` (ENABLE_CONTENT_EXTENSIONS is off: its
compiled lists are the UIProcess's): the loader strategy asks before each
load of a frame (documents of frames, subresources, fetch, XHR, pings,
preconnections), MlxNetwork for each address a load is sent on to, the
WebSocket channel before it connects. Such a load fails as one blocked by a
content blocker; the `<iframe>` or `<img>` it was for gets `display: none`,
also where the preload scanner asked before the element was there. Voyager's
blocker of ads and trackers (projects/voyager/README.md) is the one that
answers.

*A page that is protected from being followed* (`port/embed/MlxPrivacy.h`;
the embedder says which ones are, without its word none is): other sites in
it have a cookie jar and local storage of the page's site ("Storage"), the
Referer says the page's site only and `Sec-GPC: 1` goes with it
(MlxNetwork), `setGlobalPrivacyControlEnabled` and WebCore's
`FingerprintingProtections` are set when the main frame commits (the screen's
size, noise in a canvas that is read back), an `<a ping>` is not sent. Where
a frame goes the embedder may change (`setPlain`: Voyager takes what an
address says of who follows it out): it is asked when the frame's loader is
made (MlxFrameLoaderClient, with the page that leads there) and for each
address a server sends the page on to, before the content filter and WebCore
are (MlxNetwork, with the address that sent it on, so that a site which sends
a page on to itself keeps what it put there; not after the eighth). ITP's
own bookkeeping is the network process's and not in the port; nothing here
learns from what the user visits. ENABLE_CACHE_PARTITIONING is on in one
file, `platform/network/mlx/ResourceRequestBaseMlx.cpp` in the place of
ResourceRequestBase.cpp: the memory cache's key has the page's site, which
all pages get; `setStorageBlockingPolicy(BlockThirdParty)` does the same for
`sessionStorage` and databases.

What lazy loading costs here: pictures arrive while the page is
scrolled, not before, and the one observer of all waiting pictures (258
on bild.de) is asked at every rendering update. On bild.de's recording,
3620 by 1000, the first scroll down runs at 24 to 27 frames a second on
the card's path (25 to 30 without lazy loading) and at 17 to 18 on the
processor's (18 to 24), the way back up at 32 to 34 (24 to 27) and 27 to
31 (21); two runs of each in turns, on a machine under load. Single
frames of 340 to 600 ms half way down are the page's own, with lazy
loading and without: a script for its advertisements asks for `offsetTop`
in a loop while it changes the page.

*The first load.* www.bild.de's recording (80 to 110 requests, 7.3 MB
before the load event) in Voyager on the processor's path and in
Epiphany, in turns, in seconds from the start of the navigation:

| | Voyager | Epiphany |
|---|---|---|
| first picture | 0.6 | 0.5 to 0.7 |
| DOMContentLoaded | 1.8 to 1.9 | 1.0 to 1.5 |
| load | 2.6 to 2.8 | 1.7 to 2.1 |

What is left is for the most part work (mlx-profile: layout a quarter of
the time, style a fifth, scripts a sixth). What had made it 4.7 to 6.7 s
until load were waits: a second player of a file that never got its
answer ("Network", a media file), the graphics driver opened to ask whose
it is where the processor paints, and, the first time, the machine's
fonts read when the first of them was asked for.

WebKit's LazyLoadImageObserver.cpp is compiled as the port's
port/html/LazyLoadImageObserverMlx.cpp, the same file with one statement
written another way: mlx-cc does not evaluate the object of a static
member function called through one (`a()->b().f(x)`, `f` static) and yet
destroys that object's temporaries, here a `Ref<Document>` out of a
register nothing was put into, which ended the program at the first
lazy picture in view. lists/webcore-mlx-replaced.txt names such a file
(`PATH OTHER REASON`): unified.mlx includes OTHER in PATH's place in its
bundle, so that one bundle is compiled again and no other (a source in
webcore-mlx-skipped.txt moves every later source of its directory into
another bundle). The entry goes when mlx-cc is corrected.

## Voyager's threads

Voyager's window does not wait for a page (projects/voyager/README.md,
"Threads", has the user's side and the checks). Four kinds of thread
meet in the process:

- the **first thread**: WebCore, and around it the pilot
  (projects/voyager/pilot.mlx, `voyager_run`): it waits on a wake
  (std.task.wake) for 15 ms at most, takes the window's commands from a
  channel in their order (of a run of pointer motions or sizes the last),
  calls the engine's table for each (engine.cpp's `VoyagerEngine`: the
  only caller, the only thread), turns the loop once (`cycle`:
  `RunLoop::cycle`) and tells the window what changed of the tabs. WTF's
  wake-up of the main run loop (a task dispatched from another thread)
  raises the pilot's wake through libvoyager.so (`voyager_wake_engine`),
  once until the loop has turned;
- the **window's thread**: a Safe Thread (std.thread, in the scope of
  `pilot.run`) that runs std.ui's loop (`host.runBeside`) and
  voyager.mlx. It calls no C and no C++ (a Safe Thread has no thread
  block of the C library's): commands, news, the frames wanted and the
  wheel pass through projects/voyager/link.mlx (std.sync's channels,
  atomic words, two wakes);
- the engine's **frames thread** (WTF's, "Voyager frames"): it waits in
  libvoyager.so (`voyager_frame_next`) for the window to want a frame in
  one of its buffers, takes it from the tab's compositor
  (`MlxLayerTreeHost::takeFrameFromAnyThread`, on the card's path with
  the copy the card makes for it; neither needs the main thread) and
  answers what changed
  (`voyager_frame_done`). It knows what the window's pixels were last
  given, fills the ground while a tab has no frame or is gone, and
  reaches a tab's compositor through the tab's door (engine.cpp's
  `Door`: the main thread shuts it, and waits for whoever is inside,
  before it lets a compositor go). With `--no-compositing` there is no
  compositor: the view is painted on the main thread, which this thread
  waits for. The window's draw waits for the answer 1 s; one that comes
  later (a graphics card that hangs, a page that computes with
  `--no-compositing`) finds the window's loop turning: it is closed as
  ever, but draws nothing and keeps the buffer until the answer is there
  (voyager.mlx's `arrived` and `takeLate`, std.ui.host's `later`), then
  draws all of it. Nor does this thread answer before the card has done
  with the buffer, or write there itself. When the program ends it has 4
  s; after them the process ends without it, status 70 (`engineDetach`);
- the engine's **input thread** (WTF's, "Voyager input"): the window's
  wheel steps, which must not wait behind the commands
  (`voyager_input_next`). It gives each to the page's scrolling thread
  through the tab's door (`MlxLayerTreeHost::wheelFromAnyThread`:
  "Scrolling without the page" below), so a wheel over a page whose script
  computes scrolls at once. Only what has no compositor to give it to
  (`--no-compositing`, a tab the engine has not made yet) goes to the main
  thread (`takeWheels`, before the loop's turn), and what must keep its
  place behind a press, below.
  It also ends a script when the window was closed over one that does
  not return (`VM::notifyNeedTermination`; the exception it ends with,
  `VM::ensureTerminationException`, is made when the threads start: a
  VM without it takes the asking and runs on, and WebCore only makes it
  for workers; `VM::forbidExecutionOnTermination`: nothing of the pages'
  runs after it), and the process when that did not help.

Two ways into the engine have no order between them: the commands (a
press of the pointer, a key), which the main thread takes, and the wheel,
which passes it. Yet a press must hit what the user saw. So the window
counts the presses and releases it has sent into every step of the wheel,
and says how many steps it has sent:

- a press or key that comes to the main thread waits until the steps sent
  before it are the page's (`settleWheels`: the input thread is done with
  them, the scrolling thread too, what they still ask of the main thread is
  done by turns of its loop, then `MlxLayerTreeHost::takeOverScrolls`); a
  tenth of a second and six turns at most, what the page itself computes in
  those turns not counted, and only where a step was sent;
- a step sent after a press that the main thread has not come to scrolls at
  once all the same, and where the page and every box in it were scrolled
  to is noted before it (`scrollPastPresses`,
  `MlxLayerTreeHost::scrolledFromAnyThread`). The press, when it is taken,
  is taken with the page as it was then (`MlxLayerTreeHost::asScrolled`:
  the main thread's positions alone, the layers stay), which is again where
  the scrolling thread has it before anything else runs;
- a step that is the main thread's to answer or to scroll (a listener that
  may prevent, a list box) and was sent after such a press waits behind it
  on the main thread (`waitsForPresses`), and so do the steps after it.

The compositors' threads tell the window of a frame through
`voyager_frame_ready` (a word and the window's wake). The link is never
given back: those threads call libvoyager.so until the process ends.
tools/check_voyager_threads.sh holds the compiler's thread report of
libvoyager.so's module at no shared variable, for Linux and brixOS, and
the window's module to calling nothing of the engine's;
tools/check_voyager.sh, part 30, holds a script of six seconds beside a
window that answers; tools/check_voyager_window.sh plays the threads
hard (MLX_THREAD_CHECK=1).

**What it came to.** Real wheel steps through the window (the test host's
`roll 2560 240 16`, 30 pixels a step; YouTube 150 steps; a window of 3840
by 1040 at 60 Hz), read by tools/scroll_seen.py: the engine before both
lanes (one thread for window and page) and the joined one, three runs each
in turns, four processors shared with other work (load 3 to 6). Pictures
shown a second; then the median time from a step to its picture; the
longest gap between two scrolled pictures, the median of the three runs:

| page, composed on the processor | before | now |
|---|---|---|
| bild.de, recorded | 26; 67 ms; 117 ms | 57.5; 20 ms; 49 ms |
| YouTube's results, recorded | 16; 109 ms; 159 ms | 54; 40 ms; 83 ms |
| tests/long.html | 59; 22 ms; 34 ms | 59; 12 ms; 34 ms |
| a script that computes 300 of 350 ms | 10; 188 ms; 321 ms | 59; 12 ms; 34 ms |

YouTube's results are bound by the compositor: a full frame takes 16 to 18
ms there, two thirds of the compositor thread's own time the filter behind
the page's header, and nearly 3 ms of each frame are a wait for a processor. Sharing that blur among the
painting threads painted the same pixels and was slower (44 to 53 pictures
a second against 50 to 54, four turns).

**The locks, in their order.** A thread that holds one takes only those to
its right, or none:

- the engine's (engine.cpp), each alone: `doorsLock` (the tab's door is
  looked up), a door's `m_lock` (who is inside is counted; nobody holds it
  while inside), `wheelsLock` (the steps and presses counted, the scrolled
  places kept). None is held while a compositor, WebCore or libvoyager.so
  is called; `settleWheels` waits on `wheelsLock`'s condition with an end;
- a compositor's (MlxLayerTreeHost): `m_takeLock` (one taking of a frame,
  or the change of the compositor), then `m_stateLock`, then `m_frameLock`.
  The compositor's own thread never takes `m_takeLock`, so its holder may
  wait for that thread (`dispatchSync`), and nobody waits for the main
  thread with it. `m_frameReadyLock` is held around the window's callback,
  which writes a word and wakes, takes no lock and calls nothing back;
- the frame clock's, the scrolling tree's and the scene's: the clock's
  `m_firingLock` (held for a tick, so that a host that goes waits for the
  tick to end), the tree's `m_treeLock`, the scene's (`m_sceneStateLock` or
  `m_pendingLayersLock`, then `m_layersLock`, then a layer's own), then
  `m_stateLock`, then the clock's `m_lock` (who wants ticks). The tree asks
  for a composition with its lock held: so nobody calls the tree with
  `m_stateLock` held; the tree is fetched under that lock and called after
  it. The input thread takes the tree's alone, to ask whether a step behind
  a press waits for the page; the window's thread takes none of all these.
  A change of the compositor takes the scene's under `m_takeLock`;
  nothing takes that one under the scene's.

The waits, each with an end, none with a lock held: the scrolling thread
for the main one (50 ms where WebKit has it wait for a gesture's step, half
a frame for an update that has begun), anyone for the scrolling thread (50
ms), the frames thread for the card's copy (a second at a time, the door
left between two, until the card has done or given up: 10 s,
port/angle/vulkan_present.cpp), the main thread for
whoever is inside a door it shuts (a taking or a step: those above), and at
the program's end for the frames thread (4 s). The
main thread waits for the scrolling thread's present step without an end of
its own where the tree's nodes go (`invalidate`, and `changeCompositor`
before it takes `m_takeLock`), with no lock held: that step's own waits all
have one.

An update hands over what it knows, and that is older than what the scrolling
thread has done meanwhile: the scroll it began with. WebKit's own order (the
layers recorded, the tree committed, the tree's positions applied over them)
sets that right where the tree still has a scroll to apply; a scroll that the
scrolling thread applied itself during a long update (`didScrollOnThread`) is
none any more, and the page stood a wheel's step or two (30 to 60 pixels)
further up for one picture. So `updateRendering` applies the tree's positions
again, always, after everything the update recorded and before the scene is
handed over. `tools/check_voyager.sh`'s part 22b looks for it ("never jumps
back"): 6 of 10 runs failed without it, none of 10 with it, in turns at a load
of 5 to 7.

## The shape of the port

### The base: JSCOnly, grown to WebCore

WebKit's ports are `Options<PORT>.cmake` plus `Platform<PORT>.cmake`
files. The tarball has JSCOnly, WPE (and GTK's, Cocoa's, Haiku's pieces);
WinCairo's and PlayStation's CMake files are gone, though some of
PlayStation's platform sources are still there.

PlatformMlx builds as **JSCOnly**: `BUILDING_JSCONLY__`, for which
WTF's PlatformLegacy.h defines no `PLATFORM()` at all ("JSCOnly does not
provide PLATFORM() macro"), and bmalloc's BPlatform.h its own case. So no
`PLATFORM(GTK)`, `PLATFORM(WPE)` or `PLATFORM(COCOA)` branch of WebKit is
taken, and every choice of the port is a `USE_*`, `ENABLE_*` or `HAVE_*`
of its configuration. JSCOnly's CMake build stops at JavaScriptCore;
PlatformMlx goes on to PAL and WebCore with source lists of its own
(lists/webcore-mlx*.txt, made from `Sources.txt` and the backend lists of
`platform/Sources*.txt` that fit, as `PlatformHaiku.cmake` does: the one
port in the tarball that builds WebCore without GLib).

| | Choice | Why |
|---|---|---|
| Event loop | `USE_GENERIC_EVENT_LOOP` (RunLoopGeneric.cpp, through port/wtf/RunLoopGenericMlx.cpp, WorkQueueGeneric.cpp, MainThreadGeneric.cpp; JSCOnly's lists/wtf.txt) | No GLib; the generic loop is WTF's own code, timers included |
| Graphics | `USE_SKIA`, CPU raster; no `USE_CAIRO` | Skia compiles here already (`webkit-skia`); WebCore's only living 2D back end besides Cairo (GTK/WPE moved to Skia); CPU first, no EGL |
| Compositing | `USE_COORDINATED_GRAPHICS` and `USE_TEXTURE_MAPPER` on (since M8), layers composited on the GPU by TextureMapper over ANGLE's GLES (since M8's third part), on the CPU by `SkiaCompositingLayer` without a Vulkan device or on a CPU's (lavapipe), unless `MLX_COMPOSITING=gpu`; asynchronous scrolling on a scrolling thread | WPE's and GTK's layers, tiles, TextureMapper and scrolling tree as they are ("Compositing") |
| WebGL | `ENABLE_WEBGL` and `USE_ANGLE` (since M8): `GraphicsContextGLANGLE` with the port's GraphicsContextGLMlx, ANGLE on Vulkan (libmlxvulkan.so) | ANGLE is WebKit's WebGL everywhere; Vulkan is what std.gpu speaks, and lavapipe runs it without a GPU ("WebGL") |
| Network | neither `USE_SOUP` nor `USE_CURL` | A load is the embedder's (`LoaderStrategy`), over std.http and std.tls |
| Images | WebCore's `ScalableImageDecoder`, with our PNG, JPEG, WebP and GIF decoders; WebKit's BMP and ICO as they are | WebCore's decoders call libpng, libjpeg, libwebp; ours call std.png, std.jpeg, std.webp, std.gif, when the picture is painted ("Images") |
| Colour | `USE_LCMS` off, colour management in our decoders (std.colorprofile) | Little CMS is only the decoders' |
| Fonts | Skia's typefaces and our font manager over std.fontconfig | below |
| Text paths | `USE_FONT_VARIANT_VIA_FEATURES` off (GTK and WPE: on) | Kerned and shaped text goes to the complex (HarfBuzz) path through FontCascade::codePath, since GTK's and WPE's own branch for it is under `PLATFORM()`; GLib's layout tests expect it kerned |
| Text | `USE_ICU` through mlx-unicode | below |
| Theme | `USE_THEME_ADWAITA` (the class RenderTheme::singleton() is, ScrollbarThemeAdwaita: GraphicsContext drawing, light and dark; their GLib resources under `USE(GLIB)`), with the port's members and controls in std.ui.theme's colours (below, "The theme"); `ENABLE_DARK_MODE_CSS` (the page's dark appearance: the embedder's `Page::setUseColorAppearance`) | WebKit's own non-native theme, which has the dark variant the desktop's scheme asks for |
| Crypto | PAL's digests ours (std.sha1, std.sha2: `port/pal/CryptoDigestMlx.cpp`); WebCrypto, which 2.54 always compiles (there is no `ENABLE_WEB_CRYPTO` any more), is the port's `crypto/mlx` over std.crypto, std.aes, std.asn1 and std.random (M7: "Compression, WOFF, crypto") | no libgcrypt, no libtasn1 |
| Media | `ENABLE_VIDEO`, `ENABLE_MEDIA_SOURCE` and `ENABLE_MEDIA_SESSION` (since M8's media part): the port's own engine, MediaPlayerPrivateMlx (below, "Media"), over std.mp4, std.aac, std.h264, std.gpu.video (Vulkan video) and std.audio through the Mlx side | the audio and video elements, Media Source Extensions (YouTube's player), no GStreamer |
| Off | `ENABLE_WEB_AUDIO`, `ENABLE_MEDIA_STREAM`, `ENABLE_WEB_RTC`, `ENABLE_ENCRYPTED_MEDIA`, `ENABLE_WEBXR`, `ENABLE_GAMEPAD`, `ENABLE_SPEECH_SYNTHESIS`, `ENABLE_SPELLCHECK`, `ENABLE_XSLT`, `ENABLE_DRAG_SUPPORT` (until M5), `ENABLE_REMOTE_INSPECTOR`, `ENABLE_NOTIFICATIONS`, `ENABLE_GPU_PROCESS`, `USE_GSTREAMER`, `USE_ATSPI`, `USE_LIBWPE`, `USE_GBM`, `USE_LIBDRM`, `USE_AVIF`, `USE_JPEGXL`, `USE_WOFF2` | media, devices and accessibility come after the page itself |
| JavaScript | `ENABLE_JIT` and `ENABLE_DFG_JIT` (since M8's fifth part): the LLInt in x86-64 assembly (offlineasm's X86_64 back end, which mlx-cc assembles), the Baseline JIT and the DFG; `ENABLE_FTL_JIT` and `ENABLE_WEBASSEMBLY` with BBQ and OMG (since M8's sixth part): the FTL (B3 and Air), WebAssembly's in-place interpreter and tiers, bounds checks by the fault handler; WebCore's CSS selector JIT (`ENABLE_CSS_SELECTOR_JIT`, since M8's sixth part) | JavaScriptCore's own tiers on x86-64, as WPE has them, made by the port's own toolchain: bench.js runs in 1.2 s, 8.4 s with the C loop (below) |

### WTF, bmalloc, JavaScriptCore

As M1 has them: JSCOnly's sources (lists/wtf.txt: `generic/`,
`posix/`, `unix/`, `linux/` memory status), on mlxlibc. `FileSystemPOSIX`,
`ThreadingPOSIX` (signals for thread suspension: they work on mlxlibc),
`MemoryPressureHandlerUnix`, `LanguageUnix`, `TimeZone.cpp` with mlx-unicode
and std.timezone, `TextBreakIteratorInternalICUUnix`.

**Memory.** bmalloc's libpas is WebKit's allocator, as upstream has it
(`USE_SYSTEM_MALLOC` off). libpas is written for a compiler that inlines
its `PAS_ALWAYS_INLINE` chains and folds its heap configuration (a 1 KiB
struct built as a compound literal at every use, passed by value down
ten levels) to constants. mlx-cc built that configuration on the stack
at every call: one allocation with its free cost 12 µs, and a Google
page spent 60% of its time in fastMalloc and fastFree. mlx-cc now folds
the configuration's loads in the shared LIR (region loads,
compiler/cc/README.md) and packs the frame's places that are left: the
allocation and free fast paths keep no copy and no zeroing of it, their
frames go from 20 to 25 KiB to 0.5 to 1.2 KiB, and an allocation with its
free costs 290 ns (a loop of 4 million allocations of 16 to 240 bytes;
mlxlibc's malloc 217 ns). With WebCore and JavaScriptCore as they were,
libpas and WTF compiled again: the saved Wikipedia page in webcore-dump
in 6 s instead of 21 s, its render tree the same; bench.html in 1.2 s
instead of 30 s. (`USE_SYSTEM_MALLOC` was on for a day as the way
around it.)

What a page takes, on a window of 3840x1040 by the processor's
compositor, is mostly pixels: the frame that is shown and the one that is
made (13.8 MB each, and as much again for the window's own buffer), the
layers' tiles, the pictures decoded, what filters work on; JavaScript's
heap comes after them. What is kept, and for how long, is decided where
each is made ("Compositing" and "Images" below):

- a tile of nothing has no pixels, and tiles of one colour share one's;
- a picture's pixels go when nobody drew it for a minute, sooner while
  there are more than 48 MB of them; what animations are played in likewise,
  with 48 MB of its own;
- a page at rest for four seconds keeps its last frame and not the target
  of the next; a tab behind the others for ten seconds keeps neither its
  frame nor its tiles (they are painted before it is shown again);
- Skia remembers what it filtered under the numbers of its sources, up to
  128 MB; here a source comes once (`MlxFilterResults` knows them by their
  pixels), so nothing was ever found and ten windows' pixels were kept. It
  is told to forget after each filter (skia.mlx: 2 MB at most).

`port/embed/MlxMemory.cpp` watches the whole. Every five seconds it asks
for the pages' memory: the process's own (`mlxweb_memory_own`: what the
kernel's record of the process says on brixOS, the anonymous and the
shared pages of /proc/self/status on Linux), less what it had before the first page. From
384 MB on (an eighth of a machine of less than 3 GB) what is not in use
goes, as WebCore has it for a gentle warning; from 1 GB (a quarter) all
that can be made again, compiled code and dark pictures too. The same
release comes again only when the memory has grown by a quarter of the
limit beyond what the last one left: a page that needs more is not made
to build the same things over and over. When less than a tenth of the
machine's memory is left (std.os.brix's `system_info`, or MemAvailable)
it is given back as well, whoever took it. The process never ends itself
for its size, as WebKit2's processes of one tab do above 3 GB: it is the
whole browser.

Where the memory is, by function: `MLX_LEAK_CHECK=1 voyager`, then
`mlx-codemap memory voyager` (or Memory in MLX Observatory). libpas hands
blocks out of pages it maps itself, which no watch sees into, so under
the check `MlxMemory::watchBlocks` (first in the engine's main) sets
bmalloc's own switch for the system's malloc before WebKit's heap is
first asked; mlxlibc's malloc is then the watched heap, and every block
is in the memory file with the functions that asked (eight to ten deep:
past libpas, fastMalloc, a vector's growth and `new` to the WebCore or
JavaScriptCore function). The mappings WebKit asks for itself (the JIT's region, the
structure heap, thread stacks) are there by their callers with what of
each is in memory, and every five seconds `noteParts` says what the
parts hold as purposes: JavaScript's heap in use and reserved, machine
code, the layers' tiles, the cache by kind, the pictures' pixels, Skia's
caches. The reader adds it up against the resident size (the program's
file, libraries and shared memory by the system's mappings) and says the
rest as not explained. A page takes about four times as long to load
that way, the memory is larger by the check's own tables (somewhat over a
quarter kilobyte a block: 184 MB for a page of 660,000 blocks), a
snapshot of such a page takes seconds, and a collection of JavaScript's
heap is slower, so what a page leaves behind goes later than without the
check; nothing changes without the variable.

Giving back takes three heaps: libpas (its scavenger works by itself),
std's and mlxlibc's, which keep their empty slabs until they are told
(`std.heap.trim`, `malloc_trim`): after a release, when the pages' memory
changed by 16 MB, and three seconds after a page went, when JavaScript's
heap has been collected.

A page that went (another committed in its frame, or its tab closed) is
given back two seconds later, by `MlxMemory::pageGone`. Its document goes
when nothing holds it, and four things did, github's whole page for as
long as the program ran (5000 nodes, 20 MB of JavaScript's objects): a
pattern with named groups, which remembers the form of its results in one
page's world and outlives the page in the VM's caches (each is pointed at
a page that is there); a function waiting in the compilers' list; dead
objects not yet swept, since a collection beside the page does not come
to its end while the page rests (so the heap is collected and swept there
and then, 20 to 45 ms of the main thread for such a page); and the lists
of elements the document remembers for its scripts' selectors, which
WebKit forgets only when the tree changes or memory is short (the
documents in no frame forget them). With `MLX_TRACE_MEMORY` each document
is named with who holds it, so one that stays is seen.

`MLX_TRACE_MEMORY=SECONDS` prints what the memory is made of that often,
on standard error; `MLX_MEMORY_BRAKES=GENTLE,FIRM` sets the two limits in
MB.

**The main loop.** WebCore and the embedder run on the main thread's
`RunLoop` (RunLoopGeneric: a condition variable, a tree of timers;
port/wtf/RunLoopGenericMlx.cpp compiles WebKit's file with its tree's
`remove` leaving the removed task unlinked, M8's sixth part). The
port's I/O (the Wayland socket, network sockets, file watchers) is waited
for by one thread of the port's Mlx side on std.linux's epoll, timerfd
and eventfd, which hands each ready source to the main thread with
`RunLoop::main().dispatch()`. That is the pattern WebKit's own socket
code uses for generic loops (`RunLoop::setWakeUpCallback` with
`RunLoop::cycle()`, RemoteInspectorSocketEndpoint.cpp), turned around:
the generic loop stays WebKit's, unchanged. A main loop on epoll itself
(a `RunLoop` of our own with the generic loop's members) can replace it
if the extra hop shows in the frame times.

### ICU: mlx-unicode is WebKit's ICU

WTF, JavaScriptCore and WebCore call ICU's C API in hundreds of places
(`ubrk_*` for every line, word and grapheme break, `ucol_*`, `unorm2_*`,
`ubidi_*`, `ucnv_*` for TextCodecICU, `usearch_*`, `uidna_*`, the
`u_*` character properties, Intl's formatters). Wrapping them means
patching all of them; the API they call is already Mlx: mlx-unicode
(compiler/libc/icu) is ICU's C API implemented over std.unicode and
std.timezone, its Intl output identical to node's. So **mlx-unicode is
the port's ICU**, kept as it is: it is an export surface of std.unicode
in ICU's names, not an emulation of a C library underneath. What WebCore
asks of it beyond JavaScriptCore (`u_strToTitle`, the `uset_*` of
SmartReplace) is added there. It goes away with WebKit, when the
translator turns those calls into std.unicode calls in Lattice.

### Graphics: Skia on the CPU

WebCore paints through `GraphicsContext`, here `GraphicsContextSkia`
(platform/graphics/skia, compiled as WebKit has it), into Skia raster
surfaces. Without compositing (`webcore-dump --no-compositing`,
`voyager --no-compositing`, as the port was until M8) the embedder paints
the `LocalFrameView` whole into a surface made over the pixels of a
wl_shm buffer of our compositor's surface (std/src/wayland's client),
then damages and commits it.

### Compositing

Since M8 accelerated compositing is on (`MlxLayerTreeHost::configure`:
accelerated compositing, forced compositing mode, fixed position layers,
asynchronous frame and overflow scrolling, damage propagation), on the
GPU since its third part ("On the GPU" below), on any Vulkan device
(software ones too), where there is none by the card's compute kernels
("Compositing on the card without a graphics ring"), and on the CPU where
there is no card either, or when asked.

**The GPU given up, and tried again.** Our own driver for the RX 580 is new,
so with it the compositor first draws a picture of everything it draws with
and holds it against what it must be (`MlxGPUTrial.h`;
`MLX_COMPOSITOR_TRIAL=1` does so for every driver, `=0` for none). What
fails after that is one of three things:

- *One page's frame.* A GL error in it (our driver, or brixOS's kernel,
  refused a submit, or there was no memory left for a surface or a filter)
  is that page's alone: its compositor and its layers are begun anew on the
  card at once, since a `CoordinatedPlatformLayer` hands its state over once
  (`MlxLayerTreeHost::goOnAfterGPU`, `changeCompositor`). When it happens to
  the page again within a minute, that page goes on on the CPU and is tried
  on the card again after 30 s, then after twice as long each time, ten
  minutes at most; the other pages stay on the card.
- *The device.* Lost, or none that came up: the GPU is given up for all
  pages (`mlxGiveUpGPU`), which go on on the CPU, the last frame staying in
  the window until the CPU's first, and it is tried again with a new device
  after 10 s, twice as long after each loss that follows soon, ten minutes at
  most. ANGLE's display and its device end first, once nothing holds their
  textures (`tryGPUAgain`, `mlxEndANGLEDisplay`), and the next display has
  another key (`EGL_PLATFORM_ANGLE_DISPLAY_KEY_ANGLE`), as ANGLE answers with
  the same display for the same attributes. WebGL contexts of the old device
  are lost to their pages, as a browser's are.
- *The trial's picture is wrong.* The driver draws wrong, and would again:
  the GPU is given up for good.

Each change is one line on standard error and on brixOS in the kernel's log
as well (`mlxSayOfGPU`, `mlxweb_card_note`; that log is what is read of a
boot, and takes a few lines of a process):

```
compositor: pages are composed by the graphics card (Vulkan device AMD Radeon RX 580 (Polaris 10), our own driver); their tiles are painted by the processor and uploaded
webkit: the GPU is given up, pages are composed on the CPU: its device was lost; it is tried again in 10 s
compositor: out of memory (GL error 0x0505) in a frame of this page: it is begun anew on the graphics card
```

`voyager://about` and `voyager://version` say how pages are composed now and
where their tiles are painted, with the time until the card is tried again.
ANGLE's display is made without its clean-up thread (`asyncGarbageCleanup`),
which waits for a lock it holds itself when it is the first to see a loss,
and what it holds of a lost device's work is let go of before a context goes
(port/angle/lost_work.cpp says why). A frame presented directly copies only
what changed into the window's buffer when that holds the frame before.
tools/check_voyager_driver.sh runs all of it on Linux but the return after
a pause: the trial, the pages, a device lost at each of a row of submits,
and on the card's model submits refused and memory that is not there, once
and several times (projects/brix/vulkan/README.md, `library/host.mlx`).

**What stands on our own driver** (projects/brix/vulkan, "What is reported
is what is built"), seen on the host's model of the card, not on the card:
ANGLE makes an OpenGL ES 2.0 context on it, the trial picture is right, and
the compositor draws the pages of the paint check as through lavapipe (16
pages, no channel further apart than 1). The compositing check's 103 pages
are lavapipe's within 2 steps too (640x480); rotated-tiled-clamped has two
pictures, by when its far tiles arrive, on lavapipe as on ours. Voyager
scrolls a long page with the CPU compositor's pixels; at 3840x1080 a
scrolled frame is about 200 draws and two submits (the draw, the copy into
the window's pages), with nothing allocated or mapped. The device lost at
any submit ends in the CPU's picture.

- Tiles are painted on the CPU there: Ganesh asks for OpenGL ES 3
  (`contextIsES3`, PlatformDisplayMlx.cpp), for which ANGLE wants two more
  things of the driver before it says 3.0 and a context of 3.0 many more
  (projects/brix/vulkan/README.md, "What OpenGL ES 3.0 asks", each with an
  estimate).
- WebGL is not offered there: a page that asks is told there is none (one
  line in the log), as on the CPU's path before. The driver has one level,
  one layer and one sample an image and draws triangles alone, and ANGLE
  does not ask a driver for mipmaps, cube maps, points and lines, it takes
  them for given: a page would find black textures. `MLX_WEBGL=1` gives
  WebGL 1 as far as it goes, and tools/check_voyager_driver.sh draws the
  paint check's three WebGL 1 pages with it. Of the 62 pages of
  tests/layout/webgl.txt 53 are then lavapipe's picture; the others want
  points (2), mipmaps (2), WebGL 2 (3), or are the same drawing with the
  edges of one sample instead of four (2).

What WebKit has for compositing, and what the port takes:

- **The layers: WebKit's coordinated graphics, as they are.**
  `GraphicsLayerCoordinated`, `CoordinatedPlatformLayer` (a layer's state
  for the compositor, double-buffered under a lock),
  `CoordinatedBackingStoreProxy` (256-pixel tiles over the visible rect
  and a margin, painted when dirty or uncovered), the image backing
  stores, `TextureMapperAnimation` (animations of transform, opacity and
  filters played by the compositor) and `SkiaCompositingLayer` (2.54's
  compositor of a layer tree on a Skia canvas: transforms, opacity,
  clips, masks, preserve-3D's planes, and damage per frame) are compiled
  from upstream (lists/webcore-mlx-sources-apart.txt,
  `USE_COORDINATED_GRAPHICS`, `USE_TEXTURE_MAPPER` for TextureMapper's
  animation and geometry sources, `ENABLE_DAMAGE_TRACKING`). WPE and GTK
  use them in WebKit2's web process; a `GraphicsLayer` of the port's own
  would have repeated their tiling, their animations and their
  scrolling tree glue, and only coordinated graphics have
  `SkiaCompositingLayer`. On the GPU, TextureMapper (its GL painter,
  `BitmapTexture` and its pool, its shaders), `TextureMapperLayer`,
  texmap's `CoordinatedBackingStore` and `CoordinatedPlatformLayerBufferRGB`
  (CoordinatedPlatformLayerBufferRGBMlx.cpp: GLES 2's headers lack
  `GL_RGBA8`), PlatformDisplay and platform/graphics/egl's `GLContext`,
  `GLDisplay` and `GLFence` are compiled as they are, over ANGLE's GLES and
  EGL (libGLESv2.a carries ANGLE's libEGL entry points). PlatformDisplayMlx
  is ANGLE's surfaceless display on Vulkan, the one WebGL's contexts are
  made on (`mlxANGLEDisplay`), made the shared display only when a host
  composes on the GPU. `ProcessCapabilities::setCanUseAcceleratedBuffers(false)`:
  no canvas or image buffer is painted on the GPU; layers' tiles are
  (Ganesh over ANGLE, a GL context per painting thread: "The tiles'
  painting" below) unless `MLX_PAINTING=cpu`, and only then has the
  display a Skia context (`PlatformDisplay::skiaGLContext`, the port's):
  WebKit accelerates a canvas' buffers (`RenderingPurpose::Canvas`, a
  WebGL canvas drawn into a 2D one) whenever there is one.
- **The CPU's compositor's surfaces: raster.** `SkiaCompositingLayer`
  makes an intermediate surface for a filter, a backdrop filter, a
  translucent group or a blend mode whose children overlap, and a mask,
  as a Ganesh render target of the shared display's `GrDirectContext`:
  on the CPU's compositor there is none (`PlatformDisplay::sharedDisplay()`
  aborted; a blur, a drop shadow or a backdrop filter crashed Voyager on
  YouTube). SkiaCompositingLayerMlx.cpp compiles the upstream file
  (lists/webcore-mlx-skipped.txt) after a display of its own whose
  context is the CPU: `SkSurfaces::RenderTarget` of it is a raster
  surface, `SkImages::MakeWithFilter` Skia's raster filters, its flushes
  nothing. A filter's result is kept (`MlxFilterResults`: 48 MiB and 64
  results at most, let go when the page is hidden or at rest) and taken again while
  the filter with its scale, the sizes and every pixel of its source are
  the same, whatever else the frame's damage touches: a spinner in a
  dialog that blurs the whole page (1060x760) filters for 2 ms a frame
  instead of 280. What is under the backdrop is still painted, and the
  result composited, each frame the backdrop's area is damaged in: a
  backdrop that the canvas shows nothing of (out of its clip, as every
  other backdrop is while one backdrop's surface is painted, or out of the
  frame's damage) gets no surface, and nothing is painted for it. (Before,
  each backdrop on a page painted all those before it again, and those
  theirs: 36 frosted boxes on a page were one frame in nine seconds, and
  are 60 a second at 4 ms each.) Which of a layer's tiles a canvas shows is
  found by comparing rectangles in the layer's own coordinates
  (`MlxTilesInView` in `SkiaBackingStoreMlx.cpp`), the clip mapped there
  once for a layer instead of every tile mapped to the device. The surfaces' memory goes from one frame
  to the next (`MlxSurfaceMemory`: 4 blocks and 24 MiB at most, what
  nobody took for two seconds back to the heap): fetched new and cleared
  twice for every frame, it was a quarter to two fifths of what composing
  a page with a frosted bar cost. Checks: check_webkit_mlx_paint.sh's groups.html, blend.html
  and filters.html (blend.html is known to fail on the GPU's compositor:
  TextureMapper, WebKitGTK's too, does not blend a layer with what is
  under it).
- **The tiles' painting, the port's** (WebKit's files take GL for
  granted): `SkiaPaintingEngineMlx.cpp` records a layer's dirty region on
  the main thread (`GraphicsContextSkia` over an `SkPictureRecorder`) and
  plays the recording back into each dirty tile's raster buffer on the
  painting threads (below, "Painting's processors");
  `SkiaBackingStoreMlx.cpp` keeps the tiles on the compositor's
  side: a buffer that is a whole tile as it is, when its painting is
  complete, a smaller one's dirty rectangle copied into a raster
  `SkSurface` of the tile; and draws them (with the damage's culling) for
  `SkiaCompositingLayer`. More than half of a page's tiles are of one
  colour: those that are see-through all over are none, the others share
  one image. On the GPU's compositor
  the recordings are played back by Ganesh over ANGLE's GLES instead:
  the host gives its painting engine the proxy of the main thread's Skia
  context, and each recording (forced dark applied when it was recorded,
  images as they are) is played on a GPU painting thread
  (`WEBKIT_SKIA_GPU_PAINTING_THREADS`, 2 by default), each with its own
  GL context and GrDirectContext (PlatformDisplayMlx.cpp), into a
  texture of BitmapTexturePool's (CoordinatedAcceleratedTileBuffer),
  which the tile takes: no upload. ANGLE is built with its share context
  lock and context mutexes (angle.mlx: those contexts, the compositor's
  and WebGL's are current on several threads at once). With
  `MLX_PAINTING=cpu` the tiles are painted on the CPU as above and go to
  texmap's backing store, which uploads each into a texture
  (`BitmapTexture::updateContents`); an image a layer shows directly is
  uploaded once (CoordinatedPlatformLayerBufferNativeImageMlx.cpp). Ganesh
  is made on a context of OpenGL ES 3 alone, which our own driver for the
  RX 580 does not give (ES 2.0): there the tiles are the processor's.
  `MLX_PAINTING=gpu`, asked by name, makes Ganesh on whatever context came
  up: a trial for that driver, never the default before it was seen on the
  real card. On the card's model seven of the paint pages are the
  processor's pictures so (tools/check_voyager_driver.sh; gradient.html
  but for 55 pixels by 1), and bild.de and YouTube's home page were
  scrolled a minute each with nothing refused; scheme.html differs in 10
  pixels by more than 16, which was not looked into. What it costs is
  known on the model alone, where it is slower than the processor's tiles
  (bild.de scrolled 18.8 and 16.6 frames a second against 24 to 32,
  YouTube 14.9 and 14.3 against 15.4 to 19.5): Ganesh's flush for every
  tile is a submit of its own, 9 to 42 a frame against 1 to 2, each one
  the kernel's check of a stream, and 12 to 50 passes against 1 to 19.
  What is missing before it can be weighed on the card: one flush a
  frame's tiles instead of one a tile (SkiaPaintingEngineMlx.cpp's
  replay), the text's glyph atlas and the images' uploads counted apart
  (the copy packets stay at 1,000 to 3,000 a frame), and the test on the
  card. What
  kept Ganesh off was mlx-cc's (epochs 27 to 31: SkSL's module loader
  reading freed elements, GrSkSLFP built at address 0, a processor's
  flags never cleared, skvx::Vec<4,float>'s halves at one offset, which
  drew no anti-aliased path).
- **The host: `port/embed/MlxLayerTreeHost`**, what WebKit2's
  `LayerTreeHost`, `ThreadedCompositor` and `DrawingArea` are to WPE, in
  one process: the chrome client's `GraphicsLayerFactory`,
  `attachRootGraphicsLayer`, `triggerRenderingUpdate`,
  `displayRefreshMonitorFactory`, `createScrollingCoordinator` and
  `ensureScrollbarsController` go to it; it is the layers'
  `CoordinatedPlatformLayer::Client` and keeps the scene
  (`CoordinatedSceneState`'s committed layers). A rendering update
  (`Page::updateRendering`, the layers' flush, the scene committed) is on
  the main thread; the compositor (a `WorkQueue`, "MlxCompositor") paints
  the committed scene into the frame's pixels (`SkSurfaces::WrapPixels`)
  with `SkiaCompositingLayer::paint` and the frame's damage, and tells
  the embedder a frame is ready. A frame is painted with no lock held,
  into a buffer of the compositor's own, and handed over by exchanging
  that and the last frame's under `m_frameLock` (the rule, and what each
  thread may touch, stand beside it in the header); what the buffer it
  gets back lacks, the damage it has just painted, is copied when the
  next frame starts to draw, less what that paints itself. So taking a
  frame waits for a copy at most, not for the frame that paints: with a
  page of a large animated backdrop blur and a busy script, 0.3 ms
  instead of 728 (medians). Two modes: **Threaded** (Voyager) and
  **Synchronous** (webcore-dump: `composite()` flushes and paints on the
  calling thread, for tests; on the GPU on the compositor's thread,
  waited for, since the GL context is that thread's).
- **On the GPU** (ThreadedCompositor's TextureMapper path, WPE's): the
  compositor thread owns a GL context of ANGLE's display (surfaceless,
  sharing textures with the display's sharing context as every
  compositor's does: BitmapTexturePool's are the process's, outliving
  any page: WebKit's pool releases the textures unused for 3 seconds on
  the main thread's run loop, with the sharing context current, whichever
  host asked for them; Voyager's `VOYAGER_TRACE` counts the share group's
  textures, check_voyager.sh's 25 sees them come back after tabs close), the layers'
  targets are `TextureMapperLayer`s, and a frame (`paintFrameOnGPU`)
  applies the animations, collects the damage (the layers' damage in the
  view's coordinates, one `Damage` shared by all, as LayerTreeHost's),
  clears only what it covers to the page's white and has TextureMapper
  compose there, Y flipped, into a framebuffer of the view's size (a
  colour texture, depth and stencil for TextureMapper's clips and 3D).
  The damage's bounds are then read back into the raster frame, which
  goes to the wl_shm buffer as before: in the Threaded mode without
  waiting (GLES 3's pixel pack buffers, ANGLE's contexts being 3.1: the
  rectangle read into a buffer on the GPU's queue, a fence after it, at
  most three reads going), the frame composed without the frame's lock,
  and each read taken into the raster frame with its damage once its
  fence has signalled (at the next frame, or by a poll of the compositor
  thread every millisecond), a frame ready then; `MLX_COMPOSITOR_READ=sync`
  reads as webcore-dump's Synchronous mode does, `glReadPixels` waiting
  for the GPU. RGBA is swapped on the CPU, since ANGLE converts a BGRA
  read on the GPU (10 ms of a frame on lavapipe). On lavapipe the
  compositor thread's frame went from 5.4 to 2.5 ms (the animation page),
  12.1 to 4.7 ms (a page scrolled by whole views) and 6.0 to 2.2 ms
  (WebGL's), the read's part from 3.9, 8.4 and 4.6 ms to 0.8, 1.2 and
  0.6. On a GPU the frame is presented directly instead
  (port/angle/vulkan_present.cpp, `MlxLayerTreeHost::presentFrame`): the
  framebuffer's colour is a B8G8R8A8 VkImage of the port's on ANGLE's
  VkDevice (EGL_ANGLE_device_vulkan's handles), which ANGLE draws into as
  an EGLImage (EGL_ANGLE_vulkan_image); when the embedder takes the
  frame, the window's wl_shm buffer is imported into that device as host
  memory (VK_EXT_external_memory_host, which ANGLE enables for OpenCL
  only: the port's display asks for its feature `supportsExternalMemoryHost`
  through EGL_FEATURE_OVERRIDES_ENABLED_ANGLE, and is made without it
  where the driver has no such extension), and a copy on ANGLE's queue
  (under eglLockVulkanQueueANGLE, between glReleaseTexturesANGLE and
  glAcquireTexturesANGLE) writes the frame into it: no read back, no swap
  and no copy on the processor. Of a frame whose damage is known only what
  that buffer lacks is copied, each pixel once (`takenLacks`: a window
  whose shown buffer the compositor keeps until the next frame draws in two
  buffers in turn, and what went into the other one changed is missing in
  this one too; tools/check_voyager.sh's steps.html), at most 32 pieces of
  it, or their bounds where those are cheaper (`piecesToCopy`). Nobody waits
  for the card meanwhile: Voyager's window asks for the frame it is about
  to draw (`fetchFrame`; std.ui.host's `later` holds the window's draws and
  its buffers), the compositor's thread submits the copy between two frames
  (`startFetch`), a thread waits for its fence and wakes the window, whose
  draw then finds the frame in its buffer (`takeFetched`). The page's next
  update and the next frame go on beside it; the frame after that one waits
  until the copy is there, so that no more than two are at the card. A
  window that goes on shows the frame an update of the page's later, and
  a busy page's fewer of them (a fifth fewer on a news page scrolled), so
  where the card is quick (the last ones there within 8 ms, `quickCard`)
  the window's draw does wait for it, and the compositor's thread alone
  goes on. A frame of another size than the window's, the first in new
  buffers and one that the card refuses are waited for as they are taken
  (`presentFrame`), and with `MLX_COMPOSITOR_PRESENT=wait` all are.
  On a CPU's device (lavapipe, llvmpipe,
  SwiftShader) frames are read back by default, since there the copy is
  the processor's too and the take waits for the frame's drawing, which
  the asynchronous read leaves to the device's threads (on lavapipe the
  take of an animation frame 3.9 ms presented against 1.7 ms read back and
  copied, a whole view scrolled 3.7 against 1.9, WebGL's 4.8 against
  1.7). `MLX_COMPOSITOR_PRESENT=gpu` presents directly on any device
  (check_voyager.sh passes so on lavapipe), `=read` reads back on any;
  `MLX_TRACE_COMPOSITOR` says which, why, and each take's time. Forced dark: tiles and
  images were darkened when recorded; a layer's solid colour is given to
  its TextureMapperLayer darkened after each flush (`MlxDarkPage::solid`:
  CoordinatedPlatformLayer keeps the colour private, read through a
  pointer to the member taken in an explicit instantiation), the
  background cleared darkened. WebGL canvases are textures in the same
  share group ("WebGL"). The CPU's compositor stays: no Vulkan device
  (no display or no context), `MLX_COMPOSITING=cpu`, or an embedder's
  `MlxLayerTreeHost::setGPUCompositingAllowed(false)` (Voyager's
  `--no-gpu-compositing`). A software device (lavapipe, llvmpipe,
  SwiftShader) composes on the GPU too; the trace says it is one (ANGLE's
  EGL device's `VkPhysicalDevice`, EGL_ANGLE_device_vulkan, whose
  `VkPhysicalDeviceProperties::deviceType` is
  `VK_PHYSICAL_DEVICE_TYPE_CPU`; port/angle/vulkan_device_type.cpp). The
  checks (tools/check_webkit_mlx_*.sh, check_voyager.sh) run the default,
  and with `MLX_COMPOSITING=cpu` the CPU's compositor. On lavapipe, the
  GPU's compositor with its asynchronous reads: a frame of the animation
  page 1.7 ms (0.45 of it the read), of a page scrolled by whole views
  3.9 ms (0.8), of the WebGL page 1.5 ms (0.4), at the display's 60
  frames a second. WebGL uses ANGLE on whatever
  device there is either way. A WebGL context made current tells WebKit's
  GLContexts so (GLContextWrapper's current context dropped, as
  upstream's GraphicsContextGLTextureMapperANGLE is one): else Skia's or
  the compositor's context, current before, was taken for current still
  and their calls went to WebGL's. `MLX_TRACE_COMPOSITOR` names the renderer
  and the Vulkan device (or why the CPU's) and each frame's path; Voyager's `VOYAGER_TRACE`
  says where its tabs compose and why.
- **The frame clock: `MlxDisplayLink`**, a thread ticking at the
  display's rate (60 Hz; `MLX_REFRESH_RATE` 1 to 240), started only while
  someone wants frames: the compositor while animations run or a
  scroll animates, and the port's `DisplayRefreshMonitor`
  (`MlxDisplayRefreshMonitor`), which dispatches `displayDidRefresh` to
  the main thread, so `requestAnimationFrame` and the rendering updates
  follow the compositor's frames, not timers. A tick is for whoever wants
  one when it comes, and the first after a rest comes at once; an update's
  frame is composed when its last tile is painted
  (`MlxLayerTreeHost::didPaintTile`), not on the tick after: a page
  repainting from script has the display's rate, 60 frames a second where
  it had 20 (the update, its frame and the next update each waited a tick).
- **The frame chain: one update ahead.** The page makes its next update
  while the compositor still paints and shows the last one. The compositor
  tells the main thread when it has *taken* an update (the layers' state
  and tiles, `flushCompositingState`, the first step of its frame:
  `MlxLayerTreeHost::didTakeRenderingUpdate`), not when the frame is
  painted, and from then on the next update may run; where WebKitGTK's
  `LayerTreeHost::didComposite` is told after the frame's painting and
  before its swap, this is one step earlier, and safe for the same reason:
  what the compositor paints from then on is its own
  (`CoordinatedSceneState`'s committed layers, read by its thread alone;
  pending state is the main thread's, under the layers' locks). One ahead
  at most: the update after the next waits (`m_isWaitingForRenderer`)
  until the compositor has taken the next, so no queue grows; an update
  that is ready while a frame paints has its frame begun as that one ends
  (`beginNextUpdatesFrameLocked`), not after a turn of the queue.
  `Page::didCompleteRenderingUpdateDisplay` keeps its meaning: called when
  the update's frame is painted and handed over
  (`didCompositeRenderingUpdate`). The clock: an update that became due
  while the one before was not yet taken runs at once when it is, not at
  the next tick; a tick that finds the main thread busy with the last
  refresh is kept, not dropped
  (`MlxDisplayRefreshMonitor::displayLinkFired`, `refreshLate`: if a
  refresh is asked for when the one before is done, before the tick or, as
  most pages do, at the end of a long callback, it runs once, however many
  ticks passed, as the main thread's next task: the window's turn is
  between the two, so input is heard and the frame just made is shown), so
  `requestAnimationFrame` keeps the display's rhythm: one callback a
  refresh, no more than one a tick over time. On a display faster than 60
  a second only the ticks the page's updates come with are passed on,
  every other one at 120 (`relevantForUpdateFrequency`): any other would
  use up the page's request, or the count of ticks nobody asked for after
  which the clock stops, without an update of it, and the page would stand
  still for good. Voyager's window takes each frame on
  its own thread ("Voyager's threads" below): the engine's frames thread
  copies the compositor's newest frame into the window's buffer when the
  window draws, and WebCore's loop neither hands a frame over nor waits
  for the window to have drawn (until the window had its thread the loop
  waited for the window's draw before its next turn, `showFrameFirst`,
  so that the next update's frame did not replace this one unseen; now a
  frame the window has not taken when the next is ready is replaced, as
  on any display slower than its frames). Where the card copies the frame
  for the window (`fetchFrame`, above), the frames thread asks for the
  copy, waits for it there (the frame-ready callback wakes it) and then
  takes the frame, which is no second presenting of it
  (`startFetch`; the time line's "window takes the frame (fetched...)"):
  the window waits for that thread alone, and no loop stands still.
  Resize, a
  hidden page, a compositor changed (CPU and card), forced dark mode,
  video, WebGL and canvas layers go through the same take as before: their
  state is committed with the update's. Two things that were rare with one
  step after the other are the chain's to keep apart. A frame for a
  video's picture alone, between an update and its frame (its tiles still
  painted) or in the middle of one, takes the layers' damage with it, and
  the update's frame would show nothing of what changed: the damage is
  kept and is the update's frame's again (`oweDamage`, `payDamageOwed`;
  tests/beside.html). And a WebGL canvas on the GPU's compositor has three
  textures: the one drawn into, the one handed over with the last update,
  and the one before, which the compositor may still be painting its frame
  with (`GraphicsContextGLMlx::swapCompositorTexture`; with two, what a
  timer or a message drew after the update was seen in that frame, half
  done; tests/webgllate.html). `MLX_FRAME_CHAIN=serial` is the order
  before (an update only after the frame of the one before; a late update
  at the next tick; a tick that finds the main thread busy dropped), to
  compare with. `MLX_TRACE_COMPOSITOR=2` writes the chain's time line, a
  line `chain MS WHO WHAT` (the monotonic clock's milliseconds; link,
  main, paint, compositor, window) for each step: tick, update due, begun,
  scripts done, ended, tiles painted, frame begun, state taken, frame
  handed over, the window's take, wheel events and the scrolling thread's
  frames; `tools/voyager_chain.py LOG [--from MS] [--frames N] [--rows]`
  makes the table of it (each update's wait, script, recording, tiles,
  queue, take, paint and window times, its period, how long both threads
  work, at once and neither, and what updates waited for). Measured on
  recordings of two large sites scrolled by script (3620x1000, a shared
  machine with 4 processors, the engine before the chain and this one in
  turns, two runs each): animation frames a second from 18 and 16 to 26
  and 30 on the one, from 29 and 31 to 46 and 49 on the other on the CPU's
  compositor (the window showed 122 and 106 pictures in 6.4 seconds, now
  182 and 217; 175 and 185, now 294 and 313); from 21 and 19 to 36 and 37,
  and from 36 and 38 to 52 and 46 on the card's path (a model of it: not
  the card). Before, the main thread waited for the compositor 40 % of the
  time and both never worked at once. A wheel's steps no longer take the
  main thread's turn ("Scrolling without the page", below).
- **Painting's processors** (`MlxPaintWorkers.h`): one set of threads
  paints the layers' tiles and the parts of large areas (the pipeline's
  rows, shared by whoever paints: the compositor's frame, a tile). A thread
  that paints a tile or a part paints it alone, so the two never multiply.
  As many as the machine has processors (1 to 16;
  `WEBKIT_SKIA_CPU_PAINTING_THREADS` sets it) while somebody waits for the
  page, half of them otherwise. Somebody waits (`mlxPaintSoon`) for a new
  page's first three seconds, while its main resource loads and two
  seconds after, for a second after a key, the pointer, a wheel event, a
  load begun, a new size or the tab shown, and half a second after each
  step of a scroll.
- **The pace of frames nobody waits for** (`MlxPace`): the processor time
  of the rendering updates (main thread), of the painting threads and of
  the compositor's frames is taken from an account that fills by one and a
  half processors' time (`MLX_PAINT_PROCESSORS` sets it; 0: no pace). The
  time is each thread's own as the system counts it, asked through the
  port's Mlx side (`mlxweb_thread_time`, port/mlx/thread.mlx: on brixOS the
  native `thread_get`; the C library's clock of a thread is answered there
  with the time that passed, waits and all). While
  it is overdrawn the next rendering update waits
  (`MlxLayerTreeHost::updateWaitsForPace`: asked for again by a timer, a
  quarter of a second at most) and so does a frame that only an animation
  of the compositor's wants (`animationWaitsLocked`): an animation that
  costs more than its share runs slower, not on more processors. Never
  while somebody waits. An animation out of sight rests: after 30 frames
  in a row that changed no pixel the compositor looks at it four times a
  second, and a second and a half after the last frame that changed one the
  page's rendering updates come ten times a second, both until a frame
  shows something again or somebody waits. (A frame changed a pixel when
  its damage is not empty.) `MLX_TRACE_COMPOSITOR` says each update's
  wait. check_voyager.sh's scenario 23 has both: repaint.html, a box moved
  by script, at the display's rate, and unseen.html, whose box is moved far
  below the view, at rest until a click.
- **Scrolling off the main thread**: `ThreadedScrollingCoordinator` with
  `ScrollingTreeCoordinated` (WebKit's, `ENABLE_ASYNC_SCROLLING`,
  `ENABLE_SCROLLING_THREAD`, `ENABLE_WHEEL_EVENT_REGIONS`,
  `ENABLE_KINETIC_SCROLLING`): the frame and `overflow: scroll` boxes are
  scrolling nodes; `MlxLayerTreeHost::wheelFromAnyThread` does what
  WebKit2's `EventDispatcher` does (the scrolling tree asked on the
  scrolling thread whether it takes the event, the main thread's
  handlers only when a wheel event region or a non-fast-scrollable area
  needs them), and the scrolling tree moves the layers'
  positions in the compositor's scene, with fixed and sticky nodes kept
  in place, without a rendering update: no tile is painted for a scroll
  unless new tiles come into view. The page has its scrolling coordinator
  only with `Settings::scrollingCoordinatorEnabled` (WebKit2's WebPage sets
  it; `MlxLayerTreeHost::configure` does, `MLX_SCROLLING=main` leaves it
  off: no scrolling tree, every step of a wheel a scroll, its events and a
  rendering update on the main thread, as it was before, to compare with).
  **Scrolling without the page.** What a wheel moves is shown without the
  main thread, on both compositors:
  - `MlxLayerTreeHost::wheelFromAnyThread` takes a wheel's step on any
    thread (a window on a thread of its own calls it; `handleWheelEvent`,
    the main thread's, makes the tree and calls it). It never waits for the
    main thread and never makes the tree; a page without one (the old way,
    or not yet attached) gets the step on its main thread. Whose the step
    is, a listener's or the scrolling thread's, that thread asks the tree
    (`wheelOnThread`), with the tree's lock held: a new page's tree is the
    old one with another root, put in first and filled afterwards. (WebKit2
    asks without the lock on its event dispatcher's thread; a wheel over a
    page that was just left crashed there.)
  - The scrolling thread moves the layers at once
    (`didScrollOnThread`: `ThreadedScrollingTree::applyLayerPositions`, and
    a frame of the compositor begun at once, at most one in three quarters
    of a tick, unless a rendering update began in the last 8 ms, whose
    frame has the scroll in it). WebKit's tree would wait for its display
    link and for the main thread's rendering update; the port's link ticks
    the tree with the tree's own display number (with another the tree
    drops the tick: so it was before, and a page whose main thread did not
    answer moved its layers and showed nothing), says
    `didScheduleRenderingUpdate` after a scroll (without it the tree
    never leaves its wait for the main thread) and runs while the tree
    moved.
  - A wheel over a page whose listener may prevent the scrolling (not
    passive: the scrolling tree answers "synchronous") asks the page with
    its first step, as WebKit does; the steps that follow within a quarter
    of a second are one sequence with it. The page has 400 ms to answer
    (`wheelAnswerDue`, Firefox's time; 50 ms where it has not come to the
    question before; `wheelAskedOfPage`, `wheelDeadline`): with 50 ms for
    all, a page that computed for a tenth of a second at the wrong moment
    was scrolled under the map that it zooms. No end where the page's last
    answer was that the sequence is its own: it is waited for as before
    (`m_wheelWasThePages`). Steps that come meanwhile wait in order; if it let the step pass, or did not
    answer in time, they move the layers on the scrolling thread and reach
    the listeners afterwards, no longer to be prevented (an answer that
    comes late is not heard: Chromium's rule for a wheel's sequence;
    WebKit's own wait has no end, and a page whose script hangs would
    never scroll). A page that prevented the first step in time hears
    every step first. One question is open at a time. The tree's
    "synchronous" is also its answer for what only the main thread can
    scroll (a list box: `ENABLE_WHEEL_EVENT_REGIONS` is on, the
    non-fast-scrollable region comes first): when the main thread answers
    it looks what is under the wheel (`onlyMainThreadScrollsAt`), and such
    a sequence stays the main thread's. (A page that does not answer is
    not asked that either: the wheel scrolls the page around the list.)
  - A page with content that only the main thread scrolls right (a fixed
    background: `ThreadedScrollingTree::canUpdateLayersOnScrollingThread`
    is false) moves its layers with the main thread's updates, as in
    WebKit. If the main thread is silent (asked with the first such step,
    no answer a tenth of a second later: `mainIsSilent`), the layers move
    without it: the fixed part moves with the page until the main thread
    paints again. With `MLX_TRACE_COMPOSITOR` the compositor says once
    that the page is such a one.
  - Frames are taken from any thread: `takeFrameFromAnyThread` (it starts
    and waits for the read from the card itself, up to a second, where
    the compositor presents directly), `hasNewFrame`,
    `setFrameReadyCallback` (changed under a lock: after it returns the
    callback before is not running and never called again). `takeFrame`,
    `fetchFrame`, `fetching` and `takeFrameFromAnyThread` exclude each
    other and a change of the compositor (`m_takeLock`, before
    `m_stateLock` and `m_frameLock`; the compositor's thread never takes
    it). Where no tile is painted yet the frame has the ground
    (`setGround`): tiles are not painted ahead of a scroll by anyone but
    the main thread, so a long scroll over a silent page runs into the
    ground (measured below).
  - The main thread hears of it afterwards: the tree's own
    `scrollingTreeNodeDidScroll` (scroll events, `scrollY`), the wheel
    events not to be prevented; `takeOverScrolls` (main thread) fetches
    the tree's positions at once, for a caller that needs them before
    WebCore's next update.
  - Steps that wait for the main thread wait there as one task
    (`wheelToMainThread`), and two that say the same (`joinedWheel`: the
    same place, direction, keys and kind) are one event with the sum of
    both, as WebKit2 and Chromium join them. A listener of 60 ms under a
    wheel of 120 steps heard 120 events and was seven seconds behind; now
    26, their sum the same. A page that never answers keeps no queue: 8000
    steps over one leave the process as large as it was.
  - A page, a frame or a box that becomes shorter while the scrolling
    thread scrolls on by the size that it knew is brought back to its new
    end with the commit that says so
    (`MlxScrollingCoordinator::commitTreeStateIfNeeded`): the tree takes a
    new size without a look at where it stands, and the main thread, which
    was within the new size when it laid the page out, does not look
    again. Such a page stood beyond its end, bare, what is fixed in it out
    of the window, until the wheel was turned back (YouTube's list, which
    takes the mark of its loading away: its head stood 152 pixels too low).
    What the scrolling thread applies in the moment between is not handed
    over (`requestComposition`). tools/check_voyager_window.sh plays it
    (part 10).
  - A smooth scroll that the scrolling thread runs for a script or a key
    (`scrollTo` with `behavior: "smooth"`, Page Down) wakes the frame clock
    when it begins (`scrollAnimationBegins`: the tree says so through
    `hasNodeWithAnimatedScrollChanged`); the clock sleeps again about a
    second after its end.
  - A change of the compositor (`changeCompositor`: the graphics card lost
    or back) makes the layers anew, and with them the tree's nodes. What
    the scrolling thread scrolled is taken over first; steps that come
    meanwhile wait for the main thread (`m_treeChanges`), a question to the
    page keeps its time open; and each scrolled frame's new layers are told
    where they are (`reconcileScrollingState`), which upstream leaves to
    the next scroll: until that the page was white, its tiles painted for
    its top. A smooth scroll under way ends there. A tile on its way to the
    card when that is lost stays empty (`canPaintOnGPU`,
    SkiaPaintingEngineMlx.cpp). tools/check_voyager_driver.sh plays it.
  - What it costs: a page with a wheel listener has the areas of its
    listeners worked out anew (`RenderLayerCompositor::updateEventRegions`,
    a paint of the layer without pixels) after each layout of theirs, on the
    main thread. On a page that lays out while it rests (bild.de's teaser,
    12 times a second) that is a fifth of the main thread's work: 21 to 25 %
    of a processor at rest there, 14 to 17 % before the scrolling had its
    thread; nothing on a page without such listeners.
  - What it does not do: after a page prevented a sequence's first step, no
    time is set for its answers to the others of that sequence; a wheel
    that turns on without a pause over a page's change to another keeps the
    first page's answer for the second. With `MLX_SCROLLING=main` the
    page's own scrollbars are not drawn (a box's are).
  `MLX_TEST_WHEEL=AFTER,STEPS,EVERY,DELTA[,X,Y[,TAKE[,BARE]]]` is a
  stand-in for a window on its own thread: a thread of the port that turns
  the wheel through `wheelFromAnyThread` and, with TAKE 1, takes every
  frame through `takeFrameFromAnyThread`, counting how much of each is
  bare (the ground's colour or BARE's); it writes "test wheel: ..." with
  the counts (`wheelCounts`). `MLX_TEST_WHEEL_SHOT=FILE` keeps its last
  frame, `MLX_TEST_WHEEL_COLUMN=FILE` one column of each. A frame's damage
  is told to one taker, once: what the stand-in takes the window does not
  hear of, so it is given the last frame whole when the wheel has ended
  (before, a window was left white by a test's wheel); two that take
  frames of one compositor for good need each their own account of it.
  check_voyager.sh's part 22b plays it over
  tests/threadscroll.html. Measured there (1220x860, 200 steps of 30
  pixels every 16 ms, a shared machine, the CPU's compositor; in
  brackets the card's path over the host's model of the card, whose
  pictures are not drawn): a page whose script never returns, before: no
  frame; now 200 frames composed and 199 taken in 3.3 s, 60 a second (200
  and 199), no update of the main thread, a take 0.42 ms (1.14 ms); a page
  whose scripts take 300 of every 350 ms, before about 10 a second: 217
  composed, 208 taken, 63 a second (217, 205), nothing bare; the silent
  page's frames were bare by 65 % on average, all of the last one (6000
  pixels scrolled over tiles painted for the first screens). From a step
  handled to its frame handed over: 1.4 ms (the silent page) and 2.5 ms
  (the busy one) at the median, 3.9 and 17.6 ms at most; to its take 1.6
  and 3.6 ms (the chain's time line; a window's commit is not in it).
  A fixed background on a silent page: no frame before, 113 of 120 now.
  Two things its line does not say: "bare" is the share of pixels in the
  ground's colour, white, so of a page that is white itself it says nothing
  (bild.de at rest and fully painted: 80 %; YouTube's results: 87 %; give
  BARE a colour that the page has nowhere else), and "taken" counts the
  stand-in's frames only: Voyager's window takes the others of the same
  compositor at the same time (of 159 composed on bild.de the stand-in took
  97 and the window 61). A real wheel says how a page scrolls:
  projects/voyager/README.md, "Pictures" (`roll`, tools/scroll_seen.py).
  Keys and a scrollbar's drag go
  through the main thread (EventHandler, the scroll animators), which
  hands the new position to the scrolling tree: the layers move, and
  only what comes into view is painted.
  Scrollbars are layers: `MlxScrollbarsController` (WebKit2's
  `ScrollbarsControllerCoordinated`, on `ScrollbarsController`: the
  generic controller's `create` would be a second definition) and
  `ScrollerCoordinatedMlx.cpp` (WebKit's ScrollerCoordinated.cpp draws
  with GL textures; the port's draws the Adwaita overlay scrollbar into a
  raster image, the layer's contents, which the GPU's compositor uploads
  once: `CoordinatedPlatformLayerBufferNativeImage`).
- **Damage**: each frame's damage (`SkiaCompositingLayer`'s, the layers'
  changed and moved rectangles) goes with the frame
  (`MlxLayerTreeHost::takeFrame`: up to 32 rectangles, else the whole
  view), and Voyager passes it on: std.ui's panel damages only those
  rectangles of the wl_shm buffer (`ui.host.damage`, at most 16, else the
  whole), so a blinking caret or an animated box uploads only itself.

Skia's portable paths (projects/webkit/skia.mlx) are slow under mlx-cc
where they go a pixel at a time through SkVx's arrays or the raster
pipeline. mlx-cc has no vector registers; Mlx has them in @asm. So the
loops over pixels are the port's own in Mlx, a library beside
libmlxwebport.so (`libmlxpixels.so`, port/mlx/pixels.mlx, its header
`port/MlxWebPixels.h`): whole rows a call, each loop with AVX2 where the
processor has it (asked once, as std.crypto asks), with SSE2, and in
plain Mlx; all three give the same bits
(tests/938_webport_pixels_runtime.mlx). On them stand SkOpts's glyph
masks and row blends (SkiaRoutinesMlx.cpp, with fills of whole words),
the blur of Skia's image filters (SkiaBlurMlx.cpp: its three boxes and
small Gaussians, 16 columns at a time, a row or strip equal to the last
one copied), both with Skia's results bit for bit, and the raster
pipeline. The blur has no pointer to set: skia.mlx compiles
Skia's SkBlurEngine.cpp with its engine under another name, and the port
defines `SkBlurEngine::GetRasterBlurEngine()`. The raster pipeline runs in
the port's stages (SkiaPipelineMlx.cpp, in both of `SkOpts`'s tables: up
to 256 pixels a stage, colours of 16 bits a channel) where the port has
each stage of a pipeline: pictures at whole pixels, moved, scaled or
turned, clamped, repeated or mirrored; gradients along a line, around a
middle and by the angle; tints; coverage, clips and masks; and the blends
of Porter and Duff with multiply, screen, darken, lighten, difference,
exclusion and plus. What a batch has as one colour, one factor or a
straight line of coordinates stays that until a stage needs it for each
pixel, and rows that a gradient makes alike are painted once and copied.
Any other stage (cubic and mipmapped sampling, pictures transparent
beside themselves, colour matrices, the blends that divide or need the
hue, floats loaded or stored) leaves the whole pipeline to
Skia's floats, whose least and greatest of two are the port's inline
ones (MlxSkiaFloats.h, included first by skia.mlx); so do numbers the
stages cannot hold: a gradient's colours out of 0 to 1, coordinates beyond
the floats' range, repeated pictures turned or at less than half their
size, and sums of pixels that are not premultiplied. The
colours one pipeline stores are the floats' or 1 of 255 beside, in 8 of
1000 at most of the pixels the test compares (those a pipeline leaves
alone among them). Several, for a layer or an image filter, add up, and a
blend such as the hue shows more of a small difference (124 of 255 once in
random drawings).
tests/skia/check.sh compares all of them with Skia's (`--times`: their
CPU time a pixel). `MLX_TRACE_PIPELINES=SECONDS` prints what a page's
pipelines cost, by their stages, and how many of their pixels were
Skia's. With AVX2 a gradient's pixel laid over another costs 2 ns, one of
a scaled picture 2 to 2.5, of one moved by whole pixels 0.6, of a glyph 1,
and a blur 9 to 15 for both ways. An area
of more than 192 K pixels is painted in parts, rows together, by the
thread whose it is and the painting threads that are free
(MlxPaintWorkers.cpp; `setMlxSkiaWorkSharer`): the pixels are the same,
whoever paints them.
The compositor
paints through `MlxCompositingCanvas`, which draws a damaged part of a
tile at whole pixels as the whole tile under a clip (a sprite: rows
copied or blended) rather than as an image shader, and which leaves out
of the frame's first fill, the page's white, what the opaque tiles that
follow it cover: the rest is filled before anything else is drawn.
A layer's tiles, a set of images, are drawn by the painting's threads
that are free, a tile each on a canvas of its own over the frame's pixels,
when no two of them touch the same pixel (moved and scaled only, under a
clip of one rectangle, half a million pixels or more): a large layer that
moves was all of it drawn on the compositor's thread, a tile after the
other, each too small to be shared out before another processor wakes up.
`MLX_TRACE_COMPOSITOR`
prints each frame's times (the flush, the wait for the frame's pixels,
the paint, the wait for the update's tiles) and its damage's bounds,
`MLX_TRACE_LAYER_PAINTS` each recording of a layer.
The same times as sums of the process, for a reader that takes two
readings and subtracts: `MlxLayerTreeHost::gpuFigures()` (frames with
their flush, tiles' wait, wait and composing; the page's updates on the
main thread; frames taken, with the time from the window's asking until
they were there, the time ANGLE's work was given to the card and the
card's over the frame and its copy into the window; and what our Vulkan
driver counted, `mlxVulkanFigures` of libmlxvulkan). Voyager keeps the last
spans in which a page moved for `voyager://gpu` and says each as a line
(projects/voyager/README.md). With `MLX_TRACE_COMPOSITOR` the port also
says once which of ANGLE's features are on (`ANGLE: N of M features on:
...`) and what the environment asked of them
(`ANGLE_FEATURE_OVERRIDES_ENABLED`, `_DISABLED`, which ANGLE reads after
the port's own list and which win): a container that sets
`allocateNonZeroMemory` there, as the one this port is measured in does,
makes ANGLE clear every new image by a submit of its own and fill every
new buffer on the processor, the staging buffer of a tile's upload among
them (measured on the model of the card while YouTube's results scroll:
4 of 5.8 submits a frame in the mean, up to 56 in a frame, and 9 % of the
compositor thread's samples); measurements of the card's path unset it.

Voyager presents frames as they come: the compositor wakes the window's
loop through a pipe (`RunLoop::setWakeUpCallback`, `ui.host.watchDescriptor`),
and the window copies the frame and commits it. `VOYAGER_TRACE=1` prints
`voyager: compositor paints N frames M slowest paint A wait B flush C
tiles D ms damage WxH P pixels fps F`: N the layers' recordings on the
main thread, M the frames composited (on the GPU ` textures T` follows);
then, of the frames of the last second, the largest times (the painting;
the wait for the frame's pixels; the layers' changes taken; the update's
wait for its tiles) and the damage of the one that painted most, its
bounds and pixels; F the frames a second. F is a rate only when each
frame was wanted by the time the one before was done, or on the display's
next ticks. Otherwise nothing changed in between, and the line ends `idle
between, in the last second K` with their number: a blinking caret makes
two frames of 0.2 ms, which says nothing of the speed
(`MlxLayerTreeHost::lastSecond`). tools/check_voyager.sh scrolls a long
page (frames composited, no recording) and runs a CSS animation (no
recording, the compositor at the display's rate, `requestAnimationFrame`
at it too).

webcore-dump composites too, synchronously (`--no-compositing`: the view
painted whole, as before M8): `--png` is the composited frame, `--layers`
prints the layer tree after the render tree
(`RenderLayerCompositor::layerTreeAsText`), and with `--test` a page has
`internals.layerTreeAsText(document, flags)` and its `LAYER_TREE_*`
flags (a shim of the test runner's: WebCore's testing library, with the
rest of `internals`, is not built). tools/check_webkit_mlx_paint.sh paints
composited pages (transforms and opacity on their own layers, fixed
positions over a scrolled page, an `overflow: scroll` box scrolled,
perspective without 3D) against references, and
tools/check_webkit_mlx_compositing.sh compares WebKit's compositing/
tests' layer trees (tests/layout/compositing.txt).

Encoding images (`toDataURL`, `toBlob`): `ImageUtilitiesSkia.cpp` is not
compiled (it calls Skia's encoders, which call libpng, libjpeg and libwebp,
and includes GLContext.h); `ImageUtilitiesMlx.cpp` defines
`platformEncodeData` over std.png, std.jpeg and std.webp (a stub until
M4). Skia is to be built for the port without its codecs and encoders
(lists/skia-mlx.txt, M4), so that Skia needs no image library at all; M2
links webkit-skia's libSkia.a as it is, whose codecs the port's sources
do not reach.

### Compositing on the card without a graphics ring

A card whose graphics ring is not given to programs, or whose graphics were
given up, still has its compute rings: the desktop's programs draw their
windows on them every day (std.gpu, projects/desktop/shared). A page's
frames are composed there too, the second choice:

1. ANGLE on a Vulkan device with graphics ("Compositing");
2. the card canvas: `port/embed/MlxCardCanvas.cpp`, and in
   libmlxwebport.so `port/mlx/card` (its C ABI: `port/MlxWebCard.h`);
3. the CPU.

`MLX_COMPOSITING=gpu|card|cpu`, Voyager's `--compositing=gpu|card|cpu`, asks
for one of them. By itself the canvas takes only a card (not a driver of the
processor's, lavapipe: the kernels on it are slower than Skia; asked for, it
takes that too, which is how it is tested). On brixOS its device is our own
driver, offered inside libmlxwebport.so (`card/offer.brixos.mlx`), and
desktop.conf's `canvas = cpu` keeps it off with the programs' windows.

**How a frame comes to be.** `SkiaCompositingLayer` paints the layers as for
the CPU, onto a canvas that draws nothing (`MlxCardRecorder`): it writes
down what the card can do and, beside it, a picture of all of it. The
painter (`card/painter.mlx`) keeps every tile in the card's memory under its
image's id; a tile painted again in part uploads those rows only. A frame is
one submit of three kernels (`card/kernels.mlx`, whole numbers only):

- the *sprite*: a rectangle of whole pixels, copied, laid over, faded, or
  one colour, by the products and shifts of Skia's own blitters, so equal to
  the CPU's to the bit;
- the *quad*: an image scaled, turned or sheared, sampled between four
  pixels, with a colour matrix, the coverage of its edges and a mask (a
  rounded or turned clip, its coverage drawn by Skia);
- the *blur*: three boxes in each direction (not used by the pages yet: see
  below).

**Its memory** is taken in blocks of 64 MB and held to what the pages need:
two blocks are taken without a thought; beyond that a new one only when
nothing that eight frames have not named could give its place (a picture of
4 MB or more: two frames). A block with nothing in it goes back to the
kernel after 60 frames. A window that closes, or takes another size, takes
its frames along; the tiles go after 240 frames that did not name them. (Of
frames, not of time: when tabs were closed and the page shown stands still,
theirs stay until it moves again. A page that paints small layers again with
each scrolled frame levels off after as many, one of 960x640 at 67 MB.
check_voyager.sh's 25 sees the memory come back.)

What lies wholly under later opaque tiles is not painted. Only the damage
is, and the card writes it into the host's frame itself, whose pages it
imports (`MlxFramePixels`): the painting thread copies no pixels, and waits
asleep. The main thread never waits for the card: its take of a frame copies
into the window's buffer what that one of the two buffers lacks of the page
(`MlxLayerTreeHost::takeFrame`; the panel leaves the page's part alone,
`std.ui.host.keepsPart`).

**What it does not know** goes to the CPU, the whole frame, from the picture
written down; the reasons are counted, the first, tenth, hundredth... said:
`compositing on the processor for 10 frames so far: the card canvas does not
know a perspective`, the only one that the pages below show. So does a frame
that the card has no room for: a picture larger than 64 MB or 16384 pixels a
side, more pictures at once than its blocks hold, more clips than the frame's
data. That is no fault of the card: the next frame is its again. A pattern
that repeats and lies between pixels is the CPU's too (drawn as pictures
side by side it showed its seams). Filters, a
backdrop's blur, masks and groups under an opacity are painted by Skia into
surfaces as before; those go up as images and are composed on the card.

**What keeps it honest.** The painter draws a test picture before anything
else and compares it word by word. The first two frames of each size, and
the first with each new kind of drawing, are painted by the CPU as well,
shown as the CPU made them, and compared: sprites must be equal, faded ones
within 1, sampled pixels within 3, edges within 12, turned edges within 28
(the kernel takes a pixel's distance from the edge for its coverage, Skia
the area inside), and what lies over one another within the sum of its own,
40 at most. Of a turned edge a sixteenth of the pixels may be further off:
its corners, and those of a hard edge that are on its other side (Skia cuts
an edge's corners to 64ths of a pixel).
A difference, an error of the device or a frame that does not end turns the
canvas off for the process with one line, `compositing on the processor from
here on: the card canvas is off: ...`, and that frame is the CPU's: no frame
is lost. `MLX_CARD_CHECK=0` leaves the comparison out (for the check, which
wants to see the card's pixels), `MLX_CARD_CHECK=all` makes it with every
frame; `MLX_TRACE_COMPOSITOR=1` says each frame's sprites, quads, uploads,
submits, dispatches, groups and times, and the card's memory: what pictures
hold of what is taken.

**Measured** in Voyager at 3840x1080 (the page 3620x1040), on lavapipe,
times of the processor on the painting thread for one frame (two runs each
of the first, on a busy machine):

| | the CPU's compositor | the card canvas |
| --- | --- | --- |
| a long page scrolled | 7.2 and 8.7 ms | 2.9 and 4.0 ms |
| three layers of 600x400 moved, turned, faded | 15.3 ms | 1.6 ms |
| the long page scrolled under a bar with a blurred backdrop | 17.8 ms | 14.8 ms |

Such a scrolled frame is 78 tiles: 1 submit, 79 dispatches, 118,170 groups
of 64 pixels (half of them the copy into the host's pages), and 0 to 7,240
KB uploaded (3,620 for each row of tiles that is new; 18,185 for the first
frame).
The animated one uploads nothing. How long the RX 580 takes for it is not
known here; lavapipe's time (100 to 300 ms) says nothing of it.

**Checked** by tools/check_webkit_mlx_card.sh (every page of the paint check,
of tests/card and of the compositing check, against the CPU's pictures; with
`--card host` through our own driver on the model of the card, and devices
lost), by hand in Voyager's window (its pictures while the long page and the
one with the blurred bar scroll, file for file the CPU's, on lavapipe, and
the long page's through our driver on the model), and tests/890, 891 and 892
(the kernels, the painter and its memory alone).
tools/check_webkit_mlx_canvas.sh asks what a page does not (webcore-canvas,
projects/webkit/tests/card/canvas.cpp: the canvas between the browser's calls
and Skia, without a page): frames refused in the middle, pictures too large,
two windows, tabs opened and closed, sizes changed, turned tiles that must
meet, thousands of frames drawn at chance, and with `--card host` the card
lost at each of the first twelve submits.

Open: a blur of the card's (the kernel is there; Skia's intermediate
surfaces would have to become surfaces of the card), perspective, and the
window's own pages as the target.

### WebGL

Since M8 WebGL 1 and 2 are on (`ENABLE_WEBGL`, `USE_ANGLE`; the
`WebGLEnabled` setting on in the port's MlxSettings.yaml), on ANGLE,
WebKit's copy of it built by `webkit-angle` (projects/webkit/angle.mlx,
lists/angle*.txt) as WebKit's Linux ports configure it, but with its
Vulkan backend and SPIR-V translator in place of the GL backend over the
system's EGL:

- **Vulkan: libmlxvulkan.so, no Khronos loader.** ANGLE calls Vulkan's
  functions directly (not `ANGLE_SHARED_LIBVULKAN`). compiler/libc/vulkan
  makes `vulkan/vulkan.h` (mlx-cheaders of modules generated from
  std/registry/vulkan/vk.xml, Vulkan-Headers 1.4.362, the revision of
  ANGLE's DEPS) and libmlxvulkan.so, which opens the system's driver with
  std.vulkan's loader (VK_DRIVER_FILES and the icd.d directories, the
  first driver with a device) and dispatches each command to it through
  a table the dispatchable object's first word points to (the loader's
  word of the driver interface); `MLX_VULKAN_TRACE=1` says each command.
  SPIR-V's headers (spirv.hpp, GLSL.std.450.h) are mlx-cheaders' of
  std/registry/spirv's grammar (SPIRV-Headers' revision of ANGLE's DEPS).
  WebKit's ANGLE copy leaves out the third-party libraries its Vulkan
  backend uses: the port's projects/webkit/port/angle has its own
  `vma::` (vk_mem_alloc_wrapper.cpp: dedicated allocations, virtual
  blocks first fit; no Vulkan Memory Allocator), SPIR-V validation off
  (angle_spirv_utils.cpp, as ANGLE's release builds have it; no
  SPIRV-Tools), and libvulkan_loader.cpp (OpenLibVulkan: the
  libmlxvulkan.so the program links). The driver lavapipe is the
  system's (Mesa's), loaded at run time, never built: its libraries
  (LLVM, libstdc++) are glibc's, which mlxlibc's loader binds lazily
  (`RTLD_LAZY`, as the Khronos loader opens drivers) with the glibc names
  they call (compiler/libc/gnu.mlx).
- **A pass's commands are ANGLE's own until it ends**
  (`ANGLE_USE_CUSTOM_VULKAN_RENDER_PASS_CMD_BUFFERS` and
  `…_OUTSIDE_RENDER_PASS_CMD_BUFFERS`, on by default in ANGLE's GN build,
  which WebKit's CMake does not read): not a secondary command buffer
  each. In those a pass that a clear under a scissor begins has no push
  constants when it is not the submit's first, and its draws are lost on
  our driver (a secondary begins with none, as Vulkan says; lavapipe
  keeps the primary's): of two frames composed in one submit the second
  one's change was missing.
- **The context: GraphicsContextGLMlx.** WebKit's `GraphicsContextGLANGLE`
  (its drawing buffer a texture of a framebuffer object, multisampled or
  not, preserved or not) with the platform part GTK's and WPE's
  GraphicsContextGLTextureMapperANGLE has, as the port's
  port/platform/graphics/mlx/GraphicsContextGLMlx.cpp: ANGLE's EGL display
  on Vulkan without a window system (`EGL_PLATFORM_ANGLE_TYPE_VULKAN_ANGLE`,
  `EGL_PLATFORM_SURFACELESS_MESA`: DisplayVkOffscreen), one for the
  process; each context surfaceless, made with WebGL's attributes
  (WebGL compatibility, robust resource initialization, no client arrays).
  ANGLE's Vulkan backend says what costs it time as debug messages
  ("GPU stall due to ReadPixels"), which WebGL writes on the console;
  other ports' GL backend says none, so they are turned off (errors stay).
- **Presenting on the GPU compositor: a shared texture.** When the
  compositor composes on the GPU (the shared display exists), a context
  is made sharing the display's sharing context, and each frame WebGL
  presents swaps the drawing buffer's texture with the compositor's
  (WPE's `swapCompositorTexture`, with a third texture: "The frame
  chain"), handed to the canvas' layer as
  `CoordinatedPlatformLayerBufferRGB` with an EGL fence sync of ANGLE's,
  which the compositor waits for on the GPU (made, it submits the
  context's open render pass, which `glFlush` leaves open; WebKit's
  `GLFence` is `HAVE(GL_FENCE)`'s, off here, and WebGL 1 has no GL sync
  objects). Nothing is read back.
- **Presenting on the CPU compositor: read back into the canvas' layer.**
  At each frame WebGL presents (`prepareForDisplay`) the
  drawing buffer, resolved from its samples, is read back (`ReadPixels`),
  flipped to the page's way up and made a raster image in the
  compositor's format (BGRA, premultiplied: drawn by the port's row
  blends, not Skia's portable pipeline a pixel at a time, which took the
  compositor 90 ms a frame for a 300x300 canvas) and handed to the canvas'
  layer (`CoordinatedPlatformLayerBufferNativeImage` through the
  coordinated contents display delegate), which SkiaCompositingLayer draws.
  The read is before WebGL clears a drawing buffer it does not preserve,
  so the layer keeps the frame presented; `preserveDrawingBuffer`,
  `toDataURL`, `readPixels`, `drawImage` of a WebGL canvas and textures
  from images are WebKit's own code over the context. A 300x300 canvas
  animated by requestAnimationFrame draws on the frame clock, about 38
  frames a second in Voyager on lavapipe ("What M8's second part
  leaves").

On our own driver (brixOS, the RX 580) a page is offered no WebGL yet
("What stands on our own driver" above).

tools/check_webkit_mlx_webgl.sh runs WebKit's tests of fast/canvas/webgl
and webgl (tests/layout/webgl.txt; webcore-dump's `internals.settings`
has `setWebGLErrorsToConsoleEnabled` for them, and synchronous XHR reads
file: URLs, as their shaders are read), check_webkit_mlx_paint.sh paints
four WebGL pages against references, and check_voyager.sh's scenario 24
animates one in Voyager; each says so and skips them where there is no
Vulkan driver manifest.

### The theme

Pages look like the desktop: their system colours, form controls and
selection are std.ui.theme's light and dark palettes, which the port's
C++ asks of the Mlx side (`mlxweb_theme_color`, port/mlx/theme.mlx:
std.ui.theme's colours in their order, `MlxThemeColors.h`).
RenderTheme.h declares `RenderTheme::singleton()` as a
`RenderThemeAdwaita&` and that class's members are `final`, so a theme of
the port's own cannot be another class: `port/rendering/RenderThemeMlx.cpp`
defines RenderThemeAdwaita's members (WebKit's RenderThemeAdwaita.cpp,
which lists/webcore-mlx-skipped.txt leaves out, with its geometry and
sizes as they are, so layout does not move) with the desktop's colours:
Canvas (light white, dark the desktop's background), CanvasText and
FieldText (light black, as pages and WebKit's tests expect; dark the
desktop's text), Field, ButtonFace, ButtonText, ButtonBorder, GrayText,
Highlight, Mark, SelectedItem, AccentColor and LinkText (dark: the
accent), the selection (the accent at 38%, so std.ui's selection colour
over the canvas, focused or not), the controls' accent and focus rings
(ThemeAdwaita's accent set to std.ui's). Its style sheet adds a meter's
colours (RenderThemeAdwaita.h has no `supportsMeter`, so a meter is its
shadow tree, whose own style sheet only an `!important` rule of the user
agent's comes before: a page's own meter styles lose to it). The
controls are drawn by `ControlFactoryMlx.cpp` (ControlFactory::create(),
WebKit's Adwaita control parts skipped): buttons and selects of the
button colour with a chevron, check boxes and radio buttons of the
control colours and the accent, text fields of the field colour in a
control-coloured outline (the accent's with the focus), progress bars and
slider tracks of a switch's off colour filled with the accent, a white knob,
spin buttons; Adwaita's focus rings. Scrollbars stay
ScrollbarThemeAdwaita's (overlay scrollbars in the scheme's grey).

### Forced dark mode

On a dark desktop a page that is light all the same is painted dark. That
is the default; a page that is dark stays as it is, one with a dark
design is drawn in it (`prefers-color-scheme: dark`), one that says `only
light` is left alone, and on a light desktop every page is as it is.

**Who decides.** What is seen, not what the page says of itself: the
painting layer (below) changes light areas and leaves dark ones, so a
page that allows dark and is white all the same (`color-scheme: light
dark`, a media query for its scrollbar) is darkened, a dark site is not,
and there is no verdict that could turn over while a page loads.
`mlxPageHasDarkDesign` only keeps out what must not be touched: `only
light` at the root or in the meta tag, and what is no HTML page. Voyager
asks its own file for the rest: `$XDG_CONFIG_HOME/mlx/voyager.conf`
(projects/voyager/darkness.mlx) has `force-dark = on` for all sites and a
group `[force-dark]` with a line for each that is to be otherwise; the
moon in the toolbar and Ctrl+Shift+D write it, line by line, whatever
else stands in it stays. `VOYAGER_FORCE_DARK=1` or `0` overrides it. The
engine gets it with the desktop's scheme (`setDark`'s bit 1) and asks
`voyager_site_dark` once a document and after each change; Voyager's own
pages (`voyager:`) have a dark design and are not asked for.

**How.** WebCore paints the page into a recording as it paints any
other. Before the recording is played back one pass goes over it
(MlxDarkGround.h): it follows matrix, clip and layers, knows for each
draw what lies beneath it and what comes on top, and changes its paint
where it stands. So a colour is chosen by its role, in OKLab
(MlxDarkColors.h):

- *Grounds.* White is the desktop's dark content surface and the greys
  under white cards lie below it, in their order. What floats (a paper
  with a shadow round it, a menu, a dialog, a card on a photo) lies a step
  above the page. A pale tint is lifted above its ground as far as the
  author had it. Dark sections, headers, photos and saturated buttons
  stay; a strong colour over much of the page is deepened. A box lies on
  what most of it covers, a fade to the page's white ends in the page's
  dark, and so does a dialog's white veil, whatever banner lies in its
  middle; over a photo alone it stays. A thin film of the page's own
  colour over tints is as unseen as it was, and what is seen of anything
  translucent, or of a curved shape, is asked at the place in question: a
  strip keeps its shade while a wave moves beneath it.
- *Text* keeps its hue and has at least 4.5:1 (3:1 when large) against
  what is beneath it now, never less than the author's own up to 7:1; it
  is left alone where it lies on what stayed, over a picture on that
  place's own colours.
- *Lines* stay as fine as they were, pale line art pale, and a shadow is
  never lighter than what it falls on.
- *Controls.* A button with words that the author has light on dark stays
  so; a field to write in turns dark also there.
- *Colours that are the content* stay: swatches in a row, a palette, a
  stack of coloured sheets, a colour picker's fields, a flag. They are
  known also when a piece of them is painted again, and when some of them
  are layers of their own while they move.
- *Pictures* are told by their pixels, once each (MlxDarkImages.h):
  photos stay (a very bright one is calmed a little), dark line art is
  lifted, drawings and pictures of text lose their white paper, a product
  photographed on white is cut out or stands on a soft plate, a light
  texture turns dark with its pattern, a badge is raised like a card, a
  broad strong shape stays as red as the band it joins, codes for
  scanners stay black on white. White paper on a greyer page keeps the
  shade that a white card has there. A picture of one colour all over is
  a box of it, and painted as one. An SVG image is changed colour by
  colour.

The changed picture is made for painting only: an image drawn into a
canvas, a canvas read back, computed styles and media queries are the
author's (projects/webkit/tests/dark/spy.html looks for traces). Layers
with a ground in another layer, and what the compositor fills itself, go
by the same rules (`MlxDarkPage`): a layer of one
colour is a ground, a dialog's veil lies over one. Such a layer is
painted again when what lies beneath it became another kind of ground,
not for another shade of it, and its own paper keeps its shade: a header
does not change its colour while the page moves beneath it.

A user style sheet, which is Dark Reader's way, was the other choice: it
rewrites a page's rules in the page, so scripts see it, it is done again
after each change of the page's styles, and it does not know what lies
beneath a text. A filter in front of the canvas, Chrome's way and this
port's before, sees one draw at a time: white cards sink below a grey
page.

**No white flash.** `MlxLayerTreeHost` has a ground (`setGround`), seen
wherever nothing of the page is yet: a new tab, a page whose answer has
not come, a window grown before the page is laid out for it. Voyager
sets it to the dark surface as long as the desktop is dark, whatever the
page will be, gives the scheme before the first turn of the engine's
loop, and says how a page is painted before each rendering update
(`keepDark` in `triggerRenderingUpdate`), so that a new document's first
frame is painted right.

**The moon.** A page of which something is changed that one sees
(`MlxDarkPage::darkened`, 0.2 percent of it: one light card on a long
dark page) has a moon in the toolbar, right of the address. A click
leaves the site as it is, the moon then an outline; the next darkens it
again. Both hold at once, without a reload, and are kept in
voyager.conf.

**Checks.** projects/webkit/tests/dark/colors.sh and images.sh hold the
rules of colours, grounds and pictures without WebCore, in seconds: a new
case starts there. extremes.sh holds what a page made to be dear may cost
(many things on each other, no numbers, pictures without end, two
threads). tools/check_webkit_mlx_dark.sh paints the small pages of
projects/webkit/tests/dark as they are and darkened and measures the
pictures (tools/dark_measure.py) against what each page demands on its
elements (`data-dark`): contrast, order of cards and ground, pictures
kept, logos still seen, no glare. tools/check_voyager_dark.sh records
every frame Voyager commits, from the start through a new tab, a slow
answer, a reload and two sizes of the window, none of them bright, and
tries the moon, the shortcut, the file and the desktop's switch.
tools/check_webkit_mlx_paint.sh has the pages `@forcedark`.
`webcore-dump --dark --force-dark` paints so; `--png-before`,
`--evaluate` and `--paint-times` are for measuring.

**Measured** (December 2026) on 56 saved pages of many kinds at 1280x800,
each against its own light picture, with tools/dark_measure.py: ours,
Chromium's automatic dark mode, and Dark Reader in Chromium.

| | ours | Chromium | Dark Reader |
|---|---|---|---|
| texts measured | 3066 | 3043 | 3043 |
| below 4.5:1 (large 3:1) and not before | 30 | 114 | 85 |
| less contrast than the author's (or 7:1) | 62 | 146 | 518 |
| cards and ground: order kept, flat, turned | 41, 6, 18 | 6, 2, 52 | 6, 3, 51 |
| pale tints as distinct as before | 30 of 36 | 29 of 34 | 27 of 34 |
| pictures that glare | 33 | 39 | 46 |
| bright part of the page | 7.9 % | 7.9 % | 5.5 % |

Dark Reader's pages have less that is bright: it darkens palettes and
strong colours too, which stay here, and a page that says `only light`.
Painting a page again takes 1.5 % more processor time than painting it
light (all pages together; the median page 1.7 %, 0.9 ms, a few 4 %),
composed on the processor; Dark Reader's scripts run 0.37 s on the median
page, 5.6 s on the slowest.

### Images

`ImageDecoder::create` (graphics/ImageDecoder.cpp) ends in
`ScalableImageDecoder::create`, which picks a decoder by the data's
signature among `BMPImageDecoder`, `GIFImageDecoder`, `ICOImageDecoder`,
`JPEGImageDecoder`, `PNGImageDecoder`, `WEBPImageDecoder`, including
each by its name. BMP and ICO are WebKit's own C++ readers: compiled as
they are. PNG, JPEG, WebP and GIF are the port's own classes of the same
names (port/platform/image-decoders/PNGImageDecoder.h and the others):
`MlxImageDecoder`, a subclass of `ScalableImageDecoder` as WebKit's are,
over std.png, std.jpeg, std.webp and std.gif; WebKit's png/, jpeg/, webp/
and gif/ are not compiled. The first three are found first on the include
path; ScalableImageDecoderMlx.cpp, which is WebKit's ScalableImageDecoder.cpp
with it, has the port's GIFImageDecoder seen instead of WebKit's.
ImageBackingStoreSkia.cpp is compiled as it is.

**Nothing is decoded before it is painted, and nothing of it on the main
thread.** What a page asks for while it loads, a picture's size, its
orientation, whether it moves and whether anything in it is see-through,
is in the first bytes of its file (std's `header` functions; for most
files the first packet) and costs microseconds. Its pixels are made when
something first draws it (`MlxPicture`), and kept while it is drawn. Who
makes them:

- WebCore's decoding threads (`BitmapImageSource`'s queues) for a picture
  whose drawing it leaves for later: a large one (more than 500 KB of
  pixels) in the page's own layer that is painted for the first time, one
  out of the window, and what a script waits for with `decode()`. The
  page is painted without it, and the picture is there when it is ready.
  WebCore says how large it is drawn: a picture shown at half its size or
  less is decoded at 1/2, 1/4 or 1/8 (`MlxPicture::shiftForDrawing`; not
  one of less than 128 K pixels), which takes a quarter of the memory or
  less and looks better, as Skia draws a picture made much smaller by its
  nearest pixels. A JPEG and a lossy WebP take less time so (a baseline
  JPEG a third at 1/8, a WebP half at 1/4, a progressive JPEG hardly less
  at 1/2); a PNG and a lossless WebP do not, all their pixels are read and
  averaged. When it is later drawn larger it is decoded again, whole. No more
  pictures are decoded at a time than half the processors
  (`MlxPicture::decodeInTurn`), however many a page has, and those asked
  for last come first: of a page scrolled fast the pictures in view at the
  end do not wait for all that came by.
- The painting threads for every other picture: in the layers of a
  composited element, and those that were painted before, WebCore wants the
  image at once, on the main thread, so that nothing flashes. It gets one
  whose pixels are not there yet (an `SkImage` that is asked for them when
  it is drawn); the main thread only records that it is drawn, and the
  painting thread whose tile shows it first decodes it
  (SkiaPaintingEngineMlx.cpp). The frame waits for it, the page does not.
  WebCore does not say here how large it is drawn, but the painting
  thread knows: `MlxPictureCanvas`, in front of the tile's canvas while
  there are large pictures, decodes one drawn at half its size or less at
  1/2, 1/4 or 1/8, too.
- Whoever asks for pixels, there and then: a canvas, WebGL (whose
  textures are not premultiplied), an `ImageBitmap`.

A picture that is still coming is shown as far as it has come, a
progressive JPEG as its scans refine it; a file that is cut off or
damaged keeps the rows that are good.

The frames of an animated WebP or GIF are each made of those before, so the
decoder keeps one picture and goes on from frame to frame (`MlxAnimation`):
the next one ahead of its time on the decoding thread
(`ImageFrameAnimator` asks for it), never all of them. The frame that is
shown is asked for by the painting while the next one is on its way: it is
decoded before that one, and the last two frames are kept, so that neither
way round the animation has to be played from its start. WebCore throws
its decoder away with the pictures it decoded when its cache is full or a
page is hidden, and makes another one for the same file later: that one
goes on with the same `MlxAnimation`, found by the file. An animation out
of sight is not played (WebKit's `ImageFrameAnimator` stops at the first
frame nobody draws), and what it is played in, three of its pictures, is
given back like other pixels, the one its frames are made in last
("How much is kept"). Whether a GIF file is an animation is known when all
of it is there; until then its first frame is shown as far as it has come.
(With WebKit's own GIF decoder the frame shown was decoded on the main
thread, in the middle of painting: 7 % of its time on a news site with
fourteen of them.) The frames of an animated PNG are not read yet (its first
picture is shown), nor are the files' colour profiles
(std.colorprofile).

How much is kept: WebCore's memory cache is as large as WebKit2 makes it
for a browser (128 MB from 2 GB of memory; `MlxMemory::watch`), files and
decoded pictures together, and what is not on the screen goes first. The
pixels themselves are drawn when a tile is painted, and the tiles hold what
the page shows, so they are not needed between two paintings: `MlxPicture`
gives back those nobody asked for in a minute, and in six seconds, the
longest unused first, while there are more than 48 MB of them. Drawn again,
the picture is decoded again, from its file, by the same threads. Skia
hands out a picture's pixels without saying for how long
(`SkImage::peekPixels`), so whoever wants them asks `MlxPicture::pixels`;
those of a picture that Skia itself peeked into stay. A picture under 16 KB
stays as well. What animations are played in is counted apart: the last two
frames go after a minute out of sight, sooner while all together is more than
48 MB; the picture the frames are made in goes only where that is not enough,
or after five minutes, as the next frame then takes all since the last one
that hides those before it. When the memory runs short ("Memory" above) all
that lie unused go at once. An animation's picture is at most 8K video's (2^25
pixels; of a larger GIF file the first frame is shown, a larger WebP is no
picture): some five of them are there while it plays, and a header may claim
2 GB for each.

### Fonts and text

`FontCacheSkia.cpp` and `SkiaSystemFallbackFontCache.cpp` call
Fontconfig directly (`FcConfig`, `FcPattern`); `FontPlatformDataSkia`,
`FontSkia`, `ComplexTextControllerSkia` and `SkiaHarfBuzzFont` call
HarfBuzz; Skia's typefaces (`SkFontHost_FreeType`) call FreeType.

- **Matching** (which font for a family, a style, a character): the
  port's `FontCacheMlx.cpp` defines what FontCacheSkia.cpp defines of
  `FontCache` (`systemFallbackForCharacterCluster`,
  `createFontPlatformData`, `lastResortFallbackFont`, the family
  lists), over std.fontconfig (Fontconfig 2.15's matching, in Mlx), and
  an `SkFontMgr` of the port's that opens the files std.fontconfig
  names. `FontCache.h`'s Skia members stay as they are. The embedder has
  the machine's fonts listed on a thread of its own at its start
  (`mlxweb_fonts_load`: a fifth of a second the first time, for sixty
  files), as the first page's style asks for one at once.
- **Glyphs** (outlines, metrics, hinting, rasterizing): Skia's FreeType
  typefaces on mlx-freetype at first (it is compiled that way already);
  then an `SkTypeface` and `SkScalerContext` of the port's over
  std.truetype, and mlx-freetype goes.
- **Shaping**: ComplexTextControllerSkia.cpp on mlx-harfbuzz
  (std.shaping) at first. WebKit shapes a page word by word, and a word
  has nothing to do with most of a font's lookups: std.shaping.digest
  notes once per font which glyphs each lookup and each of its subtables
  can begin at (three words of 64 bits that say "surely not" or
  "perhaps"), and std.shaping passes over what surely does nothing. The
  same glyphs, a word in 8 to 20 microseconds instead of 17 to 105
  (tools/check_harfbuzz.sh). Later the port's
  `ComplexTextController::collectComplexTextRunsForCharacters` over
  std.shaping (open point: `SkiaHarfBuzzFont.h` is included by
  FontPlatformData's Skia half, so `hb_font_t` stays in a header WebKit
  shares; the replacement must keep it compiling, or keep mlx-harfbuzz).
- **System fonts** (`SystemFontDatabase`): the port's
  `SystemFontDatabaseMlx.cpp`, as PlayStation's
  SystemFontDatabasePlayStation.cpp is for its port.
- Text breaking, bidi, case and normalization: ICU's API, mlx-unicode.

### Network

`ResourceHandle.cpp` is a stub for soup and curl (`ASSERT_NOT_REACHED`
under `USE(SOUP) || USE(CURL)`): those ports load in WebKit2's network
process (NetworkDataTaskSoup, NetworkDataTaskCurl), not in WebCore. With
neither, PlatformMlx defines the platform half itself:

- `platform/network/mlx` (the port's): `ResourceRequest.h`,
  `ResourceResponse.h`, `ResourceError.h`, `CertificateInfo.h`,
  `AuthenticationChallenge.h`, `CredentialStorage`'s and
  `NetworkStorageSession`'s platform halves, as the soup directory has
  them for soup, made of the generic `*Base` classes.
  `ResourceHandleMlx.cpp` defines `ResourceHandle`'s platform functions.
- Loading is the embedder's `LoaderStrategy`
  (`platformStrategies()->loaderStrategy()`: `loadResource`,
  `loadResourceSynchronously`, `setDefersLoading`, `remove`,
  `pageLoadCompleted`, ...), as WebKit2's WebLoaderStrategy and
  WebKitLegacy's WebResourceLoadScheduler are theirs: it makes the
  `SubresourceLoader`, runs the request on the Mlx side with std.http and
  std.tls (HTTP/2 and HTTP/1.1), cookies
  with std.http's cookie jar and public suffix list, and gives the
  response and the data back through `ResourceLoader::didReceiveResponse`,
  `didReceiveData`, `didFinishLoading` on the main thread. `data:` URLs
  are WebCore's (DataURLDecoder), `file:` the port's (std.fs), first.
- Not soup, not curl: platform/network/soup is not compiled, nor
  `platform/soup`, `platform/network/glib`.
- **Requests and threads.** All requests of the process are on one
  std.http.engine (port/mlx/http.mlx): HTTP/2 where the server speaks it,
  side by side on one connection, else at most six connections of
  HTTP/1.1 to a host. Connections belong to the site of the page they are
  for (the registrable domain of `firstPartyForCookies`), as WebKit2's
  network process keeps them apart. One thread moves all bytes; names,
  handshakes, and the files of the cache and the cookies are done by
  workers, made when they are needed (both kinds are C++'s threads,
  MlxNetwork.cpp's). A request that waits for its answer holds none of
  them, so a long answer is in nobody's way.
- **What comes first.** WebCore's ResourceLoadPriority is the request's
  urgency (RFC 9218; the page, style sheets and scripts before pictures),
  and changes with it on the way: the loader strategy's
  `prioritizeResourceLoads` says which pictures are on the screen.
  `preconnectTo` (`<link rel=preconnect>`) opens a connection.
- **The main thread** gets answers in turns of five milliseconds, the most
  urgent first, a piece of a body at most 256 KiB, and then goes on with
  the rest of its work: input, timers, painting. What the page can use
  only when it is whole (scripts, style sheets, fonts) is gathered until
  it is; a picture's bytes are given twice a second at most, as each makes
  it decode anew. A body is decoded (gzip) on the network's threads, and
  what the page has not taken yet holds the server back by HTTP/2's
  window.
- **An end.** A load WebCore drops cancels its stream at once (HTTP/2), or
  closes its connection (HTTP/1.1).
- **Pings** (`navigator.sendBeacon`, `<a ping>`, reports of a violated
  policy: the loader strategy's `startPingLoad`) have no loader and go by
  `MlxNetwork::fetch`, so a page that goes away right after it sent one
  does not take it back. JSON to another origin is asked for first (the
  CORS preflight) and not sent on elsewhere by a redirect
  (tests/network's beacon.html).
- **A media file** (`<video src>` without a media source) is asked for
  without WebCore keeping its bytes: the player has them, and the memory
  cache would answer a second player of the URL while that one still
  asks, before it listens. Such an element never got its file and held
  the page's load event till it was found stalled, three seconds
  (tests/media.html in tools/check_voyager.sh's part 26; www.bild.de's
  consent script does it).
- **Checked** by tools/check_webkit_mlx_network.sh (45 of 45):
  tests/network/crowd.html loads three hundred scripts, then sixty short
  answers beside an endless one that it reads slowly and drops, from
  tools/http-test-server/crowd.mlx over both HTTPs, and writes down what
  the server counted: at most six connections, or one, and the stream
  cancelled.
- **The HTTP cache on disk** (M7; port/mlx/httpcache.mlx, on the network's
  workers, behind WebCore's memory cache): a private cache as RFC 9111
  has one, in the profile's cache directory (http/). GET responses of a
  cacheable status with a lifetime (max-age, Expires) or a validator
  (ETag, Last-Modified) are stored, never with `no-store` (the request's
  or the response's) or `Vary: *`, and a response to a request with
  credentials only when its Cache-Control allows a shared one; an entry
  is the head, the body and the request's and response's times, under a
  key of the method, the URL and the request's values of the headers the
  response's Vary names (each URL's Vary in a file beside its entries) and
  first the site of the page it is for, so that no site can tell from an
  answer's time what another one loaded.
  A request (its cache mode from WebCore's ResourceRequestCachePolicy:
  MlxNetwork's `cacheModeFor`) is answered from a fresh entry with no
  request sent (RFC 9111's age against the lifetime: max-age, else
  Expires less Date, else a tenth of the time since Last-Modified, as
  WebCore's heuristic; never with `no-cache`, the request's `no-cache`,
  `max-age=0` or `Pragma: no-cache`), a stale one is revalidated
  (If-None-Match, If-Modified-Since) and a 304 updates its head and
  times, anything else replaces it; WebCore's own conditional requests
  pass through. An unsafe method that succeeds takes the URL's entries
  away. The directory stays under 64 MiB (`MLXWEB_HTTP_CACHE_LIMIT`
  bytes): the entries used longest ago go first (the files' modification
  times, read into the index at start). `MLX_NETWORK_TRACE` says which
  answers came from the cache.

### Downloads and uploads

**Downloads** are embed/MlxDownloads' (M7). MlxFrameLoaderClient decides
on them: a navigation of a link with a download attribute is downloaded
at once (PolicyAction::Download: WebCore's startDownload, while a Blob's
URL is still registered), a response is when it is an attachment
(Content-Disposition), a link's download attribute asked for it, or no
frame shows its type (application/octet-stream) and it is no error (the
load turned into a download is no failure of the frame's).

What is no file is not saved. No content (204, 205) is neither a page nor
a file: the page shown stays. A page's or a frame's answer without a type
(or with one that says nothing: `unknown/unknown`, `application/unknown`,
`*/*`) has the type its first 1445 bytes tell (MlxNetwork's `sniffedType`,
the MIME Sniffing standard's "identifying a resource with an unknown MIME
type"; nothing that could run a script with `X-Content-Type-Options:
nosniff`): its response waits for them. One of 0 bytes is an empty page,
whatever its type, unless it is an attachment; where the length is not
known and the type is no page's, the first bytes are waited for too.

What nobody asked for is not saved either (`mayDownload`): the page's own
navigations may download, and what a click or a key led to, in any frame
and through redirects; else a frame in the page may only when it can be
seen (laid out, visible, larger than a pixel, not beside the page, and so
the frames it is in) and the user has clicked or typed in the page since
it loaded (WebCore's sticky activation). A frame sandboxed without
`allow-downloads` never may. A download refused is said in the page's
console, with the reason. projects/voyager/tests/downloads has a page for
each case, tools/check_voyager_downloads.sh visits them.

The network streams: a load's head reaches its loader as soon as it is
in, and the body in pieces as they come ("Network" above). A frame's
load turned into a download
(convertMainResourceLoadToDownload) is diverted (MlxNetwork::divert):
the body of that one request goes on into the download's file, on a work
queue of the download's and no more by the main thread, so a
POST answered with an attachment and a URL good once download right;
the loader strategy's `remove` stops a body nobody takes. A link's
download attribute (WebCore's startDownload) and a download resumed
make a request of their own (MlxNetwork::fetch: cookies, redirects);
a blob: URL's bytes come from the process's blob registry
(BlobResourceHandle), a data: URL is decoded, a file: one read.

MlxDownloads writes the bytes as they come, on that queue, into
"NAME.EXT.download" (port/mlx/download.mlx, std.fs: Safari's partial
file) in the embedder's folder, NAME.EXT the name the page or the
response suggests (sanitized; the type's extension when it has none, so
an address ending in "log" is saved as "log.zip"; letters and digits
after the last dot are one, "1.2" is none), one free with its partial file ("NAME (1).EXT", made with O_EXCL);
once all came it is renamed (RENAME_NOREPLACE, another free name if
NAME.EXT was taken meanwhile). Pause stops the reading and keeps the
partial file; resume asks for the rest (`Range: bytes=N-`, If-Range
the response's ETag or Last-Modified): a 206 goes on, a 200 starts
again; a download that is no GET cannot be resumed and pausing it
cancels it; cancel (and a failure) removes the partial file. Each
download has its rate, start and end, type and state (running,
paused, done, failed, cancelled), and the list is kept in the profile
(`downloads.sqlite`, WebCore's SQLiteDatabase): a restart lists it, a
download that was running paused with its partial file. The embedder
sees each change (MlxDownloads::setObserver) and the list.

Voyager's folder is the user's download folder (std.xdg.userDirectory:
$XDG_DOWNLOAD_DIR, else user-dirs.dirs' XDG_DOWNLOAD_DIR, else
~/Downloads). Its downloads are Safari's: once there is one, a button
at the toolbar's right end (std.ui.glyphs' download mark), a progress
ring round it while anything downloads, the mark dropping into it when
one starts; its popover (std.ui.popup) lists them newest first, each
its file's mark by type (std.ui.glyphs.fileKind), name, progress bar
and "12.3 MB of 45.6 MB — 20 s remaining", then its size and "Done"
(or Paused, Failed, Cancelled), a stop button while it runs, resume and
cancel once paused, a magnifier once done that shows it in the
desktop's Files (std.xdg.open with org.mlx.files.desktop, which selects
a file it is given; else the folder with the folders' application); a
double click on a finished one opens it with its application
(std.xdg.open: mimeapps.list's default, else a desktop entry whose
MimeType lists the type); Clear takes the finished ones off the list.
voyager://downloads is the full list with the same actions
(voyager://downloads/ACTION?ID). webcore-dump's `--downloads DIR` saves
into DIR and lists them after its text; `--download-pause-at` and
`--download-cancel-at` pause (then resume) or cancel one at a byte
count, for the network check.

**Uploads**: `<input type=file>` asks the page's chrome client
(runOpenPanel). Voyager shows std.ui.chooser over the page (new in
std.ui: a folder's entries, folders first, those the input's `accept`
does not take dim; one file or several; keys: Up, Down, Enter,
Backspace, Escape; a path field: a path typed or pasted, Tab completing
a name as far as the folder's entries agree, Enter going to a folder or
opening a file, "/" or "~" over the list starting one; the places on
the left: Home, the user's folders that exist by std.xdg's user-dirs,
the root), in the folder Voyager last chose in (the chooser keeps it
per app in $XDG_STATE_HOME/mlx/chooser/APP_ID), else the home folder; webcore-dump's `--upload PATH` answers the chooser (clicking the
page's first file input with a user gesture). The files chosen are
File objects of WebCore's; the port's network sends a form's or a
FormData's files read from disk (MlxNetwork's body: FormData's files
and blobs resolved and read, where it sent only the data elements), and
blob: URLs, which the port did not load before, are loaded from the
blob registry (MlxPlatformStrategies' loadBlob: FileReader, fetch() of
a blob URL, Blob.text()).

### Internal pages

WebCore itself knows only about:blank and about:srcdoc; a browser's own
pages are the embedder's (Epiphany registers `ephy-about:` through
WebKit's URI scheme API, Chrome has chrome://). The port's equivalent is
`embed/MlxSchemeHandler` (WebKit2's WebURLSchemeHandler in small): the
embedder registers a scheme and a callback, and every load of a URL of it
(the main resource, subresources, fetch and XHR, synchronous ones too)
goes to the callback instead of the network, which answers with a status,
a MIME type, a charset and the bytes, at once or later on the main
thread (`MlxSchemeTask::respond`, `fail`). The loader strategy
(MlxPlatformStrategies.cpp) routes the URLs of registered schemes there.

The scheme is registered with WebCore's `LegacySchemeRegistry` as:

- **display-isolated**: `SecurityOrigin::canDisplay` lets only documents
  of the same scheme display it, so an http:, https:, file: or data:
  page can neither navigate to it (a link, a form, location: refused in
  `FrameLoader::loadFrameRequest`), frame it, load it as an image, a
  script or a style sheet (`CachedResourceLoader::canRequest`,
  `ResourceLoader::init`), fetch it or XHR it, nor redirect there
  (`DocumentLoader::willSendRequest`); a synchronous XHR is checked by the
  strategy itself. A load the embedder starts (`FrameLoader::load`: the
  address bar) belongs to no page and is not checked;
- **secure** (its pages are secure contexts);
- **handled by a scheme handler**, as WebKit2's custom schemes are: its
  URLs get a tuple origin (scheme, host, port), not an opaque one, so a
  page of it fetches its own URLs same-origin;
- not **local**: its pages get no access to file: URLs.

Voyager registers `voyager:` (projects/voyager/engine.cpp): its pages
are made by projects/voyager/pages.mlx (`voyager_page` of
libvoyager.so) from the facts the engine gathers, in std.ui.theme's
colours for light and dark through `prefers-color-scheme` (a design of
their own, so forced dark mode leaves them alone):

- `voyager://`: the index of the pages;
- `voyager://about` ("About Voyager"): the icon
  (`voyager://about/icon.png`, projects/voyager/org.mlx.voyager.png put
  into the program by the build), Voyager's version, the engine's
  (UserAgentMlx.cpp's `ENGINE`, `mlxEngine()`), a line on what it is and
  a link to the details;
- `voyager://version` ("Voyager Version", as chrome://version): Voyager,
  the engine and JavaScriptCore, Skia's milestone, the Mlx libraries
  WebKit sees as ICU, HarfBuzz, zlib, SQLite and libxml2 with the API
  versions their headers declare, std.unicode's Unicode and CLDR data,
  the toolchain with mlx-cc's code generation epoch, the git commit
  (both read at build time by projects/webkit/build.mlx into
  `voyager/VoyagerBuild.h`, the commit from .git without running git),
  the build's date (the program file's), the whole user agent, the
  kernel and the architecture (uname), the window system, the command
  line, the executable, the settings file;
- anything else: a 404 page ("Not Found").

`about:` URLs typed in the address bar (or given on the command line)
other than about:blank and about:srcdoc are Voyager's pages, as Chrome
maps about:version to chrome://version: about:about is voyager://about,
about:version voyager://version.

Checks: tools/check_webkit_mlx_network.sh registers a test scheme
(`webcore-dump --scheme test`, which lists every URL the scheme was
asked for) and has an http page try fetch, XHR (asynchronous and
synchronous), an image, a script, a style sheet, an iframe, a redirect
(the test server's /to-scheme), a link, a form and location on it: all
refused, the scheme asked nothing; the scheme's own page loads and
fetches its own URLs, a 404 among them. tools/check_voyager.sh opens
voyager://about, about:version (the versions and the user agent in its
text, which VOYAGER_TRACE writes for internal pages), about:about,
voyager://nothing and voyager://, and voyager://about on a dark desktop
(its own dark design, not forced dark).

### Storage

WebCore's `SQLiteDatabase` and `SQLiteStatement` are written on
SQLite's C API (`sqlite3*` members in SQLiteDatabase.h, which every
storage file includes). **mlx-sqlite3** (compiler/libc/sqlite3, over
std.sql) stays the port's SQLite: a minimal ABI of 59 functions WebKit
calls, implemented in Mlx; replacing the class means replacing a header
WebKit shares.

What a browser keeps is in a **profile** (embed/MlxProfile, M7), whose
providers every page of the process shares (`MlxProfile::configure` of
a PageConfiguration): a data directory (Voyager's
`$XDG_DATA_HOME/voyager`, ~/.local/share/voyager) and a cache directory
(`$XDG_CACHE_HOME/voyager`, ~/.cache/voyager). `voyager --profile DIR`
and `webcore-dump --profile DIR` take DIR for both (the cache in
DIR/cache); webcore-dump without it makes a temporary profile and removes
it at the end, so the checks stay hermetic. voyager://version shows the
two directories.

- **Web storage** (embed/MlxStorage, WebKit2's WebStorageNamespaceProvider
  and the network process's storage managers in one):
  `MlxStorageNamespaceProvider`. localStorage is one area an origin,
  shared by the process's pages and frames, read from its database the
  first time a script uses it and written back a second after a change
  and when the profile is closed: LocalStorage/<the origin's database
  identifier>.localstorage, with WebKit's `ItemTable` (WebKit2's
  SQLiteStorageArea: values as UTF-16 blobs). sessionStorage is a
  namespace a page (a tab) and top-level origin, in memory, copied into a
  page window.open makes. Quotas are WebKit's: 5 MB an origin (WebCore's
  localStorageDatabaseQuotaInBytes) and the page's SessionStorageQuota.
  Another site's frame in a protected page (MlxPrivacy.h) has an area of
  its own for the page's site, in LocalStorage/<that site>/.
  Each change fires `storage` at the origin's other windows
  (StorageEventDispatcher): every page's for local storage (other tabs),
  the same page's for session storage. WebCore's settings have both off
  (`LocalStorageEnabled`, `SessionStorageEnabled`): the embedders turn
  them on.
- **IndexedDB** (embed/MlxIndexedDB): WebKit's IDB server in the process,
  as WebKitLegacy's InProcessIDBServer had it (that file is not in the
  tarball; the port's is its equivalent). `IDBServer::IDBServer` with
  its UniqueIDBDatabases and SQLiteIDBBackingStore over SQLiteDatabase
  (on mlx-sqlite3) runs on a WorkQueue of its own; the pages'
  `IDBConnectionToServer` (the PageConfiguration's DatabaseProvider)
  sends each call there with its data copied for that thread
  (`crossThreadCopy`), and the server's IDBConnectionToClient sends each
  answer back to the main thread the same way (WebKit2 sends both
  through IPC). The databases are in IndexedDB/ (IDBServer's v1/ layout);
  without a profile, in memory (MemoryIDBBackingStore). No quota is
  counted yet (the space requester grants every request).
- **Cookies**: http.mlx's jar (std.http.cookiejar) is kept in
  cookies.sqlite through std.sql's engine (port/mlx/cookies.mlx), as
  libsoup's SoupCookieJarDB keeps one: its `moz_cookies` table, read at
  start (the expired rows dropped), the jar's changes noted as they
  happen (its change callback) and written soon after by one of the
  network's workers, all there are in one transaction; session cookies
  are not kept. What another site sets in a protected page (MlxPrivacy.h)
  goes into a jar of the page's site, kept in a table of its own with that
  site (`moz_partitioned`, CHIPS' partitioned cookies for all of them).
  SameSite follows RFC 6265bis by what WebCore says of the request
  (`isSameSite`, `isTopSite`), across redirects too, but a site's `http:` and
  `https:` addresses are one site's (WebCore has them for two after a
  redirect; MlxNetwork says so again), as for the cookies; one without the
  attribute is kept as such and not taken to be Lax, as WebKit has it.
- **The HTTP cache** is in "Network".

Checks: tools/check_webkit_mlx_storage.sh runs WebKit's layout tests of
storage/domstorage and storage/indexeddb that tests/layout/storage.txt
lists (copied with their resources and expectations into
tests/layout/LayoutTests, as the layout tests are) with `webcore-dump
--test`, as WebKitTestRunner runs them: a `testRunner` in every frame's
window (dumpAsText, dumpChildFramesAsText, waitUntilDone, notifyDone;
any other method does nothing), made by a script the embedding puts in
when the window object is made (MlxFrameLoaderClient's window-cleared
callback, where WebKitTestRunner's injected bundle puts its own), the
console's messages, alerts and window.open (a page of its own); the text
is compared with the test's -expected.txt as the layout check compares
trees, in US/Pacific's time zone as run-webkit-tests has it: 63 of 63
pass (21 of storage/domstorage: clear, quota, complex keys and values,
the localstorage and sessionstorage tests with window.open, storage
events in frames; 42 of storage/indexeddb: basics, object stores,
indexes, cursors, key ranges, key generators, transactions, Mozilla's
and the modern ones). Known failures, left out of the list:
storage/indexeddb/keypath-basics.html (63 of 63 with it) aborted in
JavaScriptCore's collector until mlx-cc's epoch 13 (a data member
hiding a base's function: "Where it stands", M7); the tests that need
`internals` (storage-close-database-on-idle and the like) or a second
process are not taken.
tools/check_voyager.sh restarts Voyager on a page that counts its visits
in localStorage (the count goes on, sessionStorage's note is gone), and
tools/check_webkit_mlx_network.sh runs pages twice in one profile for the
HTTP cache and the cookies (below).

### XML

`XMLDocumentParser.h` includes `<libxml/tree.h>` and keeps an
`xmlParserCtxtPtr`: the XML parser of WebCore is libxml2's SAX2 client,
in a header other WebCore files include. **mlx-xml2** (std.xml's SAX
behind libxml2's API) stays for the WebKit stage; XSLT is off.

### Compression, WOFF, crypto

`Modules/compression` (ZStream), WebSocketDeflater and
WOFFFileFormat.cpp call zlib's streams: mlx-zlib (std.flate) stays while
those files are WebKit's. PAL's `CryptoDigest` is the port's
(`CryptoDigestMlx.cpp` over std.sha1, std.sha2, std.md5, in place of
`pal/crypto/gcrypt`). WebCrypto (M7) is the port's `port/crypto/mlx`,
the `CryptoAlgorithm*::platform*` functions and the keys' platform
halves, as crypto/gcrypt and crypto/openssl are for their ports, over
the Mlx side's port/mlx/crypto.mlx (MlxWebPort.h's `mlxweb_crypto_*`):

- **Digests, MACs, key derivation**: std.crypto.hash's SHA-1 and
  SHA-2s, HMAC, HKDF and PBKDF2 (new in std.crypto.hash, with RFC 6070's
  vectors in tests/362; its keyed state is copied word by word, as an
  assignment of the struct takes a temporary of an export's value arena
  each of a hundred thousand rounds).
- **AES**: CBC (PKCS #7 padding), CTR (the counter's bits as given, a
  counter that would be used twice refused), GCM (std.crypto.gcm, which
  now takes an IV of any length and tags of 4 to 16 bytes: the GCM
  specification's cases 5 and 6), KW (std.aes's key wrap, now under
  128, 192 and 256-bit KEKs: RFC 3394's 4.2 and 4.3), on std.aes's
  constant-time cipher. AES-CFB-8's platform functions are there, the
  algorithm is not registered (WebKit deprecated it; its Linux ports
  register none).
- **EC**: std.crypto.ecc on P-256, P-384 and P-521: keys (a scalar and
  the uncompressed point; compressed points taken), ECDSA (r | s), ECDH.
- **Ed25519, X25519** (std.crypto.curve25519): WebKit's CryptoKeyOKP.cpp
  and its two algorithms define their platform functions, unsupported,
  for a port that is neither Cocoa nor GCrypt; the port's
  CryptoKeyOKPMlx.cpp compiles those three files apart with
  USE(GCRYPT)'s selection (nothing they include depends on it;
  lists/webcore-mlx-skipped.txt leaves them out of the bundles) and
  defines the platform half.
- **RSA**: std.crypto.rsa (up to 16384 bits, and a modulus of a few:
  rsa-import-spki-small-key's 64; a key of more than 4096 bits keeps its
  numbers and work on the heap), keys made with std.crypto.mpi on a work
  queue of their own (CryptoKeyRSA::generatePair; the keys made and
  handed back on the context's thread with
  ScriptExecutionContext::postTaskTo, as WebKit's Cocoa port does: the
  other operations are on SubtleCrypto's queue already), the numbers
  kept for export (JWK's, PKCS #8's CRT values). A key of more than two
  primes is taken and given back (JWK's `oth`, PKCS #8's version 1 with
  OtherPrimeInfos), its primes' product checked to be n; it works with d
  alone (no CRT over more than two primes). RSA-PSS needs HAVE(RSA_PSS), which Platform.h sets only with
  a named crypto library: CryptoKeyRSAMlx.cpp, compiled apart, sets it
  and compiles WebKit's CryptoAlgorithmRSA_PSS.cpp, and registers the
  algorithms. As WebKit's other ports, a PSS salt longer than the digest
  is refused.
- **DER**: SPKI and PKCS #8 of every kind (rsaEncryption, id-ecPublicKey
  and ECDH's id-ecDH, Ed25519, X25519), read and written with std.asn1.
- **Keys kept** (IndexedDB, postMessage): the profile's CryptoClient
  (embed/MlxProfile) serializes and wraps them as WebKit2's UI process
  does, the serialized key as it is (crypto/gcrypt's choice: WebKit's bug
  173883).
- **Random values**: page/Crypto.cpp is the port's (port/page/CryptoMlx.cpp:
  getRandomValues and randomUUID over the kernel's getrandom through
  std.random, where WebKit's reads WTF's ARC4 stream; WebKit's file is
  skipped).

### Everything else a port supplies

| What | PlatformMlx |
|---|---|
| MIME types | `MIMETypeRegistryMlx.cpp` (a table, std.xdg's shared-mime-info later), not xdgmime |
| Screen, user agent | `PlatformScreenMlx.cpp` (the embedder's screen: `setMlxScreen`, "What a page is told of its window"), `UserAgentMlx.cpp` (as PlayStation's PlatformScreenPlayStation.cpp, UserAgentPlayStation.cpp) |
| Input events | `PlatformKeyboardEvent`, `PlatformMouseEvent`, `PlatformWheelEvent` made by the embedder from Wayland's events (std.xkb for key symbols); `PlatformKeyboardEventMlx.cpp` for the key names and codes |
| Clipboard | `Pasteboard` through the embedder's `PasteboardStrategy` over the Wayland data device (M5); until then `PasteboardMlx.cpp`, a clipboard of the process's own (plain text, HTML, URLs, custom data); drag and drop off until then |
| Cursors | WebCore's generic `Cursor` (no platform cursor) until the embedder sets the compositor's shapes (M5) |
| Accessibility | off: `accessibility/playstation/*.cpp` (the stubs PlatformHaiku.cmake compiles too) |
| Logging, shared memory | `platform/unix/LoggingUnix.cpp`, `SharedMemoryUnix.cpp` (memfd on mlxlibc) |
| Editing | the port's `EditorMlx.cpp` (`Editor`'s pasteboard functions over the port's Pasteboard: plain text, and the selection as text and HTML); EditorGLib.cpp's `WebContentReader` is GTK's and WPE's |
| Localized strings | `LocalizedStringsMlx.cpp` (English first) |
| Platform images | `ImageAdapterMlx.cpp`: `ImageAdapter::loadPlatformResource` over WebCore's own Resources/ pictures (`missingImage` and its @2x and @3x, `textAreaResizeCorner`, `panIcon`), put into the program with `#embed` as GTK and WPE put them into GResources; ImageAdapter.cpp's generic one (an empty image and "WARNING: trying to load platform resource") is left out of the bundles and compiled after it with WPE's selection |
| Memory pressure | WTF's Unix handler; the compositor's memory notices later |

### Media

`ENABLE_VIDEO` and `ENABLE_MEDIA_SOURCE` are on; the engine is the
port's own, registered by `MlxPlatformStrategies::initialize` through
`MediaPlayerFactorySupport::callRegisterMediaEngine` (WebKit's own hook
for an engine of the embedder's): `port/platform/graphics/mlx/MediaPlayerPrivateMlx`
(the MediaPlayerPrivateInterface), `MediaSourcePrivateMlx` and
`SourceBufferPrivateMlx` (WebCore's generic SourceBufferPrivate does the
track buffers, the coded frame processing and eviction; the port's
subclass parses what a page appends and hands the samples back to the
player), `MediaSampleMlx.h` (a sample's bytes and times and what it is
decoded with, the tracks and descriptions of an initialization segment).
It plays MP4: H.264
(`avc1`, `avc3`) and AAC-LC (`mp4a.40.2`; HE-AAC as its core) in
`video/mp4`, `audio/mp4` and `audio/aac`, which is what YouTube serves
through MSE to a browser without VP9, AV1 and Opus, up to 1080p at 60
pictures a second (above that it has only the other two), and what a GPU of the RX 580's
generation decodes; H.265 (`hvc1`, `hev1`, Main and Main 10) on a
device's video decoder when it takes it, else on the CPU
(std.h265.decode, below).

The Mlx side (port/mlx/media.mlx, `mlxweb_media_*` and `mlxweb_audio_*`)
is std.mp4 (the demuxer: a whole file's sample tables with seeking, or
an initialization segment and media segments with the samples of each
`moof`), std.aac (the decoder, 1024 float samples per channel and block),
std.h264 (parameter sets, slice headers, picture order counts, the
reference marking and the decoded picture buffer: what a decoder that
takes whole pictures, the GPU's through std.vulkan's video extensions,
needs per access unit) and std.audio (a playback stream on MLX Audio
over its MLXIPC channel: `writeSome` hands over what the server asks for
and waits no longer than it is told).

The desktop's media controls see Voyager as an MPRIS player on MLXIPC:
port/mlx/mediasession.mlx owns `org.mpris.MediaPlayer2.voyager` and
answers the Properties, Player and root interfaces in MLXIPC's own
format (std.ipc; the bus carries them to the top bar, a D-Bus client),
and `MediaSessionMlx` (port/platform/mlx) tells it what plays from
WebCore's media sessions (the pages' managers' current session and its
NowPlayingInfo: the title, duration, position, whether it seeks; the
embedder registers its pages) and polls it from the main thread for the
controls' commands, which go to the session as remote control commands
(play, pause, toggle, stop, next, previous, seek) that the media
element carries out; Raise shows the tab that plays (the engine's
`raised` poll, as `opened`). A player that stopped leaves the bus after
half a minute. With ENABLE_MEDIA_SESSION on, a page's MediaSession
(navigator.mediaSession: YouTube's title, artist and artwork, its
nexttrack and previoustrack handlers, which CanGoNext and
CanGoPrevious tell) is what the controls show and command; without
one, the title is the document's. The artwork WebCore loaded (or the
page's icon) is written once per track as a PNG under
`$XDG_RUNTIME_DIR` (`mlxweb_media_session_cover`: voyager-cover-PID-N.png,
the one before deleted, the last on close) and told as a file://
mpris:artUrl, the form the top bar's popup shows.

A video or audio element's `controls` are WebKit's modern media
controls: RenderThemeMlx gives WebCore their script and style sheet
from the user agent bundles the build makes of
Modules/modern-media-controls, and their icons from files (the
directory `MLX_WEBKIT_MEDIA_ICONS` names, else the source tree's
`images/adwaita` under the working directory, else
`/usr/share/mlx/voyager/media-controls`).
`tools/check_mpris.sh` runs the player on synapse against dbus-send,
gdbus and dbus-monitor (the properties, the commands, the signals).

A page asks what plays in three ways, and all three have the same
answer: `MediaSource.isTypeSupported` and `canPlayType`
(`supportsCodec`), and `navigator.mediaCapabilities.decodingInfo`, which
YouTube decides by: it needs the setting, which the embedder has to turn
on (`setMediaCapabilitiesEnabled`: off in WebCore), and a factory of the
engine's
(`MediaPlayerPrivateMlx::registerMediaCapabilities`, from
`MlxProfile::open`), without which everything is "not supported" and no
video is ever loaded. YouTube asks for av01 up to 2160p60 (no), then for avc1
from 144p to 1080p60 (yes, smooth), and sends that. The managed media
source (`ManagedMediaSource`, on by WebCore's default) plays too, with its
`startstreaming` and `endstreaming`. Encrypted media is off:
`navigator.requestMediaKeySystemAccess` is not there.

A plain file is loaded whole through the player's resource loader
(WebCore's MediaResourceLoader over the port's loader strategy) and
demuxed, before its first picture: a large one starts late, and one whose
answer ends early is a network error, not the part that came. Its samples
come from the sample tables, or, when it is fragmented, from the list of
its fragments (`mlxweb_media_next_sample` for both). A media source's
samples come from its source buffers; its duration is the page's, else the
initialization segment's (the track's, or `mehd`), else there is none
(Infinity), and it grows with what is appended behind it. Every
initialization segment of a source buffer is read, also in the middle of
an append (`nextInitialization`), and its codec data
(`MediaTrackConfigurationMlx`) goes with its own samples: the first
picture of another quality brings its parameter sets and its size with
it, without a seek, and the element's `resize` comes as it is shown.

Sound runs on a thread of the player's: it decodes the next audio sample
and hands it to MLX Audio, which paces it; the frames handed over, less
the stream's latency, are the clock the video follows and `currentTime()`
reports (without an audio track, or once it has ended, the time since
play; where nothing more is buffered the clock stands). Nothing waits for
the sound server: a stream is opened by a thread of its own
(`AudioOpening`), the first one waited for a second at most, then the clock
goes by the time and the sound joins in when the stream is there; a server
that takes nothing for two seconds is let go of, and asked again five
seconds later. The thread that shows the page joins the sound's when a
player ends, so a server that stands still stood the browser still before.
After a seek the
first picture and the first sound begin together. The clock never waits
for the picture. Decoding that is behind works ahead of the clock by what
its pictures come out late (`VideoDecoding::lead`, half a second at
most), leaves out the pictures no other needs, goes on at a later key
picture when it is more than half a second behind and one is there, and
shows a late picture when none after it is due yet: a machine that is too
slow shows fewer pictures, never a frozen one. Of a page that is hidden a
picture a second is read (`setPageIsVisible`; all of them once the page has
drawn the video on a canvas, as WebCore wants it), and Voyager's tabs behind
are hidden pages (`engineSelect`: `document.hidden`, `visibilitychange`,
animation frames that rest). `getVideoPlaybackQuality` and
`requestVideoFrameCallback` tell what was shown and dropped. Video
runs on a thread of its own too: the samples go through std.h264's
picture order as they come (one picture ahead) and are decoded by the
GPU's video decoder (`mlxweb_video_*`: std.gpu.video over
std.vulkan's VK_KHR_video_decode_h264, on the first driver whose device
has a video decode queue; RADV's UVD on the RX 580, which RADV
offers only with `RADV_EXPERIMENTAL=video_decode` in the environment,
as UVD's decoding stays experimental there: `openCard` sets it before it
opens the driver, unless the environment has it. Mesa before 26 knows the
setting as `RADV_PERFTEST=video_decode`, which newer ones warn about: it
is tried only when the first left a RADV device without a decoder, and
taken back. VCN's is on by itself since Mesa 24.2. The driver, its device
and the context are opened once, at the first player that needs them, and
shared by all players of the process (`Card`, a lock round each decode
and each read back; each player has its own video session); they are kept
until the process ends, and opened anew only after the device was lost
and its last player has gone): each picture's slices go to a
Vulkan video session, the decoded picture buffer is one layered image,
every picture is read back after its decode (NV12 into a buffer of the
device's) and every frame due is converted to BGRA by std.gpu's nv12
kernel, read back and, at its presentation time (the sample's, by the
slot it was decoded into; a seek drops the frame waiting), handed to
the layer as a NativeImage (`CoordinatedPlatformLayerBufferNativeImage`),
also kept for `paint`.
The GPU's decoder is checked before it is trusted: the first six
pictures of each new size that are not of one colour are decoded by the
CPU too and compared (`beginCheck`, `comparePicture`: every seventh pixel
of every fifth row, one in a hundred may differ), as a driver may decode
wrongly, or nothing, without a call that fails. When they differ, when a
Vulkan call fails, or a picture is not read back, the CPU's decoder goes
on from the last key picture (`videoUseCpu`, the player's `sinceSync`)
and the trace says what happened: the step, its VkResult or the reason.
A player that does not play keeps its two threads, its decoder (on the
card: video memory, and one of the few decoder handles the kernel has), its
pictures and its stream on MLX Audio, to go on at once, but only the three
that stood still last do (`idleLimit`). The others are parked: their
threads end with all that is theirs, the last picture stays on show, and
play() or a seek begins again from the key picture before the time
(`park`, `unpark`, `goTo`). A page with many videos, or one that drops
video elements which JavaScript or WebCore still holds, costs three
decoders, not one each. What such an element was given of a media source
stays in memory with it, about twice its bytes, until the page is left.
That WebCore holds dropped elements at all is a fault of mlx-cc before
CODEGEN_EPOCH 189 (a `return;` in a destructor's body leaves the members
undestroyed: `tools/check_voyager_players.sh collected`).
Without a decoding device the pictures are decoded on the CPU by
std.h264.decode (below), into the same slots, converted to BGRA with the
same matrix (std.gpu.video's `streamColour` and `convertI420`) and shown
the same way; `MLX_VIDEO_DECODER=cpu` takes the CPU's even with a
device, `MLX_VIDEO_DECODER=gpu` the GPU's only (without a device the
video's box is then black: a black frame of its size handed to the
layer, and the frames are counted). `examples/vulkan-decode` decodes a
file on the device alone.

std.h264.decode (std/src/h264/decode.mlx, with std/src/h264/bits.mlx and
the tables of std/src/h264/tables.mlx) decodes the pictures std.h264
starts, slice by slice: CAVLC and CABAC, I, P and B slices (every
macroblock and sub-macroblock type, direct prediction spatial and
temporal, B_Skip), intra 4x4, 8x8 and 16x16 prediction, the 4x4 and 8x8
transforms with scaling matrices, weighted prediction explicit and
implicit, the deblocking filter; Baseline, Main and High profile 4:2:0
8-bit frames (field pictures and MBAFF are refused). It decodes the ITU's
conformance streams of those profiles bit-exact (BA*, CABA*, CANL, CAPCM,
CAQP, CAWP, CVWP, CVBS, CVSE, MIDR, MPS, MR1, NRF, SVA), and x264's High
profile streams (8x8 transform, pyramid B, temporal direct, weighted
P/B, slices) as ffmpeg does; tests/422_h264_cpu_decode_runtime.mlx
checks test.mp4's output. A slice that cannot be decoded leaves its
macroblocks concealed (the first reference's samples, or grey) and the
picture's other slices decoded. The player decodes several pictures at
once on std.task's threads (std.h264.decode's `Pool`, frame threading:
one for each processor but the caller's, at most 16, or
`MLX_VIDEO_THREADS`; `MLX_TASK_WORKERS` is how many threads the pool
has): the caller's thread reads each picture's slice headers and builds
its reference lists, a worker decodes it (or the caller, while it waits
and enough others are left for the workers), its motion compensation waiting for the rows of a reference
still being decoded (each picture's rows are filtered and published as
they are done) and its direct prediction for the colocated motion; a slot
is written again only when the pictures reading it are done, and
pictures given out wait in the pool, their slots held by std.h264
(`holdOutputs`), until decoded (`mlxweb_video_next_output`). On one
thread 320x240 decodes at about 180 pictures a second and 1080p High at
about 7; four processors decode 1080p about three times as fast, and the
pool grows with the processors. Of noisy video, the dearest there is, a
picture of 640x360 costs 20 ms of one processor's time, of 854x480 38 ms,
of 1280x720 91 ms, its conversion to BGRA 1.6, 3.3 and 7.7 ms of it; of
video that mostly stands still 640x360 costs 9 ms (whole-sample vectors
are copied).

std.h265.decode (std/src/h265/decode.mlx, with the standard's tables in
std/src/h265/tables.mlx) decodes the pictures std.h265 starts the same
way: the Main and Main 10 profiles
(4:2:0 and 4:0:0, 8 to 10 bits, every picture size the levels allow, to
8192x4320), I, P and B slices, slice segments dependent and not, tiles
and wavefront substreams, the coding quadtree with CABAC, intra
prediction (planar, DC, the 33 angles, the reference substitution and
smoothing, constrained intra), inter prediction (merge with spatial,
temporal, combined and zero candidates, the parallel merge level, AMVP,
temporal motion vectors from the collocated picture, the 8-tap and
4-tap interpolation, weighted prediction default and explicit),
asymmetric partitions, PCM, transform skip, lossless coding units,
scaling lists, sign data hiding, the DST and the inverse transforms to
32x32, the deblocking filter and SAO. It decodes the 143 streams of the
ITU's HEVC_v1 conformance suite that are Main or Main 10 (AMP, AMVP,
CAINIT, CIP, CONFWIN, DBLK, DELTAQP, DSLICE, ENTP, EXT, FILLER, HRD,
INITQP, IPRED, ipcm, LS, LTRPSPS, MAXBINS, MERGE, MVCLIP, MVDL1ZERO,
MVEDGE, NoOutPrior, NUT, OPFLAG, PMERGE, POC, PPS, PS, RAP, RPLM, RPS,
RQT, SAO, SAODBLK, SDH, SLICES, SLIST, SLPPLP, STRUCT, TILES, TMVP,
TSCL, TSKIP, TSUNEQBD, TUSIZE, VPSID, VPSSPSPPS, WP, WPP) bit-exact,
the yuv MD5s they come with; tests/424_h265_cpu_decode_runtime.mlx
checks a Main 10 stream's output. Samples are 16-bit whatever the
depth; `planes8` rounds them to 8 bits for the player's conversion.
The loop filters run a CTB row behind the decoding (the row below's
intra prediction reads the unfiltered samples), SAO a row behind the
deblocking, so that a picture's rows are final as it goes (with tiles,
at its end). Its `Pool` is std.h264.decode's design: the caller's
thread reads the slice segment headers and builds the reference lists,
a worker decodes the picture, waiting for the reference rows its motion
compensation reads and for the collocated picture's motion rows. One
thread decodes x265's 1080p at about 7 pictures a second, three about
12.
`MLX_TRACE_MEDIA=1` traces the players on standard error ("media: ..."):
the codecs and capabilities a page asks about, loads, tracks, new
initialization segments, ready and network states, play, pause, seeks,
the decoder opened and on which device ("video decoder opened (the GPU's,
AMD Radeon RX 580 ...)"), what it has to say ("video decoder: the GPU's
first pictures are right ...", or what failed and "the CPU's decoder from
here on"), every 120 pictures how many were shown, dropped and broken,
where the clock is and what a picture costs, players parked, a sound
server that does not answer, and the end.
tools/check_voyager.sh's scenario 26 plays WebKit's test.mp4 (6 s of
H.264 with a silent AAC track) by itself in Voyager
(projects/voyager/tests/media.html: the page turns green on `playing`,
blue on `ended`, and tells the end's time in its title; its H.265
twin, hevc.html, plays a small hvc1 file decoded by std.h265.decode).
Two pages play through media sources, with segments their own script
makes (tests/mse.js: H.264 and AAC in fragmented MP4 whose every picture
says its second and its number, so that the page checks the picture on
the screen against the clock): mse.html starts an hour into a video of
two, pauses, seeks within the buffer and out of it, changes the size with
the next segment and by replacing the buffer, comes to the end, plays a
second video on the same element and another element beside it;
msepages.html puts another video in the place of the one playing at a
click, plays one in a second tab while the first goes on, comes back, and
is left while it plays. A third, mseplayers.html, has several players at
once: six that start and stop, then stand and are parked, seeks during
seeks, a source buffer taken away as it is read, a duration that grows,
videos without sound, sound without a video, a source without an end, and
the segments as one fragmented file.
Scenario 27 types into two text areas and presses Backspace in each
(edit.html): the typing style copies the computed font-family, which
must hold no null family (the CSS value pool's key). The top area's is a
generic family, whose names are WebCore's name tables, which
`MlxPlatformStrategies::initialize` sets up as WebKit's process warming
does (`ProcessWarming::initializeNames`; without them `sans-serif` was
a null string: Google's search box); the bottom one's is
`-webkit-body`, the page settings' standard family, which Voyager's
engine sets with the other generic families' to Fontconfig's aliases
(`serif`, `sans-serif`, `monospace`, ...: what the port's FontCache gives
them anyway; WebCore's defaults are empty, and an empty standard family
was a null string: YouTube's search box).

On a machine with a video decoder (RADV's RX 580: Voyager asks RADV for
it, see above; vulkaninfo and vulkan-decode need
`RADV_EXPERIMENTAL=video_decode` exported), the stack is tried bottom up:

    vulkaninfo | grep VK_KHR_video_decode_h264      # the extension is there
    ./mlx build examples
    mlx-out/bin/vulkan-decode --trace projects/webkit/upstream/Tools/TestWebKitAPI/Resources/test.mp4 out.png 50
    ffmpeg -i some.mp4 -c:v libx265 -tag:v hvc1 hevc.mp4  # an H.265 file (any)
    mlx-out/bin/vulkan-decode --trace hevc.mp4 hevc.png 50 # VK_KHR_video_decode_h265
    ./mlx build webkit-mlx-voyager
    tools/check_voyager.sh                          # scenario 26 among them

(The RX 580 decodes test.mp4's 182 pictures without a failure at 236
frames a second, 9 DPB slots of 17, the colour conversion on the GPU.)

then a page with a video (a file: URL of test.mp4, then YouTube): the
top bar shows the player (title, artist and cover from YouTube's
MediaSession), its buttons play, pause, skip and seek, Raise shows the
tab. Without the extension the CPU decodes the pictures
(std.h264.decode, above).

When YouTube shows its page and no picture, the trace tells whose turn it
was: after "media: load a media source" come "source track 1: H.264 video"
and "source track 2: AAC audio" as soon as the stream server sends a video.
Where nothing comes after it, the server sent none: it answers with 200 and
a hundred bytes, again and again (`MLX_NETWORK_TRACE=1` shows the POSTs to
googlevideo.com), when it takes the address for a robot's, and other
browsers at that address get the same.
Seeking resets the decoders, the demuxer's cursors (to the sync sample
before the time) and the clock; a media source's seek waits for its
buffers (`waitForTarget`) and re-enqueues from the time.

### Crashes

A fault on any of Voyager's threads is reported by std.crash
(projects/voyager/library.mlx installs it): on standard error, and in
`~/.local/state/mlx/crashes.log`. What stands between a fault and its
report in this program:

- **JavaScriptCore's handler** (WTF's Signals.cpp, for WebAssembly's
  traps) is installed after std.crash's and called first for every
  SIGSEGV. It hands on what is not its own, with every signal blocked,
  and asks for no signal stack: mlxlibc's `sigaction` leaves the stack to
  a handler that replaces one with it, and std.crash takes the signals
  back at its first step, so that a fault inside the report is reported
  too instead of ending the process.
- **Every thread has a stack for its faults**, so that a recursion
  without end is one: the main thread std.crash's, WebKit's, the GPU
  driver's and every library's threads mlxlibc's (its pthreads, 8 MiB
  and a guard page each unless they ask for another size), the decoders'
  workers std.thread's.
- **The order.** The reason, the registers and what the program was
  doing are written first, then the frames: naming them takes seconds
  with Voyager's symbols, and what ends the process meanwhile takes only
  the names.
- **A graphics driver keeps no frame pointers.** A fault in it is named
  by its first frame, the library and the offset in it
  (`libvulkan_radeon.so+0x...`); what called it may be missing.

Voyager ends by `_exit` (engine.cpp's main) once the profile is written:
exit()'s handlers and the static destructors would take apart pages, the
graphics library and the driver under the threads that still use them.

    tools/check_crash_silent.sh              # each way a fault went without a report
    tools/check_voyager_players.sh [KIND...] # players made, sought and dropped while they decode

### One process first

**Recommendation: the first runnable milestones embed WebCore in
Voyager's process, as WebKitLegacy did (single process); WebKit2's
processes come later, if at all before Lattice.**

- WebKit2 (Source/WebKit) is a port of its own again: process launching,
  IPC connections and shared memory, a UI process API (WPE's and GTK's
  are GObject), a drawing area and a compositor (DrawingAreaCoordinated
  Graphics and its accelerated surface: GL), the network process whose
  data tasks exist only for soup and curl (we would write
  NetworkDataTaskMlx, NetworkSessionMlx, the cache), and a WebProcess
  that must reach all of WebCore's platform code too. All of that before
  the first pixel.
- A single process needs WebCore's client interfaces only: a `Page`
  made with a `PageConfiguration` of the port's clients
  (`ChromeClient`, `LocalFrameLoaderClient`, `EditorClient`,
  `ProgressTrackerClient`, `ContextMenuClient`, the platform strategies;
  `loader/EmptyClients.cpp` is WebKit's own set of empty ones to start
  from), a `LocalFrameView` to lay out and paint, and the loader strategy
  above. WebKitLegacy is not in the tarball, so this embedding is the
  port's own (projects/webkit/port/embed, a small C API Voyager calls).
- The C++ to Mlx translator will translate WebCore whichever way it is
  embedded; a single process gives it less of WebKit to translate.
- What is given up: process isolation of web content (a crash or an
  exploit takes Voyager), parallel tabs. Acceptable for the bootstrap;
  Voyager can run one WebCore process per tab of its own (std.spawn,
  Wayland subsurfaces) before WebKit2 is ever needed.

### The Mlx side

The port's C++ reaches std through `export` functions with the C ABI.
Most belong in the port's Mlx plugin (projects/webkit/port/mlx,
`libmlxwebport.so`), which imports std.http, std.png, std.mp4, std.aac,
std.h264, std.audio and the others and
exports what the port's C++ needs in its shapes (a decoder object with
`append`/`frame` functions, an HTTP request with callbacks): std's own
APIs are Mlx slices and structs, not C. Rules of exports apply: an
exported function cannot be called from Mlx (a `pub fn` and an `export`
beside it), its arena lives until it returns (state on the heap, no
slices of locals that escape), and callbacks into C++ are C
function pointers with a context pointer, called on the main thread
(through `RunLoop::dispatch`) or on the I/O thread when the C++ side says
it is thread-safe. The plugin's exports have mapped arenas, not
`--stack-arena`'s 64 KB of the caller's stack: the first font match reads
std.fontconfig's fonts and cache in one call, with more aggregates than
that holds. (The loops over pixels are a library of
their own for the same reason the other way round, `libmlxpixels.so`:
called for a few hundred pixels, they would spend their time on mapping
arenas.) Its C header, `port/MlxWebPort.h`, is made by mlx-cheaders of
port/mlx/api/MlxWebPort.mlx into the port's generated directory
(`webkit-mlx-port-headers`), as every C header of the repository is.

### On brixOS

The port's C++ is target-neutral: mlx-cc's objects call the C library,
and mlxlibc answers them on brixOS's native interface. So the programs
run on brixOS from the host's objects and archives, linked again
(`./mlx build webkit-brix`, projects/webkit/build.mlx's `Link`):
wtf-runloop, jsc and Voyager name the image's loader
(`/system/programs/libmlxc.so.1`) as their interpreter and the libraries
in Mlx built for brixOS (`./mlx build brix-libraries`, mlx-out/lib/brix:
libmlxwebport.so, libmlxpixels.so and libvoyager.so among them) by their sonames, found
through the run path `$ORIGIN/lib` or in the loader's own directory.
They go to mlx-out/webkit/brix/bin without their symbol table (Voyager:
690 MB instead of 1.6 GB), and the same links with it to
mlx-out/webkit/brix/symbols, which stay on the host: the addresses of a
crash report from brixOS are names there. Nothing of WebKit is compiled
a second time. mlx-ld gives both the same build id (a hash of the bytes
before the symbol table), which every crash report of the program says
after its frames (`voyager build-id 8ecc...`, also when the report
failed naming them); `mlx-name-frames
REPORT` (`./mlx build mlx-name-frames`) names the report's
voyager+0xOFFSET frames from the twin in mlx-out/webkit/brix/symbols
that says the same id, demangled, with where each function was defined.

tools/check_brix_webkit.sh runs them in QEMU (not yet one of
tools/brix_checks.expected's): wtf-runloop, in the boot archive, prints
what it prints on the host, without a call of the Linux layer. bmalloc
and WTF seed from /dev/urandom, which mlxlibc gives foreign software on
brixOS as the kernel's Linux layer gives Linux programs their paths
(/dev, /tmp, /etc's accounts and names: sys_calls.brixos.mlx's `named`),
its reads random_fill's. jsc (185 MB) comes onto a brixfs disk by wget
and tar and loads with its lib/. It stopped in every script in
sanitizeStackForVMImpl, writing at 0x800000, while the main thread's
stack bounds were not known (pthread_getattr_np read /proc/self/maps,
which brixOS has not); they now come from the kernel's memory_region
(tools/check_brix_libc.sh). Run again on a processor without AVX
(BRIX_WEBKIT_CPU=max,-avx,-avx2,-fma,-f16c: AVX below), eight of the
nine scripts print what they print on the host, intl.js with
mlx-unicode's cldr.dat in jsc's archive. wasm.js's out-of-bounds
accesses were no traps: mlxlibc's mprotect did nothing and mmap's
PROT_NONE was memory like any other (the kernel's pages are always
readable and writable), so a wasm memory's guard did not fault. They are
memory_map's reservations now (sys_calls.brixos.mlx's `protect`; the
PROT_NONE case of check_brix_libc.sh): a touch faults at its address,
and JavaScriptCore's fault handler makes it the RuntimeError it is on
the host. Its SIMD part wants AVX (without it JavaScriptCore turns
wasm's SIMD off: "CompileError: ... wasm-simd is not enabled"), whose
state brixOS's kernel now keeps (AVX below): on QEMU's max, the check's
default, all nine scripts print what they print on the host, wasm.js's
SIMD part included.

Voyager runs on brixOS in QEMU: tools/brix_voyager_disk.sh puts it, its
ten libraries and mlx-unicode's cldr.dat on a brixfs disk (fetched by
wget, unpacked by tar, checked by sha256sum in brixOS), and
tools/brix_voyager_shots.sh boots the build's image to the desktop,
starts Voyager (from that disk by the serial shell at first; from the
image's Voyager.app by the launcher now, below) on the CPU compositor
with its trace, the network's and the page's console (VOYAGER_TRACE:
WebKit's "URL:LINE:COLUMN: CONSOLE ..." lines), and dumps the screen as
PNG while it opens https://github.com/malkmusl/mlx-lang (the default), and
twelve lines further down once it loaded. The page's requests go out by
std.http and std.tls on brixOS's sockets, it loads in 1 to 3 minutes
under TCG and is painted: the repository's view, its files under the
About of GitHub's narrow layout. What it took: std.turns keeps no plugin
export's per-call arena as the program's (std.live read it after its
unmap); std.live's bus path is read into pages of its own, not into
--stack-arena's 64 KiB; mlxlibc's O_NONBLOCK (sys_calls.brixos.mlx's
nonBlocking: the native read waits, and Voyager drains its wake-up pipe
until EAGAIN); std.crash names frames in the loader's libraries
(r_debug's list); and mlx-unicode's CLDR data beside Voyager's lib/,
found by the loader's path of libmlxunicode.so.1 (dladdr; brixOS has no
/proc/self/maps). Without it JavaScriptCore's Intl constructors threw
("TypeError: failed to initialize DateTimeFormat"), GitHub's React part
failed in its render (the console's "CONSOLE ERROR React Router caught
the following error during render") and its repository view said
"Unable to load page" under its tabs, although every request was
answered 200 (on the host too, MLX_UNICODE_DATA naming no file).

The image ships Voyager.app (projects/desktop/apps), so the top bar
names Voyager's window "Voyager" and the dock shows its icon. Where
WebKit's tree is, `./mlx build brix` makes the bundle whole in the boot
image (build.mlx's brixImages): /system/share/apps/Voyager.app holds
voyager, the ten libraries in lib/ and cldr.dat in share/mlx-unicode/,
the same layout as the disk's voyager/, so $ORIGIN/lib finds the
libraries and libmlxunicode.so.1 finds ../share/mlx-unicode/cldr.dat
from its own directory. brixOS boots to a desktop with a web browser
from one file, mlx-out/bin/brix/brix.img (Multiboot) or
mlx-out/bin/brix/esp/EFI/BOOT/BOOTX64.EFI (UEFI), no disk: the archive
is 164 MiB with brix-image's packing (raw deflate, std.flate; Voyager's
656 MiB in 124), beyond the room below the kernel's arena, so it lies
from 144 MiB on (projects/brix/README.md). The kernel unpacks
voyager into pages of its own where it is first started, in 15 to 17
seconds under TCG; from the launcher's Enter to the start page took 25
to 32 seconds in QEMU, and Voyager 1.4 GiB of memory by then. The
launcher and the dock start the bundle's own program,
/system/share/apps/Voyager.app/voyager, by that path, from
which the loader takes $ORIGIN (projects/desktop/shared/apps.mlx's
bundleCommand). A bundle's program in neither the bundle nor a PATH
directory is looked for on the mounted volumes as
/volumes/VOLUME/PROGRAM/PROGRAM (programOnVolumes), the layout of the
disk's voyager/voyager: the disk stays for the lean image
(mlx-out/bin/brix/brix-lean.img and esp-lean/, made without the bundle)
and for a library tried without a new image. brix_voyager_shots.sh
starts Voyager as a user does when the image has it: Super, "voyager"
typed into the launcher, Enter, then the URL into its address bar
(Ctrl+L); BRIX_VOYAGER_DISK takes the disk and the serial shell instead.
The first launcher start opened two windows: the launcher's key repeat
(std.ui.wayland.panel, the compositor's 600 ms) took Enter for a held
key while its own start of Voyager waited for the kernel, and repeated
it; the delay now counts from the end of the press's work.

Sound: the media engine plays through std.audio as on Linux, a stream on
the MLX Audio (resonance) that the session's own bus starts, which plays
its mix to the kernel's sound output (/devices/sound/N), all without the
Linux layer. tools/check_brix_voyager_sound.sh shows it in QEMU, in a
person's session: a video of four seconds plays (tests/tone.html), and
its 440 Hz are in what a USB sound card got.

AVX: JavaScriptCore uses AVX where CPUID's AVX bit says so, without
looking at OSXSAVE (MacroAssemblerX86_64::collectCPUFeatures), and
YARR's SIMD searches are AVX. While brixOS's kernel kept a thread's SSE
registers alone (FXSAVE and FXRSTOR in the trap path) and never turned
AVX's state on, the first such regular expression ended Voyager with an
illegal instruction on a processor with AVX (QEMU's max, any recent
machine), and both scripts ran on max,-avx,-avx2,-fma,-f16c. The kernel
now keeps x87, SSE and AVX state by XSAVE (CR4.OSXSAVE, XCR0; its boot
line "x87, SSE and AVX state by XSAVE, 832 bytes a thread" on max;
projects/brix/README.md), also in the copies of a thread's registers
(events, the Linux layer's signal frames), and both scripts run on max,
their default: check_brix_webkit.sh's nine scripts print what they print
on the host, and Voyager loads the repository in about a minute and
shows it, its files and projects/voyager's tree (brix_voyager_shots.sh's
URL), with no call of the Linux layer. BRIX_WEBKIT_CPU and
BRIX_VOYAGER_CPU set to max,-avx,-avx2,-fma,-f16c still try a processor
without AVX.

## Milestones

| | Milestone | Done when | Check |
|---|---|---|---|
| M1 | JavaScriptCore on mlxlibc, no glibc | jsc's scripts print what the glibc-linked jsc prints, nothing of glibc mapped | tools/check_jsc_mlxlibc.sh (done) |
| M2 | WebCore compiles and links for PlatformMlx | `./mlx build webkit-webcore` makes libPAL.a and libWebCore.a with the configuration above; a program linking WebCore, JavaScriptCore, WTF, bmalloc, Skia and the port's sources on mlxlibc links with no undefined symbol | a link check: `nm -u` against mlxlibc, mlxlibcpp, mlx-unicode and the port plugin is empty |
| M3 | A page loaded and laid out headless | `mlx-out/webkit/bin/webcore-dump FILE.html` makes a Page with the port's clients, loads a `file:` or `data:` URL, lays it out at 800x600 and prints `externalRepresentation()` (rendering/RenderTreeAsText.cpp: DumpRenderTree's render tree) | render trees of LayoutTests pages that use the Ahem font (metrics independent of the system's fonts) compared with LayoutTests' `-expected.txt` of WebKit's repository at 2.54.1's revision (`platform/wpe` and `platform/glib` baselines first), and with a WPE build's WebKitTestRunner where one can be built |
| M4 | Painting into a buffer | the same program paints the view into a Skia raster surface and writes a PNG (std.png); images decoded by the port's decoders | pixel tests: reference PNGs of simple pages (Ahem text, boxes, borders, gradients, images) within a small tolerance |
| M5 | A Voyager window | Voyager shows a page on our compositor (wl_shm buffers of std/src/wayland's client), scrolls, follows links, takes keys and the mouse (focus, text fields, selection), copies and pastes | a scripted session (key and pointer events through the compositor's test interface) and a screenshot compared |
| M6 | The network | http and https pages load (std.http, std.tls with std.x509's chain checks), redirects, cookies, caching headers, forms, `fetch` and XHR, WebSockets | tools/check_webkit_mlx_network.sh: a local std.http server's pages over http and https (done); real sites by hand |
| M7 | Storage and the rest of a browser's basics | local storage, IndexedDB (mlx-sqlite3), the HTTP cache on disk, WebCrypto (`crypto/mlx`), downloads, file uploads (std.fs) | WebKit's LayoutTests of those areas that run in a single process: tools/check_webkit_mlx_storage.sh and check_webkit_mlx_crypto.sh, the network check's downloads and uploads, check_voyager.sh's (done, both parts) |
| M8 and on | Beyond the bootstrap | composited layers on the CPU (scrolling, animations), the JIT, media (MP4, AAC, H.264 and MSE over std.mp4, std.aac, std.h264, std.audio, the pictures decoded by the GPU through std.gpu.video: the media part), WebGL (ANGLE on std.gpu's Vulkan), accessibility (AT-SPI over std.dbus), processes per tab | composited layers: tools/check_webkit_mlx_compositing.sh, check_webkit_mlx_paint.sh's composited pages, check_voyager.sh's scenarios 22 and 23 (part 1 done); WebGL: tools/check_mlx_vulkan.sh, check_webkit_mlx_webgl.sh, check_webkit_mlx_paint.sh's WebGL pages, check_voyager.sh's scenario 24 (part 2 done); the JIT: tools/check_jsc_mlxlibc.sh's scripts and bench.js (part 5 done: the LLInt in assembly, Baseline and DFG; part 6 done: the CSS selector JIT, the FTL, WebAssembly) |

M2 waits mostly on mlx-cc's C++ (WEBCORE.md: 35 of 52 sampled files
compile); the port's sources for M2 can be written beside it, since each
compiles alone.

## What is retired, and when

The C API layers of compiler/libc and the WPE targets were made for the
WPE plan. They go when PlatformMlx does what they did, not before:

| | Made for | Retired at | Because |
|---|---|---|---|
| `webkit-wpe-*` targets, `config.WPE`, lists/`*-wpe*`, lists/jsc-glib*, tests/wtf-wpe.cpp, tests/jsc-glib.c, tests/wpe.js, tools/check_wpe_wtf.sh, tools/check_wpe_jsc.sh | WTF, JavaScriptCore and WebCore of WPE | M2 | WTF and JavaScriptCore run on mlxlibc (M1), WebCore builds for PlatformMlx (M2). The generators stay (PlatformMlx's derived sources are made by them; tools/check_webcore_generators.sh compares with the Mlx port's feature defines) |
| compiler/libc/glib (mlx-glib) | WTF's GLib loop, WebCore's GIO, the GObject API | M2, with the WPE targets | No GLib anywhere in PlatformMlx (libpulse-mainloop-glib binds the system's GLib, not mlx-glib) |
| compiler/libc/soup (mlx-soup) | WebCore's and NetworkProcess's soup code | M2 (WebCore no longer compiles soup code); its HTTP is std.http's, which M6 uses directly | |
| compiler/libc/png, jpeg, webp (libpng, libjpeg, libwebp) | WebCore's decoders, Skia's codecs | M4 | the port's decoders and encoders call std.png, std.jpeg, std.webp; Skia is built without codecs |
| compiler/libc/lcms2 | WebCore's decoders (USE_LCMS) | M4 | colour management in the port's decoders (std.colorprofile) |
| compiler/libc/gcrypt, compiler/libc/tasn1 | WebCrypto, PAL's digests | M2 for PAL's digests (CryptoDigestMlx), M7 for WebCrypto (`crypto/mlx`): retired, nothing of the Mlx port's build uses them | std.crypto, std.aes, std.asn1, std.random |
| compiler/libc/freetype | Skia's typefaces | after M5, with the port's `SkTypeface` over std.truetype | |
| compiler/libc/harfbuzz | WebCore's Skia text code, hb-icu | after M5, if the shaping replacement meets the open point below | |
| Fontconfig (no C layer was made; std.fontconfig is Mlx) | FontCacheSkia | never needed: `FontCacheMlx.cpp` calls std.fontconfig from M3 | |
| compiler/libc/sqlite3 | WebCore's SQLite wrapper | stays for the WebKit stage | SQLiteDatabase.h is shared by all storage code |
| compiler/libc/xml2 | XMLDocumentParserLibxml2 | stays for the WebKit stage | XMLDocumentParser.h includes libxml2 |
| compiler/libc/zlib | ZStream, WebSocket deflate, WOFF, ANGLE | stays for the WebKit stage | WebKit's files call zlib |
| compiler/libc/icu (mlx-unicode) | ICU everywhere | stays: it is the port's ICU | |
| compiler/libc/pulse, compiler/libc/pipewire | MLX Audio's and MLX Capture's client libraries | not the port's to retire | WebKit's media (M8) uses std.audio directly |
| ANGLE (`webkit-angle`) | WebGL | stays: it is the port's WebGL since M8, on its Vulkan backend over libmlxvulkan.so; the GL backend over the system's EGL and GL libraries is retired with it (lists/angle.txt has no GL backend, no `USE_SYSTEM_EGL`) | WebKit's WebGL is ANGLE on every port |

## Open points

Where WebKit's abstractions may not be met by configuration, selection
or same-name replacement alone. Each is checked when its milestone comes;
none is solved by a patch.

- **Unknown platforms in WebCore.** WebCore was never built without a
  `PLATFORM()`: some generic files may `#error` or assume
  `PLATFORM(GTK) || PLATFORM(WPE)` for Linux behaviour. M2 finds them;
  the answer is a `USE_`/`HAVE_` that selects the generic branch, or a
  port file, else it is listed here.
- **Network headers.** Generic code that branches on `USE(SOUP)`,
  `USE(CURL)` or `USE(CFURLCONNECTION)` with no `#else` (in
  NetworkStorageSession.h, CookieStorage, the cache) would leave a port
  with neither without members or functions it needs. The port's
  `platform/network/mlx` headers supply what an include path can;
  a member declared only under one backend's `#if` cannot be added.
- **Shaping without HarfBuzz's API.** `SkiaHarfBuzzFont.h` (with
  `hb_font_t`) is part of FontPlatformData's Skia half: our shaping can
  replace ComplexTextControllerSkia.cpp, but the header keeps HarfBuzz's
  types in the build (mlx-harfbuzz's headers) as long as it is WebKit's.
- **The XML parser and SQLite** keep their C APIs (above) as long as
  their headers are WebKit's.
- **ICU's data size and speed** in WebCore's hot paths (line breaking on
  every layout) are mlx-unicode's to make fast; nothing in WebKit to
  change.
- **mlx-cc**: M2's pace is the C++ compiler's (WEBCORE.md); WebCore's
  units need 2 to 4 GB each, so they build with `-j 2` in this
  machine's memory.
- **Classes moved by their bytes in mlx-cc.** A class value moved into
  a temporary is still copied by its bytes where it is no call's result
  (a conditional branch whose own temporaries end first:
  `c ? f(String("x")) : g()`): an object pointing into itself (a Vector's
  inline buffer) would point into the dead one. The calls' results are
  made in place (epoch 8); the rest is open.
- **Absolute paths of the build tree.** jsc names
  `mlx-out/libc/libmlxc.so.1` and mlx-unicode by absolute paths of the
  checkout (mlx-cc writes no runpath); installed, they are
  /lib/mlx/libmlxc.so.1 and a library found in /lib/mlx.

What M2 found, and how the port meets it without a patch:

- **Types a port's configuration must name.** CryptoKeyRSA.h and
  CryptoKeyEC.h declare their key containers for Darwin, GCrypt and
  OpenSSL only, and WebCrypto is always compiled: the port's prefix
  header (port/MlxPrefix.h, included after WebCorePrefix.h as a CMake
  port's prefix header is) names `PlatformRSAKey`,
  `PlatformRSAKeyContainer` and `PlatformECKeyContainer` (an
  `MlxCryptoKey` of crypto/mlx's MlxCryptoUtilities.h).
  DNSResolveQueue.cpp makes its singleton of `DNSResolveQueuePlatform`,
  which only GLib's, curl's and CFNetwork's headers name: the port's
  DNSResolveQueueMlx.cpp defines its class and compiles WebKit's file
  after it (the file is skipped from its unified source).
  SharedMemory.h has a handle type only with `USE_UNIX_DOMAIN_SOCKETS`
  (GTK's and WPE's, set in config.MLX) or Darwin's and Windows'.
- **GL in the Skia sources.** GraphicsContextSkia, NativeImageSkia,
  SkiaUtilities and the others include GLContext.h, GLFence.h and
  texmap's BitmapTexture.h for their accelerated paths, compiled whatever
  the configuration: Khronos's headers (ANGLE's copy in the tree) and
  platform/graphics/texmap are on the include path, no GL library is
  linked, and PlatformDisplayMlx.cpp answers that there is no display.
- **Generic headers with a member for one backend.** The generic branch
  of NetworkStorageSession.h is enough (a session and its networking
  context); the cookie functions are the port's
  (NetworkStorageSessionMlx.cpp). FontCache.h's Skia members are kept;
  `FontSetCache`, which only FontCacheSkia.cpp defines, is the port's
  own class in FontCacheMlx.cpp.
- **Settings a generic file reads that WebKit generates for some ports
  only.** Page.cpp reads `settings().hardwareAccelerationEnabled()` for
  any Skia port, but UnifiedWebPreferences.yaml has the setting for GTK
  and the WPE platform only: the port's port/MlxSettings.yaml, read by
  webkit-settings after WebKit's preferences (webcore.mlx's
  `Derived.settings`), has it for the Mlx port, off.
- **Bundles too big for mlx-cc.** The dense JSBindings bundle of
  bindings/js (64 sources) exceeds mlx-cc's 8 GB arena: the Mlx port
  bundles bindings/js by directory (webcore.mlx, `Derived.dense`).
- **Accessibility's platform shape.** AXCoreObject's wrapper member
  exists for Cocoa, Windows, PlayStation, Haiku and ATSPI only, and
  accessibility is always compiled: config.MLX sets `WTF_PLATFORM_HAIKU`,
  the Haiku port's shape of it (an AccessibilityObjectWrapper that is a
  RefCounted nothing, which the PlayStation stubs the port compiles make;
  ChromeClient's three accessibility notification functions, which
  EmptyClients defines and the embedder will), and Pasteboard.h's
  members for GTK, WPE and Haiku: all WebKit asks PLATFORM(HAIKU) for.
- **What the link needs of the port.** Linked whole (the program's
  object, then the archives' members it needs), WebCore names functions
  a port defines that no generic file does: `PlatformKeyboardEvent::
  currentStateOfModifierKeys` and `disambiguateKeyDownEvent` (GTK's and
  libWPE's: port/platform/mlx/PlatformKeyboardEventMlx.cpp, the modifiers
  the embedder sets), `WTF::Persistence::Coder<CertificateInfo>`
  (WebCorePersistentCoders.cpp has Cocoa's, soup's and Windows' only:
  CertificateInfoMlx.cpp, the DER chain and the TLS errors in soup's
  layout), SynchronousLoaderClient's `didReceiveAuthenticationChallenge`
  and `platformBadResponseError` (soup's and curl's: a stub until M6), and
  texmap's BitmapTexture (`~BitmapTexture`, `updateContents`,
  `createSkiaBackendTexture`, which SkiaGPUAtlas names for its GL path:
  BitmapTextureMlx.cpp, stubs, as no texture is ever made
  without a display: M8's compositing paints raster tiles). Skia's src/core/SkStrikeRef.cpp, which WebKit's
  CMake list leaves out though SkFont::makeStrikeRef needs it (a shared
  libWPEWebKit tolerates the name undefined), is in lists/skia.txt. The
  sources lists/skia-skipped.txt leaves out (SkXMLParser for expat,
  SkFontConfigInterface_direct for fontconfig) and those CMake's list
  lacks (SkPathDump.cpp, GrGLAssembleWebGLInterfaceAutogen.cpp) are named
  only by archive members the program never takes (SkDOM,
  SkFontConfigInterface, SkPathOpsDebug, GrGLAssembleInterface): nothing
  to add. mlxlibc gained `inet_pton` (WebCore's IPAddress::fromString);
  the long double functions (`ldexpl` of WTF's Int128) are bound by
  mlxlibc's loader itself (compiler/libc/x87_long.mlx), which
  tools/check_webkit_mlx_port.sh counts as defined; mlx-unicode gained
  `u_strToTitle` (RenderText's `text-transform: capitalize` with a
  locale) and the `uset_` sets SmartReplace.cpp builds from patterns.
- **Binding integrity and mlx-cc's vtables.** mlx-cc's vtable pointer is
  the `_ZTV` symbol's address itself, where the Itanium ABI's points two
  slots in (`&_ZTV[2]`, past the offset to top and the type info).
  WebCore's generated bindings check a wrapped object's vtable against
  `&_ZTV[2]` (`ENABLE_BINDING_INTEGRITY`, verifyVTable) and crashed on
  XMLHttpRequest, FetchResponse and WebSocket; config.mlx sets
  `ENABLE_BINDING_INTEGRITY 0` for MLX (and JSC_ONLY) until mlx-cc lays
  vtables out as the ABI does. Open: the layout, then the define back to
  WebKit's default.
- **What M6 leaves.** A `text/plain` document crashes in
  TextDocumentParser (its fake `<meta>`'s QualifiedName is null in its
  unified unit: mlx-cc's static initialization order, to be found); the
  test server's echo answers in HTML meanwhile. A Blob is not sent over
  a WebSocket, a `fetch` with `keepalive` ends with its page, DNS
  prefetch and the
  network state notifier are stubs (their `STUB` lines). mlx-cc gaps
  M6 met and went around: two `static` functions of one name in one
  unified unit are merged silently (MlxNetwork's `tracing` renamed), and
  a `std::span<const char>` was taken as a `const char*`
  (`String::fromLatin1(span)` compiled; the loader parses bytes itself).
- **What M7's first part leaves.** IndexedDB counts no quota (the IDB
  server's space requester grants every request) and its server is never
  shut down, only drained at exit (`MlxProfile::close`). Local storage is written a
  second after a change and at a clean exit: a process killed in that
  second loses it. The HTTP cache keeps one response a key (no partial
  content, no Range requests, no stale-while-revalidate, no serving a
  stale entry when the network fails) and has no index file (the
  directory is listed at start, which a cache of many thousand entries
  would feel); a request's cache mode is the one WebCore gives, Voyager
  has no way yet to clear the cache, the cookies or the storage, nor a
  private (ephemeral) profile, though an ephemeral session already keeps
  local storage in memory. Storage events reach other pages of the
  process only (one process: Voyager's tabs).
- **What M7 leaves** (after its third part). A key of more than two
  primes works with d alone (std.crypto.rsa's CRT takes two). A gzip or
  deflate body is read whole and given decoded at its end (std.flate
  undoes a whole stream), so such a download shows no progress until
  then; a streamed body (more than 64 KiB, or of no known length) is not
  stored in the HTTP cache, and each has a thread of its own while it is
  read. A download that is no GET cannot be resumed (pausing it cancels
  it); there is no dialog to choose a name or a folder (Safari's default
  has none either). The file chooser has no previews.
- **What M8's fifth part leaves** (JavaScriptCore's JIT):
  - Half of the Wikipedia page's time was bmalloc's (libpas') allocation,
    which mlx-cc compiled without folding its configuration (about 41% of
    a profile with the LLInt; 60% of Google's): mlx-cc folds it now
    ("Memory" above), 40 times cheaper an allocation.
- **What M8's first part leaves** (composited layers on the CPU):
  - Voyager presents a frame on its window's thread, which is WebCore's
    main thread: the compositor composites, scrolls and animates on its
    own, but a long script or layout on the main thread holds the frame
    until it ends (WebKit2's compositor presents to the UI process
    itself). std.ui's window on a thread of its own, the engine's main
    thread beside it, would end that.
  - The frame clock is 60 Hz (`MLX_REFRESH_RATE`), not the output's
    (wl_output's mode, wp_presentation's feedback).
  - webcore-dump's chrome client derives from WebCore's
    EmptyChromeClient and overrides members it declares `final`
    (`attachRootGraphicsLayer`, `triggerRenderingUpdate`,
    `displayRefreshMonitorFactory` and others): mlx-cc accepts it, a
    conforming compiler would not. Voyager's is the port's own, whole
    (`MlxChromeClient`, "What a page is told of its window"); the test
    program's is to follow.
  - Overlay scrollbars are not shown (as before M8: no
    ScrollbarsControllerGeneric to fade them in, whose `create` is a
    second definition of ScrollbarsController's), though a drag of one
    scrolls; their layers' contents are drawn on the CPU
    (ScrollerCoordinatedMlx.cpp) once they show.
  - Skia under mlx-cc takes its portable paths (no vector registers):
    the port's loops in @asm (libmlxpixels.so, above) take the common
    cases. Colour filters by a matrix, cubic and mipmapped sampling and
    the blends without a stage of the port's still go
    through its floats a pixel at a time.
  - 103 of the 374 tests of compositing/ that dump a layer tree pass
    (tests/layout/compositing.txt). The others: functions of
    `internals` webcore-dump's shim does not have (its settings,
    repaint tracking, `setUsesOverlayScrollbars`), the generic
    expectations' layer sizes from macOS's fonts, tile coverage and
    visible rects (`LAYER_TREE_INCLUDES_*` WebKit2 fills), iframes'
    text in dumpAsText, and layers WebKit2's drawing area adds.
- **What M8's third part leaves** (compositing on the GPU):
  - Presenting without a copy at all: on a GPU the frame is copied by
    the device into the window's wl_shm buffer (imported as host memory),
    on a CPU's device read back. Handing the Wayland compositor the frame
    itself needs a dmabuf (linux-dmabuf: projects/desktop/compositor
    accepts one linear ARGB8888 plane) of ANGLE's framebuffer in
    exportable memory of a DRM device (VK_EXT_external_memory_dma_buf with
    DRM format modifiers; the port has no GBM, `USE_GBM` off), which
    lavapipe without a render node cannot give, so nothing here could test
    it; or a Vulkan swapchain of std.ui.gpu_canvas's
    (VK_KHR_wayland_surface), which needs ANGLE's image and std.ui's
    device to meet (std.vulkan's instance is not ANGLE's) and the page its
    own wl_subsurface, which std.ui's panel does not make yet. The direct
    copy is waited for on the main thread (the take, through the
    compositor's thread for its context); a copy into a buffer the window
    commits later would not be.
  - Images and 2D canvases are painted on the CPU and uploaded (tiles are
    Ganesh's): no GPU atlases of images, no deferred display lists, and
    2D canvases stay on the CPU (ProcessCapabilities says no accelerated
    buffers).
  - Forced dark's solid colour layers are darkened through a pointer to
    CoordinatedPlatformLayer's private `m_contentsColor` (taken in an
    explicit instantiation). A hook the port owns needs one upstream
    does not offer: the colour RenderLayerBacking gives
    `GraphicsLayer::setContentsToSolidColor` is kept privately by
    `GraphicsLayerCoordinated` (a `final` class, so no port subclass from
    the layer factory), by `CoordinatedPlatformLayer` (whose setter is
    public, no getter; its client is told only that something changed)
    and by `TextureMapperLayer` (setter only); the colour is drawn by
    `TextureMapperSolidColorLayer`, inline in TextureMapperLayer.cpp, through
    `TextureMapper::drawSolidColor`, neither virtual nor the port's. A
    `contentsColor()` getter on CoordinatedPlatformLayer upstream (or a
    colour filter of the TextureMapper's, as MlxDarkModeCanvas is the
    CPU compositor's) would let the trick go.
  - `HAVE(GL_FENCE)` is off in the port's configuration (turning it on
    rebuilds WebCore whole): WebKit's `GLFence::create` gives no fence,
    so the WebGL frame's fence is the port's (an EGL fence sync); tile
    uploads need none (the compositor's own context).
- **What M8's second part leaves** (WebGL):
  - Voyager's WebGL page runs at about 38 of the display's 60 frames a
    second on lavapipe: a frame's main thread is the script and ANGLE's
    draw, the read back (about 3 ms waiting for lavapipe's fence), the
    image made (1.5 ms) and Voyager's window drawn again, its translucent
    sidebar blended (std.ui's fills, 4 ms), past the frame's 16 ms. The
    window's chrome drawn only where it changed, and the read back
    asynchronous (a pixel buffer read the frame after), would make it.
  - The Mlx compiler's shared libraries chain their symbols in one
    System V bucket (compiler/selfhost/object/elf64_dynamic.mlx); the
    loader indexes them itself. Real buckets (or a GNU hash) belong in
    the compiler, with its next canonical build.
  - On the CPU compositor the drawing buffer is still read back each
    frame and copied into a raster image (a 300x300 canvas: about 0.4 MB
    a frame); on the GPU compositor it is a shared texture.
  - WebGL runs in the web process's main thread, as WebKitLegacy had it
    (no GPU process); a context's ANGLE work, lavapipe's draws included,
    is the main thread's time.
  - vk_helpers.cpp of WebKit's ANGLE calls a computeRowDepthSkipBytes
    of seven arguments that ANGLE's own copy does not declare (WebKit's
    changes.diff); projects/webkit/port/angle/VkHelpersMlx.h, included
    before it, maps that call to the declared one. The port's `vma::`
    (no Vulkan Memory Allocator in WebKit's copy) allocates each image
    and buffer memory of its own, first fit in ANGLE's pools' blocks: no
    defragmentation, no budget.
  - The tests of fast/canvas/webgl and webgl that do not pass yet (not in
    tests/layout/webgl.txt): out-of-range draws that ANGLE's Vulkan
    backend allows with robust buffer access where the expectations
    (other backends) have INVALID_OPERATION (draw-elements-out-of-bounds,
    index-validation-with-resized-buffer, oes-element-index-uint),
    webgl-compressed-texture-size-limit's INVALID_VALUE for the expected
    INVALID_OPERATION, WEBGL_depth_texture present where the GLib
    expectation has none, the draft extensions of base vertex and base
    instance not offered (webgl-draft-extensions-flag-*), a blank line
    more in the text of pages whose canvases are inline
    (copy-tex-image-and-sub-image-2d, tex-sub-image-2d-bad-args),
    uninitialized-test past webcore-dump's minute on lavapipe,
    OffscreenCanvas and SharedArrayBuffer (off in the port), and two
    conformance tests not looked into yet: buffer-preserve-test (driven
    by requestAnimationFrame; its harness' buffered messages come out on
    the console) and conformance2's instanced-arrays (a pixel of an
    instanced draw not the expected red; the paint check's instanced
    page is drawn right).
