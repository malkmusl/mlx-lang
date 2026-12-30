# brixOS's kernel, tested as programs of the host

What the tests of brixOS hold that need no machine to boot: the kernel's
own modules, the disk formats it shares with brix-image, and the parts of
its tools, its init and its boot screen that can be asked a question and
answer it. The kernel itself is described in
[`projects/brix/README.md`](../../projects/brix/README.md); the native
interface it has to keep is normative in
[`spec/04-stdlib/os/brix.xml`](../../spec/04-stdlib/os/brix.xml). The
kernel's graphics driver has [a page of its own](gpu-driver-tests.md).

## How a kernel module runs on the host

Each test imports the source file it is about as it is (two exceptions are
below), is compiled for the host by the self-hosted compiler and runs as
an ordinary process.
[`tests/run_std_modules.sh`](../../tests/run_std_modules.sh) builds and
runs them and says for a failure which check of the test it was. Two are
run elsewhere: `tests/559_brix_chunks_runtime.mlx` by
[`tools/check_brix_unpack.sh`](../../tools/check_brix_unpack.sh) and
`tests/796_kernel_overflow_report_runtime.mlx` by
[`tools/check_overflow_report.sh`](../../tools/check_overflow_report.sh).

Three things make that possible:

- The rule is a function of its own. What a call decides (whether a
  length wraps, who may send a signal, how long to sleep) is apart from
  what it does with a process's page tables, so the test asks the
  decision with plain numbers. What needs page tables or a privileged
  instruction is not run here; the `tools/check_brix*.sh` checks run the
  whole system in QEMU.
- Memory is a buffer. The kernel sees a physical frame at the frame's
  address plus `Memory.KERNEL_VIRTUAL` (`projects/brix/layout.mlx`). A
  test gives a page of its own the "physical" address that is its real one
  less that constant, and the kernel's view of the frame is the page.
- A device is a table or a thread that plays the controller's side in the
  same memory, and the clock is one the test moves.

### The models

`tests/support/kernel_memory.mlx` is the machine most of the file and
handle tests use: the kernel's frame allocator over a buffer of 8,192
pages, and a file tree with a root directory in it. The kernel's
`files.mlx`, `names.mlx`, `pipe.mlx` and `channel.mlx` then make and free
what they do on the machine, and the test can count the frames in use to
show that nothing was lost. Some tests put one chunk of the tree's nodes
into an array of their own by the same subtraction instead.

`tests/support/device_memory.mlx` is the one for drivers and the process
table: frames in the same way, pages for a device's registers, and a
clock that runs slowly by itself and that the test or the device moves
ahead, so that a wait of 30 seconds ends without anybody waiting and a
busy host does not make a thread late. Three controllers stand on this
idea or beside it:

- `tests/support/nvme_card.mlx` plays an NVMe controller in a thread: its
  registers, two queue pairs with doorbells and phase bits, and a
  namespace of 256 blocks whose bytes say which block they are. A test can
  have it hold a command back, finish it later, complete one nobody gave,
  not stop for a reset, or offer another format or doorbell stride.
- `tests/support/xhci_card.mlx` plays an xHCI controller with high-speed
  mice on its ports: command, event and transfer rings, contexts, link
  TRBs. It can stand still at a command or leave a control transfer
  unanswered, and it looks up every page it touches for the driver:
  one that is nobody's any more is counted as a stray.
- `tests/support/i8042_card.mlx` is a PS/2 controller with a keyboard and
  a mouse as a table: the status and data ports, the controller's commands
  the kernel uses, the IntelliMouse knock, and the time from which each
  byte is there. The bring-up of the auxiliary port is tried against it in
  `tests/573_kernel_ps2_port_runtime.mlx`.

Two tests, 722 and 723 below, need the kernel's view of memory at an
address a program can map. The runner's `kernel_memory` function builds
them in a copy of the sources in which `KERNEL_VIRTUAL` is
0x100000000000 and the privileged operations of `cpu.mlx` do nothing.

## Handles and their rights

The native interface says that rights only shrink. These hold that no way
of copying, moving or opening a handle gives one back:

- `tests/621_kernel_duplicate_rights_runtime.mlx`: `handle_duplicate`
  gives a copy the rights asked for alone, the descriptor table refuses a
  write through a copy narrowed to reading, a copy of that copy stays
  narrowed, and rights 0 keep the original's.
- `tests/702_kernel_duplicate_transfer_rights_runtime.mlx`: the duplicate
  and transfer rights are asked for themselves, so a copy narrowed to read
  and wait can be neither copied again nor sent to another process.
  Mapping a display's pixels takes the read and the write right, a file's
  private view the read right.
