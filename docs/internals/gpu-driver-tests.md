# The GPU driver's tests

brixOS drives one family of graphics cards itself: the AMD Radeon RX 580
(Polaris 10). The kernel's part is `projects/brix/kernel/gpu*.mlx` and the
files beside it that those rest on (`atom.mlx`, `edid.mlx`,
`displays.mlx`, `display_modes.mlx`); the Vulkan driver with its shader
compiler is `projects/brix/vulkan`; `std.gpucard` reads what the kernel
says of a card, and `std.gpu` is the library programs work on pixels with,
over Vulkan. How the driver works is told in
[`projects/brix/README.md`](../../projects/brix/README.md) and at the head
of each file. This page says what the tests hold: which behaviour each one
would show broken.

No test here touches a real card. Nearly all import the driver's own files,
built for the host. Where the kernel's part needs a card it is lent one that
is a table: registers by number, a clock that is the test's, and a list of
every write in order. The Vulkan driver gets the host's card,
`projects/brix/vulkan/card_host.mlx`, which runs its command streams on the
processor. Three things follow from that:

- **The expected sequence is written out twice.** Linux 6.6's display core
  and amdgpu are what the driver follows, and a test has the words worked
  out from those sources by itself, not taken from the file it tests. The
  register numbers are held against Linux's headers by
  [`tools/check_gpu_registers.py`](../../tools/check_gpu_registers.py).
- **Everything can be made to fail.** Many of these tests repeat a sequence
  with one write that does not hold, one state that does not come or one
  table that stops, at every step in turn, and ask that the state of before
  is back, or that the log says it is not known to be.
- **A model is not the card.** What is proven is that the driver does what
  Linux's code does, and that it is right on a card that behaves as that
  code counts on. Whether a card does is nothing a test here can say.

They are run by `tests/run_std_modules.sh`, from the repository's root: some
read the spec, the firmware files or the pinned register headers from there.
Most print the driver's log of every case when they are given an argument,
which is the quickest way to see what a failing one was doing.

## What is read at boot

Before anything is written the kernel reads what the firmware left, and
works out how far this boot goes.

- `tests/476_boot_displays_runtime.mlx`: the list of displays out of the
  boot information, as the EFI loader or a Multiboot loader fills it.
  Records that are no picture's, or that name an earlier display's memory
  again, are left out and counted, and one display is chosen as the main
  one: the one `settings/display` names, else the one whose monitor names
  the largest mode, else the largest picture, else the firmware's first.
- `tests/452_gpu_display_readout_runtime.mlx`: the display controller as the
  firmware left it (timing, surface, viewport, scaler, encoder, clock). It
  tells a small picture that the card scales onto the monitor's timing from
  one that is sent as it is, concludes nothing from states that do not fit
  together, and reads no register whose reading changes something.
- `tests/482_display_choice_runtime.mlx`: what the driver does with the
  display at this boot. The key held while the machine starts comes first,
  then the one the machine remembers, then the image's `settings/gpu`, then
  the monitor's own mode; every combination is compared with the rules
  written out a second time. The EFI loader's own part, the text
  `brix-image` puts at the application's entry, runs here too, against a
  firmware that may lack its keyboard, its waiting or its variable store.
- `tests/493_gpu_engines_found_runtime.mlx`: the first look at the card's
  engines (step S0) and the stage a boot goes to. Only the digits 0 to 8 are
  stages, and the stages run by themselves only where a loader read a
  keyboard; S0 writes three index words and puts them back; a card left
  running by an earlier start is said at stage 0 and halted, by registers
  alone, from stage 1 on.

The register numbers the driver names its registers by are generated, and
two tests keep them so. `tests/519_gpu_registers_runtime.mlx` reads Linux's
headers and Mesa's register database with a parser of its own and holds
every constant, field and enum value of
[`projects/brix/registers`](../../projects/brix/registers/README.md) against
them, naming the places where the two sources differ.
`tests/520_gpu_registers_check_runtime.mlx` holds the generator's `--check`
to its purpose: an input that is not the pinned one, a module changed by
hand, one that is missing or no longer made, and a name no header has are
each found and named.

