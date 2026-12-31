# MLX Audio on brixOS: sound over HDMI/DisplayPort and over USB

Design, 2026-12-23. Branch `brix-audio`, cut from `ccr-23823bb3-3hdewx` at
`a19526bbb`.

## Intent

MLX Audio (`resonance` the server, `std.audio` the client library,
`mlx-audio` the command line; `projects/desktop/audio`) plays on Linux
only, through the Linux kernel's ALSA devices. brixOS has no sound at
all: its kernel has no sound driver, its Radeon driver turns the audio
packets of an HDMI output off, its USB driver knows keyboards, mice and
hubs only, and `resonance` is not in the image.

The user wants sound in brixOS on two ways:

- **the graphics card**: the Radeon RX 580's HDMI and DisplayPort
  outputs, on the user's own machine (a Supermicro H11 board, which has
  no sound chip of its own);
- **USB**: the emulated USB sound card of QEMU (`-device usb-audio`),
  which is what the automatic checks play through.

Why: the desktop, Voyager's videos and every program on `std.audio` are
silent in brixOS today. Voyager is named by the user as the program that
must be heard there (2026-12-23: "Voyager Kompatibilität prüfen"). brixOS is its own system (CLAUDE.md, "Native
first"), so sound there is a native interface that `resonance` speaks
first, with ALSA remaining its Linux way.

## Goals

1. A native sound interface in brixOS (`spec/04-stdlib/os/brix.xml`,
   `std.os.brix`), one for every sound output whatever drives it.
2. A USB Audio driver in the kernel: isochronous transfers on xHCI, the
   USB Audio class 1.0 for playback.
3. An HD Audio driver in the kernel for the Radeon's audio function
   (PCI 1002:aaf0, an HD Audio controller with an HDMI/DisplayPort
   codec), and the display driver sending audio on HDMI and on
   DisplayPort.
4. `resonance` with a brixOS output as its primary path there, and
   `resonance` and `mlx-audio` in the brixOS image, started as the
   session's other services are.
5. Checks that run without a person: `mlx-audio play` in brixOS under
   QEMU, the sound QEMU wrote compared with what was played.
6. Voyager is heard: a video's sound, which its media engine plays
   through `std.audio`, comes out of the sound output in brixOS, picture
   and sound together, and nothing of Voyager's own checks on Linux gets
   worse.

Done is:

- `tools/check_brix_audio.sh` passes: brixOS under QEMU with
  `qemu-xhci`, `usb-audio` and `-audiodev wav`; `mlx-audio play` of a
  generated two-second 440 Hz stereo tone; the WAV file QEMU wrote holds
  that tone (its frequency, its length within a tenth of a second, no
  silent hole in it), and the output's underrun count is said.
- The same check passes with `-device intel-hda -device hda-output` in
  place of the USB card (the HD Audio controller's side, which the
  Radeon shares).
- Kernel tests built for the host, against the user's card as a table
  (the way `tests/490_gpu_mode_change_runtime.mlx` and its neighbours
  test the display), show the registers written for audio on an HDMI
  output and on a DisplayPort output, write for write, and that a mode
  change, a move of the cable and a monitor without sound leave them
  right.
- Voyager, on Linux: `tools/check_voyager.sh` passes whole, and a new
  part of it plays a page with a four-second video whose sound is a
  440 Hz tone through an isolated resonance that writes a file: the tone
  is in the file, the video ends at its four seconds.
- Voyager, in brixOS under QEMU (KVM, the image with Voyager.app, a USB
  sound card): the same page; the WAV file QEMU wrote holds the tone,
  the video ends at its four seconds, and its trace says the sound is a
  stream on MLX Audio.
- No program of ours that this work puts on brixOS (`resonance`,
  `mlx-audio`, the checks' tone program) makes a call of the kernel's
  Linux layer there (the kernel's log names each such call).
- The existing checks still pass: `tools/check_audio.sh` (Linux),
  `tools/check_brix_usb.sh`, `tools/check_brix_live.sh`, the display's
  kernel tests.
- A short list for the user's own test on the real machine (boot
  brixOS, `mlx-audio play`, on HDMI and on DisplayPort, what the log
  must say). This step cannot be run by the builder: it is reported as
  not run until the user ran it.

How the checks run (the writer's call): under QEMU with KVM
(`/dev/kvm` is open to everyone on the user's machine), and without it
where there is none. What passes is: the tone's frequency, its length,
and an underrun count of 0 from the driver. "No silent hole" is asked
only under KVM; without it a hole with no underrun counted is QEMU's
own and is said, not failed.

**Linux's sources** (decided by the user): Linux 6.6's files are
fetched from kernel.org into `mlx-out/linux-6.6/` (git-ignored, not in
the repository), with the tree's own paths: `dce_audio.c`, the stream
encoder, the HD Audio HDMI codec's ATI part, the DCE 11.2 headers
`tools/check_gpu_registers.py` reads. No register number is written
from memory; the audio registers are added to that checker.

## Non-goals

- Recording (a microphone, a monitor of what plays). The interface
  leaves room for it; nothing is built.
- The RODE NT-USB as a tested device. It is USB Audio class 1.0 too and
  should come close for free; what it needs beyond QEMU's card (an
  asynchronous endpoint's feedback) is a follow-up.
- USB Audio class 2.0, more than two channels, compressed audio passed
  through, sample rates beyond what the device itself offers.
- A hardware mixer. Volume and mute stay `resonance`'s; a driver sets
  what a device needs to be heard at all (a USB feature unit unmuted and
  at its loudest).
- Power saving, suspend.

## Anti-goals

- No ALSA in brixOS: no `/dev/snd`, no PCM ioctls in the Linux layer
  for our own server. `resonance` on brixOS that only works through
  `kernel/linux` would be a failure even if it plays.
- No change under `projects/webkit/upstream`.
- No regression of the display: audio must never cost the picture. If
  enabling audio on an output fails, the output keeps its picture, the
  sound output is absent, and the log says why.

## Constraints

- The repository's rules (CLAUDE.md): navigate with `mlx-codemap`, our
  toolchain only, native first, diagnose with the crash reports.
- The spec is normative: `brix.xml` says the interface before the
  kernel implements it.
- The kernel never waits in a loop for a device (`usb.mlx`'s head says
  how: steps on the timer tick and on the interrupt, deadlines, not
  loops).
- Raw memory and system calls are inside `unsafe` (the raw boundary of
  2026-12-23); 64-bit overflow is about to trap by default (the
  `overflow` lane), so driver arithmetic on counters and positions says
  `+%` where it counts on wrapping.
- The display driver follows Linux's display core (`dc`, DCE 11.2) in
  the order of its writes; audio does the same (`dce_audio.c`, the
  stream encoder's audio functions), and says where it does not.
- The user's machine runs their Linux desktop: nothing here is tried on
  the real card by the builder.

## Approaches

Three orders were considered; the two drivers and the common interface
are the same in each.

- **A. USB first, then HDMI/DisplayPort.** Everything above the driver
  is proven automatically before real hardware comes in; sound on the
  real machine comes last.
- **B. HDMI/DisplayPort first.** Sound on the real machine soonest; but
  every test is a reboot by the user, and a fault could be the
  interface's or the driver's.
- **C. Both at once.** Fastest; needs the interface fixed before either
  driver starts.

The user chose **C**. So the work is one short first step and then
three lanes side by side:

0. **The interface, first and alone**: the spec's text, the kernel's
   sound layer with a driver that plays to nobody (paced by the timer;
   the kernel has no boot options, so it is there only on a machine
   with QEMU's test device `edu`, which the checks ask for), `std.os.brix`'s
   calls, a kernel test. Of this only the layer's interface (the plan's task 1) is on
   `brix-audio` before anything else starts; the nodes, the spec's text
   and the checks' tools are built beside the lanes (the user asked on
   2026-12-23 for more agents side by side).
1. **Lane USB**: isochronous endpoints in `usb.mlx`, the Audio class.
2. **Lane card**: the HD Audio controller and codec, the Radeon's audio
   in the display driver.
3. **Lane server**: `resonance` and `std.audio` off `std.linux`,
   `resonance`'s brixOS output (tested on Linux against an emulated
   node, as its ALSA path is against an emulated card).

After the lanes have merged, in this order: the image and the services
with `check_brix_audio.sh`'s whole way; Voyager; everything together.

## Decided

Decided by the user:

- HDMI and DisplayPort of the Radeon, and QEMU's emulated USB card.
- Both drivers in parallel (C).
- The branch is new, `brix-audio`.

The stream node below was approved by the user on 2026-12-23, in place
of the shared buffer first proposed. The writer's calls otherwise:

- **Drivers in the kernel**, as every brixOS driver is
  (`projects/brix/kernel`).
- **No recording in this work.**
- **The interface is a stream node, not a mapped buffer.** The user was
  told "a buffer shared with the kernel, the server woken by an event".
  Written down it is simpler and fits the native interface's own rules
  better ("one way to wait: for a handle to reach a state"): the server
  writes frames to the node and waits for it to be WRITABLE. The card
  still paces the mix, which was the point. A copy of ten milliseconds
  of sound per period costs nothing that matters.

### The interface

- `/devices/sound/` is a directory; each output is a node in it
  (`0`, `1`, ...), there while its device can play: a USB card while it
  is plugged in, an HDMI or DisplayPort output while a monitor that
  says it takes sound is driven on it.
- Who may open one: as `/devices/keyboard` and `/devices/mouse` (the
  node's user, which the login gives to who sits at the machine, and
  user 0).
- One holder at a time writes (`busy` for a second one).
- A read at position 0 gives the output's record, fixed layout,
  little-endian: its name as text (what the settings show: "HDMI:
  <monitor's name>", "USB: <product>"), the kind (USB, HDMI,
  DisplayPort, analog, none), the format the device takes (rate in Hz, channels,
  bits: the driver picks one, 48000 Hz stereo 16-bit where the device
  has it), a period in frames, the buffer's size in frames, frames
  played since it was opened, underruns since it was opened.
- A write with `STREAM_NOW` takes whole frames in the record's format,
  as many as fit, `would_block` when none does. The node's state is
  WRITABLE while a period fits. Playing starts with the first frames
  and stops, after the buffer ran out, when the holder closes it.
- A buffer that runs dry plays silence and counts an underrun; it does
  not stop the device.
- A device that goes (unplugged, the monitor gone) ends the handle as
  the native interface ends others whose object went (`peer_gone`), and
  its node leaves the directory. The directory's change is seen the way
  the spec already lets a program see a directory change; if it has no
  such way, the server looks again every 2 seconds, as it does on Linux
  for a card that is held.
- The server converts to the device's format, as it already does for a
  card that takes only one (`alsa.mlx`'s negotiation, `samples.mlx`).

### The USB driver

- Isochronous OUT endpoints on xHCI: the endpoint's context (its type,
  interval, the largest payload of a service interval), Isoch TRBs with
  "start as soon as possible", their completion events, a ring kept a
  few service intervals full from the sound layer's buffer.
- USB Audio class 1.0, playback: the streaming interface's alternate
  settings read, one with PCM (format type I) chosen, the sampling
  frequency set on the endpoint, the feature unit unmuted where there
  is one. Synchronous and adaptive endpoints. Packets sized to the
  rate (48 frames a millisecond at 48 kHz; at 44.1 kHz the tenth packet
  one frame longer).
- Unplugged while it plays: the stream ends, the slot and memory go
  back as a keyboard's do.

### The card's driver

- The HD Audio controller (the HD Audio specification; PCI class
  04:03): reset, the codecs found, commands over CORB/RIRB, one output
  stream (its descriptor, its buffer descriptor list, the position from
  the interrupt, MSI where there is one and the tick where not).
- The codec walked by its widgets, far enough for two: QEMU's
  `hda-output` (the check) and the Radeon's HDMI/DisplayPort codec
  (digital converters and pins, which pin belongs to which display
  output, the pin's sense and its unsolicited responses).
- **Each sound output has a stream of its own** (the writer's call):
  two monitors that take sound are two nodes that play at once, each
  on its own stream descriptor and its own converter, as far as the
  controller has streams and the codec converters; an output beyond
  that has no node, and the log says so. The kernel tests have the case
  of two monitors.
- In the display driver: for the output a picture is on, when the
  monitor's EDID says it takes sound: the monitor's audio descriptors
  and speaker allocation told to the card's audio endpoint, the audio
  info frame, the audio clock (HDMI: the clock regeneration packets'
  N and CTS; DisplayPort: the audio timestamps and the audio DTO),
  audio samples sent. Taken down before a mode change or a move and set
  up after it, with the mode's clock. Today's code that turns the audio
  packets off for a new output stays the way an output without sound
  is left.

### The server

- **The server's loop is ported, not one file added** (the writer's
  call, after the builder check). `resonance` is Linux-shaped today:
  `main.mlx` runs on `std.linux.event` (the loop, timers, the signal
  descriptor), `protocol.mlx` watches its peers the same way,
  `devices.mlx` reads `/proc` and `/dev/snd`; no file has a
  `builtin.os` branch. On brixOS all of it goes on the native
  interface, the way synapse does it
  (`projects/desktop/ipc/main.mlx`: `dbus.loop`, no signal descriptor
  there; a file `X.brixos.mlx` beside `X.mlx` where the systems
  differ). Lane 3 is that port.
- **No PulseAudio socket on brixOS in this work** (the writer's call):
  `pulse.mlx` is the gateway for foreign software and stays Linux's;
  on brixOS it is not built in. Our programs, Voyager among them,
  speak `std.audio`.

- A brixOS output beside `alsa.mlx` (its own file), chosen by
  `comptime builtin.os`; `--output auto` takes the first node of
  `/devices/sound` (HDMI/DisplayPort before USB only if the user's
  `audio.conf` says nothing; the saved choice wins), `--output` names
  one.
- `mlx-audio status` and the Sound settings list the nodes by their
  records' names.
- **The client library needs work too** (found on 2026-12-23, after the
  builder check, which had taken the opposite on trust): `std.audio`
  connects through MLXIPC's native wire, but then waits for and closes
  its channel with `std.linux` calls (four places) and has no brixOS
  path. It goes on the transport `std.dbus` and `std.ipc` already use
  (`std/src/wayland/transport/backend.mlx`, brixOS's `backend.brixos.mlx`).
  `mlx-audio` and Voyager's media engine
  (`projects/webkit/port/mlx/media.mlx`) are its users; their calls keep
  their meanings.

## Left to the builder

- The record's exact layout and sizes, the node numbers, the kernel
  file names, the size of the kernel's buffer per output (a guide: four
  periods of 10 ms).
- How the three lanes are cut into steps and tests, and whether they
  run as worktrees of their own that merge into `brix-audio`.
- Whether `resonance` and `mlx-audio` go into the lean image as well
  as the full one (at least the full one).
- How the session starts `resonance` on brixOS (the way synapse starts
  services there today).
- Which of Linux's HD Audio quirks the Radeon codec needs; found by
  reading Linux's `patch_hdmi.c` (the ATI/AMD part) and
  `dce_audio.c`, and said in the driver's head.
- The tone's analysis in the check (zero crossings or a Goertzel
  filter).
