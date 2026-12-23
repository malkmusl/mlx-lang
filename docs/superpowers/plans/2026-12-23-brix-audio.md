# MLX Audio on brixOS Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Sound in brixOS: the Radeon's HDMI and DisplayPort outputs and USB sound cards play what `resonance` mixes, through a native sound interface, and Voyager's videos are heard there.

**Architecture:** A sound layer in the kernel (`sound.mlx`) holds one ring of frames per output and shows each output as a stream node `/devices/sound/N`. Drivers pull frames from it: a USB Audio driver on xHCI isochronous endpoints, an HD Audio driver for the Radeon's audio function with the display driver sending the audio on the wire. `resonance` and its client library `std.audio` leave `std.linux` for the seam synapse already runs on, `resonance` gets a brixOS output and goes into the image; Voyager, whose media engine plays through `std.audio`, is checked on Linux and in brixOS.

**Tech Stack:** Mlx (mlx4, `./mlx build`), the brixOS kernel (`projects/brix/kernel`), `std.os.brix`, QEMU (`qemu-xhci`, `usb-audio`, `intel-hda`, `-audiodev wav`, KVM), Python for check helpers (as `tools/fake_alsa.py`).

**Spec:** `docs/superpowers/specs/2026-12-23-brix-audio-design.md`. Read it first; this plan argues from it.

## Global Constraints

