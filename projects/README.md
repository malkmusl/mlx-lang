# Projects

Programs written in Mlx that are used as programs, not as examples.
Each builds with the Mlx compiler alone (`mlx-out/bin/compiler/mlx4
projects/.../main.mlx -o ...`) and is checked by a script under `tools/`.

[`docs/PICTURES.md`](../docs/PICTURES.md) shows them in pictures.

- [`desktop/`](desktop/): the Mlx desktop, a Wayland session.
  - [`compositor/`](desktop/compositor/README.md): the Wayland compositor
    (nested or on DRM/KMS, CPU or Vulkan composition, hot-reloadable
    shell and renderer); `tools/check_wayland_compositor.sh`,
    `tools/check_compositor_drm.sh`, `tools/check_compositor_device.sh`,
    `tools/check_compositor_commit.sh`, `tools/check_compositor_modules.sh`,
    `tools/check_wayland_protocols.sh`.
  - `dock/`, `launcher/`, `topbar/`, `settings/`, `files/`: the desktop's
    clients (the dock, the application launcher, the top bar, the
    settings and the file manager); `tools/check_desktop_clients.sh`,
    `tools/check_apps_page.sh` (Control's Apps page against a slow bus).
    The compositor's README describes them.
  - [`terminal/`](desktop/terminal/README.md): the terminal emulator, a
    window around `std.terminal` and `std.ui.terminal`;
    `tools/check_terminal.sh`.
  - [`splash/`](desktop/splash/README.md): ignition, the boot splash
    in place of Plymouth (the MLX letters with orbiting rings and the
    Observatory's code graph, on KMS or the framebuffer, Plymouth's
    protocol for systemd) and ignitionctl; `tools/install_splash.sh`;
    `tools/check_splash.sh`.
  - `shared/`: what the desktop's clients share: the drawing canvas (CPU
    and GPU), the layer-shell and window surface (`panel.mlx`), keyboard
    text, desktop entries and icons, places and the trash, thumbnails,
    the dock's pins, hotkeys and the clock's text.
- [`android/files/`](android/files/README.md): the file manager on
  Android (the same responsive UI); `tools/emulate_android_files.py`.
- [`filemanager-shared/`](filemanager-shared/README.md): the file
  manager's responsive layout and chrome, shared by `desktop/files` and
  `android/files`.
- [`nebula/`](nebula/README.md): Nebula, the painting program (layers,
  brushes, selections, filters, transforms, its own file dialog; one
  executable for Linux and for brixOS); `projects/nebula/test.sh`,
  `tools/check_nebula.sh`.
- [`observatory/`](observatory/README.md): MLX Observatory, an IDE around
  a 3D map of the code (`tools/codemap` is its index, shared with
  `tools/mlx-lsp`); `tools/check_observatory.sh`.
- [`coreutils/`](coreutils/README.md): Linux userland programs;
  `projects/coreutils/build.sh` and `test.sh`.
- [`libc/`](libc/README.md): mlxlibc, the C library, libm and dynamic
  loader in Mlx for legacy programs; `tools/check_mlxlibc.sh`.
- [`libcpp/`](libcpp/README.md): mlxlibcpp, the C++ standard library for
  mlx-cc (`std::string`, `<iostream>`, `<vector>`, `<algorithm>`, new and
  delete, the `c*` headers); `tools/check_cpp.sh`.
- [`cc/`](cc/README.md): mlx-cc, the C compiler in Mlx (C89 to C23 and
  the GNU variants, preprocessor, parser, x86_64 code and ELF written
  itself, its own headers); `tools/check_cc.sh`, and
  `tools/check_cc_projects.sh` for zlib, Lua and SQLite.
- [`init/`](init/README.md): impulse, PID 1 of MLX/Linux (mounts,
  services, supervision, the control socket, shutdown) and impulsectl;
  `tools/check_init.sh`.
- [`shell/`](shell/README.md): flux, the POSIX shell of MLX/Linux with
  a line editor (scripts as dash runs them, the shell of vector and
  mlx-console); `tools/check_shell.sh`.
- [`console/`](console/README.md): mlx-console, the terminal on the Linux
  console without a compositor (framebuffer, evdev keyboards through the
  xkb keymap, the shell on a pty); `tools/check_console.sh`.
- [`network/`](network/README.md): nexus, the network daemon in place
  of NetworkManager (links through route netlink, DHCPv4, static
  settings, routes by metric, resolv.conf, Wi-Fi through nl80211 with its
  own WPA2 supplicant, MLXIPC's system bus) and mlx-net; the top bar's network
  list and control' Network page ask it; `tools/install_network.sh`;
  `tools/check_network.sh`, `tools/check_wifi.sh`.

What the projects share beyond one project lives in `std` (`std.gpu`,
`std.crash`, `std.timezone`, `std.ui`, `std.png`, `std.truetype`, ...).
`codemap` keeps `std` and the compiler from importing anything under
`projects/`.
