# brixOS kernel

The start of brixOS's kernel, written in Mlx and built by the repository's
own toolchain (mlx4, mlx-ld; no third-party compiler, linker or library).
brixOS is the Stage 4 target of AGENT_IMPLEMENTATION.md; its normative
requirements are spec/04-stdlib/os/brix.xml:

- native first: its own handles, waits, memory maps, processes and IPC;
- std.posix translates the POSIX semantics programs need onto them;
- a Wayland-capable byte-stream transport with handle passing, shared
  memory export/import and poll/wait integration, so that std.wayland's
  public API stays the same on Linux, BSD and brixOS.

## What runs

brixOS boots in QEMU (`-kernel`, Multiboot), says itself on the serial
line and starts impulse as its first process (the init below: it runs
flux on the serial line and, on a display, the boot screen and then
the virtual console), the programs of its boot archive (the coreutils)
as processes of their own, on a file system in memory with brixOS's own
layout and copy on write:

    ./mlx build brix           # also mlx-out/bin/brix/disk.img (64 MiB)
    qemu-system-x86_64 -m 1G -cpu max -display none -serial stdio \
        -kernel mlx-out/bin/brix/brix.img \
        -drive file=mlx-out/bin/brix/disk.img,format=raw,if=virtio
    tools/check_brix.sh        # the same, typed at, checked

(brix.img carries Voyager.app where WebKit's tree is: its archive lies
from 144 MiB to about 310, so 1 GiB leaves some 700 MiB to the system,
and Voyager takes 1.4 GiB more by its start page; brix-lean.img beside
it is the image without the browser, 36 MiB, that boots in 256 MiB.)