- `tests/700_kernel_node_open_no_access_runtime.mlx`: `node_open` with
  neither the read nor the write flag gives a handle that names a node and
  reads nothing. If it failed, any user could read a private file through
  such a handle.

The desktop's compositor gives a program its rights by the kernel's word
on whether it is one of the system's own.
`tests/783_kernel_system_program_runtime.mlx` holds that this is decided
by the file a process was started from (in `/system/programs`, user 0's,
writable by nobody else, reached through no link) and not by its name,
and that a channel's end loses the answer when its holder becomes a
program that is not the system's and never gets it back.

## Channels, pipes and terminals

`tests/620_kernel_channel_send_twice_runtime.mlx` holds that
`channel_send` refuses a list naming one handle twice. The table moves a
descriptor out once, so the second entry would carry what its slot in the
message held before. `tests/701_kernel_channel_receive_directory_runtime.mlx`
sends a file from one table to another: it takes the directory it was
opened in along, and closing it lets that directory go once and no other.

`tests/740_kernel_listener_node_end_runtime.mlx` holds the life of a
listener's end of its channel: it goes with the node, at the last of its
names, whether by an unlink, a rename over it or a tree taken out, and a
snapshot has no listener in it. Otherwise a later open would come to a
channel that is somebody else's by then, or the end would never be free.

`tests/741_kernel_pipe_channel_tables_runtime.mlx` makes 1,000 pipes in
one process and still gets one in another. Users who have used up their
share are told `too_many` while the system's user gets one, everything
closed comes back, and a chain of 1,500 channels, each in a message of the
one before, is let go from its first end.

`tests/636_kernel_pipe_atomic_write_runtime.mlx` holds that a write of at
most `PIPE_BUF` (4,096) bytes goes into a pipe whole or not at all, while
a longer one takes what fits; a record cut in two would let another
writer's land in the gap.

Two tests are about a terminal's waits.
`tests/639_kernel_terminal_nonblocking_read_runtime.mlx`: a read through
an `O_NONBLOCK` descriptor with nothing typed answers `would_block`, and
one without the flag waits.
`tests/640_kernel_poll_terminal_wake_runtime.mlx`: input typed into a
session's terminal, and output written to it, move the count that `poll`'s
wait looks at, so a program in a desktop terminal does not sleep through
its user's typing.

## The Linux layer

`projects/brix/kernel/linux` answers Linux's system calls for foreign
programs. Each of these holds one call to what Linux does, mostly for the
arguments at which a simpler rule went wrong.

Who may do what to whom:

- `tests/630_kernel_linux_unlink_permission_runtime.mlx`: `unlink`,
  `rmdir` and `link` change a directory only for a caller who may write
  it (`EACCES`), and a read-only one for nobody (`EROFS`).
- `tests/631_kernel_linux_kill_permission_runtime.mlx`: `kill` reaches
  processes of the sender's own user, the system's user any; `kill(-1)`
  leaves out the sender and the first process.
- `tests/780_kernel_linux_group_permission_runtime.mlx`: `setpgid` moves
  the caller and its children only, into a group of its own user, and
  `TIOCSPGRP` puts no group of others' in front of a terminal. Without
  that a user could type a signal at the system's services.
- `tests/643_kernel_linux_utimensat_runtime.mlx`: times of the caller's
  choosing are told from "now" (which needs only write permission), and a
  `tv_nsec` that is neither a time nor a mark is `EINVAL`.

Time and signals:

- `tests/634_kernel_linux_timespec_runtime.mlx`: a `timespec` too large
  for 63 bits of nanoseconds waits for ever instead of wrapping to no wait
  (`sleep infinity`); a negative or malformed one is `EINVAL`.
- `tests/635_kernel_linux_clock_nanosleep_runtime.mlx`: `TIMER_ABSTIME`
  is a time on the clock named, a time already passed does not wait, and
  other clocks and flags are refused.
- `tests/633_kernel_linux_signal_restart_runtime.mlx`: `poll`, `ppoll`,
  the sleeps, `rt_sigtimedwait`, `pause` and `rt_sigsuspend` end with
  `EINTR` after a handler even under `SA_RESTART`, while `read` is made
  anew. A sleep restarted from its full length might never end.
- `tests/637_kernel_linux_sigpipe_runtime.mlx`: a write whose reader is
  gone raises `SIGPIPE` besides answering `EPIPE`, except a `sendto` with
  `MSG_NOSIGNAL`; so `producer | head -1` ends.

Descriptors, limits and lengths:

- `tests/638_kernel_linux_dup3_cloexec_runtime.mlx`: `dup3` with
  `O_CLOEXEC` marks the copy closed on exec, and `dup2` onto the same slot
  clears the mark.
- `tests/641_kernel_linux_rlimit_runtime.mlx`: `RLIMIT_NOFILE` is the
  4,095 descriptors a process can hold, not infinity, which a daemon
  closing every descriptor would count up to.