## The monitor's word: EDID and modes

- `tests/459_edid_timing_runtime.mlx`: the monitor's own timing out of its
  EDID, whether it stands in the base block, in a CTA-861 extension or in a
  DisplayID one. Of several rates at the monitor's size the least demanding
  is taken; a wrong checksum, an interlaced or stereo timing, or a
  descriptor whose numbers are no timing gives none.
- `tests/489_display_modes_runtime.mlx`: every mode a monitor offers,
  written out or only named by a bit or a code, once each and the largest
  first; and a mode changed while the system runs. A change is pending until
  it is confirmed, the kernel takes it back once when the time runs out, a
  second request meanwhile is refused, and what is remembered for the next
  boots is one line a display.

## The ROM's tables

Where Linux runs small programs out of the card's own video BIOS, so does
the kernel. What that rests on is held here, before a mode set uses it.

- `tests/472_atom_interpreter_runtime.mlx`: the interpreter of those
  programs, on tables assembled by hand a byte at a time: every one of the
  126 opcodes, every kind of source and destination, every part of a word.
  What must stop a run stops it and says where: an unknown opcode, a read
  outside the ROM, a jump out of it, a table that calls itself, a loop
  without an end, a write through hands that may only read.
- `tests/473_gpu_rom_runtime.mlx`: the ROM found and read, from the
  firmware's ACPI table, the PCI expansion ROM or the card's ROM registers,
  in that order, with every word written on the way put back. Damaged ROMs
  (a wrong checksum, lists that are too short, pointers outside the image,
  records without an end) are held to what can still be trusted of them.

`tools/check_atom_reference.sh` compares the same interpreter with Linux's
own `atom.c` on generated tables.

## Setting a mode

A mode set is a plan first, every word worked out beforehand, and then its
carrying out with each write read back.

- `tests/460_gpu_mode_set_runtime.mlx`: both plans made of registers alone,
  word for word and in order: the firmware's scaled picture replaced on a
  timing that already runs, and a new timing on a DisplayPort link that has
  room for it. A boot that keeps the firmware's picture writes nothing, and
  after a failure at any write or wait every register holds what it held.
- `tests/511_gpu_review_items_runtime.mlx`: four mistakes a review found,
  each with a case that fails without its correction. The way back asks for
  the display clock 10 kHz above what it reads, so that the ROM's table
  finds the firmware's divider again; a raised clock is judged by its
  divider; a confirmation that comes too late is answered `not_found`; a
  remembered mode is said to be forgotten only when the file was written.

### TMDS: HDMI and DVI

- `tests/474_gpu_tmds_sequence_runtime.mlx`: the whole change on a TMDS
  output, every register write and every run of a ROM table with its
  parameters in one order; then a failure at every step, with the
  firmware's timing and clock told to the tables again. A way back that is
  not known to have worked is never reported as one that did.
- `tests/475_gpu_tmds_blocks_runtime.mlx`: the parameter blocks byte for
  byte, the AVI info frame and its checksum, the timing and the signalling
  (DVI or HDMI) chosen within the link's, the connector's and the monitor's
  limits, and every reason for no plan, each with its line and no write.
- `tests/490_gpu_mode_change_runtime.mlx`: another mode while the system
  runs. It makes the same writes as a boot's mode set, puts the picture in
  two places in turn so that repeated changes do not walk through the
  card's memory, holds every other processor before the first write and lets
  it go on every path, and plans from what the card runs at that moment.

### DisplayPort

- `tests/481_gpu_dp_link_runtime.mlx`: the pieces under a link: an AUX
  transaction's register words, the tries of an access against a monitor
  that puts off, answers short or not at all, the EDID through the channel's
  I2C bridge, the arithmetic of rates, lanes and drives, and every reason a
  monitor is not one to train.
- `tests/480_gpu_dp_sequence_runtime.mlx`: the link taken down and trained by
  the driver, with register writes, table runs and AUX transactions held in
  one order. A link that has room is kept; a training that fails is tried
  four times and then the firmware's own link is brought back; the choice
  that only asks the monitor writes nothing but the AUX channel's own words.
