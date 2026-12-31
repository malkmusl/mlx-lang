# The programs in pictures

What the repository builds, as it looks when it runs: brixOS with its
desktop and apps, then the tools of the command line. Everything shown is
written in Mlx, but for WebKit's engine inside Voyager. Each program's own
README says how it works; this page is the overview.

The pictures of brixOS are screen dumps of
`mlx-out/bin/brix/brixos.iso` in QEMU (four processors, no graphics card,
so the desktop draws on the processor), taken on 2026-12-31. A window's
title says how often it and the desktop are drawn at that moment: a desktop
at rest draws nothing, hence the "0 fps".

## Starting brixOS

| | |
|---|---|
| ![The login: aurora's card over the blurred wallpaper](../projects/brix/screenshots/greeter.png) | ![The desktop after the login: the top bar and the dock](../projects/brix/screenshots/desktop.png) |
| **Aurora**, the login ([README](../projects/desktop/greeter/README.md)) | **Kepler**, the compositor, with **Horizon**, the top bar, and **Orbit**, the dock ([README](../projects/desktop/compositor/README.md)) |
| ![The launcher with the nine apps and their icons](../projects/brix/screenshots/launcher.png) | ![The control centre under the top bar: network, night light, dark mode, volume](../projects/brix/screenshots/control-centre.png) |
| **Launch**, the launcher: Super or the dock's first button; typing searches | The top bar's control centre |
| ![Two windows, the text editor over the terminal](../projects/brix/screenshots/windows.png) | ![The locked screen](../projects/brix/screenshots/lock.png) |
| Windows side by side | **Umbra**, the lock screen: Super+L ([README](../projects/desktop/lock/README.md)) |

The boot itself, with **Ignition**'s splash, is a moving picture in
[brixOS's README](../projects/brix/README.md#the-init-and-the-boot-screen).

## The apps

| | |
|---|---|
| ![The terminal with a few commands in it](../projects/brix/screenshots/vector.png) | ![The file manager in a folder of pictures](../projects/brix/screenshots/polaris.png) |
| **Vector**, the terminal ([README](../projects/desktop/terminal/README.md)), with **flux**, the shell ([README](../projects/shell/README.md)) | **Polaris**, the file manager |
| ![The text editor with an Mlx program in it](../projects/brix/screenshots/comet.png) | ![The settings, their General page](../projects/brix/screenshots/control.png) |
| **Comet**, the text editor | **Control**, the settings ([README](../projects/desktop/settings/README.md)) |
| ![The task manager: processors, memory, the processes](../projects/brix/screenshots/pulsar.png) | ![The painting program with four strokes on its canvas](../projects/brix/screenshots/nebula.png) |
| **Pulsar**, the task manager | **Nebula**, the painting program ([README](../projects/nebula/README.md)) |
| ![The browser on its own start page](../projects/brix/screenshots/voyager.png) | ![The installer on its first page, on a machine without a disk](../projects/brix/screenshots/lander.png) |
| **Voyager**, the web browser: WebKit's engine on Mlx's own libraries ([README](../projects/voyager/README.md)) | **Lander**, which installs brixOS onto a disk ([README](../projects/desktop/installer/README.md)); this machine has none |

**Observatory**, the IDE around a map of the code, wants a repository to
look at; here it has this one, on Linux
([README](../projects/observatory/README.md), with a picture of each part):

![Observatory: the whole repository as a galaxy](../projects/observatory/screenshots/galaxy.png)

And Voyager with tabs and pages, light and dark, on Linux:

| | |
|---|---|
| ![Voyager with four tabs, light](../projects/voyager/screenshots/tabs-light.png) | ![The same, dark](../projects/voyager/screenshots/tabs-dark.png) |

Three programs of the desktop show themselves only when something happens
(on Linux here; brixOS's image does not carry the first two yet):

| | |
|---|---|
| ![Two notifications at the top right](pictures/tool-notification.png) | ![The question whether an app may use the microphone](pictures/tool-permission.png) |
| **Beacon**, the notifications | **Scope**, which asks before an app gets a permission ([README](../projects/desktop/permissions/README.md)) |

The third is **Resonance**, the sound server
([README](../projects/desktop/audio/README.md)): it has no window; its
volume is the slider in the control centre and Control's Sound page.

## The tools

On brixOS, in Vector:

| | |
|---|---|
| ![sha256sum, cut, seq, tr and tac in pipes](../projects/brix/screenshots/tools.png) | ![The first lines of sysinfo](../projects/brix/screenshots/sysinfo.png) |
| The coreutils ([README](../projects/coreutils/README.md)) | `sysinfo`: what the kernel counts |

On Linux, from this checkout (`./mlx build` makes them all):

| | |
|---|---|
| ![A type error with its place, then the corrected program](pictures/tool-compiler.png) | ![A C program compiled with mlx-cc](pictures/tool-cc.png) |
| `mlx4`, the Mlx compiler ([guide](guide/README.md)) | `mlx-cc`, the C and C++ compiler ([README](../compiler/cc/README.md)) |
| ![Who calls a function, what a file imports](pictures/tool-codemap.png) | ![The functions a profile found the time in](pictures/tool-profile.png) |
| `mlx-codemap`, questions to the code graph ([Observatory's README](../projects/observatory/README.md)) | `mlx-profile`, and `mlx-codemap hot` on what it recorded |
| ![The groups of the build](pictures/tool-build.png) | |
| `./mlx build` ([reference](reference/build-system.md)) | |

## Making them again

- `tools/tool_screenshots.sh`: the tools on Linux, notifications and
  permissions (`docs/pictures`).
- `tools/observatory_screenshots.sh`, `tools/voyager_screenshots.sh`,
  `projects/nebula/screenshots/make.sh`: those programs' own pictures.
- brixOS: `tools/brix-shots.sh` boots an image and writes the login and
  the desktop; the apps were then opened by hand from the launcher and the
  screen saved with `screendump` in QEMU's monitor.