- `tests/632_kernel_linux_recvfrom_address_runtime.mlx`: the sixth
  argument of `sendto` and `recvfrom` reaches the socket calls, and an
  address length shorter than a `sockaddr_in` is refused before memory is
  read.
- `tests/642_kernel_linux_madvise_range_runtime.mlx`: `mprotect` and
  `madvise` refuse a start that is not on a page (`EINVAL`) and a range
  that leaves the user's half or wraps (`ENOMEM`).
- `tests/651_kernel_linux_getrandom_length_runtime.mlx`: `getrandom` gives
  at most 65,536 bytes a call and the native `random_fill` 4096, which
  bounds the time one call holds the kernel.

## The file tree

`projects/brix/kernel/vfs.mlx` is the tree, `names.mlx` what changes its
names, `files.mlx` the descriptors on it.

Whose names and trees they are:

- `tests/736_kernel_sticky_directory_runtime.mlx`: in a directory with the
  sticky bit (`/temporary`) a name is taken out, renamed or replaced only
  by its node's owner, the directory's owner or the system's user. It also
  goes through the screen's picture being handed from one user to the next
  in a directory without the bit.
- `tests/737_kernel_snapshot_permission_runtime.mlx`: a snapshot is made
  and taken out by the tree's owner or the system's user alone, and the
  files in it belong to the originals' owners.
- `tests/781_kernel_tree_owner_runtime.mlx`: the same from the attacker's
  side. A user cannot take out a tree with anybody else's directories in
  it, a planted link copied by a snapshot does not become the system's,
  another user's node gets a second name only from who may read and write
  it, and a second name taken out does not close a service's listener.

Names and sizes:

- `tests/739_kernel_rename_replace_runtime.mlx`: a rename onto a name that
  is there replaces it at once or leaves both as they were, also across
  volumes (`cross_volume`) and with no memory left. The usual way to save
  a document would lose it otherwise.
- `tests/652_kernel_vfs_attach_name_length_runtime.mlx`: a name read from
  a disk is attached only when it fits a directory entry's 59 bytes; a
  longer one, or none, writes nothing.
- `tests/738_kernel_file_size_bound_runtime.mlx`: no write, truncate or
  copy makes a file larger than the tree can hold, so no commit has to
  walk pages without end.
- `tests/742_kernel_disk_file_too_large_runtime.mlx`: a file on a disk
  that says it is larger than that is `too_large` to open, can still be
  named, and is never walked past the limit.

`tests/735_kernel_shared_file_position_runtime.mlx` holds that the
descriptors copied from one open (by `dup`, a fork, a launch or a message)
read and write on from one place, while two opens of a file have a place
each. Without it `{ /bin/echo hello; echo X; } > log` writes over itself.

## Volumes and disks

brixfs keeps a bit for each block, set while the block is in use
(`projects/brix/blockmap.mlx`).
`tests/457_block_map_runtime.mlx` holds the map against a loop over single
bits: runs marked and let go, the first free block from every place, the
counts, and two maps compared and joined.
`tests/458_commit_frees_replaced_runtime.mlx` holds the rule by which the
store finds its free blocks, on a model of a volume with snapshots that
uses the same map: after every commit the map is exactly what a walk over
all roots marks. A block marked free that a root still reaches would be
written over.

A disk's own words are not believed further than the disk goes:

- `tests/654_kernel_ext2_file_size_bound_runtime.mlx`: an ext2 inode's
  size is taken only as far as its direct and indirect block pointers
  reach.
- `tests/658_kernel_gpt_partition_bound_runtime.mlx`: a GPT partition is
  taken only when its last sector lies on the disk, also for sector
  numbers whose byte offset would wrap to 0.

## The boot archive and the programs in it

The boot image carries its files in an archive whose larger files are
packed in chunks of 256 KiB (`projects/brix/chunks.mlx`), so that the
kernel unpacks only the chunks that are read or run.

- `tests/559_brix_chunks_runtime.mlx`: the format. Files of every length
  around the boundaries come back chunk by chunk in any order, the same
  input packs into the same bytes, a damaged chunk fails alone, and a
  table of places that lies is not taken for one.
- `tests/660_kernel_archive_bounds_runtime.mlx`: the kernel's reading of
  the archive's records. A count or a record that reaches past the archive
  gives no files or a file of no bytes, not memory beyond it.
- `tests/720_brix_archive_chunks_runtime.mlx`: the two together, the
  chunks read through the archive's records; which files lie apart from
  everything else, since only their packed pages may be given back as free
  memory; and the largest file, below 4 GiB.