With `-smp N`, the kernel finds the processors in ACPI's MADT
(kernel/processors.mlx reads its local APIC and x2APIC entries) and
starts every one the firmware lists as on, however many: a 64-core
machine runs 64, a board with two large processors up to
Memory.MAX_CPUS (256; x2APIC ids beyond 255 too, the local APICs put
into x2APIC mode where the firmware left them in the other). Processors
listed as off are not started; they are counted, each once, and of them
those the firmware may bring on later by the rule Linux has (tables of
ACPI 6.3 or later, by the FADT's version: the ones marked "online
capable"; older tables: every one under a hypervisor, none on a machine
itself, where "off" means unusable). /system/settings/processors (a
number) lets fewer run, and so does a machine with little memory for its
processors: what the others take of the frames' memory (their trap
stacks, their arenas past the region, their entries of the process and
thread tables) is half of what is free at most, the rest is the
programs' (128 processors on 176 MiB: 54 run, "smp: memory for 53 more
processors only"; 57 before the thread table, step 4 of
docs/internals/threads/SMART-THREADS.md, which budgets 15 thread slots
a further processor). What each one
needs is made at boot for the processors found (kernel/smp.mlx): a trap
stack of 64 pages with a page above it for its block (layout.PerCpu:
trap stack, arena, number; the kernel's GS base) and its TSS, a TSS
descriptor in a GDT the kernel makes for all of them (the blob's GDTR64
points at it), and its share of the aggregate arena (mlx4's r14 and
r15, the kernel's 32 MiB at 112 MiB: the first processor keeps the first
4 MiB the boot runs in, the others divide the rest, 4 MiB each up to
eight, 512 KiB at least, those past what the region holds at that from
the frames: at 256 processors 56 shares in the region and 199 of the
frames; a system call takes a few KiB of it). The others are started at
once (INIT to each, then two startup IPIs naming the trampoline's page,
image/ap.mlx): they reach long mode on the boot page tables, say their
local APIC id and take a number each (the trampoline's counter, which
the kernel closes after a second: one that never answers holds up
nothing, is said in the log, and one that comes later halts there; one
that was counted and is held up before it says its id is waited for as
long again, runs all the same, and is sent no interrupt until it has
said it in the kernel), go
on in the blob's code64 with their block's address (the kernel's GDT
and IDT, their TSS, their block) and come into the kernel at brix_ap
("brixOS: smp: 4 processors listed, 4 running", "brixOS: processor 1
runs"; tools/check_brix_smp.sh with four, check_brix_smp_many.sh with 8,
16 and 65, each one busy, and its short boots: processors listed as off
and a system told to run two, processors without CPUID's leaf 0xB, 128
processors on 176 MiB). With 64: 63 trap stacks and blocks (16 MiB),
seven arenas of the frames (3.5 MiB) and a process table of 142
(Scheduler.LEAST + PER_PROCESSOR for each further processor) and one for
every 4 MiB free at the boot, 240 at most (Scheduler.moreFor: 256
processes with one processor and 1 GiB, 270 with eight; 766 at most,
std.os.brix.PROCESSES_MOST: what a reader of process_list has room for),
and beside it a thread table of 1,201 (thread.Threads: 256 and 15 for
each further processor) and the first threads of the processes memory
added. A walk over the processes ends at the highest place in use
(Scheduler.top), not at the table's end. An idle
processor, which stays in the kernel, releases each round of its loop's
arena (Scheduler.switchTo: smp.arenaMark, arenaRelease). Programs learn
the count from system_info (std.os.processorCount; `nproc`, and `nproc
--all` the processors listed; the kernel's Linux layer answers
sched_getaffinity with the same processors, mlxlibc's own answer for a C
program is still one: Next), and system_info has each
processor's time running programs after its record (sysinfo:
"processors listed: 64; 0 more the firmware may bring on", "processors
that ran programs: 64 of 64"). std.build runs as many jobs as there are
processors, 48 at most on brixOS (a job is one of the runner's 64
handles).

The kernel runs on one processor at a time: every entry (brix_trap,
brix_ap) takes the kernel lock (smp.mlx; an interrupt while the kernel
waits on the same processor takes it again) and lets it go on the way
back to user mode or while the processor idles (on the boot page
tables, halted until an interrupt). The processes run beside each
other: a ready process is taken by whichever processor looks first (a
running one by none other: State.running), with its registers, SSE
state, page tables and FS base; a processor keeps its own current
process. The first processor's time slices come from the PIT, the
others' from their local APIC timers (vector 0xF0, calibrated against
the clock at boot); the PIC's interrupts (the serial line, the disks)
reach the first one only, so another processor polls a disk request.
On the way out of the kernel a processor that leaves a process runnable
(ready, or a blocked one whose wait is over) while another idles wakes
that one with an IPI (Vector.WAKE), one for each such process beyond
those a processor was woken for already (smp.waking: 63 idle ones are
not woken one after the other for one process); which idle is a set of
256 bits (processors.Mask), looked through a word at a time. An idle
processor other than the first stops its timer (it is woken by the IPI),
but for one: the next wait's deadline, however far, is one idle
processor's to wake for, its timer set to fire once then (a second away
at most: it looks and sets it again); when that one is given work,
another idle one is woken to take the deadline over. A wait so ends at
its deadline also while the first processor runs a program (which looks
at the waits at its slice's end only). A time
slice's end on a processor while no process waits for one (smp's hint,
worked out after every slice's end and after every entry while it says
nothing waits, where more than one processor runs) is taken without the
kernel's lock: the process goes on,
and 63 busy processors do not queue for the kernel a hundred times a
second each; a processor that waits for the lock for such a tick leaves
the queue when the hint turns. The hint says "something" also while a
running process has an event or a signal to take (as the way back from
the kernel gives them: a fault sent to a program with std.crash's
report waits in the program's own queue), so its processor's next tick
gives it. While a processor idles, a slice's end
does not take a waiting process from it (no musical chairs). A process ending or the shell restarting on one
processor leaves the processes running on others alone (they end as
usual).

or from UEFI (OVMF's firmware in QEMU; on a machine, the same file as
EFI/BOOT/BOOTX64.EFI on a FAT partition):

    qemu-system-x86_64 -m 1G -cpu max -display none -serial stdio \
        -bios /usr/share/ovmf/OVMF.fd \
        -drive format=raw,file=fat:rw:mlx-out/bin/brix/esp
    tools/check_brix_efi.sh    # the same, checked

brix-image writes an EFI application when its output ends in .efi
(image/efi.mlx): a PE32+ file with the Multiboot image in it and a
loader in front that does a Multiboot loader's part (the UEFI memory map
passed through as a Multiboot memory map, so the kernel maps all of RAM,
the ranges above the hole and above 4 GiB included; the display's
framebuffer from the Graphics Output Protocol into the boot info,
ExitBootServices, out of long mode, the image to 1 MiB, the blob's
entry). Its first act is to read the key that chooses what the GPU's
driver does with the display at this boot ("One image, and the choice
at boot" below). The kernel's console
stays the serial line; the screen is mlx-console's (below).

    brixOS: kernel at 0x200000, 292 KiB
    brixOS: 511 MiB (415 free), 2076 MHz
    root@brix:~# seq 3 | sort -r | tr "\n" " "; echo
    3 2 1

The programs in the image are built for brixOS (`--target=x86_64-brixos`,
into mlx-out/bin/brix): `@import("builtin").os` is `brixos` in them, so a
program asks at compile time which system it is for (`uname -o` says
brixOS), and std picks its `X.brixos.mlx` files (std.platform). They
still call the kernel by Linux's system call numbers.
    root@brix:~# ls /
    devices  system  temporary  users
    root@brix:~# cd /temporary; cat /system/programs/flux > a
    root@brix:/temporary# stat -f -c "%f free" .; cp a b; stat -f -c "%f free" .
    37627 free
    37617 free

## The live medium (brixos.iso)

`./mlx build brix` (or `./mlx build brix-iso` for these alone) also makes
mlx-out/bin/brix/brixos.iso, the system as a live ISO image: everything
is in EFI/BOOT/BOOTX64.EFI (the loader, the kernel and the boot archive
with the desktop, its apps and Voyager.app), so brixOS needs nothing
more of the medium once it started. brixos-lean.iso is the same without
Voyager (from esp-lean). Today 175 MiB and 39 MiB. Each is
brix-image --iso (image/iso.mlx, image/fat.mlx) written from its EFI
application again whenever that changed; it takes under a second.

On a USB stick: write the image to the whole stick, not to a partition
of it (everything on the stick is lost; `lsblk` names the stick):

    sudo dd if=mlx-out/bin/brix/brixos.iso of=/dev/sdX bs=4M conv=fsync status=progress

(macOS: `of=/dev/rdiskN bs=4m`; on Windows a writer in its "DD image"
mode, Rufus or balenaEtcher.) Then start the machine from the stick in
its UEFI boot menu. In a virtual machine, as a CD:

    qemu-system-x86_64 -machine q35 -m 4G -cpu max -serial stdio \
        -bios /usr/share/ovmf/OVMF.fd -cdrom mlx-out/bin/brix/brixos.iso

or as the stick (`-device qemu-xhci -drive if=none,id=stick,format=raw,file=mlx-out/bin/brix/brixos.iso
-device usb-storage,drive=stick`), or as a disk (`-drive
file=...,format=raw,if=virtio`). VirtualBox, VMware and the rest: a
machine with UEFI firmware ("Enable EFI"), the ISO as its CD. It starts
from UEFI only: there is no BIOS (legacy) start yet (a BIOS that starts
it anyway shows "brixOS starts from UEFI only" and halts), and the
loader is not signed for Secure Boot, which has to be off.

The image, in ISO blocks of 2048 bytes (512-byte sectors in brackets):

    0-15     (0-63)   system area: protective MBR (one partition of type
                      EE over the image), GPT header (sector 1) and its
                      128 entries (2-33)
    16       (64)     primary volume descriptor, volume BRIXOS
    17                El Torito boot record
    18                terminator
    19                boot catalog: validation entry for platform EF
                      (UEFI), default entry: no emulation, the FAT image
    20, 21            path tables L and M
    22-25             directories: /, BOOT, EFI, EFI/BOOT
    26                README.TXT
    512      (2048)   the FAT image, the EFI system partition, whole MiB
                      (BOOT/EFIBOOT.IMG in the ISO's tree)
    after it          1 MiB; the backup GPT in its last 33 sectors

The GPT's partitions: 1, basic data, read-only, the ISO data from sector
64 to the FAT image; 2, the EFI system partition, exactly the FAT image.
They do not overlap (xorriso's layout for an ESP as a GPT partition, as
Ubuntu's images have it). The MBR is protective, not hybrid: a UEFI
firmware has to read a GPT, and the protective MBR is what the UEFI
spec asks of a GPT disk; an MBR partition for the ESP would serve only
firmware that reads nothing but MBRs, and make the disk's tools
disagree about it. As a CD a firmware sees no GPT (it looks for one in
the medium's block 1, 2048 bytes in) and takes the El Torito entry; its
sector count is the FAT image's sectors where they fit 16 bits, else 0,
which the UEFI spec makes "from the image to the end of the medium"
(xorriso writes the same; OVMF reads the count in blocks of the medium,
so 65535 would be too short for 173 MiB: tried). The FAT is FAT16 or
FAT32 as its count of clusters (2 KiB, an ISO block each) makes it:
brixos-lean.iso's is FAT16, brixos.iso's FAT32. Its EFI/BOOT/BOOTX64.EFI
is also EFI/BOOT/BOOTX64.EFI in the ISO's tree (the same blocks), so
the ISO's files copied onto a FAT stick start too.

The same EFI application makes the same image, here and in brixOS
(tools/check_brix_build.sh compares them): the dates are a constant
(2026-01-01 12:00 UTC), the GUIDs and the FAT's serial number come from
the content (SHA-256 of what each is for and the application's size and
wyhash; RFC 9562's version 8). `brix-image --iso-check ISO EFI` reads an
image back: the MBR, both GPTs and their CRCs, the descriptors, the
catalog and the tree, the FAT as a reader takes it (its type by the
count of clusters, both FATs, FAT32's backup boot sector and FSInfo),
and the loader in the FAT and in the ISO's tree against EFI.
tools/check_brix_iso.sh reads two images back that way and with the
readers it finds (xorriso, isoinfo, sgdisk, sfdisk, fdisk, fsck.fat,
mtools), and boots each under OVMF as a CD, as a USB stick and as a
virtio or NVMe disk, and each way alone (without the MBR and the GPT as
a CD, without the El Torito record as a disk).

Not yet: a BIOS start, a loader signed for Secure Boot, and writing the
image to a stick from brixOS itself.

## The system on the disk

The boot image holds the kernel and an archive (flux, the tools, the
coreutils) that the first boot runs from. `install` in brixOS puts the
system onto a brixfs volume (`brixfs format /devices/disk0; install`:
/system, /users and /temporary copied to /volumes/disk0, committed), and
from then on the kernel boots from the disk: a volume with
system/programs/flux on it is the system, its /system, /users and
/temporary are the tree's (vfs.graft: the same nodes as
/volumes/disk0's; the memory-only ones go), programs run from the disk
and what is written stays. The boot archive's /system is at
/volumes/boot then (`install` installs from there again). "brixOS: /
from /volumes/disk0 (the boot archive at /volumes/boot)" says so;
tools/check_brix_system.sh does it, boots again twice and reads what it
wrote. /devices and /volumes stay the memory-only tree's.

## The layout

brixOS does not use Unix's directory layout (the FHS); its directories
are named for what they hold:

    /system/programs   the programs (the boot archive; read-only bytes,
                       copied into pages of their own when written)
    /system/settings   the system's settings: users, groups, init/services
    /devices           console, tty, null, zero, disk0, disk1, ... (the
                       virtio disks), framebuffer, keyboard, mouse
    /system/fonts      the fonts of the boot archive (DejaVu Sans Mono);
                       std.fontconfig's directory when there is no
                       fonts.conf (std.platform's FONTS)
    /users/root        the user's home (the shell starts there)
    /temporary         scratch space (init/control, the init's FIFO;
                       logs/NAME.log, the services' output;
                       screen/picture, the last frame of the program
                       that left the screen, for the one that takes it:
                       in a directory everyone may take names out of,
                       which /temporary itself, 01777, is not)
    /volumes           each disk's volume (diskN: brixfs, or ext2
                       read-only) and the brixfs volumes' snapshots

Linux programs (all the repository's programs are, for now) expect some
of Unix's paths. The system call layer, not the tree, maps them:
`/tmp` → /temporary, `/dev` → /devices, `/etc/passwd` and `/etc/group`
→ /system/settings/users and groups, `/proc/self/exe` → the program the
process runs. `ls /` shows only brixOS's own directories.

A program's crash report (std.crash) is the host's there: with no
/proc/self/maps and no /proc/self/comm, the program's own file (what
/proc/self/exe links to) says where its segments are and what it is
called, and is read into memory for its symbol and line tables; mincore
says which of the stack's and the arena's pages are there
(tools/check_brix_crash.sh runs the host's crashing program under flux
and holds its reports to the host's).

Besides files and directories the tree holds symbolic links (a link's
target is its data; `Vfs.walk` follows links in the middle of a path,
and the last one unless lstat, readlink, O_NOFOLLOW or O_CREAT|O_EXCL
ask for the link; 40 at most, then ELOOP) and FIFOs (mkfifo, mknod: a
pipe while one is open; a read waits for the first writer, a write for
the first reader; O_RDWR waits for no one). Both are stored on brixfs too.

All 73 programs of projects/coreutils are in the boot archive;
tools/check_brix.sh runs each, about 180 invocations with their options
(tools/brix_programs.sh), in brixOS and on the host and compares what
they print.
It also runs projects/brix/tools/floats (a long computation in the SSE
registers) twice at once: both must print the host's result, so each
process keeps its registers across the timer's preemptions; and
projects/brix/tools/signals, a line for each step of what signals do
(handlers, masks, sigtimedwait, EINTR and SA_RESTART, sigsuspend, a
fault on the alternate stack, signals nested on an alternate stack of
2048 bytes until a frame does not fit: SIGSEGV, no frame written past
the stack), which must print what it prints on the host; and
projects/brix/tools/pipes, built for Linux as a static program:
pipe2's and F_SETFL's O_NONBLOCK and a FIFO opened with it (a read or
write that would wait is EAGAIN, a non-blocking write writes
what fits, a drain reads until EAGAIN), which must print the host's
lines too; and projects/brix/tools/vectors, built for Linux as well: its
own code loads YMM0 to YMM15 and sends itself SIGUSR1, the handler
checks the signal frame's fpstate (XSAVE's area, UC_FP_XSTATE, the
software bytes, FP_XSTATE_MAGIC2) and changes two registers there, which
rt_sigreturn must take back; it passes on the host too.

## Memory and the machine's figures

The kernel hands out all of the machine's memory as 4 KiB frames, from
Memory.FREE (144 MiB: the image, up to 112 MiB, and the kernel's arena
come first; a machine has 176 MiB at least, and where its firmware's map
does not call all of the first 144 MiB memory the kernel's log says so)
on, in
spans: the Multiboot memory map's RAM regions (the one below the hole
under 4 GiB, the ones above it, where a machine with more than 4 GiB has
most of its memory). The BIOS loader and the EFI loader both pass the
map through, so an EFI boot maps all of RAM too, not only the RAM below
the hole. The boot tables map the first GiB
into the kernel's view (KERNEL_VIRTUAL + physical); the kernel maps the
rest itself as it starts (kernel/memory.mlx, mapRest: a page directory
of 2 MiB pages for each GiB with RAM under the boot PDPT, which every
address space shares; nothing for the hole), up to 64 GiB (a u16 count
per frame, who holds it, in 32 MiB of counts at most). QEMU's -m 4G
gives 4095 MiB, 3 below the hole and 1 above it, and a program writes
and reads 3.5 GiB back. A process's pages are made on
first use (a fault makes the page and the next of its region, 16 in
all: a fault costs far more than zeroing a page under emulation, and a
program growing into its memory faults once in 64 KiB rather than once
a page), copied on write after a fork, shared by memory objects; a
processor loads a process's page tables only when they are not the ones
it has (Space.activate: writing CR3 drops the whole TLB, and a process
going on after a system call or a tick is in its space still; a space
whose pages were just made copy-on-write is flushed, and a process that
ran on another processor last is loaded anew there), and a process keeps
the set of processors that have its tables loaded (`Process.loaded`,
moved by Space.activate; a process with one thread has its processor
alone in it, and a kernel that finds otherwise says "brixOS: the loaded
set ..." once and makes it right); a
program that asks for more than there is gets null from mmap, and the
runtime says "out of memory" on stderr before the program's own report.
A process's mappings (kernel/regions.mlx: anonymous, a memory object's,
a device's reserve) are sorted records in frames of their own, 128 a
leaf frame under one directory frame of 256, found by two binary
searches: 32,768 a process (a map beyond answers no_memory), and an
exact-address map inside one anonymous mapping gives back its pages and
keeps it whole. The mappings whose place the kernel chooses take
addresses from 16 TiB up and end a page below the start stack (at 128
TiB less 8 MiB): a map, a reserve or a memory object's mapping that
would run into it answers no_memory. memory_region (call 66) says the
start and end of the mapping that holds an address, and for one in the
start stack its whole window (the 8 MiB below 128 TiB, made as the stack
grows into it): mlxlibc's pthread_getattr_np gives the first thread that
stack, the bounds WebKit's StackBounds stops a script at
(tests/threads/libc_pthreads_brixos.c, tools/check_brix_libc.sh).
The kernel's pages have no protection to change, so mlxlibc's mprotect
to PROT_NONE and mmap's anonymous PROT_NONE are reservations (a
memory_map with flag 4 inside one anonymous mapping: a touch faults at
its address), which another protection maps again at the exact address
(sys_calls.brixos.mlx's `protect`, a table of the ranges reserved, under
a lock a fork holds across its branch): a wasm memory's guard faults,
and JavaScriptCore makes that a trap
(tests/threads/libc_protection_brixos.c, tools/check_brix_libc.sh).
Unlike Linux's PROT_NONE a reservation keeps no bytes: mapped again,
its pages are fresh and zero (what a guard or a decommit wants; a
program that hides memory with PROT_NONE to read it later loses it).
Where a range cannot be reserved (outside one anonymous mapping, the
program's segments or break, the start stack's window, the table full)
PROT_NONE leaves it accessible.
projects/brix/tools/regions maps 20,000 regions and cuts them at random
on a machine whose memory was filled and emptied once, fills the table,
and holds 40 memory objects at once (tools/check_brix_regions.sh).

A process runs several threads (kernel/thread.mlx, native/threads.mlx;
spec calls 88 to 94, docs/internals/threads/SMART-THREADS.md step 7):
thread_create makes one on a stack the program gives, thread_exit ends
one (the last ends the process), and memory_wait and memory_wake are the
wait on a word of the program's own memory that its locks and joins are
built on (256 buckets by space and address; a wait's outcome is decided
once, by a wake, its deadline or an event the process can take). The
threads of a process run on several processors at once, so a change
that drops or narrows pages of its space reaches every processor that
has the space loaded before the frame, or the page, is used again
(smp.mlx: Vector.FLUSH and an epoch each processor answers, by dropping
the change's pages one by one up to 32, everything of the space above
that; one interrupt to all processors where more than half of them are
asked; memory.mlx: held entries; process.mlx: `Change`, eight a process): an unmap keeps
its frames until every one answered; a page dropped in place, a
copy-on-write break and a branch hold the calling thread on its way out
of the kernel, the kernel let go; a write of the kernel's own completes
the change in place. Nothing gives up after a time, and system_info
counts what waits. A program with one thread asks nobody: its changes
free their frames at once, as before. A program's segments that it may
not write are mapped without the write bit. projects/brix/tools/
threadtest runs the cases with 1, 4, 16 and 64 processors
(tools/check_brix_threads.sh).

A process that has had a second thread gets a mapping's addresses again
(process.mlx: `placed` and `freed`; step 13 of the same plan). When the
whole of a mapping the kernel placed is unmapped, its range and the page
after it are given back, and the next placement takes the lowest range
given back that fits before it takes the addresses above the last one.
A range is handed out only when every processor that ran the space has
answered the change over it and no region is left in it: a hole a
program cut out of a mapping and a reservation with no pages (the guard
below a thread's stack) stay their mapping's until all of it is
unmapped, and only a map at the exact address replaces a reservation.
With the addresses used up, a change over the range that fits is
completed in place. A process with one thread gets every address once,
as before, and runs one branch more for it. system_info counts the
mappings placed at an address given back (`sysinfo`: "mappings placed
at addresses given back"); projects/brix/tools/placetest maps and
unmaps 200 TiB with threads and holds a single-threaded program's
addresses to what they were, with 1, 4, 16 and 64 processors
(tools/check_brix_places.sh).

A word can say who holds what it guards, and a wait can be ended by
one thread for another (step 18 of the same plan; kernel/thread.mlx:
`lend`, `inherit`; native/threads.mlx). The threads that wait on a word
are woken by priority, the highest first and the longest waiting among
equals; every thread has the same priority until a program can set one,
so today that is the order of the waits. memory_wait with the flag owner
(2) reads the word's low 30 bits as the id of the thread that holds what
the word guards (bit 31 is the waiters' to set, bit 30 the program's):
while the wait lasts that thread is served by the caller's priority
where its own is lower, and so is the thread it waits for in turn, 8
threads on at most. When the holder ends, the threads that wait for it
answer owner_gone (status 28). memory_wake with the flag hand over (2)
releases such a word: the kernel writes the first waiter's id into it,
with bit 31 while others still wait, before any thread runs again, and
that thread's wait answers 0 whatever comes between the wake and its
run; with no waiter the word is set to 0. The other waiters lend to the
new holder from then on. No thread that comes by takes the lock in
between. memory_requeue moves waiters in a wake's order, and a moved
waiter keeps its wait's start and what it lends. With the flag wide (4)
the word is a u64 compared whole. thread_alert (101) ends another
thread's wait: the thread that will wait stores a ticket in a word and
the alert names both; when the word still holds the ticket, a
memory_wait with the flag alertable (16), or a wait, read or write that
waits, ends interrupted, and a thread in no such wait keeps the alert
for its next one, where the word is looked at again. An alert sent with
an old ticket finds the word changed and does nothing. It is no event:
no upcall runs. A thread's record says with flag 16 that threads wait
for a word it holds (`sysinfo threads`: "threads wait for a word it
holds"). mlxlibc's PTHREAD_PRIO_INHERIT mutexes are such words (its
plain ones are as before), and its futex requeue is memory_requeue.
threadtest's cases handover, owner, alert, requeue and wide run with 1,
2 and 4 processors (tools/check_brix_threads.sh), and the table's order
and lending on the host (tests/threads/thread_table.mlx). What the
calls answer, and a hand-over, an alert, events, stops and kills in
random orders of the kernel's entries on up to 8 processors, are held on
the host as well, with the kernel's own sources
(tools/check_brix_waits.sh).

A thread is controlled and looked at with three more calls (96, 97 and
99; step 11 of the same plan): thread_set gives a thread of the
caller's process the set of processors it may run on (the scheduler
takes it on those alone; a thread on another one moves at once), a name
of 15 bytes, the process's events, or suspends and resumes it;
thread_get reads the same, a thread's record and its times; thread_list
gives a 128-byte record for every thread of a process, or of every
process the caller may see. A thread is named by a handle, by its id
(with 0x100 in `what`: the detached threads of std and of the C library
have no handle), or by 0 for the caller. While no program holds a
thread to a set the scheduler reads no set. mlxlibc says a C program's
threads by the ids Linux would: gettid is the pid on the process's first
thread (its record says so: FIRST) and the native id with bit 30 set on
any other, which is no pid; tgkill, tkill and sched_setaffinity take
both back (ESRCH for a thread that ended), and pthread_kill reaches the
first thread from another. `sysinfo threads [PID]` prints the list:

    threads: 3
    process 221 thread 12290 "raw-main": blocked on handles (the first: 519), last on processor 0, 0.037 s, 12105712 cycles in user mode, first thread, takes the events
    process 221 thread 26419203 "raw-worker-0": blocked on a word at 0x410990, last on processor 0, 0.000 s, 219142 cycles in user mode
    process 221 thread 978948 "raw-worker-1": blocked on a word at 0x410990, last on processor 0, 0.000 s, 12304 cycles in user mode, held to processor 3, suspended

`sysinfo processes` looks at the processes twice, a second apart, and
says of each what Pulsar shows: the memory of its own, what it maps of
files, shares and maps of devices, its threads, and where its processor
time goes now.

    process 35 voyager: 412.7 MiB its own, 96.2 MiB of files, 32.0 MiB shared; 45 threads; 142.3 % now: 118.0 % its own work, 21.4 % kernel, 2.9 % waiting for it; 73.112 s in all

`system_info` (spec call 52, std.os.brix.systemInfo) says what the
machine has and what the kernel did: the memory and what is free of it,
the processors running the kernel, the uptime, and the kernel's counts
since the boot (page faults served, system calls, switches between
processes, the interrupts the devices sent as messages), and how long
processors waited for the kernel while another held it. `sysinfo`
prints them:

    memory: 2047 MiB, 1938 free
    processors: 2
    uptime: 6.0 s
    page faults: 3229, system calls: 822, switches: 14
    device interrupts: 57
    waits for the kernel: 41.220 ms in all; the longest 2.104 ms (behind process 7 in brixOS call 17); in the last 10 to 20 s 0.310 ms (behind process 3 at fault 14)
    idle processors' waits for the kernel: 12.007 ms

The waits are those of processors that had something to run: a program
that stutters behind another's call (a driver waiting for its device, a
long copy) shows there, with the process and the call that held the
kernel for most of the wait. The second line sums the waits of
processors that had nothing to run (their ticks queue behind whoever is
in the kernel and delay nobody). Nothing is measured where the kernel is
free when asked for; tools/check_brix_smp.sh runs `sysinfo` on four
processors.

After each running processor's time (in room for the most there can
be, 256) come the kernel's counters (projects/brix/kernel/counters.mlx),
its own work in cycles of the time-stamp counter: the cycles the
processors spent in user mode, each stretch from a return there to the
next entry of the kernel (the counter is read as an entry comes in and
as the kernel is let go on the way back: two reads an entry); how long
the kernel lock was held and how many times, by what the hold was for
(the entry that took the kernel: a system call, a program's fault, an
interrupt; the idle loop; the start), an entry inside a hold (an
interrupt in a driver's wait; a page the kernel writes for a call no
longer faults, as the call prepares it for writing) counted as the
hold's and apart; the scheduler's passes over the threads (their
briefs, projects/brix/kernel/thread.mlx), of each kind, and the entries
they looked at, those of the lookups of the process table a pass makes
for a blocked thread (`canGo`'s `find`, `child`, `changed`, `hasChild`,
`groupLives`) counted as the pass's; the other processors' time
slices that ended taking the kernel, and those that ended without it. A
program that asks for 273 words or fewer (the record and that room: all
one asked for before there were counters) is answered as before them,
17 and the processors' times, so that it takes no counter for a time.
`sysinfo` prints them a line each, here on two processors after
`seq 1 100000 | wc -l`, two `floats` at once and `ls / | wc -l` (the
passes look at about 15 briefs a scan and 5 a nearestDeadline, up to
the threads' `top`, where they looked at the process table's 18
entries each before the thread table):

    user mode: 9970757780 cycles (4.729 s)
    kernel held by system calls: 12092619224 cycles, 397271 times
    kernel held by faults: 70280246 cycles, 563 times
    kernel held by interrupts: 185626884 cycles, 2129 times
    kernel held by the idle loop: 173558186 cycles, 1305 times
    kernel held by the start: 268624584 cycles, 2 times
    kernel entries inside a hold: 13
    pass scan: 3047 times, 47153 entries
    pass runnableBeyond: 2426 times, 21856 entries
    pass nearestDeadline: 3047 times, 14933 entries
    pass anyToTell: 1306 times, 6450 entries
    pass noteQuiet: 399075 times, 6371689 entries
    slice ends taking the kernel: 4
    slice ends without the kernel: 183

tools/check_brix_passes.sh runs check_brix.sh's system through a fixed
workload under `-icount shift=0,sleep=off` on single-threaded TCG, where
the counter counts the guest's instructions, at one processor and at
four. The workload starts with the boot (an init oneshot service), and
nothing answers in the host's time (`-nodefaults`, no disk, `-seed`,
`-rtc clock=vm`), so a run is the same, figure for figure, whatever the
host's load. Where the workload falls among the ticks does move the
figures, and any change of the kernel moves that, so a check is five
runs at five phases (the workload started after 0 to 4 x 1013 lines of
`seq`), and their median is held against the median
tools/brix_passes.expected recorded (`--record`, with the QEMU it was
recorded under), 1% above, or against an earlier record's bound where
that is lower: a record lowers a bound and never raises it, so every
step is held against the numbers of the first (SMART-THREADS.md 4.0).
What is bounded: the entries a pass of each kind reads, the
cycles of a hold for a system call, a fault, an interrupt and an idle
take, the slice ends that take the kernel, and the user cycles of one
`floats` (950273646 at one processor, 0.2% both ways). Each pass reads
the threads' briefs, and each lookup the process table, at one place,
in its loop, and counts the rounds its loop ran; a pass opens a
thread's process, record and Linux view only for the thread of its
round; the script holds that with the code graph (`mlx-codemap refs` of
the tables) before it runs. At four processors, while a processor
idles, every kernel entry ends with two passes over the threads
(`runnableBeyond`, to give the idle one work, and `noteQuiet`): they
were most of a call's hold there while they went over the process table
(a `clock_read` call held the kernel 7,691 cycles against 2,168 at one
processor, and 1,959 without those two passes; the workload's system
calls held it 12,749 cycles on average then, and 12,288 since the
passes read the briefs, 12,311 in the record of 7d3f688a8 and
12,281 in that of c8e34c1d3), so the
holds of a
system call and a fault, the entries of those two passes and their
passes a kernel entry are held there too. QEMU also runs the four on
one thread and one instruction clock, so a processor's hold or user
stretch counts what the others ran meanwhile when they run (4,000
calls held the kernel 7,601 cycles a call alone and 9,441 beside a
child that spins, 1,840 more; 2,078 and 2,081 at one processor): the
interrupts' and idle takes' cycles, the user cycles and the other
passes' entries follow where the ticks fall there and are said. Every
counter counts modulo 2^64 (the user cycles, a sum over the
processors, come round after about 278 days of 256 processors busy at
3 GHz); a figure is a difference of two readings of one run.

tools/check_single_thread_speed.sh reads the user cycles the same way at
one processor, with `sysinfo` before and after each of its workloads:
tests/threads/single_speed.mlx as a whole and operation by operation,
mlx4 building a compiler of fixed sources (those of the commit the
numbers were recorded at, unpacked into the tmpfs, as
tools/check_brix_selfhost.sh has it; a build of the tree's own sources,
which grow with every step, is made too and not counted) and `nebula
--script`. There the
workload starts with the boot (the image's init runs it as a oneshot
service on the serial console), QEMU's clock jumps to the next timer
where the processor idles (`-icount shift=0,sleep=off`), and the
processor's random numbers, the date and the devices are fixed (`-seed`,
`-rtc clock=vm`, `-nodefaults`): nothing comes in the host's time, and
two runs count the same, figure for figure.

std.build's runner takes its memory figures from it on brixOS (on Linux
from /proc/meminfo), and build.mlx says what the big compiles take
(Build.memory: the desktop's programs 350 to 420 MiB each), so `mlx build
brix -j 2` in brixOS runs two jobs where they fit and one where they do
not. tools/check_brix.sh runs the native test program's system_info
lines (the words for a buffer of the record, of the record and the
processors' room, and of the counters too); tools/check_brix_build.sh builds the brix group in brixOS on 2 GiB
with two jobs.

### Translations kept under tags (off)

A processor that goes from one program to another drops every translation
of addresses it had, and reads the page tables again when it comes back.
Processors with PCID (Intel's for long, AMD's from Zen 3 on) can keep
them under a tag. The kernel has that (memory.mlx's `Tags`: the last six
spaces a processor ran), and it is off: it has run in tests on a host
against models of such processors (tests/935, 932, 931), not on a processor that
keeps tagged translations yet. A fault in it would be a program that
reads or writes memory which is no longer its own, so a first try is
made on a system whose disk may be lost. As root (`priv` for a shell of
root's):

    echo on > /system/settings/translation-tags

counts from the next program that is started, until the machine starts
again. The log says "brixOS: translation-tags: the processors keep the
translations of the last spaces they ran from here on ...", or that the
processor has no PCID (AMD's before Zen 3), which changes nothing;
`sysinfo` has a line "translations kept of spaces left" with how many
processors keep them, how many loads of a space kept what was there and
how many dropped it. A start never follows `on`, and empties the file: a
machine that did not come through the try starts as before it. `off` in
the file ends a try at the next program that is started, `always` has
every start keep tags (in an image: a FILE with that word, given to
brix-image as `settings/translation-tags=FILE`; `BRIX_THREADS_TAGS=1`
before tools/check_brix_threads.sh does so). Without the file, the kernel does not touch the
processors' setting (CR4) at all.

"brixOS: a stale tag: ..." in the log is a mistake of the kernel's: a
processor was about to use translations of a space that was changed. It
dropped them, and no processor keeps any from there on, until the next
start.

## Copy on write

A physical page counts who holds it (`Frames.share`, `Frames.free`):

- fork shares every page of the parent with the child, read-only and
  marked copy-on-write in both; the first write copies the page, or
  takes it back writable when it is the last holder
  (`Space.copyOnWrite`). The program's write faults; a system call that
  writes into the program's memory prepares the range for writing first
  (`Process.prepare(address, length, write)`: one walk of the page
  tables a page), which copies such a page before the kernel writes, so
  the kernel's write does not fault (CR0.WP is on), and a page the
  program may not write is the call's bad address.
- Files share pages: copy_file_range and the FICLONE ioctl share whole
  pages between files (`Vfs.copyRange`), and a write to a shared page
  copies it first (`writableBlock`). std.fs.copy (cp, and every copy of
  std) tries copy_file_range first, which on Linux gives reflinks on
  btrfs and XFS. A copy of a 570 KB file costs a few pages instead of
  139.
- The archive's programs are pages of the boot image until written; a
  packed file's pages are its unpacked chunks' (archive.mlx `Store`),
  shared the same way by every program that runs, maps or copies it.
- A mapping of a file (node_map, node_map_at; `Process.mapFile`) makes a
  region and no page: each page is the file's as it is when it is first
  touched, copy-on-write, and with it the others of its run of 64 that
  the file has (`Process.filePage`; `imagePage` for a packed one). The
  region (kind `FILE`) holds the file's node, so a file that is removed
  lives as long as a part of a mapping does; a page the file has none
  for, past its end or cut off since, is a zeroed one of the process's
  own. mlxlibc's mmap of a file is one of the two, at a fixed address
  too: a shared object's segments cost what the program touches of them,
  their text once for all programs.

## Packed files

The boot archive holds every file of the live system, the large ones
packed. A packed file is its bytes in chunks of 256 KiB
(projects/brix/chunks.mlx): a table of little-endian 32-bit words, one
a chunk, each where that chunk's packed bytes end (counted from the
table's start), then the chunks, each a zlib stream of its own. So any
chunk is unpacked without the ones before it, and a damaged one is
found by its checksum and costs only itself. Packing in chunks costs
about half a percent of size against one stream (64 MiB of mixed data:
18,982,590 bytes against 18,900,092) and no time.

The kernel (archive.mlx `Store`) keeps, per packed file, the pages of
the chunks that were needed so far, under a directory frame of leaf
frames of frame numbers. A chunk is unpacked where it is first read
(`Vfs.read`), copied (`Vfs.copyRange`) or touched (a page fault in a
program's image or in a mapping of the file), by the thread that needs
it:

- **Without the kernel.** The call or fault that finds a chunk missing
  (`Vfs.wants`, asked by `Descriptors.read` and the copies;
  `Process.unpacksFirst`, by a write or a send of what lies in such a
  mapping; `Process.imagePage`) claims it (`Store.claim`: its pages and one of
  four unpacking buffers) and ends as a call to make again
  (`wait.AGAIN`), or as a fault whose access is made again. On the way
  out to the program (trap.mlx `unpackClaimed`) the processor lets the
  kernel go, unpacks the chunk into its buffer and its pages, takes
  the kernel again and publishes the chunk. Every other processor runs
  the kernel meanwhile; the processor that unpacks is away, its
  interrupts off, for one chunk (about 11 ms under QEMU's TCG, where
  the whole of a 400 MiB file took 17 to 20 s), then its timer shares
  it as before; what another processor's change of a space asks of it
  (a TLB flush) it answers every 16 KiB meanwhile. A second thread that
  needs the same chunk, or that finds the four buffers taken, sleeps
  until the chunk is published, damaged or not, or a buffer is free
  (`sleepForChunk`), and then comes again. A claim
  whose processor found nothing to run on its way out (the thread
  that asked ended) and halts is taken back by the next processor
  that claims: no chunk waits for a processor that sleeps. A call that
  needs many chunks asks for them the same way before it does anything:
  a start of a program for those with its headers, the partial pages of
  its segments and its loader (`Process.wanted`: process_spawn,
  process_replace, execve), a file cut to a size for the ones before
  that size, a clone (FICLONE) and a snapshot onto a disk for the whole
  files (`Vfs.wantsWhole`, `Vfs.wantsTree`). Where the kernel itself
  needs a chunk after that (a page of a program it prepares for a call)
  it unpacks that one with the kernel held (`Store.fetch`).
- **The memory.** When a chunk is published, the pages of the archive
  that its packed bytes lay in, and no other chunk's that is not
  unpacked yet, go back to the frames (`Store.reclaim`,
  `Frames.reclaim`): a file that was read whole costs its size less
  its packed size (but the table's pages and the page its packed bytes
  end in), not both. The unpacked chunks stay: they are the file from
  then on, and nothing is unpacked twice. (Where two records of a
  damaged archive name the same bytes, `Archive.apart`, the pages of
  those files stay the archive's: somebody else reads them.)
- **A program** started from a packed file costs what it touches: its
  whole pages are regions of kind `IMAGE` (regions.mlx; the file and
  the page in the region's word), as a mapping of the file is, filled
  from the store at the first touch, the text shared read-only with the store's frames, a writable
  segment's pages copy-on-write; only a segment's partial first and
  last pages and its bss are made at the start. fork shares them like
  any page, and a second start of the program finds its chunks there.
  (A write to such a page of a segment its ELF says is not to be
  written is the program's fault. The pages the loader copies, those
  of a program from any other file among them, are writable whatever
  the segment says, as they were, and mprotect changes neither: our
  compilers and mlx-ld put nothing a program or its loader writes,
  relocations among it, into such a segment.)
- **A damaged chunk** (its packed bytes do not unpack to its size with
  its checksum) is marked and said once in the log (`archive: NAME:
  chunk K is damaged (its packed bytes do not unpack): a read of it
  fails`): a read gives the bytes before it and then `io_error` (EIO),
  a mapping of the file fails from then on, a copy that begins at it, a
  clone and a write are the same error (a file cut before the chunk is
  whole again), a program that touches it, in its own image or in a
  mapping made before, ends by the fault (SIGSEGV), and
  everything else goes on. No memory for a chunk is the same error for
  a read, `no_space` for a write, and tried again by the next.
- A packed file that is written to becomes a file of its own that
  shares the chunks' pages until they are written (copy on write, as
  between files; `Vfs.copyUp`): the write is put off the same way
  until every chunk is unpacked (`Descriptors.write`), so the
  writer pays for them and nobody else. A file emptied (opened to be
  written anew) unpacks nothing, one cut to a size what is before it.
- A file of 4 GiB or more is stored as it is (`chunks.MOST`): the
  kernel's tables number the pages of a smaller one.

Measured in QEMU (TCG, 2 GiB; a file of 400 MiB that packs into 113
and a program of 286 MiB that packs into 81 and touches 74 pages of
itself: projects/brix/tools/chunkprobe reads the file, is that program
with a blob grafted on as a segment, and times a second program's
longest wait meanwhile), before the chunks and with them:

| | whole (`BRIXFS02`) | in chunks (`BRIXFS03`) |
|---|---|---|
| first byte of the file, one processor | 16,717 ms | 16 ms |
| first byte of the file, two processors | 19,900 ms | 12 ms |
| a second program's longest wait while it is read, one processor | 16,720 ms | 46 ms |
| the same, two processors | 19,898 ms | 8 ms |
| every byte of the file, two processors | 25,059 ms | 28,777 ms |
| free memory the read cost | 401 MiB | 287 MiB |
| the program started, 74 pages touched | 18,764 ms | 1,009 ms |
| a second program's longest wait at that start | 18,701 ms | 34 ms |
| free memory that start cost | 287 MiB | 14 MiB |
| the program started again | 4,750 ms | 34 ms |

(These are of the first version of the chunks; the calls that were
brought to unpack without the kernel after it were not measured at this
size again. Every byte of the file took a seventh longer on two
processors: the chunks' checksums, and a call made twice a chunk.
Unpacking alone, on the host in the thread's own processor time, takes
18 to 22 percent longer in chunks than from one stream: 139 ms against
117 for 48 MiB, 48 against 40 for 16 MiB. On one processor the
read shares it with the second program from the first chunk on, where
before that program stood still for the whole unpacking. QEMU's times
are the host's: with the host busy enough to make QEMU seven times
slower, the two images one after the other, two processors, gave
129,202 ms against 79 ms to the first byte, 129,268 ms against 130 ms
for the second program's longest wait and 151,401 ms against 1,762 ms
for the program's start, at the same memory. A snapshot of a file of 25
MiB onto a disk held the kernel for 18,387 ms in one piece before
`Vfs.wantsTree`, for 90 ms at most with it, four processors; the disk's
commit after it, which writes the file, holds the kernel as it did.)
tools/check_brix_unpack.sh holds this in QEMU with a file of 48 MiB
and a program of 16 MiB: the bytes as on the host, the first byte and
the second program's wait under a second, the memory; threads and
branches at the same chunks on four processors, readers and programs
killed while they unpack; a cut, a clone, a snapshot onto a disk;
memory out in the middle of a read and of a program; a damaged chunk in
a file and in a program, and an archive whose records and tables lie.
And that brix-image makes the same image of the same files twice, on
the host and run in brixOS, whose files unpack on the host to what they
were (`chunkprobe extract`), and that `--add` refuses such an archive.
On the host, in tests/run_std_modules.sh: the format
(tests/559_brix_chunks_runtime.mlx), the records and what may be given
back (tests/720_brix_archive_chunks_runtime.mlx), which of a program's
bytes stay in the file (tests/721_kernel_elf_whole_pages_runtime.mlx);
and with the kernel's sources over memory a test maps (its view of
physical memory moved, `kernel_memory` there) `Store` and `Frames`
themselves, four threads as the processors, damaged and lying files,
memory out, every frame accounted for
(tests/722_kernel_archive_store_runtime.mlx), and the file tree's calls
at a damaged chunk (tests/723_kernel_vfs_packed_files_runtime.mlx).

## Snapshots

`snapshot SOURCE DESTINATION` (projects/brix/tools/snapshot, in
/system/programs) makes a copy of a tree at once, whatever its size: new
directories, files that share every page with the originals
(`Vfs.cloneTree`); a write to either side copies the page. `-r` makes it
read-only (changes fail with EROFS), `-d SNAPSHOT` takes one out. The
copy is built before anything names it, so a snapshot may go inside its
source: `snapshot -r / /users/root/before`. Restoring is a snapshot back.
The tool calls brixOS's own system calls 1000 (SNAPSHOT) and 1001
(REMOVE_SNAPSHOT), past Linux's numbers. (Hard links inside a tree become
separate files in its snapshot.) Each copy is its original's owner's with
its mode, and a listener node is left out. REMOVE_SNAPSHOT takes out
whatever tree it is given, so for anyone but root the directory must be
one they may write and the whole tree theirs; a disk's snapshots are
root's to make and to take out, and so is mounting a disk.

## The disks

The virtio block devices (QEMU's `-drive ...,if=virtio`, up to four) are
found on PCI bus 0 at boot (`Pci`, pci.mlx), in the bus's order, and are
/devices/disk0, /devices/disk1, ..., block devices of their sizes:
programs read and write them at any byte offset (`head -c 9
/devices/disk0`, `echo text > /devices/disk1`); what is written is on the
disk image. Each disk's volume is mounted at /volumes/diskN (a brixfs
volume, read and written, or an ext2 one read-only); the first with a
system on it becomes / (below). A volume on another disk is formatted
and used alike (`brixfs format /devices/disk1`, then /volumes/disk1;
`sync` commits every volume); disks may share an interrupt line. A
disk with a GPT (block.mlx reads it: the header's and the entries'
CRC32s checked) is /devices/diskN with its partitions /devices/diskNpM
(from 1), each a volume of its own at /volumes/diskNpM (the disk itself
is then no volume); `brixfs partition /devices/disk3 2 1` writes a GPT
with partitions of those sizes (MiB) on a device or an image (a boot
later sees them).

Everyone may put files on a volume that has no system on it: its own
directory is mounted as /temporary is (mode 1777, `Store.settleRoot`),
since the desktop runs as the person who logged in and not as root.
In such a directory the kernel lets an entry be removed, renamed or
replaced by its owner, the directory's owner or root alone
(`Vfs.mayTake`), and follows a symbolic link only for who made it, or
for everyone when the directory's owner did (`Vfs.mayFollow`): klogsave
writes boot.log there as root. A volume whose directory has other bits
or another owner than `brixfs format` gives it (0755, root) keeps them:
`chmod 700 /volumes/disk1` closes one. A volume with a system on it is
root's alone to write on (`install` sees to it), and the machine starts
only from a system whose /system, /system/programs, flux and /users are
root's and nobody else's to write; the boot says so when one is not. The
desktop starts a program found on a volume by its name when it and its
directory are root's or the user's own. tools/check_brix_volume_rights.sh
holds all this.

tools/check_brix_disks.sh boots with three disks (a brixfs system, an
empty one formatted and written in brixOS, an ext2 image). The driver (`VirtioBlock`, virtio.mlx)
uses the legacy PCI transport (registers in an I/O BAR), one virtqueue in
pages of its own, one request at a time through a bounce page; the
processor halts until the device's interrupt (its PCI interrupt line, the
PIC's IRQ 11 in QEMU, taken back through the ISR register) says it is
done ("brixOS: disk0 answers by interrupt" at boot). The process that
asked still waits inside the kernel meanwhile: no other one runs until
the request is done.
While a volume is mounted from it, a /devices/diskN is not writable.

A large disk costs what is done on it, not what it is. The store keeps a
map of the blocks in use (projects/brix/blockmap.mlx: a bit a block, 15
MiB for 500 GB) with the count of them, so the free room is a
subtraction; a free block is found by stepping over full words; a commit
frees just the blocks it replaced, where it walked every root of the
volume before (volume.mlx, "free blocks", says why that is safe, and
when a walk is still made). The kernel says at each mount how long it
took ("brixOS: disk0: a brixfs volume of 131072000 blocks, 131071996
free, read in 46 ms (its roots walked in 3 ms, 6 blocks read)"), and
`volume PATH` what the store did since (projects/brix/tools/volume, on
volume_info, call 56: commits and their times, walks, blocks read and
written; `volume --check PATH` has the map compared with a walk over
every root; the check below builds it, the boot image does not hold it
yet).
tools/check_brix_bigdisk.sh does it on a sparse 500 GB image: the mount
and a thousand status questions within bounds, the free count against the
host's `brixfs check` (which holds a volume of any size and counts the
blocks in use), a small disk filled and emptied, six thousand files made
in one go with a snapshot of them and a file of 600 MiB read after a
restart (the store's loops let go, each round, what they made in the
kernel's arena: kept, it ran out and the kernel stopped), the machine
cut off.

## On a real machine

Beside virtio, the kernel drives what a board has (a Supermicro H11 with
an EPYC is the one it is brought up on; QEMU's q35 machine with `-device
ahci`, `nvme`, `igb` and `qemu-xhci` stands in for it,
tools/check_brix_q35.sh, check_brix_usb.sh, check_brix_net_igb.sh):
SATA disks on every AHCI controller (ahci.mlx), NVMe namespaces
(nvme.mlx), an Intel igb network controller (igb.mlx), USB keyboards
and mice on every xHCI controller, also behind hubs (usb.mlx: there is no
PS/2 there). Each wait is a deadline on the clock (clock.Deadline), never
a count of register reads, which is a blink on one machine and minutes
on another, and each step that fails says so with what it saw ("ahci:
port 4: the device stays busy (SSTS ... TFD ...)", "usb: port 3.2: the
device takes no address (completion code 4)"). What a controller that
gave no answer may still write to stays its own: a USB slot's pages go
back when the controller let go of the slot. A controller is taken
from the firmware first where it says it holds it (AHCI's BOHC, xHCI's
USB Legacy Support). A device's registers are mapped by
`memory.Device.map`: below 511 GiB at the kernel's direct offset, beyond
(a 64-bit BAR the firmware put high, as OVMF does with the xHCI's) in a
window of the kernel's own.

An NVMe command that has no answer within 30 seconds ("nvme: a command
got no answer") may still be finished, and still write its data, later:
the driver gives the controller nothing more until it was reset ("its
controller was reset, the disk goes on": that one access failed, as on a
SATA disk). When the reset does not come about, or the next command has
no answer either, the disk is taken offline: every access fails at once.
A namespace whose format has metadata beside its blocks is not driven,
and the log says so. Before the power goes every NVMe disk's controller
is told and waited for (system_power, kernel/disk.mlx's shutdown).

The network controller and the USB controllers raise their interrupts as
messages (MSI, or MSI-X where a controller has only that: `Pci.enableMsi`,
`Pci.enableMsix`) to vectors of their own on the first processor's local
APIC (layout.Vector.NET, USB; trap.mlx ends each at the local APIC): a
received frame and a keyboard's report are served when they come. The
timer tick looks at both as well, so a machine where no message arrives
(no MSI capability, a local APIC that is off) works as before, a
hundredth of a second later at most; `sysinfo`'s "device interrupts" says
which it is, and /system/settings/interrupts with the word `polled` in it
keeps every device to the tick (for a board whose messages are in
doubt). The disks' commands are waited for where they are issued
(the kernel runs a call to its end), as before.

USB devices may be plugged in and pulled out while the system runs. Every
port, a controller's or a hub's, goes through the same states a step at a
time (usb.mlx `Port`: settling, reset, recovery, bring-up); the boot runs
these steps until every port rests, afterwards the tick and the
controller's interrupt do, and the waits in between are deadlines a step
looks at, so the kernel is held only for a command's or a request's round
trip. A hub says which of its ports changed on its status endpoint. A
device that goes gives its slot and its memory back, a hub's devices
with it, and a keyboard's held keys are released; so are those of a
keyboard that is no longer read (its reports kept ending with an error,
or its controller stopped answering). Each keyboard is a source of its
own in /devices/keyboard (kernel/keysources.mlx): a key held on two goes
down once and up at its last release, and a keyboard let go of releases
only the keys no other keyboard holds. What the kernel has to say about
it afterwards is in its log (/devices/klog), not on the console.

The mouse is /devices/mouse, and what it gives is the kernel's own: one
stream of records (spec/04-stdlib/os/brix.xml `<PointerRecord>`,
std.os.brix's `PointerRecord`, declared once in
std/bootstrap/os/pointer_record.mlx for the kernel and the programs),
whichever pointing device spoke. A record is sixteen bytes, the lowest
byte first:

    0   u16  size      16; a reader steps from record to record by it
    2   u16  buttons   those held: 0x01 left, 0x02 right, 0x04 middle,
                       0x08 back, 0x10 forward
    4   i16  dx        to the right, in the device's counts
    6   i16  dy        down (screen sense)
    8   i16  wheel     120 a notch; towards the hand (down the page) is
                       positive
    10  i16  pan       the wheel sideways, 120 a notch; right is positive
    12  u32  reserved  0

A read gives whole records only and waits while there are none (one that
asks for fewer than sixteen bytes is invalid). The kernel keeps 256
(kernel/pointers.mlx); when the reader falls behind, the two oldest
become one, their movement and wheels added up with the later one's
buttons, so the buttons of the last record are always those held. Each
device is a source of its own there: a button held on two mice is let go
at its last release, and a mouse pulled out holds nothing.

- **PS/2** (kernel/mouse.mlx, the i8042's auxiliary port by IRQ 12;
  kernel/ps2port.mlx brings it up, kernel/ps2mouse.mlx decodes). At the
  boot the kernel asks the mouse
  for its wheel the way Microsoft's IntelliMouse is asked: the sample
  rates 200, 100, 80 and its id read (3: a wheel, four bytes a packet),
  then 200, 200, 80 (4: the wheel and the two buttons at its side, the
  wheel sideways in the fourth byte's other forms). A mouse that takes
  neither stays at three bytes and has no wheel. Every wait there is a
  deadline (50 ms for the controller to take a byte, 100 ms for an
  answer): a machine without the controller goes on at once, one with
  nothing on the port after one answer's wait. The data port is the
  keyboard's too, so the controller's configuration is asked for until
  two answers agree (a key's code that came in its place is not written
  back as the configuration), the keyboard's bytes that come in between
  are kept for the keyboard, and a mouse the firmware left reporting is
  found whatever its packets hold meanwhile. The port's interrupt is on
  afterwards also with no mouse on it: a byte that comes from it later
  is taken out of the controller, where it would hold back the
  keyboard's. The boot log says what was found:
  `mouse: PS/2 mouse, a wheel and 5 buttons (id 4, 4 bytes a packet)`,
  `... 3 buttons, no wheel (it takes no IntelliMouse knock; 3 bytes a
  packet)`, `mouse: no PS/2 mouse (the auxiliary port does not answer)`,
  `mouse: no PS/2 controller`. The decoder keeps in step with the
  packets: a first byte without its bit 3 is dropped, a fourth byte that
  looks like the next packet's first is taken for it (a byte was lost), a
  packet begun half a second ago is given up. A packet of a mouse flicked
  faster than nine bits count (its overflow bits set) says as far as a
  packet goes and the buttons of the one before.
- **USB** (kernel/usb.mlx; kernel/hidmouse.mlx reads the report
  descriptor). A mouse is read by what its report descriptor says, not
  by the boot protocol's three bytes: X and Y, the wheel (Generic
  Desktop, Wheel) and the wheel sideways (Consumer, AC Pan) as fields
  of 1 to 32 bits with a sign wherever they lie, in numbered reports
  too, and the first five buttons (where reports are numbered, the
  wheels and the buttons of the report that has X and Y, and another
  report's for what that one lacks). The log says what was found:
  `usb: the mouse's reports: number 1, x 16 bits at 32, y 16 bits at 48,
  wheel 8 bits at 64, no pan, 32 buttons at 0 (5 read)`, and the first
  four reports follow as bytes (`usb: mouse report, 10 bytes: ...`). A
  mouse whose descriptor
  cannot be read, or names no X and Y that move the pointer, is read by
  the boot protocol (three buttons, no wheel), and the log says that
  instead. HID's wheel counts up when it is turned away from the hand:
  the record has the other sign, times 120.

The first turn of a wheel after the boot is a line of the log (`mouse: a
wheel's first turn: a USB mouse, -120 (120 a notch; towards the hand
counts up)`, and one for the first turn sideways), so a boot.log from a
machine says whether the wheel reached the kernel and with which sign.
A wheel's finer steps are not asked for: the kernel sets no HID
Resolution Multiplier, so a mouse reports whole notches (120 each).
tests/570 to 573 and 725 hold the ring, the PS/2 decoder, the descriptor
reader (against the descriptors of several mice, written out there, and
thousands made up) and the PS/2 port's bring-up (against an i8042 with a
keyboard and a mouse written out as a table, tests/support/
i8042_card.mlx: what a board does that QEMU's does not);
tools/check_brix_usb.sh reads the records of QEMU's USB mouse and of its
PS/2 mouse (movement, wheel, the wheel sideways, the buttons at the
side) from the shell.

The picture's mode is the monitor's own where the firmware can set it:
the loader (image/efi.mlx) reads what the monitor says of itself (its
EDID: the firmware's EDID Active protocol on a handle whose Graphics
Output Protocol is the one in use or shows the same picture's memory;
the first timing is the mode it prefers; an interlaced one's lines are
doubled, its count being one field's), finds that size among the
firmware's modes and sets it, instead of taking the mode the firmware
was left in (often a smaller one, or one of another shape that the
monitor stretches). Only the EDID of the display in use counts (a server
board's management controller has a display of its own), and on the
monitor's word the loader never goes to a picture of fewer pixels than
the firmware's. When the firmware lacks the mode (a card's firmware
often has no 3840x1080 for a wide monitor), the loader takes, of the
modes no wider and no higher, the one that shows most of a picture of
that shape (1280x960 before 1280x1024 on such a monitor), if that is
more than the firmware's own mode shows: still stretched, but less; the
monitor's own mode then takes the card's driver, for which the loader
passes the EDID itself on to the kernel (its base block and first
extension block, 256 bytes at layout.Blob.EDID; Info.EDID_BYTES says how
many there are). An image may name a mode
itself: a file settings/display in the archive, "3840x2160" (that mode,
or the nearest below it) or "firmware" (the firmware's, come what may);
brix-image builds the loader for it. The kernel's log says what
happened: the display it got, whose mode the loader set and what the
firmware's was ("brixOS: the loader set this mode, the nearest the
firmware has to the monitor's own; the firmware's was 1024x768"), what
the monitor says when the picture is another, a mode the firmware
refused, the firmware's modes, and how many graphics outputs it offers.
The shape of the screen goes on to the programs: /devices/framebuffer's
geometry ends with it as a width and a height (the monitor's own mode
when it says one, else the mode the loader looked for, else the
picture's own size), and where the picture is of another shape the kernel
says so ("brixOS: the picture is shown on a screen of the shape
3840:1080 (the monitor's own mode); ..."). The boot screen draws for that
shape and is round on a monitor that stretches the mode
(projects/desktop/splash, tools/check_brix_shape.sh); the desktop does
not yet (text brought together would not be readable: it waits for the
monitor's own mode). That the monitor stretches is taken, not known: the
kernel cannot see what the monitor does with a mode. One that shows it in
the mode's own shape, with borders, gets a boot screen too narrow by as
much, and so does a monitor behind a switch that answers with an EDID of
its own. Nothing in the image says the screen's shape by hand yet:
settings/display names a mode, and the monitor's word goes before it;
ignition takes --screen WIDTH:HEIGHT, which the init does not pass.

A machine may have more than one graphics adapter (a board's own and a
card in a slot), and a monitor on each. All of them are the system's:

- The loader goes through every graphics output the firmware offers
  (image/efi.mlx, CODE_MORE). The first is handed over as ever (the boot
  info's FB_* fields); every further one that has a picture of its own in
  memory the kernel can write gets a record in a page of the image
  (layout.Blob.DISPLAYS, layout.More; seven at most) with its
  framebuffer, size, pixel order and its monitor's EDID where the
  firmware has one, and the mode set that the first one's part would
  set (the one the image names, else that monitor's own, the nearest the
  firmware has). An output that shows another one's memory again (the
  console's own in front of a card's) is that display, not a new one; one
  without pixels (the console's own output over two cards, a virtual
  adapter that only takes blocks) is passed over and counted, also
  when it is the one the firmware lists first (the displays are then
  the outputs behind it). A loader
  before this one leaves the count of records zero, and a kernel before
  this one does not look at them: either pair comes up with the first
  display, as before. A Multiboot loader hands over none (the kernel sets
  the Bochs adapter up itself): one display.
- The kernel lists them (kernel/displays.mlx reads the boot information,
  kernel/display.mlx keeps them), a line each: its number, its size, where
  its memory is, which PCI adapter's memory that is, its node:

      brixOS: the firmware offers 3 graphics outputs: 2 displays, 1 without pixels the kernel can use (passed over)
      brixOS: display 0: 1024x768 at 0xc0000000, PCI 04:00.0 1a03:2000, /devices/framebuffer1
      brixOS: display 1: 1280x960 at 0xe0000000, PCI 21:00.0 1002:67df, its monitor says 3840x1080, /devices/framebuffer, the main display (its monitor names the largest mode of its own)

  (They are numbered in the firmware's order; "its monitor says" is
  there when the firmware passed the monitor's EDID on. A further
  display's lines on the mode the loader set follow its line, as
  "brixOS: display 0: the loader set this mode, ...".) Its own console (the boot log, a stop's report) is on every one of them
  (fbcon.mlx: a grid for each one's size), until a program maps that
  display's node.
- One display is the main one, /devices/framebuffer: the one whose
  monitor names the largest mode of its own (its EDID, as the firmware
  passed it on: a monitor that says what it is is plugged in; a board's
  remote console says nothing), else the one with the largest picture, of
  several alike the firmware's first. An image may name it: a line
  "main N" in settings/display (N the display's number as the log says
  it), or "main VVVV:DDDD" (its adapter's PCI vendor and device, which
  holds whatever order the firmware lists them in), beside the mode's
  line or alone ("monitor" is the mode's default, said). The log says
  which and why, and says when the line names none that is there.
- The others are /devices/framebuffer1, /devices/framebuffer2 and on:
  the same ten words to read (width, height, pitch, format, the screen's
  shape, then the display's number, how many there are, the adapter's
  vendor and device) and the same pixels to map.
- What draws on the screen draws on all of them: ignition, kepler and
  mlx-console show the main display's picture on each further one too,
  fitted to its size without distortion: as large as it goes in the
  shape it was drawn in (a pixel of the frame is square there, also on a
  further display whose monitor stretches its mode: that display's own
  shape is counted in), with black bars where the shapes differ
  (std.displays). A main monitor that stretches a mode of another shape
  (1280x960 across a 32:9 screen) shows the desktop wider than it was
  drawn; the further display shows it as drawn. They name what of
  their frame changed, after the main display has it; a pixel of a
  further display is the mean of its part of the frame; and what waits
  is brought for 2 ms of a frame's time at most, the rest when the
  program is at rest: a second display costs the main one that much of
  a frame while the whole screen changes, and nothing while nothing
  does. An extended desktop (each display its own part) is not there
  yet.
- The Radeon's driver works on the display in its own card's memory
  (gpu.mlx `ownDisplay`), which need not be the main one, and takes that
  display's monitor's EDID.

tools/check_brix_displays.sh starts the EFI image under OVMF in QEMU
with two adapters of different sizes (a Cirrus VGA, 800x600, and a
second standard VGA, 1280x800) and dumps both screens: the log's lines,
the boot log, the boot screen and the desktop on both, a window opened
arriving on both, the main display named, the virtual console made
larger on the other, and one adapter beside one without a framebuffer,
either way round.
tests/476_boot_displays_runtime.mlx reads boot informations with none,
one, two, eight and too many displays and tries the rule;
tests/477_displays_fit_runtime.mlx the fitting and the bringing.

The machine is started by UEFI (EFI/BOOT/BOOTX64.EFI, image/efi.mlx) and
often has no serial line, so the kernel's messages are also drawn on the
firmware's framebuffer (fbcon.mlx: an 8x16 font, a grid of characters so
that a scroll never reads the adapter's memory back, the framebuffer
mapped write-combining) until a graphical program maps it, and kept in a
log (/devices/klog; klogsave writes it to boot.log on the brixfs
volumes and keeps the boot before's beside it as boot.previous.log: what
the kernel said in a boot that ended with a dark screen is read after
the next one; the service stays, `klogsave follow`, and every two seconds
writes boot.log anew where the log has grown, and beside it each home's
compositor log as compositor.NAME.log, its last megabyte at most, the
one of the boot before kept as compositor.NAME.previous.log: each file
written beside its place, synced and renamed over it, so a machine
switched off without a shutdown has them whole). `console.screen(false)` keeps a long dump off the screen (in
the log and on the serial line only). A fault of the kernel's own stops
it with a report on the screen (trap.mlx `stop`: what, where, the
registers, the callers), drawn over whatever is there.

The log is handed to another computer of the same network, without a
reboot and without a photograph, by logserve
(projects/brix/tools/logserve). It is no service: a person starts it at
a terminal when there is something to hand over, and ends it with
Ctrl+C.

    logserve [PORT]

answers HTTP on the port (8080) and says where: "open
http://10.10.36.57:8080/all on another computer of this network" (the
link's address; a link without an address yet or without a cable is
said, and the address when it has come). A browser or curl there gets

    /all                 everything below in one text, a heading line
                         ("==== /klog: ... ====") before each part and
                         "==== end ====" after the last: the one to copy
                         and send
    /gpu                 the log's lines that begin with "gpu:" (the
                         graphics driver's read-out)
    /gpu.rom             the graphics card's video BIOS ROM as the
                         kernel read it at boot (/devices/gpurom): not
                         a text, a file to save and send
                         (`curl -o gpu.rom http://ADDRESS:8080/gpu.rom`)
    /klog                the kernel log, whole
    /boot.log            the files of these names at the top of the
    /boot.previous.log   mounted volumes, where klogsave writes (a
                         megabyte of each at most; in /all, a boot.log
                         that is the beginning of the log above is
                         named and not repeated)
    /system              what sysinfo says, and each network link's
                         record in words
    /                    a page that lists these

and nothing else: the pages are these fixed ones, read-only (a
request's path is never opened as a file, every other path is 404,
methods other than GET and HEAD are refused), and nothing is written.
While it runs, everyone on the network can read the log; it says so
when it starts, and each request in a line. Where the other computer
cannot reach the machine, the machine connects out and writes the /all
text:

    nc -l 9000 > brix.txt                (on the other computer)
    logserve send 192.168.1.20 9000      (in brixOS: its address and port)

It uses brixOS's own socket calls and the one wait: several clients at
a time, each within time limits, so one that says nothing or stops
reading keeps nobody waiting. Each turn of its loop gives back the
values it made (std.turns), and a text asks the machine before it
grows: where there is no memory for an answer the client is told so
(503) and logserve goes on (tools/check_brix_logserve.sh, on virtio
and igb; tests/461_logserve_runtime.mlx).

The loader hands the kernel the ACPI tables' root from the firmware's
configuration table (a UEFI firmware keeps none in the BIOS area), so the
other processors are found and started there too (smp.mlx: the XSDT, the
MADT's local APIC and x2APIC entries). The local APICs are reached the
way the firmware left them: their registers in memory, or, in x2APIC
mode, as model-specific registers (IPIs with 32-bit ids, the timer, the
end of an interrupt); this second way is written to the manuals and has
not run anywhere yet (QEMU's emulation here has no x2APIC).
/system/settings/processors (a number) limits how many run the kernel.

    tools/brix-diag-efi.sh

writes two images for such a machine beside the build's: BOOTX64-diag.EFI
(no graphical session: the kernel's log stays on the screen to be read or
photographed) and BOOTX64-console.EFI (mlx-console on the screen: a
shell with the USB keyboard; `cat /devices/klog` shows the log). Both
run on one processor and carry the GPU's firmware. (What the GPU's
driver does with the display is chosen in them as in the build's image,
at boot: below.)

The GPU (gpu.mlx: an AMD Radeon, Polaris) is found and its register path
tried; its driver is built in stages, and what the next ones stand on is
there: its apertures in the kernel's view, memory in one piece for what
the card reads and writes (`gpu.dma`), its firmware from the boot
archive by name (`Archive.find`), a vector for its interrupt
(layout.Vector.GPU, `Pci.enableMsi`, `smp.localApic`). The firmware's
picture is the console and the desktop's screen: the file's head says
what must not be done to the card while it is, and where to read that a
boot which keeps the firmware's picture writes no register of the
display.

Its display controller (DCE 11.2) is read at every boot and set to the
monitor's own mode, unless the boot's choice keeps the firmware's
picture (gpu_display.mlx reads, gpu_mode.mlx plans,
gpu_set.mlx writes; the register numbers and fields are those of Linux's
dce_11_2_d.h, dce_11_2_sh_mask.h, vid.h and gmc_8_1_d.h, looked up there
and held against them by tools/check_gpu_registers.py; only a Polaris
card's is read, on another AMD card the same numbers are other
registers and the log says that it is not read). For every
controller that is on the log says the timing (the size shown, the
totals, blanking and sync), the primary surface (its address in the
card's memory, pitch, extent, control word), the viewport and what it
is to fill, the scaler (mode, taps, ratios, borders) with the line
buffer before it, the encoder it goes out by (DisplayPort with its
lanes, or TMDS) and the frames it counts in a second with the pixel
clock that follows (measured: the PLL's dividers are not read). Then
one line says what it shows:

    gpu: controller 0 shows 3840x1080 from a picture of 1280x960: the card scales
    gpu: controller 0 shows a picture of 1280x960 as it is: the monitor is sent 1280x960

Numbers that do not fit together (a total smaller than what is shown, a
viewport that is not the firmware's picture, an address outside the
aperture) are not concluded from: "gpu: the read-out is not plausible
(...): the register map needs correcting".

The monitor's own timing is its EDID's (edid.mlx: the detailed timings
of the base block, of a CTA-861 and of a DisplayID extension block; the
monitor's own size is its preferred timing's, and of the timings of that
size the one with the lowest rate of 50 Hz or more is taken, which asks
least of the link; an interlaced one and one for stereo glasses are
passed over):

    gpu: the monitor's own timing is 3840x1080 at 60.00 Hz: pixel clock 266640 kHz, h 3840 4000 (front 48 sync 32 +), v 1080 1111 (front 3 sync 10 -)

(OVMF has no EDID for QEMU's display. tools/check_brix_efi.sh tries the
loader's way all the same: a test image's loader gives the firmware an
EDID first, `brix-image --test-edid=FILE`. Where the loader passes none
on, the kernel takes the Bochs adapter's own, QEMU's `-device
VGA,edid=on,xres=3840,yres=1080`.)

From the read-out and that timing the kernel makes a plan and says it
(for the card that shows the picture the kernel draws on: where the
firmware's console is another adapter's, the EDID is that one's
monitor's and nothing is planned).
There are two situations. (a) The controller runs the monitor's own
timing and the card scales the firmware's small picture: a picture of
the timing's size needs a surface of that size, the viewport, the scaler
off, and for the long rows the line buffer's whole memory, more buffers
and safe urgency marks, on the running controller. (b) The controller
runs the small picture's timing: the pixel clock, the timing and the
stream have to be set too. That is planned for DisplayPort, where this
controller makes the pixel clock by a DTO (a phase over a modulo: two
registers), and only when the link the firmware trained has room for the
new clock (lanes times rate times 8/10 over the bits a pixel; the rate
is not in a register of its own and is worked out from the stream's M
and N and the pixel clock). A link
that is too slow, or is not trained, is taken down and trained by the
driver itself at the rate and lanes the timing needs ("A DisplayPort
link trained by the driver", below), when the monitor answers on its AUX
channel.
On an HDMI or DVI output (TMDS) the pixel clock is a PLL's and is the
link's clock too: the output is taken down, the PLL set, the timing set
and the output brought up again, and the PLL, the transmitter, the
timing and the controller's stop and start are the work of small
programs in the card's own video BIOS ROM (below), which Linux runs for
them and so does the kernel. Such a plan is made at every boot, table
runs among its writes, and is complete only when everything is as the
sequence needs it: the ROM read and its tables there in the revisions
their parameters are known for, the ROM naming the connector behind the
encoder, the controller's clock being that encoder's PLL's, a timing the
link carries. The monitor's own timing is taken when a TMDS link carries
it without scrambling (HDMI below 340 MHz, below 300 MHz unless the ROM
says the output may send more, and no more than the monitor's EDID names
as its highest clock; DVI signalling to 165 MHz); when not, another of
the EDID's timings of the same size that it does carry (the lowest rate
of 50 Hz or more, else the highest), and the log says which and why.
The signalling: HDMI when the monitor's EDID has the HDMI block and the
card's straps allow it, at any clock and whatever the firmware sent (as
Linux chooses), DVI otherwise; a DisplayPort connector's adapter that was
not asked keeps the firmware's signalling for a clock up to 165 MHz. RGB
at eight bits, no pixel sent twice.
The HDMI block is in an extension block of the EDID, and a firmware may
give the loader the first block alone (the user's machine does: "gpu:
whether the monitor is an HDMI one was not read: its EDID has 1
extension block, the loader passed on 0"). Until the driver reads the
EDID itself, this is the rule for that case, ours: on an HDMI connector
(one link) a monitor whose own timing needs more than a DVI link's
165 MHz is taken to be an HDMI one, and the log says that this was not
read ("gpu: the monitor's HDMI block was not read ...: taken to be an
HDMI monitor"). Not when every block was there and none said HDMI, not
on a DVI connector or through an adapter, not against the card's
straps, and not for a timing a DVI link carries.

    gpu: plan (a): the controller runs this timing already; a picture of 3840x1080 at 0x500000 of the aperture, the scaler off: 38 writes would do it
    gpu: plan (b, DisplayPort): the link has 4 lanes at 2.70 Gbit/s (by M 0x3333 over N 0x8000), room for 360000 kHz at 24 bits: 266640 kHz fits
    gpu: plan (b, DisplayPort): the pixel clock from 108000 to 266640 kHz (the DTO's phase from 108000000 to 266640000), the timing, the stream stopped and started, a picture of 3840x1080 at 0x500000 of the aperture, the scaler off: 63 writes would do it
    gpu: the monitor says it is an HDMI one, up to 300 MHz
    gpu: plan (b, TMDS): HDMI signalling at 266640 kHz (now DVI at 107960 kHz), the clock's PLL, the timing and the transmitter by the card's own tables, a picture of 3840x1080 at 0x500000 of the aperture, the scaler off: 7 table runs and 86 writes would do it
    gpu: plan (b, TMDS): nothing would be set: table SetPixelClock is revision 1.6 in this ROM: what it is told is known here for content revision 7 only

The plan's steps, a line each ("gpu: would write 1b9d = 00000100 (the
controller's picture blanked)", "gpu: would set 4e47 & 00070000 =
00030000 (the back end's mode)" for a field set in the word as it then
stands, "gpu: would run SetPixelClock with a0 af 28 00 18 21 03 00 ...
(the pixel clock's PLL set)" for a table with the bytes it is told),
what a TMDS plan found on the way ("gpu: DIG 4 is UNIPHY E; the ROM puts
a connector of the kind "HDMI" behind it, hot plug line 2 ...", the
clock and timing the way back would ask for, the firmware's scratch
words, what the output carries, the display clock), the table runs of
the way back ("gpu: on the way back would run ...") and the registers
themselves ("gpu: raw 1b80: 00000f9f ...": a register's number, then its
value and those of the registers after it) are in the log only
(/devices/klog, boot.log); a shell shows them by themselves with

    while read l; do case "$l" in "gpu: raw"*|"gpu: would "*|"gpu: on the way back"*) echo "$l";; esac; done < /devices/klog

The steps' order and locks are those of Linux's display core
(gpu_mode.mlx names the function each one follows, and says where Linux
hands a step to the firmware's tables and the registers are written
directly instead). (The read-out's own "next stage" and "would set"
lines are the stage's before; the plan says more.)

None of this writes to the card, and none of it runs a table of the
card's: reading and planning are the same at every boot. What is done
with the plan is the boot's choice.

### One image, and the choice at boot

There is one image, BOOTX64.EFI, and what the GPU's driver does with the
display is chosen in it, at boot (display_choice.mlx). The choice says
how far the driver goes and nothing else: which output the monitor is on
and what kind of signal it takes is never chosen, by no key, no setting
and no word in the image; the driver reads that at every boot and takes
the path that follows from it.

    native      the monitor's own mode: a plan that is complete is
                carried out; where it is not, one line says why and the
                firmware's picture stays. What the image does by itself.
    firmware    the firmware's picture is kept: no register of the
                display is written and no table of the card's is run.
    rehearsal   the firmware's own mode set again by the same steps,
                the card's own tables among them (on HDMI and DVI the
                clock, timing and transmitter by the tables; on
                DisplayPort the firmware's own link taken down and
                trained again at its own rate and lanes): the screen
                goes dark for a moment and comes back as it was. Nothing
                new is asked of the monitor.
    ask         the monitor only asked, nothing set: on a DisplayPort
                output what the monitor says of itself over its AUX
                channel is read and said. The firmware's picture is
                kept. (On HDMI and DVI there is nothing to ask.)

The choice is the first of these that names one:

1. A key held or tapped while the machine starts: F firmware, N native,
   R rehearsal, A ask, either case. The loader reads the firmware's
   keyboard as its first act (image/efi.mlx's choice part: every key the
   firmware has kept, then for three tenths of a second more when none
   of ours was among them) and says on the firmware's console what it
   took ("brixOS: display: the firmware's picture is kept (F),
   remembered"). A firmware may throw away what was typed while it
   started (OVMF keeps only the keys of its last moments before the
   image): hold the key down, or tap it, from switching on until
   brixOS's first lines are there, rather than pressing it once.
2. What a key at an earlier start left in the machine: F and N are
   remembered, R and A hold for their one boot and change nothing that
   is remembered. The memory is the firmware's own, a UEFI variable
   (BrixDisplay under 4e1050e5-03af-4698-8f99-584a105df8f3, non-volatile,
   one byte: the letter F or N; written only when it changes). It goes
   with the machine, not with the disk or the image, and the firmware's
   shell shows it (`dmpstore BrixDisplay -guid
   4e1050e5-03af-4698-8f99-584a105df8f3`).
3. The image's file settings/gpu, whose first word is one of the four
   names: for someone who builds an image with a fixed choice. The
   build's own image has no such file.
4. native.

(A mode confirmed while the system ran is remembered and set at the
next boots in place of the monitor's own; N pressed at a start forgets
it, F leaves it unset: "A display's mode while the system runs", below.)

The kernel says the choice at every boot, with the key that changes it:

    gpu: this boot: the monitor's own mode (the default; F while the machine starts keeps the firmware's picture)
    gpu: this boot: the firmware's picture is kept (F was pressed at an earlier start and is remembered; N sets the monitor's own mode again)
    gpu: this boot: the firmware's own mode set again by the card's tables (R was pressed at this start and holds for this boot only)

and after it, a line each, what was not as it should be for the loader:
a firmware that gave it no keyboard or no variable store ("gpu: the
firmware gave the loader no keyboard to read: a key while the machine
starts is not seen on this machine"), one that did not take the key to
remember ("gpu: the firmware's variable store did not take F to remember
(status 8: write protected)": the key then holds for that boot only),
something remembered that is no choice (passed over; F or N writes it
anew). How long the loader looked is in the log alone ("gpu: the loader
looked for a key for 302 ms and saw none of F, N, R and A": what a boot
without a key takes longer by; with a key it does not wait), and on a
machine without such a card so is the choice ("gpu: no card of ours to
set a mode on; this boot: ..."). Started by a Multiboot loader there is
no loader of ours and no key: the image's word, else native.

With the choice native and a plan that is complete, the kernel carries
the plan out before any program runs (gpu_set.mlx): the new picture's
memory is cleared, each write is read
back, each state waited for has its time, and afterwards the
controller's frame counter must run at the planned rate and the memory
interface must not say that it ran dry. When anything of that fails the
firmware's state is put back, every register from the value read before,
and the log says what failed and what came back. When it holds, the
kernel's display is the new picture from there on: the console is drawn
again on it, and /devices/framebuffer gives the programs the monitor's
own size. A plan that is not complete is not carried out, and one line
says why ("gpu: the monitor's own mode is not set, the firmware's
picture stays: the link is too slow: it has to be trained again, but the
monitor does not answer on its AUX channel").

A TMDS output's plan is carried out with more care still, since the
card's own tables do part of it and nobody has seen them run here on a
card: a table that does not run to its end, or runs to it and wrote
nothing, ends the change; so does a transmitter or a controller that
does not follow its table, a controller that is not on the encoder's
PLL after the pixel clock's table, timing words that are not what the
timing's table was told, and frames that do not count at the planned
rate while the transmitter is still off (a PLL cannot be read: there its
clock is measured, before the monitor is sent anything). The way back is
the same sequence towards the firmware's state: the tables are told the
firmware's timing, signalling and clock (the clock as it was measured,
in whole 10 kHz), and every register the kernel wrote itself gets the
firmware's value again. What cannot be read back is said as such: the
PLL's and the transmitter's own settings are then what the tables made
for that clock. The screen is dark while the output is down (a tenth of
a second at least, so that the monitor sees the signal gone); what each
table did, each state waited for and how long it took is in the log
alone. How long it can be dark at most is bounded whatever the card
does, and said before the first write: a state is waited for a tenth of
a second at most and a table is given two seconds and no more, which
for seven tables comes to "the screen is dark meanwhile, 18 s at most
(and 18 s more at most if the firmware's state has to be put back)".
After that the kernel goes on starting in any case.

On the machine there is nothing to prepare and nothing to copy but the
one image: it is started, and the screen says what happens.

- By itself, without a key. The "gpu:" lines say the monitor's timing,
  the controller's lines, the video BIOS's line, the choice ("gpu: this
  boot: the monitor's own mode (the default; ...)") and the plan: "gpu:
  plan (b, TMDS): ... 7 table runs and 86 writes would do it", or
  "nothing would be set: ..." with the reason. A complete plan is
  carried out at once ("gpu: setting the monitor's own mode: carrying
  out the plan's 7 table runs and 86 writes; the screen is dark
  meanwhile, 18 s at most (...)"): the screen goes dark, and the desktop
  at the monitor's own size is the success; the log says "gpu:
  controller 0 shows a picture of 3840x1080 as it is, ... the monitor's
  own mode is set (7 table runs, 86 writes, each read back)". Where the
  plan is not complete the firmware's picture stays, and the line that
  says why is what to send (with the log and the card's ROM: logserve's
  /all and /gpu.rom, or boot.log and gpu.rom from a brixfs volume; with
  the ROM every table the plan runs can be run on the host first,
  against Linux's own interpreter, tools/check_atom_reference.sh).
- R, for who wants the smaller step first: held while the machine
  starts, it has the firmware's own mode set again by the same steps
  (the plan line then begins "gpu: plan (the firmware's own mode set
  again): ..."). The screen goes dark for a moment and comes back as it
  was. Nothing new is asked of the monitor; it shows that the card's
  tables run here, that the output goes off and comes back and that the
  checks hold on this card. The line that says so: "gpu: controller 0
  runs the firmware's own mode again, set by the card's tables, ... the
  picture is where it was". (It does not show that the PLL takes another
  clock: the one asked for is the one that runs.) R holds for that one
  boot.
- F keeps the firmware's picture, at that start and at every one after
  it; N at a start sets the monitor's own mode again.

So the order of trials is keys, not images: R first if one wants to,
then nothing (or N, where F is remembered).

If it fails and the picture comes back, the screen says why ("gpu: step
24 of 108 failed (...): run SetPixelClock with ...") and what came back
("gpu: the firmware's state is back (...)"). If the screen stays dark:
wait until the disk is quiet (the system goes on starting behind the
dark screen, and klogsave writes that boot's log), then restart and hold
F down while the machine starts. That boot writes nothing to the display
and shows the firmware's picture, as every boot after it does until N is
pressed at a start. (Should F not be taken, the picture dark again: the
firmware did not give the loader the key. Its setup has the switches for
that, a USB keyboard served while it starts and its fast boot off; the
log of such a boot says what the loader saw, "gpu: the loader looked for
a key for ... ms and saw none of F, N, R and A", or that it had no
keyboard at all.) klogsave has kept the dark boot's log as
boot.previous.log on the brixfs volumes (`cat
/volumes/NAME/boot.previous.log`, or logserve's /boot.previous.log; the
boot after that one overwrites it, klogsave run again by hand does not).
That file is what to send back, whole: its "gpu:" lines say each table's
run and where one stopped ("gpu: table SetPixelClock (...) was stopped
after too long at 0x... of the ROM (opcode ...)"), each state waited
for, the frames counted with the output off and the timing's words as
the table left them, and at the end one of four things: the firmware's
state is back (said only when everything the way back looked for was
there and the controller counts frames as before); it is NOT known to be
back (every register the kernel wrote has the firmware's value again,
but something the way back looked for was not there, a transmitter that
did not come on after its table, say: "gpu: on the way back, not as it
should be (the way goes on): ..." names each); it is NOT all back, with
the registers that differ; or "the way back did not come to its end: the
output is left as that left it until a restart", after a table that
could not be run on the way back either. A screen that stays dark although the log says the monitor's own
mode is set means the monitor does not take the signal: nothing comes
back from a monitor on a TMDS link, so the kernel cannot see that; the
log with the plan's lines is what to send then too.

Not done yet for a TMDS output: a clock of 340 MHz and more (HDMI
scrambles there and the monitor has to be told over its DDC lines; there
is no I2C here), two DVI links, more than eight bits a colour and YCbCr,
a monitor plugged in later or another one (the plan is for the
monitor the firmware showed its picture on), and a way to take the new
mode back within the same boot when the monitor shows nothing though
every register is right (someone would have to confirm the picture, and
the kernel sets the mode before it has a keyboard: F at the next start
is the way back). The tables that Linux runs once at its
start and this driver leaves to the firmware's own start (the
transmitter's "init", the power gate) are not run.

### A DisplayPort link trained by the driver

On a DisplayPort output the monitor can be asked: it has a side channel,
the AUX channel, and registers of its own behind it. The driver talks to
it by the card's registers (gpu_aux.mlx), on the channel and the hot
plug line the card's ROM names for the connector behind the output the
firmware's picture leaves by (never by the output's number: a card
wires them as it likes). It asks at every boot whose choice is not
"firmware", before the plan is made:

    gpu: hot plug line 2 reads high (sense 1, delayed 1; its block is on)
    gpu: AUX 1: on, watching hot plug line 2, pins in AUX mode, free, receive window 1 (control 0x100001)
    gpu: AUX 1: the data word read 0x0 before the first request, 0x0 before its reply
    gpu: the monitor's capabilities: 12 14 c4 01 00 00 01 00 00 00 00 00 00 00 00 00
    gpu: the monitor: DisplayPort 1.2, up to 5.40 Gbit/s on 4 lanes, patterns up to 3, enhanced framing, downspread
    gpu: the monitor holds 1.62 Gbit/s on 2 lanes, all locked (status 77 00 01 01 00 00), power on

and reads the monitor's EDID the same way (it is this output's monitor,
whatever the loader passed on: with two adapters the loader's may be
another's). What the monitor says decides with the card's words which
case the link is, and the plan says it:

- kept: the monitor holds the link the card's words give, every lane
  locked, and it has room for the new clock. The clock, the timing and
  the picture are set by registers alone, as before; afterwards the
  monitor's lanes are read once more. Lanes that are not locked then:
  the registers are put back, and if the lanes are still not locked the
  firmware's own link is taken down and trained again.
- trained again: the link is too slow. "gpu: plan (b, DisplayPort): the
  link is too slow: it is taken down and trained at 2.70 Gbit/s on 4
  lanes (the lowest rate and the fewest lanes that carry 266640 kHz; the
  most both ends have is 5.40 Gbit/s on 4 lanes; ...)". The choice of
  rate and lanes is Linux's: the lowest rate that does it, with as few
  lanes as that rate needs, within what the card's ROM allows the
  encoder and what the monitor says it can.
- trained: the card says the link is not trained, or the monitor holds
  no link or has lost its lanes. A link that has room is trained too
  when the display clock has to be raised (below).
- refused, with the reason in one line: a monitor that does not answer
  or is none to train (a hub, an embedded panel, three lanes), one that
  holds another link than the card's words give (the way back would not
  be known), a ROM that does not name the connector, its channel and
  its line, a transmitter's table of another revision than 6, no rate
  and lanes that carry the timing, a display clock that would have to
  be raised above the ROM's own figure, or raised for a link that is
  kept and cannot be trained, several streams.
  Without an answer a link that has room is still kept, on the card's
  word, as before there was a way to ask.

The display clock decides more than it seems to. The new rows need it
at 1.2 times their pixel clock whatever the link does. The RX 580 these
trials are made on has 118032 kHz as its firmware leaves it, and
3840x1080 at 270270 kHz needs 326350 kHz, so the plan raises it as the
HDMI plan does, with the card's SetDCEClock table run twice (the clock,
then the DisplayPort reference clock), before anything of the output is
touched:

    gpu: the display clock is 118032 kHz (the ROM's own figure 626100 kHz): 270270 kHz needs 326350, which it is not: it is raised to that

The second run also sets the reference clock that the stream's pixel
clock is divided from, and that clock's modulo (a ROM may leave them,
and write nothing). Both are read right after it and must be as before
("gpu: 0142 & ffffffff is 23c34600 ...");
if they are not, nothing else is done and the clock is put back. On the
user's card the table writes what is there already. A link that would
be kept is trained again instead, since a kept link is set by registers
alone; without the monitor's answer it stays refused. The way back runs
the two tables again for the clock as it was, last. A and R do not
depend on it.

A link is trained as Linux 6.6's display core trains one on these cards
(gpu_link.mlx; the plan lists what is fixed of it beforehand, "gpu:
would take the link down ...", "gpu: would train the link at ..."): the
stream stopped, the monitor told its power state D3, the transmitter
off by the card's own table (UNIPHYTransmitterControl, the one table a
DisplayPort link runs), the controller blanked, the clock and the
timing, the transmitter on at the link's rate and lanes, the monitor
woken and told the link, then the training: clock recovery with pattern
1 and equalisation with pattern 2, 3 or 4, in rounds: the lanes' drive
set by the table, the monitor told, a wait, its status read and what it
asks for taken. Its course cannot be known beforehand, so it is said as
it runs, a line a round:

    gpu: train 2.70x4, clock recovery, round 2: drive swing 1 pre 0; lanes 1 1 0 1, aligned 0, asked swing 1 1 2 1 pre 0 0 0 0
    gpu: train 2.70x4: trained in 3 + 1 rounds with pattern 3 at swing 2 pre 0; holds after 5 ms (try 1 of 4, 38 ms)
    gpu: train 2.70x4: failed at clock recovery on lane 2, which points to a lower rate (try 2 of 4; the last status 1 1 0 1, drive swing 3 pre 0)

(a lane's digit: 1 its clock recovered, 2 equalised, 4 its symbols
locked). A training that fails is tried again from the link taken down,
four times in all. Then the stream is started with M for the new rate
and the picture set; the monitor's lanes are read once more with the
picture on the link. When anything fails the way back is the same
sequence towards the firmware's state: its clock and timing, its own
link trained at its own rate and lanes, its stream. The screen is dark
from the stream's stop until the picture is shown; how long that can be
at most is said before the first write, and it is a bound, not what is
expected: a table is given two seconds and a try of a training five,
whatever the card and the monitor do, which for four tries and their
tables comes to "the screen is dark meanwhile, 104 s at most"; a
training that goes as it should takes a fraction of a second.

On the machine, with the monitor on a DisplayPort output, the order of
trials is again keys and the one image:

1. A (held while the machine starts): the monitor only asked. Nothing of
   the card is written but the AUX channel's own words (and those are
   put back). The lines above are the answer to the first question: does
   the channel work by registers on this card. "gpu: AUX 1: no answer at
   600h (status 0x...: timeout) after 32 tries" is the other answer;
   send the log either way. The plan is said too, and not carried out.
2. R: the firmware's own link taken down and trained again at its own
   rate and lanes, the clock, the timing and the picture left. The
   screen goes dark and comes back as it was: "gpu: controller 0 runs
   the firmware's own mode again, 59.979 frames a second, on its own
   link taken down and trained again at 1.62 Gbit/s on 2 lanes: the
   picture is where it was". It shows that the table's three calls and
   the training work on this card, and thereby the way back, before
   anything new is asked of the monitor.
3. Nothing (or N, where F is remembered): the monitor's own mode. The
   driver asks first by itself, and goes on only when what it learned
   allows it (the display clock raised if it has to be: above).

If it fails and the picture comes back, the screen says where ("gpu:
step 39 of 83 failed (the link's own step: clock recovery): train the
link at ...") and what came back. If the screen stays dark: as for an
HDMI output, wait until the disk is quiet, restart with F held down, and
send boot.previous.log whole. Its last "gpu:" line is one of the four
endings above; for a link there is one thing more it can say, "gpu: the
firmware's own link did not train again: the card sends its idle pattern
and the stream all the same; the monitor may show nothing until a
restart", and the state is then not called back. What cannot be the
firmware's again is said as such: the lanes' drive is the new training's
own, and a word of the back end that the training writes differently
from the firmware is named ("gpu: DIG 1's framing word holds ... where
the firmware had ... (the training's own value)").

What is taken on trust until the card has said otherwise, each said in
the log where it happens: the transmitter's "off" is told what Linux's
display core tells it at a change of mode on a link it trained itself
(DisplayPort, no clock, no lanes), which neither of Linux's two drivers
sends to a link the firmware trained; the table's "init" is not run (the
firmware's own start ran this ROM); the back end is expected to read on
after the table's "on" and off after its "off". A check of these that
fails costs the mode, not the picture, as long as the way back holds,
which is what R is there to show first.

Not done for a DisplayPort output: a setting above the first that
carries the timing when that one does not train (the log names the next;
the firmware's link is trained again instead), a monitor behind a hub
or one that carries several streams, an embedded panel, more than one
controller, a link from nothing (an output the firmware did not start:
its detection is the hot plug work's), the monitor's request for
attention later (no interrupt is served: a link lost after the boot is
not noticed), and the source's name that Linux writes to the monitor
(300h). The AUX channel by the card's table
(ProcessAuxChannelTransaction) is the second line if the registers get
no answer on this card; it is not built.

tests/480_gpu_dp_sequence_runtime.mlx holds all of that on the host,
against a card that is a table and a monitor behind its AUX channel that
is one too (tests/support/dp_monitor.mlx): each sequence write for
write, table run for table run and AUX transaction for transaction, a
failure at every one of them and the way back from each, a training that
fails in each way there is.
tests/481_gpu_dp_link_runtime.mlx holds the pieces: an AUX transaction's
register words, the tries, the EDID through the channel, the monitor's
capabilities, the arithmetic of rates and lanes, the table's blocks byte
for byte, and every reason for no plan.
tests/499_gpu_dp_clock_runtime.mlx holds the display clock raised, at
the user's card's figures, event for event, and its way back.

tests/452_gpu_display_readout_runtime.mlx reads the same from tables of
numbers on the host, tests/459_edid_timing_runtime.mlx reads EDIDs
written from the standard's layout, and
tests/460_gpu_mode_set_runtime.mlx holds both register plans' writes
against the sequences worked out from Linux's code, on a card that is a
table and can fail at every step. For a TMDS output
tests/474_gpu_tmds_sequence_runtime.mlx does the same with a ROM whose
tables write down what they were told: the whole change, write for write
and run for run, the way back from a failure at every step, tables that
write nothing, do not end or cannot be run, the rehearsal; and
tests/475_gpu_tmds_blocks_runtime.mlx holds what each table is told byte
for byte against the bytes worked out from Linux's atombios.h and
command_table.c, the timing and signalling chosen, and every reason for
no plan. tests/482_display_choice_runtime.mlx holds the choice: every
combination of key, remembered variable, image word and what the
firmware let the loader do, and the log's lines; and it runs the
loader's own part on the host, the text brix-image puts at the
application's entry, against a firmware that is a table
(tests/support/choice_firmware.mlx): every key list with every variable
and every answer to a write, a key that comes late, a keyboard that
fails, and a firmware that lacks its keyboard, its waiting, its variable
store or its console. Tests 460 and 474 hold
that a boot which keeps the firmware's picture writes nothing and runs
no table. tools/check_brix_choice.sh tries the loader's part under OVMF
in QEMU, the keys sent through QEMU's monitor: no key, F and the start
after it, R, A, N, something remembered that is no choice, an image with
settings/gpu, and a Multiboot start. (OVMF given by -bios keeps its
variables in memory, and what a loader writes is gone with QEMU; the
check gives the firmware as two flash drives, its code and a variable
store that is written.)

On this controller Linux does not write the pixel clock's PLL and the
transmitter itself: it runs small programs out of the card's own video
BIOS ROM (AtomBIOS command tables: SetPixelClock, the transmitter's and
the encoder's control and others). So does the kernel, for a TMDS
output's plan and never at a boot that keeps the firmware's picture
(gpu_blocks.mlx has what each table is told).

The ROM is read at every boot (gpu_rom.mlx), by the first of three ways
that gives one that holds: the copy the card's UEFI driver leaves in the
ACPI table VFCT (memory is read, nothing of the card); the PCI expansion
ROM (the PCI configuration's ROM word is written to learn its size and
to switch it on, and put back); the card's own ROM registers (the
management controller's index and the ROM's index are written, and put
back). No register of the display is touched, and gpu_rom.mlx's head
says why the picture cannot mind. Nothing of it depends on the slot the
card sits in or on the card being the firmware's display: the firmware's
copy is found by the card's place on the PCI bus, the expansion ROM is
switched on only at an address inside the window of the bridge before
the card (not at one a firmware merely left behind), and where there is
neither, the ROM registers give it. On a machine with a second adapter
(a board's own) the log says whether the firmware's picture is in this
card's memory or another adapter shows it; a card the firmware has not
started at all has its ROM read and kept, and nothing else of it is
read or set. A ROM holds when it begins 55 AA, has
AMD's mark and an "ATOM" header inside its length, as Linux asks, and
when its bytes add up to 0, which Linux does not ask: one whose bytes do
not add up is kept to be looked at and none of its tables is run. The
screen says which way gave it and what names it, and which of the
ROM's connectors the running controller goes out by (the numbers here
are a test's, not a card's):

    gpu: video BIOS from the firmware's ACPI table VFCT: 2048 bytes, "TEST ROM FOR BRIXOS", part number 113-TEST-001, of 2026/11/11 12:34
    gpu: controller 0 goes out by the ROM's connector 0: HDMI (transmitter UNIPHY E, DIG 4; hot plug pin 4; DDC line 4)

and the log alone (/devices/klog, logserve's /gpu) a line for each
table a mode set runs with its revision ("gpu: table SetPixelClock
(12): there, revision 1.7"), the firmware information's clocks ("gpu:
firmware information: the pixel clock PLL's reference 100000 kHz, ...")
and each connector with its transmitter, hot plug pin and DDC line
("gpu: connector 1: DisplayPort (transmitter UNIPHY A, DIG 0; ...)"),
read as Linux's display core reads them.

The ROM's bytes are the file /devices/gpurom. They are the best test
there is for the next stage, so they are easy to hand over: logserve
gives them as /gpu.rom, and klogsave writes them as gpu.rom beside
boot.log on the brixfs volumes for a machine without the network.

The tables are run by an interpreter of our own (atom.mlx: every opcode
and argument kind of Linux's atom.c, bounded on every side: nothing is
read outside the ROM, a run has a count and a time, calls a depth; a
run that fails says the table, the offset and the opcode). The card is
reached through hands the kernel fills: hands that only read stop a run
at its first write and say what it would have written, and the hands
that write do so only at a boot whose choice lets the driver write (the
monitor's own mode, or the rehearsal). (At a boot that keeps the
firmware's picture no table is run at all, not with hands that only
read either: gpu_set.mlx's head says why.)
Since the card cannot be tried in a VM, the interpreter is proven on the
host: tests/472_atom_interpreter_runtime.mlx runs tables assembled by
hand, tests/473_gpu_rom_runtime.mlx reads ROMs the test makes (damaged
ones too) by all three ways, and

    tools/check_atom_reference.sh LINUX

builds Linux 6.6's own atom.c as a program of the host (LINUX: where
its files lie; none is in this repository) and runs thousands of
generated tables through both interpreters on the same card that is a
table, holding every register read and write, every wait, the
parameters afterwards and the end of each run side by side;
`--mistakes` shows that it notices mistakes put into the interpreter on
purpose, and `LINUX ROM TABLE:WORD,WORD...` runs a real ROM's tables
through both (for the machine's own ROM, once it is handed over).
tools/check_gpu_registers.py holds the numbers of both files, and of
the parameter blocks, against Linux's.

What is not there yet: disks served by their interrupts (AHCI, NVMe: a
command is waited for), USB devices other than boot keyboards, mice and
hubs; of pointing devices, those that say where the pointer is instead
of how far it went (touchpads, tablets, touch screens), a wheel's finer
steps (HID's Resolution Multiplier) and a PS/2 mouse plugged in after
the boot (it is asked for its wheel, and told to report, at the boot
only).

(The font's glyphs were a `const` array, a value built where it was
used: each row of each character drawn built all 1520 bytes of it in the
kernel's arena, which was full after 173 characters. That, not a driver,
was the freeze after "probing storage". The table is a `var` now, and
mlx4 reads a `const` table from static data as well.)

### Where the monitor is: the connectors, hot plug, the monitor asked

Nobody chooses the output. No key, no setting and no word in the image
names HDMI or DisplayPort: the Radeon's driver looks (gpu_plug.mlx). The
card's ROM names the connectors; each connector's hot plug line says
whether something is plugged in; the encoder blocks say by which
connector the firmware's picture goes out and what is sent there. All of
that is read, nothing is written for it, so it is said at every boot,
one that keeps the firmware's picture too (the numbers here are a
test's, not a card's):

    gpu: connector 0 (HDMI, DIG 4, hot plug line 2): a monitor is plugged in; the firmware's picture goes out here
    gpu: connector 1 (DisplayPort, DIG 0, hot plug line 1): nothing is plugged in
    gpu: connector 3 (HDMI, DIG 1, hot plug line 4): something is plugged in; the firmware did not start this output
    gpu: the monitor is on the HDMI connector 0 (DIG 4, hot plug line 2): the TMDS path

The last line is the detection: where the monitor is and which path
follows. The path goes by what the output sends, not by the connector's
kind ("... the DisplayPort connector 1 (DIG 0, hot plug line 1), which
sends TMDS (an adapter is behind it): the TMDS path"). The other cases,
each said as plainly: something on a connector the firmware did not
start ("gpu: something is plugged into connector 3 (HDMI), which the
firmware did not start": what follows is the next subsection's),
nothing where the firmware's picture goes out, nothing anywhere,
several connectors with something, a firmware that started no output of
this card, a ROM without connector records.

A hot plug line is read as Linux reads it on this card (the line's
block of registers, its two sense bits), and it is judged only when
what Linux counts on stands: the block is on and the pin is the
block's. Where it does not, the line says so ("... whether something is
plugged in is not known: the line's block is off, and Linux's display
core counts on the firmware having left it on") and nothing is
concluded: the plan goes on as the firmware left things. Each line's
own words are in the log alone ("gpu: hot plug line 2: status 0x12,
control 0x10001000, filter 0xa00032 ..."). One thing follows from a
line for certain: as Linux sets no mode on an output whose line is low,
this driver does not either ("gpu: the monitor's own mode is not set:
nothing is plugged into connector 0 (HDMI), where the picture goes out
...").

The monitor is then asked for its EDID by the driver itself, over the
connector's DDC line with the card's I2C engine (gpu_ddc.mlx: the
engine as Linux's display core drives it): on every connector that
sends TMDS, and on an HDMI or DVI connector the firmware did not start
when something is plugged in. That writes words of the I2C engine and
of the line's two pins, each put back as it was found, and nothing of
a controller, a clock or a transmitter; at a boot that keeps the
firmware's picture (F) nobody is asked ("gpu: no monitor is asked for
its EDID at this boot ..."). What a monitor said:

    gpu: connector 0 (HDMI): the monitor says 3840x1080 at 60 Hz, HDMI, up to 300 MHz (EDID of 2 blocks over DDC line 2, the card's DDC2)
    gpu: connector 0 (HDMI): it is the EDID the loader passed on

("DDC line 2" is the ROM's number for the line, the same that the "gpu:
connector N: ..." line of the video BIOS says; "the card's DDC2" is
which of the card's six lines that is, the one whose pins and words are
used. The two numbers are not the same thing: on the machine this is
built on the ROM's line 0 is the card's DDC1.) The EDID read from the
connector the picture goes out by is held against the one the EFI
loader got from the firmware, and a line says which of the two the plan
is made from. The same (the line above). The same, but the firmware
gave the loader less of it:

    gpu: connector 2 (HDMI): the loader passed on the first 1 block of it alone: the plan goes by all 2, read from the connector now

(the machine this is built on does that, and what says that a monitor
is an HDMI one is in the second block: without it the plan took the
monitor for a DVI one and found no timing that fits). Another one
("... differs from the one the loader passed on (from byte 12 on): the
one read now counts, it is the monitor that is there"). Or the driver's
reading failed ("gpu: connector 0 (HDMI): nothing answers on DDC line 2,
the card's DDC2: no EDID (a monitor that is off, or none)", "... its
EDID could not be read over DDC line 2, the card's DDC2: the I2C engine
stayed busy (the engine's status 0x1)"), and the loader's counts. Where the plan goes by other bytes than
before, the monitor's own timing is said anew. A monitor's own mode no
longer needs the firmware to have read the EDID.

While brixOS runs the lines are looked at ten times a second, from the
timer's tick: two registers a line and one for all, nothing written,
and nothing at all on a machine without the card. A change is said
once, when two looks in a row agree and it has lasted as long as
Linux's filter waits (a plug on an HDMI or DVI connector half a second,
an unplug a tenth; on a DisplayPort connector the two looks), so a
bounce or a short pulse says nothing:

    gpu: the monitor was unplugged from connector 0 (HDMI): the picture still goes out there, to nothing
    gpu: something was plugged into connector 3 (HDMI)
    gpu: connector 3 (HDMI): the monitor says 3840x1080 at 60 Hz, HDMI, up to 300 MHz (EDID of 2 blocks over DDC line 3, the card's DDC6)

A line that stops saying anything is said once too, and nothing is
concluded from it until it can be read again: its block gone off, or
its two sense bits differing for longer than a filter of the block's
own could hold them apart (0.6 s, or more where the block's filter word
holds more) ("gpu: connector 0 (HDMI): its hot plug line cannot be
read any more: its two sense bits differ"; later "... can be read now:
nothing is plugged in"). The record never keeps a level the line no
longer says.

What is plugged into an HDMI or DVI connector is asked for its EDID then
(a piece of the reading each tick, some 60 ms in all; never a wait in
the timer's interrupt), once more a second later when nothing answers
at first; a reading that was under way while its monitor was pulled and
another plugged in is dropped, and the one that is there is asked. The
driver knows of every change and says it; what it does about one is
the next subsection's. Not there yet: what is behind a DisplayPort
connector the firmware did not start (a monitor or an adapter: Linux
switches a pin of the DDC line to tell), an adapter's own word about
itself, and the EDID with the two pins driven by hand where the card's
I2C engine may not be used (the log says when that is so).

None of it can be tried without the card, so it is proven on the host
against a card that is a table: tests/483_gpu_plug_detect_runtime.mlx
(every connector and line state at boot, every case of the detection,
changes over time against a clock of the test's: pulses of every length
around Linux's times, lines toggled at random with no change lost or
said twice, an hour of looks; not one write) and
tests/484_gpu_ddc_edid_runtime.mlx (the I2C engine's transfers write for
write and wait for wait as worked out from Linux's dce_i2c_hw.c, EDIDs
of one to eight blocks, everything that can go wrong on the line, on
every line and whatever the engine's words held beforehand, every word
put back). tools/check_gpu_registers.py holds the numbers of both
files against Linux's. From the machine the lines above are what tells
whether the card's hot plug blocks and its I2C engine are as Linux's
code expects: every line that begins "gpu: connector", "gpu: hot plug
line", "gpu: the monitor is", and what is said when the cable is pulled
and put back.

### The monitor followed: another output at boot, a cable moved while brixOS runs

The picture goes where the monitor is (gpu_switch.mlx), by itself, at
the default boot; nothing names an output. The card has one picture of
the kernel's (the console's and the desktop's), shown by the one
controller the firmware started: that controller stays, and only its
way out changes.

At boot, when the monitor is on another HDMI or DVI connector than the
one the firmware started and nothing is plugged in there, the plan is
made for the monitor's connector, with a new picture of the monitor's
own size, as for the firmware's output:

    gpu: the monitor is on connector 3 (HDMI), the firmware's picture goes out by connector 2 (HDMI), where nothing is plugged in: the picture is brought to the monitor
    gpu: plan (move, TMDS): connector 2 (HDMI, DIG 4, PLL 4) to connector 3 (HDMI, DIG 5, front end 5, PLL 5), controller 0 stays: HDMI signalling at 270270 kHz (now DVI at 107960 kHz), a picture of 3840x1080 at 0x500000 of the aperture, the scaler off: 9 table runs and 88 writes would do it

When the monitor is where the firmware's picture goes out, nothing of
this happens: "gpu: the picture stays on connector 2 (HDMI), where the
monitor is", and the mode set is the one of before, write for write.

While brixOS runs, when the monitor's cable is moved from one HDMI or
DVI output to another, the picture follows once the old output's line
has been low for a second and the monitor has answered on the new one:

    gpu: the monitor was unplugged from connector 2 (HDMI): the picture still goes out there, to nothing
    gpu: connector 2 (HDMI): the monitor has left and no other connector has one: the output is kept as it is (nothing is taken down)
    gpu: something was plugged into connector 3 (HDMI)
    gpu: connector 3 (HDMI): the monitor says 3840x1080 at 60 Hz, HDMI, up to 300 MHz (...)
    gpu: the monitor is on connector 3 (HDMI) now, and nothing is plugged into connector 2 (HDMI): the picture is brought there (...)
    gpu: bringing the picture to the other output: carrying out the plan's 9 table runs and 67 writes; the screen is dark meanwhile, 23 s at most (and 22 s more at most if the state of before has to be put back)
    gpu: the picture goes out by connector 3 (HDMI) now; its memory, size and pitch are as they were: no program is told

The steps are the study's (gpu-autoswitch.verified.md 4.2, 4.5, 4.6):
the new output's transmitter made ready once a boot ("init", and the
output that shows the picture checked to be still on and its frames
still counted), the new back end told its hot plug line, the old
output down, the controller stopped, the old output's PLL powered
down, the new output's PLL set, the timing, the new front end and back
end up, the picture shown where it was. (The user's ROM does nothing
for "init": that table ends at once and writes nothing, which is no
failure there; the checks after it judge it.) Every write is read back
and every table's answer looked at; when anything fails the way back
brings the picture to the output it was on ("gpu: back on connector 2
(HDMI), where no monitor is; the monitor on connector 3 (HDMI) is not
shown") and it is tried again in 5 and 30 seconds, three times in all,
or when a line or an EDID changes. When the way back itself does not
end in the state of before, nothing is tried again at that boot ("gpu:
the monitor is not followed any more at this boot: ..."), and a restart
starts from the firmware's picture. The timer's tick decides; the
change is made right after that interrupt, on the trap's way back, by
the same machinery as a mode a program asks for: every other processor
stands still while the card is written, and only then. The picture's
memory is not moved, and programs draw on as before. (Before, the whole
change ran inside the timer's interrupt, about 1.5 seconds with the
card read out first, while every other processor that came to the
kernel waited for it.)

A DisplayPort output is either end of a move too (kernel/gpu_dpwatch.mlx
and gpu_mode.mlx's "A MOVE WITH A DISPLAYPORT END"). A monitor plugged
into a DisplayPort connector is asked over the connector's AUX channel,
brought up as Linux brings it up when the firmware did not: what it can
(its DPCD) and its EDID through the channel's I2C bridge.

    gpu: connector 0 (DisplayPort): the monitor says 3840x1080 at 60 Hz over its AUX channel 1 (DisplayPort 1.2, up to 5.40 Gbit/s on 4 lanes; EDID of 2 blocks)
    gpu: the monitor is on connector 0 (DisplayPort) now, and nothing is plugged into connector 2 (HDMI): the picture is brought there (...)
    gpu: controller 0 shows a picture of 3840x1080 as it is, 59.998 frames a second: the picture goes out by the new output, on a link trained at 2.70 Gbit/s on 4 lanes (...)

To DisplayPort: the display clock raised as the DisplayPort plan raises
it, the old output down, the controller's clock the DTO's, the timing,
the link trained (gpu_link.mlx), the stream on. From DisplayPort to HDMI
or DVI: the stream, the link and the transmitter off as Linux takes them
down, the new output's PLL the clock. From one DisplayPort output to the
other: the old link down, the new one trained, the controller running on
the DTO throughout. The way back after a failure brings the old output
up again, a DisplayPort one trained at its own rate and lanes (with
nothing on its line that training cannot end, and the log says so).

The hot plug line of the DisplayPort output that shows the picture is
read as Linux reads it: a long pulse is a plug or an unplug, as for
HDMI; a short pulse (the monitor asks to be looked at) and, every 2 s,
a look of our own read the sink count and the lanes over AUX, one line
each when there is something to say, and a lost link is trained again at
the rate and lanes it ran:

    gpu: connector 0 (DisplayPort): a short pulse of its hot plug line (the monitor asks to be looked at): sink count 1, lanes 7 7 7 7, aligned: the link holds
    gpu: connector 0 (DisplayPort): its lanes looked at: sink count 1, lanes 0 0 0 0, not aligned: the link is lost (the monitor is on): it is trained again at the rate and lanes it ran

A link that does not train again (a monitor set to another input keeps
its line high and its lanes unlocked) is tried once and then left until
the monitor pulses its line or comes back on it, so that the desktop
does not stand still every 2 s:

    gpu: connector 0 (DisplayPort): its link did not train again: the looks every 2 s leave it now; it is trained again when the monitor pulses its hot plug line or comes back on it

When the monitor's own timing needs more than the link both ends have,
another timing of its size from its EDID is taken, as on HDMI.

The display's mode is changed on a DisplayPort output as on HDMI (the
display tool, the Display page): the link that runs is kept when it has
room for the mode, else trained for it.

A monitor switched off and on, or to another input and back, on the
same output: its EDID is read again; the same monitor, an output that
still sends: nothing is written ("gpu: connector 2 (HDMI): the monitor
is back after 3000 ms with its line low; the output sent all along:
nothing is written"). Nothing more is needed for HDMI and DVI below 340
MHz: the output never stopped. An output found not sending any more
(the driver never takes it down; something else would have) is said,
and setting its mode again is tried; a plan starts from the output that
runs, so with its back end off that is refused and said, and a restart
sets it. A monitor whose line never moves is not seen and needs
nothing.

What the driver does not do, and says when it meets it:

- a second monitor while the first shows the picture: "gpu: a second
  monitor on connector 3 (HDMI), 1920x1080: it is not driven (one
  picture, on connector 2 (HDMI))";
- a monitor of another size than the picture while brixOS runs: the
  picture keeps its size (the programs drawing on it would have to be
  told), it stays where it goes out, and "a restart gives the monitor
  its own mode";
- a monitor on a DisplayPort connector that does not answer on its AUX
  channel (one that is off, an adapter to HDMI or DVI): "it is not
  driven"; several streams on one DisplayPort link are not there;
- another monitor of the picture's size plugged into the DisplayPort
  output that shows the picture keeps the timing that runs ("a timing of
  its own on this DisplayPort output is set at the next start");
- a DVI monitor that needs two links (above 165 MHz): no timing fits,
  said by the plan;
- a card whose firmware started none of its outputs: no controller of it
  runs, and none is started from nothing.

At a boot that keeps the firmware's picture (F) nobody is asked and
nothing is written; the log says what the default boot would do ("...
this boot writes nothing, so the picture stays (a boot of the monitor's
own mode would bring it there, if its EDID holds)"), at boot and while
brixOS runs. The trial choices ask and do not follow.

The proof is on the host, against the user's whole card as a table:
tests/485_gpu_switch_runtime.mlx (the boot's cases; the cable moved
from HDMI to HDMI and back and to DVI and back, every table run in
order with its block; off and on, another input; a second monitor;
pulled and plugged in again; a failure at every write and every table
run of a move, with the state of before back after each) and
tests/486_gpu_switch_plan_runtime.mlx (the plan byte for byte against
the study, which controller, front end and PLL at the edges, every
refusal, the same-size rule) and tests/510_gpu_dp_switch_runtime.mlx
(DisplayPort at either end, at boot and while brixOS runs, the tables in
the display core's order, every table run of each move refused in turn,
the short and long pulses, a mode change on DisplayPort). From the
machine, what tells whether it
works: the lines above, and everything between "the picture is brought
there" and "the picture goes out by" (the log, fetched over the network
when the screen stays dark).

### The card's engines: when they come up, and how far (the digits)

The first steps toward a Radeon that takes commands (kernel/
gpu_engines.mlx, gpu_smc_sdma.mlx, gpu_compute.mlx, gpu_graphics.mlx and
gpu_first_space.mlx, after the study of the kernel's part of that, its
section 8, worked out from Linux 6.6's amdgpu).

They come up at every boot by themselves, all eight stages, once the
system runs. The kernel's start only reads the card (S0, below). The
init asks the kernel for the stages when its boot splash is on the
screen and before it starts the first service (the native call
system_graphics, number 87, the first process's alone: kernel/
gpu_later.mlx; projects/init/graphics.mlx). The stages then run as at a
boot with a digit, the same steps with the same writes, on the processor
that asked, with every other processor held still and the hot plug's
tick off the card. Their lines go into the kernel's log alone, neither
on the screen nor on the serial line. The picture's frames and the
memory interface's underflow bit are watched around every step, as at a
boot with a digit; the sum over the picture's memory is not taken (on
the RX 580 it takes 2.8 s a look for a picture of 3840x1080, and the
picture is the splash's by then, which says nothing of a step). The
machine stands still for the stages' time, about ten seconds on the RX
580 by the steps' own times at a boot with 7 held (stage 8's steps come
on top; their lines say their own times): the splash says
"Starting the graphics card" and does not move, then goes on. The
kernel's log has a line before the steps ("gpu: the system asks for the
card's engines: the stages run now as at a boot with a digit, ...") and
one after them ("gpu: the card's engines for the system: up to stage 8
of 8, programs' work is served; the machine stood still for ... ms"),
and the init's says what the kernel answered ("impulse: the graphics
card's engines: brought up, stage 8, programs' work on the card is
served; the machine stood still for ... ms"). Where stage 8 does not
raise the engine clock (its step refused or failed, below), programs'
work is served all the same and the line says so ("up to stage 7 of 8
(the engine clock was not raised: the step's line is above), programs'
work is served at the clocks the firmware left"). A step that fails is
caught and said as at a boot with a digit; the init goes on whatever the
answer, and the desktop composes on the processor then. The stages run
once a boot: a second request answers how they stand and runs nothing.

A digit held while the machine starts says otherwise for that boot; it
is read by the same loader as F, N, R and A, holds for that boot only
and is never remembered (projects/brix/engine_choice.mlx; the word
Info.STAGE):

- no digit: every stage, when the system asks, as above. That is so
  where a loader of ours read a keyboard. Where 0 could not be held
  (Multiboot or a loader from before the digits, a firmware that gives
  the loader no keyboard) nothing is started by itself and the boot is
  one of stage 0, as it always was: a card that hangs the machine in its
  stages would hang it at every start there.
- 0: stage 0, the way out on a machine whose card does not come up, and
  what the kernel's start does at a boot without a digit too. The card's
  SMC, memory controller, GART, interrupt ring, engines, ROM numbers,
  temperature and firmware files are read and said ("gpu: step S0: card
  as found: ..."). Nothing is written but three index words, each put
  back. (At a boot without a digit a card that a start before this one
  left running is halted there as well, as at any boot that goes beyond
  stage 0.)
- 1 to 8: that stage while the kernel starts, before the first program,
  with every line on the screen and the picture's memory summed around
  each step: for looking at a stage step by step, and for a machine that
  stands still in the request (the last line on the screen is then the
  last step that ended). The stages:
- 1: stage 1. The card's memory seen by the processor is divided: the
  display keeps all but the top 64 MiB, the driver takes those ("gpu:
  step M1"); then the GART is turned on ("gpu: step M2"). Before the
  GART, M2 writes the host path's 160 surface words (32 records of the
  path the processor's accesses to the card's memory take) to 0, as
  Linux does at every boot without looking. S0 says them first: one line
  for each run of records that hold the same words, with the words that
  are not 0 and the sixth word of each record, which Linux leaves alone.
  When any of the 160 is not 0, M2 measures the picture (its frames and
  the sum of its memory) and the processor's way to the card's memory (a
  pattern at the driver's part, read back through the aperture and
  through the index window) before the clear and after it. If anything
  differs, the words are written back, M2 is refused and its line says
  what differed ("gpu: step M2 refused: with the host path's surface
  words cleared, ..."). Otherwise the log says "gpu: host path cleared
  as Linux does: ..." and M2 goes on to the GART.
- 2: stage 2, the interrupt ring as well ("gpu: step I1").
- 3: stage 3. The card's SMC is given its firmware and started ("gpu:
  step F1"), then it loads the engines' firmware ("gpu: step F2"). The
  engines are halted again afterwards, as Linux stops them. First, with
  the RLC as the SMC left it (running, not in safe mode), the coarse
  clock gating is turned off as Linux's golden rows have it, as Linux
  writes them before its RLC start, so that the RLC itself turns the
  block's clocks on (written with the RLC stopped, nothing wakes the 3D
  pipe: on the RX 580 its PFP then stood at its first register read in
  G5). Then the RLC is asked into safe mode so that the graphics block's
  clock stays on (the RLC's firmware gates it while the block is idle; a
  stop without it froze the RX 580 at the next register of the block's),
  the processors are halted and the RLC stopped. Nothing runs on them
  yet. Four lines on the screen say the RLC's state before the stop,
  with the gating off, in safe mode and after it; the log has a line before each of
  the halt's register accesses ("gpu: F2 at: ..."). On a
  card with the AVFS fuse, as the RX 580 here has, F1 then writes
  Linux's default voltage and clock levels into the SMC's table, as
  every Linux start of such a card does before the engines' firmware is
  loaded (one line, "gpu: SMC: Linux's AVFS levels written into its
  table at 0x3f294: ..."). They are entries of the SMC's power
  management, which nothing here turns on; no message goes with them,
  and each word is read back. If they do not hold, F1 puts back the
  words they changed and fails.
- 4: stage 4, the two copy engines run: one by itself first ("gpu: step
  D1"), then both, with a fill and a copy of the card's memory checked
  by the processor ("gpu: step D2").
- 5: stage 5, the graphics
  block's settings ("gpu: step G1"), its RLC ("gpu: step G2"), the compute
  processor with its KIQ and compute ring 0 ("gpu: step G3"), and a small
  program of the card's run on that ring, its end and its interrupt
  checked ("gpu: step G4"). When copy engine 0 does not read its ring at
  such a boot, G1 and G2 come first and D1 is tried once more; the log
  says which order worked. G1 reads back every register it wrote, each
  under the queue selector it was written under; the driver keeps that
  selector itself, since the card reads SRBM_GFX_CNTL as 0. A register
  that does not hold is named with what it read and its selector. The
  address spaces 8 to 15 are set as Linux's init_compute_vmid sets them
  for its other subsystem, which Linux never reads back and nothing here
  runs in: where their words do not hold, G1 says each one ("gpu: G1:
  the address spaces of the other subsystem ...") and goes on. G3 takes
  ring 0's read pointer from the copy the card writes back, or, where
  that copy lags (the card writes it a block of the ring at a time), from
  the queue's own register; its line says which. On the RX 580 the
  copy still reads 0 after ring 0's 256-word test, and spaces 8 to 15
  read SH_MEM_CONFIG 0x5a for Linux's 0x5e (the card has no PRIVATE_ATC
  bit). G5 takes the graphics ring's read pointer the same way
  (CP_RB0_RPTR), and a ring is called hung only when neither the copy
  nor the card's own register came to its write pointer. G2's line also
  shows RLC_SAFE_MODE and RLC_GPM_STAT before and after the start. The
  safe mode F2's halt asked for outlives the RLC's stop; once G2 has
  started the RLC again, it lets the RLC out of it as Linux's
  unset_safe_mode does (the request without a message), so that the RLC
  gates and wakes the block's clocks again as at Linux's first start,
  which never enters safe mode; the line says how long that took. A
  ring's room for new work comes from the copy, or from the card's own
  register where the copy leaves less than any work asks for.
- 6: stage 6, the graphics ring ("gpu: step G5"): started with its clear
  state, tested, and a small program run on it. Before that, two words
  the picture's way goes through (HDP_ADDR_CONFIG and the display's
  DMIF_ADDR_CALC) are given the card's address layout, each only when it
  does not hold it already, with the picture watched around those two
  writes alone; the line says what each held and how many were written.
  Each word is written whole, as Linux writes it, and held to the fields
  its register has: DMIF_ADDR_CALC keeps the pipe interleave and the row
  size alone, so 0x22011003 reads back 0x20000000 there.
  These are the only display-side words any step writes.
  The four idle interrupts (CP_INT_CNTL_RING0) are off from before the
  graphics processor is unhalted until the ring test is over, as Linux
  has them until all its rings passed their tests.
  When the ring test does not come back, a line before the failure says
  where the graphics processor stands, read before it is halted: its
  stall and busy words (CP_STALLED_STAT1 to 3, CP_BUSY_STAT, the
  fetcher's), the RLC's gating, safe mode and sleep words, the
  interrupt and power words, GRBM_STATUS_SE0 to 3, GRBM_READ_ERROR
  (before the start and now) and GRBM_READ_ERROR2, where each processor
  starts (CP_*_PRGRM_CNTR_START, CP_*_INTR_ROUTINE_START), the PFP's load,
  buffer and completion words, the ring's control and write pointer poll
  words, how often in 1000 looks the PFP waited on a register read (and
  the GRBM's two request bits of the pipe, the PFP parsing packets, the
  ME waiting on a register read), how often it did right
  after the unhalt with the ring still empty, its queues' pointers and
  the last eight packet headers each of PFP, ME and CE. Where the ring fetched nothing at all (the
  card's own read pointer still 0), G5 turns the doorbell off and tells
  the card the write pointer by CP_RB0_WPTR, and its line says so. On
  the RX 580 the doorbell is taken: the ring fetched 0x88 words of the
  clear state, and the PFP and CE stayed busy.
  Why it stayed there is in the firmware's own words: the graphics
  processor's start (polaris10_pfp_2.bin, words 43 to 47) waits, before
  its first packet, for bit 7 of the status word of compute queue 1.0.0
  (CP_HQD_HQ_STATUS0's SCRATCH_RAM_INIT), the compute processor's mark
  that its scratch RAM is set up (polaris10_mec_2.bin sets it at its
  start, in that queue alone). A map loads that word from the queue's
  descriptor, and Linux's descriptor has 0 there; Linux is not caught
  because it starts the graphics ring before it maps a compute queue.
  Here stage 5 maps compute ring 0 first and stage 6 starts the graphics
  ring after, so ring 0's descriptor keeps the mark (the one word of it
  that is not Linux's), and G3's line says the word before the map and
  after it. Should the word lack the mark at G5 all the same, G5 puts it
  there by register, waits for the test once more, and says so.
  The small program's fence is sent as Linux sends it on this ring: the
  end of pipe twice, the first one below the fence and asking for no
  interrupt. The interrupt ring's entries for the ring are taken once
  before the program is submitted, so that an entry from before it cannot
  stand for the fence's. One entry is expected; the RX 580 gave two at
  its first passing boot, and where the count is not one the line says
  how many came, how many of them before the submission, each one's
  words and the fence word when it was taken, and the ring's interrupt
  status before its interrupt was turned on.
- 7: stage 7, a program's address space ("gpu: step V1"): the kernel makes
  one, maps a page of the system's memory and a page of the card's memory
  in it, and runs small programs in it on compute ring 0: one writes a
  word to each page, one writes where nothing is mapped (the card must
  report that as a fault, and the line says the page and the decoded
  fault), and a third shows the ring went on. The address space is given
  back afterwards; if a program in it did not end, it is emptied and kept
  until the machine stops instead. This is what the Vulkan driver's
  programs run in (kernel/gpu_space.mlx). A boot with 7 held brings the
  card up for programs and sets no clock: the engine clock stays as the
  firmware left it.
- 8: stage 8, the engine clock raised from the level the firmware left
  (kernel/gpu_power.mlx, after Linux 6.6's powerplay for this card, its
  sequence and the meaning of its messages; the code is ours). The levels
  are the card's own: "gpu: step P1" reads the PowerPlay table from the
  card's ROM, has the ROM's own tables work out the voltages the table
  leaves to the chip, the dividers of every level and the memory
  arbiter's timings, and changes nothing of the card's. A table without
  a record of hard limits, without levels for the link or without pins is
  taken as Linux takes it (the RX 580 here has no hard limits): the
  link's levels are then Linux's own six, the memory's clock is held
  against its highest level, and every voltage against 1300 mV. A refusal
  is followed by a line with the places of the PowerPlay table's tables
  and the levels and voltages read so far ("gpu: step P1: the PowerPlay
  table as read: ..."). "gpu: step P2"
  writes the SMC its table and the arbiter's timings, each read back,
  and switches the SMC's power management on with engine levels and
  voltage control alone, the boot level alone enabled; the memory clock
  is not set by the stage (the arbiter's table is the one part of the
  memory side the SMC cannot do without). A
  message for something the stage does without that the SMC's firmware
  does not know (its answer 0xfe) is no failure, as under Linux, and the
  line names it: 0x317, the EDC controller switched off, is known to none
  of the four SMC firmwares for this card. "gpu: step P3" enables the highest level alone
  and reads the clock back from the SMC ("the engine clock raised: ...
  MHz before, ... MHz now (level ... of the card's table, alone enabled,
  at ... mV set by the SMC)"). Every message's answer is checked. On a
  refusal, an answer that does not come or a read-back that does not
  match, the line says which step failed and the card goes back to what
  it was before the stage: the SMC's power management off as Linux
  switches it off, the arbiter on its first set, the SMC's words and the
  registers as they were. The SMC's thermal control is not switched
  on; the kernel guards the heat instead with the temperature
  it reads once a second anyway: at 80 C or more (5 C under the table's
  target where that is lower) the boot level alone is enabled again,
  10 C under that the highest again, and the step's line says so. The
  clocks' line (clocksNow) says what the SMC runs at before and after.
  When the machine restarts or powers off, the stage is undone first
  ("gpu: the engine clock on the way down"). tests/543 holds the levels,
  the sequence, every refusal undone and the guard on a made-up table.
  The guard goes by the clock it reads back after it asked for a level,
  not by the SMC's yes ("the level asked for was not taken" says the
  clock read), and the temperature is read on after the 95 C mark. A
  start that finds the SMC's power management on asks for the boot level
  its table names before it switches it off. For the levels the card's
  table marks as stretched the clock stretcher is set up as Linux sets
  it up (kernel/gpu_power_stretch.mlx; P1's line says the mask, or why
  it is left off). The stage has three modes: 'top' (the highest level
  alone: what every boot brings), 'boot' (the boot level alone) and
  'auto' (every level enabled, the SMC choosing by the card's activity:
  an idle card runs at its lowest clock and voltage). A mode is chosen
  while the system runs with `gpuclock boot|top|auto` at the serial
  console's shell (projects/brix/tools/gpuclock; system_graphics' what 3
  to 5, for user 0 and the first process): the kernel goes the stage's
  way back and then up again, the machine stands still for that, and
  the log has one line ("gpu: the engine clock's mode: 'auto' asked for
  (it was 'top'); the way back: ...; then up as the stage goes: ...").
  `gpuclock show` says the mode, the level, the clock read back, the
  voltage the table asks for there, the temperature and the fan: its
  mode, its duty and its revolutions a minute as its registers read,
  and what the card's own fan table says. No key chooses a mode at a boot. The fan is read
  at the stage too (kernel/gpu_power_fan.mlx): one line after P1's
  ("gpu: the fan, read and not changed: mode 2 as the firmware left it
  ..., duty 51 of 135 (37.7 %), 1296 revolutions a minute ...; its fan
  table (revision 9): the lowest duty ... the target temperature ...;
  the fan stops when the card is cool ..."), and the guard's lines end
  with the duty and the speed ("; the fan: mode 2, duty ..."), so a
  log says whether the fan follows the heat by itself.
  The fan's control is handed to the card's controller after P3 of every
  boot: left in the firmware's mode, the fan of the RX 580 here turned at
  10 % of its duty with the card at 78 C, where its own table asks for 20 %
  at the least and aims at 70 C (read on the card on 2027-01-01, where the
  SMC also took the start). That, and `gpuclock fan smc` (system_graphics'
  what 6), writes the SMC's fan table from the card's own and starts its fan control as
  Linux does for this chip (polaris10_thermal_setup_fan_table, smu7_fan_
  ctrl_start_smc_fan_control: the lowest duty, the engine clock for
  quiet, PPSMC_StartFanControl by the table, the target temperature,
  then the mode in which the SMC writes the duty), and `gpuclock fan
  firmware` (what 7) gives the fan back as Linux's stop does (the mode
  and its temperature as they were kept, PPSMC_StopFanControl, the
  SMC's table as it was). Every value of the card's fan table is held
  against bounds first (temperatures in rising order between 10 and
  120 C, duties in rising order up to the full duty with a high point
  of a quarter at least, a target of 40 to 95 C under the curve's most,
  a full duty and a crystal that read sensibly, a place for the table
  in the SMC's RAM clear of stage 8's own); a table outside them is
  refused with one line that names the bound and the value, and nothing
  of the fan's is changed. No duty is ever set by hand, and none below
  the table's lowest. Under this control the fan does not stop when the
  card is cool (the SMC's zero-speed feature is not switched on). While
  it is on, a guard reading five degrees or more over the table's
  target that finds the fan standing (a duty under the table's lowest,
  or a tachometer below 60 revolutions a minute) writes the firmware's
  mode back at once, lowers to the boot level and says so ("gpu: the
  guard on the fan: 77 C, 5 C over the fan table's target of 72 C, and
  the fan stands under the SMC's fan control ...: the fan is given back
  to the firmware's mode 2 ..."). A mode's change, the stage's way back
  and the machine going down give the fan back first; the way up of a
  mode's change then starts the control again. After `gpuclock fan
  firmware`, or a give-back of the guard's, the fan stays the firmware's
  until `gpuclock fan smc` or the next boot. What the duty does over time
  on the card is not read yet: `gpuclock show` says it. Every request but
  the two `show` prints the kernel's own line of it in the terminal, so a
  refusal says which bound did not hold and by what value.
  The memory clock stays where the firmware left it (300 MHz on the
  RX 580 here) until it is asked for (kernel/gpu_power_memory.mlx, the end
  of kernel/gpu_power.mlx, whose head says what is done and why;
  system_graphics' what 8 to 10 and 13). Nobody has run the switch on a
  card yet: read `gpuclock memory show`'s lines first, save your work, and
  know that a memory controller that hangs in the switch takes the picture
  with it and may only come back when the machine's power is off.

      gpuclock memory show     what a switch would go by, into the log
      gpuclock memory top      the switch
      gpuclock memory keep     it stays: within 30 seconds
      gpuclock memory boot     back to the clock the firmware left

  `memory show` changes nothing and writes into the kernel's log ("gpu:
  memory show: ...") the memory levels of the card's own PowerPlay table,
  what the SMC's table holds for them, the memory arbiter's timings and
  the memory's own timings for each level as the ROM's
  DynamicMemorySettings gives them (run with hands that record its writes
  and make none), whether the card holds the own timings already, the
  memory module, the sequencer and the version of its microcode, the
  display's marks for a memory clock's change, and the display's vertical
  blank as the SMC would be told of it; the last line says whether the
  card's levels are within the bounds of `memory top`.
  `memory top` refuses, with nothing written, a level above the card's own
  hard limit, a voltage the rail's table does not have, a card at 71 C or
  more, a memory module the ROM does not name, a memory microcode of a kind
  no Linux switched the clock with, a display that is not exactly one
  controller with a vertical blank of 450 microseconds or more, and
  timings or levels in the SMC's memory that are not this kernel's. Then
  it goes as Linux goes (the memory's own timings the card does not hold
  yet, the display's gap and the frame's time told, the display's marks at
  their safe values, the memory levels switched on, the boot level alone),
  and enables each level above it alone in turn, with the clock read back
  from the SMC and the frames, the underflow bit, the sequencer and 64 KiB
  of the card's memory looked at after each. It is one line in the log: "gpu: memory top: the memory clock is switched: 300.00 MHz
  before, ... MHz now, as the SMC says it (level ... of the card's table,
  alone enabled, at VDDC ... mV, VDDCI ... mV, MVDD ... mV asked for); ...
  without 'gpuclock memory keep' in 30 seconds it is taken back". Whatever
  does not go as it is to takes everything back at once ("gpu: memory top:
  failed at: ...; the way back: the boot level alone asked for, its clock
  read back, ..., its levels switched off, ... words written for it ... as
  they were"). For the 30 seconds the timer's tick looks at the frames and
  the underflow bit; without `memory keep` it takes the clock back at
  their end ("gpu: the memory clock taken back by the kernel's tick:
  ..."). `gpuclock show` has the memory clock as it was read back and the
  seconds left, and Pulsar's GPU page the memory clock.
  A change of the engine clock's mode, a display's mode about to be set,
  the guard at its limit and the machine going down take the memory clock
  back first, and nothing raises it again by itself: ask again. Where it
  does not come down the log says "the clock did not come down" (or, from
  the tick, "IT DID NOT COME DOWN"): what it runs by stays in place, a
  change of the engine clock's mode leaves the mode and puts the engine
  clock alone to its boot level, where it waits, and `memory boot` tries
  again. An SMC that gave no answer in a second is sent nothing until it
  has (`memory boot` answers that nothing was done); when its answer comes
  the tick goes on with the way back by itself ("...: the SMC has answered
  since its way back was given up: ..."). Where the display's memory
  interface ran dry after a switch, `memory top` refuses until the machine
  starts again.
  A boot does it by itself where the word is in a file (as root, on a
  system installed on a disk):

      echo top > /system/settings/gpu-memory-clock

  ("gpu: the memory clock at this boot: /system/settings/gpu-memory-clock
  says top; ..."; no `memory keep` is waited for, the picture is watched
  all the same). `rm` of that file ends it from the next boot on. So that
  a machine that hangs in the switch does not hang at every start, the
  boot writes /system/settings/gpu-memory-clock-began to the disk first
  and takes it away when the switch came to a good end; a boot that finds
  it does not try, and says so. `rm` it to have the next boot try again.
  A reset within the first half minute leaves it too. With 7 held at the
  start stage 8 is left out, and this with it.
Once stage 7's V1 passed (in the system's request at a boot without a
digit, or while the kernel started with 7 held), the kernel serves
programs the native calls 80 to 85 on the card (kernel/gpu_work.mlx;
spec/04-stdlib/os/brix.xml, GpuDevices), and says so in one line ("gpu:
programs' work on compute ring 0: 7936 MiB of the card's memory and ...
MiB of the system's for programs, the card's address spaces 1 to 7
shared by 64 contexts at the most, streams checked and copied"); the
card's record (/devices/gpu0) lists compute ring 0
from then on, and not before or at any other boot. The card runs work in
one of its numbered address spaces, of which seven are handed out; a
context's address space is its own directory and tables, and needs one of
those numbers only while its work runs. So an eighth program is not
refused (gpu_space.mlx, THE CARD'S NUMBERS, LENT): the first seven
contexts run under their own numbers as before, and a later one is lent
the number of the space that submitted longest ago and whose work has
ended, with the very register writes a context's end makes (the number's
base register back to the GART's table, flushed); the log says it in the
context's first line ("gpu: context 7 (process 20): its first work ran
on compute ring 0, in address space 8 under the card's number 1"). While
every number's space has work on the ring, a submit of a context without
a number waits as it waits for room. A program opens
/devices/gpu0 (its owner is the
person logged in at the seat, and root) and gets memory of the card
(beyond the part the processor reaches, cleared by the card) or of the
system (frames the processor maps), maps it into its own address space
of the card, and submits streams: the kernel copies every stream into
its own pages, checks each packet on that copy (only those a compute
stream of our driver has; what was checked is what runs), and runs the
copy on compute ring 0 (or on the graphics ring: below) in the program's address space; a fence says
when it is done. A process may have 4 contexts, 64 fences and 256
mappings; the seven address spaces bound the contexts in all. A fault
in a program's address space, a privileged register or instruction (told
to the program whose stream it came in), or a ring that
hangs loses that program's context ("gpu: context 0 (process 41) lost:
..."), and the others go on. The kernel's log also says whose work ran
on the card: one line when a context's first work has run ("gpu: context
0 (process 41): its first work ran on compute ring 0, in address space 1
(fence 9)") and one when it ends ("gpu: context 0 (process 41) ended: 12
submits, all of its work run"), for the first 16 contexts of a boot. A
context's loss says how many submits it had made, and on the way down
one line sums the boot up ("gpu: programs' work at this boot: 3 contexts
made, 8125 submits taken, 0 lost before the way down"); the log of the
boot before, which a machine keeps, shows both. The first time the
card's interrupt comes to the kernel's handler is said once ("gpu: the
card's interrupt came to the kernel's handler for the first time at this
boot"): the steps themselves run with interrupts off, and the timer's
tick takes the card's entries as well, so no other line shows it. A
submit the kernel refuses is said with why, the first four of a context
("gpu: context 0 (process 41): a submit of 1 stream refused (status 10):
stream 0's word 12 of 40, header 0xc0027600, the word after it 0x2c0: no
packet a program's stream may have, or not with these words; nothing of
the submit run"): a driver whose work is not taken is read out of the
log. What only the program knows it leaves there itself, by system_note
(call 86: a line of printable characters, a few a process, said as
"brixOS: process 41 (kepler) notes: ..."): the compositor's choice
between the card and the processor ("renderer: the card composes the
desktop (AMD Radeon RX 580 (Polaris 10)); first frame 3840x1080: the
card 41.3 ms, the processor 12.0 ms, the same pixel for pixel ..."; the
compositor begins on the processor and hands the output to the card
before its first frame is shown, and the title bars' frame counter says
which composes), with the self-test's own account when
that is what failed (the first wrong word, what it was and what the
processor makes of it, or the step that failed and its answer), why the
renderer did not start, or how many pixels of the first frame differ
and where the first one is; and a frame the card could not compose
later. The self-test holds every word, so its account also says how far
it went wrong ("64 of 256 words wrong, 0 of them as they were before
the dispatch", or "255 of 256 words wrong, each as it was before the
dispatch": the card ran no shader). The card's line has what the first
frame took on the card and on the processor ("it took the card 41.3 ms,
the processor 12.0 ms"), and after 120 frames one line says what a
frame takes ("renderer: the card composed 120 frames: 6.1 ms a frame,
14.9 ms the longest"). The compositor leaves the card for the
processor, for good and with a line, where its renderer does not follow
yet: when the display's size changes (the renderer's buffers are made
for one size) and while the question whether to keep a display mode is
on the screen (only the processor's composition draws it). Leaving
closes the device, so the kernel has the renderer's handles and memory
back at once and says the context's end then (tests/523 leaves a
desktop that way). `gpucheck` (projects/brix/tools/gpucheck) runs std.gpu's kernels on the
machine's card and holds every word against the processor's: a divider
over the edges of 32 bits, the test pattern, NV12, text, paint, and the
four the desktop is composed with (blit, the blur, warp, shrink). The
compositor checks one frame of the blit when it starts; the others first
run in the frames a person looks at, so this is how a machine says
whether its card computes them as the processor does ("gpucheck: 9 of 9
of std.gpu's kernels are the processor's on the card, word for word, in
412 ms (divider ok, pattern ok, ...)"), and where not ("gpucheck: blur
(check 55): word 17 is 0x..., the processor's 0x...; 300 words of the
comparison differ"). Its lines go into the kernel's log too.
`gpucheck words` shows every word that differs. tests/524 runs its work
on the host's card; tools/check_brix_vulkan.sh runs it in QEMU, where
there is no card. `gpucheck graphics` is the same for the graphics ring
("Programs' work on the graphics ring", below) and is what to run before
any program that draws there: a clear, a triangle of three colours, a
fan, a texture by its nearest texels and one filtered, depth and stencil,
each 256 by 256 pixels, drawn by our driver as a program draws, read back
and held against the processor's pixel for pixel. A line each, the sum
("gpucheck graphics: 7 of 7 pictures are the processor's on the card,
pixel for pixel, in 61 ms (clear ok, triangle ok, ...)") and the wrong
ones in the kernel's log too, with how many pixels differ, the rectangle
they lie in and the first of them ("gpucheck graphics: triangle: NOT the
processor's: 512 of 65536 pixels differ, all between (32, 0) and (63,
255); the first, (32, 40), is 0x..., the processor's 0x..."). Every
picture opens the card anew, so one that hangs costs itself only.
tests/864 runs it over the kernel's own code on the host's card.
A window whose upload buffer cannot be made fails its frame with
that reason ("renderer: no memory in Vulkan for a window's upload
buffer; composing on the processor from now on") instead of being left
out of the picture. The kernel says once a boot that its first fill of
the card's memory ran ("gpu: the kernel's first fill of the card's
memory at this boot (16588800 bytes cleared by DMA_DATA in compute ring
0 itself, fence 3) was seen done 10 ms after it was given"): the fill is
the kernel's own DMA_DATA at the ring's level, which no stage runs, and
a ring that hangs before it passed that fence gets a second line saying
so. A process has 4,095 handles (as many as the twelve bits of a
handle's slot name; docs/internals/threads/SMART-THREADS.md, step K6):
a program on the card holds one for its context, each fence and each
block of memory, the compositor's renderer 26 at its first frame and one
more a window; and one address region for each mapping (regions.mlx:
32,768 at most). The table's size costs a process nothing it does not
use: its first 64 slots are in the process's record and the rest in
frames of 64 slots, a frame made when one of its slots is first wanted
and given back when the process ends (files.mlx's Descriptors); it keeps
the highest slot it has used, and beginning, branching and ending a
process go over the slots up to there (tools/check_brix_costs.sh
holds a spawn and a branch at what they cost with 64 slots, and below;
tools/check_brix_handles.sh fills the table, closes it in every order,
branches, spawns and waits with handles all over it, through the Linux
layer's descriptors and std's files too). A call on a context that is refused other than a submit
(gpu_memory, gpu_map, gpu_fence, also when no handle is left for what
was made) and a refused mapping for the processor are said in the
kernel's log with their status and, where the kernel knows it, the limit
("gpu: context 0 (process 41): gpu_memory of 16588800 bytes answered
status 21: no handle left in the process's table"), a few a context. So the kernel log a machine uploads by itself
(logpush) says whether the desktop is composed on the card, how fast,
and if not, why not. (A submit the kernel answers busy the driver asks
again, for five seconds at the most: busy is the card not having run
enough of the earlier work, not a failure.) A ring that does not move for 10 seconds
has the shaders of the submit it stands in ended first, by the number of
that context's address space ("gpu: compute ring 0 has stood still for
10001 ms (...) in the work of context 1 (process 57): its waves are
ended, nobody else's"; as Linux's soft recovery does it), which loses
that context alone when the ring goes on ("gpu: compute ring 0 goes on,
...") and else, half a second later, is left down until the next boot,
said in one line ("gpu: compute ring 0 has not moved for 10 s ...: it
stays down until the next boot; ..."): Linux's further way back for it
writes words whose reach on the display its sources do not say.

#### Programs' work on the graphics ring

A program that draws (Voyager's pages, through ANGLE and our Vulkan
driver) submits to the card's graphics ring, beside the desktop's compute
ring 0. The kernel offers it once at a boot, after compute ring 0 is
served, and says so or why not in one line: "gpu: programs' work on the
graphics ring: the kernel's first work in an address space there ran in
14 us; each submit begins from the clear state, and compute unit 8 of
every shader array is kept from its draws", or "...: not at this boot,
/system/settings/graphics-ring says off" (the switch, below), "..., the ring's own start did not pass or it takes no
work" (step G5), "..., the kernel's first work in an address space there
did not end; its processor is halted (...)" (or did not write its word).
The card's record then says one graphics ring or none, and our driver has
a graphics queue or none: a program without one draws on the processor.

THE SWITCH is /system/settings/graphics-ring: with the word `off` in it
programs do not get the ring; without the file, or with any other word,
they may have it. It counts at once, for the programs that open the card
after it ("gpu: /system/settings/graphics-ring says off: programs that
open the card from here on have no graphics ring, those that draw go on
until they end"), and at the next boot where the file is still there: on a
system installed on a disk. One started from a stick has the image's
settings again at each start. As root (`priv` for a shell of root's):

    echo off > /system/settings/graphics-ring

What a program's stream may hold is gpu_stream.mlx: every packet, every
register and every bit of each that our driver writes, held against
Linux's register headers and Mesa's radv, and nothing else. The kernel
judges each word as it copies it and runs the copy, refuses the submit
with the packet and the register in its line, and puts the state every
program begins from in front of it (CONTEXT_CONTROL, CLEAR_STATE, the
shader and configuration registers a program may set), so that nothing of
the program before shows. One compute unit of every shader array stays
free of draws: the desktop's dispatches find room beside a draw that
takes all it can. The order is the desktop's first: a draw goes to the
ring once the display's compute work given before it is done, three draws
in flight at the most, each program in its turn, a program's own work in
the order it gave it over both rings.

A draw that never ends costs the program that drew it, and nobody else:
after 5 seconds (2 while the desktop's work stands as well) the watchdog
ends the waves of that context's address space ("gpu: the graphics ring
has stood still for 5000 ms (...) in the work of context 3 (process 57):
its waves are ended, nobody else's"), the context is lost ("...: its
draws did not end"; the driver tells the program VK_ERROR_DEVICE_LOST) and
the ring goes on. When it does not, its processor is halted and the ring
stays down until the next boot, with every context that had draws on it
lost, and the desktop's ring lives on ("gpu: the graphics ring has not
moved for 5500 ms (...): its processor is halted and it stays down until
the next boot; compute ring 0 and the desktop's work on it go on,
programs draw without it"). WHAT THE KERNEL CANNOT PROMISE: both rings
share one graphics block. A hang of a part they share (the shaders'
sequencer, L2, the memory controller) that ending the waves does not
cure stops compute ring 0 too; its own watchdog then leaves it down ten
seconds later and the desktop goes on composed by the processor. The
block's reset that would bring it back is not used: it stops every
compute queue, and its reach on the display is not in the sources read.

`gpucheck graphics` draws on it and holds every pixel (above). tests/860
(the streams), 861 (the ring beside compute ring 0), 862 (hangs), 863
(the offer) and 864 (gpucheck graphics over the driver and the kernel)
hold all of it on a card that is a table; what the machine's card does
only the machine shows.

The card says what it does in the record programs already read. At a
boot that serves the calls, a read of /devices/gpu0 gives, after the 136
bytes that describe the card, the card's work now (spec/04-stdlib/os/
brix.xml, GpuWork: 96 bytes, then 48 for each process that holds a
context, the busiest first, 16 at most; std.gpucard's `look` reads it
and `loadPerMille` makes a load of two looks): the kernel's clock, the
time compute ring 0 had work in flight and the submits taken since boot,
the card's and the system's memory programs hold and may hold, the
contexts there are and those lost, whether the ring was left down, and
for each process its pid, contexts, submits, ring time and memory.
Everyone may read it, as everyone may list the processes with their
memory and processor time. The ring's time is the kernel's own clock
between work being given to an empty ring and the kernel seeing the last
of it passed (at the card's interrupt, at the timer's tick, where a call
needs room), so it is as fine as those looks, a hundredth of a second at
the worst; the card has no counter the kernel reads for it. The
temperature is the one the engines' watch read last (once a second while
a ring runs, whole degrees; it shows only while that reading is younger
than three seconds), so making the record touches no register and
nothing of the card's memory, however often a task manager reads it. The
fan's turns are not in it: the kernel reads the tachometer once, in its
first look at boot, and nowhere while the system runs. tests/517 holds
the figures on the card that is a table (and tests/502 the bytes,
tests/540 std.gpucard's reading of them); what the figures are on the
machine's card only the machine shows.

After that part the record says what the card did with the submits
(GpuTimes: 80 bytes, then 64 for each context, the one whose submits
took the most of the card first, 16 at most; std.gpucard's `lookAll` and
`timesOf` read it): for the card and for each context the submits seen
done, the time they waited before the card began them and the time the
card ran them, each as a sum and as the longest one. A submit's wait
runs from the kernel's clock as the call came in (before the kernel
waits for room, copies and checks the stream) to the look that saw the
fence before its own passed, which the card writes as it begins the
stream's commands; its run from there to the look that saw its own fence
passed. Both are the kernel's looks (the card's interrupt, the timer's
tick, a call that needs room), so they are as fine as those: an
interrupt's delay as a rule, a hundredth of a second at the worst. A
context's end says its sums in the log ("gpu: context 0 (process 41)'s
submits: 812 seen done, they waited 240 ms before the card began them
(1900 us the longest) and the card ran them 5300 ms (9100 us the
longest)"), the way down the boot's ("gpu: all programs' submits at this
boot: ...").

What the card did over time is in the log as well, for a log that is
read afterwards (boot.log): while the card works the timer's tick says a
line every ten seconds, of the submits seen done since the line before
(gpu_work.mlx, THE LOG'S PERIODS):

    gpu: work, 10 s to 734 s: 813 submits seen done (the display's 560),
    the ring at work 9120 ms; the display's waited 1310 ms (4100 us the
    longest) and ran 7940 ms (31000 us the longest); the others' waited
    820 ms (32000 us the longest) and ran 410 ms (3900 us the longest);
    the order budget, 201 of the others' behind work in flight; engine
    1340 MHz, memory 300 MHz; 52 C

(one line in the log, the figures here made up). The first two numbers
are the period's length and the uptime at its end, so the submits over
the length are the submits a second, and the ring's time over it the
load. A submit that waited long and ran short stood behind others' work;
one that ran long is the program's own. The clocks are the ones the
kernel keeps for the record, the temperature the watch's last reading;
one that is not known is left out, and so are the waits and runs of a
group that had no submit done. The order is the ring's (below): "the
order one" after `gpuclock order one`, "no order" while the display's
process has no context. No register is read for the line and it goes to
the log alone, not to the serial line. A period in which no submit was
seen done says nothing. The log keeps the first 256 KiB of a boot, so
after 180 lines (half an hour of work) one a minute is said, and after 60
of those one in ten minutes.

While the process that has the display (the compositor: the one
that mapped the display's pixels last) has a context on the card, the
kernel orders the ring's work (gpu_work.mlx, THE RING'S ORDER): that
process's submits go to the ring at once; a submit of another process
goes at once while nothing is in flight, and each of the other contexts
in its turn (the one given the ring longest ago first, its turn never
passed over); after four of the compositor's submits that went in front
of waiting work one of the others goes first. Behind work in flight
another's submit goes by a budget, which is for programs whose submits
are short: the kernel keeps for each context how long the card ran its
last two submits at the most (from the look that saw one begun to the
look that saw it done; where no look saw the beginning, all the time it
can have run) and takes the next one to run the longer of the two; it
goes while fewer than three of the others' are in flight and they and it
are taken to run 4 ms of the card's time together at the most. A context
none of whose submits was seen done yet, one whose submits run longer
than the budget, and anything beside such a submit wait for the empty
ring. So the compositor's next submit has in front of it one submit of
another's, however long, or up to three that are taken to run 4 ms
together; with a compositor that draws frame after frame, three programs
whose frames take the card a millisecond each have the compositor's rate
each (on the model's clock, the compositor's frame 16 ms: 51 frames a
second each with the compositor at 52, where one at a time gave each 19
with the compositor at 58), and programs whose frames are long are
ordered as before. The figure is a guess from what was: a submit that
runs longer than its context's did holds the compositor's next one back
once, and its context goes alone until two of its submits were short
again. The budget is a switch while the system runs: `gpuclock order
one` at the serial console's shell lets the others' submits go one at a
time only (the order before there was a budget, to compare on the real
machine without a restart), `gpuclock order budget` is a boot's order
again (system_graphics' what 11 and 12; for user 0 and the first
process); nothing of the card is written for either, the log has one
line ("gpu: the ring's order: the others' submits one at a time from
here (asked for while the system runs); ..."), and `gpuclock show` says
the order. A submit that
waits is given at the next look at the ring, which is the card's
interrupt for the work before it. The log says once when that begins
("gpu: the ring's order is the kernel's from here: process 41 has the
display and works on the card; its submits go to compute ring 0 first,
the others' up to 3 in flight while they are taken to run 4 ms together
at the most (else one at a time), each context in its turn") and on the
way down what it did ("gpu: the ring's order at this boot: 5120 submits
waited for their turn, 310 of the display's went in front of waiting
work, 2900 of the others' went to the ring behind work in flight, 0
dropped with their contexts"); the record's pending and flying say how
many submits are not done and how many of them are on the ring. While
the compositor does not work on the card, submits go to the ring as they
come, as before. A
submit that waits while the ring takes no work for the card's heat is
kept thirty seconds; a card still too warm then loses the contexts that
wait ("... lost: its work waited for a card too warm to take it"), so
that their programs' waits answer.
A desktop program whose frame the card did not finish in the five seconds
its canvas waits (std.ui.gpu_canvas) does not keep off the card for the
rest of its run: its window (std.ui.wayland.panel) waits for the late
frame to end before it gives back the frame's buffers (a frame the card
still runs finds them, no fault), closes the device, draws on the
processor and says when it tries again ("canvas: the device did not
finish a frame; drawing on the cpu, the device is tried again in 10 s");
the frame after that wait opens the device anew ("canvas: the device is
tried again: it draws the program's frames"). A device that fails again
within a minute waits twice as long (five minutes at the most), and after
six tries in a row the program stays on the processor ("... from now on
(the device failed 7 times in a row)").
The same part has the clocks the card runs at: once the
stages are through, the kernel asks the card's controller for its engine
clock and its memory clock (the two questions Linux's sensors ask; two
messages to the SMC, once at a boot, each answer waited for a twentieth
of a second at most) and says them beside the ROM's default clocks
("gpu: the clocks the card runs at now, as its SMC says them: engine
300.00 MHz, memory 300.00 MHz (the ROM's default clocks: 300.00 and
300.00 MHz); the kernel sets no clock: the card runs at the clocks the
firmware left at power-on"). The kernel still sets no clock: the line
says how fast the card is, and with it whether it would be worth setting
one.

So at a boot without a digit, and with 7 held, vkinfo says "a device =
made (its self-test passed) and given back" (the self-test, a doubler
and a division, runs on the card) and, as the device's last line, what
the card does ("the card's work = load 3 %, 52 MiB of the card's memory
and 9 MiB of the system's held by 2 processes, 61 C": the load is the
ring's time over the clock's while vkinfo listed the device, its own
self-test in it; no temperature is said where the kernel has none), and
after it the submits ("the card's submits = 58 a second done, each
waited 310 us and ran 6800 us on average (9100 us the longest run);
clocks now: engine 300 MHz, memory 300 MHz"); with
0 held, or where a step did not pass, "not yet: no engine of the card
takes commands (the system does not start the card's engines for
programs at this boot)". The
desktop composes on the card when its device opens and its first frame
is the processor's pixel for pixel, else on the processor; its log says
which in one line ("renderer: the Vulkan device ... composes the
desktop: ..." or "renderer: ... composing on the processor"). tests/517
and 518 hold the calls and the driver on them on a card that is a
table.
The rings are stopped again when the machine restarts or powers off.

On the machine: start it without a key and look in the kernel's log
for "gpu: the card's engines for the system: up to stage 8 of 8,
programs' work is served; the machine stood still for ... ms", with
every step's line before it ("gpu: step V1: address space 1 (directory
at ...) ... an unmapped write faulted as it should (page 0x12345, a
write, ...); the ring went on; picture 59.97 Hz before and after, its
memory not summed"). If a step fails, its line says why, and the log
shows the card's state; the steps before it stay up. If the machine
stands still with the splash on the screen and does not go on, switch it
off and hold 0 at the next start: nothing of the stages runs then. The
log of a boot that stood still is lost with it; hold 8 instead to have
every step's line on the screen: the step after the last line is where
it stands. If it is stage 8 that troubles the machine, hold 7: the card
comes up for programs and its clocks stay as the firmware left them.

F keeps every stage at 0, at a boot without a digit too: nothing is
started later there. One line says which stage a boot goes to, when and
why ("gpu: this boot: the card's engines up to stage 8, the engine
clock raised, once the system asks for them (no digit was pressed; 0
held while the machine starts leaves them only read, 1 to 8 runs that
stage at once with its lines on the screen, and 7 sets no clock)", or "gpu: this boot: the
card's engines up to stage 2, the interrupt ring (2 was pressed at this
start and holds for this boot only)"). Each
step has one line that says whether it worked; a step that fails puts
its registers back as the firmware had them and no later step runs (a
failed F1 leaves the SMC held in reset and the kernel watching the
card's temperature, a failed F2, D1, D2 or G step leaves the engines
halted, but where F2's halt skipped a part as Linux skips it, which its
line says). No
step writes a register of the display's but G5 its one word
(DMIF_ADDR_CALC, only where it differs), and the picture is watched
around each one. From stage 3 on each step says the card's temperature
before and after, and none begins at 85 C or more; nothing sets a clock,
a voltage or the fan (the AVFS levels F1 writes are entries of the SMC's
table and go with no message, see above); while a ring runs the kernel
reads the temperature once a second, takes no new work at 85 C and
stops every ring at 95 C.
On a card of another make of the same chip, try 1 first, then 2, 3, 4,
5, 6 and 7. tests/493, 494, 500, 501, 504, 505, 506 and 507 hold the
steps on a card that is a table, and tests/540 the request (the same
writes as the boot with 7, no read of the picture's memory, a failing
step caught, nothing run twice);
tools/check_gpu_registers.py holds their numbers against Linux's, and
tools/check_gpu_clear_state.py the graphics ring's first words.

### A display's mode while the system runs

The mode the boot leaves is not the last word: a display's mode can be
changed while brixOS runs, tried, and kept or not.

For every display the kernel lists the modes its monitor offers
(kernel/display_modes.mlx, from the monitor's EDID: every timing it
writes out, and the ones it only names, a bit of the established
timings, a standard timing's code, a video code of a CTA-861 extension,
through the standards' tables, kernel/mode_tables.mlx, which are Linux
6.6's and held against Linux's file by tools/check_display_modes.py).
Each mode says whether the display's driver can set it, and when not,
why: more than the output carries, an interlaced picture, a mode the
monitor names without a timing the tables have, not this driver. The
kernel says the sum at boot ("brixOS: display 0: 24 modes, of which its
driver (QEMU's adapter) can set 20, and any other size its 16 MiB hold;
it runs 1024x768 at 60.00 Hz") and each mode in its log. The EDID is
what the firmware passed on through the loader, or what the display's
driver has read itself; a driver that reads more of the monitor after
the boot (more blocks, or another monitor plugged in) hands the bytes
over (gpu.mlx's `modeEdid`) and has the modes listed anew (modes.mlx's
`relist`).

A program asks through the display's node (spec/04-stdlib/os/brix.xml,
Displays: the calls display_modes and display_mode; std.displaymodes).
The mode asked for is set and is pending. Unless it is confirmed within
fifteen seconds, the kernel itself puts the mode before back and says so:
a mode the monitor does not show cannot be answered for, so no answer
means no. Confirmed, it stays, and it is what the next boots set, in
place of the monitor's own. Root may ask, and the program that draws on
the display when the display's node is its user's: a session's
compositor, once whoever starts the session has given the display's
node to the session's person (node_own). The login does that: sentinel
gives every display's node to the person whose session (or to the
greeter's account, whose greeter) it starts, before that program takes
its identity (projects/desktop/login/native.mlx, `giveDisplays`), so the
person before keeps nothing of it. Nobody else. The keyboard and the
mouse go the same way (`giveInput`), and those two nobody but their
node's user and root can open at all (mode 0600): what is typed there is
a password now and then.

From a shell, as root, that is the image's tool `display`:

    display                 every display and its modes
    display 1920x1080       sets it and asks: "Can you read this? Press
                            Enter within 15 seconds to keep it"; Enter
                            keeps it, anything else or nothing brings
                            the mode before back
    display ask 1920x1080   sets it and leaves it pending (for a script)
    display confirm         the pending mode stays
    display back            the pending mode is taken back
    display state           what runs, what is pending

From the desktop, which is how it is meant to be done:

1. Open Settings (the top bar's control centre, or `control display`)
   and its Display page. It names who sets the display's modes ("Radeon,
   HDMI or DVI" on the machine this was built for), the resolution and
   rate that run, and lists every mode the display can run, the largest
   first: the one that runs chosen, the monitor's own marked "(the
   monitor's own)". Under "Not available" are the modes the monitor
   names that cannot be set, each with the kernel's reason.
2. Click a mode. The settings program asks the desktop's compositor
   (kepler: MLXIPC's native format on a channel of its own,
   projects/desktop/compositor/mode_change.mlx), the compositor asks the
   kernel, and the screen takes the mode at once. The desktop is laid
   out for it: the top bar across the new width, the dock in the middle
   of the new bottom, maximized and tiled windows in the new work area,
   fullscreen ones on the whole screen, every other window where it was
   in proportion to the screen and inside it.
3. On the new picture, in the middle, the desktop asks "Keep this
   display mode?" and counts the seconds down ("It goes back in 12
   s."). Enter or Keep keeps it: the kernel remembers it for this
   monitor. A system that runs from a disk sets it at every boot from
   then on; one that runs from its image alone (a stick, as the machine
   this was built for runs it) keeps it until it restarts, and the
   kernel's log says so. Escape or Go back brings the mode before back
   at once.
4. When the monitor does not show the mode chosen (it stays dark, or
   says it cannot show it), do nothing: after fifteen seconds the kernel
   itself brings the mode before back, and the desktop follows. The
   question is drawn by the compositor and the time is counted by the
   kernel, so this holds whatever program the settings were in.
5. Kept a mode that later turns out bad (another monitor, a cable that
   carries less)? Hold N while the machine starts: the kernel forgets the
   remembered mode and sets the monitor's own again.

Whatever changes the display's mode (the desktop, `display` from a
shell, the kernel taking a mode back), the programs that draw on the
screen follow it: the desktop's compositor and mlx-console map the new
picture, take its size and draw all of it again (the console's program
is told its new size in cells; the `display` tool's own question is
then on the new picture). The boot animation (ignition) does not: it
runs only the few seconds before the desktop or the console takes the
screen, and a mode is changed then only by hand from the serial shell;
it then goes on drawing into the memory of the old picture until it
quits, and the picture it hands on (a file of the old size) is not one
the next program fades in from. Under the desktop the desktop's
question is the one to answer: it has the keys while it is up, so in a
terminal there use `display ask` (or the Display page) rather than the
tool's own question. tools/check_brix_modes_desktop.sh does
all of the above on QEMU's adapter (the desktop as root and a person's
session, a mode kept and the next boot in it, mlx-console), with
screenshots. (A system installed on a disk keeps the kernel's file, but
cannot run the desktop yet: the kernel makes no listener node, the
Wayland socket, in a directory of a brixfs volume. The check makes the
next boot's image with the file the kernel wrote instead.)

What sets a mode is the display's driver, behind one seam
(display_modes.mlx's `Driver`):

- QEMU's adapter (kernel/bochs.mlx: the standard VGA, secondary-vga and
  bochs-display, PCI 1234:1111): a mode is a size, set by the adapter's
  registers; every mode its EDID names and any other size its memory
  holds (a width in steps of eight). This is what tools/check_brix_modes.sh
  runs every part on.
- A Radeon's HDMI or DVI output (kernel/gpu_change.mlx, from gpu.mlx):
  the mode set that runs at boot, made for the timing asked for from
  what the card runs at that moment, and carried out with the same
  checks and the same way back (the mode before, where the boot's way
  back is the firmware's). Every other processor stands still while the
  card is written (smp.mlx's `holdOthers`: an interrupt brings each to a
  halt where it is, and it goes on when the change is over; bounded at
  60 seconds whatever happens). By the times the boot's own mode set
  took on the card this was built on that is about half a second: the
  tenth of a second the monitor is given to see the signal gone, the two
  times the frames are counted, a twentieth of a second of states waited
  for, and the tables' own runs. It has not been measured as a whole
  yet: the log says the figure after each change ("gpu: every other
  processor stood still for the change, ... ms"). What gpu_set.mlx says
  on the way speaks of
  "the monitor's own mode" and "the firmware's state", as at boot: here
  they are the mode asked for and the mode that runs, and a line before
  them says so. A request is carried out whatever the boot's choice was
  (after F too: the firmware's picture was kept at boot, and the mode
  asked for by hand later has the fifteen seconds' net).
  Not there: another rate of the size that runs (the plan takes a size
  that runs as done), and a mode whose clock the output does not carry
  (the list says the output's most).
- Every other display: the modes are listed, and a request is refused
  with the reason: a Radeon's DisplayPort output ("the display's driver
  changes the mode of an HDMI or DVI output only"), a display that is as
  the firmware left it ("no driver of this system sets its mode").

After a change the display's node says the new picture (its size, its
pitch; node_map gives its memory, which on the Radeon is another part of
the card's memory), the kernel's console is on it where it was on the
old one, and every handle of the node has the state "changed" until its
holder has read the node again. A program that still has the old picture
mapped keeps that mapping: the kernel does not take it away (a fault
would end the program, and the one that draws is the desktop). On the
Radeon a new picture is never put where the picture just before it lay
(two places in the card's memory, used in turn), so what a program one
change late draws there is not seen; one that is two changes late (it
did not look again across a change and its taking back) may draw onto
the picture shown. QEMU's adapter shows its picture from the start of
its memory whatever its size, so there a late program's drawing lands
on the new picture, sheared, until it reads the node and maps it anew.

What is remembered is a file, /system/settings/display-modes, written by
the kernel when a mode is confirmed (a line a display: its adapter, its
monitor by the name in its EDID, the mode: "mode 1002:67df
4c2d123478563412 1920x1080@60000") and read at boot, after the GPU's
probe. It is remembered for that monitor on that adapter: another
monitor gets its own mode. A system that runs from its image alone has
no disk to keep it on, and says so when a mode is confirmed. On the
Radeon the boot sets the monitor's own mode first, as ever, and then the
remembered one by the same change a request makes.

When 2 KiB do not hold every monitor's line, the lines confirmed longest
ago are left out. A remembered mode that a boot tries and that fails
(the display was written and the mode did not come) is forgotten, and
the log says so: tried at every boot it would darken every start. One
that cannot be set at a boot, with nothing written, stays remembered.
A confirmation that comes after the fifteen seconds finds the mode
before back, even when the timer's tick has not come yet to take it
back.

The boot's choice goes before what is remembered:

- F (the firmware's picture is kept): nothing is set, a remembered mode
  neither; it stays remembered.
- N pressed at this start means the monitor's own mode, and brings it
  back when a remembered mode turned out badly: the remembered mode is
  not set and is forgotten ("brixOS: display 0: N was pressed at this
  start: the mode remembered for this monitor, 1920x1080 at 60.00 Hz, is
  forgotten, and its own mode is what the boots set again").
- Without a key the remembered mode is set ("brixOS: display 0: the
  mode remembered for this monitor is set: 1920x1080 at 60.00 Hz (N
  while the machine starts sets the monitor's own mode again and forgets
  this one)").

On the Radeon the mode a program asks for, the hot plug lines with the
EDIDs read over DDC, and the monitor followed to another output are one
driver (kernel/gpu_together.mlx), with one user of the card's display
at a time:

- While a mode is set, nothing looks at the lines and no EDID is read;
  a reading that is under way is let end first ("gpu: connector 3
  (HDMI): the reading of its EDID that is under way is let end before
  the card is written"), never cut in the middle. While the picture is
  brought to another output a program's request is answered "busy".
- After a mode change, the monitor moved to another output gets the
  picture with the mode that runs. After a move, the display's modes
  are those of the monitor it is on now, read from its EDID, and the
  next change is made for that output.
- A monitor moved while a mode waits to be confirmed: the mode before
  is put back first ("gpu: the picture is to be brought to connector 3
  (HDMI) while a mode asked for waits to be confirmed: the mode before
  is put back first"), then the picture is brought over. A second
  monitor, or the monitor switched off and on, leaves the question as
  it is.

tests/489_display_modes_runtime.mlx holds the lists, every request and
the remembered file on the host; tests/498_gpu_together_runtime.mlx the
mode change, the hot plug lines and the move together, each in the
middle of the others; tests/490_gpu_mode_change_runtime.mlx
the Radeon's change against a card that is a table (the same writes and
table runs as a boot's mode set for that timing, the picture's two
places in turn, a failure at every table); tools/check_brix_modes.sh the
whole of it on QEMU's adapter, with the screen dumped after each step.

## Sound

A sound output is a node, `/devices/sound/N` (spec/04-stdlib/os/brix.xml,
Sound):

- read, it is a record of 128 bytes: what it is (USB, HDMI, DisplayPort,
  analog, none), its name, rate, channels and bits, what was played and
  how often it ran dry;
- opened to write, it is held: one writer at a time, the next is told
  `busy`; frames go in, a period (480) at a time, and the handle waits
  as every other does until there is room for the next;
- the device gone (the card pulled out, the monitor away), the node is
  gone too, and who holds it hears `peer_gone`;
- it is the logged-in person's alone, as the keyboard and the mouse are.

What feeds the nodes (kernel/sound.mlx holds the ring between the writer
and the driver):

| Driver | Plays through |
| --- | --- |
| `usb.mlx`, `usbaudio.mlx` | a USB sound card (USB Audio 1.0), also one plugged in later |
| `hda.mlx`, `hdacodec.mlx` | an HD Audio controller: a board's line out; and the sound function of a graphics card, for the next |
| `gpu_sound.mlx`, `gpu_audio.mlx` | a monitor on the Radeon's HDMI or DisplayPort, from the mode set on |
| `sound_null.mlx` | nobody: the output `none`, only where QEMU has its `edu` device (the checks') |

Programs do not open the nodes themselves: MLX Audio does
(projects/desktop/audio, `resonance`), which the bus of a person's
session starts with the session. It takes the monitor's output, else the
first there is, and mixes what the programs play. In a terminal of the
desktop:

    mlx-audio status             which outputs there are ("device = p",
                                 the output, its name), which is chosen
                                 ("output"), which plays ("playing",
                                 also when auto chose it), underruns
    mlx-audio tone 440 2         two seconds of a tone, no file needed
    mlx-audio play FILE.wav
    mlx-audio output brix:1      that output from now on; auto: by itself

When an output goes (the monitor off, the card pulled out) and comes
back:

- by itself (`auto`), the sound goes on on the next output there is, and
  returns to the monitor within about two seconds of its coming back.
  The same for the output that was chosen last time and was not there
  when the session started. One that is there but held by another program
  is left alone: what plays goes on until it is free.
- chosen by hand, the output is waited for: the programs play on, to
  nobody (`output-problem = missing` in the status), until it is there
  again, under whatever number. No other output is taken for it; choosing
  another, or `auto`, ends the waiting.

The top bar and Settings name the output that plays beside "Automatic".

`sound-tone N HZ MS` plays a tone into /devices/sound/N without any of
that, while nobody holds the output (a session's resonance does).

Not there: recording (no microphone, no line in), PulseAudio's socket for
foreign programs, USB Audio 2.0 cards, more than two channels, and
compressed sound over HDMI or DisplayPort.

While the kernel writes much to a serial port (`cat /devices/klog` on a
serial console) it does nothing else, and sound that plays then may
crackle: the kernel's log says "not served for N ms". That is the serial
port's doing and not the sound driver's.

tools/check_brix_audio.sh plays through every driver QEMU has a device
for and through resonance in a session, and reads back what QEMU's sound
card wrote down. The Radeon's sound has no device in QEMU:
tests/905 to 907 hold it against tables of its registers, and it has not
been heard on a machine yet. So:

### To be tried on the machine (H11, Radeon)

1. The monitor on HDMI, the machine started without a key held. Log in,
   open a terminal (Alt+Enter). `cat /devices/klog` (or `logserve`, page
   /klog; or boot.log) has these lines, with this machine's numbers:

       hda: controller 21:00.1 (6 output streams, interrupts by MSI), 1 codec
       gpu: sound on connector 2 (HDMI): /devices/sound/0, DELL U2720Q
       sound: /devices/sound/0 (HDMI: DELL U2720Q), 48000 Hz, 2 channels, 16 bits

2. `mlx-audio status` has a line `device = p`, `brix:0`,
   `HDMI: <monitor>`, and `output-problem = ` with nothing after it.
3. `mlx-audio tone 440 2` is heard: two seconds, one tone, no crackle.
   `mlx-audio play FILE.wav` with a WAVE file of your own from a disk.
   `mlx-audio status` afterwards says `underruns = 0`. (The monitor's own
   volume and mute first: a monitor without speakers plays through its
   headphone jack.)
4. The same with the monitor on DisplayPort, started anew: the lines say
   `(DisplayPort)`, the output is `DisplayPort: <monitor>`.
5. Another mode in Settings, Display, kept; then the tone again. The log
   has a second `gpu: sound on` line, and the output may have another
   number.
6. A video with sound in Voyager.

When nothing is heard, this is what to send: every line of the log that
begins with `hda:`, `gpu: sound` or `gpu: no sound`, and what
`mlx-audio status` says. What the log says by itself:

- `gpu: no sound on connector 2: its mode is not one this driver set`:
  there is no sound over HDMI or DisplayPort on a mode the firmware set,
  because the audio clock is worked out from the pixel clock and that is
  known only for a mode the kernel set. Another line of the log says how
  it came to that:
  - `gpu: plan: nothing to set (the controller shows the monitor's own
    mode as it is)`: the firmware had the monitor's own mode already, so
    the kernel set none. Or `gpu: plan (a): the controller runs this
    timing already; ...`: it had the monitor's timing and stretched a
    smaller picture, and the kernel only switched the scaler off. In both
    cases choose a mode of another size in Settings, Display, and then
    the first one again: the kernel sets both, and each has sound. N at
    the start changes nothing here, and neither does choosing the mode
    that runs: there is nothing to set then either.
  - `gpu: this boot: the firmware's picture is kept`: F was held at the
    start, now or at an earlier one (it is remembered). N held at the
    next start forgets it, and the monitor's own mode is set, unless the
    firmware has it already (above).
- `... the monitor takes no sound`: its EDID names no sound format. A
  monitor that only has the bit for basic audio, and names none, gets
  none either, as on Linux.
- `... no HD Audio function`: the card's sound function (21:00.1) was not
  found; `... the output sends a DVI signal`: DVI carries no sound.
- `hda: /devices/sound/0: not served for 93 ms, its buffer was played
  out`: the machine was held up for longer than the buffer lasts; a gap
  is heard.

Two monitors plugged in at the same moment, one of them in the place of
another of the same size but with another timing, should give one
`gpu: sound on` line for the first output, once its picture was judged
(four seconds at most): two such lines, or none, are worth sending too.

## The network

A virtio network device (QEMU's `-netdev user,id=n0 -device
virtio-net-pci,netdev=n0`) is /devices/net0 (`VirtioNet`,
virtionet.mlx: the legacy transport, a receive queue with buffers posted
ahead and a transmit queue, on a virtqueue of their own, virtqueue.mlx);
"brixOS: /devices/net0, 52:54:00:12:34:56 (virtio, IRQ 11)" at boot.
The kernel's stack (kernel/net) runs on it:

- stack.mlx: Ethernet, ARP (a table of the neighbours, a request when
  one is missing: the packet waits for the answer, four packets at a
  time, the neighbour asked three times a quarter of a second apart;
  when nobody answers what waited is dropped, and an echo request's
  ping socket is told in ICMP's words, "host unreachable" from the
  machine's own address), IPv4 (one address, netmask and gateway; no
  fragments; 127.0.0.0/8 is the machine itself: what is sent there
  comes straight back in, from the address it was sent to, with or
  without an address of the network's, a link, or a network device at
  all, and never goes onto the wire; what is sent to everyone,
  255.255.255.255 or the subnet's last address, goes to everyone's
  hardware address without a question, and what comes so addressed is
  for datagram sockets alone: a TCP segment or an echo request to
  everyone is not answered, and a stream's connect to such an address
  or to a group's is refused as invalid) and ICMP (echo answered).
  What cannot leave the machine as it is (reach.mlx works it out from
  the configuration: no device, the link down, no address, no gateway
  to it) is not tried: a socket's connect or send says unreachable at
  once. The
  addresses are /system/settings/network's (`address`, `netmask`,
  `gateway`, `nameserver` lines) or DHCP's. Until one of them gives an
  address the stack has none: it sends nothing but DHCP's messages
  (from 0.0.0.0), takes nothing but DHCP's answers and answers no ARP
  request. What the file or DHCP's answer leaves out is none: without
  a gateway only the own subnet is reached (a send or a connection to
  anywhere else is unreachable), without a name server resolv.conf has
  no line and no name is looked up; a netmask left out is the one of
  the address's class, and a file whose netmask line is none (a hole
  in its bits, or 0.0.0.0) is not used at all ("brixOS:
  /system/settings/network is not used: 255.0.255.0 is no netmask";
  DHCP asks). The kernel writes /system/settings/resolv.conf for
  programs that look names up, and says at boot "brixOS: net0 is
  10.0.2.15, gateway 10.0.2.2, name server 10.0.2.3 (DHCP)" (without
  "(DHCP)" for the file's; "none" for a gateway or a name server there
  is not). The link is looked at on every tick of the timer
  (netdev.mlx): when it goes or comes the log has a line ("net0: the
  link is down", "net0: the link is up, 1000 Mbit/s full duplex", with
  the frames that were not sent meanwhile when there were some), while
  it is down nothing is handed to the card, and when it comes the
  neighbours are forgotten and DHCP begins again. At boot a link that
  is not up yet is waited for, half a second at most (QEMU's igb has
  it a third of a second after its start), so that the first programs
  find it up.
- udp.mlx, tcp.mlx: datagrams; connections (active and passive open,
  segments of MSS bytes within the peer's window from a send ring,
  sent again after a timeout that doubles, data received in order into
  the socket's ring and acknowledged at once, FIN both ways, RST; no
  selective acknowledgement, no slow start). A connection its program
  closed still sends what is left and waits for the peer's end; one
  that stands still for 20 s with nothing on its way is reset (a peer
  that never closes its side, or takes no more, would keep one of the
  sockets for good). What is asked of a listener and not made yet (its
  SYN came, our SYN+ACK went) is a record in halfopen.mlx's table and
  takes no socket: 64 of them at a time for the machine, the one that
  waited longest giving way to a newcomer; the SYN+ACK goes again
  after one and three seconds, and after seven the record is dropped.
  The peer's ACK makes the connection, which waits in the listener's
  queue (16 at most; while it is full a SYN gets no answer) until the
  program accepts it. (The queue was 4, counted together with what was
  only asked, and a connection asked took a socket for 71 seconds:
  four SYNs nobody followed up kept a listener deaf for that long.)
- sockets.mlx, api.mlx: the sockets a process's descriptors name
  (files.Kind.socket; 128 at most, a 16 KiB ring each), and what a call
  does to one. A call that has to wait leaves the process waiting for
  the socket to change (WaitKind.socket), as reads of pipes do. The
  connections a listener took do not hold its port: a program that
  listened and ended can listen there again at once.
- rings.mlx: the rings' memory (16 KiB in frames one after the other),
  kept for the next socket when a socket goes: frames in a run come
  from memory never used before, and when that has no piece so long the
  kernel walks all that came back to find one
  (memory.mlx's allocateContiguous).
- linux/socketcalls.mlx: Linux's socket calls (socket, connect
  (EINPROGRESS and SO_ERROR for a non-blocking one, as std.net makes
  them), bind, listen, accept, sendto, recvfrom, shutdown, the names and
  options) on AF_INET: std.net, std.net.dns (resolv.conf and hosts at
  std.platform's paths) and std.http.client run unchanged, so does
  wget (projects/wget: `wget URL [-O FILE]`, http and https).
- /system/settings/proxy (std.platform's `PROXY`, read by std.http.proxy's
  `fromSystem`; none in the image): the HTTP proxy that https and wss go
  through by CONNECT, a line `https http://[USER:PASSWORD@]HOST:PORT`,
  and a line `none LIST` of the hosts that go direct (no_proxy's form:
  names and their subdomains, addresses, CIDR ranges), `#` a comment; a
  program's https_proxy and no_proxy are taken over it. wget and Voyager
  (the WebKit port's https and wss) use it; logpush does not. Under
  QEMU's user network the host's proxy is at 10.0.2.2.

- lease.mlx, dhcp.mlx: unless the settings give an address, DHCP asks
  for one (RFC 2131). lease.mlx is the client and knows no kernel (its
  clock and its wire are two functions, so tests/455_dhcp_lease_runtime
  drives it on the host); dhcp.mlx puts it on the kernel's clock and
  UDP and does to the stack what it says. DISCOVER goes at boot (the
  boot waits half a second for the answer) and again after 1, 2, 4, 8
  and then every 16 seconds for as long as nobody answers, and at once
  when the link comes up. With an address held, the link coming up
  asks for the lease anew at once, of everyone (the cable may be in
  another network now; again after 1, 2, 4, 8 and 16 seconds while
  nobody answers): an ACK renews it, a NAK gives the address up, and
  without an answer it is kept until the lease ends. The
  ACK's address, netmask, router and name server are the configuration.
  The lease's time and its T1 and T2 are the answer's (options 51, 58,
  59; half and seven eighths of the lease without them, or where they
  do not lie in order inside the lease, or T1 is no seconds): at T1 a
  REQUEST goes to the server from the own address, at T2 to everyone,
  each again after half of what is left (a minute at least); when the
  lease ends or a server answers NAK the address is given up (the
  stack has none again) and discovery starts from the beginning. A
  lease for ever is not renewed. When the answer comes after the boot
  has said "net0 has no address yet (DHCP is asking)", the kernel says
  "brixOS: net0 is ..., gateway ..., name server ... (DHCP)" then, on
  a line of its own, and again only when a renewal changes the
  configuration; an address given up is "brixOS: net0 gave up
  10.0.2.15: its lease ran out (DHCP is asking)" (or ": the DHCP
  server took it back"). settings.mlx reads the network file and
  writes resolv.conf.
- native/sockets.mlx: brixOS's own socket calls (spec calls 39 to 46:
  socket_open of a stream, datagram or ping socket, bind, connect,
  listen, accept, send, receive, info; std.os.brix's socketOpen and
  the rest). A call never waits: it says would_block and the program
  waits on the handle (READABLE, WRITABLE, PEER_GONE, ENDED). A packet
  to our own address goes through the stack at once (a loopback), so a
  program may talk to itself; a machine without a network device has
  sockets too, for 127.0.0.0/8. A connect or a send that cannot leave
  the machine as it is says unreachable (status 27; ENETUNREACH on the
  Linux layer), at once: the link's record says which of the reasons
  it is, and wget says it ("cannot connect: this machine has no
  address", "... the network link is down", "... this machine has no
  network device", or that no gateway leads to the host). It was a
  connection tried for over a minute, and would_block for a datagram.
- ping (projects/ping): `ping [-c COUNT] HOST` (an echo request a
  second until Ctrl+C or COUNT of them; a line for each reply with its
  time, one for each request without an answer, then the loss and the
  least, mean and greatest time), on a ping socket by brixOS's own calls
  (host.brixos.mlx: socket_open's kind 3, the one wait, the interrupt
  event; host.mlx is Linux's datagram socket of IPPROTO_ICMP). The
  kernel sets the identifier and gives the socket its replies, and
  ICMP's word that a request was not delivered: a router's, or the
  kernel's own when nobody said the hardware address the request was
  to go to (ping then says "no answer from 10.10.36.9 (its hardware
  address is not known: nobody answered for it)", or names the
  gateway). The destination is the address given with the send (its
  port means nothing); unreachable says the request cannot leave the
  machine as it is (the link is down, there is no address yet, no
  gateway leads there), would_block that the device is busy: ping
  tries again for the request's second and then says which it was
  ("seq=7 could not be sent: the network link is down"; the link as it
  is then, so a cable that comes out during a run shows request by
  request); the summary counts such requests apart ("0 sent, 0
  received, 1 could not be sent"). 127.0.0.1 is answered from
  127.0.0.1, also on a machine without a network device. A request
  that went and stays without an answer while the link is down says
  so ("no answer for seq=7 (the network link is down)"); a reply from
  another address than the one asked is marked
  "(not the host asked)". A reply's time is from before the request
  was handed to the kernel. A name that cannot be looked up is said
  with the reason (no name server set, none answered, the server
  answered that it cannot look names up, no such name, no name at
  all), and, where no server is set or none answered, with what
  stands in the way on this machine's side (the link down, no address
  yet). Each request's second gives back what it took of the value
  arena (std.turns): ping left running does not grow.
- link.mlx: the link's state for programs. /devices/net0 is a node of a
  kind of its own (as /devices/framebuffer is the display's): a read
  gives the link's record as things are at that moment (spec
  `<NetworkLink>`, 72 bytes with its length first: whether the cable is
  in (igb's status register, virtio-net's status word), DHCP still
  asking, where the address is from (nowhere yet, DHCP, the settings
  file), the speed where the card says it, the hardware address, the
  driver's name, the address, netmask, gateway and name server
  (0.0.0.0: none), the frames received and sent, and the seconds
  DHCP's lease still runs and was given for). The record was 64 bytes
  before the lease's two words: a program that asks for 64 gets those
  as they were. std.os.brix's `networkLink(index, &link)` reads it
  into a struct. A machine without a network device has no such node.
  Until DHCP has answered the record has no address, and the boot line
  is "brixOS: net0 has no address yet (DHCP is asking)".

The settings app's Network page (projects/desktop/settings,
network.brixos.mlx) shows that record for every link, read again every
two seconds: connected or no cable, the address with its prefix length
and "by DHCP" or "from the settings", gateway and name server ("None"
where there is none), how long DHCP's lease still runs, hardware
address, driver, the frames; and how to give a fixed address
(/system/settings/network, read at boot). Nothing is changed from the
page yet.

The top bar reads the same records (projects/desktop/topbar,
network.brixos.mlx, in the place of the Linux bar's nexus and
/sys/class/net) once a second on its tick: its control centre's network
tile shows "Ethernet" with the address, lit, for the first link that has
a cable and an address, else "No address yet", "No cable" or "No device";
the tile's symbol stands as a sign on the bar, left of the control
centre's toggles; a click on the tile opens the settings on the Network
page (there is nothing to switch). The bar is drawn again only when
that changed, and under a compositor run with --verbose it says so
("horizon: network: net0 connected, 10.0.2.15"; tools/check_brix_nettile.sh
pulls the cable, and boots without a card and without a DHCP server).

tools/check_brix_net.sh boots with the user network: DHCP, ping as a
person types it (tools/brix_ping_cases.sh, which the igb check goes
through too: a neighbour not spoken to yet, whose first request the
kernel keeps until its hardware address is known, the gateway, an
address nobody has, the machine itself, a name, the count's forms, two
at once, forty in a row, Ctrl+C; QEMU's capture of the frames says
where the echo requests went), wget fetching files (a small one, a 400
KiB one, a missing one) from an HTTP server on the host, the native
calls (a stream to ourselves, a datagram, an echo; a stream and a
datagram to 127.0.0.1), and the link's record as netcalls reads it,
with the lease; then again on a wire without a DHCP server (no address:
nothing but DHCP's questions is on the wire, a datagram sent to
everyone is not heard, resolv.conf is empty, 127.0.0.1 is reached all
the same), with the cable out until after the boot (the address said
when it comes), on another network (192.168.76.0/26: the record has
what that DHCP server answered), with a fixed address in the settings
file (the first packet through its gateway answered), with an address
line alone (no gateway, no name server: the own subnet and nothing
else), with an address line of 0.0.0.0 (that is no address: DHCP
asks), with a netmask line that is none (the file not used), without a
card (ping 127.0.0.1, the native calls and logserve asked by wget all
the same; anywhere else unreachable), and on a network of the
check's own (tools/brix_lan.py at the other end of QEMU's socket
network: a name server, also deaf to a first question and unable to
look a name up, replies later than a second, a reply twice, one from
another address, a neighbour slow to say its hardware address, a
router that says a host cannot be reached, also of one that answers, a
host and a gateway nobody answers for; the subnet's address for
everyone; a name whose IPv6 question the name server drops, which is
not asked: std.net.dns asks for AAAA records only on a system that has
IPv6 sockets; and a listener, in raw frames: a connection asked of
everyone is not answered, and behind 4 and behind 100 more connections
begun and never finished a real request is answered within two
seconds).
tools/check_brix_net_igb.sh does the cable pulled and put back (also
while a ping runs: the kernel's lines, what cannot be sent said at
once, the lease asked for anew), the late answer on the igb card, and
a ping at the first prompt with a fixed address.
tools/check_ping_linux.sh runs ping's Linux build on the loopback of a
network namespace of its own, and watches that it does not grow while
it runs. tests/455_dhcp_lease_runtime.mlx runs the
lease's renewal and end on a clock of its own (QEMU's user network
gives a lease of a day, and its length cannot be set).
tools/check_brix_desktop.sh opens the Network page and pulls the cable.
tests/464_net_reach_runtime.mlx and tests/465_tcp_half_open_runtime.mlx
run reach.mlx (the netmask's rule, everyone's addresses, the way a
packet takes) and halfopen.mlx (the table's rules) on the host.
Not yet: IPv6, a second link, the configuration changed while the
system runs.

## The kernel log handed over (logpush)

A boot whose screen stays dark cannot be photographed. So the machine
hands its kernel log over by itself: logpush
(projects/brix/tools/logpush) uploads it over HTTPS into a private
GitHub repository of the machine's owner, from where whoever looks into
the boot (and has been let into that repository) reads it. Nothing is
ever uploaded into this project's own, public repository: logpush knows
no repository but the one its settings name, asks GitHub about that one
before every upload and uploads nothing unless the answer says it is
private, and the token its owner makes for it can write nowhere else.

### Once: the repository, the token, the file

1. On GitHub, make a **private** repository for the logs (any name, say
   `brix-logs`), with "Add a README file" ticked so that it has a
   branch.
2. Make a token that may write that one repository and nothing else:
   Settings, Developer settings, Personal access tokens, Fine-grained
   tokens, Generate new token; Repository access: "Only select
   repositories" and the one repository; Permissions, Repository
   permissions, Contents: "Read and write" (GitHub adds Metadata:
   Read-only itself). Its text begins with `github_pat_`.
3. In this checkout's top directory, write the file `logpush.local`
   with an editor: two lines, the repository and the token.

       OWNER/brix-logs
       github_pat_...

   .gitignore names the file, the copies an editor leaves beside it
   (`logpush.local~`, `.logpush.local.swp`, `logpush.local.bak`, a
   `.txt` added to its name) and every name that begins with
   `logpush.local` (`logpush.local2`, `logpush.local-old`): git does
   not show them and no commit takes them. Keep it that way (`chmod 600
   logpush.local`; never `git add -f`; no copy of it under a name that
   does not begin so).
4. Build as always, `./mlx build brix`, and copy
   mlx-out/bin/brix/esp/EFI/BOOT/BOOTX64.EFI to the machine. The build
   takes the file into the image as /system/settings/logpush when it is
   there; without the file the image is the one everyone builds, and
   uploads nothing. (An image that is built already takes it without a
   build: `mlx-out/bin/brix-image --add BOOTX64.EFI BOOTX64.EFI
   settings/logpush=logpush.local`.)

That image carries the token: it is for the one machine, not to be
published or passed on. A token that got out is revoked on the same
GitHub page, and a new one written into the file.

Further lines may follow the two, each a word and what it sets:
`machine NAME` (this machine's name in the paths, else `brix`),
`branch NAME` (else the repository's own), `again SECONDS` (when the
second upload of a boot comes, else 120; 0: none), `api https://HOST`
(a GitHub of one's own instead of api.github.com). Lines that begin
with `#` are notes.

### What then happens by itself

logpush.service starts `logpush boot` at every boot, in the background:
nothing waits for it, the shell and the desktop come as fast as
without it. It waits until the network has an address (90 seconds at
most; DHCP answers a few seconds into the boot), then uploads, each as
a new file:

    MACHINE/2026-11-17T20-41-07Z/klog-0000031.482s.txt
        the kernel log (/devices/klog) as it was 31.482 seconds after
        the boot of that date and time (UTC, by the machine's clock)
    MACHINE/2026-11-17T20-41-07Z/previous-boot-klog.txt
        the log of the boot before, as klogsave kept it on a brixfs
        volume (boot.previous.log): after a boot that went dark, this
        is that boot's log. Once a boot.
    MACHINE/gpu-rom-1a2b3c4d5e6f7a8b.rom
        the graphics card's ROM as the kernel read it (/devices/gpurom),
        named by its bytes (the start of their SHA-256): the same ROM is
        the same name at every boot, and a name the repository has is
        not uploaded again

The directories sort by time; the newest is the last boot. Two minutes
after its first upload the service uploads the log once more, when it
has grown (what is tried on the machine happens during the boot and
after it). What stands in the way for a moment (no name server yet, no
answer, GitHub's side) is tried again, five times in all, 5, 10, 20 and
40 seconds apart; what will not pass by waiting (a token GitHub does
not take, a certificate that is not trusted) is said once and not tried
again. A try after the first uploads only what did not go before: the
kernel log, once uploaded, stays one file while the log of the boot
before or the ROM is tried again, and the second upload, two minutes
later, takes with it what of them the first could not get through.

What it did is a line each in /temporary/logs/logpush.log (`cat` it):

    logpush: uploaded the kernel log (48213 bytes) as brix/2026-11-17T20-41-07Z/klog-0000031.482s.txt

Then the service stays, asleep, for the next part. (In an image without
settings it says that in one line and ends. `impulsectl status` shows
the one that stays as "starting": a oneshot that has not ended.)

### By hand

    logpush

uploads the kernel log as it is at that moment, as often as wanted
(each a file of its own name in the boot's directory), and says the
same lines on the terminal. In root's shell (the serial console's)
logpush reads the settings and uploads itself. In the desktop's
terminal the person logged in is `brix`, who may not read the settings;
there logpush asks the service to upload (over a listener node,
/temporary/logpush: brixOS's own way from one program to another) and
says the lines the service sends back. The service takes nothing from
the asker, uploads what it always uploads to where its settings say,
and answers one upload in three seconds at most.

### A system installed on the machine's disk

All of the above is the system as the boot image carries it. On a
machine where `install` once copied the system onto a volume, /system
is the disk's from then on and the boot image's own is at /volumes/boot:
a new BOOTX64.EFI brings a new kernel, and the programs, services and
settings stay the disk's. There logpush uploads only when the installed
system has it: a system installed from an image with logpush and its
settings (`install` copies /system/settings/logpush with the rest and
keeps its mode, 0600, so the token is then on that volume as well; the
volume's blocks are root's alone to read like every disk's). After an
image with a new token, or the first one with logpush: install again
(`install` says how: the volume's system directory removed first). And
on an installed system `logpush` by hand works in root's shell alone:
/temporary is on the disk there, a directory of a volume holds no
listener node, and the service ends after its uploads instead of
staying for askers (its log has the uploads, `impulsectl status` says
"done").

### What a line means

    no settings (/system/settings/logpush)
        the image was built without logpush.local: step 3 and 4
    line N of the settings is not a repository's name / not a token /
    none logpush knows
        logpush.local's line N is wrong (the line itself is never
        shown: it may be the token)
    this machine has no network device / the network link is down /
    this machine has no address yet
        the machine's side: no driver for its card, no cable, no answer
        from a DHCP server yet (`sysinfo`, the Network page)
    the name api.github.com cannot be looked up ... / was not found
        no name server came with the address, none answered, or the
        network's own name server does not know GitHub
    api.github.com refused the connection / did not answer
        something between the machine and GitHub does not let port 443
        through. logpush speaks to GitHub itself: it knows no proxy
    the certificate of api.github.com is not trusted: ...
        what answered is not GitHub as the image knows it: a root that
        is not in /system/settings/certificates (a proxy that opens
        TLS, or GitHub with an authority Mozilla's roots do not have
        yet: tools/update_ca_certificates.sh brings the file up to
        Mozilla's), another host's certificate (a network's login page), or
        one that is expired or not valid yet by the machine's clock
        (the date is said: set the clock). Nothing was sent
    this machine's clock is not set (it says 2000-01-01)
        the clock reads before 2026: a certificate cannot be judged
        without the date, so nothing is sent. Set date and time in the
        firmware's setup, as UTC
    this machine's processor has no source of random numbers
        the kernel's random numbers come from the clock alone there,
        and a TLS key made of them could be worked out: the token is
        not sent (a processor since about 2012 has one; the kernel's
        log says "random numbers keyed from ...")
    401: GitHub does not take the token
        mistyped, expired or revoked: a new token into logpush.local,
        a new image
    403: the token may not do this
        the token lacks "Contents: Read and write" for this repository
        (or GitHub's limit of requests is reached: later)
    404: no repository OWNER/NAME, or the token may not see it
        the name in logpush.local, or the token is for another
        repository
    OWNER/NAME is a public repository
        logpush uploads into private repositories only: make it
        private on GitHub (Settings, Danger Zone)
    409 / 500 and above / the connection ended before the answer was
    whole
        GitHub's side or the way there, for the moment: the service
        tries again by itself
    410: GitHub no longer takes the API version this logpush speaks
        logpush asks for GitHub's API version 2022-11-28, which GitHub
        serves until 2028-03-10 (its documentation in November 2026):
        after that a newer logpush, with the version GitHub serves
        then, and a new image
    422: GitHub does not take the file
        the branch of a `branch` line is not there (a name that is
        taken is tried under the next one before this is said)
    the settings ... are the system's alone to read, and the service
    that uploads for everyone else is not running
        logpush by hand as a user who is not root, and the service was
        stopped or has ended: its log says why

### The token on the machine

The settings are in the boot image (and, where the system was installed
on the machine's disk from that image, in the copy `install` made on
the volume) and nowhere else. The kernel gives
/system/settings/logpush to the system's user alone (mode 0600, as
/system/settings/shadow), and the disks' blocks as well
(/devices/disk*: the boot image is on one of them): a program of the
person logged in (brix) can read neither, and gets nothing of the
settings from the service it asks. What such a program can do is ask
for uploads (one in three seconds at most, of what the service always
uploads) and take the service's listener away: /temporary is every
user's to write, and the kernel does not yet keep one user's node there
from another, so a user's program can remove /temporary/logpush or put
up a listener of its own that answers `logpush` by hand with lines of
its own. No upload and nothing of the settings comes of that; after it
`logpush` by hand works in root's shell, or again for everyone once the
service is started anew (`impulsectl restart logpush`).

logpush reads the token from that file itself and sends it in the
request's header, over TLS, to the host of the settings; it is in no
argument, no environment, no line logpush says (every line is searched
for it before it goes out) and no upload. The service's log is
everyone's to read (as every service's in /temporary/logs); should
logpush ever crash there, std.crash's report in it shows the
processor's registers, and a register may hold eight bytes of what the
program had in hand at that moment, the token too while a request is
made: a log with a crash report in it is not to be passed on whole.
The chain of certificates must lead to a root in
/system/settings/certificates (the image carries Mozilla's roots for
websites, the ones Firefox trusts for TLS servers, made by
tools/update_ca_certificates.sh from Mozilla's certdata.txt;
projects/brix/settings/certificates names the NSS release and lists
each root with its fingerprint) and the certificate must be
api.github.com's; nothing in
the program switches that off, and a redirect is never followed. An
intermediate certificate a server leaves out is not fetched either
(std.http.client's sessions fetch one from the http:// address the
certificate names, docs/reference/stdlib.md, "Issuers a server left
out"; logpush sets `fetchIssuers` off, and speaks to GitHub alone). The
key of the TLS connection is made of the kernel's random numbers
(kernel/random.mlx: ChaCha20 under a key from the processor's own
source, RDSEED or RDRAND; system_info says whether the processor had
one, and without one logpush sends no token). The network is brixOS's
own socket calls (std.net on brixOS), not the Linux layer.

tests/487_logpush_runtime.mlx tries the program on the host against
servers of its own (the requests byte for byte, the settings in every
form, every answer, TLS that verifies and TLS that does not, the token
in no line), tests/488_kernel_random_runtime.mlx the kernel's
generator; tools/check_brix_logpush.sh boots it all in QEMU against a
server on the host that plays the API, without TLS and behind std's
own TLS server (`test-endpoint http://HOST:PORT` in the settings is for
the former: an address without TLS, which takes only a token that
begins with `test-`, so that no real token can go out in the clear
whatever a settings file says).

## brixfs: the disk's format

brixfs (projects/brix/brixfs.mlx, the format; kernel/volume.mlx, the
kernel's side; tools/brixfs, the tool) is copy on write: nothing in use
is written over.

- Blocks of 4 KiB. Blocks 0 and 1 are superblocks taking turns; the
  valid one (its checksum right) with the higher generation is the
  volume. It names the inode table's root block, the next inode number
  and the snapshot table.
- The inode table: a root block of 512 inode block numbers, 16 inodes of
  256 bytes each (format version 2). An inode names its owner and group.
  A file's data is named by extents (a run of blocks: where in the file,
  how many, where on the disk): 12 in the inode, else in a block of 256
  (depth 1) or in up to 512 such blocks one block names (depth 2), so a
  file written in one go is one extent; a directory's data: 64-byte
  entries (inode, name); a symbolic link's: its target; a FIFO has none.
- A commit writes what changed into free blocks: of a changed file the
  pages written since the last commit (each page of the tree carries a
  changed mark), the rest keeps its blocks, and its extents are made
  again (`Store.writeFile`: an extent goes on while the next block
  follows the last on the disk); a changed directory whole; the inode blocks with changed
  inodes, a new table root; then, between two flushes of the device
  (virtio's FLUSH when it offers it), the other superblock with the next
  generation. Until that one block is written the disk is the last
  commit, whole; after it, the new one.
- Free blocks are those no root reaches (the current one, the
  snapshots'): marked again at mount and after each commit. The same
  sweep notes the current table's free inode numbers; new files take the
  lowest of them before a number never used.
- A snapshot is the current root kept in the snapshot table:
  `snapshot -r /volumes/disk0 /volumes/NAME` commits, keeps the root and
  mounts it read-only at /volumes/NAME; `snapshot -d /volumes/NAME`
  takes it out (its blocks are free unless the volume still uses them).

In the tree, /volumes/disk0 is the current state. Nodes are read from
the disk when first used (`Vfs.ready`: a file's data at once, a
directory's entries as nodes not read yet); a change marks a node
(`Vfs.touch`); a node made in the tmpfs and linked into the volume
becomes the volume's (`Vfs.adopt`); moves between the volume and the
rest of the tree are EXDEV. Commits happen when the system is idle (every
process waits, e.g. at the shell's prompt) and at sync, fsync, syncfs.
The tree's nodes come in page-sized chunks made as they are needed (no
fixed count; `Vfs.grow`), and the tree is a cache: after an idle commit
(`Store.trim`), while more nodes are in use than its budget (one for
every 256 KiB of memory, 512 at least), clean directories read from the
disk are unloaded (the nodes they name freed, subdirectories first;
nothing open, changed or linked twice goes), and while less than a
quarter of memory is free, clean files' pages are dropped; both are read
again when used. stat
gives a volume node's inode number and the volume as its device.

    brixfs format /devices/disk0     on brixOS (it is mounted at once), or
    brixfs format disk.img           on the host (mlx-out/bin/brixfs)
    brixfs create disk.img 64        a formatted 64 MiB image (one that
                                     is there is kept; ./mlx build brix
                                     makes mlx-out/bin/brix/disk.img so)
    ext2 make disk.img 8 DIRECTORY   an ext2 image of a host directory
                                     (mlx-out/bin/ext2): brixOS mounts
                                     an ext2 disk read-only at its
                                     /volumes/diskN (kernel/ext2.mlx;
                                     Linux's images too, 1-4 KiB blocks)
    brixfs list disk.img             every path and size, the snapshots
    brixfs cat disk.img docs/a       a file
    brixfs blocks disk.img docs/a    a file's block numbers (0: a hole)
    brixfs check disk.img            the volume checked (the table, every
                                     inode's extents in range and no
                                     block in two files of one root,
                                     entries naming inodes that are
                                     there, link counts; the snapshots'
                                     roots too); also on brixOS, on
                                     /devices/diskN while mounted
    brixfs repair disk.img           checked, link counts mended in a
                                     new commit

A directory of 64 entry slots or more is looked up through an index
made at its first lookup (`Vfs.buildIndex`: hash slots in frames, two
for each entry slot, probed in order), kept up as entries are added,
and dropped with the directory's entries (unloaded, or when a chain
grows long: made again at the next lookup). The entries on the disk
stay a list.

Users: a process runs as a user and a group (0, the system's, at boot;
setuid and setgid, which only the system's user may use to become
another: `as USER[:GROUP] PROGRAM` of the tools does), new nodes are
theirs, chown changes that (an owner only the group), and the kernel
checks modes (`Vfs.permits`: read, write, execute for the owner, the
group, the rest; the system's user may everything but run what no bit
lets anyone run) when a path is walked (execute on each directory), a
node is opened, made, removed, renamed, run, or its mode and times are
changed (the owner's); the Linux layer says EACCES or EPERM, brixOS's
own calls denied. Owner and group are on the disk with the inode.

Not there yet: a directory is still written whole when an entry changed;
nodes held open or with more than one link stay in memory; no journal of
small writes between commits (a crash loses what came after the last
one, never more).

The pieces:

- **mlx4 `--target=x86_64-freestanding`**: the program's `_start` takes
  its value arena from rdi (base) and rsi (end) instead of mapping one,
  calls `main` and halts; no system call is made by the generated code.
  The code is position independent, so the kernel runs where the boot
  maps it (the higher half).
- **brix-image** (projects/brix/image): one file QEMU (or any Multiboot
  loader) boots. The first MiB is the boot blob: its code is AT&T
  assembly (blob.mlx, ap.mlx, efi.mlx) assembled by mlx-cc's assembler
  (compiler/cc/asm.mlx, through assemble.mlx: the layout's numbers as
  `.set` constants, the parts at their offsets by `.org`, the kernel's
  _start, brix_trap and brix_ap by relocation), its tables written by
  brix-image: the Multiboot header, the boot info the kernel reads
  (layout.mlx `Info`), GDT, TSSs, IDT, the 32-bit entry (page tables for
  the first GiB at 0 and at 0xFFFF800000000000, long mode), the 64-bit
  start (higher half, IDT, TSS, SYSCALL MSRs, SSE), the SYSCALL entry
  and a stub per vector (interrupt gates of DPL 0, but the breakpoint's,
  DPL 3 as on Linux: a program's int3 is the fault event with vector 3,
  SIGTRAP, not a general protection fault). Then
  the kernel's segments (at 2 MiB) and the archive of files
  (`BRIXFS03`: name, offset, size and packed bytes; `NAME=FILE` and
  `DIRECTORY/` arguments, sorted by name), up to the kernel's arena at
  112 MiB. A file of 64 KiB or more is packed where that saves an eighth
  of it, but for firmware/ and settings/, which the kernel takes in
  place at its start: in chunks of 256 KiB, each packed on its own (a
  zlib stream, std.flate at level 6, with its checksum), behind a table
  of where each chunk's packed bytes end (projects/brix/chunks.mlx, the
  one description brix-image and the kernel share; "Packed files"
  below). The kernel never unpacks a packed file as a whole. An archive larger
  than the room below the arena (one with Voyager.app in it) lies beyond
  the kernel's part: from 144 MiB (`Memory.FREE`) on in the Multiboot
  image, after a hole of the file; where the firmware loaded the file
  under the EFI loader, which copies only the blob and the kernel to
  1 MiB (and moves the archive into pages the firmware gives when the
  file lies within the kernel's part or beyond the 64 GiB the kernel
  maps). That may be beyond the first GiB, the only one the boot tables
  map: the kernel maps all of memory first, before anything reads the
  archive, and keeps the archive's pages out of the frames it hands out.
  A file an older brix-image packed in one piece (`BRIXFS02`) is not
  read by this kernel (the log says so); `brix-image --add` to such an
  image packs it again in chunks.
- **The kernel** (projects/brix/kernel), Mlx without std (but
  std.flate, for the archive's packed files), written as
  types that hold their functions and constants (`Space.map`,
  `Process.load`, `Terminal.read`, `layout.Op.OUTB`); the state is a few
  module variables of those types (the frames, the process, the
  terminal, the clock), reached through functions (`process.current()`):
  - cpu.mlx: mlx4 has no privileged instructions, so the kernel asks the
    blob for them by SYSCALL from ring 0 (`Port`, `Cpu`, `Msr`,
    `BootInfo`: port I/O, CR2/CR3, INVLPG, WRMSR, entering user
    mode); the entry tells the kernel's calls from the program's by the
    return address's half. The time-stamp counter is not privileged: the
    kernel reads it itself (`Cpu.timestamp` is `@cycles()`).
  - serial.mlx, console.mlx: `Uart` (COM1: output polled, input by its
    receive interrupt) and `Console` (`console.out`).
  - interrupts.mlx: `Irq`, the two 8259 PICs moved to vectors 32 to 47
    with only the timer (the PIT's channel 0, 100 Hz) and the serial
    line unmasked; end of interrupt, spurious IRQ 7 and 15. The kernel
    runs with interrupts off (trap gates and SYSCALL clear IF): they
    come in user mode, or while the idle loop halts.
  - memory.mlx: `Page`, `Frames` (physical frames from the Multiboot
    memory size, with the count of their holders), `Space` (an address
    space sharing the kernel's half: map, translate, back, release,
    write, clone sharing its pages, copyOnWrite, destroy).
  - vfs.mlx: `Vfs`, the file system: a tree of `Node`s in memory (a
    tmpfs). A file's data is in pages (12 direct, an indirect page, a
    double indirect one; shared between files, copied on write), a
    directory's in 64-byte entries; a node lives while a directory names
    it or a descriptor holds it. The tree at boot is the layout above.
  - linux/filecalls.mlx: `FileCalls`, the calls on paths (relative to the
    working directory or a directory's descriptor): open/creat with
    O_CREAT, O_EXCL, O_TRUNC, O_APPEND, stat/statx, access, getcwd,
    chdir, mkdir, rmdir, unlink, rename, link, truncate, chmod, utimensat,
    statfs, getdents64, copy_file_range; `Compat`, Linux's paths onto
    brixOS's; /proc/self/exe (a shell runs scripts by it).
  - archive.mlx, elf.mlx: the boot archive's files, and `Store`, the
    unpacked chunks of its packed files ("Packed files" below); a
    static ELF program in any file of the file system, its segments
    copied into an address space (a packed file's: left where they are
    until touched, process.mlx `imagePage`).
  - process.mlx: `Process`: a program from the archive (a static ELF, as
    mlx4 and mlx-ld write them) in its own `Space`, its stack (argv,
    envp, auxv) and break, its mappings as regions (regions.mlx:
    `Regions`, sorted `Region`s in leaf frames under a directory frame;
    pages made on first touch: page faults, or the kernel preparing a
    range it is handed, for writing where it writes), its `Descriptors`,
    its pid, parent and group, its state (`ProcessState`: alive,
    stopped, a zombie), its threads (`threadCount`, `mainThread`,
    `eventThread`), the set of processors with its tables loaded, and
    the changes of its space that wait for other processors (`Change`:
    held pages, a narrowing, a copy-on-write break). A
    fault on a page that is there and allows the access (another
    thread's processor made it first) is answered as made, and the
    access made again.
  - bytes.mlx: `User`, the one way the call layers reach a program's
    memory (a load or store of 1 to 8 bytes, a copy into or out of the
    kernel, a fill): a value the kernel acts on is read once, into a
    local or a kernel copy (a path by `Process.fetchString`, argv and
    envp by `Process.strings`), and only bytes moved as they are (a
    read's, a write's) are copied straight. tools/check_brix_fetch.sh
    holds the call layers to it through the code graph, against
    tools/brix_fetch.audit (each site that prepares the program's
    memory, with its verdict).
  - thread.mlx: `Thread`, what a program does: what it waits for, its
    registers, SSE registers and FS base while it does not run, the
    processor it ran on last, its processor time and user cycles; its
    `Brief` (16 bytes: whether it is ready, runs, waits or is stopped,
    the kind and deadline of its wait, its process), all the scheduler's
    passes read of it; `Threads`, the table of both (256 slots and 15 a
    further processor, a process at most max(256, 2 x processors + 64)
    and half the table, as many slots kept for first threads as the
    process table has entries; a process's first thread in its
    process's slot when that is free, else the lowest free slot, as any
    other thread; ids (slot + 1) | generation << 12; a brief marks a
    process's first thread, so a thread let go gives back what it
    counted; docs/internals/threads/SMART-THREADS.md step 4), and the
    buckets of the threads that wait on words of memory (step 7).
  - scheduler.mlx: `Scheduler`, the table of processes and the thread
    table beside it, made once in contiguous frames: fork (the
    pages shared copy-on-write, `Space.clone`), the end of a process (a zombie
    until its parent's wait4; SIGCHLD to it), signals sent (kill, Ctrl-C,
    Ctrl-\\ and Ctrl-Z to the terminal's foreground group: pending until
    the process runs), job control (a process stopped by SIGSTOP, SIGTSTP,
    SIGTTIN or SIGTTOU waits until SIGCONT; its parent sees it with
    wait4's WUNTRACED and WCONTINUED; a group behind that reads the
    terminal gets SIGTTIN), and the switch to the next process: when it waits, ends or yields, or when
    the timer's interrupt comes in user mode (its time slice, 10 ms, is
    over). A system call that has to wait
    (wait4, a pipe, the terminal, poll, nanosleep, sigtimedwait) leaves
    the process at its SYSCALL instruction to make the call again when
    what it waits for (`Wait`) holds, so no process needs a kernel stack
    of its own; while none can run, the processor halts until an
    interrupt. Each thread keeps its x87, SSE and AVX registers while
    it does not run (XSAVE's area where the processor has XSAVE, the
    kernel having set CR4.OSXSAVE and XCR0 to x87, SSE, AVX and, where
    there, AVX-512's states; FXSAVE's image without); a new program
    starts with the default ones.
  - pipe.mlx: `Pipe`s (4 KiB ring buffers, their readers and writers
    counted by the descriptors); files.mlx: `Descriptors` (of nodes or
    pipe ends, with their access mode, O_APPEND, O_NONBLOCK,
    close-on-exec: a pipe's or FIFO's read or write that would wait is
    EAGAIN with O_NONBLOCK, from pipe2, open or F_SETFL).
  - linux/system.mlx, files.mlx, terminal.mlx, clock.mlx: `System` answers
    Linux's system call numbers (`Number`) and structures for what a
    shell on a terminal needs: read, write, the termios of the serial
    line (`Terminal`: its input queued as the interrupt brings it, Ctrl-C,
    Ctrl-\\ and Ctrl-Z taken at once, so they reach a program that never
    reads; canonical
    mode edited as input comes, with echo, erase and EOF, raw mode,
    ONLCR, ICRNL; the foreground group),
    the window size, fork, execve, wait4, exit, kill, pipe, setpgid,
    umask, mmap/munmap/brk, read/write/lseek on files, poll, clocks
    (`Clock`: the TSC, its rate measured against the `Pit`, the `Cmos`
    clock), uname, getrandom, signals. A call it lacks is said once on the console (`[brixOS: system call N
    not there]`) and gets ENOSYS.
  - signals.mlx: `Signals`, a process's actions (rt_sigaction) and who
    sent each pending signal; threads.mlx: `LinuxThread`, a thread's
    view (its mask: rt_sigprocmask, rt_sigsuspend; the signals pending
    for it, a signal sent to the process waiting for the thread that
    takes its events; its alternate stack: sigaltstack), indexed by the
    thread's slot. Delivered on the way back to user
    mode: the default action (ignore, stop, or end the process; the shell
    is ended only by its faults and never stops), or the handler on a frame as Linux builds
    it (rt_sigframe: the return to the restorer, the ucontext with the
    registers and the mask, the siginfo, the x87, SSE and AVX state as
    Linux's fpstate: XSAVE's area after FXSAVE's 512 bytes with
    FP_XSTATE_MAGIC1 and the software bytes at 464, FP_XSTATE_MAGIC2
    after it and UC_FP_XSTATE in uc_flags, or FXSAVE's 512 bytes alone),
    which rt_sigreturn takes back (the whole area only when the magic
    words and sizes are there, else the 512 bytes). On the alternate
    stack (SA_ONSTACK, or a handler nested on it) the frame is to fit:
    one that would go past the stack's bottom (MINSIGSTKSZ's 2048 bytes
    are less than a frame with AVX-512's state) is not written, and the
    program ends by SIGSEGV, as on Linux. A system call the process waited in ends
    with EINTR, or is made again with SA_RESTART; pause and sigsuspend
    end with a handler. A fault raises its signal (SIGSEGV, SIGILL,
    SIGFPE, ...), which a handler can take (std.crash's do), else the
    program ends with a report.
  - pci.mlx, virtio.mlx: PCI's configuration space, the virtio disk;
    volume.mlx: `Store`, the brixfs volume (mount, read, commit, sweep,
    snapshots).
  - frame.mlx, trap.mlx, shell.mlx: the trap `Frame` (registers saved,
    x87, SSE and AVX state below it on 64 bytes, by XSAVE or FXSAVE as
    the blob's CODE64 chose for each processor: `Frame.sse`, `Sse`, whose
    size and components come from CPUID 0xD; MPX, PKRU and AMX are left
    out of XCR0),
    `brix_trap` (system calls and the switches they bring, the timer's
    and the serial line's interrupts, page faults of a process's regions, a crash
    report for the rest: a faulting program ends with SIGSEGV), and
    the first process (impulse, or flux without it), started again
    (every other process ending) when it exits or faults; power.mlx:
    system_power (the volumes committed, the other processors stopped,
    the NVMe disks told, then halt, power off or restart); acpi.mlx: the firmware's tables
    read (never run), for smp.mlx's processors and for the system's end.

The machine is powered off by ACPI's soft off (S5): the sleep type the
DSDT's `\_S5` names, written with the sleep enable bit to the PM1 control
register the FADT names, ACPI mode turned on first where the firmware
left it off. There is no AML interpreter: `\_S5` is a name with a
package of small constants in every table seen, and that one form is
read, inside the table's own length; a package that is not two sleep
types, or two definitions that differ, is not taken (what went to the
register would be a guess). A restart is the FADT's reset
register where there is one, then port 0xCF9, then the keyboard
controller's reset line where there is a controller, last a fault the
processor cannot take. The kernel says at boot what it found:

    brixOS: power off by ACPI: PM1a control at 0x604, S5 type 0 (ACPI mode is off: turned on first, 0x2 to port 0xb2); reset by ACPI's reset register (port 0xcf9, value 0xf)

and at the end each step it takes. A machine whose tables give no S5 (the
line says why) gets the ports of QEMU's chipsets tried, which are also
the last attempt everywhere; one that is still on afterwards says so on
the screen, with the line above and the steps it took (they were said
while a program had the display), and stays halted.

Not there yet: orphaned process groups (a stopped one whose parent
ended stays stopped), TOSTOP's SIGTTOU, other processes running while
the disk works for one, the APIC (the legacy PICs do), groups a user is
in beyond its own, the kernel on more than one processor (the others start
and wait halted).

## brixOS's own interface

brixOS is a Unix in what a person sees, but its kernel interface is its
own (spec/04-stdlib/os/brix.xml): handles with rights instead of
descriptor numbers, one wait over the states of handles with a deadline,
reads and writes that name their position (no cursor in the kernel),
spawn and branch (a copy-on-write copy of a process, as snapshots copy
trees) instead of fork alone, a queue of events and one upcall per
process instead of signal numbers, handlers and masks, groups and
sessions as objects, its own status codes. Its calls are SYSCALL with
NATIVE_BASE (0x4000) + n; Linux's numbers below that are a translation
layer (kernel/linux: system.mlx, filecalls.mlx, errno.mlx) for the
programs built for Linux, and std.posix will be a facade over the native
calls.

A program starts with a start block (spec call 20, 22 and 47): its
arguments and environment (on its stack, as Linux lays them out) and its
handles by role, records of a role and a handle: input 1, output 2,
errors 3, directory 4 (a directory handle: the working directory at the
start), session 5 (the terminal; the first shell's 0 is one), a
spawner's own from 16. process_spawn takes the block and the handles the
child gets (a role names one of them); process_replace takes a block
naming the caller's own; a branch copies the roles; process_start gives
a program its roles as (role, handle) records (std.os.brix: `Start`,
`RoleRecord`, `Role`, `startRoles`, `handleFor`). std.spawn and flux
pass input, output, errors and their session on; the native tool prints
what it got (tools/check_brix.sh).

What there is: kernel/native (calls.mlx, objects.mlx, processes.mlx,
nodes.mlx, streams.mlx): handles (close, duplicate, info), wait, read and
write (at a position or streaming), nodes (open with read, write,
create, exclusive, truncate; info; make a directory, a FIFO or a link;
remove; list), streams (a pipe's two ends), channels (messages of bytes
and handles, which move from the sender's table to the receiver's;
kernel/channel.mlx), memory (map, unmap), processes (spawn a program
with exactly the handles given, branch, replace, exit, take a child's
change, send an event; a process handle's state says when it ended or
changed), events (claim, take, the upcall), the clocks, rename and
snapshots of a tree by its handle (kernel/names.mlx, the core's, which
the Linux layer's rename and SNAPSHOT use too), timers (kernel/timer.mlx:
readable when expired, a read takes the count; native/timers.mlx),
memory objects (kernel/memoryobjects.mlx: pages mapped shared, an entry
bit keeps them shared through a branch; 4,096 in the system, 16 MiB
each at most, their records and frame lists in frames of their own,
each with a serial number never used again, which its mappings
record), files mapped (node_map: the
file's own pages, copy on write, so every view and the file share them
until one writes), groups (group_join; a group
handle in front of the session, an event to all of it; process_group,
call 110, gives a handle to the group a process is in, to hand on: a
service starts a command in the job of whoever asked it, which is how
priv works). Native programs
see brixOS's own layout (/temporary; /tmp is the Linux layer's).
std.os.brix for programs; projects/brix/tools/native, events, objects
and kinds show them (tools/check_brix.sh compares their lines). A handle names a slot of the process's table and
the generation the slot had ((generation << 12) | (slot + 1), which the
kernel alone makes; a program that wants a handle's slot asks
std.os.brix's slotOf): a handle
kept past a close stays invalid when the slot is used again (until the
slot has been closed 1,048,575 times more: the generation's twenty bits
count from 1 again). The Linux
layer's descriptors are the slots' numbers, its view of the same table
(handle_of_descriptor gives a descriptor's handle while std moves over).
The core answers in its own Status (status.mlx); the Linux layer turns
it into errno at its edge (linux/errno.mlx).

Events are the core's (events.mlx): Ctrl-C at the session is an
interrupt, a child that changed a child event, a fault a fault event,
with a detail; a kind the program has not claimed takes its default
(end, stop, go on, nothing), a claimed one waits in the process's queue
(events_take) or runs the one upcall (upcall_set; the registers and SSE
registers in a context record on its stack, upcall_return goes back; a
wait it interrupts ends with interrupted). How a process ended or
stopped is an exit code or an event. The Linux layer's signals are a
view of these (linux/signals.mlx): a signal number is an event with the
number as its detail, so it comes back as sent; handlers, masks and
rt_sigframes are the Linux layer's, and wait4's status words its
encoding. A process that has claimed nothing and set no upcall sees its
events that way; and a fault a process has not claimed still goes to a
handler it has there for the fault's signal, so a program that takes
some kinds itself (the compositor its terminate event) keeps the crash
report std.crash installed (tools/check_brix_crash.sh).
projects/brix/tools/events shows the native side.

A process has one upcall, and one table of handlers behind it
(std/bootstrap/os/upcalls.mlx), even when several modules carry std. In
a C program mlxlibc owns both (its signals are events: sigaction puts a
handler in the table); a plugin of Mlx it loads (libvoyager.so, whose
DT_INIT installs std.crash) or a program of Mlx it runs has its own copy
of upcalls.mlx, which the loader joins to mlxlibc's before the module's
constructors run (`__mlx_upcalls_join`, given mlxlibc's
`__mlxlibc_upcall_handle`, `_release`, `_queue` and `_handles`): the
module's handlers go into mlxlibc's table, which brings each of their
events back to the module (its `mlxUpcallJoined`), instead of the module
setting an upcall over mlxlibc's that took the C program's signals and
overwrote the routed and claimed kinds. A handler set later wins, as
sigaction's does, and its release gives the kind back to the module's
handler it took it from: C sees SIG_DFL where a module's handler is, so
a C fault handler set over libvoyager's std.crash that puts that SIG_DFL
back and returns (JavaScriptCore's way with a fault it does not know)
faults again into std.crash's report, and SIG_DFL for a signal C never
handled leaves a module's handler of its kind alone
(tests/threads/libc_upcall_plugin_brixos.c, tools/check_brix_libc.sh).
A kind is shared by its events, not only by its signals: a user event
with no signal's number in its detail (std.live's wake by the bus) goes
to the module registered for the kind, whether a C handler of SIGUSR1 or
SIGUSR2 came before it or after (WTF suspends threads with SIGUSR1 in
Voyager), and one with a number to the C program's handler of that
signal (tools/check_brix_live.sh's case 7, clive). The faults' signals
share the fault event too (SIGSEGV, SIGBUS, SIGFPE, SIGILL, SIGTRAP):
a processor's fault whose own signal has no C handler while another of
them has one goes to a module's std.crash, else to mlxlibc's own (the
handler the kind had before sigaction took it: upcalls.toBefore), so it
is still the crash report it is on Linux (csigcalls fpe-segv in
tools/check_brix_libc.sh). dlclose of the last
handle of a module a dlopen named takes the module's handlers out of the
table (its `__mlx_upcalls_leave`; a later dlopen puts them back, as its
constructors put them there once): no event goes to a module the
program let go of. The upcall's stack is 1 MiB (pages made when
touched): a crash report runs on it below the arenas the entries on the
way reserve (64 KiB each for mlxlibc's mlxUpcall, the module's
mlxUpcallJoined and std.crash's handler in copies built with
--stack-arena; a module built with a larger --stack-arena has no room
for an upcall: libvoyager.so maps its exports' arenas instead).

A plugin of Mlx built for brixOS without --stack-arena (libvoyager.so
and libmlxwebport.so are) maps each export's arena on entry and unmaps
it on return by the native memory_map and memory_unmap (256 MiB of
addresses whose pages come when touched), as a program's start maps its
arena by memory_map: an exported call makes no call of the Linux layer
(tests/threads/libc_plugin_arena_brixos.c, tools/check_brix_libc.sh).

An event can go to one thread (thread_event, call 100; event_send with
DETAILED gives a process's event a detail too): it waits in that
thread's own queue (eight) and the upcall runs for it on that thread,
on the thread's own stack below its red zone (the context there, the
record above it, entry(context, record)), nested in an upcall the
thread is in already; a word wait the thread is in ends interrupted, a
thread on another processor is interrupted at once (an IPI), and the
context says the call the upcall interrupted (its number at byte 184),
which the upcall can make anew (rip back by 2, rax that number). A
branch made in an upcall (a fork in a signal handler) leaves the child's
thread in its copy of it, so the child returns from the handler as the
parent does. The kernel has no masks. mlxlibc's signals are built on it
(sys_calls.brixos.mlx): a signal is an event of its kind with the
signal's number in the detail (Event.SIGNAL | number, as the Linux
layer's view sends and reads its signals: a SIGUSR2 from a program of
either reaches the other's SIGUSR2 handler, and a parent's wait says
the signal a child ended by), so the signals of one kind (SIGUSR1,
SIGUSR2, SIGALRM, ... are all Event.USER) stay apart and each has its
own handler; the kind is the Linux layer's (std.os.brix Event.ofSignal
and Event.signalOf, which mlxlibc and flux's kill use too: SIGILL,
SIGFPE, SIGBUS and SIGTRAP are faults, as the processor's own come,
SIGURG a notice); kill is event_send with the detail, tgkill, tkill,
pthread_kill and raise are thread_event; each thread's mask and the
signals it holds back are the library's (sigprocmask, sigsuspend,
sigpending and sigtimedwait per thread, a new pthread starts with its
creator's mask, a process's signal every thread blocks waits for one
that unblocks it), and so are sa_mask, SA_RESTART (a futex wait and
wait4's wait for a child made anew; a wait for handles, poll's, says
EINTR as on Linux), SA_NODEFER,
SA_RESETHAND and the handler's ucontext_t (Linux's layout, registers
from the upcall's context and back, fpregs at the context's own x87,
SSE and AVX state, which is laid out as Linux's fpstate). That is what
JavaScriptCore's collector needs to suspend a thread (WTF's
Thread::suspend: pthread_kill(SIGUSR1), the handler on the target's own
stack reads its registers and waits in sigsuspend inside itself until a
second pthread_kill): tests/threads/libc_signals_brixos.c in
tools/check_brix_libc.sh runs thousands of those cycles, and
tests/threads/libc_signal_calls_brixos.c checks what such a signal does
to a read, a futex wait and a wait for a child (blocked, ignored,
SA_RESTART), a fork in a handler and a child's end.
tests/threads/libc_vector_state_brixos.c has
six pthreads keep their YMM registers through spins, sleeps and
signals and checks fpregs in each handler (also on a processor without
XSAVE: FXSAVE's 512 bytes), as tests/threads/vector_state_brixos.mlx
does for a program in Mlx with thread_event's upcalls and the context
record (tools/check_brix_threads.sh); that test hands every other
record back spoiled as a program may (MXCSR's reserved bits, XSTATE_BV
with states XCR0 has not and bit 63, XCOMP_BV, the header's reserved
bytes), and upcall_return keeps only what XRSTOR and FXRSTOR take, so
the kernel does not fault on them.

std on brixOS: a program built with --target=x86_64-brixos reads and
writes its files by brixOS's own calls (std/bootstrap/fs.mlx and
time.mlx go through ./os/host.mlx, which is host.brixos.mlx there: a
platform's file, not `if comptime`, so the compiler's own sources stay
buildable by older compilers and mlx1): std keeps descriptor numbers,
remembers each one's handle and asks again when a close or dup2
made it stale; the clocks are clock_read; _start ends the program by
process_exit (the compiler's x86_64 backend). The native statuses reach
std's callers as the errno values they check, until std's own error
sets replace them. A streaming read of the session from a group behind
gets READ_BEHIND, as the Linux layer's read gets SIGTTIN. Built for
Linux, the same programs keep Linux's calls (the code is the same byte
for byte; tools/check_brix.sh runs the host's side with those builds).
Opening (node_open, its handle's slot the descriptor; flags it has no
word for go to the Linux layer) and reading directories (node_list's
entries as getdents64 records, "." and ".." first, a cookie per
descriptor) are native too; fork/exec still go through the Linux
layer.

## The compiler in brixOS

brixOS builds its own compiler. mlx4 built for brixOS
(`--target=x86_64-brixos`, mlx-out/bin/brix/mlx4) is in the boot
archive, as is tar (projects/tar: tar archives made, listed and
unpacked, plain or gzip, on std.tar and std.flate.gzip). The compiler's
sources come in as an archive: on the host

    mlx-out/bin/tar -czf mlx.tar.gz compiler/selfhost std/src std/bootstrap mlx-out/version.mlx

(the compiler needs std/src beside its working directory and the version
module), served by any HTTP server; in brixOS

    cd /volumes/disk0
    wget http://10.0.2.2:8000/mlx.tar.gz -O mlx.tar.gz
    tar -xzf mlx.tar.gz
    mlx4 -o hello hello.mlx && ./hello
    mlx4 -o mlx4-2 compiler/selfhost/main.mlx && ./mlx4-2 --version

mlx4's target without --target is the system it runs on (brixOS there),
so what it builds runs in brixOS. The compiler it builds is byte for
byte the one the host builds for brixOS. tools/check_brix_selfhost.sh
does this with QEMU (1 GiB, two processors, a 256 MiB brixfs disk; the
self-build takes a few minutes without KVM) and compares the archive's
members, a file's bytes, the program's output and the compilers' bytes.

`mlx build` runs in brixOS too: mlx4's build command compiles
mlx-out/build/runner.mlx (build.mlx on std.build) and runs it, and the
runner starts its jobs as processes (std.spawn's native path, by node
handles) and waits for them by their process handles; the memory
figures come from system_info (two compiles of the compositor's size
need 2 GiB: with less, one job runs at a time whatever -j says), and
without a home directory the result cache is off. build.mlx leaves WebKit's steps out
where projects/webkit/upstream is missing, so the part of the repository
the brix group needs (build.mlx, compiler/selfhost, the assembler's
asm.mlx and base.mlx, std, projects/brix and the programs in the image,
projects/webkit/*.mlx, tools/build-number) is enough:

    cd /volumes/disk0 && tar -xzf mlx.tar.gz && mlx4 build brix -j 2

builds the kernel, brix-image, the tools, the coreutils, the desktop's
programs and the boot image there (the fonts and the keymap from the system's own files, so
the image is the host's). tools/check_brix_build.sh does it (99 steps,
the compositor the largest unit) and compares the kernel and the boot
image with the host's build from the same archive: byte for byte the
same.

## The init and the boot screen

The first process is /system/programs/impulse (projects/init/brixos.mlx,
the same service files as MLX/Linux's impulse; without it in the
archive the kernel runs flux itself, as the checks' own images do).
The kernel gives it the serial console as its input, output, errors and
session, and starts it again when it ends. It reads
/system/settings/init/services/NAME.service (the image carries
projects/brix/settings/init/services: `serial-shell`, flux with
`stdio = /devices/console`; `desktop`, kepler with
`screen = yes`; and `console`, mlx-console for the screen instead,
`disabled = yes`), starts each service with process_spawn and roles of its
own (the terminal named by `stdio` as input, output, errors and session,
the service's group in front of it; else a stream the init reads and
appends to /temporary/logs/NAME.log, or says itself with
`log = console`), waits on everything at once (the processes' endings,
the output streams, the control FIFO, the next deadline: one wait, no
signals), starts ended services again after a growing pause, and ends
the system with system_power (call 50: every volume committed, then
halt, poweroff or reboot; QEMU exits with -no-reboot).

`impulsectl status | start NAME | stop NAME | restart NAME | reload |
poweroff | reboot | halt` asks over the FIFO /temporary/init/control
(one line: the asker's own FIFO, the request); the answer comes on the
asker's FIFO, the text Linux's impulse answers. Only the system may
write that FIFO.

The desktop ends the system through the login service. The top bar's
session menu (under the mark at its left) has Log Out, Restart and Shut
Down, each asking first; the greeter has Restart and Shut Down under its
card. A log out ends the session, and sentinel starts the greeter again.
For the other two the compositor (once the windows were asked to close)
or the greeter calls org.mlx.Login.Restart or PowerOff on the system bus;
sentinel asks the bus who calls (the kernel names the caller's program and
user to the bus: channel_peer) and does it only for the user who holds
the seat, the person logged in or, while nobody is, the greeter's. Then
it ends the seat's compositor and writes `reboot` or `poweroff` to the
init's FIFO. tools/check_brix_session.sh does all of it in QEMU with the
pointer: a refusal (root on the serial console does not hold the seat), a
log out and a second login, a restart into a second boot, a shut down
that ends QEMU, and the kernel's lines about ACPI on q35 and pc.

With a display and ignition in the programs (projects/desktop/splash/
brixos.mlx: the same picture as MLX/Linux's boot splash, drawn by this
one process into /devices/framebuffer), the init starts the splash first,
on two streams (its input: Plymouth's requests as the init sends them,
"U" a service starting, "u" the progress; its output: the answers), and
tells it to quit, keeping its picture, before a service with
`screen = yes` starts, at the earliest 3 s after the splash came up.
Before the first service starts the init asks the kernel for the
graphics card's engines (system_graphics, call 87; the section on the
card's engines above): where they wait for it, the splash has faded in
and says "Starting the graphics card" while the machine stands still for
the stages; on a machine without such a card (QEMU) the kernel answers
that there is none and nothing is waited for ("impulse: the graphics
card's engines: no card here whose engines the kernel brings up").
`impulsectl message TEXT` puts a line on the splash while it is up
(`impulsectl message` takes it away). A poweroff or reboot shows the
shutdown the same way: the splash in its shutdown or reboot mode, told
each service that stops, fading out before the machine goes.
tools/check_brix_init.sh boots it all: the oneshots, the splash on the
screen, the message, the console's prompt after it (pixel for pixel),
the control, the shutdown screen, the poweroff.

![The boot of brixos.iso: the splash, the login, the desktop](screenshots/boot.gif)

(screenshots/boot.mp4 is the same at 1280x800, recorded through QEMU's
monitor from the splash's first frame on; the password typed on the
keyboard.)

## The virtual console

brixOS is usable on a screen: `mlx-console` (projects/console/brixos.mlx,
mlx-out/bin/brix/mlx-console, in the boot image) is the Linux console's
program with brixOS's devices under it: the display's pixels come from
/devices/framebuffer (kernel/display.mlx: the Bochs VBE adapter QEMU
gives a Multiboot boot, set to 1024x768, or the framebuffer the EFI
loader found through GOP, in the boot info; a read gives width, height,
pitch and format, node_map the pixels, 32 bits each, blue first), the
keys from /devices/keyboard (kernel/keyboard.mlx: the scancodes, set 1,
of every keyboard as one, the PS/2 keyboard's by IRQ 1 and each USB
keyboard's turned into set 1 by kernel/usb.mlx, a key held on more than
one down once and up at its last release, Pause as E1 1D 45 E1 9D C5:
kernel/keysources.mlx; decoded by the console as a US layout with Shift,
Ctrl, Alt, Caps Lock, the arrows, F1 to F12), and flux runs on a
session pair (spec calls 48 and 49: a terminal of its own, kernel/
terminal.mlx's table; the console holds the control side, the shell the
session as its input, output, errors and session roles; `session_size`
is what TIOCGWINSZ answers). The emulation and the drawing are
std.terminal and std.ui.terminal, the text std.truetype from
/system/fonts/DejaVuSansMono.ttf (the image carries the host's DejaVu
Sans Mono as fonts/DejaVuSansMono.ttf; an archive name with a directory
goes under /system). The kernel itself draws nothing: its console stays
the serial line, where `mlx-console &` starts the screen's.

tools/check_brix_console.sh types on the keyboard through QEMU's
monitor (sendkey), dumps the screen (screendump) and compares it pixel
for pixel with what projects/brix/tools/screen draws on the host for the
same text with the same code and font.

## The desktop

The boot image's screen service is the desktop: `kepler`
(projects/desktop/compositor, the repository's Wayland compositor, built
for brixOS into mlx-out/bin/brix/kepler; settings/init/services/
desktop.service, `screen = yes`, so the init quits the splash for it)
with `vector` as its first client (Alt+Enter; flux on a session
pair in the window). Three things make it run on brixOS's own interface,
each a platform file the compiler picks for `--target=x86_64-brixos`:

- **std.wayland's transport** (std/src/wayland/transport/backend.brixos.mlx)
  carries the Wayland wire over channels: a connection is one end of a
  channel pair (a message a chunk of the byte stream with up to four
  handles, brixOS's SCM_RIGHTS), the compositor's socket is a listener
  node (spec call 51, listener_make: /temporary/wayland-mlx; a client's
  node_open makes a channel and the listener receives its far end as a
  message with one handle, which is `accept`), buffers are memory objects
  (memory_object, memory_map_object, mapped on both sides), and the
  event loops are tables of watched handles waited on with the one
  `wait`. The wire, the protocol code, the clients and the compositor are
  the same code as on Linux.
- **The compositor's backend** (projects/desktop/compositor/drm.brixos.mlx)
  is the brixOS display: the framebuffer (/devices/framebuffer, mapped
  with node_map; the scene composed on the CPU and copied in, with the
  damage), the keyboard (/devices/keyboard: every keyboard's scancodes,
  PS/2 and USB as one, as evdev key codes, Pause as KEY_PAUSE:
  compositor/scancodes.mlx; the modifiers followed from the keys, no
  keymap sent) and the mouse (/devices/mouse: the kernel's records of
  every pointing device, PS/2 and USB as one: the five buttons, the
  motion and the wheel, both ways, as wl_pointer events; a notch of the
  wheel is 15 pixels of wl_pointer.axis, as on Linux). No logind, no
  DRM, no Vulkan, no Xwayland there.
- **std.terminal.pty** opens the terminal's shell on a session pair
  (spec calls 48 and 49) and spawns it natively with roles; std.ui's
  host for brixOS is Linux's (the Wayland client code).
- **The compositor's children** (projects/desktop/compositor/
  children.brixos.mlx) start with process_spawn: the program's node
  (found in PATH), our input, output, errors and session as its roles,
  and for a helper one end of a channel pair as its own role (Role.OWN;
  the helper finds it there, projects/desktop/shared/channel.mlx, and
  reads and sends messages on it; on Linux the same code is a socket
  pair numbered in MLX_DOCK_FD and the like). The children are process
  handles, asked whether they ended at every turn of the loop.
- **The keymap**: brixOS has no XKB data, so the image carries
  /system/settings/keyboard/us.xkb, compiled on the host from its XKB
  data by projects/brix/tools/keymap (brix-keymap, a step of the image's
  build; the entry is left out on a host without the data, and the
  clients then type by their own US fallback), and the compositor hands
  it to its clients (XKB_DEFAULT_LAYOUT picks another file there).

The helpers are in the image and start with the compositor: the top bar
(horizon: the clock, the workspaces), the dock (orbit: the apps
button, the terminal, the trash) and the launcher (launch, shown
by Super or the dock's apps button; it offers the desktop entries of
/system/share/applications, XDG_DATA_DIRS in desktop.service: the
terminal's, projects/desktop/terminal/vector.desktop).

![The launcher over the desktop, with the top bar and the dock](screenshots/launcher.png)

![Two windows side by side (tiling): the terminal and the text editor](screenshots/windows.png)

(docs/PICTURES.md has a picture of every app of the image.)

`impulsectl start console` runs mlx-console beside it (console.service
is disabled by default: one program draws the screen; disable the
desktop and enable the console for the plain virtual console).
tools/check_brix_desktop.sh boots the image, sees the compositor take
the screen after the splash with the keymap and the helpers' layers,
opens the terminal with Alt+Enter (its window on the display, the blue
of its title bar counted), types a command through the compositor into
its shell (a file read back from the serial shell), turns the mouse's
wheel over the terminal (ten notches up show its history, ten down the
end again: the text on the display counted, and the compositor's `axis:
wheel` lines), moves the mouse
through QEMU's monitor (the cursor's white counted right of the window),
clicks the dock's apps button (the launcher comes up), starts the
settings app on its Network page (`control network`: what the kernel
says of net0 on QEMU's user network, then "no cable" once QEMU's monitor
pulls it) and powers off. Xwayland is not on brixOS.

The whole picture is the processor's work here, so a frame costs what it
changes: the terminal draws the cells that changed, the top bar's and
the dock's frames are compared with the ones before, and kepler composes
the rectangle a client names (`MLX_FRAMES_SAY=1` in the desktop's
environment says every frame and what was composed for it).
tools/check_brix_draw.sh sees a character typed be two cells drawn and
composed, a minute's turn the clock's digits, the pointer on the dock
less than the dock, and the screen that frames of parts left be, pixel
for pixel, the screen drawn whole after the window was made large and
small again.

The programs carry their product names (projects/desktop and the system
programs): the compositor is `kepler`, the terminal `vector`, the shell
`flux`, the dock `orbit`, the launcher `launch`, the top bar `horizon`,
the login `sentinel`, the greeter `aurora`, the screen lock `umbra`, the
bus `synapse`, init `impulse` and the boot screen `ignition` (the MLX
toolchain -- mlx4,
mlx-cc and the rest -- keeps its name, and so do the MLXIPC protocol and
the MLX_* environment).

The launcher and the dock read **app bundles**, like a macOS .app: a
directory NAME.app under /system/share/apps holding app.ini (the
[Desktop Entry] format) and its own icon.png, so one directory replaces a
.desktop file and a theme icon (projects/desktop/shared/apps.mlx,
projects/desktop/apps). The image ships Vector.app (the terminal), its
icon a dark window with a green prompt. (The boot archive's names were
widened to 72 bytes to hold the bundle paths.)

An app is one thing to the launcher, the dock and the top bar: all three
ask apps.mlx's `find` which entry a name stands for. An entry is found by
its **id**, the app id its program gives its windows (`Id=org.mlx.files`
in Polaris.app's app.ini; a desktop entry's file name), by its own file
name (`Polaris`) and by its StartupWMClass (`polaris`, the program). So
the top bar names a window by its entry's Name, the dock shows it with
the bundle's icon.png (the terminal too: Vector's icon as in the
launcher, no sign of the dock's own), and "Pin to Dock" (the dock's menu,
the launcher's, or the app dragged from the launcher onto the dock) writes
the id into the user's settings, /users/NAME/.config/mlx/dock, where the
next dock finds it. tools/check_brix_apps.sh starts Polaris, Control and
Vector from the launcher and looks at the bar's names, the dock's icons
and the pins (pinned by the dock's menu, there again after the desktop is
started again, unpinned; pinned and unpinned by the launcher's menu, the
latter from a pins file of before that names the app twice; pinned by
dragging), and at an app installed while the desktop runs (all three read
the apps again when an application directory changes, the user's own
/users/NAME/.local/share/apps before the system's);
tests/run_desktop_apps.sh asks the same of apps.mlx on the host.

Two more apps ship as bundles. **Pulsar.app** (projects/desktop/pulsar) is
the task manager, with two tabs chosen at the right of its header or with
Ctrl+Tab and Ctrl+Shift+Tab. Processes: four cards on the window's glass
(the processors' load and its last minute as a curve, the memory, the
processes, the time since the start) above a table of the processes,
sorted by any column, each with its load as a bar of the prism (what the
kernel took of it pale, and a column of its own where the window is wide
enough) and the memory of its own, which is what its end gives back; the
process chosen is told in the footer: what it maps of files, shares and
maps of devices, its threads, and of its load its own work, the kernel's
for it and the wait for the kernel while another processor had it. End
process sends TERMINATE, Force quit KILL. GPU: the graphics card as
/devices/gpu0 says it (std.gpucard.look, once a second with the
processes' sample, the figures the differences of two looks): its name
and memory beside the window's name, then four cards (the load, which is
the part of the time compute ring 0 had work in flight, with its last
minute as a curve and the temperature where the kernel knows it; the
card's own memory programs hold of what they may hold; the system's
memory held for the card; the submits a second, which are about the
desktop's frames a second while the compositor composes on the card)
above a table of the processes that hold a context, the busiest first:
each one's share of the card's time as a bar, the memory it holds of both
kinds, its submits a second, and "lost" where a context of its was lost.
Under the cards two lines say the last minute in figures, each with the
lowest, the mean and the highest of its up to sixty seconds: the load and
the submits a second ("Last 60 s, lowest / mean / highest: load 20 / 24 /
28 %, submits 70 / 70 / 70 a second"), then how long the card ran a
submit of the display's and how long one of the other programs' waited
(each second's mean per submit; the mean between them that of all the
minute's submits), and the longest run since the start (the kernel keeps
that one for the boot, not for the minute, and the line says so). One
photo of the tab taken after a scene has the whole scene in it.
Under the submits' card stands what the card did with them ("running 41
%, each waited 0.29 ms and ran 6.8 ms": the part of the time the card
ran submits, and the mean wait and run of those done since the last
look), after the processes a row for each context with its share, mean
wait, mean run and submits a second (the display's context is marked),
and the footer ends with the clocks the card runs at.
The footer says what serves the card: the stage of our own driver
(compute ring 0 for programs), that the ring hung and is left down until
the next boot, or why no ring takes programs' work (the record's why).
Nothing is shown that the kernel did not say: without a card the tab is
one line, and for a record without the work part it is the card's name,
its memory and the reason. The window itself (window.mlx, with the GPU
tab in gpu_tab.mlx and the shared look in look.mlx) knows no display and
no system: main.mlx gives it the host's events and a source of figures
(model.Source), and tests/541_pulsar_gpu_tab_runtime.mlx gives it a
made-up machine whose card's record the kernel's own encoder writes, and
reads the figures' words, the curve's columns and the bars' widths off
the canvas. The processes' figures are the kernel's own, natively:
process_list (call 57: a record a process, its pid, parent, user, state,
its program's name, its own memory apart from files', shared and a
device's, its processor time apart in user mode, in the kernel and
waiting for it, its threads) and
process_open (call 58: a handle to a process of the caller's user, or any
for user 0), to which event_send ends it. The scheduler counts each
process's processor time (its thread's) as it switches
(Scheduler.charge); the memory is counted where the space's entries are
written (Space.holds). On Linux the same app reads /proc (processes.mlx;
processes.brixos.mlx is the native path), and for the GPU tab amdgpu's
files under /sys/class/drm into the same model (gpu.mlx beside the native
gpu.brixos.mlx: the load from gpu_busy_percent, both memories, hwmon's
temperature and fan; what those files do not say, the submits and the
processes, is left out, not guessed).
**Comet.app** (projects/desktop/comet) is the text editor, on MLX
Observatory's editor model (projects/desktop/shared/editor.mlx, now
shared: initSized gives an app with several documents smaller buffers):
the open documents in the sidebar, the text in a card with its line
numbers, Mlx's tokens in the prism's colours, Find, Save and Save as in
the header, std.ui.chooser for Open. tools/check_brix.sh's native test
lists the processes and opens itself.
**Voyager.app** (projects/desktop/apps/Voyager.app, the web browser of
projects/voyager) ships as a bundle too, so the top bar names Voyager's
window (app id org.mlx.voyager) "Voyager" and the dock shows its icon,
and web pages have an app to open with (defaults.conf below). Where
WebKit's tree is, the build makes it whole in the boot image (build.mlx's
brixImages: brix.img and BOOTX64.EFI are brix-lean.img with it added):
/system/share/apps/Voyager.app holds the program (656 MiB, packed into
124 in the archive), the ten libraries it names in lib/ (found through
its run path $ORIGIN/lib) and mlx-unicode's cldr.dat in
share/mlx-unicode/ (found from lib/ as ../share). apps.mlx starts a
bundle's program from the bundle first, as NAME.app/PROGRAM, by that
path (bundleCommand): brixOS's loader takes $ORIGIN from the name a
program is started by. A program in neither the bundle nor a PATH
directory (/system/programs) is looked for on the mounted volumes, as
/volumes/VOLUME/PROGRAM/PROGRAM, the layout of a self-contained
program's disk (tools/brix_voyager_disk.sh's voyager/voyager, for the
lean image or one built without WebKit's tree). Voyager wants memory:
one at its start page took 1.4 GiB in QEMU when the kernel unpacked
the whole program (656 MiB) where it first started and the loader
copied its segments; now the kernel unpacks the chunks of it that are
touched and the program's pages are those ("Packed files" above), a
figure that is to be measured again (tools/brix_voyager_shots.sh gives
QEMU 6 GiB).

**Only apps that can be started are offered.** The lean image has
Voyager.app with its name and icon and no program; the launcher used to
list it, and choosing it did nothing. Where a command's program is
started from is asked in one place, apps.mlx's `programPlace` (a path;
a name in PATH; else on a volume), which the start itself uses (`direct`)
and the question before a start as well (`runnable`, and `startable` for
an app: the same function, `startFor`, gives `launch` its command). Each
entry carries the answer (`App.startable`, set by `look`): the launcher
lists the apps that have it, the dock's first pins and "Open With" take
only those, and a file's chosen app that cannot be started counts as
none (the user is asked). The entry itself stays, so a window is still
named by it and a pin is kept (drawn faint while its program is away).
The answer is asked again when the launcher is shown, when "Open With"
opens, and when an application directory or the set of volumes changes
(`signature` counts /volumes's names on brixOS; the launcher looks every
fifteen seconds while it is not shown, the dock every second, and the
dock asks every five seconds whether its apps' programs are there). A start
that finds no program all the same (it went after the last look) starts
nothing and says so: the launcher keeps open with "Late cannot be
started: its program late was not found" under its search field, the
dock writes "Late cannot be started" above the icon for four seconds,
Polaris puts it in its status bar, and the launcher and the dock write
a line to the log ("launch: cannot start Late (late): no program
late"). tools/check_brix_apps.sh has Voyager.app without its program
(left out) and an app whose program comes on a disk formatted while the
desktop runs, goes and comes back; tests/run_desktop_apps.sh asks the
same of apps.mlx on the host. Which places are searched is as before; a
program on a volume is still started because its name matches a listed
app, whoever put it there.

**Default apps.** brixOS has no xdg-open; a file opens with the app its
extension has (projects/desktop/shared/defaults.mlx). No list of kinds
knows every extension that lands on the system, so each one is decided
when it comes: the choices are lines ".EXT = APP_ID" ("." alone: files
without one) in ~/.config/mlx/defaults.conf, over the system's
/system/settings/defaults.conf (the image's: text, code and settings
files to Comet, web pages to Voyager). A file whose extension has none
opens Polaris's Open with popup (projects/desktop/files/open_with.mlx):
the apps whose bundle takes the file's type first (MimeType= in
app.ini), then every other app, each with its icon, and "Always use for
.EXT files", ticked, which writes the user's line. Open with ... in the
menu shows the same popup for any file. Control's Apps page lists the
extensions chosen, the user's and the system's; a click on one offers the
apps, and Forget takes the user's line away again.

## The login

Instead of the desktop as root, the boot image can start a login, all on
brixOS's own interface. Three native programs make it, each the same code
as on Linux (the platform the compiler picks for `--target=x86_64-brixos`
decides the few calls that differ):

- **synapse** (projects/desktop/ipc) is MLXIPC, the system message bus,
  on a listener node at /temporary/bus (ipcd.service). Its event loop is
  std.wayland's transport, the native `wait`, not epoll; so the policy
  can tell its clients apart, the kernel names each channel's holder
  (spec call 55, channel_peer: who holds the other end, and its program's
  leaf name), which std.appid reads on brixOS in place of /proc.
- **sentinel** (projects/desktop/login, login.service, `screen = yes`)
  takes the screen after the splash and owns org.mlx.Login and
  org.freedesktop.login1 on the bus. It starts the greeter compositor
  (`kepler --greeter aurora`) by branching (process_branch),
  taking an unprivileged identity (spec call 53, identity_set: a
  process's user and group, which its children inherit, down from 0 for
  good) in a runtime directory of its own (node_make, and spec call 54,
  node_own: a node's owner and group), then replacing itself with it
  (process_replace). Its wait is the native `wait` on the bus and the
  children's handles, no signalfd.
- **aurora** (projects/desktop/greeter) is the login screen, a
  Wayland client of the greeter compositor (its connection the handle in
  its own role, WAYLAND_SOCKET) and a bus client. A password checked
  against /system/settings (users, groups, shadow: the account `brix`,
  password `brix`) makes sentinel branch, take the person's identity and
  replace itself with their session (the desktop, from
  /system/share/wayland-sessions) in their home /users/NAME, made at the
  first login and given to them.
- **umbra** (projects/desktop/lock) is the session's lock: Super+L (the
  compositor's lock hotkey; `lock-command` in compositor.conf names
  another program) or the top bar's session menu starts it. It takes the
  session through ext-session-lock-v1, so only its card is on the
  screen, and asks sentinel org.mlx.Login.Unlock on the bus in MLXIPC's
  native format. The bus lets the program umbra use login.session and
  tells sentinel which user the caller is (channel_peer again: the
  kernel's word, not a name the caller gives); sentinel checks the
  password only for the person who holds the seat. A wrong password, no
  answer or no service leaves the session locked.

The accounts, the session entry and the services are in the image;
desktop.service is shipped disabled (the login has the screen; enable it
and disable the login for the desktop as root without a login).
tools/check_brix_login.sh boots the image, sees the bus listen and
sentinel start the greeter, the kernel name it aurora so the policy
allows login.session, the password accepted and the session start as
`brix` in /users/brix. tools/check_brix_lock.sh logs in the same way,
locks the session with Super+L, sees the lock card on the display, types
a wrong password while another user's program on the bus answers "yes"
in sentinel's place (still locked, the card says so) and the right one
(the desktop is back), has another user ask with the right password
(refused), has a locker die without unlocking (still locked; Super+L
starts umbra again) and finds neither password in a log.

## priv: one command as root

The desktop runs as the user `brix`. `priv` (projects/brix/priv) runs one
command as root for whoever the system's settings allow it to; no program
is set-uid, and it exists on brixOS alone:

    priv COMMAND [ARGUMENT ...]      as root
    priv -u USER COMMAND ...         as another account
    priv                             a shell as root (priv -s says the same;
                                     -u USER: as that account)
    priv -n COMMAND ...              never asks for a password: fails instead
    priv -k                          forgets the passwords given

The command has the caller's input, output, errors, terminal and working
directory and is part of the job the shell made of priv: Ctrl-C, Ctrl-Z,
`fg`, `bg` and a window's size reach it as any command, full screen
programs work, the window's end is its end too. priv ends as it ended,
with its exit status or by the event that ended it (1: not allowed, 126
and 127: not run, as a shell says them). Its environment is new: PATH of
the system, HOME, USER and SHELL of the account, and of the caller's only
TERM and the language (LANG, LANGUAGE, LC_...), when they are plain words.

Who may is in **/system/settings/privileges** (projects/brix/settings/
privileges in the image), a rule a line:

    user NAME | group NAME  [as ACCOUNT] [command /FULL/PATH] [no-password]

A rule permits; what none permits is refused. `as` narrows it to one
account, `command` to one program (whatever its arguments: a program that
starts others, a shell or an editor, is no limit). A damaged line permits
nothing and is noted in the kernel's log; nor does the file permit
anything when anybody but root may write it. The image permits the
members of the group `admin` (/system/settings/groups: brix), with their
password. A change holds from the next request on.

How it works: the service **privd** (service.mlx, priv.service; root)
listens on /system/services/priv, a directory that is root's alone, so
nobody else can listen there. priv is a program without any right of its
own. It sends what is to run with handles to its input, output, errors,
terminal, directory and group (wire.mlx). privd takes who asks from the
kernel (channel_peer: the user and group of the process at the other
end), never from the message, and has priv ask for the caller's own
password; priv sends it only after channel_peer has said that the far end
is user 0. It is checked against /system/settings/shadow by sentinel's own
code (projects/desktop/login/authentication.mlx) and wiped on both sides.
privd's child joins the caller's group, takes the account's identity and
gives way to the command (command.mlx). A wrong password costs its user
two seconds and nobody else any time, the third one ends the request;
eight requests a user and sixteen in all can be open at once.

A right password holds for five minutes for the same user at the same
terminal. The terminal is the kernel's number of the session handle that
came with the request (node_info; no two terminals of a boot have the
same), and it holds only for a session pair, a window of the terminal or
of mlx-console: the serial line is the machine's, whoever logs in on it,
so there the password is asked each time.

Every use and every refusal is a line in the kernel's log (system_note;
`cat /devices/klog`) and in /temporary/logs/priv.log: who, which program,
as whom, allowed or not; never the arguments, which may hold secrets. Of
one user's refusals eight a minute have a line each.

Not kept from the caller: the umask (022) and variables a window program
needs (WAYLAND_DISPLAY, XDG_RUNTIME_DIR), so priv starts no window
programs. The kernel knows one group for a process, so the command is in
its account's own group alone. What another process sends to priv (`kill`)
goes on to the command itself, not to what that has started.

tools/check_brix_priv.sh boots a small image and types at its serial
shell, as brix, as a user in no group and as one with a single command:
the right and the wrong password, the exit status, pipes, Ctrl-C, Ctrl-Z
and fg, the environment, a false service (told nothing), the log, and
that the password is nowhere on the line; projects/brix/tools/privtest
does there what needs terminals of its own (the five minutes, a changed
size, a window's end), and, as a user in no rule, what would end the
service or take its place, take out the rules or the logs' directory, or
read what is typed (each refused).

What it does not hold against: a program of the caller's own user, which
can draw the same question, read that user's keyboard and use the five
minutes on a terminal it has a handle to, as with sudo; and the system's
tables, which have no share for each user (32 channels, 7 session pairs):
who takes them all keeps priv, and everything else, from working.

## Next

1. The desktop's rest on brixOS: the terminal's font settings from
   /system, more app icons in the image.
2. Programs loaded through node_map (their text shared);
   files mapped shared and writable (the page cache telling a view's
   holds from a snapshot's); a framebuffer console
   (GOP's) for EFI boots; the kernel on the
   other processors (per-processor stacks, TSS and GDT, a lock, the local
   APIC's timer, IPIs); ext2 written too.
3. std.posix as the facade for what programs still ask the Linux layer
   (stat, fcntl, signals of their own), once the native ground holds.
4. The processors, open after their start: mlxlibc's sched_getaffinity
   (compiler/libc/sys_calls.brixos.mlx: sysconf, get_nprocs) still says
   one processor, where the kernel's Linux layer and system_info say
   them all; it waits for mlxlibc's threads (a C program that sizes a
   pool of threads by it has none to make yet). What the scheduler
   saves is asserted by no check (an idle processor's timer stopped, a
   slice's end without the kernel's lock, one wake-up for each runnable
   process: the checks see the results, the waits and the shares, not
   the savings; that needs counts of them in system_info). The way out
   of the kernel looks through the threads' briefs twice where a
   processor idles and the hint says nothing waits (kickIdle's pass and
   the hint's): one pass would do.
5. Events and the processes' making: a process branched off (or forked)
   while its maker has an event or a signal to take, and has not taken
   it yet, starts with nothing pending and is not in what the group was
   sent: Ctrl-C to a job that is still making its processes can leave
   one running (seen with `smp-spin 64 0` interrupted at once; Linux
   makes the fork again after the signal). flux's kill sends an abort
   or a fault's signal as the user event (its number is lost on the
   way: `kill -ABRT` does not make a program write its crash report;
   the Linux layer's kill and event_send's fault do).

## The plan from the start

1. A freestanding target in mlx4 and std.build: no libc, no system calls,
   the arena set up by the program, a linker script equivalent in
   mlx-ld (load address, sections), an ELF the loader can place.
2. Boot: an EFI application in Mlx (PE32+) that gets the memory map and
   the framebuffer (GOP), loads the kernel ELF and jumps to it; QEMU with
   OVMF as the test machine, a check script under tools/.
3. The kernel's first stage: serial and framebuffer console, GDT/IDT,
   exceptions with a crash report (as std.crash gives one), the physical
   page allocator from the EFI memory map, paging with a higher-half
   kernel.
4. Then: timer and scheduling, user space and system calls, the native
   handles and IPC of spec/04-stdlib/os/brix.xml, std.posix on top.

Each step ends with a check script under tools/, as everything in this
repository does.
