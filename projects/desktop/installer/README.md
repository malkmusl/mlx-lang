# Lander

`lander` (`org.mlx.lander`) is the graphical installer for the MLX desktop,
written in Mlx on `std.ui` (no GTK, Qt or libc) in the same glass sidebar,
translucent card and wallpaper-prism design language as `control`, `pulsar`
and `comet`.

![Lander on a machine without a disk](../../brix/screenshots/lander.png)

It supports both platforms in a single program:

- **MLX Linux** (default on Linux): locates the repository checkout
  containing `install_mlx`, lets you configure `--prefix`, optional
  `--destdir` staging, optional `--compiler`, Voyager, Aurora login, Nexus
  network and Ignition splash, runs `install_mlx` directly over a PTY with
  live ANSI-stripped progress and an inline masked sudo password prompt
  (wiped immediately after submission and on exit).
- **brixOS** (default on brixOS): lists disks and partitions under
  `/devices` alongside mounted volumes under `/volumes`, prevents
  overwriting the active root volume, partitioned whole disks or read-only
  mounts, asks for explicit confirmation before formatting an unmounted
  disk (`brixfs format`) or replacing an existing system, runs `install`,
  and offers a restart button (`org.mlx.Login`).

```sh
lander [--mode=linux|brixos] [--checkout DIR] [--root-dir DIR]
tools/check_installer.sh
```

- `look.mlx`: fonts, dark/light theme transitions, prism stripes, cards,
  progress bar, byte-size formatting and secret field masking/wiping.
- `model.mlx`: checkout/disk discovery, safety validation and command
  building.
- `runner.mlx`: non-blocking PTY runner with ANSI stripping, `[done/total]`
  build progress parsing and sudo prompt detection.
- `window.mlx`: host-independent three-step UI driven directly in
  `tests/560_lander_installer_runtime.mlx`.
- `main.mlx`: `std.ui.host` entry point, CLI flags, PTY descriptor watch,
  clipboard and restart integration.