- `tests/722_kernel_archive_store_runtime.mlx`: the kernel's store of
  unpacked chunks with four threads as processors. Every byte is right,
  every chunk is unpacked once, damage and memory running out are
  answered as such, and no frame is lost or free twice.
- `tests/723_kernel_vfs_packed_files_runtime.mlx`: the file tree over an
  archive with a damaged file. Reads, copies, writes and cuts at the
  damage are `io_error` and change nothing, what lies before it is had,
  and a write makes pages of the file's own.
- `tests/925_kernel_space_counts_runtime.mlx`: what a process's memory is
  said to be (its own pages apart from files', objects' and a device's)
  is counted where a page table's entry is written. After each of 40,000
  random steps of five processes (mapping, unmapping, branching, copying
  a shared page, memory running out, a second processor that answers its
  flushes late) the counts are what a walk over every table finds, each
  file mapping holds its file once, and at the end no frame is lost.
  Before that, what a file mapping is (node_map, node_map_at): no page
  and no chunk at the call, each page the file's at the first touch,
  zeros where the file was cut, a file without a name living on in its
  mapping, one put at an address over what is there.
- `tests/930_kernel_fixed_places_runtime.mlx`: a mapping put at an address
  where the process has pages of no mapping (its program's segments, its
  break, the stack it started with). It shows what was mapped and not the
  page before it, whose frame is free again once every processor dropped
  its translations; `exists` where it must not replace anything; no file
  over the break or that stack; and no break raised into a mapping or the
  loader. And where the kernel places a mapping just where the program
  unmapped one of its own, the change is over before the call returns:
  every other processor dropped its translations, and the unmapped frames
  went back.
- `tests/931_kernel_memory_threads_runtime.mlx`: the memory calls and page
  faults from eight processors at once, through the kernel's trap path.
  Threads of the host stand for the processors, each with a cache of
  translations that forgets only what the kernel tells it to (an INVLPG, a
  CR3 write as the manuals have it), without tags for 24 rounds, as a
  processor runs that has none, and with them for 12. Programs of
  up to four threads map memory, files that change meanwhile, packed files
  and memory objects, unmap, move the break, branch, make threads, end and
  stop each other, every third round with memory running out.
  Every page touched says what its thread left there or what its file has;
  a branch sees nothing its siblings wrote since it was made; no processor
  has a translation of a freed frame. Every few turns the counts are held
  against the tables, each frame's holders against the entries that name
  it, each file's uses against its mappings and handles; after a round no
  frame, change or claim is left. The kernel broken on purpose (a branch,
  a copy or an unmap that does not wait for the other processors, a file's
  hold or a count forgotten) fails it within a few rounds.
- `tests/935_kernel_tagged_translations_runtime.mlx`: the translations
  that processors keep under a tag of spaces they left, against changes
  of those spaces. Four host threads run the kernel's own functions as
  processors; what a processor's hardware does is a model that is as
  unkind as a real one may be: it keeps every translation it is not made
  to drop, reads ahead at any time, and acts on INVLPG and on a CR3 write
  as the instructions are described. Processes of one and of four threads
  begin, branch, end, map, unmap and break pages, and move from processor
  to processor, their spaces loaded and left with the kernel's lock and
  without it, 200,000 turns each: with the tags on, never on, switched
  on and off in the middle beside a processor that has none, and with two
  processes that do nothing but change five pages. No access goes through
  a frame that was given back or is another process's, none finds what
  was there before a change that was over, no processor uses the tables
  of a space that is gone. Fifty short rounds more change the setting at
  the moments when another processor stands in the middle of a load or a
  change. Before all that, in order: what a load keeps, what it drops,
  and the check that finds a mark that is missing; and one processor's
  load, change or end of a process stopped at each of the processor's
  operations it makes, with another processor's whole action put there
  (243 cases; one is a processor that comes to a space it never had, with
  the tags on, in the middle of its change). An order of two plain accesses of memory with none of
  those operations between them only the four threads can show, by
  chance.
- `tests/936_kernel_flush_ranges_runtime.mlx`: what a change has other
  processors drop, and how they are told. The pages one by one up to 32,
  everything of the space above that or when more changes came than are
  written down, nothing for a space the processor has not loaded; one
  command to all the others where more than half are asked and every
  processor of the machine is known to run this kernel, whether one idles
  or not, else one to each, in both modes of the local APIC (x2APIC's command register behind the
  two fences it needs); on four threads, a processor that another one has
  stand still while a display's mode is set: it answers what was asked of
  it, does nothing else, goes on when it is let go, and stops at the
  system's end, whether it runs a program, waits for the kernel or waits
  for a change of its own; and the setting
  `/system/settings/translation-tags` over several starts: `on` left in
  it is never followed by a start, which empties the file.
- `tests/937_kernel_frame_stocks_runtime.mlx`: the frames by themselves
  (`memory.mlx`'s `Frames` and `Stock`; docs/internals/threads/FAULTS.md,
  step F1). Every frame handed out once, from the lowest up and zeroed;
  all of them given back are free, each found once by a walk, and no
  stock is above its bounds; the last one back is the next one out; a
  frame held twice; a page that was never handed out; frames in another
  processor's stock found when the list and the processor's own stock
  are empty, memory out after the last of them; a hand's frames cleared,
  those that come back kept as cleared and handed out zeroed without
  being cleared again; memory not said to be out while another processor
  (a second thread) has frames in its hand; 40,000 steps by chance on
  four stocks with the free memory counted beside; and frames in one
  piece out of what came back, off the list and nothing else off it.
- `tests/938_kernel_space_claims_runtime.mlx`: the claim of a space and
  the processors' marks (`memory.mlx`'s `claim`, `markFor`, `unmark`;
  FAULTS.md, step F2), threads as processors. A mark is turned away from
  a space the kernel's holder claimed, and from every space once it
  claimed two, and taken again when the kernel was let go; the audit's
  look at a mark (`markWrong`); a writer of a space that forgot its claim
  is counted by the tests' kernel (`claimsChecked`; 931 runs with it on
  and ends with none); a claim waits for a mark that was set before it;
  three processors mark two spaces 30,000 times each while a fourth
  claims one, the other or both, and never are both inside; a holder that
  waits for a mark that stays stops at the system's end.