- `tests/499_gpu_dp_clock_runtime.mlx`: the display clock raised before a
  DisplayPort mode that needs more than the firmware set, by two runs of the
  ROM's table, and the reference the stream's clock is made from checked
  before the output is touched. A smaller mode that fits raises nothing, and
  a reference clock the table moves for good is not said to be back.
- `tests/513_gpu_dp_fallback_runtime.mlx`: a failed training falls back
  through rates and lanes by Linux's rule, within a bound. The plan is made
  again when the link that remains does not carry the timing, and a monitor
  plugged in anew has its link set from its own registers, not from the last
  monitor's.
- `tests/514_gpu_dp_adapter_runtime.mlx`: a passive adapter behind a
  DisplayPort connector, found over the DDC line and driven as TMDS within
  the adapter's clock, while an active converter is named and left alone;
  the controller's clock source switched when the ROM's table did not switch
  it; the short pulse's bytes read from the place the monitor's DisplayPort
  version has them.

## Hot plug, and the monitor followed

- `tests/483_gpu_plug_detect_runtime.mlx`: which connector the monitor is
  on, from the hot plug lines alone and without a single write. An output
  whose line says for certain that nothing is there is not given a mode;
  over time every change is said once, and a pulse shorter than Linux's
  filters is not said at all.
- `tests/484_gpu_ddc_edid_runtime.mlx`: a monitor's EDID read over a DDC line
  with the card's I2C engine, at boot in one go and while the system runs a
  piece a tick. Every word of the engine and of the pins is put back,
  whatever it held; a missing acknowledge, a busy engine and a block with a
  wrong sum are tried again within a bound.
- `tests/486_gpu_switch_plan_runtime.mlx`: the plan that brings the picture
  to another output: which front end, back end and PLL it gets when others
  are taken, the old PLL powered down, and every refusal. For the output the
  picture is on already it is the plain mode set, step for step.
- `tests/485_gpu_switch_runtime.mlx`: the monitor followed between HDMI and
  DVI outputs, at boot and when the cable is moved. The same monitor back on
  its output writes nothing, a second monitor or one of another size is said
  and not driven, a failed move goes back and is given up after three tries.
- `tests/510_gpu_dp_switch_runtime.mlx`: the same with a DisplayPort output at
  either end. A long pulse of its hot plug line is a plug or an unplug; a
  short one, or the look every 2 s, trains a lost link again, once, and then
  leaves it until the monitor asks.
- `tests/498_gpu_together_runtime.mlx`: mode changes, hot plug, EDID readings
  and moves meeting each other, as the running kernel puts them together.
  Only one of them has the display at a time: a pending mode is taken back
  before a move is decided, a request during a move answers busy, an EDID
  reading under way is let end before the first write.

## The engines

The way from a card that shows a picture to one that takes commands is a
row of stages (`projects/brix/engine_choice.mlx`), each with a self-test,
one line in the log and a way back. The tests take one to three steps each,
on a card the stages before them have brought up; only the last one runs
them all. They hold that no register
of the display's is written, but for the address words of stage 6, and that
a step that fails leaves the registers as they were or the engines halted.

- **Memory and interrupts, stages 1 and 2.**
  `tests/494_gpu_engines_memory_runtime.mlx` holds the aperture's division
  between display and driver, the GART turned on in Linux's order, and the
  interrupt ring. The host path's 160 surface words are cleared as Linux
  clears them; when the picture or the processor's way to the card's memory
  is not the same afterwards, they are written back and the step is refused.
- **Firmware, stage 3.** `tests/500_gpu_engines_firmware_runtime.mlx` holds
  the upload and the start of the card's controller (the SMC), Linux's
  default voltage and clock levels in its table, and the loading of the
  engines' firmware through it. The engines are halted again afterwards; a
  failure puts back every level written and holds the SMC in reset.
- **Copy engines, stage 4.** `tests/501_gpu_engines_copy_runtime.mlx` holds
  one engine started by register, then both by doorbell, with their packets
  word for word, and a fill and two copies checked by the processor. An
  engine is not let run by a way back, nor on a write pointer left from
  before.
