#!/usr/bin/env bash
# The small standard modules with the self-hosted compiler, each against
# its standard's own test vectors:
#   tests/347_base64_runtime.mlx        std.base64 (RFC 4648 section 10)
#   tests/348_md5_blake2_runtime.mlx    std.md5 (RFC 1321 A.5) and
#                                       std.blake2 (RFC 7693, the KAT)
#   tests/1042_md5_blake2_paths_runtime.mlx  both in the processor's
#                                       words and in Mlx, the same
#   tests/349_sha2_runtime.mlx          std.sha2's SHA-224 and SHA-384
#                                       (FIPS 180-4's examples)
#   tests/350_math_helpers_runtime.mlx  std.math's min, max, clamp,
#                                       absolute, sqrt and smoothstep
#   tests/447_math_inverse_runtime.mlx  std.math's sign, lerp, fmod,
#                                       hypot, the arc and hyperbolic
#                                       functions and powr
#   tests/351_random_runtime.mlx        std.random (xoshiro256**'s and
#                                       splitmix64's reference outputs)
#   tests/352_terminal_tty_runtime.mlx  std.terminal.tty on a pty of its own
#   tests/353_fs_whole_files_runtime.mlx
#                                       std.fs's whole files, folders made
#                                       on the way and executablePath
#   tests/354_xdg_runtime.mlx           std.xdg (the base directories over
#                                       environments of its own)
#   tests/411_xdg_open_runtime.mlx      std.xdg.open (default applications,
#                                       desktop entries' Exec lines)
#   tests/355_passwd_runtime.mlx        std.passwd (accounts and groups, by
#                                       name and by number)
#   tests/356_conf_runtime.mlx          std.conf ("key = value" files)
#   tests/357_glob_runtime.mlx          std.glob (fnmatch patterns)
#   tests/358_timezone_names_runtime.mlx
#                                       std.timezone's abbreviations and
#                                       loadSetting
#   tests/359_linux_descriptors_runtime.mlx
#                                       std.linux: pipes, the event loop,
#                                       signal, timer and counter
#                                       descriptors, poll, Unix sockets,
#                                       descriptors passed, children
#   tests/360_spawn_runtime.mlx         std.spawn (PATH, output captured,
#                                       descriptors, vfork, detached)
#   tests/361_dbus_keep_signals_runtime.mlx
#                                       std.dbus's client (signals kept
#                                       across a call, bus addresses) and
#                                       std.spawn.find
#   tests/680_dbus_bare_array_runtime.mlx  std.dbus: a signature ending in
#                                       "a" refused, not read past
#   tests/362_crypto_symmetric_runtime.mlx
#                                       std.crypto's HMAC, HKDF, AES-GCM,
#                                       ChaCha20-Poly1305 and std.aes's
#                                       constant-time AES (RFC 4231, 5869,
#                                       8439, FIPS 197, the GCM test cases)
#   tests/363_crypto_public_key_runtime.mlx
#                                       std.crypto's X25519, Ed25519, ECDSA
#                                       and ECDH on P-256 and P-384, RSA
#                                       PKCS #1 v1.5 and PSS (RFC 7748,
#                                       8032; OpenSSL's signatures)
#   tests/840_crypto_machine_runtime.mlx
#                                       std.crypto in the processor's
#                                       instructions and in Mlx: the same
#                                       answers (FIPS 180, RFC 6979, the
#                                       corners of the curves' formulas)
#   tests/929_crypto_residue_runtime.mlx
#                                       what std.crypto leaves of a secret
#                                       on the stack: nothing
#   tests/941_crypto_counters_runtime.mlx  std.crypto.chacha from any
#                                       counter, at its end too; PSS salts
#                                       of any length
#   tests/364_x509_runtime.mlx          std.asn1 and std.x509: fields,
#                                       names, hostnames (RFC 6125),
#                                       chains, the system's CA bundle
#   tests/365_png_decode_runtime.mlx    std.png's decoder: every colour type,
#                                       interlacing, transparency, damage
#   tests/691_png_icon_file_runtime.mlx std.png's loadFileLimited: only a
#                                       regular file up to a limit
#   tests/662_png_text_inflate_limit_runtime.mlx  std.png.read: a zTXt
#                                       text inflated up to the chunk limit
#   tests/841_image_words_runtime.mlx   std.pixels, and header and
#                                       decodeWords of std.png, std.jpeg
#                                       and std.webp: sizes from the first
#                                       bytes, words, reduced pictures,
#                                       an animation's frames
#   tests/366_jpeg_decode_runtime.mlx   std.jpeg's decoder: sampling,
#                                       progressive, grey, CMYK, restarts,
#                                       EXIF orientation, damage
#   tests/1043_jpeg_video_rows_runtime.mlx  std.jpeg's encodeFrame: the rows
#                                       by tasks, the bytes of encode()
#   tests/661_jpeg_saved_markers_runtime.mlx  std.jpeg: 100000 saved
#                                       APP1 markers kept in order, quickly
#   tests/416_mp4_demux_runtime.mlx     std.mp4: plain and fragmented MP4 files,
#                                       their tracks, samples and codec data
#   tests/417_aac_decode_runtime.mlx    std.aac: AAC-LC from MP4 and ADTS against
#                                       the WAV it was encoded from
#   tests/670_aac_fill_element_runtime.mlx  std.aac: a fill element whose
#                                       esc_count is 0
#   tests/676_aac_mid_side_groups_runtime.mlx  std.aac: ms_used of every
#                                       window group
#   tests/418_h264_stream_runtime.mlx   std.h264: parameter sets, pictures, the
#                                       DPB's output order (WebKit's test.mp4)
#   tests/422_h264_cpu_decode_runtime.mlx
#                                       std.h264.decode: WebKit's test.mp4
#                                       decoded on the CPU, bit-exact
#   tests/671_h264_sps_sizes_runtime.mlx  std.h264: SPS sizes and crops
#                                       from values near 2^32
#   tests/672_h264_poc_range_runtime.mlx  std.h264: picture order counts
#                                       and MMCO differences near 2^31
#   tests/673_h264_slice_header_range_runtime.mlx  std.h264.decode: the
#                                       slice header's QP, deblocking and
#                                       list modification values
#   tests/674_h264_weight_range_runtime.mlx  std.h264.decode: explicit
#                                       weights and offsets out of range
#   tests/423_h265_stream_runtime.mlx   std.h265: parameter sets, pictures, the
#                                       reference picture sets, output order
#   tests/424_h265_cpu_decode_runtime.mlx
#                                       std.h265.decode: a Main 10 stream
#                                       decoded on the CPU, bit-exact, and
#                                       on a pool of threads
#   tests/675_h265_sps_range_runtime.mlx  std.h265: SPS values near 2^31
#                                       (window, latency, scaling lists,
#                                       reference picture sets)
#   tests/677_h265_slice_header_range_runtime.mlx  std.h265.decode: the
#                                       slice header's QP, offsets and
#                                       weights out of range
#   tests/425_vp9_header_runtime.mlx    std.vp9: uncompressed headers, the
#                                       reference slots, superframes
#   tests/930_webp_transform_ranges_runtime.mlx  std.webp's inverse
#                                       transforms at coefficients of any size
#   tests/931_inflate_copy_runtime.mlx  std.flate: an inflater copied at every
#                                       byte of its stream
#   tests/932_deflate_tune_chain_runtime.mlx  std.flate: the shortest chains,
#                                       a bound of nearly 2^64 bytes
#   tests/933_inflate_prime_runtime.mlx  std.flate: bits given to an inflater
#                                       before its input
#   tests/934_h264_interlaced_runtime.mlx  std.h264.decode: pictures none of
#                                       whose slices it takes
#   tests/935_aac_cut_sections_runtime.mlx  std.aac: blocks that end within
#                                       their sections
#   tests/936_video_header_limits_runtime.mlx  std.h264, std.h265: headers'
#                                       values and coefficients past their
#                                       ranges
#   tests/937_h264_samples_runtime.mlx  std.h264.samples: the SSE2 texts of
#                                       prediction, transform and deblocking against
#                                       the loops in Mlx
#   tests/937_video_shared_workers_runtime.mlx  std.codec_share: three
#                                       videos of both codecs with three
#                                       pictures at once together,
#                                       bit-exact, what they hold;
#                                       std.gpu.convert, mp4.seekOn
#   tests/367_webp_decode_runtime.mlx   std.webp's decoders: lossy, lossless,
#                                       alpha, animation (demuxer), rows
#                                       done incrementally, damage; the
#                                       encoder's round trip
#   tests/368_gif_decode_runtime.mlx    std.gif: frames in every order,
#                                       against a plain compositor; damage;
#                                       files still coming
#   tests/370_http_headers_runtime.mlx  std.http.headers (libsoup's header
#                                       lists, q-values and parameters)
#   tests/371_http_protocol_runtime.mlx
#                                       std.http.websocket (keys, frame
#                                       headers, masks, UTF-8), chunk
#                                       sizes, the Public Suffix List,
#                                       MIME sniffing
#   tests/681_http_client_limits_runtime.mlx  std.http.client against a
#                                       server past its limits
#   tests/820_http_hpack_runtime.mlx    std.http.hpack: RFC 7541's
#                                       examples, blocks that are none
#   tests/821_http_http2_runtime.mlx    std.http.http2 against a server's
#                                       frames written by hand, right,
#                                       wrong and hostile ones
#   tests/822_net_names_race_runtime.mlx  std.net.poll, std.net.race,
#                                       std.net.dns and std.net.names
#                                       against a name server of its own
#   tests/823_http_http1_runtime.mlx    std.http.http1: answers of
#                                      HTTP/1.1 read from pieces of any
#                                       size, and what is none refused
#   tests/824_http_engine_runtime.mlx   std.http.engine against servers
#                                       of HTTP/1.1 and HTTP/2, and one
#                                       that lies about it
#   tests/825_http_coding_runtime.mlx   std.http.coding: gzip and deflate
#                                       undone in pieces of any size
#   tests/842_webkit_port_requests_runtime.mlx
#                                       the WebKit port's http.mlx, this
#                                       program its C++ side
#   tests/938_webport_pixels_runtime.mlx
#                                       the WebKit port's loops over pixels
#                                       (port/mlx/pixels.mlx): plain, with
#                                       SSE2 and with AVX2 the same bits
#   tests/843_http_http2_hostile_runtime.mlx  std.http.http2 under
#                                       hundreds of connections of a
#                                       server that means harm
#   tests/940_net_numbers_of_any_length_runtime.mlx  numbers longer than a
#                                       word in hosts, scopes, no_proxy,
#                                       max-age and the files of cookies
#                                       and policies
#   tests/942_http_parameters_of_any_length_runtime.mlx  a header's
#                                       parameters longer than the room
#                                       for them, a policies' file cut off
#   tests/682_websocket_deflate_limit_runtime.mlx  permessage-deflate's
#                                       limit on an inflated message
#   tests/683_tls_key_change_runtime.mlx  std.tls's client against
#                                       handcrafted ServerHellos
#   tests/372_sql_runtime.mlx           std.sql: SQLite's number texts,
#                                       WebKit's SQL parsed, statements
#                                       run, a file written and read back
#   tests/947_sql_damaged_database_runtime.mlx  std.sql and the cookie
#                                       jar: database files whose numbers
#                                       are wrong
#   tests/373_colorprofile_runtime.mlx  std.colorprofile: transforms whose
#                                       pixels are Little CMS's (matrix-
#                                       shaper, grey, 16-bit grid,
#                                       perceptual with black point
#                                       compensation), the sRGB curve
#   tests/374_xml_sax_runtime.mlx       std.xml.sax: libxml2's SAX2 events
#                                       and errors (namespaces, DTD
#                                       entities and defaults, chunks,
#                                       UTF-16, Latin-1, content apart,
#                                       an entity loop)
#   tests/375_fontconfig_runtime.mlx    std.fontconfig: case folding, names,
#                                       languages; fonts of the tree read,
#                                       cached, matched, sorted, listed
#   tests/660_truetype_composite_limits_runtime.mlx  std.truetype: fonts
#                                       made to cost it without end refused
#   tests/948_damaged_web_fonts_runtime.mlx  std.truetype, std.shaping:
#                                       fonts whose numbers leave an
#                                       integer
#   tests/790_wide_saturating_runtime.mlx  the saturating operators of
#                                       64-bit integers at their bounds
#   tests/794_http_cache_wide_numbers_runtime.mlx  the port's HTTP cache:
#                                       an Age and an entry's file with
#                                       numbers of 64 bits at their ends
#   tests/794_outside_numbers_runtime.mlx  std.http.hsts: a max-age of
#                                       more digits than a word holds
#   tests/795_linker_damaged_object_runtime.mlx  mlx-ld's reader: objects
#                                       that say sizes no program has
#   tests/927_linker_parts_runtime.mlx  mlx-ld and objects divided into
#                                       parts: what the program has of them
#   tests/928_object_parts_runtime.mlx  an object divided into parts, as
#                                       mlx-cc writes it, and what is
#                                       wrong with one that is not sound
#   tests/392_demangle_runtime.mlx     std.demangle: C++ names as c++filt
#                                       writes them, and mlx-cc's own
#   tests/413_git_runtime.mlx          std.git: names, deltas, commits, the
#                                       checkout's HEAD and count
#                                       (tools/check_git_reader.sh: against
#                                       git on repositories it makes)
#   tests/495_gcn_encoding_runtime.mlx  the Vulkan driver's encoder and
#   tests/496_gcn_interpreter_runtime.mlx  decoder, interpreter and shader
#   tests/497_gcn_compiler_runtime.mlx  compiler for the RX 580 (projects/
#                                       brix/vulkan; tools/check_gcn_isa.py
#                                       and tools/check_gcn_encoding.sh hold
#                                       them against Mesa and llvm-mc)
#   tests/542_gcn_constant_division_runtime.mlx  the compiler's division
#                                       by a constant: a product's high
#                                       half and a shift, every plan and
#                                       the compiled kernels against the
#                                       processor's division
#   tests/543_gcn_repeated_work_runtime.mlx  what a kernel writes twice
#                                       computed once: a list's repeated
#                                       nodes, a literal's register
#   tests/504_gpu_engines_graphics_block_runtime.mlx  the card's engines,
#   tests/505_gpu_engines_compute_ring_runtime.mlx  stage 5 (the graphics
#                                       block, the RLC, the KIQ and compute
#                                       ring 0, the ring as an interface)
#   tests/506_gpu_engines_graphics_ring_runtime.mlx  stages 6 and 7 (the
#   tests/507_gpu_engines_address_space_runtime.mlx  graphics ring; an
#                                       address space as a program will
#                                       have it, the address spaces as an
#                                       interface)
#   tests/540_gpu_engines_later_runtime.mlx  the stages run when the
#                                       system asks (system_graphics), the
#                                       picture's memory not summed
#   tests/543_gpu_engines_power_runtime.mlx  stage 8, the engine clock
#                                       raised: the levels of a made-up
#                                       PowerPlay table, the messages in
#                                       their order, every refusal undone,
#                                       the guard on the temperature
#                                       and the memory clock's side:
#                                       'memory show' from made-up tables
#                                       with the card as it was, the
#                                       memory clock switched and every
#                                       refusal, failure and way back, the
#                                       tick's turn, a boot that is asked
#                                       for it
#   tests/544_gpu_power_memory_runtime.mlx  gpu_power_memory.mlx by
#                                       itself: the hands that record a
#                                       ROM table's writes and make none,
#                                       the table's two requests, the
#                                       display's gap and its bounds
#   tests/519_gpu_registers_runtime.mlx  the card's registers as generated
#   tests/520_gpu_registers_check_runtime.mlx  (projects/brix/registers,
#                                       tools/gpu_registers_generate.py)
#                                       against Linux's headers and Mesa's
#                                       register database, read by the
#                                       test's own parser; the generator's
#                                       --check and what it catches
#   tests/512_zero_data_runtime.mlx     a program's globals that start zero
#                                       in its .bss, in memory only, as a
#                                       linked program and (tests/support/
#                                       zero_data_static.mlx) a static one;
#                                       tests/support/zero_data_headers.mlx
#                                       the headers of the same for brixOS,
#                                       of a versioned plugin and of a
#                                       freestanding program (no .bss)
#   tests/900_asm_operands_runtime.mlx  to 921: inline assembly, @asm
#                                       (docs/reference/assembly.md, whose
#                                       last table says what each holds)
#   tests/521_cts_framework_runtime.mlx  the Vulkan conformance suite's
#                                       framework (projects/cts) built by
#                                       mlx-cc and mlx-ld on mlxlibc and
#                                       its self-tests run (tools/
#                                       check_cts.sh --framework, from the
#                                       sources tools/fetch_cts.sh fetches)
#   tests/522_cts_cases_runtime.mlx     the suite's cases of projects/cts/
#                                       check-cases.txt passed by our
#                                       driver over the host card, as
#                                       tools/check_cts.sh's run wrote them
#                                       (the port's tag, our driver, each
#                                       result ended); its reading of a
#                                       result file held against made-up
#                                       ones, tools/run_cts.sh against a
#                                       stand-in suite
#   tests/502_gpu_card_interface_runtime.mlx  the kernel interface of the
#   tests/503_vulkan_driver_entry_runtime.mlx  Vulkan driver on the host's
#                                       card, and the driver's stage (a)
#                                       against the Vulkan registry
#   tests/508_vulkan_host_card_runtime.mlx  the host card executing streams
#   tests/509_vulkan_compute_driver_runtime.mlx  and the driver's stage (b),
#                                       compute, over it (std.gpu's kernels,
#                                       tests 253, 254 and 263 over our
#                                       driver; tools/check_vulkan_driver.py
#                                       holds the packets' numbers)
#   tests/515_vulkan_host_card_graphics_runtime.mlx  the host card's graphics
#   tests/516_vulkan_graphics_driver_runtime.mlx  ring and the driver's stage
#                                       (c), the first triangle into a
#                                       buffer, its pixels held against a
#                                       reference rasterizer (tests/support/
#                                       reference_raster.mlx; tools/check_
#                                       vulkan_driver.py and check_gcn_isa.py
#                                       hold the numbers)
#   tests/517_gpu_calls_runtime.mlx     the kernel's native calls 80 to 85
#   tests/518_gpu_calls_driver_runtime.mlx  served on the card (projects/
#                                       brix/kernel/gpu_work.mlx), and our
#                                       Vulkan driver on them with its
#                                       self-test on the card; the
#                                       compositor's choice and its line
#   tests/523_compositor_card_runtime.mlx  the compositor's renderer over
#                                       our Vulkan driver over those calls:
#                                       its frames on the card against the
#                                       processor's, pixel for pixel
#   tests/559_compositor_loop_count_runtime.mlx  the count of what the
#                                       compositor's loop does (loop_count.
#                                       mlx): turns for nothing, a spin's
#                                       line, a failed wait that rests
#   tests/524_gpucheck_runtime.mlx      gpucheck (brixOS's tool): std.gpu's
#                                       kernels on a card, every word
#                                       against the processor's
#   tests/860_gpu_stream_runtime.mlx    what a program's command stream may
#                                       hold (projects/brix/kernel/gpu_stream.
#                                       mlx): packets, registers, bits
#   tests/861_gpu_graphics_ring_calls_runtime.mlx  programs' work on the
#                                       graphics ring beside compute ring 0,
#                                       on the card as a table
#   tests/862_gpu_graphics_hang_runtime.mlx  draws and dispatches that never
#                                       end: whose work they cost
#   tests/863_gpu_graphics_offer_runtime.mlx  when the ring is offered, and
#                                       /system/settings/graphics-ring
#   tests/864_gpucheck_graphics_runtime.mlx  gpucheck graphics: seven
#                                       pictures through the driver and the
#                                       kernel's calls, every pixel held
#   tests/875_shader_modules_runtime.mlx  212 SPIR-V modules of ANGLE's
#                                       (tests/support/angle_shaders.bin)
#                                       compiled by our Vulkan driver, run
#                                       on the card's model and held
#                                       against an interpreter of them
#   tests/945_vulkan_numbers_of_any_size_runtime.mlx  sizes, offsets and
#                                       counts of any number given to the
#                                       driver: refused, no crash
#   tests/939_vulkan_long_command_buffers_runtime.mlx  command buffers of
#                                       more words than the kernel copies for
#                                       a submit: given in parts, drawn right
#   tests/876_shader_refusals_runtime.mlx  the same with words changed, and
#                                       what the compiler does not take:
#                                       refused with a reason, no crash
#   tests/877_card_texture_runtime.mlx  the model of the card's texture
#                                       unit on descriptors written bit by
#                                       bit, against values worked out by
#                                       hand
#   tests/878_wave_graphics_runtime.mlx  the interpreter of the card's
#                                       shader code for the graphics stages:
#                                       images, quads, interpolation,
#                                       exports, waits and hazards
#   tests/879_vulkan_export_formats_runtime.mlx  what fragment shaders
#                                       export against the formats and
#                                       masks our driver gives the card
#   tests/540_gpucard_work_runtime.mlx  std.gpucard's reading of the card's
#                                       work now (the record's second part:
#                                       decodeWork, look, loadPerMille)
#   tests/540_native_library_runtime.mlx  std.library: Mlx shared objects
#                                       (tests/support/native_library.mlx)
#                                       loaded by the program itself, and
#                                       the objects it refuses, with why
#   tests/541_pulsar_gpu_tab_runtime.mlx  Pulsar's window without a display:
#                                       the GPU tab on a made-up card, its
#                                       last minute in figures, the tabs by
#                                       key and by click
#   tests/541_unicode_native_runtime.mlx  std.unicode on std alone (no C
#                                       library): a static program, digits
#                                       to the nearest double, its memory,
#                                       the clock and the environment
#   tests/620_kernel_channel_send_twice_runtime.mlx
#                                       brixOS's channel_send: a handle
#                                       listed twice refused
#   tests/621_kernel_duplicate_rights_runtime.mlx
#                                       brixOS's handle_duplicate: the copy
#                                       has the rights asked for alone
#   tests/622_kernel_user_addresses_runtime.mlx
#                                       brixOS's thread pointers and the
#                                       rips it returns to: canonical
#   tests/623_kernel_unmap_length_runtime.mlx
#                                       brixOS's memory_unmap: a length
#                                       past the user's end refused
#   tests/624_kernel_memory_object_size_runtime.mlx
#                                       brixOS's memory_object: every size
#                                       above 64 MiB too_large
#   tests/630_kernel_linux_unlink_permission_runtime.mlx
#                                       brixOS's Linux unlink and link: a
#                                       directory the caller may not write
#                                       refused
#   tests/631_kernel_linux_kill_permission_runtime.mlx
#                                       brixOS's Linux kill: another user's
#                                       process refused, kill(-1) without the
#                                       sender
#   tests/632_kernel_linux_recvfrom_address_runtime.mlx
#                                       brixOS's Linux sendto and recvfrom:
#                                       the address length is the sixth
#                                       argument
#   tests/633_kernel_linux_signal_restart_runtime.mlx
#                                       brixOS's Linux poll, sleeps and
#                                       sigtimedwait: never restarted after a
#                                       handler
#   tests/634_kernel_linux_timespec_runtime.mlx
#                                       brixOS's Linux timespec: no wrap,
#                                       out-of-range values EINVAL
#   tests/635_kernel_linux_clock_nanosleep_runtime.mlx
#                                       brixOS's Linux clock_nanosleep: its
#                                       clock and TIMER_ABSTIME
#   tests/943_kernel_clock_told_runtime.mlx
#                                       the clock brixOS tells a program
#                                       never goes back (clock.mlx, told)
#   tests/950_kernel_clock_rate_runtime.mlx
#                                       the counter's rate at boot, measured
#                                       while the processor is taken away
#                                       (clock.mlx, Measured)
#   tests/794_kernel_outside_words_overflow_runtime.mlx
#                                       words from outside the kernel at
#                                       2^63 and 2^64 - 1
#   tests/946_kernel_card_numbers_runtime.mlx
#                                       the same of the card's calls and
#                                       its streams' words
#   tests/636_kernel_pipe_atomic_write_runtime.mlx
#                                       brixOS's pipes: a write of at most
#                                       PIPE_BUF bytes atomic
#   tests/637_kernel_linux_sigpipe_runtime.mlx
#                                       brixOS's Linux writes to a reader that
#                                       is gone: SIGPIPE
#   tests/638_kernel_linux_dup3_cloexec_runtime.mlx
#                                       brixOS's Linux dup3: O_CLOEXEC
#                                       honoured
#   tests/639_kernel_terminal_nonblocking_read_runtime.mlx
#                                       brixOS's terminals: an O_NONBLOCK read
#                                       with nothing typed EAGAIN
#   tests/640_kernel_poll_terminal_wake_runtime.mlx
#                                       brixOS's poll: a session terminal's
#                                       input and output wake it
#   tests/641_kernel_linux_rlimit_runtime.mlx
#                                       brixOS's Linux getrlimit:
#                                       RLIMIT_NOFILE the descriptors a
#                                       process holds
#   tests/642_kernel_linux_madvise_range_runtime.mlx
#                                       brixOS's Linux mprotect and madvise:
#                                       the range checked
#   tests/643_kernel_linux_utimensat_runtime.mlx
#                                       brixOS's Linux utimensat: chosen times
#                                       the owner's alone
#   tests/650_kernel_branch_pinned_page_runtime.mlx
#                                       brixOS's process_branch: a page
#                                       pinned for the card copied for the
#                                       child, the parent's kept
#   tests/651_kernel_linux_getrandom_length_runtime.mlx
#                                       brixOS's random_fill and Linux
#                                       getrandom: at most 4096 and 65536
#                                       bytes a call
#   tests/652_kernel_vfs_attach_name_length_runtime.mlx
#                                       brixOS's tree: a disk's name longer
#                                       than an entry holds refused
#   tests/653_kernel_usb_mouse_descriptor_bounds_runtime.mlx
#                                       brixOS's USB mouse: a report
#                                       descriptor whose fields do not
#                                       fit a report refused
#   tests/654_kernel_ext2_file_size_bound_runtime.mlx
#                                       brixOS's ext2: an inode's size past
#                                       what its blocks reach not taken
#   tests/655_kernel_tcp_initial_sequence_runtime.mlx
#                                       brixOS's TCP: initial sequence
#                                       numbers keyed by the four-tuple
#   tests/656_kernel_tcp_window_update_runtime.mlx
#                                       brixOS's TCP: the peer's window
#                                       told by the connection's segments
#   tests/657_kernel_tcp_zero_window_probe_runtime.mlx
#                                       brixOS's TCP: a window of 0
#                                       probed until the peer opens it
#   tests/658_kernel_gpt_partition_bound_runtime.mlx
#                                       brixOS's GPT: a partition past the
#                                       disk's end not taken
#   tests/659_kernel_elf_segment_bounds_runtime.mlx
#                                       brixOS's ELF loading: segments and
#                                       program headers outside the file
#                                       refused
#   tests/660_kernel_archive_bounds_runtime.mlx
#                                       brixOS's boot archive: a damaged
#                                       one refused, not followed
#   tests/700_kernel_node_open_no_access_runtime.mlx
#                                       brixOS's node_open with flags 0:
#                                       a handle without the read right
#   tests/701_kernel_channel_receive_directory_runtime.mlx
#                                       brixOS's channel_receive: a sent
#                                       file keeps its own directory
#   tests/702_kernel_duplicate_transfer_rights_runtime.mlx
#                                       brixOS's handle_duplicate and
#                                       channel_send: the duplicate and
#                                       transfer rights asked for
#   tests/735_kernel_shared_file_position_runtime.mlx
#                                       brixOS's copied handles (dup, fork,
#                                       spawn) share their place in a file
#   tests/736_kernel_sticky_directory_runtime.mlx
#                                       brixOS's sticky directories (/temporary):
#                                       names taken by their owners alone
#   tests/737_kernel_snapshot_permission_runtime.mlx
#                                       brixOS's snapshots: made and taken out by
#                                       the tree's owner and user 0 alone
#   tests/738_kernel_file_size_bound_runtime.mlx
#                                       brixOS's largest file: no truncate, write or
#                                       copy past it
#   tests/739_kernel_rename_replace_runtime.mlx
#                                       brixOS's rename onto a name that is there:
#                                       replaced at once, or refused untouched
#   tests/740_kernel_listener_node_end_runtime.mlx
#                                       brixOS's listener nodes: their end of the
#                                       channel goes with the node, once
#   tests/741_kernel_pipe_channel_tables_runtime.mlx
#                                       brixOS's pipes and channels: one process
#                                       leaves the others theirs
#   tests/742_kernel_disk_file_too_large_runtime.mlx
#                                       a disk's file larger than brixOS's kernel
#                                       can hold is not opened
#   tests/725_kernel_ps2_mouse_flick_runtime.mlx
#                                       brixOS's PS/2 mouse moved faster
#                                       than a packet counts, a byte lost
#   tests/726_ui_wheel_steps_runtime.mlx
#                                       std.ui: a wheel's event is its
#                                       notches
#   tests/727_compositor_still_pointer_runtime.mlx
#                                       the compositor: the wheel and a
#                                       click over a window that opened
#                                       under a resting pointer
#   tests/720_brix_archive_chunks_runtime.mlx
#                                       brixOS's boot archive: packed files
#                                       in chunks read through its records
#   tests/721_kernel_elf_whole_pages_runtime.mlx
#                                       brixOS's ELF loading: what of a
#                                       packed program its start copies
#   tests/740_kernel_handle_table_runtime.mlx
#                                       brixOS's table of 4,095 handles
#                                       against a model of it, memory
#                                       for its frames running out
#   tests/728_ui_glass_over_runtime.mlx
#                                       std.ui: a header's glass over the
#                                       rows scrolled under it
#   tests/755_kernel_nvme_runtime.mlx   brixOS's NVMe driver against a
#                                       controller played by a thread:
#                                       commands without an answer, formats,
#                                       the shutdown
#   tests/756_kernel_xhci_runtime.mlx   brixOS's USB driver against an xHCI
#                                       controller played by a thread:
#                                       commands and transfers without an
#                                       answer, a slot's pages
#   tests/757_kernel_restart_survivors_runtime.mlx  brixOS's first process
#                                       started again while another
#                                       processor is on a thread
#   tests/758_kernel_igb_ring_runtime.mlx  brixOS's Intel network driver:
#                                       the transmit ring never full to
#                                       the last place
#   tests/759_kernel_msi_control_runtime.mlx  brixOS switching a device's
#                                       MSI on: one message
#   tests/762_kernel_process_places_runtime.mlx  brixOS's process table:
#                                       its places by memory, where a
#                                       walk ends
#   tests/770_priv_rules_runtime.mlx    who may run what with brixOS's
#                                       priv: rules, damaged lines
#   tests/780_kernel_linux_group_permission_runtime.mlx  brixOS's Linux
#                                       setpgid and TIOCSPGRP: whose
#                                       process, into and in front whose
#                                       group
#   tests/781_kernel_tree_owner_runtime.mlx  brixOS's trees: taken out
#                                       whole, copied, given a second
#                                       name by whom; a listener's end
#   tests/782_priv_log_line_runtime.mlx  priv's line of the kernel's log:
#                                       long paths, the caller's words
#   tests/783_kernel_system_program_runtime.mlx
#                                       brixOS's system programs: which
#                                       process runs one, what its channel
#                                       ends say, against forged names
#   tests/944_notification_fate_runtime.mlx
#                                       a notification's bubble at a tick:
#                                       stays, expired, gone
#   tests/949_init_durations_runtime.mlx
#                                       a service file's durations, also
#                                       numbers past 64 bits
#   tests/786_compositor_lock_hotkey_runtime.mlx
#                                       the compositor: the lock hotkey
#                                       under a window that took the
#                                       hotkeys
#   tests/785_bus_rights_runtime.mlx    what only the system's own programs
#                                       have on MLXIPC: names, permissions
#   tests/910_resonance_system_runtime.mlx
#                                       what resonance asks of the system
#                                       (projects/desktop/audio/system.mlx)
#                                       through dbus.loop: period timers
#                                       against the clock, the stop handle,
#                                       who holds a sound card
#   tests/955_task_pool_jobs_runtime.mlx    std.task's pool through its
#   tests/956_task_scopes_cancel_runtime.mlx  raw interface: jobs, scopes
#   tests/957_task_pool_workers_runtime.mlx  and their cancel, workers,
#   tests/958_task_ranges_runtime.mlx   parallel loops (several runs and
#                                       the debug runs:
#                                       tools/check_std_task.sh)
#   tests/960_task_pool_process_runtime.mlx  the pool in its process: signals,
#                                       forks
#   tests/961_task_pool_straits_runtime.mlx  a stopped thief, deep stacks, no
#                                       memory
#   tests/990_task_watch_runtime.mlx    a program's tasks as another process
#   tests/991_task_watch_readers_runtime.mlx  sees them (MLX_TASKS=1,
#   tests/992_task_watch_ends_runtime.mlx  std.taskwatch): the picture, its
#   tests/993_task_watch_threads_runtime.mlx  readers, how programs end, Safe
#   tests/994_task_watch_lasts_runtime.mlx  Threads, what it leaves behind
#   tests/995_work_beside_runtime.mlx   work beside a loop (std.task's
#   tests/996_work_beside_close_runtime.mlx  Works and Work(T)): results,
#   tests/997_work_beside_wake_runtime.mlx  order, the newest wins, cancel
#   tests/998_work_beside_use_runtime.mlx  and close in kernel waits, the
#                                       wake, a directory and a picture
#   tests/999_work_beside_edges_runtime.mlx  its edges: the end after the
#                                       last value, cancel, attended
#                                       across a close, never run by
#                                       the loop
#   tests/1000_fs_tree_steps_runtime.mlx  std.fs's trees in steps: a copy,
#                                       a move and a removal counted and
#                                       ended in the middle
#   tests/1001_file_jobs_runtime.mlx    the desktop's file work beside a
#                                       loop: requests in their order,
#                                       stopped, closed on, the trash
#   tests/1002_filemanager_visible_range_runtime.mlx  the file manager
#                                       draws from the first visible item
#   tests/1004_folder_reading_runtime.mlx  a folder read by a task, in
#                                       parts or whole
#   tests/1003_thumbs_task_runtime.mlx  the desktop's thumbnails made by
#                                       a task: the cache, the marks,
#                                       the bound, a changed folder
#   tests/1030_codemap_parse_side_by_side_runtime.mlx
#                                       tools/codemap/index.mlx: a tree's
#                                       files parsed side by side, the
#                                       index as if one after the other
#   tests/1031_observatory_scene_bands_runtime.mlx
#                                       projects/observatory/scene.mlx: the
#                                       map drawn in bands of rows, the
#                                       picture one thread draws
#   tests/1032_observatory_disk_look_runtime.mlx
#                                       projects/observatory/disk.mlx: the
#                                       look at the files' times beside
#                                       the window, the walk's answer
#   tests/962_task_pool_storm_runtime.mlx  everything at once, and the
#                                       process's end in it
#   tests/1010_ipc_pending_runtime.mlx  a reply taken when it is there:
#                                       the table of what is pending
#   tests/1011_display_ask_runtime.mlx  the Display page's request to the
#                                       compositor, not waited for
#   tests/1012_terminal_moves_runtime.mlx  std.terminal's cells moved by
#                                       blocks, as one at a time
#   tests/1013_editor_lines_runtime.mlx  the desktop's editor: line starts
#                                       kept at an edit, text moved by blocks
#   tests/1014_lock_answers_runtime.mlx  the lock's question to the login
#                                       service against a bus the test plays
#   tests/1015_sound_recheck_runtime.mlx  the Sound page's word to the
#                                       server at its due time, not before
#   tests/1016_greeter_end_runtime.mlx  the greeter's Restart and Shut Down
#                                       against a bus the test plays
#   tests/963_task_deque_runtime.mlx    the pool's deque under thieves
#   tests/964_task_one_processor_runtime.mlx  std.task on it: its park
#   tests/965_task_outcomes_runtime.mlx  protocol from outside, what scopes
#   tests/966_task_cancel_waits_runtime.mlx  and loops answer, waits that a
#   tests/967_task_join_recursion_runtime.mlx  cancel ends, recursion, all
#   tests/968_task_typed_storm_runtime.mlx  at once, the arenas and the
#   tests/969_task_arena_retires_runtime.mlx  workers' end, work that
#   tests/970_task_crew_runtime.mlx     outlives the call that began it
#   tests/972_scope_inside_turns_runtime.mlx  a loop's turns in a scope that
#                                       was opened after the loop began
#   tests/975_task_grain_measured_runtime.mlx  the grain of a loop that was
#                                       given none
#   tests/977_task_crew_in_tasks_runtime.mlx  crews of the tasks' own on
#                                       every worker there is
#   tests/978_task_fork_at_first_scope_runtime.mlx  forks while the pool
#                                       begins on another thread
#   tests/979_task_short_waits_runtime.mlx  a task's sleeps and deadlines
#                                       of less than a millisecond
#   tests/980_optional_struct_values_runtime.mlx  optionals of structs read
#                                       from memory and passed by value
#   tests/981_tuple_and_error_union_places_runtime.mlx  tuples and error
#                                       unions as fields, elements, variables
#   tests/982_assignment_keeps_the_place_runtime.mlx  an assignment writes
#                                       the place addresses were taken of
#   tests/983_errdefer_runtime.mlx      errdefer runs on an error's way out
#   tests/985_returned_addresses_runtime.mlx  what may be returned though
#                                       it was made of a local's address
#   tests/986_returned_parts_of_locals_runtime.mlx  a pointed-at tuple or
#                                       error union returned, and parts of it
#   tests/987_error_unions_in_tuples_runtime.mlx  values and errors given
#                                       for elements that are error unions
#   tests/988_loop_values_of_words_runtime.mlx  a loop's value of three
#                                       words or more, whichever break ends it
#   tests/989_replaced_through_addresses_runtime.mlx  what is read of a
#                                       variable replaced while pointed at
#   tests/959_shared_heap_cache_runtime.mlx  std.shared.heap's cache of
#                                       free blocks a thread
#   tests/1040_flate_blocks_runtime.mlx  std.flate.blocks: deflate in
#                                       independent blocks by tasks
#   tests/1050_nebula_jobs_runtime.mlx  Nebula's files written and read
#     by tasks beside the window (projects/nebula/app/jobs.mlx)
#   tests/1052_nebula_file_actions_beside_runtime.mlx  Nebula's File menu
#     while a file is written or read (Close, Quit, Save again, Cancel)
#   tests/1053_nebula_save_while_painting_runtime.mlx  documents written
#     by a task while edits drawn by chance go on: the file as at the order
#   tests/1051_app_icons_beside_runtime.mlx  the launcher's icons made by
#     a task, from the icon cache first (projects/desktop/shared/app_icons.mlx)
#   tests/1041_png_save_tasks_runtime.mlx  std.png.saveFile of a picture
#                                       filtered and compressed by tasks
#   tests/387_hash_map_runtime.mlx      std.HashMap, std.AutoHashMap,
#   tests/388_array_list_runtime.mlx    std.StringHashMap, std.ArrayList and
#   tests/389_hash_set_runtime.mlx      std.AutoHashSet under the leak check
#   tests/770_array_list_capacity_runtime.mlx  std.ArrayList: counts no
#                                       memory holds refused
#   tests/771_hash_map_capacity_runtime.mlx  std.HashMap: counts no memory
#                                       holds refused
#   tests/772_hash_float_keys_runtime.mlx  std.hash: floats as keys, hashed
#                                       and compared by their bits
#   tests/773_unicode_reserve_memory_runtime.mlx  std.unicode: a buffer
#                                       that gets no memory to grow freed
#                                       once
#   tests/774_glob_stars_runtime.mlx    std.glob: many stars answered in time,
#                                       against a matcher that tries all
#   tests/776_glob_quoted_sets_runtime.mlx  std.glob: quoted "!", "^" and "-"
#                                       of a set are its members
#   tests/775_page_allocator_alignment_runtime.mlx  std.page_allocator:
#                                       alignments above a page
#   tests/777_zero_sized_elements_runtime.mlx  std.ArrayList, std.HashMap and
#                                       std.AutoHashSet of struct {}
#   tests/778_math_cbrt_range_runtime.mlx  std.math.cbrt from the smallest
#                                       double to the largest
#   tests/779_array_list_owned_slice_runtime.mlx  std.ArrayList.toOwnedSlice
#                                       without memory to cut the block
#   tests/780_allocator_lengths_runtime.mlx  std's allocators: lengths near
#                                       2^64 refused
#   tests/788_float_literal_branch_runtime.mlx  a float literal beside an
#                                       f32 in an if, a match, a tuple
#   tests/722_kernel_archive_store_runtime.mlx
#                                       brixOS's store of packed files
#                                       (Store) over the kernel's frames,
#                                       four threads as its processors
#                                       (kernel_memory below)
#   tests/723_kernel_vfs_packed_files_runtime.mlx
#                                       brixOS's file tree over damaged
#                                       packed files (kernel_memory)
#   tests/930_kernel_fixed_places_runtime.mlx
#                                       brixOS's mappings at an address of
#                                       the program's, over what no mapping
#                                       holds (kernel_memory)
#   tests/931_kernel_memory_threads_runtime.mlx
#                                       brixOS's memory calls and page
#                                       faults from eight processors at once
#   tests/935_kernel_tagged_translations_runtime.mlx
#                                       what brixOS's processors keep of
#                                       spaces they left, against changes
#                                       (kernel_memory)
#   tests/936_kernel_flush_ranges_runtime.mlx
#                                       what a change has the other
#                                       processors drop, how they are told
#                                       (kernel_memory)
#   tests/937_kernel_frame_stocks_runtime.mlx
#                                       brixOS's frames: each processor's
#                                       stock, the list of batches, a
#                                       hand's frames (kernel_memory)
#   tests/938_kernel_space_claims_runtime.mlx
#                                       the claim of a space and the
#                                       processors' marks (kernel_memory)
#   tests/939_kernel_quiet_faults_runtime.mlx
#                                       the steps of a page fault made
#                                       without the kernel's lock
#                                       (kernel_memory)
#   tests/940_kernel_fault_schedules_runtime.mlx
#                                       such a fault against a call of
#                                       the kernel's holder, schedule by
#                                       schedule (kernel_memory)
#   tests/901_kernel_sound_node_runtime.mlx
#                                       brixOS's /devices/sound: a node an
#                                       output, one writer, the record
#
#   tests/run_std_modules.sh [compiler]
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
failures=0