- `tests/939_kernel_quiet_faults_runtime.mlx`: the steps of a page fault
  made without the kernel's one lock (`memory.mlx`'s `Space.makeUnlocked`
  with a processor's hand and its mark, which `faults.mlx` puts together;
  FAULTS.md, step F3), threads as processors. A first touch in a new part
  of the addresses makes three tables and sixteen zeroed pages out of a
  hand of nineteen frames; a run ends at the end of what holds the
  address, at a page that is there and at the end of the page's table; a
  page that is there is said so when it allows the access and left to the
  kernel when not; an entry held for a change is never written; a hand
  too small for the tables loses no frame; four processors make faults on
  the same pages by chance while a fifth claims the space and drops them,
  3,000 rounds (a page is made by exactly one, the others' frames go
  back, nobody writes under the claim); memory that is out; and at the
  end as many frames are free as before. The whole way from the trap is
  931's, which ends with faults of both kinds; the programs' view is
  threadtest's case `touch` (tools/check_brix_threads.sh).
- `tests/926_kernel_chunk_waits_runtime.mlx`: a fault on a chunk that
  another processor unpacks, through the kernel's own trap path and
  scheduler with the processor's operations played by the test. The
  thread sleeps at its instruction until the chunk is published, damaged
  or not, or a job is free; three processors that read one file together
  come to the kernel a few times a chunk; no wake is lost where a halted
  processor hears interrupts alone; and a processor that unpacks answers
  the flushes asked of it again and again within the chunk.
- `tests/support/kernel_machine.mlx` is a whole machine for such tests:
  eight processors that are threads of the host's, each with a trap frame
  and a local APIC's pending interrupts, and programs whose threads make
  real system calls through `brix_trap`, block, are woken, take events
  and end. In turns, one processor acts at a time and chance (from a
  seed) says whose turn it is, so that a run is the same each time and a
  failure names its step; at once, they all run. What it holds the kernel
  to are the rules of a wait, asked of the objects themselves and not of
  the kernel's own lists: a wait that is over is ready, a thread that
  became ready had a reason, one that does not wait is in no list,
  nothing noted is left when the kernel is let go, no processor sleeps
  while a thread could run on it, and at the end of a round nothing is
  left of the programs. `tests/930_kernel_wait_lists_runtime.mlx` runs it
  in turns, `tests/931_kernel_wait_lists_processors_runtime.mlx` at once,
  and `tests/930_kernel_wait_list_cases_runtime.mlx` is the single cases
  on one processor of it: which thread a write, a message, a datagram, a
  child's end, a signal, an alert, a resume, a continue, a change of a
  child's group and of how a program takes its events make ready, that it
  is that one alone, and that the scheduler's passes visit nobody
  who waits; and that a signal's handler leaves the registers of a
  thread that is in no call as they were, and has its own sleeps.