- **Graphics block, stage 5.**
  `tests/504_gpu_engines_graphics_block_runtime.mlx` holds the block's
  settings per shader engine and per address space, each read back under the
  selector it was written under, and the start of its RLC. When a copy
  engine did not read its ring, the block is started first and the engine
  tried once more.
- **Compute ring, stage 5.** `tests/505_gpu_engines_compute_ring_runtime.mlx`
  holds the kernel's own queue and compute ring 0: descriptors field by
  field, the first submissions word for word, a first indirect buffer with
  its fence and its interrupt, and the way down through the same queue. It
  holds the heat watch as well: no new work at 85 C, every ring stopped at
  95 C.
- **Graphics ring, stage 6.**
  `tests/506_gpu_engines_graphics_ring_runtime.mlx` holds the ring's start
  with its first submission of 916 words, the clear state in it, the ring
  test and an indirect buffer. The two address words on the picture's way are
  written only where they differ, and put back when the picture minds.
- **Address spaces, stage 7.**
  `tests/507_gpu_engines_address_space_runtime.mlx` holds a program's own
  address space: table entries bit for bit, the switch and the flush in
  front of a submission, and a fault told to the context that caused it and
  to no later one. A space is not given back while a ring may still work in
  it.
- **The stages asked for by the system.**
  `tests/540_gpu_engines_later_runtime.mlx` holds a boot without a digit: the
  kernel's start runs step S0 alone, and the first process's request then
  runs the stages write for write as a boot with a digit does, once, with
  the other processors held still and let go whatever happens. A second
  request answers how the stages stand and runs nothing.

## Clocks and power

Stage 8 raises the engine clock from the level the firmware left, by the
card's own PowerPlay table.

- `tests/543_gpu_engines_power_runtime.mlx`: the levels and voltages read
  from the table and worked out by the ROM's own programs, the messages to
  the SMC in Linux's order, and every refusal undone until the card is word
  for word as it was. The guard on the card's temperature lowers the clock
  at its limit and raises it again ten degrees below, counting a level only
  once the clock read is that level's.
  The same test holds the memory clock's switch, on a card whose SMC model
  takes the messages for it and moves the memory clock itself: the whole way
  up in its order with every word as it is when a message comes, each message
  refused and unanswered in turn, each word that does not keep, a clock that
  does not come, comes late or is another one, frames that stop or come
  slower, an underflow, a sequencer that stops, card memory that reads
  otherwise; the timer's tick taking it back after 30 seconds, at once when
  the picture stops, and at the guard's limit; a mode's change, a display's
  mode, the machine going down, and a start that finds the memory's levels
  on. Each ends with every register and word as before, or, where the clock
  does not come down, with all it runs by in place. Last a boot that is
  asked for it by a setting, with the mark it leaves and takes away.
- `tests/544_gpu_power_memory_runtime.mlx`: the memory clock's side by
  itself: the hands that record what a ROM table would write and make no
  write, following the memory sequencer's index and data; the own timings of
  all levels put together, with each refusal; the table's two requests, and
  the display's gap with each bound that refuses it.

The display clock is another matter: `tests/499_gpu_dp_clock_runtime.mlx`
and `tests/511_gpu_review_items_runtime.mlx`, above.

## The calls programs make

A program opens `/devices/gpu0` to write and has a context: an address space
and a place in the rings' work. Six native calls work on it, 80 to 85
(`gpu_memory`, `gpu_memory_of`, `gpu_map`, `gpu_unmap`, `gpu_submit`,
`gpu_fence`), as
[`spec/04-stdlib/os/brix.xml`](../../spec/04-stdlib/os/brix.xml) has them.

### The record and the calls

- `tests/502_gpu_card_interface_runtime.mlx`: the card's record, whose
  offsets are read from the spec's text: the kernel's encoder and
  `std.gpucard` agree on every field of every part, a longer record of a
  later kernel is read as far as it is known, and each call on something that
  is no context, or no handle any more, has its own refusal.