- Branch `brix-audio`. Task 1 lands there first: its interface is what the drivers build on. Everything else runs side by side, each lane in a worktree of its own on a branch of its own cut from `brix-audio` (the user asked on 2026-12-23 for more agents at once): task 2 on `brix-audio` itself; lane **USB** (tasks 3, 4); lane **card** (task 5, then 7); lane **gpu** (task 6); lane **server** (task 8, which needs none of the others and starts at once, then 9 and 10); lane **Voyager** (task 11: its first part at once, its second after task 10). Between two tasks of a lane the controller merges into it what the next task needs (task 2's nodes, tone program and check script for tasks 4, 9, 10 and for the `hda` phase of task 5; lane gpu for task 7); no task merges or changes branch itself. Task 12 runs last, on `brix-audio`, with every lane merged. Lanes touch disjoint files except where a task says so.
- CLAUDE.md holds: find and check code with `mlx-out/bin/mlx-codemap` (`find`, `show`, `callers`, `unresolved FILE`, `layers`), our toolchain only, native first, no change under `projects/webkit/upstream`.
- No ALSA, no `/dev/snd`, no PCM ioctl in brixOS. `resonance`, `mlx-audio`, `sound-tone` and `std.audio` make no call of the kernel's Linux layer on brixOS: the kernel's log names each such call (`linux call: PROGRAM …`, as `tools/check_brix_live.sh` reads it), and a check that boots brixOS fails on such a line from one of them.
- How our code differs by system: a file `X.brixos.mlx` beside `X.mlx` is what the compiler takes for `--target=x86_64-brixos` (see `std/bootstrap/os/wait.mlx` and `wait.brixos.mlx`); `comptime builtin.os == builtin.Os.brixos` inside a file for a line or two. `std.dbus` and `std.ipc` reach the system only through `std/src/wayland/transport/backend.mlx` (brixOS's: `backend.brixos.mlx`), and `dbus.loop` is the event loop synapse runs on in both systems (`projects/desktop/ipc/main.mlx`).
- The compiler is `mlx-out/bin/compiler/mlx4`; programs for brixOS are compiled with `--target=x86_64-brixos`, the kernel with `--target=x86_64-freestanding` (`tools/check_brix_usb.sh` lines 53–62 show a check building its own kernel, image and programs: follow it). The default `./mlx build` also compiles WebKit's C++ and takes long: build named steps (`./mlx build NAME`) or compile directly, and never start a second `./mlx build` in a tree where one runs.
- The machine has 15 GB of memory and runs the user's desktop: at most one QEMU with more than 2 GB at a time, and none beside a WebKit build; the brixOS checks' QEMUs (1 GB) are fine side by side.
- The kernel never waits in a loop for a device: steps on the 100 Hz tick and on the interrupt, deadlines not loops (`usb.mlx`'s head).
- Raw memory and system calls inside `unsafe`; counters and ring positions that wrap say `+%` / `-%`.
- No register number, verb or descriptor constant from memory: each is taken from `mlx-out/linux-6.6/` (Linux 6.6's files under the tree's own paths; fetch a missing one from `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/PATH?h=v6.6`), from the HD Audio or USB Audio 1.0 specification, and the comment beside it says from where.
- Audio never costs the picture: when enabling audio on an output fails, the picture stays, the output has no node, the log says why.
- Nothing is tried on the user's real Radeon, sound card or desktop session. QEMU only.
- Commit after each task, by path, on the lane's branch. Do not push. Commit messages end with `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>` and name no model otherwise.
- Format: 48000 Hz, 2 channels, 16 bits where the device has it. Period 480 frames (10 ms). Ring 1920 frames (four periods).
- New kernel tests are host-built runtime tests in `tests/`, numbers 900 to 909 as assigned below, registered in `tests/run_std_modules.sh` the way `572_kernel_hid_mouse_runtime.mlx` is.

## Review Focus

1. **The device goes while it plays** (USB unplugged, monitor pulled, mode change): a write must answer `peer_gone`, never hang or fault. Tests: task 1 (`remove` during a held output), task 4 (unplug in QEMU), task 7 (mode change).
2. **A writer that stops writing without closing**: the output plays silence and counts underruns; the device does not stop, the ring does not replay old frames. Test: task 1.
3. **A write that is not a whole number of frames** (3 bytes, 4097 bytes): whole frames are taken, the odd bytes are not, the count returned says so. Test: task 1.
4. **A device that offers no 48000 Hz** (a 44100-only USB card; the RODE offers 44100 and 48000): the record says the rate chosen, packets carry the right frame counts (441 frames per 10 packets). Test: task 3.
5. **A second opener** while `resonance` holds the output: `busy`, and the first keeps playing. Test: task 2.

---

## Step 0: the interface

### Task 1: The kernel's sound layer

**Files:**
- Create: `projects/brix/kernel/sound.mlx`
- Test: `tests/900_kernel_sound_runtime.mlx`
- Modify: `tests/run_std_modules.sh` (register the test)

**Interfaces (produces; every later task uses these names):**

```
pub const MAX_OUTPUTS: usize = 8
pub const NONE: usize = ~0
pub const PERIOD: u32 = 480
pub const RING: u32 = 1920
pub const RECORD_BYTES: usize = 128
pub const Kind = enum(u32) { none, usb, hdmi, displayport, analog }
pub const Format = struct { rate: u32, channels: u32, bits: u32 }

// A driver's side.
pub fn add(kind: Kind, name: []const u8, format: Format) -> usize      // the slot, NONE when all are taken
pub fn remove(slot: usize) -> void                                      // the device went
pub fn wanted(slot: usize) -> bool                                      // held and frames were written: the device should run
pub fn take(slot: usize, into: [*]u8, frames: usize) -> usize           // always fills `frames`; returns how many were the writer's
// The node's side.
pub fn present(slot: usize) -> bool
pub fn hold(slot: usize) -> bool                                        // false: already held
pub fn release(slot: usize) -> void
pub fn write(slot: usize, from: [*]const u8, bytes: usize) -> isize     // bytes taken; -WOULD_BLOCK; -PEER_GONE
pub fn writable(slot: usize) -> bool                                    // a period fits, or the device went
pub fn record(slot: usize, into: [*]u8, capacity: usize) -> usize
pub fn generation(slot: usize) -> u32                                   // changes with every add in the slot
```

The record, little-endian, 128 bytes: `0` u32 version = 1; `4` u32 kind; `8` u32 rate; `12` u32 channels; `16` u32 bits; `20` u32 period frames; `24` u32 ring frames; `28` u32 name length; `32` u64 frames played since held; `40` u64 underruns since held; `48..63` zero; `64..127` the name, UTF-8, cut at 64 bytes.

Rules the tests pin: `take` on a slot nobody holds, or held with an empty ring before the first write, gives silence and counts nothing. Once frames were written, a `take` that finds fewer than asked fills the rest with silence and counts **one** underrun per `take`. `frames played` counts the writer's frames taken. `release` empties the ring and zeroes both counts for the next holder. `remove` makes `write` answer `-PEER_GONE`, `writable` true, `present` false; a later `add` in the same slot has another `generation`, and the old holder's writes still answer `-PEER_GONE` until it releases. Error numbers are the native interface's (`would_block`, `peer_gone`, from where `files.mlx` takes them).

- [ ] **Step 1: Write the failing test** `tests/900_kernel_sound_runtime.mlx`, with a head comment in the style of test 572. Cases, each a numbered check that exits with its number on failure:
  1. `add(Kind.usb, "USB: test", {48000,2,16})` gives slot 0; `record` gives 128 bytes with version 1, kind 1, rate 48000, channels 2, bits 16, period 480, ring 1920, name length 9, name bytes.
  2. `hold` true, second `hold` false.
  3. `write` of 1920 frames (7680 bytes) returns 7680; another byte returns `-WOULD_BLOCK`; `writable` false.
  4. `take` 480 gives the first 480 frames written, returns 480; `writable` true; frames played 480.
  5. Review Focus 3: with room in the ring, `write` of 7 bytes returns 4 and `write` of 3 bytes returns 0 (no whole frame; nothing taken).
  6. Review Focus 2: drain the ring with `take`, then `take` 480 again: all zero bytes, returns 0, underruns 1; a further `take` → underruns 2; no old frame is heard again.
  7. `take` before any write after `hold`: silence, underruns 0.
  8. Review Focus 1: `remove` while held: `write` → `-PEER_GONE`, `writable` true, `present` false; `add` again → same slot, `generation` differs, old holder's `write` still `-PEER_GONE`; after `release` and `hold`, `write` works.
  9. Nine `add`s: the ninth is `NONE`.
  10. A ring position past 2^32 frames (set the counters near the wrap through a test-only `pub fn seedForTest(slot, played: u64)`) keeps order.
- [ ] **Step 2:** Run `mlx-out/bin/compiler/mlx4 tests/900_kernel_sound_runtime.mlx -o /tmp/claude-1000/s/173381282287/scratchpad/t900 && /tmp/claude-1000/s/173381282287/scratchpad/t900; echo $?` (or as `tests/run_std_modules.sh` compiles and runs test 572). Expected: does not compile (`sound.mlx` missing).
- [ ] **Step 3:** Implement `sound.mlx` to the interface above. The ring is a static array per slot (no allocation); `take` may be called from an interrupt and `write` from a system call on another processor, so guard a slot the way `mouse.mlx` guards its records.
- [ ] **Step 4:** Run the same command. Expected: exit 0. Then `tests/run_std_modules.sh` filtered to 900 as that script allows; expected `ok`.
- [ ] **Step 5:** Commit `projects/brix/kernel/sound.mlx tests/900_kernel_sound_runtime.mlx tests/run_std_modules.sh`: "brixOS: the kernel's sound layer, a ring of frames per output".

### Task 2: The nodes, the spec, an output that plays to nobody

**Files:**
- Modify: `spec/04-stdlib/os/brix.xml` (a `<Sound>` part beside the display's rules)
- Modify: `projects/brix/kernel/vfs.mlx` (`NodeKind.sound`, the directory `/devices/sound`, `soundAdd(slot)`, `soundRemove(slot)` in the manner of the display nodes at lines ~1587–1642)
- Modify: `projects/brix/kernel/files.mlx` (read, write, state, close for `NodeKind.sound`), `projects/brix/kernel/wait.mlx` (`WaitKind.sound`)
- Create: `projects/brix/kernel/sound_null.mlx`
- Modify: `projects/brix/kernel/main.mlx` (start it), `std/bootstrap/os/brix.mlx` (the record)
- Create: `projects/brix/tools/soundtone.mlx`, `tools/check_brix_audio.sh`, `tools/check_tone.py`
- Modify: `build.mlx` (the program `brix/sound-tone`; into the images where the other `projects/brix/tools` programs go)
- Test: `tests/901_kernel_sound_node_runtime.mlx`

**Interfaces:**
- Consumes: task 1.
- Produces:
  - Nodes `/devices/sound/0` … `/devices/sound/7`, node N = slot N, there while `sound.present(N)`. Mode and owner as `/devices/mouse` (`files.mlx:218`), so the login's `node_own` covers them: find where the login gives away keyboard and mouse (`projects/desktop/login/native.mlx`) and add the sound nodes there.
  - `open` for writing: `sound.hold`, `busy` when held. For reading alone: allowed beside a holder (the record). Close: `release`.
  - `read(h, buffer, n, 0)`: the record. `write(h, frames, n, STREAM_NOW)`: `sound.write`. `write` with `STREAM`: waits for room, takes all. State: `WRITABLE` = `sound.writable`. A removed device: `peer_gone` state bit as other gone objects.
  - `sound_null.mlx`: `pub fn start() -> void` adds `Kind.none`, name `"none"`, 48000/2/16, and on each tick takes `sound.take` of the frames due since the last tick by the monotonic clock (480 per 10 ms, the remainder carried). The kernel has no boot options, so it is there only on a machine with QEMU's test device `edu` (PCI 1234:11e8, `Pci.find(0x1234, 0x11E8)`; `-device edu`): a real machine never has it, the checks ask for it. The file's head says that this output is the checks' and why.
  - In `std/bootstrap/os/brix.mlx`: `pub const SoundRecord = struct { version: u32, kind: u32, rate: u32, channels: u32, bits: u32, period: u32, ring: u32, nameLength: u32, played: u64, underruns: u64, reserved: [16]u8, name: [64]u8 }` and `pub fn soundRecord(handle: Handle, into: *SoundRecord) -> isize`; kinds `SOUND_NONE = 0, SOUND_USB = 1, SOUND_HDMI = 2, SOUND_DISPLAYPORT = 3, SOUND_ANALOG = 4`.
  - `sound-tone [N] [HZ] [MS]` (defaults 0, 440, 2000): opens `/devices/sound/N`, reads the record, writes a sine of HZ at half scale in the record's format for MS, paced by waiting for `WRITABLE`, then waits until `played` reaches what it wrote, prints `sound-tone: FRAMES frames, UNDERRUNS underruns` and exits 0; exits 1 with a line naming the error otherwise (`peer_gone` among them). Native calls only.
  - `tools/check_tone.py WAV HZ MS`: exit 0 when the file's strongest frequency (Goertzel over the non-silent span) is within 1 % of HZ, the non-silent span is within 100 ms of MS, and (with `--no-holes`) no run of more than 5 ms of zeros lies inside it; prints what it found.
  - `tools/check_brix_audio.sh [compiler]`: built on `tools/check_brix_usb.sh`'s `start`/`wait_for`/`type_line`/`stop`; `-accel kvm` when `/dev/kvm` is writable. Phase `null` in this task; later tasks add phases `usb`, `hda`, `server`. `check_brix_audio.sh PHASE…` runs the named ones, none named: all.

- [ ] **Step 1:** Write the spec text: the directory, who may open, one writer, the record's layout as in task 1, write and state rules, underrun rule, the device going, and that the directory is looked at again by who wants to know (no change bit). One `<Rule>` each, in the file's voice.
- [ ] **Step 2:** Write `tests/901_kernel_sound_node_runtime.mlx` (host-built, the way the kernel tests 620–624 reach `files.mlx` and `vfs.mlx`): after `sound.add`, `/devices/sound/0` is found by lookup; open for write, second open for write → `busy` (Review Focus 5), open for read beside it works and reads 128 bytes; write 7680 bytes `STREAM_NOW` → 7680, again → `would_block`, state lacks WRITABLE; after `sound.take(0, …, 480)` state has WRITABLE; `sound.remove(0)` → write `peer_gone`, the node is gone from the directory; close, then no slot is held.
- [ ] **Step 3:** Run it; expected: does not compile. Implement the vfs, files and wait parts. Run again; expected exit 0.
- [ ] **Step 4:** Implement `sound_null.mlx`, the std record, `sound-tone`, `check_tone.py`, and the check's phase `null`: `start -device edu`, `wait_for '^sound: /devices/sound/0 \(none\), 48000 Hz, 2 channels, 16 bits$'` (the line `sound.add` prints), `type_line 'sound-tone 0 440 2000'`, `wait_for '^sound-tone: 96000 frames, 0 underruns$'`; then two at once: the second prints `sound-tone: /devices/sound/0: busy`.
- [ ] **Step 5:** Self-test `check_tone.py`: generate a 2 s 440 Hz WAV and a 2 s one with a 50 ms hole in Python inside the script's `--self-test`; expected: first passes, second fails with `--no-holes`.
- [ ] **Step 6:** Run `tools/check_brix_audio.sh null`; expected: every line `ok`, exit 0. Run `tools/check_brix_usb.sh`, `tests/run_std_modules.sh`; expected unchanged from before the task (two known failures 491, 492 if still present on the base).
- [ ] **Step 7:** Commit the task's files: "brixOS: /devices/sound, the native sound interface". (You are on `brix-audio`: nothing to merge.) Tasks 4, 9 and 10 and the `hda` phase of task 5 wait for this commit.

---

## Lane USB

### Task 3: USB Audio's descriptors and packets

**Files:**
- Create: `projects/brix/kernel/usbaudio.mlx` (pure, host-buildable, as `hidmouse.mlx`)
- Test: `tests/902_kernel_usb_audio_runtime.mlx`

**Interfaces (produces):**

```
pub const Stream = struct {
    found: bool,
    interface: u8, alternate: u8,       // the streaming interface and the setting chosen
    endpoint: u8,                        // its address (OUT)
    sync: u8,                            // 1 asynchronous, 2 adaptive, 3 synchronous
    maxPacket: u16, interval: u8,
    format: sound.Format,                // what was chosen
    control: u8, feature: u8,            // the control interface and the feature unit in the path; feature 0: none
    featureChannels: u8,
    setsRate: bool,                      // the endpoint has the sampling frequency control
}
pub fn describe(config: [*]const u8, length: usize) -> Stream
pub fn packetFrames(rate: u32, microframesPerPacket: u32, index: u64) -> u32
pub fn rateBytes(rate: u32) -> [3]u8
```

`describe` walks a configuration descriptor: class 1 subclass 2 interfaces, alternate settings with an OUT isochronous endpoint and a format type I PCM descriptor; prefers 16 bits stereo 48000, else 16 bits stereo at the highest rate offered that is ≤ 48000, else the first PCM setting (channels 1 or 2, bits 16 or 24); `found` false for capture-only devices, for an asynchronous endpoint (the non-goal), and for malformed lengths (a descriptor length of 0 or running past `length` ends the walk without reading beyond it). `packetFrames` for a full-speed 1 ms packet: `floor((index+1)*rate/1000) - floor(index*rate/1000)`.

- [ ] **Step 1:** Write the test with these fixtures as byte arrays: QEMU's `usb-audio` configuration (dump it once: boot QEMU with `-device usb-audio` and have a throwaway line in `usb.mlx`'s bring-up print the configuration bytes; do not commit that line); the RODE NT-USB's as the user's machine reports it (`lsusb -v -d 19f7:` gives the fields; read-only); one hand-built 44100-only device; one capture-only; one cut off mid-descriptor; one with a zero-length descriptor. Checks: QEMU's → found, 48000/2/16, endpoint and maxPacket as dumped; RODE → `found` as its sync type decides, and its rate list read; 44100-only → rate 44100 (Review Focus 4); capture-only → not found; the two broken ones → not found and no read past the end (place the fixture at the end of a guarded buffer). `packetFrames(48000,8,i)` = 48 for every i; `packetFrames(44100,8,i)` sums to 441 over i = 0..9 and to 44100 over 1000; `rateBytes(48000)` = `80 BB 00`.
- [ ] **Step 2:** Run; expected: does not compile. **Step 3:** implement. **Step 4:** run; expected exit 0.
- [ ] **Step 5:** Commit: "brixOS: USB Audio's descriptors read and its packets sized".

### Task 4: Isochronous endpoints and the USB sound output

**Files:**
- Modify: `projects/brix/kernel/usb.mlx`, `projects/brix/kernel/usblimits.mlx`
- Modify: `tests/support/xhci_card.mlx` and the test that uses it (find it: `mlx-codemap importers tests/support/xhci_card.mlx`), or add `tests/903_kernel_usb_isoch_runtime.mlx` on that fixture
- Modify: `tools/check_brix_audio.sh` (phase `usb`)

**Interfaces:**
- Consumes: `sound.add/remove/wanted/take`, `usbaudio.describe/packetFrames/rateBytes`.
- Produces: the log lines `usb: /devices/sound/N (xHCI slot S if I dci D), RATE Hz` and `usb: /devices/sound/N gone`.

What is decided: in `bringUp`, an interface of class 1 is given to `usbaudio.describe`; when found: SET_INTERFACE to the alternate, SET_CUR sampling frequency on the endpoint when `setsRate`, the feature unit's mute off and volume to its maximum (GET_MAX) when there is one, a Configure Endpoint with an isochronous OUT context (type 1, the interval from `bInterval` and speed as `intervalOf` does for interrupt endpoints, max packet, max ESIT payload = max packet, error count 0), a ring for it, then `sound.add(Kind.usb, "USB: " + product string, format)`. While `sound.wanted(slot)`: keep 8 packets queued ahead; each Isoch TRB carries `packetFrames(...)` frames taken with `sound.take`, with SIA (start as soon as possible) set and an interrupt on every 4th; a completion event tops the ring up; the tick tops it up too. Not wanted: nothing is queued (the endpoint idles). A transfer error or a Missed Service event is counted and said once per second at most; the stream goes on. The device gone (`remove`/`discard`): `sound.remove(slot)`, ring and context back as a HID's. `MAX_SOUND: usize = 2` per controller in `usblimits.mlx`.

- [ ] **Step 1:** Write the host test on `xhci_card.mlx` (extend the fixture to take a device with the QEMU audio configuration and to record Configure Endpoint contexts and Isoch TRBs): after bring-up the endpoint context has type isochronous OUT and the max packet; with frames written to the slot, 8 TRBs are queued, each of 192 bytes with SIA; a completion event queues one more; with nothing written none are queued; port disconnect → `sound.present(slot)` false and the slot's memory returned (the fixture's frame count is back to its start).
- [ ] **Step 2:** Run; expected fail. **Step 3:** implement in `usb.mlx`. **Step 4:** run; expected exit 0; `tools/check_brix_usb.sh` still passes.
- [ ] **Step 5:** Phase `usb` in the check: `start -device qemu-xhci,id=xhci -audiodev wav,id=snd,path=$work/usb.wav -device usb-audio,audiodev=snd,bus=xhci.0`; wait for the `usb: /devices/sound/0` line; `sound-tone 0 440 2000` → `0 underruns`; `stop`; `tools/check_tone.py $work/usb.wav 440 2000` (`--no-holes` under KVM). Then Review Focus 1: start a 10 s tone, `monitor "device_del …"` after 2 s, expect `sound-tone: … peer_gone` and `usb: /devices/sound/0 gone`, and the shell still answers.
- [ ] **Step 6:** Run `tools/check_brix_audio.sh null usb`; expected all `ok`. Commit: "brixOS: USB sound cards play (isochronous endpoints on xHCI, USB Audio 1.0)".

---

## Lane card

### Task 5: The HD Audio controller and codec

**Files:**
- Create: `projects/brix/kernel/hda.mlx` (the controller), `projects/brix/kernel/hdacodec.mlx` (pure: the widget walk)
- Modify: `projects/brix/layout.mlx` (`Vector.HDA`, the next free vector after `USB = 0x52`'s group), `projects/brix/kernel/main.mlx` (probe, tick, interrupt)
- Create: `tests/support/hda_card.mlx`; Test: `tests/904_kernel_hda_runtime.mlx`
- Modify: `tools/check_brix_audio.sh` (phase `hda`)

**Interfaces (produces; task 7 uses them):**

```
// hdacodec.mlx
pub const Path = struct { found: bool, converter: u8, pin: u8, digital: bool }
pub const Widget = struct { nid: u8, kind: u8, caps: u32, pinCaps: u32, config: u32, connections: [16]u8, count: u8 }
pub fn paths(widgets: []const Widget, into: []Path) -> usize     // one per output pin that reaches an output converter, each converter used once
// hda.mlx
pub fn probe() -> void                    // every PCI device of class 04:03
pub fn tick() -> void
pub fn interrupted() -> void
pub fn pins(controller: usize, into: []PinInfo) -> usize          // PinInfo { codec, pin, converter, digital, present: bool, eldValid: bool }
pub fn startOutput(controller: usize, pin: u8, kind: sound.Kind, name: []const u8, format: sound.Format) -> usize   // the sound slot, sound.NONE when no stream or converter is free
pub fn stopOutput(slot: usize) -> void
pub fn controllerAt(pci: usize) -> usize                          // by PCI address; sound.NONE when it is not one of ours
```

Decided: registers and verbs by `mlx-out/linux-6.6/include/sound/hda_register.h` and `hda_verbs.h`; bring-up as `hdac_controller.c` (reset by GCTL with deadlines on the tick, STATESTS for codecs, CORB/RIRB when the controller has them and immediate commands when not). One output stream descriptor per started output: the buffer two pages cyclic with a BDL of 4 entries of 480 frames each, interrupt on completion per entry; on each completion (or on the tick when the position moved and no interrupt came) the entry just played is refilled with `sound.take`. The stream runs only while `sound.wanted`. Format word from the output's `Format`. Analog pins (QEMU's `hda-output`): at `probe`, each path whose pin's default configuration says an output device is started with `Kind.analog`, named `"Line out"` (an analog output of an HD Audio codec: QEMU's, and a board's sound chip where there is one). Digital pins are started by task 7 only. MSI by `pci.enableMessages(address, layout.Vector.HDA, apic)`.

- [ ] **Step 1:** Write `tests/support/hda_card.mlx`: a controller as a table of registers that answers verbs from a widget list and records stream descriptor writes; two widget lists: QEMU's `hda-output` (from QEMU's `hw/audio/hda-codec.c` as the running QEMU reports it: dump once through a throwaway print, as in task 3) and a Radeon HDMI codec's shape (vendor 1002:aa01, converters and digital pins per `patch_hdmi.c`'s ATI part: pin N's converter is fixed, connection lists empty).
- [ ] **Step 2:** Write test 904: `paths` on both lists (QEMU: one analog path; Radeon: one digital path per pin, each converter once); a widget list with a connection loop ends; `probe` on the table finds codec 0 and prints `hda: controller …, 1 codec`; `startOutput` writes a stream descriptor with the 48000/2/16 format word, a 4-entry BDL, and the converter's stream and format verbs and the pin's enable; frames written → the buffer holds them and RUN is set; a completion interrupt refills exactly one entry; more outputs than stream descriptors → `sound.NONE` and nothing written; `stopOutput` clears RUN, resets the stream, `sound.present` false.
- [ ] **Step 3:** Run; expected fail. **Step 4:** implement. **Step 5:** run; expected exit 0.
- [ ] **Step 6:** Phase `hda`: `start -audiodev wav,id=snd,path=$work/hda.wav -device intel-hda -device hda-output,audiodev=snd`; `wait_for '^sound: /devices/sound/0 \(Line out'`; tone; `check_tone.py`. Run `tools/check_brix_audio.sh null hda`; expected all `ok`.
- [ ] **Step 7:** Commit: "brixOS: HD Audio controllers and codecs".

### Task 6: The Radeon's audio, as a plan of writes

**Files:**
- Create: `projects/brix/kernel/gpu_audio.mlx`
- Modify: `projects/brix/kernel/edid.mlx` (the audio blocks), `tools/check_gpu_registers.py` (the audio registers and fields)
- Test: `tests/905_gpu_audio_runtime.mlx` (on `tests/support/tmds_card.mlx` and `dpswitch_card.mlx`)

**Interfaces (produces; task 7 uses them):**

```
// edid.mlx
pub const AudioInfo = struct { takes: bool, sads: [15][3]u8, sadCount: u8, speakers: u8, name: [13]u8, nameLength: u8 }
pub fn audio(edid: [*]const u8, length: usize) -> AudioInfo
// gpu_audio.mlx
pub const Wire = enum(u8) { hdmi, displayport }
pub fn planEnable(b: *Batch, o: *const Output, wire: Wire, info: *const edid.AudioInfo, pixelClockKhz: u32, format: sound.Format, endpoint: u8) -> bool
pub fn planDisable(b: *Batch, o: *const Output, wire: Wire, endpoint: u8) -> void
pub fn endpointOf(o: *const Output) -> u8      // which azalia endpoint (and so which codec pin) the output's front end uses
pub fn acr(pixelClockKhz: u32, rate: u32) -> struct { n: u32, cts: u32 }
```

`Batch` and `Output` are `gpu_mode.mlx`'s own types for a list of register writes with reasons and for an output (find them with `mlx-codemap outline projects/brix/kernel/gpu_mode.mlx`; use the real names).

Decided: the writes and their order are `dce_audio.c`'s `dce_aud_az_enable`, `dce_aud_az_configure` (speaker allocation, the SADs into the endpoint's descriptor words, the channel mapping; HBR and the latency fields as that function leaves them for a two-channel LPCM sink) and `dce_aud_wall_dto_setup` (DTO source and the DTO's phase and module for the pixel clock; for DisplayPort the DP DTO branch), then `dce_stream_encoder.c`'s `dce110_se_audio_setup`, `…hdmi_audio_setup` / `…dp_audio_setup`, the audio info frame (`dce110_se_set_avmute`'s neighbours: `…update_audio_info_frame` values for 2-channel LPCM: CC = 1, CA = 0, checksum computed), and `…audio_mute_control(false)` last. `planDisable` is the mute, then `dce_aud_az_disable`, then today's "no audio packets" writes of `gpu_mode.mlx` lines ~1609–1617 (reuse that function, do not copy it). `acr` is the HDMI specification's table as `dce_stream_encoder.c`'s `get_audio_clock_info` holds it; a pixel clock not in the table uses N = 6144 for 48000 and CTS = pixel clock in kHz. Every register and field name used is added to `tools/check_gpu_registers.py` and holds against `mlx-out/linux-6.6/drivers/gpu/drm/amd/include/asic_reg/dce/dce_11_2_d.h` and `…_sh_mask.h`. `planEnable` returns false and adds no write when `info.takes` is false or the straps forbid audio (`tm.strapsAllow`, already read).

- [ ] **Step 1:** Write test 905. EDID fixtures: the user's monitor's kind (3840x1080 HDMI, as test 490's), one with no audio block, one DisplayPort monitor with a 2-channel 48 kHz SAD, one cut off inside the CEA block. Checks: `edid.audio` on each (`takes`, SAD bytes, speaker byte, name; the cut one → `takes` false, no read past the end); `acr(148500, 48000)` = N 6144, CTS 148500; `acr(74250, 44100)` = N 6272, CTS 82500; `planEnable` for HDMI at the fixture's mode: the list of (register, mask, value) equals a list written out in the test from the Linux functions named above, in their order; same for DisplayPort; the no-audio EDID → false, zero writes; `planDisable` after `planEnable` leaves every touched enable bit as before (apply both to the table card, compare with a snapshot).
- [ ] **Step 2:** Run; expected fail. **Step 3:** implement. **Step 4:** run; expected exit 0. Run `tools/check_gpu_registers.py mlx-out/linux-6.6/drivers/gpu/drm/amd` after fetching the headers it lists that are still missing; expected: its usual closing line, no mismatch. Run the display tests 460, 474, 475, 490; expected `ok`.
- [ ] **Step 5:** Commit: "brixOS: the Radeon's audio on HDMI and DisplayPort, as writes held against Linux".

### Task 7: Audio follows the picture

**Files:**
- Modify: `projects/brix/kernel/gpu_set.mlx`, `gpu_change.mlx`, `gpu_plug.mlx`, `gpu_switch.mlx` / `gpu_together.mlx` as the call sites need (find them: `mlx-codemap callers` of the function task 6 reuses for "no audio packets", and of the mode set's carry-out), `projects/brix/kernel/gpu.mlx`
- Test: `tests/906_gpu_audio_follow_runtime.mlx`; extend `tests/490_gpu_mode_change_runtime.mlx`'s expected write lists only where audio now adds writes

**Interfaces:**
- Consumes: tasks 5 and 6.
- Produces: log lines `gpu: sound on OUTPUT (HDMI|DisplayPort): /devices/sound/N, MONITOR` and `gpu: no sound on OUTPUT: REASON`.

Decided: after a mode is set on an output and its picture runs: `info = edid.audio(...)`; when `info.takes`: `planEnable`, carry out, then `hda.startOutput(hda.controllerAt(card's PCI address with function 1), pin of gpu_audio.endpointOf(o), Kind.hdmi|displayport, "HDMI: "/"DisplayPort: " + monitor name, {48000,2,16})`. Before a mode change, a move of the output to another controller, the monitor going, or the system taking the display down: `hda.stopOutput(slot)` first, then `planDisable`, then the display's own writes. Any step failing (no HD Audio function, `sound.NONE`, `planEnable` false): the picture's writes are exactly those of today (the test compares them with the existing lists), no node, the reason logged once per output and state. Two outputs with sound: two slots.

- [ ] **Step 1:** Write test 906 on the table cards with `hda_card.mlx` beside them: boot's mode set on the HDMI fixture → the picture's writes as test 460/490 expects, then the audio writes, then a sound slot named `HDMI: <name>`; a mode change → `sound.present(old)` false before the first display write, a slot again after the last, ACR for the new clock; the monitor without sound → writes identical to today's, no slot, the log line; two monitors (HDMI + DisplayPort) → two slots, distinct pins and endpoints; no HD Audio function on the table → picture as today, `gpu: no sound on … : no HD Audio function`; unplug → slot gone, a writer holding it gets `peer_gone` (Review Focus 1).
- [ ] **Step 2:** Run; expected fail. **Step 3:** implement at the call sites. **Step 4:** run 906 and every display test (`ls tests | grep -E 'gpu|display'`, through `run_std_modules.sh`); expected `ok`.
- [ ] **Step 5:** Run `tools/check_brix_displays.sh` and `tools/check_brix_modes.sh` (QEMU has no Radeon: this shows nothing regressed where there is no card); expected as before.
- [ ] **Step 6:** Commit: "brixOS: an HDMI or DisplayPort output that shows a picture plays sound".

---

## Lane server

### Task 8: resonance and std.audio off std.linux

**Files:**
- Modify: `std/src/audio.mlx` (the client library: its four `std.linux` uses — `close` at ~352, `event.waitReady` at ~390, ~398, ~462 — and the `linux` import)
- Modify: `projects/desktop/audio/main.mlx`, `protocol.mlx`, `devices.mlx`, `state.mlx`, `routing.mlx`, `config.mlx`, `tool.mlx` as their `std.linux` uses require (list them first: `grep -n 'linux\.' projects/desktop/audio/*.mlx`, and `mlx-codemap refs` for each helper you move)
- Create: `projects/desktop/audio/system.mlx` and `projects/desktop/audio/system.brixos.mlx` (what resonance asks of the system that the two systems answer differently)
- Modify: `build.mlx` (`brix/resonance`, `brix/mlx-audio` programs, as `brix/synapse` at ~line 1352)

**Interfaces (produces; task 9 and 10 use them):**

```
// system.mlx (Linux) / system.brixos.mlx — the same names in both
pub fn stopHandle() -> isize                       // Linux: a signal descriptor for INT and TERM; brixOS: -1 (the terminate event ends the process; see how synapse and kepler end there)
pub fn stopRequested(handle: isize) -> bool
pub fn periodTimer(periodNs: usize) -> isize       // a handle dbus.loop can watch, readable each period (Linux: timerfd; brixOS: timer_create)
pub fn timerTaken(handle: isize) -> void           // take what made it readable
pub fn holderOf(path: []const u8, out: [*]u8, capacity: usize) -> usize   // who holds a sound card: Linux /proc/*/fd; brixOS: 0
pub fn hasPulse() -> bool                          // Linux true, brixOS false
```

Decided: the loop is `dbus.loop` in both systems (`createEventLoop`, `watch`, as `projects/desktop/ipc/main.mlx:487-496` uses it): `main.mlx` and `protocol.mlx` stop calling `std.linux.event` directly. `std.audio` waits for and closes its channel through the transport backend (`std/src/wayland/transport/backend.mlx`'s functions, which `std.dbus` already uses for the same channel), not `std.linux`; its public functions and their meanings do not change (Voyager's `projects/webkit/port/mlx/media.mlx` calls `connect`, `openStream`, `writeSome`, `drain`, `setVolume`, `deviceRate`, `closeStream`, `disconnect`; `tool.mlx` the rest). `pulse.mlx` and `pulse_info.mlx` are reached only where `system.hasPulse()`; on brixOS they are not compiled in (their imports sit in a file that has a `.brixos.mlx` twin without them). `devices.mlx`'s `/dev/snd` and `/proc/asound` listing is Linux's; the brixOS side lists nothing until task 9. Where the transport backend lacks something both need, it gets it in both `backend.mlx` and `backend.brixos.mlx`, not a Linux call in a branch.

- [ ] **Step 1:** Baseline: `tools/check_audio.sh`; expected: its closing ok line. Record the number of `ok` lines.
- [ ] **Step 2:** `std/src/audio.mlx` onto the transport. Compile the two users for both systems: `mlx-out/bin/compiler/mlx4 projects/desktop/audio/tool.mlx -o OUT` and with `--target=x86_64-brixos`; expected: both compile. `tools/check_audio.sh`; expected: same count. Commit: "std.audio: its channel through the transport, not std.linux".
- [ ] **Step 3:** resonance onto `dbus.loop` and `system.mlx` (Linux bodies only first). `tools/check_audio.sh`; expected: same count. Commit: "resonance: what it asks of the system in one place".
- [ ] **Step 4:** `system.brixos.mlx` and the build's `brix/resonance`, `brix/mlx-audio`. `./mlx build brix/resonance brix/mlx-audio`; expected exit 0. Then show that no Linux call is left in what brixOS runs: `grep -n 'linux\.' std/src/audio.mlx` → nothing; for resonance, the symbols `brix/resonance` reaches (`mlx-codemap reach` of the program) hold none of `std/bootstrap/os/linux/*`'s functions; say in the report how you showed it.
- [ ] **Step 5:** `tools/check_audio.sh` once more (same count), then `tools/check_brix_live.sh` (it runs synapse and std.ipc on brixOS: the transport must not have regressed); expected: passes as on the base. Commit: "resonance and mlx-audio build for brixOS on the native interface".

### Task 9: resonance's brixOS output

**Files:**
- Create: `projects/desktop/audio/brixsound.mlx`, `tools/fake_brix_sound.py`
- Modify: `projects/desktop/audio/devices.mlx`, `mixer.mlx`, `state.mlx` (`state.BRIX` beside `state.ALSA`), `system.mlx` / `system.brixos.mlx` (the four calls below), `tool.mlx` only if a label needs it
- Modify: `tools/check_audio.sh` (a part `brix output`)

**Interfaces:**
- Consumes: the node interface of task 2 (`brix.SoundRecord`, `brix.soundRecord`, `STREAM_NOW`, `WRITABLE`, `peer_gone`, `busy`), `dbus.loop.watch`, task 8's `system` files.
- Produces, mirroring `alsa.mlx`'s (`open`, `write`, `close`, `takeWakes`):

```
// brixsound.mlx
pub fn list(out: [*]u8, at: usize, capacity: usize) -> usize                       // "N\tNAME\n" per node present
pub fn open(device: *state.Device, name: []const u8) -> isize                       // "0".."7"; sets the device's rate and encoding from the record; negative: the error (busy among them)
pub fn write(device: *state.Device, bytes: [*]u8, frames: usize) -> usize
pub fn close(device: *state.Device) -> void
pub fn gone(device: *state.Device) -> bool                                          // a write answered peer_gone
pub fn underruns(device: *state.Device) -> u64                                      // from the record
// system.mlx / system.brixos.mlx
pub fn soundOpen(index: u32) -> isize            // brixOS: node_open of /devices/sound/N for writing. Linux: a Unix socket named by MLX_BRIX_SOUND (the check's emulated node), -1 without it
pub fn soundRecord(handle: isize, into: [*]u8) -> bool     // 128 bytes, task 1's layout
pub fn soundWrite(handle: isize, bytes: [*]const u8, length: usize) -> isize   // bytes taken; the two errors as -1 (would block) and -2 (gone)
pub fn soundClose(handle: isize) -> void
```

Decided: output spec strings: `auto` → the saved choice in `audio.conf` if its node is present, else the first node of kind HDMI or DisplayPort, else the first node; `brix:N` names one. The mix's rate becomes the record's rate when it differs from `--rate` (as `alsa.mlx` negotiates); 16-bit frames (`audio.S16`). The handle is watched for WRITABLE; on wake the mixer writes one period, exactly where `mixer.mlx:290` calls `alsa.write`. `gone` → the output closes, the server plays to nobody and `devices.retry` looks every 2 s (it already runs for a held card). `busy` at open → the same retry, STATE says `holder = another program`. STATE's device list comes from `list`, and STATE carries `underruns = N` for the output. The stream's figures an app's clock reads (what `std.audio.deviceRate` and the REQUEST pacing give Voyager) come from this output as they come from ALSA's: the device's rate, and requests paced by what the device took. The Linux body of the four `sound*` calls exists for the check only (the same idea as `alsa.mlx`'s emulated card) and its head says so. `tools/fake_brix_sound.py`: a 128-byte record on connect, then takes frames at the record's pace into a WAV, answers would-block when its 1920-frame ring is full, `--vanish-after MS` closes with the gone answer, `--rate 44100`, `--busy` refuses the open.

- [ ] **Step 1:** Add to `tools/check_audio.sh` the part `brix output`: resonance with `--output brix:0` against the fake; `mlx-audio play` of a 2 s 440 Hz WAV; `tools/check_tone.py` on the fake's WAV (440, 2000); `mlx-audio status` names the output and `underruns = 0`; the fake at 44100 → still 440 Hz and 2 s (Review Focus 4); a float stream at 44100 Hz stereo (what Voyager opens: `mlx-audio play` of a float WAV, or the tool's own option for it) → 440 Hz and its length; `--vanish-after 500` → `mlx-audio status` says the output is gone, and after the fake returns the next `play` is heard within 3 s; `--busy` → status says the holder, and it plays once the fake is restarted without it. Run; expected: the new part fails (no such output).
- [ ] **Step 2:** Implement `brixsound.mlx`, the `system` calls and the branches. Run `tools/check_audio.sh`; expected: all parts ok, the old count plus the new ones.
- [ ] **Step 3:** Compile `brix/resonance` for brixOS (`./mlx build brix/resonance`); expected exit 0, and still no Linux call (task 8's step 4 check).
- [ ] **Step 4:** Commit: "resonance: the brixOS sound output".

---

## The whole way

### Task 10: In the image, and the whole way

Runs in lane server after task 9. There only the output that plays to nobody is in the tree, so only the phase's first part can pass there; its two sound-card parts are run when the driver lanes are merged (task 12).

**Files:**
- Modify: `build.mlx` (inputs of `brix.img`, `brix-lean.img` and the EFI applications: `brix/resonance`, `brix/mlx-audio`, as `brix/synapse` is added at ~1391–1396 and ~1480–1485)
- Create: the service that starts it — find how a session service is started by synapse on brixOS (`projects/desktop/audio/org.mlx.Audio.service.in`, synapse's `--services`, where the image installs such files, how kepler's session names the bus: `projects/desktop/compositor/session_bus.brixos.mlx`) and install MLX Audio's the same way, so that `std.audio.connect`'s `StartServiceByName` starts it on first use
- Modify: `tools/check_brix_audio.sh` (phase `server`), `tools/check_brix_all.sh` (add the check)
- Modify: `projects/desktop/audio/README.md`, `projects/brix/README.md` (a section "Sound")

**Interfaces:**
- Consumes: everything above (all three lanes are merged).

- [ ] **Step 1:** Write phase `server` as three parts on one function that takes the QEMU options, the output's expected name and whether a WAV is written: `server-null` (`-device edu`; the output `none`), `server-usb` (`-device qemu-xhci,id=xhci -audiodev wav,id=snd,path=$work/server-usb.wav -device usb-audio,audiodev=snd,bus=xhci.0`; `USB: …`), `server-hda` (`-device intel-hda -audiodev wav,id=snd,path=$work/server-hda.wav -device hda-output,audiodev=snd`; `Line out`). Each boots to a user's session with its bus (as `tools/check_brix_session.sh` or `check_brix_login.sh` gets one; reuse its steps), with a 2 s 440 Hz WAV in the image (generated by the check into its image's files, as the check adds its other files); `type_line 'mlx-audio status'` → a line naming the output; `type_line 'mlx-audio play /tone.wav'` → returns within 5 s; `mlx-audio status` then shows `underruns = 0`; `stop`; where a WAV is written, `tools/check_tone.py WAV 440 2000`; and no line `^linux call: (resonance|mlx-audio|sound-tone) ` in the serial log. `server` runs the three; a part whose driver is not in the tree (no `usbaudio.mlx`, no `hda.mlx`) prints `skip` and why. Expected now: fails (`mlx-audio: not found`).
- [ ] **Step 2:** Add the programs and the service to the images. `./mlx build brix-lean.img`; expected exit 0.
- [ ] **Step 3:** Run `tools/check_brix_audio.sh`; expected: every phase `ok`, or a `skip` that names a driver or a later task not in the tree. Run it three times; expected: three passes (a failure is diagnosed with superpowers:systematic-debugging, not retried away).
- [ ] **Step 4:** Write the README sections: the interface in five lines with a pointer to the spec, the drivers, `mlx-audio` in brixOS, what is not there (recording, PulseAudio, UAC2), and **the user's test on the real machine**: boot brixOS on the H11 with a monitor on HDMI; the log must hold `hda: controller 21:00.1`, `gpu: sound on … (HDMI): /devices/sound/N`; `mlx-audio status` names `HDMI: <monitor>`; `mlx-audio play /tone.wav` is heard; then the same on DisplayPort; then a mode change in Settings and play again; then a video with sound in Voyager; what to send back when silent (the log lines beginning `hda:`, `gpu: sound`, `gpu: no sound`, and `mlx-audio status`).
- [ ] **Step 5:** Commit: "brixOS: MLX Audio in the image; check_brix_audio.sh".

### Task 11: Voyager is heard

Voyager's media engine (`projects/webkit/port/mlx/media.mlx`, `audioOpen` … `audioDeviceRate`) plays through `std.audio`: a float stream, the file's rate (44100 Hz for the test file), stereo, named "Voyager"; its clock follows what the server took (`projects/webkit/port/platform/graphics/mlx/MediaPlayerPrivateMlx.cpp`, "a stream on MLX Audio" in its trace, `MLX_TRACE_MEDIA=1`). Nothing under `projects/webkit/upstream` changes; the port's own files change only if a step below shows they must.

Dispatched in two parts. **Part one** (at once, in lane Voyager, on the base): the two test files, steps 1–3, and a first look at Voyager in brixOS as the base has it — `tools/brix_voyager_shots.sh` or what it does, with `media.html`: does the page load, does its video play, what does the trace say about sound — written down as a note for part two (`voyager-brix-notes.md` in the plan's workspace: what works, what would stop sound, how long a boot to the page takes, the exact commands). **Part two** (after task 10 is merged into the lane): steps 4–7.

**Files:**
- Create: `projects/voyager/tests/tone.html`, `projects/voyager/tests/tone.mp4`
- Modify: `tools/check_voyager.sh` (a part "a video's sound is heard"), `tools/check_brix_audio.sh` (phase `voyager`)
- Modify: `projects/webkit/PORT.md` ("On brixOS": sound), only what was found

**Interfaces:**
- Consumes: tasks 8–10 (`std.audio` on the transport, resonance in the image, the session's service).
- Produces: `tone.html` sets its title to `tone:playing` when the `playing` event comes and to `tone:ended:N` at `ended`, N the seconds from `playing` to `ended` rounded (as `media.html` does: copy its way). `tone.mp4`: 4 s, 320x240 H.264 baseline at 30 pictures a second, AAC-LC stereo 44100 Hz of a 440 Hz sine at half scale; made once with ffmpeg on the host (the way `hevc.mp4` was made: `git log --follow -- projects/voyager/tests/hevc.mp4` says how) and committed, the command in `tone.html`'s head comment.

- [ ] **Step 1:** Make sure Voyager is built for this branch: `./mlx build libc webkit-mlx-voyager` (the controller may have started it already: do not start a second build beside a running one; wait for it). Expected exit 0.
- [ ] **Step 2:** Linux, the result to compare with: `tools/check_voyager.sh` whole, at 60 Hz as its default is; expected: its closing line, every part `ok` (in part one this is the base's result; task 12 runs it on the merged branch, where it must not be worse). (On the base, one run in 28 failed in the media source page with "the seek ended elsewhere"; that one is known. Any other failure is this branch's until shown otherwise.)
- [ ] **Step 3:** Write the Linux part in `tools/check_voyager.sh`, after the videos' parts: an isolated session bus and resonance as `tools/check_audio.sh` starts them, resonance with `--output file:$work/voyager-mix.wav --no-pulse`; Voyager opens `tone.html` with `MLX_TRACE_MEDIA=1`. It passes when: the log has `voyager: title tone:playing` and `tone:ended:N` with 3 ≤ N ≤ 5; the trace has `a stream on MLX Audio`; `tools/check_tone.py $work/voyager-mix.wav 440 4000` passes. Run; expected: passes on Linux (this path exists today) — if it fails, that is a finding about the base: say so and diagnose with superpowers:systematic-debugging before going on.
- [ ] **Step 4:** Write phase `voyager` of `tools/check_brix_audio.sh` on what `tools/brix_voyager_shots.sh` does to start Voyager in brixOS (the image `mlx-out/bin/brix/brix.img` with Voyager.app, `./mlx build brix`; the desktop session; the launcher; `VOYAGER_TRACE=1 MLX_TRACE_MEDIA=1 JSC_usePollingTraps=true MLX_COMPOSITING=cpu`), with KVM, `-m 6G`, `-device qemu-xhci,id=xhci -audiodev wav,id=snd,path=$work/voyager.wav -device usb-audio,audiodev=snd,bus=xhci.0`, the page and its file served by the check's HTTP server on the host (as `tools/check_brix_webkit.sh` serves files; the guest reaches it at 10.0.2.2). It passes when: the serial log has `voyager: title tone:playing` and `tone:ended:N` with 3 ≤ N ≤ 6; the trace line `media: sound of 44100 Hz, 2 channels: a stream on MLX Audio`; `tools/check_tone.py $work/voyager.wav 440 4000` passes (`--no-holes` left out here: the page loads beside it); no `^linux call: (resonance|mlx-audio) ` line. The phase is skipped with a line saying so when `projects/webkit/upstream` or `/dev/kvm` is missing. Run; expected at first: it fails or passes — either way record what the log says.
- [ ] **Step 5:** If it fails: find the cause with superpowers:systematic-debugging (the layers: Voyager's `audioOpen` → `std.audio.connect` → the session bus → the service's start → resonance's stream → the node → the driver; each has a log line or a status to look at) and correct it where it is — in `std.audio`, resonance or the session's setup, with a test in `tools/check_audio.sh` or `tools/check_brix_audio.sh` that fails before and passes after. Run the phase until it passes twice in a row.
- [ ] **Step 6:** Picture and sound together, on Linux: the lag the base's `mse.html` part measures stays under its limit with the branch's resonance and `std.audio` (that part of `tools/check_voyager.sh` passed in step 2: name its figure in the report).
- [ ] **Step 7:** `projects/webkit/PORT.md`, "On brixOS": three to six lines on sound (what plays, through what, what the check shows). Commit: "Voyager's sound on brixOS: a video is heard through MLX Audio; the checks".

### Task 12: Together

- [ ] **Step 1:** With everything merged on `brix-audio`: `./mlx build` and `./mlx build libc webkit-mlx-voyager brix`; expected exit 0.
- [ ] **Step 2:** One at a time where they boot more than 2 GB, in parallel otherwise: `tools/check_bootstrap.sh`, `tests/run_std_modules.sh`, `tools/check_audio.sh`, `tools/check_brix_audio.sh` (all phases; none may skip but `voyager` when its preconditions are missing), `tools/check_brix_usb.sh`, `tools/check_brix_displays.sh`, `tools/check_brix_modes.sh`, `tools/check_brix_session.sh`, `tools/check_brix_live.sh`, `tools/check_voyager.sh`. Expected: each passes; `run_std_modules.sh` has no failure that the base (`a19526bbb`) did not have.
- [ ] **Step 3:** `mlx-out/bin/mlx-codemap layers` and `cycles`; expected: no new violation. `mlx-codemap unused` restricted to the new files; expected: nothing but test-only `seedForTest`.
- [ ] **Step 4:** The whole-branch review against the spec (superpowers:requesting-code-review); fix what is real.
- [ ] **Step 5:** Report to the user: what passed with its output, that the Radeon path is **not run on hardware**, and the README's test list for them.