- `tests/932_kernel_word_calls_runtime.mlx` brings programs of its own to
  that machine, whose threads use words of memory as the C library and
  std do: two locks, one lock that is handed over, words that count up,
  waiters moved from one to another and to a lock, deadlines, alerts,
  while the first process sends events, stops, continues and kills. The
  page with the words is the same memory for the program and for the
  kernel, which reaches a word by its frame, and each processor has a
  timer that fires when the kernel set it to. The test holds the calls to
  what a program may rely on: a lock is one thread's, a word handed over
  names the thread whose wait answered 0, a waiter does not sleep on past
  the wake that followed a change, its deadline or its alert, none is
  timed out early, and at a program's end its wakes have said as many
  threads as waits were ended by a wake. Its processors remember
  translations here, and the tables they went through, without tags for
  60 rounds, as a processor runs that has none, and with them for 30; they read
  ahead at every load of a space and forget by the kernel's INVLPG and CR3
  writes alone. The programs read and write a field of pages, at the same
  addresses in each, of which a part is mapped anew now and then. It is
  wrong (the number is the exit code) when a word of before a finished
  change is read (70), a frame, a table or a root that is nobody's any more
  is used (71), a translation of another space is under a tag (72), CR3
  gets what the processor would refuse (73), or a change that must go is
  refused (74); and a run in which a missed mark ended the tags, or in
  which nothing was kept, dropped or asked, is no proof (69). The machine
  itself says when a
  thread is on two processors, when one runs that is stopped, suspended
  or over, when a processor idles beside a ready thread or a deadline no
  timer is set for, and when the processors wait for each other. Which
  of the kernel's rules it was seen to fail without, and which it does
  not see the want of, is in SMART-THREADS.md, step 27.
- `tests/933_kernel_late_deadline_runtime.mlx` is one order of events on
  that machine that chance does not find: a wait with a later deadline is
  begun on a second processor, and the wait with the soonest one is ended,
  while the first processor is between that wait's begin and its last
  step. The idle processor has to be told of the later deadline all the
  same.
- `tests/937_kernel_look_before_halt_runtime.mlx`, on the same machine in
  a fixed order: the look at the ready queue before a processor idles
  (looks.mlx, Scheduler.looksFor). The second processor acts where the
  first one reads the clock in its look, or halts: a thread woken there
  is taken by the processor that looks and no idle one is sent an
  interrupt; a second one has the idle processor told by its wake; one
  left queued is told by the processor that looked, after it said it
  comes no more; a look in vain lasts what the way to the halt cost, and
  that way is measured; without hope a processor looks once in 64 sleeps;
  a look ends at the soonest deadline. It fails with each of these taken
  out of looksFor: the word that it comes, the word that it comes no more
  before the count is read, the count's wake, the deadline.
- `tests/938_kernel_look_meanwhile_runtime.mlx`, the same machine and
  order: what else happens while a processor looks. A deadline set
  meanwhile that is sooner than the look's end, with no idle processor
  whose timer could be set for it, ends the look where it is (the look
  read the soonest deadline once, as it began, and went on for its whole
  time past the new one before this test: smp.cover counts what it finds
  uncovered, and the look reads the heap again where the count changed).
  A flush asked of the processor is answered at its next look. A thread
  held to the processor that looks is taken by it, and no idle one is
  sent an interrupt; one held to the idle processor alone has that one
  sent the interrupt, and the processor that looks passes it over and
  takes its own. A suspended thread resumed by a call with the kernel is
  left to the processor that looks by that call's way out. Where one
  processor runs none looks. The words of idlers.mlx for a processor
  beyond the 32nd.
- `tests/934_kernel_crash_without_lock_runtime.mlx`: a fault of the
  kernel's own on a processor that has not the kernel's lock, while others
  run programs, wait for the lock, have it or fault too. One report is
  written, and every other processor stops.
- `tests/934_kernel_idle_interrupt_runtime.mlx`: an interrupt taken in the
  idle halt at the moment a thread is made ready for that processor. What
  the interrupt changed is looked at before the thread goes on. And a
  flush's interrupt in that halt while another processor has the kernel:
  answered, and the processor halts again without asking for the lock, also
  while a thread waits for the terminal and a call was made since.
- `tests/934_kernel_deadline_next_wait_runtime.mlx`: the thread table
  alone, by two host threads, until the deadline pass and a wake have met
  at one wait 200,000 times: the pass never ends the wait after it.
- `tests/934_kernel_stop_and_create_runtime.mlx`: a thread's call that
  waited for the kernel while its process was stopped. A thread it makes
  is stopped too, and where it ends the thread that took the stop, the one
  left goes on once.
- `tests/934_kernel_held_child_runtime.mlx`: the child of a branch whose
  parent has a thread on another processor, held until that one dropped its
  translations. The moment it did, somebody is told of the child: an idle
  processor, one of those the child may run on, or the slices' ends.

A program's ELF headers are the file's word too.
`tests/659_kernel_elf_segment_bounds_runtime.mlx` holds that a segment or
a header table outside the file, or one whose sums wrap, is refused.
`tests/721_kernel_elf_whole_pages_runtime.mlx` holds which whole pages of
a segment stay in the packed file until they are touched and which bytes
the start copies; the loader and the code that asks for chunks must say
the same, or a program runs into bytes nobody fetched.