- `tests/540_gpucard_work_runtime.mlx`: `std.gpucard`'s reading of the card's
  work now, on bytes written by hand, and the load between two looks in
  thousandths: 0 when a clock did not advance or went back, never more than
  1000.
- `tests/517_gpu_calls_runtime.mlx`: the calls served, end to end. A stream is
  copied and checked, and the copy is what runs, so words changed after the
  call change nothing; memory is freed only when the ring has passed the work
  that could touch it; a fault loses the context that caused it alone. The
  limits a process has, the order of the ring's work with the display's
  first, the display's picture given as memory to one context, and the
  figures of the card's work are held here too. A submit there is no room
  for is told busy at once, the display's as well: the program sleeps on its
  own fences (test 939), never the kernel with its lock held.
- `tests/946_kernel_card_numbers_runtime.mlx`: the same calls with sizes,
  offsets, addresses and counts at the ends of 31, 32, 63 and 64 bits:
  refused or right, with nothing left behind. Two processors whose clocks are
  a little apart make no time that goes round below zero.

### What a stream may hold

`tests/860_gpu_stream_runtime.mlx` tests the kernel's check of a command
stream alone. A draw's and a dispatch's stream as the Vulkan driver writes
them pass; every opcode with every short count, every register of the three
blocks and every bit of each is tried, and only what the check's table names
gets through. So an indirect buffer, a register beside a program's own, a
shader with privileges, or a draw before its state is refused, and random
words never lead the check past the stream's end.

### The graphics ring

- `tests/863_gpu_graphics_offer_runtime.mlx`: when programs are offered the
  graphics ring at all. The kernel's own first work there has to do what it
  should, and `/system/settings/graphics-ring` must not say `off`; otherwise
  one line says why, the record lists no such ring, and compute ring 0 is
  served all the same.
- `tests/861_gpu_graphics_ring_calls_runtime.mlx`: programs' draws there.
  Every submit begins from the kernel's words for a clean state, one compute
  unit of every shader array is kept from the draws, a context's submits keep
  their order over both rings, and the display's work goes first. A refused
  stream runs nothing, and the log names its packet.
- `tests/862_gpu_graphics_hang_runtime.mlx`: work that never ends. The waves
  of the submit the ring stands in are ended by its address space's number,
  after five seconds on the graphics ring (two when the display's work stands
  behind the draw) and ten on compute ring 0, and that context alone is
  lost. A graphics ring that does not go on by it stays down
  until the next boot while compute ring 0 works on; when it is compute ring
  0 that cannot be freed, no ring is offered any more.

### The Vulkan driver on those calls

`tests/518_gpu_calls_driver_runtime.mlx` puts the Vulkan driver on the
kernel's own code. It holds the contract between the two word for word, the
device made with its self-test run through the kernel's checks, a device lost
to a hang, one lost to a fault while another goes on, the display's picture
as memory of a device, and the compositor's choice at its start between the
card and the processor.

## The shader encoder

The Vulkan driver compiles SPIR-V to the card's instructions
([`projects/brix/vulkan/README.md`](../../projects/brix/vulkan/README.md)).
What the compiler makes is proven as words, not as its own records.

- `tests/495_gcn_encoding_runtime.mlx`: instructions of every format against
  the words LLVM's assembler gives for this generation, recorded in the test
  as numbers. All 946 instructions of the table encode, and their words
  decode back to them, but for one of the two that share a number; an operand
  the format has no room for is refused.
- `tests/496_gcn_interpreter_runtime.mlx`: the interpreter that runs such
  words on the host: each instruction's effect, flags and lanes that are off.
  It stops, and says where, at a rule of the hardware that is broken (a
  loaded register read before its wait, a wait state too few, a second scalar
  value on the constant bus), at an instruction it does not model, and at a
  result that no source gives.
- `tests/542_gcn_constant_division_runtime.mlx`: division by a constant as a
  multiplication and a shift, exact for the dividends where an error would
  show first and for a wide spread of others, signed and unsigned, with no
  reciprocal and no float conversion in the compiled kernel.
