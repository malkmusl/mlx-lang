# Mlx

Mlx is a minimalist manual-memory systems programming language with a self-hosting toolchain target. The bootstrap compiler (`mlx0`) is written in Zig; the canonical compiler is written in Mlx and must compile itself. Mlx emits native machine code directly and does not require LLVM, GCC, a C compiler, libc, an external assembler, or an external linker for its reference path.

![brixOS with the text editor over the terminal](projects/brix/screenshots/windows.png)

[`docs/PICTURES.md`](docs/PICTURES.md) shows every program and tool of the
repository as it looks when it runs.

## Repository purpose

This repository is the normative Mlx 1.0 specification suite and implementation workspace. An implementation agent implements the specification; it does not invent language semantics.

## Bootstrap chain

```text
Zig on Linux
   -> mlx0
   -> Stage-1 compiler std foundation
   -> mlx1 (canonical compiler written in Mlx)
      +-> mlx2 (self-compiled compiler)
      +-> Stage-1 extensions: std.xml + std.json + broader std.posix/std.os
          +-> Stage-1 protocol extensions such as std.wayland
   -> full std + tools + brixOS
```

Zig is Stage-0 only. The canonical compiler, standard library, normal Mlx programs and brixOS must not depend on Zig.

## Building

```sh
./mlx build                 # everything (only what is not current)
./mlx build desktop         # one group; ./mlx build --list names them
./mlx FILE.mlx -o OUT       # compile one program
```

`./mlx` makes this checkout's compiler (`mlx-out/bin/compiler/mlx4`) when
it is missing or its sources changed, then runs it. `mlx build` runs
[`build.mlx`](build.mlx), the project's manifest and build graph (in place
of `build.zig` and `build.zig.zon`), with `std.build`: a step is built
again only when a module it read, its options or the compiler changed, and
the jobs run side by side; a step built before from the same inputs, in
any checkout of the repository, is taken from the result cache
(`~/.cache/mlx/build`, `MLX_BUILD_CACHE`). Programs go to `mlx-out/bin`,
libraries to `mlx-out/lib`; see [`docs/reference/build-system.md`](docs/reference/build-system.md).

## Installing the Linux applications

```sh
./install_mlx                         # install everything, or update an existing install
./install_mlx --compiler ./mlx4       # use a supplied Mlx compiler
./install_mlx --without-voyager       # leave the browser unchanged; skip building WebKit
./install_mlx --destdir /tmp/mlx-root # stage the installation without changing the system
```

Run as your normal user; system installation requests sudo. The installer
combines the desktop, tools, audio/capture client libraries, Voyager,
network, login and splash installers. Pulsar, Comet, Nebula and Lander (the
graphical installer, `projects/desktop/installer`, exercised by
`tests/560_lander_installer_runtime.mlx` and `tools/check_installer.sh`) include
launcher entries and icons. Voyager is built incrementally before installation,
not silently skipped or copied from an unchecked old build; its first WebKit
build can take a long time. A build/install failure stops the installer.

Existing configuration is preserved. Aurora login is activated by default:
sentinel starts the Aurora greeter at the next boot, without ending your current
session. `--no-enable-login` keeps the current display-manager selection instead.
Replacing the network service or Plymouth requires `--enable-network` or
`--enable-splash`, respectively. Nothing restarts running
services, replaces distribution packages or rebuilds the initramfs; the component
installers print the necessary next commands. Their existing `--disable`
options undo those explicit service selections.

After the next login, `install_mlx` on PATH runs the installer from this
checkout again; keep the checkout in place. Update its sources yourself first
if desired: the installer never runs `git pull`. The installed command remembers
the chosen prefix and compiler. `--destdir` stages system files
only, including an update command that requires the checkout at the same path
on the target machine. The individual installers remain available;
`./install_compositor.sh --check` and `--log` still diagnose the desktop session.

## Core rules

- no hidden heap allocation, GC or implicit reference counting
- no exceptions, inheritance, operator overloading, copy/move constructors or implicit destructors
- explicit allocators and explicit cleanup
- `@nocopy(T)` makes a type non-copyable; aggregate syntax is `@nocopy(struct) { ... }`, `@nocopy(enum(u8)) { ... }`, etc.
- `@move(value)` explicitly transfers a tracked value and invalidates its source
- structured compile diagnostics with stable `MLX-E####` / `MLX-W####` codes and JSON output
- deterministic newline statement termination
- mandatory enum backing types
- untagged unions have no hidden tag; tagged unions use enum discriminators
- comptime-first generics/reflection and native multiple returns
- explicit `unsafe {}` boundary for raw safety-bypassing operations
- arbitrary-width `uN`/`iN` integers (1..4096 bits) and a complete composable arithmetic/bitwise/shift operator algebra
- direct x86_64 machine-code generation
- XML/JSON are normal stdlib modules, not compiler schema features
- Wayland client+server are provided by `std.wayland`; canonical XML is consumed during stdlib bootstrap, never required in ordinary project builds
- Vulkan is provided by `std.vulkan` (materialized from `vk.xml` the same way), with a driver loader that needs no C loader, and `std.spirv` writes and validates shaders (see [`docs/VULKAN.md`](docs/VULKAN.md))
- C libraries are called with `extern("c")` functions, and `export fn` makes Mlx functions callable from C

Read `AGENT_IMPLEMENTATION.md` and `SPEC_INDEX.md` before implementation.

## Repository layout

- `compiler/`: the self-hosted compiler (`compiler/selfhost/`) and the
  Zig bootstrap.
- `std/`: the standard library (`std/bootstrap/` the core, `std/src/` the
  extensions: Wayland, Vulkan and `std.gpu`, SPIR-V, fonts, UI, ...).
- `projects/`: programs written in Mlx: the desktop (a Wayland
  compositor and its clients), MLX Observatory, Voyager (the browser,
  on this repository's port of WebKit:
  [`projects/voyager`](projects/voyager/README.md)), coreutils, mlxlibc
  (the C library, `compiler/libc`), impulse (PID 1, `projects/init`),
  flux (the shell, `projects/shell`) and mlx-console (the terminal on
  the framebuffer, `projects/console`).
- `examples/`: small programs that show one thing each.
- `tools/`: check scripts and developer tools (codemap, mlx-lsp,
  mlx-profile, the Wayland test host).
- `tests/`: the compiler's and the standard library's tests.

## Documentation

- [`docs/README.md`](docs/README.md) — documentation index: a test-driven
  language guide, implementation-grounded subsystem references (ABI,
  formats, build system, stdlib, Wayland, memory/concurrency), and an
  architecture tour of the self-hosted compiler (`compiler/selfhost/`)
- [`spec/`](spec/) — the normative Mlx 1.0 specification (see `SPEC_INDEX.md`)