## Memory and addresses from programs

- `tests/451_kernel_bytes_runtime.mlx`: the kernel's `Bytes.fill` and
  `Bytes.copy` give what a loop over bytes gives, at the lengths where
  their inner loops hand over and at sixteen alignments, and touch
  nothing beside.
- `tests/622_kernel_user_addresses_runtime.mlx`: an address the processor
  is given from a program (a thread pointer, an entry, the place a handler
  returns to) lies in the user's half or is refused or made 0. One that is
  not canonical would fault in the kernel itself and stop it.
- `tests/623_kernel_unmap_length_runtime.mlx`: `memory_unmap` refuses a
  length that reaches past the user's end or wraps, instead of leaving two
  regions over the same pages.
- `tests/624_kernel_memory_object_size_runtime.mlx`: `memory_object`
  answers `too_large` for every size above 64 MiB, those whose rounding to
  pages wraps to 0 among them.
- `tests/650_kernel_branch_pinned_page_runtime.mlx`: a writable page the
  graphics card holds too is copied for the child when a process branches,
  and the parent keeps the frame the card writes to. Shared copy-on-write
  like the others, it would end up as the child's.

## Processes and processors

`tests/528_smp_processors_runtime.mlx` reads ACPI tables as a firmware
writes them: up to 256 processors and more, local APIC and x2APIC entries
that name the same one, processors that are off, entries cut short. It
also holds the sets of processors, and how the kernel's arena and memory
are divided among those found.

`tests/762_kernel_process_places_runtime.mlx` holds how many places the
process and thread tables get by processors and memory, and that a walk
over the processes ends at the highest place in use, through processes
made and gone in any order.

`tests/757_kernel_restart_survivors_runtime.mlx` holds what happens when
the first process starts again: every process goes but one with a thread
still on another processor, even if it was stopped or replaced in the
meantime. That processor has its page tables loaded until it leaves.

`tests/934_kernel_processor_time_runtime.mlx` holds what a processor counts
of the time it ran programs, which `sysinfo`'s processor times and Pulsar's
load are made of. The turn of a thread whose process ends in it counts as
every other, also where the process is nobody's child any more and its
records are given back before the processor leaves the thread.

Two programs of `tests/support` ask a running brixOS about its processes.
`tests/support/brix_processes.mlx` prints each one with its parent, its user
and its name; `tools/check_brix_session.sh` puts it into its image, since
brixOS has no `ps`, and reads who runs as whom and whose child it is.
`tests/support/uncollected.mlx` prints those that ended and whose end their
parent has not taken; `tools/check_brix_ipc.sh` holds with it that `synapse`
takes the end of every service it started.

## Devices

The two drivers of storage and USB run against the controllers above, for
what they do when the controller does not do as it should.
`tests/755_kernel_nvme_runtime.mlx`: a command past its deadline fails and
its late completion is never taken for another's; the controller is reset,
and after two in a row the disk is taken offline; formats the driver does
not know are refused, and a shutdown goes in its order.
`tests/756_kernel_xhci_runtime.mlx`: a wait for a command ends at its
deadline however much a mouse moves meanwhile, and the pages of a slot go
back only when the controller has let go of it, so that a command it does
late reaches no page that has become somebody else's.

- `tests/758_kernel_igb_ring_runtime.mlx`: the network card's transmit
  ring always keeps one descriptor unused, since a tail that meets the
  head means an empty ring to the device.
- `tests/759_kernel_msi_control_runtime.mlx`: a device's message-signalled
  interrupt is switched on with one message whatever number it was left
  with; more would change the vector it sends.
- `tests/653_kernel_usb_mouse_descriptor_bounds_runtime.mlx`: a USB
  mouse's report descriptor cannot name a place that wraps; ordinary ones
  and ones with much padding are read, and a report too short for its
  fields is passed over.
- `tests/538_kernel_key_sources_runtime.mlx`: the keys of all keyboards in
  one stream. A key held on two of them goes down once and up at the last
  release, one keyboard's prefix does not change another's code, and a
  keyboard that is unplugged lets go of what it alone held.
- `tests/907_kernel_hda_radeon_runtime.mlx`: what the HD Audio driver does
  for a Radeon's codec and controller, held against Linux 6.6 on the
  controller of `tests/support/hda_card.mlx`: the verbs of a start and an
  end on a digital pin in Linux's order, before the codec's revision 3 and
  from it on; no output, said once, when a verb gets no answer; and per
  controller id whether it snoops, how far it reaches in memory and how
  many streams it has. It was written from Linux's files. That a real card
  does the same, and that a flush reaches memory, it cannot show.