- `tests/543_gcn_repeated_work_runtime.mlx`: work a kernel writes twice done
  once, counted in the compiled words. What differs in one thing stays apart,
  a load after a store is made again, and a value made on one side of an `if`
  is not taken for the other side's.

## gpucheck

`gpucheck` (`projects/brix/tools/gpucheck`) is the program that says on a
machine whether its card computes and draws as the processor does. Its work
runs in two tests, on the host's card.

- `tests/524_gpucheck_runtime.mlx`: `std.gpu`'s kernels in nine cases, every
  word against the processor's. A card whose reciprocal is a little low fails
  the divider alone; one that refuses the divider's work loses the device
  there, and no case after it is run; a machine without a compute ring or
  without a card gets one line that says so.
- `tests/864_gpucheck_graphics_runtime.mlx`: `gpucheck graphics`, seven
  pictures drawn through the Vulkan driver and the kernel's own calls, every
  pixel against the processor's. A picture whose waves the kernel had to end
  costs itself only; after a hang that leaves the ring down, the pictures
  still to come are said not to be drawn. A card that draws nothing, or
  offers no graphics ring, ends with status 1.

## The models in tests/support

A model answers as Linux's code counts on, and what it can be made to do
wrong is a variable of its own, set by the test. The ROMs are made in memory
by the tests, not read from a card; the firmware files the engines' models
load are the ones the kernel ships. The models are built on one another.

**The ROM.** `tests/support/atom_rom.mlx` makes a small video BIOS in memory
out of the command and data tables a test puts in, with its length and its
checksum. `tests/support/atom_card.mlx` is the plain card under the
interpreter's test, and has a twin in C (`tools/atom_reference/reference.c`)
for Linux's interpreter. `tests/support/power_rom.mlx` adds what stage 8
reads, a PowerPlay table, voltages and pins, every number of it invented.

**The firmware.** `tests/support/choice_firmware.mlx` is a UEFI firmware as a
table: the loader's part is entered as an application is, and each service
gives the test's answer and writes down how it was called, the stack's
alignment included.

**The display.**

- `tests/support/tmds_card.mlx`: the display's registers, a frame counter
  that runs by the timing and the clock set, and ROM tables that write their
  parameters into the list of writes, so that a table's run stands there at
  its place.
- `tests/support/plug_card.mlx`: the hot plug lines and the I2C engine, with
  an EDID memory or nothing behind each of the six DDC lines.
- `tests/support/switch_card.mlx`: those two as one card with one clock and
  five connectors, two DisplayPort, two HDMI and a DVI.
- `tests/support/dp_monitor.mlx`: an AUX channel and the monitor behind it,
  with its registers, its EDID and lanes that lock or do not by what the card
  sends.
- `tests/support/dpswitch_card.mlx`: the five connectors with that monitor
  on one of the two DisplayPort ones, or on none.
- `tests/support/dp_world.mlx`: the kernel's side around that card, the boot
  and the timer's ticks, for the fallback's and the adapter's tests.

**The engines.** The first three are each the one before and what the next
stages need on top; the fourth stands beside the third, which asks it for
every word a buffer in a program's address space reads or writes:

- `tests/support/engine_card.mlx`: the registers, the aperture and the memory
  beyond it, the interrupt ring, and the state a started card is in.
- `tests/support/smc_card.mlx`: the SMC with its RAM, its messages and its
  loading of firmware, and the two copy engines running their packets.
- `tests/support/mec_card.mlx`: the graphics block by shader engine and by
  queue, and the compute and graphics processors carrying out packets.
- `tests/support/vm_card.mlx`: the memory controller's side of address spaces
  1 to 15: translations that are seen only after a flush, and faults with
  their interrupt entries.

**The programs' side.** `tests/support/rings_card.mlx` brings that card
through stages 0 to 7 by the kernel's code and serves the calls on both
rings; a test marks each buffer, and can say that its shader never ends.
`tests/support/calls_card.mlx` answers the Vulkan driver's card interface
with the kernel's own code and lets the Vulkan host card's engine run the
programs' buffers; the compositor's and the canvas's card tests use it too.