run() {
    local test=$1 words=$2
    local status=0
    if ! "$compiler" --quiet "tests/$test.mlx" -o "$work/$test"; then
        echo "FAIL $test did not compile"
        failures=$((failures + 1))
        return
    fi
    "$work/$test" || status=$?
    if [[ $status -eq 13 ]]; then
        echo "ok   $test: $words"
    else
        echo "FAIL $test: check $status failed"
        failures=$((failures + 1))
    fi
}
run 347_base64_runtime "base64, base64url, base32, base32hex, base16 and hex"
run 348_md5_blake2_runtime "MD5 and BLAKE2b, plain, keyed and in pieces"
run 1042_md5_blake2_paths_runtime "MD5 and BLAKE2b in the processor's words and in Mlx: the same, whole and in pieces"
run 349_sha2_runtime "SHA-224 and SHA-384 (and SHA-1, SHA-256, SHA-512)"
run 350_math_helpers_runtime "min, max, clamp, absolute, sqrt and smoothstep"
run 447_math_inverse_runtime "sign, lerp, fmod, hypot, atan, atan2, asin, acos, sinh, cosh, tanh and powr: signed zeros, infinities and NaN, values against the correctly rounded doubles, identities over sweeps, fmod against the integers' remainder"
run 778_math_cbrt_range_runtime "cbrt within an ulp of the correctly rounded root from the smallest double to the largest, whole numbers from their cubes exactly, over every exponent"
run 351_random_runtime "getrandom, xoshiro256**, splitmix64 and xorshift64*"
run 352_terminal_tty_runtime "a pty's size, raw mode and process groups"
run 353_fs_whole_files_runtime "files read and written whole, mkdir -p and the program's path"
run 354_xdg_runtime "the XDG base directories, their defaults and lists"
run 411_xdg_open_runtime "a file opened with the desktop's application for it: its type, mimeapps.list's default, a desktop entry's MimeType, its Exec line, run"
run 355_passwd_runtime "accounts and groups by name and number, malformed lines passed over"
run 356_conf_runtime "settings lines, comments, groups and switches"
run 357_glob_runtime "stars, sets, ranges, escapes and quoted bytes"
run 774_glob_stars_runtime "patterns of 200 stars, of sets between stars and of 4000 brackets that nearly match, answered in a moment; every pattern of up to five signs against every short text as a matcher that tries every place for every star says"
run 776_glob_quoted_sets_runtime "a quoted ! or ^ of a set does not negate it, a quoted - makes no range, as bash has it; every pattern of up to four signs with every choice of quoted bytes as the same pattern with backslashes"
run 358_timezone_names_runtime "zone abbreviations from rules and TZif files"
run 541_unicode_native_runtime "std.unicode without the C library: a static program; digits to the nearest double (ties to even, subnormals, the largest double, 750-digit expansions; 17000 doubles back from their shortest digits); its memory on the program's heap, a collator's tables given back with it; the clock; LANG, TZ and MLX_UNICODE_DATA read by std (the test run again with an environment of its own)"
run 773_unicode_reserve_memory_runtime "std.unicode.reserve, produce, transform and toUpper with the first, second, ... allocation failing: every block freed once, with its length, the buffer as it was"
run 359_linux_descriptors_runtime "pipes, epoll tokens, signalfd, timerfd, eventfd, poll, Unix sockets, SCM_RIGHTS, wait4"
run 360_spawn_runtime "PATH lookup, captured output, exit statuses, moved descriptors, vfork, detach"
run 361_dbus_keep_signals_runtime "a client against a child bus: a signal kept across a call with its descriptor; bus addresses; PATH lookup"
run 680_dbus_bare_array_runtime "a header field of signature \"a\", a variant holding \"a\" and \"(a\" refused without a trap; \"ay\" still skipped"
run 362_crypto_symmetric_runtime "HMAC, HKDF, AES-128/192/256, AES-GCM, ChaCha20, Poly1305 and their AEAD"
run 840_crypto_machine_runtime "std.crypto's two implementations, the processor's instructions and Mlx, with every feature alone, without any and with all: the same digests, MACs, sealed texts, keys, secrets and signatures at lengths around every block's edge; FIPS 180's million letters, RFC 6979 on P-256 and P-384; signatures whose verification doubles a point or meets infinity, r and s of 0, n and n + 1; twelve threads on eight areas; nothing kept after a thousand connections' work"
run 929_crypto_residue_runtime "what std.crypto leaves of a secret on the stack: no end of a text by Poly1305, ChaCha20-Poly1305, AES-GCM, SHA-256 or HMAC, no key by HMAC, no result modulo q by an RSA private operation; a private key is wiped by privateKeyDeinit"
run 941_crypto_counters_runtime "ChaCha20's keystream from counters at the end of 32 and of 64 bits goes on at 0, the same in the processor's instructions and in Mlx; a PSS salt of nearly 2^64 bytes is refused"
run 363_crypto_public_key_runtime "X25519, Ed25519, ECDSA and ECDH on P-256, P-384 and P-521, RSA PKCS #1 v1.5 and PSS"
run 364_x509_runtime "DER, certificates' fields and names, hostnames, chains to an anchor, the CA bundle"
run 365_png_decode_runtime "PNG images of each colour type, interlaced and transparent, decoded to RGBA; damaged ones refused"
run 691_png_icon_file_runtime "an icon read at a path another program names: only a regular file of icon size (not /dev/zero, a pipe or a huge file)"
run 662_png_text_inflate_limit_runtime "a zTXt text inflated only up to the chunk memory limit as libpng does: 7999000 bytes read quietly, 8001000 \"zTXt: truncated\""
run 366_jpeg_decode_runtime "JPEG images (4:2:0, progressive 4:2:2, grey, CMYK, restarts) decoded as libjpeg decodes them; EXIF orientation; damage"
run 841_image_words_runtime "PNG, JPEG and WebP: the size from a file's first bytes, premultiplied words whole and at 1/2, 1/4 and 1/8, a file cut short, an animation's frames one at a time"
run 1043_jpeg_video_rows_runtime "JPEG video frames with their rows coded by tasks: the bytes of one thread, whole, a band, one row; no arena, no heap left"
run 661_jpeg_saved_markers_runtime "100000 empty APP1 segments saved, all of them in order, in well under two seconds of processor time; the list afresh after a reset"
run 367_webp_decode_runtime "WebP images (lossy, lossless, alpha, animated) decoded as libwebp decodes them; incremental rows; damage; encoding"
run 368_gif_decode_runtime "GIF pictures and animations: every frame as a plain compositor makes it, in order, backwards and after a rest; files cut short and still coming; full tables, strings that hold themselves"
run 930_webp_transform_ranges_runtime "VP8's inverse transforms against libwebp's plain ones on coefficients of every size a file can ask for"
run 370_http_headers_runtime "HTTP header lists, q-values, parameters (RFC 5987) read and written as libsoup does"
run 371_http_protocol_runtime "WebSocket keys, frames, masks and UTF-8; chunk sizes; public suffixes; MIME sniffing"
run 372_sql_runtime "SQLite's reals and numbers, WebKit's SQL parsed, GROUP BY, collations, CHECK, a file of 3000 rows read back"
run 947_sql_damaged_database_runtime "database files with cell pointers, counts, free blocks, payloads of 2^63 bytes and freelists that are wrong: SQLite's answer or no cookies, and the program goes on"
run 373_colorprofile_runtime "ICC transforms as Little CMS makes them: BGRA to sRGB, grey, 16-bit, perceptual; the sRGB curve"
run 374_xml_sax_runtime "XML parsed as libxml2's push parser parses it: SAX2 events, entities, errors, chunks, encodings"
run 375_fontconfig_runtime "Fontconfig's case folding, names and substitutions; fonts read, cached, matched, sorted and listed as Fontconfig 2.15 does"
run 660_truetype_composite_limits_runtime "std.truetype: composites nested past 64 levels refused, not run off the stack; a chain of 60 still drawn; components fanning out past 1024 records refused, 110 loaded; a face height of -32768 opened without a trap; components past 32767 points refused, not cut short"
run 948_damaged_web_fonts_runtime "fonts with offsets below 0, an element that ends past the file, a variation store of 100 GB, and 16 units an em at the largest sizes: refused or drawn, and the program goes on"
run 790_wide_saturating_runtime "+| -| *| <<| of u64, i64, usize and isize stop at the type's bounds at run time as at compile time"
run 794_http_cache_wide_numbers_runtime "the port's HTTP cache with an Age of 26 digits, and entries whose lengths and times wrap round 2^64: no entry, the fresh one stays"
run 794_outside_numbers_runtime "a Strict-Transport-Security max-age of more digits than a word holds, and one past the last moment there is"
run 927_linker_parts_runtime "two objects divided into parts, linked and run: what main, the init functions and what is kept refer to and nothing else, one of two weak definitions, equal literals once, the program's own addresses in its file and in a segment only read, the symbols and lines of what is there; the same as a unit and with everything kept, the reports; objects that are divided wrongly refused"
run 795_linker_damaged_object_runtime "objects whose sections, symbols and relocations say sizes, alignments and places of 2^63 and 2^64 - 1: refused by the linker, a sound one read"
run 928_object_parts_runtime "an object divided into parts goes through its file and back; bytes, labels and references in no part, parts one over the other and references past their part are each found"
run 376_http_auth_runtime "HTTP authentication: challenges told apart, Basic tokens, Digest responses (RFC 2617's example) and Authorization values"
run 377_http_cookies_runtime "cookies read with libsoup's rules, written back and matched; a jar's policies, SameSite, prefixes, expiry, third parties and cookies.txt"
run 378_http_hsts_runtime "HSTS: Strict-Transport-Security read strictly, policies and their expiry, an enforcer's hosts and subdomains, its changes and file"
run 379_http_multipart_websocket_runtime "multipart bodies cut and written as libsoup does; WebSocket keys, accepts, protocols, extensions and permessage-deflate messages"
run 682_websocket_deflate_limit_runtime "permessage-deflate: a frame inflating past maxMessage too large, one of maxMessage exactly and 8 MiB under the default inflated whole"
run 683_tls_key_change_runtime "std.tls's client: a plaintext EncryptedExtensions after a ServerHello in one record refused (unexpected_message); after a HelloRetryRequest, a ServerHello of another suite or group refused; a key_share of group 0, never offered, refused; a message in records of a byte each costs no more than its bytes"
run 380_uri_message_runtime "URIs split, resolved (RFC 3986's examples), normalized and coded; HTTP heads read as libsoup reads them, written, framed, redirected"
run 381_net_runtime "IPv4 and IPv6 addresses, socket addresses, a TCP connection on the loopback, DNS queries and answers, names answered without a server, a name with the dot of the root at its end, what is no name"
run 461_logserve_runtime "logserve without the network: a request's head read (waited for, GET and HEAD, other methods, no HTTP/1, over the limit), the fixed pages a path names, the kernel log's gpu: lines, a saved log that is the log's beginning, a link's record in words, the text that grows; the limit's 2048, a query, a NUL and encoded dots in a path, a head a byte at a time"
run 488_kernel_random_runtime "the kernel's random number generator built for the host: its block function against RFC 8439's vector and std.crypto.chacha's at chance; what counts as a processor's random words (not zeros, ones or all the same); fit for secrets only when keyed from them; the same seed the same numbers, another seed, moment or request others; answers of every length, nothing written past them; the key anew at every request and in no answer; a thousand words all different, every byte value among sixteen thousand"
run 487_logpush_runtime "logpush built for the host against servers of the test's own, one without TLS and one with: the settings in every form (no file, empty, one line, CR LF, blanks and tabs, a line break after the token or none, GitHub's lengths of names, further lines) and what is wrong with them by a line's number alone; the names by the boot's date and the seconds since, the ROM by its bytes; the requests byte for byte (the path, each header line, the JSON with the base64 of a text and of every byte value, a branch), a whole kernel log of 256 KiB, the ROM and the log of the boot before asked for first and left alone when they are there; 201, 200, 401, 403, 404, 408, 409, 410 (an API version GitHub no longer serves), 422, 429, 500, a redirect not followed, a body that is no JSON, an answer cut off, a connection that says nothing, nobody listening; over TLS when the chain leads to the root given and the name is the certificate's, nothing sent when the root is not trusted, the name another's, the clock not set or no random numbers for a key; a test endpoint without TLS takes a test's token only; the token in no line it can say, also from a server that sends it back"
run 382_http_client_runtime "an HTTP/1.1 session against a server in a child process: kept connections, cookies, redirects, POST, chunked, gzip, HEAD, Digest auth, errors"
run 681_http_client_limits_runtime "a server in a child process breaking the client's limits: a 300 KiB head, a Content-Length of 2^64, two that differ, one past 64 bytes and a Transfer-Encoding past 256 bytes refused; a gzip body decoding past maxBody too large, whole or to a sink, one decoding to maxBody exactly read; a GET on a kept connection the server closes instead of answering asked again on a new one, a POST and a PUT not"
run 820_http_hpack_runtime "std.http.hpack: the header blocks of RFC 7541's Appendix C decoded, and encoded to the same bytes, on one table each, one of them of 256 bytes; every byte through the Huffman code and back; 1500 blocks between tables that shrink and grow; and what is no block refused: indexes past the tables, integers and strings that run over, paddings that are none, a small block that names one large entry ten thousand times"
run 821_http_http2_runtime "std.http.http2 against frames written by hand: streams mixed and fed a byte at a time, padding, CONTINUATION, 1xx, trailers, HEAD; RST_STREAM with its codes, GOAWAY, a cancelled stream's late frames; a reader that stands still holds up its own stream only, a body goes as far as the server's windows; 29 mistakes that end the connection and 19 that end one stream, each with RFC 9113's code; ten floods (settings, pings, empty data, CONTINUATION, priorities, window updates, 1xx, resets, a block too long, a list that swells) end it, an event stream of 80 minutes does not"
run 822_net_names_race_runtime "std.net's wait for many sockets ended from outside; the race of a host's addresses (one that never answers costs a quarter of a second, one that refuses nothing); a name's A and AAAA records asked together of a name server of the test's own, one that never answers one of them, answers what was not asked, loses a query, fails; and std.net.names (as root, with a resolv.conf of its own): a name asked for once in its time, by eight threads at once too, forgotten when asked to"
run 823_http_http1_runtime "std.http.http1: answers of HTTP/1.1 given whole, a byte at a time, in twos and in sevens, read the same: lengths, chunks with extensions and trailers, to the connection's end, HEAD, 204, 304, 1xx before the answer, two on one connection, Connection and Keep-Alive; and refused what is cut short, has two lengths, a length that is no number or too large, a chunk without a size or longer than it said, a head without end, or is no HTTP"
run 824_http_engine_runtime "std.http.engine against servers in processes of their own: requests share connections (HTTP/1.1 six to a host, HTTP/2 one), partitions do not; a connection the server closed replaced without an error, a POST not repeated, one dropped before the server's Keep-Alive time is up; REFUSED_STREAM and GOAWAY asked again, HTTP_1_1_REQUIRED and a server that agrees on HTTP/2 without speaking it over HTTP/1.1; three hundred answers beside one without end that nobody reads and that is given up at once; urgent requests first; 3 MB up, 9 MB down, an answer before the body was sent; nobody there, an unknown root, an answer cut short, one that is no HTTP; stop, with nothing left in memory"
run 825_http_coding_runtime "std.http.coding: gzip and deflate undone in pieces of 1, 2, 7, 1000 bytes and whole: a zlib stream and raw deflate, two gzip members, junk after the last, a body said to be gzip that is none, 3 MB out of 3 KB; one cut short or damaged told; a sink that wants no more; no memory left"
run 547_http_proxy_runtime "std.http.proxy: proxy URLs (credentials percent-decoded, the default port, other schemes refused), no_proxy's hosts (names and subdomains, ports, IPv4 and IPv6 addresses and CIDR ranges, *), the environment and brixOS's settings file; std.http.client's https:// through a CONNECT relay in a child process (request line and Host checked, the tunnel kept, Basic credentials, 407, 405 and an answer that is no HTTP as Error.proxy, the list going direct, a proxy not there) and proxy.open's tunnel"
run 558_x509_paths_runtime "std.x509's paths on chains as servers send them: a root and an intermediate signed by two roots, one expired (the search goes back and takes the path with the fewest flags), a root's distrust-after date, a P-521 root, authorities that all sign one another (the search stops after SIGNATURES_MAX signatures), a root's own constraints, names with control characters, explain's words"
run 559_x509_aia_runtime "an issuer the server left out, fetched: the authorityInfoAccess read, certificates from DER, PKCS #7 and PEM; verifyFetching with a fetcher of the test's (only when no path was found without, http:// only, no credentials, four fetches, 64 KiB, redirects, circles, a certificate that names itself, a fetched root trusted for nothing, the signatures counted across, the issuers kept); std.http.issuers against a server in a child process (lengths, chunks, 404, too large, slow, cut short); std.http.client to a TLS server that sends only its own certificate"
run 730_issuer_reach_runtime "how near an address std.http.issuers asks may be: addresses out on the network, a network's own and this machine's told apart at the edges of each range (IPv4, IPv6, IPv6 that carries IPv4); a listener on 127.0.0.1 gets no connection for a server that is not on this machine; no port below 1024 but 80"
run 731_x509_answer_hostile_runtime "certificates read from an issuer's answer with hostile bytes in it (DER, two after each other, PKCS #7, PEM of each; 60000 changes: bytes, lengths, cut short, parts twice and away) with nothing mapped past it or past the room given: no read or write outside, every range within what was read"
run 830_x509_remembered_runtime "std.x509's memory of what verified (verifyServer), the signatures checked counted: a chain again for the same host costs none, another server under the same intermediate its own only; another host, store, order or a changed byte is verified anew, failures each time; the time an entry holds by both clocks, never outside its certificates' time, gone when the clock went back; the number kept bounded, the one used longest ago first; forgotten; four threads at once"
run 831_tls_sessions_runtime "std.tls.sessions, the table of the sessions servers gave: TLS 1.3's taken once, TLS 1.2's kept until a newer one; their time by both clocks and seven days after the certificate was shown; the number kept bounded, of a key and in all; an owner's forgotten, and nothing put back by a connection begun before; freed; four threads at once"
run 832_tls_resumed_runtime "std.tls taking up sessions (setResumption) with std.tls.server on a thread and with answers made by hand: only for the same host, port, owner, partition and store; the clock, the certificate's end; forgotten, also while a connection is open; tickets broken, too old, with another secret, malformed, too many; a ServerHello that takes what was not offered; HelloRetryRequests that ask for nothing new"
run 833_http_engine_resumed_runtime "std.http.engine's connections take up TLS sessions: six requests on six connections, resumed for the same partition, not for another, not after tls.forgetEverything"
run 842_webkit_port_requests_runtime "the WebKit port's requests without WebKit: a thousand at once for one URL while the first answers go to the HTTP cache's files are all answered"
run 938_webport_pixels_runtime "the WebKit port's loops over pixels in vector registers, each against the one in plain Mlx over random rows of 1 to 40 pixels from any place on: SSE2's and, where the processor has it, AVX2's give the same bits and touch no pixel beside the row's; the blur's strips, blurred in place too; every byte as a channel and back"
run 843_http_http2_hostile_runtime "std.http.http2: 400 connections of frames right, wrong and turned, requests cancelled and memory running out meanwhile: no request gets another's bytes, none hears more after its end, nothing is read past its memory or left"
run 940_net_numbers_of_any_length_runtime "numbers with more digits than a word holds are refused, not wrapped, and end no program: a host all digits as an address, in a certificate's check and a ClientHello, an IPv6 scope, a no_proxy port and range, max-age with a clock that failed, the files of cookies and of HSTS policies read again"
run 942_http_parameters_of_any_length_runtime "parameters longer than the room for them, or cut off, are refused and end no program: a challenge's realm and nonce, coded values, a boundary, quoted numbers of HSTS and permessage-deflate, a line of the policies' file, and the client against a Basic realm of 300 bytes"
run 383_mime_xml_text_runtime "media types by a file's extension and first bytes as GIO guesses; XML text escaped four ways and names checked as Name, NCName, QName, Nmtoken"
run 384_crypto_mpi_rsa_runtime "integers of any size: hex, signed division both ways, powm, gcd, inverses, primes; RSA private keys: PKCS #1 and PSS signatures, OAEP and PKCS #1 encryption against Python's values, a key generated"
run 385_flate_gzip_runtime "gzip files written and read in pieces, two members as one, a plain file as it is, trailing data left, damaged and truncated members refused"
run 1040_flate_blocks_runtime "deflate in independent blocks by tasks: every length around a block's and a round's edges in each format read back whole, the joined check values right, one block or less as std.flate.compress, a stream in odd pieces as the buffer, the same bytes with one worker and with all"
run 1041_png_save_tasks_runtime "a picture of more than a block written as a PNG by tasks, RGBA and RGB with a stride of its own, read back as it was; the same file with one worker"
run 1050_nebula_jobs_runtime "Nebula's files written and read beside the window: a save writes the document as it was when asked, painted on meanwhile; a place that cannot be written and a cancelled save leave the file that was there; one file at a time, the same one asked twice written once; an autosave gives way; a broken and a missing file say what they said; the end waits for the file; no tile left; a thread that ended keeps no memory"
run 1052_nebula_file_actions_beside_runtime "Nebula's File menu while a file is written or read: Save returns at once and writes the picture as it was, Close and Quit wait for the file and ask when it was painted on since, a file that cannot be written keeps its document, Save twice writes the newer, Cancel leaves the file; Open brings the document when it is read, a damaged file its dialog; a task's end is for the document and image it was asked for, not for one made since at its place; Save and Revert at once, Open and a save over the file: in the order asked"
run 1053_nebula_save_while_painting_runtime "Nebula's documents made by chance and written by a task while edits drawn by chance go on (fills, strokes, undo and redo, layers added, removed, merged, rotated, the image rotated and cropped): the file is byte for byte the one written in place at the order, in OpenRaster, KRA and PNG; the document ends the same with and without; as many tiles in use"
run 1051_app_icons_beside_runtime "the launcher's icons made beside the loop: none read when asked for, the pixels loadIcon gives, a letter kept where there is no picture; from the cache the second time, a changed file made anew, cache files cut short not believed, the newer of two askings wins, a pipe as an icon is not opened"
run 931_inflate_copy_runtime "an inflater copied at every byte of its stream goes on as the stream itself does"
run 932_deflate_tune_chain_runtime "deflate tuned to chains of 0 to 3 makes streams that inflate again; the bound of nearly 2^64 bytes goes round as zlib's"
run 933_inflate_prime_runtime "bits given to an inflater before its input are not given back as the input's bytes"
run 386_hash_runtime "wyhash against its reference's vectors, words combined, autoHash and autoEql by type (integers, bools, enums, floats, pointers, optionals, slices, arrays), the string context"
run 772_hash_float_keys_runtime "floats as keys: a NaN put is found again, 0.0 and -0.0 two keys, f32 and f64, in structs and optionals; autoHash and autoEql agree on every pair"
run 387_hash_map_runtime "std.HashMap, AutoHashMap and StringHashMap: put, get, remove, rehashes, iterators, clone, a context with state; 100000 inserts and removes with every block given back"
run 388_array_list_runtime "std.ArrayList: append, insert, remove, pop, resize, a block taken out and given back; 100000 appends and pops with every block given back"
run 389_hash_set_runtime "std.AutoHashSet: insert, contains, remove, its iterator; 100000 inserts and removes with every block given back"
run 770_array_list_capacity_runtime "std.ArrayList: a length, a growth or a byte count that would wrap (2^64 - 1 elements more, 2^61 words) answered false at once, the list as it was, no block past half the address space asked for"
run 771_hash_map_capacity_runtime "std.HashMap and AutoHashSet: ensureTotalCapacity of counts up to 2^64 - 1 answered false at once, the map as it was, no block asked for whose bytes would wrap"
run 777_zero_sized_elements_runtime "lists, sets and maps over a type of no size: counted, taken out and given back, no block asked for them; a map from it to values"
run 779_array_list_owned_slice_runtime "a block taken out of a list is of the size of its slice: without memory to cut it null, the list as it was; every free with the length the block was given with"
run 390_heap_runtime "the program's heap: one wherever it is asked for, in the shared region, blocks and their footprints, a GiB reserved, the debug allocator over it under the leak check, deinit"
run 929_heap_trim_runtime "the program's heap trimmed: slabs with no block out, kept mappings and the pages of large free blocks go back, what is out stays as it is, threads allocate meanwhile"
run 775_page_allocator_alignment_runtime "blocks at alignments of 8 KiB to 4 MiB: aligned, of their own pages and no more of the address space, given back whole, resized, watched; a reservation; lengths that would wrap refused"
run 780_allocator_lengths_runtime "the heap, an arena and a fixed buffer at every alignment: lengths of 2^63 and more, whose rounding or place in the block would wrap, refused at once, new, resized and moved, the blocks given before theirs"
run 788_float_literal_branch_runtime "a float literal in a branch of an if or an arm of a match whose other branch is an f32 is that f32, to the bit: in either branch, negated, in an else-if, worked out of literals, kept, given on, returned and worked with; a tuple's literals where f32s are wanted; integer literals beside integers of 8 to 128 bits; an if decided at compile time has the type of the branch it takes"
run 392_demangle_runtime "C++ names as c++filt writes them (g++'s and clang++'s manglings) and mlx-cc's own spellings; names it cannot read; a cut text"
run 410_crypto_rsa_sizes_runtime "RSA keys of any size: a 64-bit modulus, 512 bits made and verified in its frame, 4160 bits (numbers and work on the heap) signed, verified and OAEP both ways, d alone, three primes; out of range refused"
run 431_tar_runtime "tar headers written and read back: short and split names, a directory's slash, a link's target, the checksum, a name that cannot be stored; an archive in memory"
run 432_local_module_alias_runtime "a module bound to a local constant in a body: calls, values and types through it"
run 433_narrow_integers_runtime "narrow integers canonical after left shifts, complements and narrowing casts"
run 434_packed_struct_runtime "packed structs: fields at bit offsets in one word of 1, 2, 4 or 8 bytes, read and written with shifts and masks, signed fields with their sign, literals and constants, @bitCast to and from the word's integer"
run 435_float_negative_zero_runtime "a float's negation flips its sign bit: -(0.0) is -0.0, in f32 and f64"
run 436_function_type_in_builtin_runtime "a function type where a builtin takes a type: fn, ?fn and [*]?fn in @ptrCast"
run 437_atomic_optional_pointer_runtime "atomics on an optional pointer: load, store and exchange of ?*T and ?[*]T"
run 438_global_address_initializers_runtime "module-level vars initialized with floats and addresses: functions, strings, another global's element; one address for a table wherever it is named"
run 439_function_before_declaration_runtime "a function named in a module-level initializer above its declaration: a table and a pointer before their functions"
run 440_endless_loop_ends_function_runtime "a function ending with a while true that no break ends; breaks of inner and outer loops, a continue that names it"
run 442_function_alignment_runtime "functions begin at multiples of 16: an address through an integer and back, its low bits free"
run 443_function_type_parameters_runtime "a function type with a function type or a tuple among its parameters keeps its own parameters"
run 444_statement_after_postfix_runtime "a line ending in .* or .? ends its statement: the next line's ( begins one"
run 445_constant_address_runtime "the address of a module-level constant, of this module or an imported one: a copy of its value in the function"
run 448_power_of_two_division_runtime "a division by a constant power of two and its remainder, shifted and masked: every integer type and divisor against the divisor read at run time, signed ones toward zero"
run 449_power_of_two_multiplication_runtime "a product by a constant power of two, shifted: every integer type and factor against the factor read at run time, a checked product that does not fit still trapping, elements reached by an index"
run 450_mem_block_moves_runtime "std's mem.copy and mem.set by blocks: the bytes a byte loop gives at the lengths where words, half-KiB blocks and pages hand over, sixteen alignments, overlapping copies both ways"
run 451_kernel_bytes_runtime "the kernel's Bytes.fill and Bytes.copy (block moves, words, bytes) built for the host: the bytes a byte loop gives at the hand-over lengths, sixteen alignments"
run 538_kernel_key_sources_runtime "the kernel's keys of every keyboard in one stream (keysources.mlx, built for the host): a key held on the PS/2 keyboard and on a USB one, on two USB ones, on three, down once and up at the last release, extended keys included; a key only one holds as it comes, typematic presses too; one keyboard's 0xE0 not another's; the Pause key's 0xE1 and its two codes out together as one unit, touching no key (another keyboard's Left or Right Control held through it, another's bytes between kept out of it); a keyboard forgotten lets go of the keys no other holds, an extended one with its 0xE0, and drops its 0xE0 or Pause under way; a source beyond the keyboards there can be refused"
run 539_compositor_scancodes_runtime "the brixOS compositor's reading of /devices/keyboard (scancodes.mlx, built for the host): the main block's codes as evdev's, an extended one after its 0xE0; E1 1D 45 KEY_PAUSE pressed and E1 9D C5 released, no Control and no Num Lock (a Right or Left Control held stays held, through the compositor's keyboard too, split across reads); a stray or broken-off 0xE1 costs no key after it; an 0xE0 before an 0xE1 dropped"
run 570_kernel_pointer_records_runtime "the kernel's stream of pointer records, /devices/mouse (pointers.mlx, built for the host) and std.os.brix's PointerRecord: a record's sixteen bytes written by the kernel's side and read by the program's, a later kernel's longer record stepped over by its size, a size that is none refused; whole records only, the oldest first, as many as fit; a report that changes nothing no record, a button alone one; the buttons those any mouse holds, a mouse forgotten letting go of what no other holds; a source beyond the mice there can be refused; the ring full: the two oldest records one (movement and wheels added, held to 16 bits, the later's buttons), what is read adding up to what was reported and ending with the buttons that are held, a release or a press made while nobody read not lost"
run 571_kernel_ps2_mouse_runtime "a PS/2 mouse's bytes into reports (ps2mouse.mlx, built for the host): the standard packet's three bytes with their signs, up on the mouse down on the screen; the IntelliMouse's fourth byte the wheel (id 3), a notch 120, towards the hand positive; the Explorer's (id 4) wheel in four bits with the fourth and fifth button, the wheel and the wheel sideways in six bits as QEMU sends them, the two buttons kept through a packet that does not say them; the stream kept in step: a byte that cannot start a packet dropped (bit 3 clear, an overflow bit set), a packet under way gone stale after half a second dropped, a four-byte mouse read as a three-byte one still readable"
run 572_kernel_hid_mouse_runtime "a USB mouse's reports read by its report descriptor (hidmouse.mlx, built for the host), the descriptors of mice as they are written out: the plain wheel mouse's, QEMU's usb-mouse's (five buttons), a Logitech receiver's (reports numbered, sixteen buttons, 16-bit movement, the wheel and AC Pan), a Logitech Bluetooth mouse's (12-bit x and y packed, AC Pan in four bits), one with the wheels' Resolution Multipliers as Feature items, pushed and popped, and the shape a real machine's mouse reported (32 button bits, 16-bit movement, the wheel behind, other reports beside it), a keyboard's with a mouse in the same interface (the buttons a list of usages, the wheel and AC Pan 16 bits), one with a pointer by its place before the one by its movement (the wheel and the buttons are those of the report that has the movement), a trackball's with nothing at a byte's edge; usages before their page, the wheel in a report of its own, a tablet's absolute x and y read as the boot protocol's three bytes, reports of other numbers and short ones, descriptors cut off in every place, long items, sizes beyond any report, fields of no bits and of 64, more fields than usages; 4000 descriptors made up from a mouse's items: no byte beyond a descriptor's or a report's end read; the wheels in 120ths of a notch, towards the hand and to the right positive"
run 573_kernel_ps2_port_runtime "the kernel's bring-up of the PS/2 mouse (ps2port.mlx, built for the host) against an i8042 with a keyboard and a mouse written out as a table (tests/support/i8042_card.mlx): no controller, one that takes no command, one that does not say its configuration, nothing on the auxiliary port (said by the controller or not: the port's interrupt left on), a data port that always has a byte and never the one waited for (the clock ends the wait); a mouse that takes no knock, the first (id 3), both (id 4), one left at id 4, one that says no id, one that stops answering, one that asks for a byte again, a slow one: the bytes each is sent, its kind, the configuration left as it was but for the port's clock and interrupt; the keyboard's bytes that come meanwhile kept in their order (twelve waiting, keys between the answers), a key's code or a packet's byte at the data port when the configuration is asked for not taken for it; a mouse the firmware left reporting found whatever its packet holds (0xFF, 0xFE once and twice, 0xFC, 0xFA); every wait within its deadline"
run 900_kernel_sound_runtime "the kernel's sound layer (sound.mlx, built for the host), a ring of frames for each sound output between a program's handle and the device's driver: an output's slot and its record byte for byte (the kind, the format, a period of 480 frames, a ring of 1920, the name); one holder at a time; a full ring takes nothing more (would_block) and a period fits again once the driver took one; of a write that is no whole number of frames the whole frames alone (7 bytes 4, 3 bytes 0); a writer that stops without closing: silence, the device still wanted, no frame heard twice, and one underrun for the gap however many takes find too few until frames are written again; a new holder starts from nothing, no underrun before its first write; the device gone while it is held: peer_gone until the holder lets go, also with another device in the slot (another generation), which plays nothing of what was written; a take told its room writes nothing past it, also late for a slot that is another device's with frames twice as large (the whole frames that fit, the others left for the next take, no underrun for a small room); eight outputs and no ninth, a freed slot the next one's, each with a ring of its own; more than 2^32 and 2^64 frames played: the order kept, the count going on; frames of one, two, six and eight bytes with 1920 of each in a ring, a format with a frame larger than eight, no channel, no rate or samples of no whole bytes refused; a name longer than 64 bytes cut between two characters; takes of a driver's packet sizes (48, 44 and 45, one, a period, more than the ring holds) against a writer ahead and one behind, on frames of four bytes, one, two, six and eight, held against a plain count; a slot without a device and numbers that are no slot; a gap the system caused, as a driver says it, one underrun, the short take of the same gap none more"
run 901_kernel_sound_node_runtime "brixOS's sound outputs as nodes (vfs.mlx, files.mlx and native/objects.mlx over sound.mlx, built for the host): /devices/sound/N there from sound.add to sound.remove and from those two calls alone, a device of 128 bytes, mode 0600, the mouse's user's, a line in the kernel's log; an open to write holds the output and a second one is busy, an open to read alone works beside it and reads the record whole, in part and to its end; the ring's 1920 frames taken, then a write that waits (would_block for STREAM_NOW) and a state without WRITABLE until the driver took a period; a copy of the holder holds as well, the output free with the last of them and its ring empty for the next; the device gone: the node out of the directory, write and read peer_gone, the state PEER_GONE and WRITABLE; another device in the slot is another node, busy until the old holder closed; a process ended with handles open holds nothing; no memory for the node, the output without one and a line in the log"
run 904_kernel_hda_runtime "the kernel's HD Audio driver (hda.mlx and hdacodec.mlx, built for the host) against a controller that is a table of registers with a codec that answers verbs from a widget list (QEMU's intel-hda and hda-output as that QEMU answered, a Radeon's HDMI codec in its shape): the widget walk by itself (one analog output in QEMU's list, one digital output a pin in the Radeon's, before revision 3 and from it on, with each converter in one of them and nothing resting on the node numbers, a pin without a connection list no output, connections that go round, two pins before one converter, connection lists with a range, long ones, ones that are not valid, the format words, a way's verbs through a selector and a mixer); the controller brought up as probe does it (its line and the codec's in the log, the pins, the analog output started as Line out, of a board's chip with a pin a jack one output and no more, named by its pin: a stream descriptor with the format word of 48000/2/16, a list of four entries, the converter's stream and format verbs, the pin's enable); frames written: the stream started as Linux starts one (held back by SSYNC, told to run, let go once its FIFO is ready or the wait is over) on a buffer of silence, the buffer holds the frames once the first entry was played, a completion interrupt fills exactly one entry again, the tick does where no interrupt came, two entries played between two looks, an underrun; the stream stops once the writer let go and what was taken is played; stopOutput: the stream stopped and reset, the device gone and its slot another's at once without a frame taken from it, the pages back, the pin BUSY until the reset is through; the Radeon's pins started the general way (the converter's digital enable, the pin's enable, stream and format; none of patch_atihdmi's verbs), periods of 448 frames (a multiple of 128 bytes) at 44100 Hz, more outputs than stream descriptors: no slot and nothing written anywhere, a plug pulled said by the codec and read; a controller without rings and without an interrupt (immediate commands after a verb's wait, the tick alone); rings that answer nothing; an immediate command register that stays busy (read once a step, the verbs given up after a verb's wait); a function group slow to wake; no codec; a link that never leaves its reset; memory the controller cannot reach, before it is driven and at an output's start; the ticks held off for longer than the buffer plays: no frame heard twice from then on, counted and said where a writer's frames were in the buffer and not where silence was, nor right after a stream's start; a function its firmware left in D3hot or D2 told to come to D0, no register of it touched for 10 milliseconds, its address written back where that way reset it, one that stays there not driven, nothing written into the configuration of one in D0 or without the capability, and one underrun in the record for it, also where the ring has too few frames for the buffer"
run 902_kernel_usb_audio_runtime "a USB sound card's configuration read and its packets sized (usbaudio.mlx, built for the host), the configurations of devices as they are written out: QEMU's usb-audio's (48000 Hz alone, a synchronous endpoint of 192 bytes, no sampling frequency control), the RODE NT-USB's (seven rates, a synchronous endpoint out that takes a rate, an asynchronous one in, two feature units of which one is the output's), one with 44100 Hz alone, one that only records; the setting and the rate chosen (16 bits stereo at 48000 Hz, else at the highest rate below, else the first setting with plain samples; rates as a list and from a lowest to a highest), the feature unit on the way behind a mixer and a selector; not found: a device that only records, an asynchronous endpoint (still said what it is), 24 bits in four bytes, samples that are not PCM, another version of the class, a configuration the caller has not all of, an interface or endpoint descriptor shorter than it is; a descriptor of no length, of one byte or running past the end ends the reading as it ends Linux's (a stream that was whole before it is found, one that was not is not); each read where it ends at a page that is not there, 6000 with bytes changed at chance: no byte beyond the end read; 48 frames in every millisecond's packet at 48000 Hz, 44 and 45 at 44100 Hz (441 in ten packets, 44100 in a thousand), the same at counts near 2^64, at high speed's 125 microseconds and every two milliseconds, the most frames a packet of a rate has; a rate's three bytes, 48000 as 80 BB 00"
run 903_kernel_usb_isoch_runtime "a USB sound card on brixOS's USB driver (usb.mlx, built for the host against an xHCI controller played by a thread; the card QEMU's usb-audio by its configuration): plugged in it is a sound output, the controller given the isochronous endpoint (out, its packet's size, no retry, the interval as Linux counts it) before the device its setting, then the rate where the endpoint takes one, the feature unit's mute off and each volume to its loudest (controls it has not passed over), the product's name the output's (a letter outside ASCII a question mark; none: a sound card); nothing queued while nothing is written, eight packets of 192 bytes ahead on a controller that signals (an event every fourth, each to start as soon as possible), 24 on one that is polled, one more for each that is done, what was written heard in its order over a second and around the ring's end, silence when the writer stops; an empty ring no error, packets that ended with one and a missed service counted and said once a second at most; a card that takes no packet for a second said once and its frames taken at the clock's pace until packets are done again; pulled out while it plays: the writer told, every page back; no output for a card that refuses its setting or the rate (the endpoint given back), whose packets do not hold the rate's frames, whose configuration is longer than is read; a packet every four milliseconds, a high-speed card's every 125 microseconds; a third card beside two, a mouse beside a card; a controller that gives no word about the endpoint in time; the packets run out while the writer's frames wait: one underrun a gap, on a controller that says its ring was empty and on one that does not, none where the stream begins or ends; an event asked for within the packets ahead, however few they are; the feature unit asked about the channels the setting has"
run 905_gpu_audio_runtime "the Radeon's audio on HDMI and DisplayPort as a plan of writes (gpu_audio.mlx, edid.mlx's audio, built for the host) against cards that are tables, their azalia endpoints behind an index and a data word each (a register in its endpoint alone, emptied by the cards' reset): what an EDID says of sound (the descriptors of the first audio block, the speakers or Linux's 5, the name, the ids; cut off at every length nothing beyond is read; revision 2, blocks that do not add up, a speaker block of another length, one that names no speaker); N and CTS by Linux's table and its rule for another clock; the writes for an HDMI output at 3840x1080 and at 1080p and for a DisplayPort output, register, bits and value in order, against lists written out from Linux 6.6's dce_audio.c and dce_stream_encoder.c, the timing given beside a plan that holds none (the audio clock packets, the channel status, the endpoint's descriptors with the rates the blanking has room for, the sink's name, the audio info frame sent, the endpoint enabled, the samples last); no write to a word that is not the output's audio's; the card's audio clock a plan of its own (planDto: DTO 0 from an HDMI output's pixel clock, DTO 1 from the DisplayPort reference clock, the generator's output given beside the plan); which endpoints the card is strapped with, by their port connectivity, and the one an output takes (its front end's number, else the first free one, else none); dce_aud_hw_init's writes, once before any endpoint is used; nothing planned, and the reason by its name and in words, for an EDID without sound, straps that forbid HDMI audio (DisplayPort does not ask them), an endpoint the card has not, a timing that is none, no clock; a plan without room for the steps none by its count; no refusal for what is played (a monitor that lists AC-3 alone, or 48 kHz alone); turned off after being turned on, every bit that sends something is as it was, the stream of DisplayPort's secondary packets kept when another of them is on"
run 906_gpu_audio_follow_runtime "the sound of a Radeon's outputs follows their picture (gpu_sound.mlx, with gpu_audio.mlx's plans, gpu_set.mlx's carrying out of them, gpu_change.mlx and gpu_together.mlx where they call it, and hda.mlx, built for the host) on the user's card as a table with the card's HD Audio function beside it: with no HD Audio function, and with a monitor that takes no sound, the boot's and a mode change's writes are the picture's alone, no node, the reason said once each; a monitor that takes sound: the picture's writes first, then the card's audio clock and the audio's, a node named by the wire and the monitor, N and CTS the pixel clock's; a mode change: the old node gone before the first write and its writer told, the HD Audio driver asked again at the ticks, a node a few ticks later, N and CTS the new clock's; the monitor pulled: the node and the display's side off, plugged in again: sound again; a card whose update bits read 0 and whose endpoint data reads another word: its node all the same, a line a register once; a controller with no stream left: refused at once, the reason once, the display's side off again, nothing asked after it; one whose old stream does not come free: asked for a second, then its own reason; an output the HD Audio driver takes back by itself: the display's side off, the reason once, and another output that has the slot since neither stopped nor spoken of, the reason said too when a mode change or the monitor's going finds it first; another monitor of the picture's size with another timing in place of the first: one node, after the due change, none before it, also when the switch judges that monitor only after the EDIDs of others are read (one that does not answer, one whose reading gets nowhere, one on DisplayPort) or after a mode refused meanwhile, and sound after a few seconds where such readings do not end; the change to its timing failing once: sound for the timing that runs until the second try; a picture no connector is known to show: said once, not while a change is due, sound once it is known; a change that fails and goes back, the cable moved to the other HDMI output (another front end, endpoint and pin), a codec that answers no verb: the picture's writes, the way back's among them, those without sound; a boot that keeps the firmware's picture (and sound once a program sets a mode there, by HDMI though the firmware sent DVI), an EDID that is not read (a readable monitor after it: sound), the straps, a DVI signal, a blanking without room, no clock: nothing written, the reason once; the card's audio endpoints counted once, six, four (a connector on front end 4 then has the first free endpoint, 0, by its registers, by what the front end listens to and by the codec's pin 3, other outputs beside it their own, and one too many none) and none; dce_aud_hw_init's writes once, after the count and before the audio clock; a codec without the endpoint's pin: no sound rather than another endpoint's; on DisplayPort the boot's move, a mode change and the link trained again likewise; HDMI and DisplayPort together: two nodes, pins and endpoints, the audio clock the HDMI output's and not written again for the other, the DisplayPort one's (DTO 1, the reference clock) when that goes, nothing written for it when the last goes; a change that came back leaves the sound that was, one that left a state nobody planned, or one not known to be the one of before, none"
run 907_kernel_hda_radeon_runtime "what the kernel's HD Audio driver does for a Radeon, held against Linux 6.6 on the same fixture (not run on hardware): the verbs of a start on a digital pin and of its end, one by one in patch_atihdmi's order, for a codec before revision 3 (slots by pairs) and from it on (slot by slot, the ramp), by the pure functions and as the codec gets them, through the rings and the immediate registers; high bit rate audio turned off only where the pin can do it and has it on; the four ids of patch_atihdmi and no other (the same widgets under another maker's number and QEMU's analog output get the general verbs alone and start); a verb without an answer: no output, said once, nothing more sent; the controller of ATI's HDMI ids (hda_intel.c's presets) beside one of another maker: for one that does not snoop every byte it reads flushed from the caches and every answer read past them (a card that sees only what was flushed plays a tone whole), the traffic priority bit in SD_CTL after every reset, neither for the others; the position from LPIB, no position buffer, TCSEL not touched; no frame above 2^40 for ATI's, above 2^32 beside an SB600's bridge or by GCAP; eight output streams where GCAP names none; every id of the table with its own line in the log"
run 559_compositor_loop_count_runtime "the compositor's count of what its loop does (loop_count.mlx, pure): a turn is for nothing when its wait came back before its time and nothing was served, by the wait's length and not its answer alone; the tallies of turns, of what was ready by kind and of failed waits; five seconds with more than a thousand turns for nothing are said with the kind ready most, the first ten periods each and then every twelfth; a model loop whose every wait fails turns 500 times in five seconds with the rest (as long as the wait was to last, 10 ms at most) and a million times without it, which the spin line then says; each answer of a failed wait is said once, with the kinds that cannot be waited on alone; who asked for a frame (commits, the pointer alone, animation, the counter); the perf line's end letter for letter"
run 453_splash_squeeze_runtime "ignition's frame brought to a narrower display's width (a picture drawn for the screen's shape): means by hand and against whole numbers, parts as the whole, nothing outside their reach"
run 470_canvas_loops_runtime "std.ui's pixel loops against the plain loops they replace, bit for bit: a colour over a pixel at every coverage and alpha, runs of pixels stored, clear, fills, rounded fills, outlines, scaled images and rows of coverage at chance (sizes 0 and 1, boxes off each edge, both byte orders), text against its glyphs' coverage, text a character to a cell against each character cut to its cell"
run 471_terminal_cells_runtime "std.ui.terminal draws the cells that changed: after writes, scrolls, clears, the alternate screen, the history, selections, another cursor, resizes and colours at chance the picture is the one drawn whole, the cells drawn are exactly those that changed (after the rows it moved), a line more at the bottom moves the rows and draws that line, nothing changed draws nothing; dim text is the mean of its colour and its background, on white too"
run 525_std_drawing_arena_runtime "what std runs every frame takes none of the value arena (std.turns) at a call and gives the old bytes and pixels: appendUnsigned, appendSigned and appendHex at every length cut at every capacity; drawText and drawCells on and off the canvas, a line wider than a row of coverage; drawImageRect across its parts; ui.next; a frame of widgets in a clip, a terminal's frames, the file chooser's; the look an app takes every frame (theme.at, std.ui.scheme.glass) with the desktop's colours and without, at every lightness"
run 457_block_map_runtime "brixfs's map of the blocks in use (a bit a block by words, with the count) against a loop over single bits: runs marked and let go at chance, the first free block, what a second map keeps; the runs of a page"
run 458_commit_frees_replaced_runtime "how brixfs's store finds its free blocks, on a model with the store's map: commits that let go what they replaced and mark the rewritten files again, snapshots kept, the disk run full: after each step the map is what a walk over every root marks"
run 441_types_across_import_ring_runtime "records of three modules that import one another naming one another: pointers, records inside, a function type, sizes"
run 413_git_runtime "git object names, deltas applied, commits parsed, this checkout's HEAD read and its commits counted, a directory without a repository"
run 797_outside_digits_runtime "numbers of more digits than a word holds in a time zone's rule, an XKB rules file, a commit's time: read, not the program's end"
run 418_h264_stream_runtime "H.264 parameter sets into the Vulkan video structures, every access unit of WebKit's test.mp4 as a picture with its references and slices, the DPB's output order against the file's presentation times, Annex B framing, a cut SPS refused"
run 422_h264_cpu_decode_runtime "WebKit's test.mp4 (Main profile, B frames) decoded on the CPU through std.mp4 and std.h264: every picture, in presentation order, the planes' CRC-32 the reference decoding's"
run 671_h264_sps_sizes_runtime "H.264 SPSs whose crop offsets and field height overflow 32 bits refused as corrupt; small cropped and field SPSs sized right"
run 672_h264_poc_range_runtime "H.264 picture order counts from values near 2^31 (a bottom field delta, POC type 1's offsets, a memory management difference) refused as corrupt; small ones counted"
run 673_h264_slice_header_range_runtime "std.h264.decode's slice header: QP deltas, deblocking offsets and list modification differences near 2^31 refused as corrupt; a QP of 51, offsets of -6 and 6 and a modified list decoded"
run 674_h264_weight_range_runtime "std.h264.decode's explicit weights and offsets outside -128..127 refused as corrupt; those at the ends of the range decoded"
run 934_h264_interlaced_runtime "an interlaced H.264 stream, no slice of which std.h264.decode takes: refused, each picture grey, with and without threads"
run 452_gpu_display_readout_runtime "the kernel's read-out of a Radeon's display controller built for the host, on register tables: a picture the card scales (and what would be set for one of the monitor's size), one in borders, one sent as it is, controllers off, states that do not fit, the frames in a second, the raw dump, flags beside the fields that are read, every controller at its own numbers"
run 459_edid_timing_runtime "the kernel's reading of a monitor's EDID built for the host, on blocks written from the standard's layout: the preferred timing, the least demanding of several of the monitor's size, the own mode only in a CTA-861 or DisplayID extension, the 1080p timing of the standards, wrong checksums, no EDID, interlaced, stereo and slow timings, a CTA block filled to its end"
run 460_gpu_mode_set_runtime "the kernel's plan for a monitor's own mode on a Radeon's display controller and its carrying out, built for the host, against a card that is a table and writes down every write: the sequences for a picture the card scales and for a timing set on DisplayPort, word for word as worked out from Linux's code; where the waits stand among the writes; no write when the boot keeps the firmware's picture, a link without room, HDMI, a picture of the kernel's on another adapter; the firmware's state back after a write that does not hold or a state that does not come at every step, frames that stand or run at another rate, the memory interface running dry"
run 472_atom_interpreter_runtime "the kernel's interpreter for a Radeon's firmware tables built for the host, on tables assembled by hand against a card that is a table: moves into every kind of destination, every part of a word as source and destination, the operations, products and quotients of 32 and 64 bits, compare, test and the seven jumps, switches, calls with the parameter space moved on, data blocks, the register block and the ROM's indirect register programs, the scratch, waits, the PCI and IO port modes as Linux has them; what stops a run and says where: an opcode that is none, reads outside the ROM and a table's own space, lists that are too short, a table that calls itself, loops without end by count and by time, hands that may not write or do not reach"
run 473_gpu_rom_runtime "the kernel's reading of a Radeon's video BIOS ROM built for the host, on ROMs the test makes: what holds a ROM and what names it, the tables a mode set runs, the firmware information's clocks, the connectors with their transmitters, pins and lines and which one a DIG block is, the log's lines; the ROM out of an ACPI table VFCT, through the PCI expansion ROM and through the card's ROM registers with every word written put back; a wrong checksum, marks and lengths that are wrong, lists that are too short, pointers outside, display paths and records that do not end"
run 474_gpu_tmds_sequence_runtime "the kernel's mode set on a Radeon's TMDS output through the card's own firmware tables built for the host, against a card that is a table and a ROM whose tables write down what they were told: the whole change for a monitor's own mode by HDMI, every write and every table's run with its block in order, as worked out from the sequence's document; no write and no table run when the boot keeps the firmware's picture; the way back write for write and run for run; a failure at every step (a write that does not hold, a state that does not come, a table stopped by the card, one that writes nothing, does not end or has an opcode that is none, timing words not as told, a PLL that keeps its clock, no frames with the transmitter off) and the firmware's state back after each; the registers alone before any table has written; a table that fails on the way back; the display engine's clock raised and put back; the firmware's own mode set again; an output that sends HDMI already; another controller, encoder, PLL and connector; a PLL a little short of its clock; a way back on which the card does the same wrong (not said to be back), a register that stays (said by its number); the longest dark time said beforehand"
run 475_gpu_tmds_blocks_runtime "what the kernel's mode set on a Radeon's TMDS output tells the card's firmware tables, and when it plans nothing, built for the host: the parameter blocks byte for byte against the bytes worked out from Linux's atombios.h and command_table.c (the pixel clock, the transmitter on and off, the stream, the controller, the timing, the display engine's clock), each back end's PHY, PLL and encoder, the AVI info frame, the timing's words; what a monitor's EDID offers (every timing of its size, the HDMI blocks, extension blocks not passed on); the timing and the signalling chosen (HDMI for an HDMI monitor also where the firmware sends DVI) and the link's limits; every reason for no plan with its line and no write: no ROM, a table missing or of another revision, an output that is not TMDS or has no PLL, no connector in the ROM or one of another kind, a hot plug pin that is not placed, a clock of another source, no frames, no way back, no front porch, no RGB, a display clock that cannot be trusted or raised, nothing to rehearse"
run 480_gpu_dp_sequence_runtime "the kernel's DisplayPort link trained by the driver itself, built for the host, against a card that is a table and a monitor behind its AUX channel that is one too: a link that is too slow taken down and trained at the rate and lanes the monitor's own mode needs, every write, table run and AUX transaction in order as worked out from the sequence's document, and the way back to the firmware's own link event for event; every rate and count of lanes; a link that is not trained; a link that has room kept and its lanes read afterwards, trained again when the monitor loses it; the firmware's own link taken down and trained again; the asking alone; no write, table or transaction when the boot keeps the firmware's picture; rounds that take what the monitor asks for, with the waits; a training that fails each way there is, four tries with the link down between; a failure at every write, table run and access to the monitor and the firmware's state back after each; a way back whose table stops, whose link does not train, a register that stays (none of them said to be back); another controller, front end, back end, hot plug line and AUX channel; the longest dark time said beforehand"
run 481_gpu_dp_link_runtime "what the kernel's DisplayPort link rests on, built for the host: an AUX transaction's register words one by one against the words worked out from Linux's dce_aux.c, pins taken and given back, a channel that is off or watches another line; the tries of an access (a monitor that puts off, answers short, late or not at all, refuses, a hot plug line that is low, a channel the card's microcontroller holds); the monitor's EDID through the channel's I2C bridge; what the asking reads and in which order, a monitor in D3, capabilities from 2200h, every reason a monitor is none to train; what a rate and lanes carry at the edges, Linux's order of choice, the waits, the pattern and drive bytes, the next drive, the lanes' judgement; the transmitter's blocks for a link byte for byte; a DisplayPort connector's AUX channel and rates as the ROM names them; every reason for no plan with its line and no write: no ROM, a table missing or of another revision, no connector or one of another kind, a hot plug pin or DDC line that is not placed, a monitor that is none to train or holds another link, no rate and lanes that carry the timing, a display clock that is too low or cannot be trusted, no DTO, sync pulses elsewhere, several streams, a picture on another adapter, a monitor that does not answer, nothing to rehearse"
run 499_gpu_dp_clock_runtime "the display clock raised for a Radeon's DisplayPort plan, built for the host, against a card that is a table whose clock table does what the user's ROM does: the user's card's 118032 kHz raised for 3840x1080 (326350 kHz) and 1920x1080 by two table runs after the scratch words, what the DTO divides looked at, then the change event for event and step for step as on a card whose clock is enough; 1280x720 kept with nothing raised; a link that has room trained when the clock has to be raised; the look failing (the modulo, the reference clock's divider) with nothing of the output touched and the clock back; a reference clock the table moves for good (not said to be back); a failure after the output was touched (the clock's two runs last, the firmware's divider again); a reference clock's run that writes nothing (no failure, there or back); a modulo looked for as read; a TMDS plan as before"
run 482_display_choice_runtime "what the GPU's driver does with the display at a boot, chosen in the one image, on the host: the keys (f n r a, either case, of every character a keyboard gives) and the choice each stands for; what the machine remembers (one byte, F or N; anything else is none) and what the loader writes after a key for every size and first byte; the image's word; every combination of key, remembered variable, image word and what the firmware let the loader do, through the word the loader hands over: the key, then what is remembered, then the image, then the monitor's own mode; a word of 0 and one without the loader's mark; beside every combination how the card's engines go with no digit, each digit and no loader for them (by themselves, later, exactly where a keyboard was read, no digit held and the display is not the firmware's); that only the monitor's own mode and the rehearsal let the driver write; the log's lines word for word, with what is said of a firmware without a keyboard or a variable store, a write refused, something remembered that is no choice; how long the loader looked; the loader's own lines; and the EFI loader's own part run here against a firmware that is a table: every key list with every variable and every answer to a write, a key that comes after 0 to 40 looks without one, a keyboard that never runs out or fails, a firmware that lacks its keyboard, its waiting, its variable store or its console (nothing that is not there is called), the word it hands over, what it writes, what it says, the registers and the stack as it found them"
run 483_gpu_plug_detect_runtime "the kernel's looking for the monitor on a Radeon's connectors built for the host, against a card that is a table and ROMs made here: each connector's hot plug line read as Linux reads it and said, each of the six lines at its own block and its own bit of the pins' word, a block that is off, a pin held as a plain pin, a line that changes and rests or never rests, connectors without a line; the detection in every case (the firmware's output with a monitor, without one, a monitor on an output the firmware did not start, two plugged, an adapter, a DisplayPort link, nothing started, two outputs, a ROM without records); that no mode is set on an output whose line says for certain that nothing is plugged in, and on every other; the lines looked at again and again against a clock that is the test's: an unplug at the second look that agrees, a plug after Linux's filter time, a short pulse, a bounce, a plug shorter than the filter, a block that goes off and comes back, each change said once; a line whose two sense bits differ for good said once as one that cannot be read; every kind of connector; what serves a connector read anew at a change; an hour of ticks on a still card; all lines toggled at random with no change lost or given twice; pulses of every length around Linux's times at every phase; no write in all of it, and no read at a tick without a look"
run 484_gpu_ddc_edid_runtime "a monitor's EDID read by the kernel over a DDC line with a Radeon's I2C engine built for the host, against a card that is a table with an EDID memory behind each line: a connector's line out of the ROM's table; the first look and a block behind its segment pointer write for write, look for look and pause for pause as worked out from Linux's dce_i2c_hw.c, with every engine and pin word as it was found afterwards; each line at its own words, a pad left in AUX mode; EDIDs of one, two, four and eight blocks; nothing on the line, a missing acknowledge once and every time, an engine that stays busy to Linux's bound and is reset, its time limit, a run given up, a block whose sum is wrong once, always and in an extension, a base block of nothing, a word that does not take its old value back, everything that refuses before a write; the same reading a piece a tick without a pause; the asking at boot (who, what is said, the EDID held against the loader's) and while brixOS runs (asked when plugged in, once more a second later, forgotten when unplugged, one at a time, nobody without hands, a reading dropped when its monitor was pulled and another plugged in meanwhile); every line with the engine's words holding anything beforehand, a missing acknowledge at every message of every transfer, an engine that never finishes under a clock that stands still, 255 blocks named, a failure that stays in the status word; an hour of ticks and a minute of moving the monitor with hands lent"
run 485_gpu_switch_runtime "the monitor followed from one output of a Radeon to another by the kernel, built for the host, against the user's whole card as a table (five connectors, the card's tables as programs of the test's, an I2C engine with an EDID memory behind each DDC line, the hot plug lines by a script): at boot the monitor on the firmware's output (nothing decided, the plain plan's writes one for one; at 148.5 MHz by HDMI for an HDMI monitor though the firmware sent DVI, by DVI for one that is none), on the other HDMI output (the picture brought there, the transmitter made ready first, the old PLL powered down), on none, on a DisplayPort output, under the choice that writes nothing, with the firmware's output's line not judged, on a card whose firmware started no output; while brixOS runs the cable moved from HDMI to HDMI and back and to DVI and back (every table run in order with its block, the picture's memory untouched, nothing cleared), the monitor switched off and on and to another input and back (nothing written), the output found not sending on its return, a second monitor, the monitor pulled with none elsewhere and plugged in again, a monitor of another size, two monitors elsewhere (HDMI first), a monitor that answers only when asked a second time, a move that waits while another EDID is read, something that gives no EDID, the choice that only asks; the transmitter's init disturbing the running output (taken off, its frames stopped, its frames at another rate); a failure at every write and every table run of the move with the state of before back after each and the move tried again; a move given up after three tries"
run 486_gpu_switch_plan_runtime "the kernel's plan that brings the picture to another output of a Radeon, built for the host, against the user's whole card as a table: HDMI to HDMI byte for byte against the study (the transmitter's init, the hot plug select, the old output down, the old PLL powered down, the new PLL, the new front end, the way back), without the init, to DVI, a timing a DVI link cannot carry, the front end when the back end's own is taken and when every one is, every refusal (DisplayPort, a back end on already, a connector of another kind, no hot plug line, no PLL, the ROM's two sides disagreeing, the picture kept and the monitor of another size), the same-size rule, the clock the way back asks for, the plan for the same connector step for step the plain one, every line of it that differs for an HDMI monitor at a clock a DVI link carries where the firmware sends DVI, and the signalling of every other connector, monitor, firmware and clock, another controller and the other pair of outputs"
run 493_gpu_engines_found_runtime "the kernel's first look at a Radeon's engines (step S0) and how far a boot goes, built for the host, against a card that is a table as the user's RX 580 answers: the digits 0 to 7 of every character a keyboard gives, the stage of every word the loader can hand over with every display choice, with and without a loader and a keyboard (no digit: the highest stage, left to the system's request, where a loader read a keyboard and the display's choice is not F; F holds every stage back), its line word for word, the display's part of the aperture; the EFI loader's own part with digits alone, beside a letter, twice, after looks without one, without a keyboard; S0's lines on the user's card, only the three index words written and each left as found, the GART's place by Linux's rule; the SMC running, no AVFS, another list version, every memory columns field, a soft key, a file missing, cut short or of another header, no GFX_Info, no ROM, a host path word said with its record, the VGA words; a card left running said at stage 0 and halted at stage 1 write for write; every refusal"
run 494_gpu_engines_memory_runtime "the kernel's stages 1 and 2 toward a Radeon that takes commands, built for the host, against the same card: the aperture divided and the driver's part proved (M1), the GART turned on (M2) and the interrupt ring brought up (I1) write for write in the study's and Linux's order; the host path's 160 surface words as S0 says them (a line for each run of records alike, the sixth words, the words beside them) and as M2 clears them in Linux's order, watched: the user's machine's records cleared with M2 and I1 passing, a record with bounds cleared alike, a word that keeps its value said, a record that tiles the driver's part, one over the picture, one over the default page alone, a clear that moves the index window alone, one after which the processor's writes do not land and a clear that changes the picture each written back with M2 refused, the host path's register flush after the 160 and after every way back (words taken only at that flush), its read cache emptied before each read of the look, the two ways to the card's memory differing before the clear refused with nothing written; every refusal before any write; every self-test failing (a word that does not hold, the word beyond the aperture, a register that does not hold, a fault, a GART entry that reads back otherwise or that the card does not see, a storm, a write pointer not written back, a busy ring, entries whose interrupt does not come, the picture minding, the card gone) with every register as the firmware had it afterwards; a card without MSI; the way down; no register of the display's written anywhere"
run 500_gpu_engines_firmware_runtime "the kernel's stage 3 toward a Radeon that takes commands, built for the host, against the same card with an SMC that answers as the study expects: the digits 3 and 4 and their line; the SMC's firmware uploaded and started in protected mode write for write as polaris10_start_smu (the start's trigger said, not judged; the version word the uploaded payload's own word 5), Linux's AVFS default levels into the SMC's table after its start on a card with the fuse (each word kept, written as smu7_copy_bytes_to_smc writes it, read back, the boot MVDD's word keeping the low half the card holds; no message, so an SMC that would fail PerformBtc or answers nothing once running changes nothing of them; none without the fuse (bit 0 of its word) or for an SMC found running; each of their failures, at 85 C itself, putting them back before the SMC is held in reset), without protection, found running (nothing uploaded, no trigger); the engines' firmware loaded through the SMC: the copies at Linux's places through the GART, the list word for word, the five messages, the load status, the engines halted again as Linux's stop leaves them (the running RLC in safe mode, the processors and the RLC each halted once idle) and, where it skips a part, as it leaves them (a block busy throughout, an RLC busy once the processors are halted, an RLC not running, a safe mode never taken; each wait 100 ms, F2 failing with Linux's reason); every refusal before a write and every self-test failing with the SMC held in reset or the engines halted again; firmware files cut short, an SMC running the other key's firmware, a failed load at a boot beyond stage 4; the mark of 85 C; no register of the display's written"
run 501_gpu_engines_copy_runtime "the kernel's stage 4 toward a Radeon that takes commands, built for the host, against the same card with copy engines that run their rings: copy engine 0 started by register write for write as sdma_v3_0_start with Linux's ring test word for word; both engines started anew with their doorbells, Linux's ring and indirect buffer tests on each, a fill and a copy to the card's memory and back, every packet and frame word for word, the doorbells in order, the fences, the trap entries and their interrupt; every refusal and every failure with every register as before and the engines halted; engines that run whenever unhalted (engine 0 started again without D1's write pointer, no way back that lets one run, a fence late, a fill short, a GART entry naming another page); the stages; the way down (copy engines, interrupt ring, doorbells); no register of the display's written"
run 504_gpu_engines_graphics_block_runtime "the kernel's stage 5 toward a Radeon that takes commands, its first two steps, built for the host, against the same card with a graphics block of 4 shader engines: the graphics block's golden words where they differ, each said, the SMC's clock divider, the constants of 5.3 in Linux's order but DMIF_ADDR_CALC and HDP_ADDR_CONFIG (tiling, render back ends and their raster configuration, compute units, the sixteen address spaces' shader memory words, the global data store, the FIFO sizes, the arbiter) write for write, every register read back under its selector; 36 units and 8 back ends counted, a card with fewer back ends; every failure with every register as before; the RLC's SPM word, stop, serial buses, reset and start write for write and every failure with the RLC stopped; F2 halting at stage 5; D1 in Linux's order (G1, G2 first) at a boot of stage 5, not after a fault; no register of the display's written"
run 505_gpu_engines_compute_ring_runtime "the kernel's stage 5 toward a Radeon that takes commands, its last two steps and the ring as an interface, built for the host, against the same card with a compute processor that runs its queues: the KIQ named, its descriptor field by field as gfx_v8_0_mqd_init makes it and its registers in mqd_commit's order, ring 0's descriptor, the doorbells' range, SET_RESOURCES and MAP_QUEUES word for word, the map, the KIQ's and ring 0's ring tests; the second trial with the graphics ring and its clear state of 916 words; Linux's indirect buffer test framed word for word, fence 1, the end-of-pipe entry of source 181 and ring 0x04 and its interrupt; every refusal and failure with every register as before and the processors halted (a dead processor, a refused map, a mute KIQ, a deaf ring: hung, no entry, no fence, a privileged fault, no interrupt); the graphics ring's frame of 38 words; the way down (UNMAP_QUEUES and the KIQ's test, the queues dequeued before the halts, the RLC off, then stages 2 to 4's); queues that write no read pointer back, a late KIQ, another ring's entry, a buffer passed over, the card gone in a wait, a card left running, what submit refuses; the watch at 85 and 95 C; no register of the display's written"
run 506_gpu_engines_graphics_ring_runtime "the kernel's stage 6 toward a Radeon that takes commands, the graphics ring, built for the host, against the same card with a graphics ring that runs its packets: HDP_ADDR_CONFIG, then DMIF_ADDR_CALC given the address configuration only where they differ, the picture watched around those two writes alone; cp_gfx_resume's registers and cp_gfx_start's words write for write, the first submission of 916 words (885 values of the clear state in seven runs), the ring test, the end-of-pipe interrupt, Linux's indirect buffer test framed in 38 words, the doorbells, fence 1, the entry of source 181 and ring 0 and its interrupt; the two words as found, one of them alone; the picture minding them, DMIF_ADDR_CALC alone minded, a word that does not hold; a ring that does not read, one that takes the clear state and no more, no read pointer, no entry, no fence, no interrupt, each with every register as before and the graphics processors halted; the refusals; G3's second trial's ring not started twice; the way down; the stages 5, 6 and 7 of a boot; the watch; the display's one register written once"
run 507_gpu_engines_address_space_runtime "the kernel's stage 7 toward a Radeon that takes commands and the programs' address spaces as an interface, built for the host, against the same card with a memory controller that translates a program's addresses: V1 write for write, the directory and table entries bit for bit (a page of the card's memory by its offset in it), three submissions on compute ring 0 with the switch in front word for word, the words written through the space, the fault at page 0x12345 decoded and cleared, the ring going on, the space given back; V1's failures and refusals with the fault interrupts as before, a ring hung in the space (emptied and kept until the way down), a flush that does nothing, a fault taken before the step, a status naming another space, a fault's entry late (never told to the space's next holder); take, map, unmap and give with every refusal, the entries of each kind of page and right, a context's pages written through and one unmapped, its fault told to it, a fault of a space nobody holds; the graphics ring's frame for a program's buffer in 94 words, without a context switch; submitIn's refusals; work in flight (no give back, no second ring, emptied and kept), an entry without its valid bit, a flood of 3000 faults; the way down"
run 540_gpu_engines_later_runtime "the card's engines brought up when the system asks (projects/brix/kernel/gpu_later.mlx, the native call system_graphics) and the init's part of it (projects/init/graphics.mlx), built for the host, against the card of stage 7: the kernel's start writes S0's index words alone, the request runs the stages write for write as the boot with the digit 7 does and reads no word of the picture's memory (every step's line says its memory was not summed), what is put aside and given back in its order, the two lines of the request, the answer's word; a second request, a look, a request at a boot with a digit, at stage 0, without a card and of another card run nothing; a step that fails is caught and said as at a boot with a digit (the frames stop, the index window dry, a deaf graphics ring) and the answer says how far it came; what the sum alone catches passes here and fails at the boot with a digit; the picture's place taken anew at the request; the display busy (nothing run, asked again later), processors that did not stand still said; the init's reading of every answer and its line for each, the kernel's bits and std.os.brix's the same"
run 543_gpu_engines_power_runtime "the engine clock raised from the level the firmware left (projects/brix/kernel/gpu_power.mlx, stage 8), built for the host, against an SMC that is a table and a ROM whose PowerPlay table and command tables are made up (tests/support/power_rom.mlx): the levels, voltages, rails, pins, link levels and dividers read from the table and worked out by the ROM's own tables, the chip's voltages with and without the stretch margin, the guard's limit from the table's target; tables that are refused (none, another revision, levels that do not rise, a voltage above the table's limit, a command table that does not end or is not there) with no message sent and no word written; the tables a card may lack (hard limits, the link's levels, the pins) taken as Linux takes them; the fourteen messages in their order with their parameters, the registers, the arbiter's table and the SMC's table as written, the three steps' lines, the clocks' line before and after; each message refused, a clock that does not follow, a controller that does not come on, an SMC that stops answering, words that do not stay, tables outside the SMC's memory: each said with its step and the card as it was before, word for word; the guard down at the limit and up ten degrees below it, an SMC that refuses or is mute under it, its lines said three times each way, a card that is warm at the start; the way down at a restart; the digits (none and 8 raise, 0 to 7 run nothing of the stage); 'memory show' (system_graphics' what 8): its lines from the made-up tables (the card's memory levels, the SMC's table, the arbiter's and the memory's own timings by the ROM's table run with hands that record, the display's gap), the card word for word as it was and no register written by the ROM's tables, what it says of a second controller, a limit below the highest level, another timing in the SMC's RAM, a table that does not end, and that it is unsupported before the tables are read; 'memory top', 'memory keep' and 'memory boot' (what 9, 13 and 10): the whole switch of the memory clock against an SMC that takes the messages for it, in its order with their parameters and with what is written when each comes (the memory's own timings by the sequencer's index, the display's gap, its marks, the handshakes, the levels on, the boot level alone, the counters, the highest alone), the line; each bound refused with nothing written (the hard limit, a voltage outside the rail's table, one level, a boot clock of no level's or not the first's, a warm card, a sequencer that does not run, levels on already, a module the ROM does not name, two controllers, none, no blank, a short blank, frames not counted, a crystal not known, another timing in the SMC's RAM, a table that does not end, own timings beyond the sequencer's words, levels this stage did not write, another clock said); each word that does not keep, each message refused and unanswered, a clock that does not come, another one, one that comes late, frames that stop or come slower, an underflow, a sequencer that stops, card memory that reads otherwise, a hot card: taken back word for word, or left whole where the clock does not come down; the timer's tick: no 'memory keep' in 30 seconds, a picture that stops, a dry memory interface, the guard at its limit, one message a turn and nothing waited for; a mode's change, a display's mode, the machine going down and a start that finds the levels on, each taking it back first; a boot whose setting asks for it (gpu_power_boot.mlx) with the mark it writes first and takes away, one that finds a mark"
run 544_gpu_power_memory_runtime "what stands by itself of the memory clock's side (projects/brix/kernel/gpu_power_memory.mlx), built for the host: the hands that record what a table of the ROM would write (a write kept and not made, a register reading as the run left it, the other spaces' writes dropped and counted, waits counted and not waited, the list full) and what the last run left, the memory sequencer's words followed by their index with the card's own index put back; the own timings of all levels put together and each refusal; the two requests of the ROM's DynamicMemorySettings as Linux 6.6 makes them; the display's gap as Linux works it out (frames a second, the frame's and the blank's time, the gap's word, the timeout, the message's parameter with its least) and every bound that refuses it; a vertical blank's lines from the counter's two places"
run 519_gpu_registers_runtime "the RX 580's registers as generated from the specifications, against them read by the test's own parser (Linux v6.6's asic_reg headers, every #define and gfx_8_0_enum.h's enums; Mesa mesa-24.0.0's register database through std.json): every constant of the six block modules the number its name gives in its block's headers, SELECTION's registers each with every field the header gives it, the enums SELECTION names whole, the display's MMIO_RUNS made again from dce_11_2_d.h; every register, field and enum of the database at its byte offset, its bits and the enum a field takes, nothing more; constants as compiled against the sources; every input's sha256 as SOURCES pins it and the modules' heads say it; where the database and Linux differ found again and named (the 32 SQ_WAVE registers of the SQ's index space, 2 fields and 11 enums only the database has, 754 whole-word fields only Linux names; 1464 registers, 3441 fields, 622 enum values the same)"
run 520_gpu_registers_check_runtime "tools/gpu_registers_generate.py --check (python3 -I): the committed modules what the pinned inputs give; on copies of the directory: a changed input refused by its sha256, pinned anew its module named with its first differing line, generated again with the new number; a changed database's modules named; a module changed by hand named with both lines; a module missing, one no longer made; SELECTION naming a register its header lacks or with mm in front refused; an input missing; SOURCES pinning a file not read"
run 495_gcn_encoding_runtime "our Vulkan driver's encoder and decoder for the RX 580 (GFX8) built for the host: an instruction of every format the card has (SOP2, SOPK, SOP1, SOPC, SOPP, SMEM, VOP2, VOP1, VOPC, VOP3 with its modifiers and the VOP3b carries, VINTRP, DS, MUBUF, MTBUF, MIMG, FLAT, EXP, DPP, SDWA) against the words LLVM's assembler gives for it, encoded, decoded and named; the instruction table made from Mesa's aco_opcodes.py: 946 instructions in order, the counts by format, none of GFX9's (nor FLAT's d16 forms), each one encoded and decoded back; what may not be written"
run 496_gcn_interpreter_runtime "our Vulkan driver's interpreter of the RX 580's shader code built for the host: each instruction's effect on a wave of 64 lanes (the scalar and vector arithmetic with their carries and flags, the comparisons at the edges, exec and the saveexec forms, conversions, the reciprocal, loads and stores, the branches, a work group's start); what it refuses with its reason: a load read or written before its wait, the ten wait-state rules one short and passed with their s_nop, two scalar values on a vector instruction, an access past a buffer's range or outside memory, a register no instruction wrote, a value the sources do not give, an instruction not modelled, a run without end"
run 497_gcn_compiler_runtime "our Vulkan driver's shader compiler built for the host: std.gpu's nine kernels compiled from their SPIR-V and run in the interpreter on real inputs, every pixel against the processor (std.truetype.drawRun, std.gpu.video.convertNv12, std.ui.canvas, the compositor's blendPixel and coverage; pattern, both blurs, warp and shrink as their builders write them; the blur's mask with no region, one, 32 and more than the 32 it reads, a frame of one region at less than a quarter of the instructions of one of 32); divisions at the edges against the processor's (by a variable, by powers of two, of two uniform values), the reciprocal one and two units below and above; what a loop's header makes read after the loop (a word kept by each lane, a boolean refused); each of the ten comparisons on a lane's values and on the wave's, and an if on a lane's value whose sides give the wave's values; the wait states the compiler's pass puts in (before a buffer instruction's scalar offset and its descriptor)"
run 542_gcn_constant_division_runtime "our Vulkan driver's division by a constant built for the host: each divisor's multiplier and shifts against the books' numbers (255, 13, 3, 7, 14, 641, one above 2^31) and, with the processor's 64-bit product, against the processor's division at both sides of the divisor's multiples (every one for 255 and 13, the kernels' divisors; the first, the last and a spread for forty others and sixty at chance); kernels dividing a buffer by constants, SPIR-V's UDiv, UMod, SDiv and SRem, compiled to the card's words and run in the interpreter over the edge dividends (0, 1, each divisor, its last multiple, the powers of two, 2^32 - 1, each with its neighbours, and negated) and two million spread ones for 255 and 13, every quotient and remainder the processor's; no reciprocal and no float conversion in the compiled words"
run 543_gcn_repeated_work_runtime "our Vulkan driver's compiler computing once what a kernel writes twice, built for the host: kernels that repeat themselves, compiled and run in the interpreter, every word the processor's and the instructions counted: one for a lane's value written three times, the wave's twice, a push constant eight times, a comparison twice, and what differs in one thing (the operation, a push constant's word, a selection's last value, a literal by one bit) kept apart; a word read, stored and read again loaded twice; the sides of an if and what follows it each making their own, on the wave's value and on a lane's; a literal moved before an if and a loop held through them, the loop's lanes leaving at different rounds; a round's repeats made once a round and anew in the next"
run 502_gpu_card_interface_runtime "the kernel interface of our Vulkan driver on the host's card: the card's record written by the kernel's encoder at the offsets the spec's GpuDevice gives and read back by std.gpucard field for field, at every offset and length, too short, a first word that says less, a later kernel's longer one; the user's RX 580; the cards counted and described, one not there; contexts made, read through, ended; each of the six calls refused with unsupported on a context, wrong_kind on a handle that is no context, invalid_handle on a closed one (also when its slot is used again), on 0 and a made-up one; every context taken and given back; the call numbers, the handle's kind and the spec's Calls and Kinds alike; the kernel's own record of the card (the user's RX 580 byte for byte as the host card has it, a card not started, another card, engines not read, the GART on, the picture after a mode change) and its table of contexts; the record's second part, the card's work now: every field of the spec's GpuWork and GpuProcessWork at its offset after the first part, the first word the whole length, read back by std.gpucard, no such part without served contexts, 16 processes at most, reads at every offset; the host card's record with its work read by look through the card interface"
run 508_vulkan_host_card_runtime "the host card of our Vulkan driver built for the host: calls 80 to 85 as the kernel will answer them (memory zeroed or poisoned, the process's own pages, mappings at the driver's addresses with their rules, a handle closed while mapped, fences), and a submit executed: the doubler compiled and dispatched by streams built word for word as the study's 4.2 and 4.3 give them, the descriptor set above 4 GiB; every refusal with its stream and word (a packet not known, no header, past its stream, the compute bit, a register outside the four ranges, every register the dispatch reads unset, COMPUTE_RESOURCE_LIMITS against the record, a float mode, scratch, an initiator with offsets, code not executable, a range too short, a stream not padded, not executable, another engine); the caches: a descriptor set and code written again at the same address seen afresh with the preamble's invalidation and stale without it, a buffer the copy engine filled stale in the vector cache without its invalidation, a dispatch's stores read by the copy engine without the write-back, L2 let go without it, a copy racing the shaders, a dispatch racing a copy, the copy engine running at the fence; copies, fills, 4 MiB in three packets, the byte count's 21 bits, RAW_WAIT, CP_SYNC; a word one dispatch stored read by the next before TCL1 (every compute unit's L1), a dispatch racing the one before it (no barrier, or ACQUIRE_MEM without CS_PARTIAL_FLUSH), ACQUIRE_MEM over a part of memory, the last two of RSRC1's scalar registers VCC's"
run 509_vulkan_compute_driver_runtime "our Vulkan driver's stage (b) over the host card through the loader: every command of the stage against the registry's codes (memory of every type, a full heap, a mapping refused or asked twice, a buffer's needs and binding, no SPIR-V, a shader with OpFRem and a layout without its binding refused, a full pool and its reset to the same addresses, a buffer's descriptor word for word, fences signalled, reset, timing out, the queue and device idle); a dispatch's words as the study's 4.3 (the pipeline's 15, the even pairs of set 0 and the push block above 4 GiB, DISPATCH_DIRECT 0x45, std.gpu's barrier as 0x08C40000 before the next and at the end); the six silent needs: division by a variable on the first frame (and the reciprocal one or two units low, not one high), the invalidation at every submit (std.gpu's frames hold by their barriers, a frame without one reads a stale descriptor without the preamble's), the five wait states and the wait before s_endpgm, the record's compute units and engines, the even pairs, the copy engine's packets and syncs over 5 MiB; std.gpu's nine kernels through std.gpu word for word against the processor (tests/497's cases); tests 253, 254 and 263 over our driver; the self-test passing and failing on a wrong compiler output with its first wrong word, and its division refusing a card whose reciprocal is a unit high; a copy and then a dispatch over it (the barrier waits for the copy engine); a shader of 16 scalar registers given 32; the preamble never written by a submit; a lost device"
run 515_vulkan_host_card_graphics_runtime "the host card's graphics ring built for the host with our driver's streams: the graphics preamble word for word as the study's 4.2 (radv_emit_graphics for GFX8 with a clear state, radv_emit_compute, the GENERAL queue's first flush), a draw's packets as 4.4 (the colour target's registers, VGT_PRIMITIVE_TYPE with the index 1, the export format, the input's parameter, the user data, NUM_INSTANCES and DRAW_INDEX_AUTO, INDEX_TYPE and DRAW_INDEX_2, the colour block's flush before the copy); every refusal with its stream and word (a compressed or tiled target, depth, MSAA, a 16-bit export, points, no NUM_INSTANCES, RSRC3 with the index 2, an EOP event writing data, no CLEAR_STATE, a vertex behind the eye); the fixed part's model: a quad split through pixel centres covering each pixel once, an index past the count read as 0, a scissor, a viewport moved, held against the reference rasterizer; DRAW_INDEX_2 without INDEX_TYPE, and after a draw without indices (which overwrites the index type), CLEAR_STATE inside a stream, a linear row not whole 64 bytes; the interpreter's floats (the sixteen comparisons, sub and subrev, floor, fract, min and max, the specials refused)"
run 516_vulkan_graphics_driver_runtime "our Vulkan driver's stage (c) over the host card through the loader: the graphics family and the extensions only with a graphics ring (none without, as on brixOS), the honest format list and image formats; a triangle with a colour per vertex without indices and with 16- and 32-bit ones, a quad as an indexed list and as a strip with its shared edge covered once, culled and not, flat, through a matrix, the load operation's and vkCmdClearAttachments' clears, a render pass and framebuffer, B8G8R8A8, each pixel held against the reference rasterizer written from the specification's rules; the copy without its barrier refused (the colour block unflushed); Vulkan 1.1's device commands; every result against the registry's codes; a second reference written apart (600 triangles: perspective, viewports moved, smaller and upside down, scissors, every cull mode with each front face, edges through pixel centres, degenerate and huge ones), a strip culled, blending over a colour, a write mask, firstVertex, firstIndex and vertexOffset, an indexed draw after one without indices, a shader of float operations, the late allocation from the record's compute units, the render pass's implicit dependency, the linear layout as addrlib's"
run 503_vulkan_driver_entry_runtime "our Vulkan driver's entry points over the host's card against the Vulkan registry: the interface negotiated, the driver found by std.vulkan.loader's native path first and only with a card; every command of the registry asked of each entry point (the global ones without an instance, the instance-level commands of 1.0 and 1.1 and the device's 84 of stages (b) and (c) with one, no other name); every result one the registry gives the command; the two-call pattern; the structure types the registry's; the properties, the driver's record with its stage, every feature false (the one gap: 1.0's robustBufferAccess), the memory's heaps, types and their order, the queue family, no format, image, sparse format or external handle, a group each; vkCreateInstance's refusals and versions; vkCreateDevice refused without a compute ring and no context opened, with one a context held by the device and its queue; a feature, an extension, a family refused; every context taken; std.gpu finding the device, refused without a ring, opening it with one; a card not served; the memory of a card whose GART is on and of one not started (no heap without bytes); the native path's negotiation; vkinfo's line without a device"
run 860_gpu_stream_runtime "what a program's command stream may hold (projects/brix/kernel/gpu_stream.mlx), the kernel's own check: a draw's stream as our driver writes it, a dispatch on the graphics ring, a compute stream with every packet pass; each cut short at every word, with a count one more, one less and past the end, every opcode with every count to 8, an indirect buffer, a register written or read by a packet that can, an interrupt, a predicate refused; every register of the three blocks alone, every bit of every one that is allowed, PRIV, traps, scratch, metadata, another card's raster configuration, no compute unit; a draw before its shaders, with the clear state's primitive groups, a fan or primitive restart without the switch they need, state of an earlier submit; the kernel's words before a program's set every shader and configuration register a program may set; a hundred thousand streams of random words"
run 861_gpu_graphics_ring_calls_runtime "programs' work on the graphics ring (gpu_work.mlx) on the user's RX 580 as a table, both rings run by it: offered after the kernel's own first work in an address space there; a submit whole (the kernel's words for the state every program begins from in front, whole eights, its space, fence, times and line); the unit kept free taken out of every enable word; 24 hostile streams (truncated, counts that lie, registers beside the allowed ones, foreign buffers, the other engine's packets, a draw before its state), both engines in one submit and the copy engine refused with nothing run and the packet and register in the log; two programs in turn in their own memory, a fault and a privileged register costing their own context alone; a context's submits in their order over both rings, the display's compute work and a fill first, three in flight, each program in its turn; ends with a draw in flight; the figures of both rings"
run 862_gpu_graphics_hang_runtime "work that never ends on the card's rings, on the user's RX 580 as a table: an endless draw's waves ended after five seconds by its address space's number alone, its context lost, the others' draws and the desktop's frames going on; several of one program 300 ms each; two seconds while the display's work stands; a graphics ring that does not go on halted and left down (graphicsRings 0, compute ring 0 at work, the contexts with draws lost, a later submit peer_gone); an endless dispatch ended the same way after ten seconds, and first when it stood first; compute ring 0 left down with every ring; a card too warm; long draws that are no hang"
run 863_gpu_graphics_offer_runtime "when programs are offered the graphics ring: the words of /system/settings/graphics-ring; offered with the record's word 1 as std.gpucard reads it; kept off by the setting, by a boot of an earlier stage, by a ring that stands, skips or does not reach the kernel's first work there, by a card too warm: one line that says why, compute ring 0 served, a submit to the graphics ring refused, nothing kept"
run 864_gpucheck_graphics_runtime "gpucheck graphics on the host (projects/brix/tools/gpucheck/pictures.mlx: a clear, a triangle, a fan, two textures, depth and stencil drawn as a program draws them), through our Vulkan driver over the kernel's calls served for real, on the host's card: every pixel the processor's, a line each and one note, nothing kept; a card that draws nothing (each picture wrong, with its pixels); a picture whose shader never ends (that one lost, the other six drawn) and one the graphics ring stands in for good (the ring left down, the rest said not drawn, compute ring 0 up); a graphics ring that is not for programs"
run 865_vulkan_images_runtime "our Vulkan driver's images over the host card, the same program on Mesa's lavapipe when VK_DRIVER_FILES names it: R8G8B8A8, B8G8R8A8, R8 and R8G8 cleared, uploaded, copied, read back, drawn to, cleared inside of a pass, blended as ANGLE does and by the target's own alpha, masked; the format query says what is taken"
run 866_vulkan_depth_stencil_runtime "our Vulkan driver's depth and stencil attachments over the host card (and lavapipe): every comparison, every stencil operation, the two faces' own references and masks, dynamic ones, depth bias, a shader's own depth and discard, clears inside and outside of a pass, the three formats, what a pass keeps"
run 867_vulkan_draws_runtime "how a program asks our Vulkan driver for a draw, over the host card (and lavapipe): triangle fans as an index buffer the driver makes, indexed ones too, secondary command buffers, moved and flipped viewports, several vertex buffers and offsets, instances, push constants, gl_FragCoord and gl_FrontFacing, a hundred command buffers in one submit"
run 868_vulkan_descriptors_runtime "our Vulkan driver's descriptor sets over the host card (and lavapipe): sets 0 to 3 with dynamic uniform buffers and a set left empty, two hundred draws each with an offset of its own, writes, copies and templates, pools full and reset, textures nearest and linear by every wrap, an image drawn to and then read"
run 869_vulkan_threads_runtime "our Vulkan driver called by five threads at once over the host card: pipelines, buffers, images and fences made and dropped by four while the first draws and holds its pictures, then a frame by every pipeline they kept; the pipeline cache's data and header"
run 870_vulkan_vertex_formats_runtime "every vertex format our Vulkan driver reports and a shader reads as floats, 32 of them, over the host card (and lavapipe): from its own offset and stride and with a stride of 0, held against the specification's conversion; what is reported is what is taken, for every format of Vulkan 1.0"
run 871_vulkan_refusals_runtime "what our Vulkan driver does not do, it says: 54 ways a pipeline, an image, a view, a sampler, a layout, a pass and a command ask for what is not built, each an error with its reason and no handle, nothing left behind, the next picture right"
run 872_vulkan_command_rooms_runtime "what one command of our Vulkan driver takes of its thread's arena of values, which ends the program at 1 MiB (compiler/libc/vulkan/dispatch.mlx): a thousand copies, barriers, cleared rectangles, descriptors, images of 4096 rows, sixteen pipelines in one call, a hundred secondary command buffers, command buffers in one submit and fences waited for, each under a quarter of it, the pictures right with what the compiler gives back overwritten"
run 886_vulkan_figures_runtime "what our Vulkan driver counts of its own work for a program's line of its frames, over the host card: a submit and its words when the card takes them, draws, passes and copies with their bytes as they are recorded, a command buffer never given counted as that, three frames three times one, a reading into less room"
run 939_vulkan_long_command_buffers_runtime "command buffers of any length on our Vulkan driver, over the host card (and lavapipe): 9000 draws in one render pass, each with other state, in the primary and in a secondary, copies of 4096 rows sixteen times, sets bound 40000 times; given to the kernel in parts, every pixel right, and a draw whose state is as it was takes three words"
run 875_shader_modules_runtime "our Vulkan driver's shader compiler on what ANGLE gives a driver: 212 SPIR-V modules (ANGLE's own, those of WebKit's test pages of canvas, compositing and WebGL, and of two pages of GLSL ES written for it), each compiled with a layout, run on the model of the card with made-up vertices, quads, blocks and textures, its 150000 numbers held against an interpreter of the SPIR-V; a compiler that subtracted for adding is caught"
run 945_vulkan_numbers_of_any_size_runtime "our Vulkan driver given sizes, offsets and counts at the ends of 31, 32, 63 and 64 bits: refused with an error, the program goes on and the next picture is right"
run 876_shader_refusals_runtime "what our Vulkan driver's shader compiler does not take: the 212 modules with words changed a hundred times each, refused with a reason or compiled, never a crash; at most 128 KiB of the arena of values for a compile; conditions 3000 deep, structures 1000 deep and one that holds itself; OpDemoteToHelperInvocation, an atomic and 200000 ids refused by name"
run 877_card_texture_runtime "the model of the RX 580's texture unit: formats, rows and the depth block's micro tiles, selects, wraps, borders, the nearest texel and the weights of four, comparisons, a gather's order, offsets, loads outside, sizes, held against values worked out by hand; what it does not know is refused"
run 878_wave_graphics_runtime "the interpreter of the RX 580's shader code for the graphics stages: image results and their waits, quads made whole and their neighbours' values, interpolation under the primitive's mask, exports whose registers must stay, scalar loads from a descriptor, what the GCN3 document says of infinities, NaNs and denormals, wait states one short refused; seven words as LLVM's assembler writes them"
run 879_vulkan_export_formats_runtime "what a fragment shader exports against SPI_SHADER_COL_FORMAT and CB_SHADER_MASK as our driver writes them: more outputs than the pass has targets, a target nobody writes before one that is written, an unused one, a depth alone, no target written at all; a vertex shader's point size (the host card refuses what would stop the real one); two targets of one draw with a blending and a write mask each (independentBlend reported, and taken by a device)"
run 885_vulkan_library_reason_runtime "what libmlxvulkan.so.1 says at a program's first Vulkan command on brixOS (projects/brix/vulkan/library/reason.mlx) and whether it offers our own driver then, over the host's card: no card, one our driver does not serve, one not started, hung, without a graphics ring, switched off, whole; each line whole and none about manifests; every command the programs call is there (needs.mlx)"
run 517_gpu_calls_runtime "the native calls 80 to 85 served for real by the kernel's code, built for the host, on the user's RX 580 as a table after stages 0 to 7: served after V1 alone (one line, the record's ring and flag); the system's memory (frames, zeroed, held) and the card's beyond the aperture (first fit, 2 MiB for a large one, cleared by the card's DMA_DATA fills word for word), a process's pages held and let go, every refusal and limit, freed only once the ring passed what could touch it; mappings page for page with their rights bit for bit and every refusal; a submit copied and checked into the context's copy area and run from there in its space through submitIn, the frame word for word, a change after the call changing nothing, every packet a stream may have and every one it may not; fences before and after the interrupt, given again, peer_gone; a fault in a space and a privileged fault (the context lost, others go on); a ring that does not move for 10 s left down with its line, the record why 4, its memory kept; a process that ends with work in flight; contexts per process and in all; the copy area and the ring full and free again; what a hostile program tries: its stream changed while the kernel copies it (what was judged is what runs), RELEASE_MEM asking for an interrupt, a SET_SH_REG offset word with a bit above the offset, the copy area exactly full with its oldest copy held (never written over), a buffer of the card's memory larger than one ring of fills, a lost context's fence no submit was given, an ended context's fences, 64 fences and 256 mappings a process, a context's number kept while its work is in flight; the card's work now in the record (the ring's time by the model's clock to the nanosecond and only while work is in flight, each process's submits, time and memory with two processes and three contexts, the memory figures following gpu_memory and its release, a lost context, a ring left down, 16 processes at most in 1000 bytes, the bytes at the spec's offsets and at every position of a read, the watch's temperature while it is fresh, nothing of the card touched to make it, the sums kept when everything is closed); the log's line of each 10 s of the card's work (its figures the differences of the record's times, none for an idle period, rarer after 180 lines, for the log alone); the ring's order while the display's process works on the card, the order one (the others' submits one at a time) and the order budget (known short ones up to three in flight within 4 ms together, the turn by who was given the ring longest ago and never passed over, a context whose submits grow going alone, the order changed while the system runs, and with several in flight a lost context, a full ring, every number of the card's at work, the picture taken away and the watchdog), with a desktop's run in both orders (three programs of 1 ms beside a display of 16 ms: 66 frames each for the display's 200 with one, 197 with the budget; six of 3 ms: the same in both); what gpu_memory_of refuses (the per-process limits, a range past the addresses) answered before its pages are made present; a fault not yet taken when its context ends told to that context, not to the next one with its number and space; one context's page tables no more than its share of the pool (map and unmap over and over), the others' maps and contexts going on; the way down"
run 518_gpu_calls_driver_runtime "our Vulkan driver on the kernel's calls served for real, on the host: the calls' numbers, a stream record's bytes, the flags and every status between std.gpucard, the driver and the kernel; on the card as a table after stages 0 to 7 one physical device with the card's memory beyond the aperture and the system's for programs (no device-local type the processor maps), vkCreateDevice's self-test (the doubler and the division) run on the card through the kernel's checks, a copy through the card's memory cleared by the kernel, everything given back; the self-test refusing a card whose reciprocal is a unit high and one that hangs (compute ring 0 then left down by the watchdog, the next device refused with the record's reason); a device lost to a hang and to a fault, another going on; the compositor's first-frame check and its line for every outcome"
run 523_compositor_card_runtime "the compositor's renderer end to end over our Vulkan driver over the kernel's calls served for real, on the host (compute ring 0 alone): the look as card.brixos.mlx has it (std.gpu opened with sharing asked for, closed); the renderer started on the backend's frame in the system's memory and its first frame held against the processor's (entries.composeCpu) pixel for pixel; a desktop (a blurred panel, an opaque window with its decoration and a popup, a translucent one over it, the pointer, a client's cursor) and frames in a row as the backend presents them (the pointer, a window drawn anew in a part and whole, moved, the other in front, the panel's clock, nothing), each the processor's whole composition, the kernel holding the same from frame to frame, no stream refused, no context lost; on 64x48 and on an output 3840 wide of 24 rows; on 3840x1080 the renderer started (five frames of the card's memory, 49 MiB of the system's) and a frame's bytes through the card's memory and out by the readback, whole and row by row; everything closed by the device alone (our driver gives back what a program left of its memory and pipelines), the kernel's state as before"
run 524_gpucheck_runtime "gpucheck's work on the host (projects/brix/tools/gpucheck/check.mlx: std.gpu's kernels through std.gpu over our Vulkan driver on the host's card, every word against the processor's): a card that computes as the processor does (the nine cases a line each, one note with the sum, the device closed with nothing left on the card); a card whose reciprocal is 1024 units low once the device is made (the divider's first wrong word in a note, the other eight right); one whose reciprocal goes a unit high then (the device lost, no case after it runs, the sum and three lines, none with a word); one the driver's self-test refuses, one without a compute ring, and no card; every note at most 320 printable bytes"
run 540_gpucard_work_runtime "std.gpucard's reading of the card's work now (the record's second part) on bytes written by hand at the spec's offsets: every field of the work and of each process record; a record without the part, fewer bytes read than it says, a list shorter than the record's, a later kernel's longer process record and one too short, a temperature below zero; lookIn (the card and its work of one read, bytes that are no record) and look for a card there cannot be; loadPerMille between two looks (0 when the clock did not advance or went back, never more than 1000, exact at the edges and near the end of 64 bits), perMille and a process's share"
run 541_pulsar_gpu_tab_runtime "Pulsar's window driven without a display from a made-up machine whose card's record the kernel's own encoder writes: the two tabs chosen by Ctrl+Tab, Ctrl+Shift+Tab and a click (a held key, a release and Tab alone choose nothing; the processes' keys do nothing on the GPU tab; the Processes tab's picture the same after a visit); the GPU tab without a card (one line), with an idle card (the first look no pair), at 37 % with 60 submits a second and 54 degrees, with two processes (the busier first, both memories' bars), a lost context, the ring left down, a record without the work part (name, memory, why no ring) and the card gone: the figures' words, the curve's columns, the bars' widths and the rows' colours as drawn; sixteen processes in the least window and the wheel; the last minute in figures (62 seconds whose first two are the extremes: the lowest, mean and highest of the last sixty, of the load, the submits, the display's run and the others' wait), drawn under the cards and whole in both languages; the words in German; amdgpu's files under a made folder read into the same model (gpu_busy_percent over time, vram and gtt, hwmon's temperature and fan, no submits and no processes made up)"
run 455_dhcp_lease_runtime "the kernel's DHCP client built for the host, on a clock and a wire of the test's: DISCOVER and its pauses, the OFFER's REQUEST, an ACK with and without the lease's times, a router, a name server, a T1 of no seconds and a lease of one second, T1's REQUEST to the server, an ACK that extends, T2's to everyone, the lease's end, a NAK, a lease for ever, a clock that jumps, answers that are cut short or another's; the link coming up with an address held (the lease asked for anew at once, of everyone, quickly at first: an ACK, a NAK, silence); an ACK whose netmask is none"
run 464_net_reach_runtime "what the kernel's network stack works out from its configuration, built for the host: which four bytes are a netmask (ones, then zeros: no holes, not 0.0.0.0), which addresses are everyone's (255.255.255.255, a subnet's last; none on a subnet of one or two) or a group's (224.0.0.0 and above), and the way a packet takes or what stands in it: no device, the link down, no address, no gateway; the machine itself reached without any of them"
run 465_tcp_half_open_runtime "the kernel's table of TCP connections asked of a listener and not made yet, built for the host, on a clock of the test's: a SYN's record found again, the SYN+ACK after one and three seconds and the end after seven, the same SYN once more and another from the same port, the one that waited longest giving way to a newcomer when every record is taken, a hundred peers that never answer and one that does, a listener's records gone with it"
run 476_boot_displays_runtime "the kernel's reading of the displays in the boot information, built for the host, on blobs written as the EFI loader writes them: none, one from a loader that knows of one, two, eight, a count beyond the room, records that are no picture's or a picture again, two cards behind a console's output without pixels; each display's words and shape; the main display by its monitor's word, by its picture, the firmware's first of those alike, and named in settings/display by number or adapter"
run 528_smp_processors_runtime "brixOS's processors as the firmware lists them, built for the host, on MADTs written here: 1, 8, 9, 64, 255 local APICs and 256 (the 256th an x2APIC entry: left in xAPIC mode, listed in x2APIC mode), more than 256 (the rest counted), x2APIC ids beyond 255, a processor named twice, ids that name nobody, processors that are off, each once, and those of them the system may bring on later (by the FADT's version: online capable from ACPI 6.3 on, older tables every one under a hypervisor and none on a machine itself), entries too short or beyond the table; sets of 256 processors across their words, whether another than a given one is in it for each of the 256; the arena divided among the processors found (4 MiB each up to eight, 512 KiB at least, at 256 processors 56 shares in the region and 199 of the frames); how many processors memory holds (they take half of what is free at most); room in the layout for 256 (the trampoline's tables, the GDT, a block and TSS a page)"
run 620_kernel_channel_send_twice_runtime "brixOS's channel_send (native/streams.mlx), built for the host: a list that names one handle twice is refused (streams.listedBefore: none before the first, another handle or another generation passes, the last of the most a message carries equal to the first refused); the kernel's descriptor table moves a descriptor out once (a second takeOut writes nothing)"
run 621_kernel_duplicate_rights_runtime "brixOS's handle_duplicate (native/objects.mlx, files.mlx), built for the host: a read-write handle narrowed to read and wait has no write right and the descriptor table's write refuses it, the original keeps its rights; narrowed to write, to wait alone; a copy of a narrowed copy stays narrowed; rights 0 keep the original's; open's 32 bits of flags leave no right out"
run 622_kernel_user_addresses_runtime "the addresses brixOS's kernel writes to FS base and returns to with iretq, built for the host: the user's half (process.Process.USER_LIMIT, canonical) and not above it; thread_create's start record: a thread pointer at the user's end, in the hole or the kernel's half refused, 0 and all ones taken, an entry outside the user's half refused, what it refused before still refused; the rip upcall_return, rt_sigreturn and a signal's handler return to kept in the user's half (0 outside it, a fault in user mode); upcall_set's entry and stack outside the user's half refused, as entry 0 and a stack too small are; a program's start at an ELF entry outside the user's half kept at 0"
run 623_kernel_unmap_length_runtime "brixOS's memory_unmap (process.mlx, Process.munmap), built for the host: lengths past the user's end (one that wraps the end below the start, one whose rounding wraps to 0, all ones, a page over) refused before anything is looked at, as an address not on a page or at the end is"
run 624_kernel_memory_object_size_runtime "brixOS's memory_object (native/timers.mlx), built for the host: 64 MiB and a byte, sizes whose rounding to pages wraps to 0, all ones answered too_large before anything is made; 0 invalid"
run 630_kernel_linux_unlink_permission_runtime "brixOS's Linux unlink, unlinkat, rmdir, link and linkat (linux/filecalls.mlx, FileCalls.entriesChangeable), built for the host over a chunk of nodes in the test's memory: a root-owned 0755 directory refused to user 1000 (EACCES) and allowed to user 0, the caller's own directory allowed, the group's by its group bits, a read-only directory EROFS first"
run 631_kernel_linux_kill_permission_runtime "brixOS's Linux kill (scheduler.mlx, Scheduler.sendTo), built for the host over a table of four processes with signal 0: another user's process denied (EPERM) and the sender's own user's sent, the system's user to any; a group of another user's denied; -1 without the first and the sender (denied when only others' are left, not_found when none); a pid or group nobody has not_found (ESRCH)"
run 632_kernel_linux_recvfrom_address_runtime "brixOS's Linux sendto and recvfrom (linux/socketcalls.mlx), built for the host: SocketCalls.call takes the sixth argument (the address length, r9) and refuses another family before the process is looked at; readAddress refuses a length below sizeof(sockaddr_in) (0, 8, 15) before memory is read"
run 633_kernel_linux_signal_restart_runtime "brixOS's Linux signals (linux/system.mlx Number.neverRestarted, linux/signals.mlx Signals.endCall), built for the host: poll, ppoll, nanosleep, clock_nanosleep and rt_sigtimedwait ended with EINTR under SA_RESTART as pause and rt_sigsuspend are; read made anew under SA_RESTART and ended without it; a thread in no call left as it is"
run 634_kernel_linux_timespec_runtime "brixOS's Linux timespec (linux/system.mlx, System.timespecValue), built for the host: ordinary values their nanoseconds, the largest that fits itself, one more and LONG_MAX seconds (sleep infinity) forever (-1) instead of a wrapped -1 that returned at once; a negative tv_sec, a tv_nsec of 10^9 or more EINVAL"
run 635_kernel_linux_clock_nanosleep_runtime "brixOS's Linux clock_nanosleep (linux/system.mlx, System.sleepLength), built for the host: relative times as given on either clock; TIMER_ABSTIME until that time of MONOTONIC, BOOTTIME or REALTIME, 0 when it has passed; forever kept; another clock or flag EINVAL"
run 943_kernel_clock_told_runtime "the clock brixOS tells a program (clock.mlx, told), built for the host: a processor whose counter is behind is told what another was told already, and four threads that ask at once see it never go back"
run 950_kernel_clock_rate_runtime "the rate of the time-stamp counter as brixOS measures it at boot (clock.mlx, Measured), built for the host: a shot of the PIT whose begin or end the processor missed is refused, one it was away in the middle of is right, and several say together what each alone does not"
run 794_kernel_outside_words_overflow_runtime "words from outside the kernel (a program's, a disk's, a counter's) at 2^63 and 2^64 - 1 in the sums and products the kernel makes with them"
run 946_kernel_card_numbers_runtime "the kernel's side of the card and numbers it does not choose, against the RX 580 as a table: sizes, offsets and counts at the ends of 31, 32, 63 and 64 bits, every word of a stream, clocks that are apart"
run 636_kernel_pipe_atomic_write_runtime "brixOS's pipes (pipe.mlx Pipe.writableFor, files.mlx Descriptors.write), built for the host over the kernel's pipe and descriptor tables: 3900 bytes in, a non-blocking write of 200 would_block with nothing taken and one of 196 taken whole; a full pipe writable for nothing; a write longer than PIPE_BUF takes what fits"
run 637_kernel_linux_sigpipe_runtime "brixOS's Linux writes (linux/system.mlx, Number.raisesBrokenPipe), built for the host: write, writev and pwrite64 answering EPIPE raise SIGPIPE, sendto too unless MSG_NOSIGNAL; other results and calls none"
run 638_kernel_linux_dup3_cloexec_runtime "brixOS's Linux dup3 (files.mlx, Descriptors.duplicateToWith), built for the host over the kernel's descriptor table: a copy made with O_CLOEXEC closed on exec and the original not, dup2 onto it again not, the copy the same pipe end"
run 639_kernel_terminal_nonblocking_read_runtime "brixOS's terminal reads (files.mlx Descriptors.read), built for the host over a chunk of nodes in the test's memory and the kernel's terminal table: O_NONBLOCK with nothing typed would_block and no wait, blocking a wait on the terminal, O_NONBLOCK with a byte typed the byte"
run 640_kernel_poll_terminal_wake_runtime "brixOS's poll wake for a session's terminal (files.mlx Descriptors.write), built for the host over a chunk of nodes and the kernel's terminal and pipe tables: a write to session_control moves the change count poll waits on and makes the terminal readable; a write to the terminal moves it too"
run 641_kernel_linux_rlimit_runtime "brixOS's Linux getrlimit and prlimit64 (linux/system.mlx, System.limitOf), built for the host: RLIMIT_NOFILE the descriptor table's size (4,095; a descriptor at it refused by the table), RLIMIT_STACK and RLIMIT_AS unlimited as before"
run 642_kernel_linux_madvise_range_runtime "brixOS's Linux mprotect and madvise (linux/system.mlx, System.memoryRangeError), built for the host: a start off a page EINVAL, ranges in the user's half to its end 0, ranges past the user's end, above it or wrapping ENOMEM"
run 643_kernel_linux_utimensat_runtime "brixOS's Linux utimensat (linux/filecalls.mlx, FileCalls.timesKind), built for the host: NULL and UTIME_NOW (with UTIME_OMIT) now, any time of the caller's choosing given (the owner's alone), both UTIME_OMIT nothing, a tv_nsec of 10^9 or more EINVAL"
run 650_kernel_branch_pinned_page_runtime "brixOS's process_branch (memory.mlx, Space.copiedAtBranch, the rule of shareTable), built for the host: a writable page held by more than the process (pinned for the card by gpu_memory_of) copied for the child and kept writable in the parent; one held by the process alone, read-only or copy-on-write pages shared as before"
run 651_kernel_linux_getrandom_length_runtime "how much one call of brixOS's generator gives (random.mlx), built for the host: random_fill all of what is asked up to 4096 bytes and 4096 above, the Linux layer's getrandom the same with 65536, so that no call holds the kernel for long"
run 652_kernel_vfs_attach_name_length_runtime "brixOS's tree (vfs.mlx, Vfs.attach), built for the host: names of 1, 10 and 59 bytes attached as entries, names of 0, 60, 100 and 255 bytes (ext2's and brixfs's lengths from the disk) refused with nothing written past the 64-byte entry"
run 653_kernel_usb_mouse_descriptor_bounds_runtime "brixOS's USB mouse (hidmouse.mlx), built for the host: an ordinary mouse's descriptor read; constant fields whose size times count would wrap the report's fill to 2^64 - 8, 2^20 data fields of a bit, a field of 65 bits and a count of 4097 refused; x and y after 8000 bits of padding taken; the most padding a descriptor can say puts them far behind without a wrap, and a report is passed over there"
run 654_kernel_ext2_file_size_bound_runtime "brixOS's ext2 (projects/brix/ext2.mlx, Ext2.sizeFits, which Ext2Volume.stub applies), built for the host: sizes up to 12 + per + per^2 + per^3 blocks fit and one byte more does not, for blocks of 1, 2 and 4 KiB; an i_size_high of 0xFFFFFFFF and 2^64-1 do not; a 4 GiB file in 1 KiB blocks does"
run 655_kernel_tcp_initial_sequence_runtime "brixOS's TCP (net/tcp.mlx, initialSequence, RFC 6528), built for the host: for one key and four-tuple the clock in 64 ns steps; not the clock alone; another remote port, remote address, local port, local address or key another number; 32 bits"
run 656_kernel_tcp_window_update_runtime "brixOS's TCP (net/tcp.mlx, acceptable, windowUpdate, take), built for the host with a connection made by hand: the acceptability test with and without a window and across 2^32; SND.WL1 and SND.WL2; a window of 0 from segments past and before the window, acknowledging what was never sent or what was acknowledged before not taken (the first two answered with an ACK), from the peer's next segment taken"
run 657_kernel_tcp_zero_window_probe_runtime "brixOS's TCP (net/tcp.mlx, push and tick, RFC 1122 4.2.2.17), built for the host with a connection made by hand: bytes sent into a window of 0 arm the timer; when it runs out a probe at sndNxt - 1 with nothing moved and one retry counted; the peer's answer with the window shut sets the retries back; its window opened, the bytes go"
run 658_kernel_gpt_partition_bound_runtime "brixOS's GPT (block.mlx, partitionFits, which probe applies), built for the host: on a disk of 1 GiB sectors 2048 to its last fit and one more does not, one sector fits, last before first does not; a last sector of 2^55 - 1 (whose end wrapped to 0), 2^55 and 2^64 - 1 does not"
run 659_kernel_elf_segment_bounds_runtime "brixOS's ELF loading (elf.mlx, Segment.fits, which loadSegments applies, and Elf.isProgram), built for the host: a segment within a 4096-byte file fits to its last byte; offsets and sizes that wrap (0xFFFFFFFFFFFFFE00 + 0x200, 1 + 2^64 - 1) or pass the file do not; memory up to MMAP_BASE fits, past it, wrapping or from it does not; file bytes past the memory do not; program headers at an offset that wraps refused"
run 660_kernel_archive_bounds_runtime "brixOS's boot archive (archive.mlx, Archive.at, count, file, find), built for the host over archives made here: BRIXFS02 and BRIXFS01 archives as written; another magic or version (00, 04) no files; a count of 2^40 or one record more than fit no files, the most that fit taken; records at 1 GiB, one byte past the end, packed bytes past it and an offset that wraps a file of no bytes, and find none"
run 700_kernel_node_open_no_access_runtime "brixOS's node_open (native/nodes.mlx, openFlags, and files.mlx), built for the host: flags 0 (neither read nor write, whose read permission is not looked at) gives no read and no write right, the descriptor table keeps that and its read refuses the handle, a copy of it reads no more; read, write, both, write and append as before"
run 701_kernel_channel_receive_directory_runtime "brixOS's channel_receive (files.mlx, Descriptors.insert after takeOut), built for the host over nodes in the test's memory and two descriptor tables: a file sent into a slot that held another path-opened file names the directory it was opened in, held once; closing it lets that directory go and leaves the old directory's other holder its count"
run 702_kernel_duplicate_transfer_rights_runtime "brixOS's handle_duplicate, handle_duplicate_at, channel_send, process_spawn and node_map (native/objects.mlx, mayDuplicate, mayMove and mayMap), built for the host: a full handle copied with its rights, a subset or 0, not with a right it lacks, and moved; a copy narrowed to read and wait neither copied nor moved; one narrowed to read, duplicate and transfer copied with read or 0, not with write, and moved; a display's pixels mapped with the read and the write right, a file with the read right"
run 735_kernel_shared_file_position_runtime "brixOS's descriptors copied from one open (files.mlx, Position), built for the host over the kernel's own tree: a fork's child and its parent write one log after one another, two descriptors of one process (2>&1), a launched program's and one sent in a message go on from one place; a seek seen by the others, a positioned read not; two opens a place each; a directory's listing goes on; the shared places given back"
run 736_kernel_sticky_directory_runtime "brixOS's sticky bit (vfs.mlx, Vfs.mayTake, and names.mlx, removable and rename), built for the host over the kernel's own tree: in a 01777 directory another user's node neither renamed away nor renamed over nor removed, one's own as before; the directory's owner and the system's user take any; a directory without the bit by its write permission alone, a read-only one read_only"
run 737_kernel_snapshot_permission_runtime "brixOS's snapshots (names.mlx, snapshot and removeSnapshot, and vfs.mlx, Vfs.cloneTree), built for the host over the kernel's own tree: a user's REMOVE_SNAPSHOT of /system or of another's tree denied with everything in it left; a snapshot of another's tree denied; one's own made with its files' owners kept (a device's node the system's user's), read, and taken out again; one's own tree in a directory one may not write denied, in a read-only one read_only"
run 738_kernel_file_size_bound_runtime "brixOS's largest file (vfs.mlx, Vfs.MAX_SIZE), built for the host over the kernel's own tree: truncate, write and copyRange past it, at 2^62, 2^63 and where the end wraps too_large with the file as it was, a hole's copy as well; to its last byte done; Linux's truncate and ftruncate (linux/filecalls.mlx, truncateNode) EFBIG there and EINVAL for a negative length"
run 739_kernel_rename_replace_runtime "brixOS's rename onto a name that is there (names.mlx, rename, and vfs.mlx, Vfs.replace), built for the host over the kernel's own tree: across volumes cross_volume with both files and names as they were; within one the name has the new file and the old is freed, or stays for its open handle or its other name, with no frame of memory left too; in a directory of 200 names; a directory onto an empty one, onto a full one not_empty"
run 740_kernel_listener_node_end_runtime "brixOS's listener nodes (vfs.mlx, collect and cloneTree, with channel.mlx), built for the host over the kernel's own tree: the node's end of its channel let go when the node goes, by an unlink, a rename over it or a tree taken out, not when one of two names goes; a snapshot leaves it out, a node that never got a channel holds none"
run 741_kernel_pipe_channel_tables_runtime "brixOS's pipes and channels (pipe.mlx, channel.mlx and files.mlx), built for the host over frames of its own: 2,000 pipes of one process and another's still made, past the users' share too_many for them and not for the system's user, every buffer back when they are closed; bytes round a buffer's end, a FIFO's one pipe while it is open; channels alike, 48 full messages through a queue of 16, no memory for a message said with nothing sent, a chain of 1,500 channels in each other's messages let go with its first end"
run 742_kernel_disk_file_too_large_runtime "a disk's file larger than the kernel's tree can hold (vfs.mlx, blocksToLoad, files.mlx, openNode), built for the host over frames of its own: a disk's reader goes through the blocks the file has and never more than MAX_SIZE's, for blocks of 1, 2 and 4 KiB and any size an inode may say; too_large to open it to read or write, a handle that only names it given, a file of MAX_SIZE opened"
run 725_kernel_ps2_mouse_flick_runtime "a PS/2 mouse with a wheel moved faster than a packet counts (ps2mouse.mlx, built for the host): packets with either or both overflow bits and movement bytes of every value click nothing and stay in step (ids 3 and 4), say as far as a packet goes on the count that overflowed, the wheel, and the buttons of the packet before; each byte of a slow movement's packet lost once: in step again within a packet, no button, no jump; a mouse without a wheel as before"
run 726_ui_wheel_steps_runtime "a wheel's axis event as steps for a std.ui program (panel_input.mlx, wheelSteps): 15 pixels a notch, 1 to 20 notches in one event both ways, a shorter notch one step; fingers one step in their direction"
run 727_compositor_still_pointer_runtime "the compositor's wheel and buttons with a pointer that rests (windows.mlx, built for the host): a turn goes to the window that opened above the one the pointer was moved over, back to the one below once the upper is gone from there, to none where there is none; a press is the upper window's, which keeps the pointer while the button is held; no motion where nothing changed"
run 720_brix_archive_chunks_runtime "brixOS's boot archive with packed files in chunks (archive.mlx and chunks.mlx), built for the host over an archive made here: BRIXFS03 counted and read, every chunk of a packed file through its record, BRIXFS04 no files; Archive.apart no for a file whose bytes another record or the records themselves lie in, by one byte at either end, yes beside them; a table of chunks for a file of 4 GiB none and nothing packed, a byte less taken"
run 721_kernel_elf_whole_pages_runtime "brixOS's ELF loading (elf.mlx, Segment.wholePages, which Process.loadSegments and Elf.wants apply), built for the host: the whole pages of a segment that lies in memory as in its file, none for another, one within a page or one of no bytes; what is before and after them is less than a page, for beginnings and lengths around two pages"
run 740_kernel_handle_table_runtime "brixOS's table of handles (files.mlx, Descriptors: 4,095 slots, those from 64 on in frames), built for the host against a model of it over nodes, frames and tables in the test's memory: 60,000 calls in a random order (openNode, duplicate, duplicateToWith, close, takeOut and insert, closeOnExec, room) while frames for it come and go answer as the model does, no_memory just when a slot's frame cannot be made; branches' copies with 0 to 65 frames made just when they are enough, and every frame and every node's count back when they go; the table full, copied and closed" 13 "the table of handles is its model's, and memory that runs out leaves it as it was"
run 728_ui_glass_over_runtime "std.ui.sidebar.glassOver: a header's translucent glass drawn after the page's rows leaves the header as if no row had been under it, pixel for pixel, dark and light; the rows below it stay"
run 755_kernel_nvme_runtime "brixOS's NVMe driver (nvme.mlx), built for the host against a controller played by a thread: a command without an answer within its 30 s (the clock moved on) fails, its late completion is not the next one's, the controller reset before it is given more; two in a row, or one that does not stop for its reset, take the disk offline, nothing more asked; a completion of no command of ours passed over; metadata beside the blocks, blocks of 1 byte or 64 KiB and doorbells past the mapped registers refused; the shutdown: both I/O queues deleted, CC.SHN, waited for, no command after it"
run 756_kernel_xhci_runtime "brixOS's USB driver (usb.mlx), built for the host against an xHCI controller played by a thread: a mouse brought up, read, pulled out, every page back; a command and a control transfer without an answer waited for one second, not as long as another mouse moves; Address Device and Configure Endpoint done after the driver gave up reach no page that was given back, one refused with the slot let go leaves none behind; 1023 scratchpad buffers refused, 512 not"
run 757_kernel_restart_survivors_runtime "brixOS's first process started again (scheduler.mlx, Scheduler.freeAllButRunning), built for the host with two processors: a process with a thread on the other one is kept, one that was stopped and one whose thread process_replace ended too, and the new first process gets another thread; once that processor has left the thread the process goes"
run 758_kernel_igb_ring_runtime "brixOS's Intel network driver (igb.mlx, Igb.transmit), built for the host with its registers and ring in memory: 15 frames taken, the 16th refused, from every place the head can be at (the tail at the head is an empty ring to the device); a frame sent makes room for one"
run 759_kernel_msi_control_runtime "the control word that switches a device's MSI on (brixOS's pci.mlx, Pci.messageOn, built for the host): enabled with one message whatever number it was left with (1 to 128), the read-only bits as they were read"
run 762_kernel_process_places_runtime "the places of brixOS's process table (scheduler.mlx), built for the host: how many memory adds, 240 at most; what is left of the thread table for further threads as without them; the walks' end is the highest place in use through 20,000 processes made and gone in any order, the table full, no place more, and empty again" 13 "the process table grows with memory, and a walk over it ends at the highest place in use"
run 770_priv_rules_runtime "who may run what as whom with brixOS's priv (projects/brix/priv/rules.mlx, built for the host): a rule for a user and for a group by its members, the account's own group and the kernel's, narrowed by as and command, with and without a password; every other user, account and program refused, one spelt alike too; 17 kinds of damaged line permit nothing and are named by their number while the lines beside them hold; of the caller's variables the terminal's name and the language alone kept, and only as plain words"
run 780_kernel_linux_group_permission_runtime "brixOS's Linux setpgid and TIOCSPGRP (linux/system.mlx, System.setGroup and putInFront), built for the host over a table of six processes: a process moves itself and its children and nobody else, user 0 too; into a group of its own or one that a process of its user's is in, an ended one's too; another user's group is EPERM there and in front of a terminal, one nobody is in EPERM and ESRCH, and the terminal keeps the front group it had"
run 781_kernel_tree_owner_runtime "brixOS's trees and whose they are (names.mlx, vfs.mlx, channel.mlx), built for the host over nodes and frames in the test's memory: REMOVE_SNAPSHOT takes out a tree only from a directory the caller may write and only one that is all theirs; a snapshot's nodes are their originals' owners', a link's too; another user's node gets a second name only from who may read and write it; a listener's channel end goes once, with the last name, and no copy of a tree has a listener"
run 782_priv_log_line_runtime "the line of the kernel's log that says who ran what with brixOS's priv (projects/brix/priv/line.mlx), built for the host: short ones whole; a path of 1,000 bytes shown by its start and its end with the program's name, the account and the whole outcome behind it within the kernel's 320 bytes; spaces and what cannot be printed are ? in the caller's words, which read as no outcome of their own"
run 783_kernel_system_program_runtime "which programs are brixOS's own (system_program.mlx, Process.setProgram, channel.Peer), built for the host over the kernel's tree, process table and channels: a file in /system/programs that is user 0's alone, not a name, a path, a second name elsewhere, a link or an interpreter; a channel end says what its holder was when it took it, loses that when the holder replaces its program by another's, and a pid used again inherits nothing"
run 785_bus_rights_runtime "what only the system's own programs have on MLXIPC (projects/desktop/ipc/policy.mlx): the desktop's services' names and the permissions notifications.manage, login.power and ipc.manage are the table's program's when it is one of the system's own, not a name's, a sandboxed app's or another system program's; the user's own rules take them away and cannot give them; a granted program has them; with the gate off all is as before; std.appid's beside and systemProgram on this process"
run 944_notification_fate_runtime "a notification's bubble at a tick of beacon's (fate.mlx): dismissed a millisecond after the tick read the clock, it fades out from then on, and beacon goes on"
run 949_init_durations_runtime "a service file's durations: the units, and a number of any length is the longest there is"
run 955_task_pool_jobs_runtime "std.task's pool: 10^6 jobs in batches, taken by whichever thread, each result there once; joins that help inside recursion; contexts and results of every size, moved in and out; records used again and none left out"
run 956_task_scopes_cancel_runtime "std.task's scopes: a cancel reaches every scope below and is told once, a job that never began dropped before it ends, a cut parallel loop telling nobody; the first error by order, one that cancels and one that does not; deadlines, and what a call brought at one handed on; waits in the kernel and for another thread ended from their first instruction on"
run 957_task_pool_workers_runtime "std.task's workers: retired and started again, never above the bound, one more for each that waits in the kernel, woken for work and not for more, a job spawned at any step of a worker's way to its park run, one that ends as its joiner parks waking it; joins across threads that own no deque; 24 outside threads on 16 slots; one processor"
run 958_task_ranges_runtime "std.task's parallel loops: every item once whatever the grain, sums and lists in the items' order, the first error ends it, rows within rows, the arena back after each run, with workers and with none"
run 959_shared_heap_cache_runtime "std.shared.heap's cache a thread: blocks zeroed, aligned and apart among six threads that free each other's, the live bytes exact when they ended, 150 threads in turn on the first one's slabs, a heap emptied under it"
run 960_task_pool_process_runtime "std.task's pool in its process: a worker takes none of the process's signals and still hears a cancel, whatever mask it was started with, and one that comes late does not end the call after it; a shorter time for parked workers holds for those parked already; forks while the other threads take and free blocks, queue jobs and park: the child's heap, pool, scopes and cancel"
run 961_task_pool_straits_runtime "std.task's pool in straits: a thief stopped between its two compare-exchanges while its job's record is used thousands of times runs nothing; entries of joined jobs left in a deque are not run again; a joiner deep in its stack helps with nothing, on a main thread with a small stack too; a job queued while a joiner parks gets another worker; without memory for threads tasks run at their spawn, without any for records a loop goes on whole"
run 962_task_pool_storm_runtime "std.task's pool under everything at once: seven threads that spawn, more workers than processors and their number changing, thieves that stop with an entry in their hand, batches, loops, cancelled trees of scopes and kernel waits, every result right and nothing left at the end; then the process ends in the middle of it, by its main thread, a worker or another thread"
run 963_task_deque_runtime "the task pool's deque alone: its owner pops two or three entries under three thieves, four million times, and fills 300 deques through two grows: each entry taken once, none lost"
run 964_task_one_processor_runtime "std.task's park protocol from outside, on one processor, on all, with workers that end after a millisecond and with none: a body that waits for what its tasks send, a hundred thousand rounds with a task queued at every step of a worker's way to its park; with every worker in a wait of the kernel the task that ends it comes all the same"
run 965_task_outcomes_runtime "what std.task's scopes and loops answer when their tasks run at the same time: the error that came first, also where the body handed on the cancel it brought; deadlines; an inner scope's value though the outer one was cancelled; parallel_try's own error; the grain a scope is given; a workerIndex no two threads have at once"
run 966_task_cancel_waits_runtime "std's own waits in tasks (std.net's accept, receive, readable and poll set, a name server's answer, task.ready on a pipe, task.sleep) ended by a sibling's error, through a scope and a loop, and by the deadline, each saying so; a cancelled task's defer writes and its loop runs whole; the task every worker waits for comes, also while each reads the output of a child that waits for it; a child process waited for to its end; a megabyte each way between tasks"
run 967_task_join_recursion_runtime "recursion through std.task: 200 scopes deep, a tree of 2^14 with results and with an error from its bottom, loops four deep below scopes, on every processor, on one, with one worker and with none"
run 968_task_typed_storm_runtime "std.task's typed interface under everything at once: four threads, 16,000 scopes with owners as captures and results, trees that fail in one leaf, cancels and deadlines at any moment, loops in loops and scopes in loops; every number right, every owner given up once, no task's record left"
run 969_task_arena_retires_runtime "ten million runs of a loop that each make a KiB in the values' arena, with 64 workers, one and none, hold one run's a thread; after a burst the workers have ended within two seconds, and the next ones' take no new mapping; a hundred loops, joins and waits on sockets leave the asking thread's arena where it was; MLX_THREAD_CHECK=1 overwrites each byte of what is put back"
run 970_task_crew_runtime "numbered pieces of work that go on after the call that gave them (std.task.crew, the video decoders'), on pools of one, two and seven workers and of none: begun in their order, never two on a seat, waiting for one another; a worker that sleeps in one replaced, one an owner sleeps for begun before the pool's other tasks; tasks that hand in others from seven threads; a join that takes none of them; an owner in another arena; all of it given back"
run 971_task_record_generations_runtime "the generation of a task pool's record: an entry of an earlier job claims nothing, and a record that has had all 2^32 is not used again"
run 972_scope_inside_turns_runtime "a loop that began its turns before a scope of std.task turns in the scope's body, on the main thread and on a Safe Thread, a scope in a scope: what the arena held when the scope was opened stays, the scope's own record among it, and a turn behind the scope goes back to where the loop began"
run 975_task_grain_measured_runtime "a loop without a grain measures it as long as it runs: one slow item at its start does not leave a million cheap ones in calls of one, and items that become slow, or were so before the cheap ones, are taken few at a time; a grain that was given stays"
run 977_task_crew_in_tasks_runtime "crews that tasks open and close while every worker of the pool is in such a task, one, two and more of them, and inside recursion: whoever closes one runs what of its own is still queued, and nothing of another's that would wait for it"
run 978_task_fork_at_first_scope_runtime "two hundred processes that fork while another of their threads opens the first scope, each at another moment of it: the child opens scopes of its own"
run 979_task_short_waits_runtime "a task sleeps a hundred microseconds, and a deadline of two hundred ends a longer sleep: neither takes a millisecond, neither is over too soon"
run 980_optional_struct_values_runtime "an optional of a struct, a union or an array passed on by value: read from a variable, a field, an element, a constant's copy, captured, returned, given to a job and back, it is null or a value as it was; a value that is none yet becomes one inside a tuple, an error union's payload and a branch too"
run 981_tuple_and_error_union_places_runtime "a tuple and an error union in memory: as a field between two bytes, an element, an optional's payload, a variable of the module with a value, kept by a block and by jobs, each element in its own width at its own offset and the next field untouched; an element written alone and its address; a struct that comes back in one is the caller's own; arrays of u12 and i5"
run 982_assignment_keeps_the_place_runtime "an assignment to a local struct, array, union or optional writes the place its address, a slice of it or a method's receiver was taken of; undefined assigned writes nothing, and handed on it is a place"
run 983_errdefer_runtime "an errdefer runs when an error leaves its block for the caller, through try, a returned error and a returned union that holds one, in its turn among the defers and automatic drops, and on no other way; in functions, methods, block literals and the bodies of tasks (tests/run_errdefer.sh has what is refused)"
run 985_returned_addresses_runtime "literals, slices of copies and handed-back addresses returned stay whole after the frame is gone; a struct a for gives comes back whole from the loop, alone, as an error union's payload and in a tuple (tests/run_ownership.sh has what is refused, MLX-E6011)"
run 986_returned_parts_of_locals_runtime "a parameter, a var and a const tuple or error union that something points at come back whole, by element, through the pointer and as a slice of an array in them, after their frames are written over; an address of the caller's comes back out of a table beside the frame's"
run 987_error_unions_in_tuples_runtime "a value and an error given for an element of a tuple that is an error union have their tag there, in literals and in tuples made before, nested, as arguments, results, fields, variables of the module, payloads"
run 988_loop_values_of_words_runtime "a loop's value of three words or more (a tuple, an optional and an error union of a slice, a ?i128) arrives whichever break ends it: in an if and behind it, out of a loop inside, before cleanups, a turn after another"
run 989_replaced_through_addresses_runtime "a struct, an array and a union replaced as a whole, by name and through a pointer, while something points at them: what is read afterwards is of the new value, though fields were written or read before, in one block, in branches and in turns of a loop"
run 990_task_watch_runtime "a program's tasks as another process sees them (MLX_TASKS=1, std.taskwatch): a known tree of scopes and tasks, who runs each and where it was spawned, by function; the join, the kernel wait, the lock with its holder and the channel that others wait for, since when; the system's own thread list agreeing; the end's counts, the longest time a lock was held, items lost with their channel; without the variable nothing"
run 991_task_watch_readers_runtime "readers of a busy program's tasks: every copy of a record that is said to be whole fits together, readers killed while they read, the program's sums right; the values of shared handles that follow each other at one address, read as fast as they are made, never one with the size of the other"
run 992_task_watch_ends_runtime "the picture of a program that is killed at any moment, that crashes in a task, that forks, that becomes another program, that has more tasks and scopes than the tables hold; what it left taken away by the next; written over by a process that took the right while the program works on; its user reads it and may not write it, another user neither"
run 993_task_watch_threads_runtime "the Safe Threads of a watched program: more of them started and joined than the table of scopes has places, and none left there; three that stand still found by name under the scope they were started on, one with a scope and a task of its own, one waiting for a channel, one over and not joined; main's join a wait for the end of the first; each counted where it was started, the one that failed too; a scope cancelled with the one above it is said to be, and one that ended with a thread nobody joined is not"
run 994_task_watch_lasts_runtime "a watched program leaves as much in its thread's arena as an unwatched one, whatever it does again and again: locks taken, tasks, threads and scopes ended, waits, loops; one that may write no file as large as the picture runs unwatched; a recursion that takes a lock at each step is a few places, and a lock reached by more ways than the table of places holds is counted whole, the one taken after it too; the reader of a picture whose program's file is broken: every number of its headers, segments, symbols, lines and block literals led out of the file or past the last address, the file cut in half and empty; whole again it names its places as before"
run 995_work_beside_runtime "work beside a loop (std.task's Works and Work(T)): a task's result taken on the thread that spawned it, woken for it; a hundred thousand turns summed, a body's error as the work's failure, a thousand values posted through a port in their order; the newest wins (a waiting one, one that was done and not taken, twenty in a row: no value of an older one is ever taken); three places at once; a cancel; an owner moved in and one back; every value that was made ended once"
run 996_work_beside_close_runtime "work beside a loop ended from outside: a sleep of a minute, a wait for a pipe nobody writes and a computation between check points cancelled within a moment, each body told so; the works closed with all three and a stream under way, joined, nothing run after; work that waited for a thread of the pool never runs and what it was given ends; values posted before the close taken after it; works of a window's state closed and used again"
run 997_work_beside_wake_runtime "the wake of work beside a loop: works that spawned nothing have no thread and no descriptor; forty thousand posts while the loop is busy are one wake, every value in order; few wakes beside the values when the loop takes meanwhile; nothing posted, not ready; two loops' works apart, one closed and the other's work as it is; the handle waited on beside a pipe"
run 998_work_beside_use_runtime "what a window does with its slow work, in both shapes the interface could have had: a directory of some nine hundred names read by a task in parts of 64 and a picture decoded at once, taken by the loop from places; gone on to another directory twenty times before the first was read, the second alone shown; what is no picture and no directory as failures; closed half read; the same reading with completion calls"
run 999_work_beside_edges_runtime "work beside a loop at its edges: the end of a work taken once and after its last value, two thousand times against the task; a cancelled place ends what it holds at once, a thousand works replaced while they post leave nothing; works closed by their own close attended still when spawned on again (waited, posted); work begun from another's delivery fifty deep; a failure after posts; with every thread of the pool asleep the next work is not run by the spawning call and is delivered when one comes back"
run 1000_fs_tree_steps_runtime "std.fs's trees in steps: a tree with a file of 9 MiB, a link and folders in folders copied step by step is what copyTree makes, files and bytes counted, the large file in several steps; ended in the middle of a file or between two, nothing at the target and the source whole; a copy into its own source through a link or with .. in the path not begun; a move on one file system done at once, to another one copied and only then removed; a removal counted, ended early"
run 1001_file_jobs_runtime "the desktop's file work beside a loop (projects/desktop/shared/transfers.mlx): a tree copied by a task with its progress, second names, two requests in their order, one stopped in its first path and one after it, works closed during a copy, a move, failures counted, the trash"
run 1002_filemanager_visible_range_runtime "the file manager's visible range from the scroll position: the items a drawing begins and ends with are the ones a walk over all 16,384 finds, grid and list, at every scroll position near the top and the end"
run 1003_thumbs_task_runtime "the desktop's thumbnails beside a loop (projects/desktop/shared/thumbs.mlx): a picture made by a task and read back from the cache, no picture and a 400-megapixel header marked and not decoded, a batch of twelve ended by a changed folder, a picture replaced while the task reads it and a file that became a picture after its mark asked for again, the works closed on a batch"
run 1004_folder_reading_runtime "a folder read beside a loop (projects/filemanager-shared/reading.mlx): 3,000 files, a folder, a program and two links read whole in one part and as they come with the first 256 first, a path that is no folder said so, asked again only the newest reading taken, the works closed during a reading"
run 1010_ipc_pending_runtime "a call whose reply is taken when it is there (std.ipc.pending, std.ipc's expect, take and overdue): the table alone with the time handed in (found by its serial once, overdue in the order of the times, an asker gone takes its calls, a purpose asked again, a full table, a call put back); over a channel: three calls sent and none waited for, the answers in the service's order each with its purpose and asker, a signal between them handed over, a reply to a serial never asked passed over, the answer for an asker that went passed over, nothing there answered at once, a call never answered overdue after its patience and not before, the service gone"
run 1011_display_ask_runtime "the settings program's Display page asks the compositor for a mode without waiting (display.mlx's begin and step against compositor/mode_change.mlx's listener): begin back at once with the request sent, nothing came while the compositor is at it, the answer when it gives one (set; not set with its reason), one request at a time, a silent compositor ended by the clock and one that went at once"
run 1012_terminal_moves_runtime "std.terminal's cells moved by blocks, against a screen the test keeps a cell at a time, at chance: lines scrolled up and down in a scroll region, lines and characters put in and taken out by one and by many, on rows shorter and longer than the blocks a copy moves; every cell after every step, and the history the lines leave into, read back through the view once its ring has wrapped"
run 1013_editor_lines_runtime "the desktop's editor keeps its line starts up to date at an edit and moves its text by blocks, against a text kept a byte at a time and the lines a reading of the whole text finds, at chance: selections of every size replaced, deleted and typed over, new lines, tabs, backspaces, undo and redo, more lines than the table holds, a text that does not fit"
run 1014_lock_answers_runtime "the lock's question to the login service, taken when it is there (lock/login.mlx's begin and step), against a bus the test plays: the owner named by the bus, the Unlock to it, true allows and false denies, the password in no buffer once it went; true with the serials to come before anything was asked, before the owner is named and after, from another connection, and the owner named by somebody else, passed over; the service's true to the attempt before (answered twice, answered after five seconds of silence) not the next attempt's; errors, a name that is no connection's, the bus gone in the middle; a second password while one is checked wiped unsent"
run 1015_sound_recheck_runtime "control's Sound page tells the server to ask the bus again a fifth of a second after a permission was switched, by a due time and not a sleep: not said before its time however often the tick looks, said once it has come, waited out and said by a window that closes meanwhile, nothing waited for when nothing is owed"
run 1016_greeter_end_runtime "the greeter's Restart and Shut Down, taken when they are there (greeter/login.mlx's beginEnd and step), against a bus the test plays: the call out at once and nothing waited for, true accepted, false and AccessDenied refused, another error and no boolean no answer, each given once; beside a login and the accounts each answer what it answers in either order; no answer in ten seconds ended by the clock and its late yes nobody's; the bus gone"
run 1030_codemap_parse_side_by_side_runtime "the code index of a tree whose 97 files are read and parsed side by side is the index of the same files read one after the other: numbers in the walk's order, tokens, nodes, declarations and uses; a file of 2.6 MB; a file known before; a folder of five"
run 1031_observatory_scene_bands_runtime "Observatory's map drawn on the processor in bands of rows, several at a time, is word for word the picture one thread draws: spheres, glows and lines at chance, a short last band, a view cut by the picture's edge, a small one, an empty one, the background as a tile; nothing outside the view written"
run 1032_observatory_disk_look_runtime "Observatory's look at the disk beside its window (the newest time of 200 files and their folders, how many are there) answers what the walk on the calling thread answers: nothing to wait on before the first look, no second look while one is under way, a file written later, one taken away, a folder's time alone; a look forgotten answers nothing and the next one does; closed with 40,000 names under way"
run 910_resonance_system_runtime "what resonance asks of the system it runs on (projects/desktop/audio/system.mlx) through the loop it runs on (dbus.loop), built for the host: a period timer readable by its token and not before its period; however the reads fall, what it says it fired adds up to the periods that passed by the clock (none early, none lost, a pause of several periods caught up in one read); what fired before timerTaken dropped; two timers apart; closed, nothing wakes the loop; no period no timer, a period past the clock's end one that never comes; INT and TERM on the stop handle, each said once; who holds something the process that has it open, by its name from /proc, cut to the room given, nobody what nobody has; ALSA's cards and PulseAudio apps Linux's"
run 786_compositor_lock_hotkey_runtime "the compositor's lock hotkey under keyboard-shortcuts-inhibit (windows.mlx, keyboardKey, built for the host): a window that took the hotkeys gets Super and the other hotkeys, the lock hotkey still runs the locker and does not reach the window, Super does not stay held; without an inhibitor as ever"
run 890_card_canvas_kernels_runtime "Voyager's card canvas's kernels (projects/webkit/port/mlx/card), compiled by our Vulkan driver's shader compiler and run in the interpreter of the card's words, word for word the processor's reference: the sprite for every alpha, the quad through maps at chance with edges, masks and matrices, the blur against three boxes run"
run 891_card_canvas_painter_runtime "Voyager's card canvas's painter over our Vulkan driver, the kernel's own calls and the model of the card: a page's tiles, scrolled, faded and changed in part, word for word the processor's, copied out and painted into the window's own pages; uploads counted, the oldest pictures let go, what reaches past a picture refused, a late card left, nothing kept once closed"
run 892_card_canvas_memory_runtime "Voyager's card canvas and the card's memory, on the same path: a video of a new picture each frame keeps to two blocks of it, a block taken beyond them is given back, a picture larger than a block or one more than there is room for is refused for that frame alone, what is forgotten is free"
# The kernel's code over memory of the test's own: a copy of projects/brix's
# modules in which two things are changed, each in one place. The kernel's
# view of physical memory (layout.mlx, KERNEL_VIRTUAL) is where a program can
# map something, and the privileged operations (cpu.mlx's op1 and op2, a
# SYSCALL into the boot blob: Linux would take it for one of its own) do
# nothing: this is processor 0, a port reads as with no device there. (A
# test may play them itself: cpu.host1 and cpu.host2, cpu.hostTime for the
# processors' counter, and smp.arenas for the processors beyond the first;
# tests/support/kernel_machine.mlx is a whole machine made so.)
kernel_memory() {
    local test=$1 words=$2 dir=$work/kernel_memory status=0
    if [[ ! -d $dir ]]; then
        mkdir -p "$dir/tests/support" "$dir/projects/brix"
        cp tests/support/kernel_machine.mlx "$dir/tests/support/"
        cp -r projects/brix/kernel projects/brix/registers "$dir/projects/brix/"
        cp projects/brix/*.mlx "$dir/projects/brix/"
        # (The records the kernel shares with std, by their path.)
        mkdir -p "$dir/std/bootstrap/os"
        cp std/bootstrap/os/*.mlx "$dir/std/bootstrap/os/"
        sed -i 's/^    pub const KERNEL_VIRTUAL: usize = 0xFFFF800000000000$/    pub const KERNEL_VIRTUAL: usize = 0x100000000000/' "$dir/projects/brix/layout.mlx"
        sed -i -e 's/^extern("syscall") fn op1(number: usize, a1: usize) -> isize {}$/pub var host1: ?fn(number: usize, a1: usize) -> isize = null\nfn op1(number: usize, a1: usize) -> isize { return if host1 != null { host1.?(number, a1) } else if number == layout.Op.CPU_ID { 0 } else { 0xFF } }/' \
            -e 's/^extern("syscall") fn op2(number: usize, a1: usize, a2: usize) -> isize {}$/pub var host2: ?fn(number: usize, a1: usize, a2: usize) -> isize = null\nfn op2(number: usize, a1: usize, a2: usize) -> isize { return if host2 != null { host2.?(number, a1, a2) } else { 0 } }\npub var hostTime: ?fn() -> usize = null/' \
            -e 's/^    pub fn timestamp() -> usize { return @cycles() }$/    pub fn timestamp() -> usize { return if hostTime != null { hostTime.?() } else { @cycles() } }/' "$dir/projects/brix/kernel/cpu.mlx"
        sed -i 's/^var arenas: PerProcessor/pub var arenas: PerProcessor/' "$dir/projects/brix/kernel/smp.mlx"
    fi
    if ! grep -q 'KERNEL_VIRTUAL: usize = 0x100000000000$' "$dir/projects/brix/layout.mlx" || grep -q '^extern("syscall")' "$dir/projects/brix/kernel/cpu.mlx" || ! grep -q 'return if hostTime' "$dir/projects/brix/kernel/cpu.mlx"; then
        echo "FAIL $test: layout.mlx or cpu.mlx is written another way than kernel_memory (tests/run_std_modules.sh) expects"
        failures=$((failures + 1))
        return
    fi
    cp "tests/$test.mlx" "$dir/tests/"
    if ! "$compiler" --quiet "$dir/tests/$test.mlx" -o "$work/$test"; then
        echo "FAIL $test did not compile"
        failures=$((failures + 1))
        return
    fi
    "$work/$test" || status=$?
    if [[ $status -eq 13 ]]; then
        echo "ok   $test: $words"
    else
        echo "FAIL $test: check $status failed"
        failures=$((failures + 1))
    fi
}
kernel_memory 722_kernel_archive_store_runtime "the kernel's store of packed files (projects/brix/kernel/archive.mlx, Store) over its own frames (memory.mlx), real threads as four processors: every chunk's bytes, a chunk with a flipped byte, tables and sizes that lie, two records of the same bytes, memory out, claims left lying and taken back, chunks made by a claim and a fetch at once while other programs write over what came back; every frame accounted for, none free twice"
kernel_memory 723_kernel_vfs_packed_files_runtime "the kernel's file tree (projects/brix/kernel/vfs.mlx) over an archive with damaged packed files: reads, copies, writes and cuts at a damaged chunk are io_error and change nothing, what lies before it is had, memory out is no_space, a write makes pages of the file's own"
kernel_memory 925_kernel_space_counts_runtime "what a process's memory is said to be (projects/brix/kernel/memory.mlx, Space.holds) against a walk over every page table, after each of 40,000 random steps of five processes: mappings, objects, a packed program's pages, files mapped that change meanwhile, a device's, branches, copies, memory out, a second processor answering its flushes in its own time; what the kernel places lies over no mapping the program put there; and a file's mapping (node_map, node_map_at): no page and no chunk at the call, each page the file's at its first touch, zeros where the file was cut, the file held by it"
kernel_memory 930_kernel_fixed_places_runtime "a mapping put where the process has pages of no mapping (its program's segments, its break, the stack it started with; projects/brix/kernel/process.mlx, mapFixed): a file there is what is read and the page before it free again, once another processor that has it answered; exists with KEEP, touched or not; a file over the break or the stack refused, memory there zeros; the break not raised into a mapping or the loader; what the kernel places where the program just unmapped a mapping of its own waits for the other processor, and the unmapped frames go back"
kernel_memory 931_kernel_memory_threads_runtime "brixOS's memory calls and page faults from eight processors at once (threads, each with a cache of translations that forgets only what the kernel tells it to), through the kernel's trap path: programs of up to four threads map memory, changing files, packed files and memory objects anywhere, over what is there or only where nothing is, reserve, unmap, move the break, branch, make threads, end and stop each other, also with memory out in the middle: every page says what its thread left there or its file has, a branch nothing its siblings wrote since, a processor's old translation names a held frame; the counts, holders, files' uses and the thread table right whenever looked at; no frame, change or claim left after a round"
kernel_memory 926_kernel_chunk_waits_runtime "a fault on a chunk of a packed file that another processor unpacks, through the kernel's trap path and scheduler: the thread sleeps at its instruction until the chunk is published, damaged or not, or a job is free, and is told by nothing else; three processors and eleven threads over one file come to the kernel a few times a chunk; a kill ends one that sleeps so; a processor that unpacks answers its flushes meanwhile"
kernel_memory 930_kernel_wait_list_cases_runtime "the kernel's wake lists (projects/brix/kernel/waiters.mlx) on a machine of one processor: 120 threads in reads of 120 pipes, 120 in waits for channels, 60 in reads of sockets, 16 that wait for a child each: a change readies the one thread that waits for it and nobody else, and the scheduler's passes visit none that waits; a signal, an alert and an alert before the read each end a read; a handler of the Linux layer's leaves the rax of a thread that is in no call as it was, and one that ends a sleep whose time had come sleeps as long as it asks for; a suspended thread and a stopped process's do not run until they go on; a child that leaves a group ends the wait for it; an event that can be taken from now on (the upcall set or over, its kinds, its thread's end) ends the event thread's read; the room a sound driver makes, or its device's going, ends the write that waits for it"
kernel_memory 930_kernel_wait_lists_runtime "the kernel's wake lists under chance, eight processors in turns (tests/support/kernel_machine.mlx: the kernel from its trap path on, programs that read, write, wait, connect, branch, end, stop and suspend each other): after each of 720,000 entries every wait that is over is ready, whoever became ready had a reason, nobody who does not wait is in a list, nothing noted is left, no processor sleeps while a thread could run; and at each round's end nothing is left of the programs"
kernel_memory 931_kernel_wait_lists_processors_runtime "the same machine with its eight processors at once, for thirty seconds: no wake is lost where one races a thread's way into its wait, an end or a timeout, every answer is one the call may have, the kernel's audit of its threads and lists stays clean, and every program ends"
kernel_memory 932_kernel_word_calls_runtime "the calls on a word of memory and an idle processor's next thread without the kernel's one lock (projects/brix/kernel/words.mlx, scheduler.mlx), by the kernel's own code on eight processors at once for a minute and a half: programs of up to six threads with two locks and one handed over, words that count up, waiters moved both ways and to a lock, deadlines, alerts, events, stops, suspends, affinities, kills and process_replace between them: whoever has a lock has it alone, a handed word names who it was handed to, no wake, alert or deadline is lost and none comes early, as many waits were woken as the wakes say, no thread is on two processors or runs stopped, suspended or ended, no processor idles beside a ready thread or an uncovered deadline, and the kernel's audit of its queue, heap, buckets and loaded sets holds; the programs read and write a field of pages that is mapped anew and goes with them, through translations each processor remembers until the kernel has it forget them, without tags and with: no word of before a change that is over, no page, table or root that is nobody's, no tag of another space's"
kernel_memory 933_kernel_late_deadline_runtime "a deadline set on one processor while a sooner one is the soonest, which ends on its way to sleep: the idle processor is told of the later one, by a word's wait without the kernel's one lock (projects/brix/kernel/words.mlx) and by one with it (Scheduler.suspend)"
kernel_memory 937_kernel_look_before_halt_runtime "the look at the ready queue before a processor idles (projects/brix/kernel/looks.mlx, scheduler.mlx's looksFor), on three processors in a fixed order: a thread woken while its processor looks is taken there and no idle processor is sent an interrupt; of two woken meanwhile the second has the idle one told; one left queued when the look took the first has it told by the processor that looked, after it said it comes no more; a look in vain lasts what the way to the halt cost, then halts, is woken there, and measures that way; a processor without hope looks once in 64 sleeps; a look ends at the soonest deadline; what the looks' outcomes make of the hope"
kernel_memory 938_kernel_look_meanwhile_runtime "what else happens while a processor looks at the ready queue before it idles (projects/brix/kernel/scheduler.mlx's looksFor), on three processors in a fixed order: a sooner deadline set meanwhile, with no idle processor whose timer could be set for it, ends the look where it is; a flush asked of the processor is answered at its next look; a thread held to the processor that looks is taken by it and no idle one is sent an interrupt; one held to the idle processor has that one sent the interrupt, and the processor that looks passes it over and takes its own; a suspended thread resumed meanwhile by a call with the kernel is left to the processor that looks; where one processor runs none looks; the words of who comes for a processor beyond the 32nd"
kernel_memory 934_kernel_crash_without_lock_runtime "the kernel stopped by a fault of its own on a processor that has not the kernel's lock (projects/brix/kernel/trap.mlx), a small lock held and the kernel another's: the others are told to stop first, the report is made once and waits for nobody; a second fault of another processor or its own does not take it away; one that waits for the kernel stops"
kernel_memory 934_kernel_idle_interrupt_runtime "an interrupt in an idle processor's halt and a thread made ready for it at the same moment (projects/brix/kernel/scheduler.mlx): before the thread goes on, an interrupt key's event went to its group, and a thread that reads the line that came is ready and an idle processor told of it; a flush's interrupt there is answered while another processor has the kernel, and the halt goes on, also beside a polled wait and after a call"
kernel_memory 934_kernel_deadline_next_wait_runtime "the deadline pass and a wake at one wait on a word (projects/brix/kernel/thread.mlx), two host threads at once until they met two hundred thousand times: a thread that is woken as its deadline comes goes on and waits again, and the pass never ends that next wait"
kernel_memory 934_kernel_stop_and_create_runtime "a call that waited for the kernel as its process was stopped (projects/brix/kernel/scheduler.mlx, stop, createThread and goOn), on three processors in a fixed order: a thread it makes does not run until the process goes on, and then it does; when it ends the others for another program, the one that stays goes on with nothing left of the stop"
kernel_memory 934_kernel_held_child_runtime "the child of a branch, held until another processor dropped what it remembers of its parent's pages (projects/brix/kernel/scheduler.mlx, changeEnded), on five processors in a fixed order: when the change is over an idle processor is told of it, one of its own set where it has one, else the end of a slice"
kernel_memory 934_kernel_processor_time_runtime "what a processor counts of the time it ran programs (projects/brix/kernel/scheduler.mlx, charge), on two processors in a fixed order: the last turn of a process is the processor's too, also of one nobody holds, whose records are given back at its end"
kernel_memory 935_kernel_tagged_translations_runtime "translations that processors keep under a tag of spaces they left (projects/brix/kernel/memory.mlx, Space.activate and mark; smp.mlx, noteFlush), against a model of a processor that keeps every one it is not made to drop: four processors run, change, branch and end processes at once, with tags, without, and with the setting changed in the middle: no access through a frame that was given back, none to what was there before a change that is over, no tables of a space that is gone; a mark that is missing is found and ends the tags; one processor stopped at each operation of a load, a change or an end, with another one's action put there"
kernel_memory 936_kernel_flush_ranges_runtime "what a change has other processors drop (projects/brix/kernel/smp.mlx): its pages one by one up to 32, everything above; one command to all of them where more than half are asked and every processor of the machine is the kernel's, also while one idles, else one each, in both modes of the APIC, x2APIC's behind its fences; processors that are held or wait for the kernel answer all the same; the setting translation-tags"
kernel_memory 937_kernel_frame_stocks_runtime "brixOS's frames by themselves (projects/brix/kernel/memory.mlx: each processor's stock, the list of batches, a hand for a fault made without the kernel's lock): every frame handed out once, from the lowest up, zeroed; all of them back are free, each found once, no stock above its bounds; the last one back is the next one out; a frame held twice, a page that was never handed out; frames in another processor's stock found when nothing else is left, and memory out after the last; a hand's frames cleared, what comes back kept as cleared; memory not said to be out while a processor has a hand; 40,000 steps by chance on four stocks with the free memory counted beside"
kernel_memory 938_kernel_space_claims_runtime "the claim of a space and the processors' marks (projects/brix/kernel/memory.mlx), threads as processors: a mark turned away from a claimed space and from every space after two claims, taken again once the kernel is let go; the audit's look at a mark; a writer that forgot its claim counted by the tests' kernel; a claim that waits for a mark; three processors that mark while a fourth claims, never both inside; a holder that waits for a mark stops at the system's end"
kernel_memory 939_kernel_quiet_faults_runtime "the steps of a page fault made without the kernel's one lock (projects/brix/kernel/memory.mlx's Space.makeUnlocked with a processor's hand and mark, which faults.mlx puts together), threads as processors: a first touch makes three tables and sixteen zeroed pages out of a hand of nineteen; a run ends at the end of what holds the address, at a page that is there and at the end of its table; a page that is there, one that may not be written, an entry held for a change, a hand too small; four processors on the same pages by chance while a fifth claims the space and drops them, 3,000 rounds: a page made by exactly one, nobody writes under the claim; memory that is out; and as many frames free at the end as before"
kernel_memory 940_kernel_fault_schedules_runtime "a page fault made without the kernel's one lock against the kernel's holder, schedule by schedule (two processors, one thread of the host: the fault stands at its mark, the call's claim waits, the fault goes on in that wait): a page the kernel makes for a call or a fault with the lock beside a first touch of the same page is one page and keeps its thread's byte; nothing is made under a mapping that memory_unmap took or past a break that was lowered; a branch's child reads nothing the parent wrote later; a third space claimed in one hold waits for its marks; a second entry of the kernel inside a hold does not end the hold's claim; memory_map at a place of the kernel's choice claims; every frame free at the end"
run 477_displays_fit_runtime "std.displays on ordinary memory: where a picture lies on a display of another size and shape (bars above and below or beside it, the wide monitor's picture on a 4:3 display, pixels that are not square), a plain colour as itself and black bars at any sizes, the frame's own size, half and twice, red-first displays, frames at chance against the mean in whole numbers; after changes named the display is what the whole frame gives and no more was written than changed, also brought in slices; seven displays at most, none the frame is too large for"
run 489_display_modes_runtime "the modes a display's monitor offers and a mode changed while the system runs, built for the host: the user's monitor's first block (its own 3840x1080 timing as the machine's log gives it) and what a link's limit says of it; established timings by their bits, those of the third kind, standard timings by their codes with the standards' numbers, a code without a timing, reduced blanking for a monitor that takes it; an extension's video codes beside a timing written out, interlaced and pixel-doubled ones, a code beyond the table, a mode named twice kept once, the largest first; no EDID and one that does not add up; every request against a driver and a clock that are tables: asked for and pending, confirmed and kept, the clock running out (taken back by the kernel, once), taken back by hand, a second request while one is pending, nothing pending, a mode the display lacks, a size of a driver that makes any, a mode refused with nothing written, a change that fails with the mode before back or not, a way back that fails, a remembered mode set at boot and forgotten, the modes listed anew when the monitor says more of itself; the records byte for byte; the remembered file's text and what a boot does with it; a size asked for at any rate is the monitor's own mode of it, an unlisted size at a rate is none; a list of an EDID that names every kind of timing made with less than 64 KiB of the value arena"
run 490_gpu_mode_change_runtime "a Radeon's TMDS output given another mode while the system runs, built for the host, against a card that is a table and a ROM whose tables write down what they were told: the modes judged without a write (one that fits, the one that runs, another rate of its size, more than the output carries, less than it sends); from the monitor's own mode to 1920x1080 write for write and table run for table run what a boot's mode set does for that timing, every other processor held before the first write and let go after the last; back by the timing read from the controller's words, the picture at the aperture's start (two places in turn, not further up each time); a mode the output does not carry, a card without its ROM and an output that is not TMDS refused with nothing written and nobody held; a failure at every table's run in turn and at writes that do not hold with the mode before back, one not known to be back said as that; the user's machine as it is, the monitor's HDMI block not read: HDMI signalling for its own mode, DVI for 1920x1080, and back; 1920x1080 from the firmware's DVI signal by HDMI for an HDMI monitor and by DVI for one that is none, and DVI again when it fails; held and let go alike on every path; the plan made from what the card runs at the change, not from what was read after the last one"
run 491_desktop_mode_change_runtime "the desktop laid out anew when the display's mode changes while the compositor runs, on the host: where a window goes in a work area that changed (the room beside it shared out as before, one off the new screen brought inside, one larger than it made its size, there and back where it was); the top bar and the dock, a maximized, a fullscreen, a snapped, two tiled, a floating, a too large and a minimized window from 1024x768 to 800x600, to 3840x1080 and back; the question whether to keep the mode: its card and buttons on small and large screens, its seconds, its words in English and German, Enter, Escape, other keys held, a click on each button and elsewhere, drawn dimming the screen with Keep in the accent"
run 535_compositor_key_repeat_runtime "the compositor's keyboard as brixOS's backend feeds it: a held key's press again (a PS/2 keyboard's typematic repeat) goes to no one; with the de-ru keymap and without one, Shift, Control, Alt and AltGr held past the repeat's delay let go at their one release, Caps Lock held so locks once and unlocks at its next press, a letter's repeats and its press after the release; without a keymap Right Alt holds Alt (Mod1) and of two keys holding the same modifier one let go leaves it held"
run 536_ui_keyboard_keys_runtime "std.ui's keyboard: what each key holds by the keymap the compositor sent, in the group in use: Right Alt the third level on a German keymap and Alt where the keymap makes it Alt_R in Mod1 (US), both in a keymap of two layouts (us,de) by the group, Caps Lock Lock and Control under ctrl:nocaps, Menu Super under altwin:menu_win, without a keymap (and after one std.xkb cannot read) what the keys' names say; the keymap's state fresh after reading them"
run 537_compositor_modifier_sides_runtime "the compositor's own Alt, Shift and Control (Alt+drag, Ctrl+Alt+F1, Alt+Shift+Q): of the two keys of a pair one let go while the other is held leaves the modifier held, both let go it is not; directly and through windows.keyboardKey with the session locked"
run 492_display_page_runtime "the settings program's Display page and its way to the compositor, on the host: the compositor's file as brixOS writes it (who sets the modes, where to ask, the seconds left, each mode with its rate, own, running, kept, or why it cannot be set) and as another system writes it; the rows and the line the page says; org.mlx.Display.Ask on a channel of the compositor's listener in MLXIPC's native format: the request as the compositor reads it and every answer as the asker gets it (set, refused with the reason, busy, no such mode, not allowed, failed with the mode before back or not), a call that is no Ask, an asker that went, the listener gone with the compositor, the page asking with nobody listening"
run 498_gpu_together_runtime "a Radeon's display while brixOS runs as one driver, built for the host, against the user's whole card as a table: after a mode change the switch's record is the new mode's and the same monitor is followed to the other output with the timing that runs; after a move a change is planned for the new output, and the modes, what runs and what the EDID says of HDMI are the new monitor's; the same monitor back writes nothing; a mode set for a monitor that came in place of the first: its EDID is the switch's record, it is the same monitor when it comes back and is followed when its cable is moved; a change whose way back is lost ends the following; a mode pending while the monitor is moved taken back first, then the picture of the mode before brought over; the time to confirm over at the very tick that decides a move: taken back, the move not made with the picture of before; a second monitor, the monitor switched off and on or pulled with none elsewhere leave the pending mode; at every write of a mode change a tick looks at nothing and reads nothing and a move waits; at every write of a move, its way back's too, a request is busy; after every piece of an EDID's reading a mode change lets the reading end before its first write, and so does the card's display taken for the engines' stages the system asks for (a tick looks at nothing and a request is busy until it is given back); a line that changes at every moment of a change taken after it; everything else held for the writing alone, no read-out before a move when nothing wrote the card; a late confirmation finds the mode before; a remembered mode that failed is forgotten; the remembered file keeps its newest lines; a new picture never where the one before lay"
run 510_gpu_dp_switch_runtime "the picture brought to and from a Radeon's DisplayPort output, built for the host, against the user's whole card as a table with a DisplayPort monitor behind an AUX channel: at boot from HDMI to DisplayPort (the monitor asked over its AUX channel, its EDID through the channel's I2C bridge, the display clock raised, the DTO the clock, the link trained, the stream on), from DisplayPort to HDMI (the stream, link and transmitter off, the PLL the clock) and from one DisplayPort output to the other, each in the display core's order of tables; every table run of the three moves refused in turn, a link that does not train and a DTO that does not take its clock, the firmware's picture back each time; while brixOS runs the cable from HDMI to DisplayPort, back, and from one DisplayPort output to the other, each move writing its two ends, the controller and the clocks alone, the picture's memory as it was; a move refused once and made at the next try, both ways; the hot plug line: a short pulse with the link holding (the latch acknowledged), one with it lost (trained again at its rate and lanes), the lanes looked at every 2 s (nothing said while they hold), a long pulse (out and in: the link trained again, nothing moved); a mode changed on the DisplayPort output (the link kept, the DTO at the new clock), taken back, confirmed, not confirmed; a link that does not train again tried once and left until the monitor pulses its line; another monitor of the picture's size on the DisplayPort output: the timing kept, no plan of a TMDS output's; the monitor's own timing beyond the link: another of its size; a monitor no link is trained to and one whose AUX channel does not answer: not driven"
run 511_gpu_review_items_runtime "the display side's four review items, built for the host: the HDMI way back tells the display clock and 10 kHz (11804, not the 11803 that the user's ROM, which takes the fastest clock at or below, turns into 116129 kHz), the clock the display clock's table set judged by its divider read back (320000 kHz for 326350 the fastest at or below it; a divider that did not move refused, the state of before back), a confirmation after the time to confirm answers not_found, a remembered mode said forgotten only when the file's write ended"
run 513_gpu_dp_fallback_runtime "a DisplayPort training that fails falling back as Linux decides, built for the host, against the user's whole card as a table with a DisplayPort monitor behind an AUX channel: decide_fallback_link_setting's rule for each kind of failure, its ceiling lowered as it lowers it; a fallback that carries the timing (the link from then on, the early blanking, M and the lanes written for it after the training, write for write); one that trains and carries nothing of the timing (the link that remains, kept, the plan made again for it with another timing of the monitor's size); a training that fails at every step (each try a line, the tries and the time bounded, the firmware's picture back); after a long pulse the link set from the new monitor's registers, a monitor of another size said as for HDMI, one whose link carries nothing left to the monitor; the rule's longest way within the search's bound; a link set anew that falls back"
run 514_gpu_dp_adapter_runtime "the clock source after the clock's table, a passive adapter on a DisplayPort connector, the short pulse's bytes and a move between DisplayPort outputs, built for the host, against the user's whole card as a table: a table that leaves the controller on the PLL or on the DTO switched as dce_crtc_switch_to_clk_src does, there and on the way back, said, nothing written when the table switched it; a passive adapter to HDMI on a DisplayPort connector the firmware did not start, at boot and while brixOS runs (found over its DDC line as drm_dp_dual_mode_detect finds it, its EDID there, TMDS through the DIG with the connector's kind in the transmitter's blocks, within the adapter's clock), a type 1 adapter of 165 MHz, one to DVI without registers, a type 2 one to DVI (no HDMI through it), an active converter (said, not driven); a short pulse read at 2002h for a DisplayPort 1.4 monitor and at 200h below; a move from DisplayPort to DisplayPort while brixOS runs (the controller reset, the early blanking after the training and before the stream); an adapter that answers at its second read, one whose HDMI ID has no end mark, a clock register of FFh, the firmware's own picture through an adapter (its mode within the adapter's clock), a mode taken back on an adapter's output, the adapter there pulled and put back, a DisplayPort monitor that answers late, a 1.4 monitor's lanes 2 and 3 lost and its channel silent, a move from DisplayPort to a type 1 adapter"
run 423_h265_stream_runtime "H.265 parameter sets into the Vulkan video structures, every picture of a 64x64 stream with B frames and a CRA picture, the reference picture sets' current lists as slots, the output order, a random access from the CRA picture, a cut SPS refused"
run 424_h265_cpu_decode_runtime "a 64x64 H.265 Main 10 stream (weighted B frames, AMP, transform skip, SAO, wavefronts) decoded on the CPU by std.h265.decode: every picture in output order with the planes' CRC-32 the reference decoding's, 8-bit planes rounded; the same on a pool of three threads"
run 675_h265_sps_range_runtime "H.265 SPSs with conformance windows, latency, scaling lists and reference picture sets near 2^31 refused or kept in range; those in range read right"
run 677_h265_slice_header_range_runtime "std.h265.decode's slice QP delta, chroma QP and deblocking offsets and prediction weights near 2^31 refused without a trap; weights at the ends of their range derived as the standard does"
run 936_video_header_limits_runtime "H.264 and H.265 parameter sets, slice headers, coefficients and vectors past their ranges, 2^31 and 2^32 - 2 among them, refused; the last values that are allowed taken"
run 937_h264_samples_runtime "std.h264.samples by its SSE2 texts and by its loops in Mlx, sample for sample: copies, means, luma at the sixteen quarter positions and chroma at the sixty-four eighths of every block width, weighted prediction, the 4x4 transform, the deblocking of edges along rows and down columns with every alpha, beta and tC0"
run 937_video_shared_workers_runtime "two H.264 videos (Main and High profile) and an H.265 one that share three pictures at once on std.task's pool, a picture of each in turn: each bit-exact, no more pictures waiting and frames held than playing needs, half the motion data of before, all given back, nothing taken from the value arena; streams without their first and other pictures come to their end; pictures that are no reference left without their loop filter change no other; a picture converted to BGRA whole and divided by 2 to 8 alike by SSE2 and by the loops in Mlx, whole as gvideo.convertI420; an MP4 track moved on to a later key picture, never back"
run 425_vp9_header_runtime "a 48x32 VP9 stream's uncompressed headers (profile, depth, subsampling, size, frame types, references and their slots, refresh flags, the compressed header's place), a superframe's index split, a broken frame marker refused"
run 417_aac_decode_runtime "AAC-LC decoded from an MP4 and an ADTS stream, each within 15 dB of the WAV it was encoded from; damaged blocks refused; reset"
run 670_aac_fill_element_runtime "an AAC fill element of 14 bytes (count 15, esc_count 0) skipped without a trap"
run 676_aac_mid_side_groups_runtime "AAC M/S flags of a short-window channel pair kept per group where the stereo decoding reads them"
run 935_aac_cut_sections_runtime "AAC blocks cut at every length of their section data refused, none read for ever"
run 416_mp4_demux_runtime "MP4 files read: a plain file's sample tables (chunks, composition offsets, sync samples, an edit list, seeking), fragments (trex defaults, tfdt, trun flags, one without tfdt), avcC parameter sets and Annex B, AudioSpecificConfig, a fragment cut short, damage"
run 512_zero_data_runtime "a linked program's globals that start zero (undefined, zeros, structs and arrays of them, null, false, 0.0, vectors aligned to 16, a 4 MiB array) in its .bss, in memory only: the file smaller than they are, p_memsz past p_filesz over them, a .bss of no bits, every byte zero at the start, the globals with a value beside them in .data and kept"
# Inline assembly (its errors, and 907 with its shared object and plugins:
# tests/run_inline_assembly.sh).
run 900_asm_operands_runtime "@asm's operands: every class, width and place, operands that change places, one result and a struct of them, constants"
run 901_asm_saved_registers_runtime "values alive around an @asm that uses each register in turn, by every class and by clobber, in functions with more values than registers"
run 902_asm_encoder_state_runtime "what the back end holds of rax, an xmm register, the flags and a stack slot is not believed after an @asm"
run 903_asm_barrier_runtime "an @asm sees what was stored before it, what is loaded after it is loaded anew; two equal ones run twice, one whose result nobody reads runs"
run 904_asm_escape_runtime "a local whose address an @asm keeps outlives its function, one it only reads or writes through stays in the frame"
run 905_asm_copies_runtime "an @asm with labels in inline functions, generic instances, a defer on two ways out and a loop"
run 906_asm_symbols_runtime "@asm's symbol: constants, variables, addends, an instruction with bytes behind the address, functions called"
run 908_asm_arena_runtime "an @asm that takes r14 and r15: the value arena and the thread-local variables afterwards, on four threads"
run 909_asm_arena_signal_runtime "signals in the middle of an @asm that has taken r14 and r15: the handlers have the thread's arena and variables"
run 910_asm_crash_line_runtime "a crash inside an @asm: std.crash names the function, the line of the text and the callers"
run 911_asm_align_runtime "@asm's .balign to 16, 32 and 64, and the alignment of the constants symbol names"
run 912_asm_encodings_runtime "@asm's assembler: two instructions of every form with the bytes GNU as makes of them, texts of several parts, their references and lines"
run 913_asm_both_assemblers_runtime "@asm's assembler and mlx-cc's make the same bytes of what both know"
run 914_asm_refusals_runtime "what @asm's assembler refuses, each with its message, its help and its place"
run 915_asm_effects_runtime "what @asm's assembler reads out of a text: registers written, stack, addresses kept, and what is wrong with it"
run 916_asm_threads_runtime "four threads assemble the same texts at once and get the same answers"
run 917_asm_upper_halves_runtime "a vzeroupper after an @asm that leaves ymm's upper halves in use, none after any other"
run 918_asm_narrow_results_runtime "@asm's results of 8, 16 and 32 bits with dirt above them, and every condition of a flag"
run 919_asm_frames_runtime "@asm in frames of every kind: rsp a multiple of 16 in a thread, a handler, a recursion; twelve operands in a large frame"
run 920_asm_macros_runtime "@asm's macros: .macro, .rept, .irp, .set and .if make what they stand for, written out"
run 921_asm_page_runtime "the examples of docs/reference/assembly.md and of the specification, run"
run 922_asm_vector_results_runtime "results of an @asm in several vector registers at once"
run 923_asm_numbers_runtime "the numbers of an @asm's text, from -2^63 to 2^64 - 1: constants of u64, comparisons, quotients"
run 924_asm_instances_runtime "the instances of a generic function with an @asm, and what a text may lean on around it"
# The conformance suite is fetched and built outside this runner (its
# sources are not in the repository): without its results the two are
# skipped, as tests/run_vulkan.sh skips what needs lavapipe.
if [[ -f mlx-out/cts/results/framework.txt ]]; then
    run 521_cts_framework_runtime "the Vulkan conformance suite's framework built by our toolchain from the sources at vulkan-cts-1.3.10.0 (delibs and qphelper by mlx-cc, linked by mlx-ld on mlxlibc and mlxlibcpp, no other compiler's object in it) and its 33 self-tests run, each ok: debase, depool, dethread, deutil, decpp, a test log written and read back"
else
    echo "skip 521_cts_framework_runtime (no mlx-out/cts/results/framework.txt: tools/fetch_cts.sh, then tools/check_cts.sh --framework)"
fi
if [[ -f mlx-out/cts/results/check-cases.qpa ]]; then
    run 522_cts_cases_runtime "the conformance suite's cases of projects/cts/check-cases.txt (info, device_init, object_management.single, memory.allocation.basic, api.buffer, synchronization.basic: what the driver's stage has) passed by our driver over the host card, each once with Pass in the suite's result file, its result ended, no other case beside them, every run the port's tag against our driver; the reading held against made-up result files (a crash before a pass, a run cut off, another library, another release) and tools/run_cts.sh against a stand-in suite (a crash, a case not run, not supported for want of the port, a command the port could not give)"
else
    echo "skip 522_cts_cases_runtime (no mlx-out/cts/results/check-cases.qpa: tools/fetch_cts.sh, then tools/check_cts.sh)"
fi

# The same program static (object/elf64.mlx's image).
status=0
if "$compiler" --quiet tests/support/zero_data_static.mlx -o "$work/zero_data_static"; then
    "$work/zero_data_static" || status=$?
    if [[ $status -eq 13 ]]; then
        echo "ok   zero_data_static: a static program's globals that start zero in its .bss, in memory only"
    else
        echo "FAIL zero_data_static: check $status failed"
        failures=$((failures + 1))
    fi
else
    echo "FAIL zero_data_static did not compile"
    failures=$((failures + 1))
fi

# The headers of what test 512 cannot run here (tests/support/
# zero_data_headers.mlx, exits 13): the same programs for brixOS, a
# versioned plugin whose export var starts zero (its data symbols in
# .data and .bss, the version sections named after .bss), and a
# freestanding program, which keeps every global in its file.
headers() {
    local label=$1 least=$2 words=$3
    shift 3
    local status=0
    if ! "$compiler" --quiet "$@" -o "$work/zero_data_$label"; then
        echo "FAIL zero_data_headers_$label did not compile"
        failures=$((failures + 1))
        return
    fi
    "$work/zero_data_headers" "$work/zero_data_$label" "$least" || status=$?
    if [[ $status -eq 13 ]]; then
        echo "ok   zero_data_headers_$label: $words"
    else
        echo "FAIL zero_data_headers_$label: check $status failed"
        failures=$((failures + 1))
    fi
}
if "$compiler" --quiet tests/support/zero_data_headers.mlx -o "$work/zero_data_headers"; then
    headers brixos_static 4194304 "a static brixOS program's globals that start zero in its .bss" --target=x86_64-brixos tests/support/zero_data_static.mlx
    headers brixos_linked 4194304 "a linked brixOS program's globals that start zero in its .bss" --target=x86_64-brixos tests/512_zero_data_runtime.mlx
    headers plugin 8 "a versioned plugin's export var that starts zero a data symbol in its .bss, its sections named" --plugin --soname=libzero.so.1 --symbol-version=ZERO_1 tests/support/plugin_library.mlx
    headers freestanding none "a freestanding program keeps every global in its file: no .bss" --target=x86_64-freestanding tests/support/zero_data_freestanding.mlx
else
    echo "FAIL zero_data_headers did not compile"
    failures=$((failures + 1))
fi

# std.library (tests/540_native_library_runtime.mlx): the shared object
# tests/support/native_library.mlx (--shared --no-libc) and a copy, and
# what the loader must refuse: the same built without --no-libc (it needs
# libc.so.6), one importing getpid, one cut short, one whose code segment
# is patched to writable and executable, one with its DT_DEBUG tag
# patched to 77777; refused for the C library first: the one needing
# libc.so.6 with its code segment moved off its page, one given the
# interpreter /lib64/ld-linux-x86-64.so.2, one importing strdup, and the
# system's C libraries where they are installed; one importing a name of
# no C library (from another object); one whose relocation is aimed at
# its own symbols, one at its hash table (their segment made writable);
# and two that load but whose entry is not found: its value moved past
# the object, its section made SHN_ABS. The test is a static program (no
# interpreter, no dynamic section). Before it is believed, it must fail
# when handed the object that needs the C library as the good one (its
# negative control).
native_library() {
    local dir=$work/native_library status=0
    mkdir -p "$dir"
    if ! "$compiler" --quiet --shared --no-libc tests/support/native_library.mlx -o "$dir/good.so" \
        || ! "$compiler" --quiet --shared tests/support/native_library.mlx -o "$dir/needs-c.so" \
        || ! "$compiler" --quiet tests/540_native_library_runtime.mlx -o "$dir/test"; then
        echo "FAIL 540_native_library_runtime: the test or its objects did not compile"
        failures=$((failures + 1))
        return
    fi
    cp "$dir/good.so" "$dir/copy.so"
    printf '%s\n' 'extern("c") fn getpid() -> i32' 'export fn mlx_native_library_entry(index: usize) -> usize { return @intCast(usize, getpid()) }' > "$dir/imports.mlx"
    "$compiler" --quiet --shared --no-libc "$dir/imports.mlx" -o "$dir/imports.so"
    printf '%s\n' 'extern("c") fn strdup(text: [*]const u8) -> usize' 'export fn mlx_native_library_entry(index: usize) -> usize { return strdup("x".pointer) + index }' > "$dir/strdup.mlx"
    "$compiler" --quiet --shared --no-libc "$dir/strdup.mlx" -o "$dir/strdup.so"
    printf '%s\n' 'extern fn mlx_native_elsewhere() -> usize' 'export fn mlx_native_library_entry(index: usize) -> usize { return mlx_native_elsewhere() + index }' > "$dir/elsewhere.mlx"
    "$compiler" --quiet --shared --no-libc "$dir/elsewhere.mlx" -o "$dir/elsewhere.so"
    head -c 6000 "$dir/good.so" > "$dir/truncated.so"
    python3 - "$dir/good.so" "$dir/wx.so" "$dir/unknown.so" "$dir/needs-c.so" "$dir" <<'PY'
import struct, sys
data = bytes(open(sys.argv[1], 'rb').read())
def program_headers(data):
    phoff, = struct.unpack_from('<Q', data, 32)
    count, = struct.unpack_from('<H', data, 56)
    return [phoff + i * 56 for i in range(count)]
headers = program_headers(data)
# The code segment (PT_LOAD, R+X) said to be R+W+X.
wx = bytearray(data)
code = [h for h in headers if struct.unpack_from('<II', data, h) == (1, 5)]
assert len(code) == 1, code
struct.pack_into('<I', wx, code[0] + 4, 7)
open(sys.argv[2], 'wb').write(wx)
# DT_DEBUG (21) made a tag nobody knows.
unknown = bytearray(data)
dynamic = [h for h in headers if struct.unpack_from('<I', data, h)[0] == 2][0]
offset, = struct.unpack_from('<Q', data, dynamic + 8)
size, = struct.unpack_from('<Q', data, dynamic + 32)
tags = [offset + i * 16 for i in range(size // 16) if struct.unpack_from('<Q', data, offset + i * 16)[0] == 21]
assert len(tags) == 1, tags
struct.pack_into('<Q', unknown, tags[0], 77777)
open(sys.argv[3], 'wb').write(unknown)
out = sys.argv[5]
# The object needing libc.so.6 with its code segment moved off its page.
needs = bytes(open(sys.argv[4], 'rb').read())
layout = bytearray(needs)
code = [h for h in program_headers(needs) if struct.unpack_from('<II', needs, h) == (1, 5)]
assert len(code) == 1, code
for field in (8, 16, 24):
    value, = struct.unpack_from('<Q', needs, code[0] + field)
    struct.pack_into('<Q', layout, code[0] + field, value + 16)
open(out + '/c-layout.so', 'wb').write(layout)
# Its PT_NULL header made a PT_INTERP naming the C library's loader.
interp = bytearray(data)
empty = [h for h in headers if struct.unpack_from('<I', data, h)[0] == 0]
assert len(empty) >= 1, empty
path = b'/lib64/ld-linux-x86-64.so.2\0'
struct.pack_into('<IIQQQQQQ', interp, empty[0], 3, 4, len(data), 0, 0, len(path), len(path), 1)
interp += path
open(out + '/c-interp.so', 'wb').write(interp)
# Its dynamic tags (in the first segment, the file offset is the address).
tag = {}
for i in range(size // 16):
    key, value = struct.unpack_from('<QQ', data, offset + i * 16)
    tag.setdefault(key, value)
symtab, hash_table, rela = tag[6], tag[4], tag[7]
first = [h for h in headers if struct.unpack_from('<I', data, h)[0] == 1][0]
assert struct.unpack_from('<QQ', data, first + 8) == (0, 0)
assert struct.unpack_from('<I', data, rela + 8)[0] == 6, 'the first relocation is a GLOB_DAT'
entry = 24  # symbol 1, mlx_native_library_entry
# The first segment made writable, the relocation aimed into its tables.
for name, target in (('symbol-reloc', symtab + entry + 8), ('hash-reloc', hash_table + 4)):
    aimed = bytearray(data)
    struct.pack_into('<I', aimed, first + 4, 6)
    struct.pack_into('<Q', aimed, rela, target)
    open(out + '/' + name + '.so', 'wb').write(aimed)
# The entry's value past the object; its section SHN_ABS.
far = bytearray(data)
struct.pack_into('<Q', far, symtab + entry + 8, 0x10000000)
open(out + '/far.so', 'wb').write(far)
absolute = bytearray(data)
struct.pack_into('<H', absolute, symtab + entry + 6, 0xfff1)
open(out + '/absolute.so', 'wb').write(absolute)
PY
    readelf -lW "$dir/test" > "$dir/headers"
    if grep -Eq 'INTERP|DYNAMIC' "$dir/headers"; then
        echo "FAIL 540_native_library_runtime: the test is not a static program"
        failures=$((failures + 1))
        return
    fi
    local rest=("$dir/copy.so" "$dir/needs-c.so" "$dir/imports.so" "$dir/truncated.so" "$dir/wx.so" "$dir/unknown.so"
        "$dir/c-layout.so" "$dir/c-interp.so" "$dir/strdup.so" "$dir/elsewhere.so" "$dir/symbol-reloc.so" "$dir/hash-reloc.so"
        "$dir/far.so" "$dir/absolute.so")
    local system_c=0 object
    for object in /lib64/ld-linux-x86-64.so.2 /lib/x86_64-linux-gnu/libc.so.6 /lib/x86_64-linux-gnu/libm.so.6 \
        /lib/x86_64-linux-gnu/libz.so.1 /usr/lib/x86_64-linux-gnu/libstdc++.so.6 /usr/lib/x86_64-linux-gnu/libvulkan.so.1; do
        if [[ -f $object ]]; then rest+=("$object"); system_c=$((system_c + 1)); fi
    done
    "$dir/test" "$dir/needs-c.so" "${rest[@]}" > "$dir/control.log" 2>&1 || status=$?
    if [[ $status -ne 2 ]]; then
        echo "FAIL 540_native_library_runtime: handed the object that needs the C library as the good one, it exited $status, not 2"
        failures=$((failures + 1))
        return
    fi
    status=0
    "$dir/test" "$dir/good.so" "${rest[@]}" || status=$?
    if [[ $status -eq 13 ]]; then
        echo "ok   540_native_library_runtime: three independent copies of an Mlx shared object loaded by the program, static itself (its export var through the GOT, its own counters, a string of it, no page writable and executable); refused with their reasons: an object needing libc.so.6, one importing getpid, one cut short, a writable and executable segment, an unknown tag, a missing file; the C library named first (off-page layout, ld-linux interpreter, strdup, $system_c system C libraries), an import from another object, relocations into its own symbols and hash table; a symbol past the object and an absolute one not found (and the test fails when the good object needs the C library)"
    else
        echo "FAIL 540_native_library_runtime: check $status failed"
        failures=$((failures + 1))
    fi
}
native_library

# A packed struct wider than a word is refused with the message that says
# so (tests/support/packed_too_wide).
too_wide=$("$compiler" --quiet tests/support/packed_too_wide/main.mlx -o "$work/too_wide" 2>&1 || true)
if grep -q 'MLX-E4001: a packed struct holds at most 64 bits' <<< "$too_wide"; then
    echo "ok   packed_too_wide: a packed struct of 80 bits refused"
else
    echo "FAIL packed_too_wide: expected the 64-bit message, got:"
    echo "$too_wide" | to_end head -3
    failures=$((failures + 1))
fi

if [[ $failures -ne 0 ]]; then
    echo "$failures standard module checks failed"
    exit 1
fi
echo "all standard module checks passed"