## The network

The DHCP client takes its clock and its wire as functions. The TCP code is
called with segments made by hand, and what it sends is read where the
stack builds it. The rest is asked with plain values.

- `tests/455_dhcp_lease_runtime.mlx`: the DHCP client through a lease's
  life: discovery and its pauses, renewal at T1 and T2, the end of the
  lease, a refusal, a lease for ever, a clock that jumps, malformed
  answers and those of another exchange, and a link that comes back with
  an address still held.
- `tests/464_net_reach_runtime.mlx`: what follows from the configuration
  alone: which four bytes are a netmask, which addresses are a broadcast
  or a group's, and what stands in a packet's way (no device, link,
  address or gateway).
- `tests/465_tcp_half_open_runtime.mlx`: the table of connections asked
  for and not yet made. A record sends its answer again after one and
  three seconds and ends after seven; with all 64 taken the one that
  waited longest gives way and the newcomer gets its record, so a hundred
  peers that never answer do not shut out one that does.
- `tests/655_kernel_tcp_initial_sequence_runtime.mlx`: a connection's
  first sequence number is the clock and a keyed number of its addresses
  and ports (RFC 6528), so one does not tell the next.
- `tests/656_kernel_tcp_window_update_runtime.mlx`: only a segment that
  belongs to the connection, and none older than the last, tells the
  peer's window. A forged or reordered window of 0 would stop the sender.
- `tests/657_kernel_tcp_zero_window_probe_runtime.mlx`: a peer whose
  window is shut is probed until it opens, and the bytes that wait go
  then; a lost window update does not stall the connection for good.

## Clock, random numbers and overflow

`tests/943_kernel_clock_told_runtime.mlx` holds that the clock a program
is told never goes back, although the processors' counters may differ:
four threads ask while the counter goes to and fro.

`tests/950_kernel_clock_rate_runtime.mlx` holds that the counter's rate is
measured right at boot on a processor that is taken away while the timer
runs (a virtual machine on a busy host): a disturbed shot is refused and
another one fired. Before, such a boot took 2100 MHz for up to 30934 and
its clock went that much too slowly.

`tests/488_kernel_random_runtime.mlx` holds the random number generator:
its block function against RFC 8439's vector and `std.crypto`, that it
calls itself fit for secrets only when keyed from words a working source
gives, and that its key is made anew at every request and is in no answer.

64-bit arithmetic is checked by the compiler: an overflow stops a kernel
built with `--wide-overflow=trap`, and is said in the log of one built with
`--wide-overflow=report`, which then goes on with the wrapped result.
`tests/794_kernel_outside_words_overflow_runtime.mlx` gives the kernel
words of 2^63 and 2^64 - 1 where they come from outside (a program's stack
pointer, a timer's period, a superblock, a disk's size, a device's
memory): each is refused or bounded before a sum can overflow.
`tests/796_kernel_overflow_report_runtime.mlx` holds that report: one line
in the log for each place, said once, one line together for all past the
64th, and nothing on the serial line or the screen.

## priv: one command as another user

- `tests/770_priv_rules_runtime.mlx`: the rules of
  `/system/settings/privileges`. A rule permits a user or a group what it
  names, with or without a password, nothing else is permitted, and a
  damaged line permits nothing and is named by its number.
- `tests/782_priv_log_line_runtime.mlx`: the kernel log's line that says
  who ran what. However long the path or odd its characters, the program's
  name, the account and the outcome are on the line, and the caller's
  words cannot read as an outcome.

The command end to end in QEMU is `tools/check_brix_priv.sh`.

## Logs leaving the machine

`tests/461_logserve_runtime.mlx` holds the parts of `logserve`, the small
HTTP server for the logs, that need no network: how a request's head is
read, that only its fixed pages have a path and no path names a file, and
what the pages say.

`tests/487_logpush_runtime.mlx` runs `logpush`, which uploads the kernel
log to a private repository of the owner's, against servers of its own
with and without TLS: the settings, the requests byte for byte, every
answer, and a run tried again.
It uploads nothing to a repository that is not known to be private or over
a connection it cannot trust, and the token is in no line the program can
say.

## The init and the boot screen

`tests/949_init_durations_runtime.mlx` holds a service file's durations
(`projects/init/config.mlx`): `s`, `ms`, `m` or no unit. A number of any
length is read; one too large is the longest duration there is, instead of
an overflow that ends the first process.

`tests/453_splash_squeeze_runtime.mlx` belongs to the boot screen
(`projects/desktop/splash/paint.mlx`): a frame drawn for the monitor's
shape is brought to the width of a narrower display mode, each pixel the
mean of the stretch it stands for, in parts as well as whole and without
reading past a row's end.
