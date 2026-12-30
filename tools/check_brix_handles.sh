#!/usr/bin/env bash
# A process's table of handles on brixOS
# (docs/internals/threads/SMART-THREADS.md, step K6): 4,095 slots, the
# first 64 in the kernel's record of the process and the rest in frames
# the table gets when one of their slots is first wanted. QEMU boots with
# 1 and 4 processors, and the handles tool (projects/brix/tools/handles)
# runs at each:
#
#   - copies of a handle until too_many: 4,095 with those the program
#     had, each in the lowest closed slot; with the table full every way
#     to a new handle answers too_many (the Linux layer: EMFILE), a
#     branch and a spawn too, and make no process;
#   - the table closed from the lowest slot up, from the highest down,
#     every second slot and in a random order with opens in between, and
#     opened again: the lowest closed slot each time; a closed handle
#     names nothing once its slot is used again;
#   - a slot opened and closed until its handle's generation has been
#     through every value: 1,048,575 handles that work, and then the
#     first one's value again;
#   - a branch with 900 handles and closed slots among them: the child
#     has each with its value; the frames of children's tables go with
#     them (the machine's free memory is what it was);
#   - a spawn with sixteen handles from all over the table;
#   - waits of 64 items over 488 handles beyond the record's slots;
#   - handle_duplicate_at far beyond what was used, at the last slot and
#     past it;
#   - the Linux layer's descriptors on the same slots (open, dup, dup2,
#     dup3, F_DUPFD, pipe2, poll, fstat, close, EMFILE at the end);
#   - std's files with descriptors beyond its first 64;
#   - 20,000 of those calls in a random order, native ones and the Linux
#     layer's, against the tool's model of the table;
#   - four threads that open and close at once; branches while the others
#     do: each child has one moment's table; children that end while four
#     of their threads are at the table;
#   - handles sent over a channel from and into any slot, and into a
#     table that is full (what they name is let go); a right taken from
#     a copy stays taken;
#   - the table full: no file is made or emptied by the open that has no
#     slot, and a connection that cannot be accepted waits;
#   - another program in the place of one with 902 handles;
#   - the machine's memory used up: every way to a slot whose frame
#     cannot be made says no_memory (the Linux layer: ENOMEM) and leaves
#     the table as it was; a branch that runs out at each of the table's
#     frames gives back what it had.
#
# What is checked is results and counts, never times: every line of the
# tool against the lines below, and no line of the kernel about a fault
# of its own.
#
#   tools/check_brix_handles.sh [compiler] [PROCESSORS...]
#
# PROCESSORS: the counts to boot with (1 4 without any).
# BRIX_HANDLES_SCALE is the share of the generation loop that runs, in
# percent (100 without it; below 100 the line of the value that comes
# again is not there, and the lines are not compared one by one) and of
# the random calls.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}
if [[ $# -gt 0 && ! "$1" =~ ^[0-9]+$ ]]; then
    compiler=$1
    shift
fi
counts=("$@")
[[ ${#counts[@]} -gt 0 ]] || counts=(1 4)
if ! command -v qemu-system-x86_64 > /dev/null; then
    echo "skip: no qemu-system-x86_64"
    exit 0
fi
work=$(mktemp -d)
qemu_pid=
cleanup() {
    exec 3>&- 2> /dev/null || true
    [[ -n "$qemu_pid" ]] && kill "$qemu_pid" 2> /dev/null || true
    rm -rf -- "$work"
}
trap cleanup EXIT
fail() { echo "FAIL $1" >&2; output | cat -v | tail -n 60 >&2 || true; exit 1; }
# The serial output with the line editor's redraws taken out.
output() { sed 's/\x1b\[K//g' "$work/serial.txt" 2> /dev/null | tr '\r' '\n'; }
"$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$work/kernel"
"$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
"$compiler" --quiet --target=x86_64-brixos projects/shell/main.mlx -o "$work/flux"
"$compiler" --quiet --target=x86_64-brixos projects/brix/tools/handles/main.mlx -o "$work/handles"
"$compiler" --quiet --target=x86_64-brixos projects/coreutils/echo/main.mlx -o "$work/echo"
"$work/brix-image" "$work/kernel" "$work/brix.img" "flux=$work/flux" "handles=$work/handles" "echo=$work/echo"
echo "ok   the kernel, the handles tool and the image build"

# Waits (up to $3 s, 120 by default) until the output has $2 lines
# matching $1.
wait_for() {
    local tries=0 want=${2:-1} most=$(( ${3:-120} * 10 ))
    while (( $(output | grep -ac -- "$1" || true) < want )); do
        (( tries++ < most )) || fail "no \"$1\" (x$want) on the serial line"
        kill -0 "$qemu_pid" 2> /dev/null || fail "QEMU ended"
        sleep 0.1
    done
}

cat > "$work/expected" <<'END'
handles
handles at the start, with the file's and the program's: 7
ok   memory: the machine's memory used up
ok   memory: a copy (no memory)
ok   memory: a stream (no memory)
ok   memory: a handle placed far up (no memory)
ok   memory: a branch (no memory)
ok   memory: a thread (no memory)
ok   memory: the Linux layer's dup (ENOMEM)
ok   memory: its dup2 (ENOMEM)
ok   memory: its fcntl F_DUPFD (ENOMEM)
ok   memory: the table is what it was
ok   memory: a slot of the record closed: the next handle is in it
ok   memory: with five frames a handle placed far up (no memory)
ok   memory: the five are the table's
ok   memory: and their 320 slots can be used
ok   memory: the slot after them (no memory)
ok   memory: a node opened (no memory)
ok   memory: the frame is there again, the table what it was
ok   memory: the table with all its frames
ok   memory: branches, each with a frame more: every frame back each time
ok   memory: with enough of them one is made
ok   memory: no write end is left in the stream
ok   memory: the process that used it up ended
ok   memory: the machine's free memory is what it was
ok   memory: the table here is what it was
ok   fill: handles until the table is full, 4,095 with those it had
ok   fill: each in the lowest closed slot
ok   fill: one more (too many)
ok   fill: every handle names its object
ok   full: a node opened (too many)
ok   full: a stream (too many)
ok   full: a channel (too many)
ok   full: a memory object (too many)
ok   full: a timer (too many)
ok   full: a branch (too many)
ok   full: a spawn (too many)
ok   full: the Linux layer's open (EMFILE)
ok   full: its dup (EMFILE)
ok   full: its pipe2 (EMFILE)
ok   full: its fcntl F_DUPFD (EMFILE)
ok   full: the table is what it was
ok   full: a handle placed at the last slot
ok   full: the handle that was there names nothing
ok   full: a handle placed past the table (invalid handle)
ok   full: one slot closed: the next handle is in it
ok   full: and one more (too many)
ok   full: a branch with one slot closed: the child's handle is in it
ok   full: its child has the 4,094 handles
ok   fill: every handle closed
ok   orders: the table filled
ok   orders: closed from the lowest slot up, and opened again
ok   orders: closed from the highest slot down, and opened again
ok   orders: every second slot closed, and opened again
ok   orders: closed in a random order, a handle opened after every third
ok   orders: and opened again
ok   orders: one more (too many)
ok   orders: a closed handle names nothing once its slot is used again
ok   orders: every handle closed
ok   lives: a slot's handles count up above the slot's twelve bits
ok   lives: a slot beyond the record's opened and closed over and over
ok   lives: no handle's value came again before its time
ok   lives: after 1,048,575 the first one's value comes again, and works
ok   lives: every handle closed
ok   branch: a stream's ends in the slots after 700 handles
ok   branch: 900 handles, and fourteen of their slots closed
ok   branch: the child's handle is in the lowest closed slot
ok   branch: the child has every handle with its value and none of the closed, reads the stream, closes and opens
ok   branch: the parent's handles are what they were
ok   branch: what the child wrote through its handle is in the stream
ok   branch: eight children of a table of 4,094 handles, each with all of them
ok   branch: the machine's free memory is what it was before them
ok   branch: every handle closed
ok   spawn: with a handle that lacks the transfer right (no right)
ok   spawn: a program started with sixteen handles from all over the table
ok   spawn: it ended
ok   spawn: it has exactly those, in its slots 0 to 15
ok   spawn: the table here is what it was
ok   spawn: every handle closed
ok   waits: 488 handles of eight streams' read ends, all beyond the record's slots
ok   waits: nothing to read: eight waits over them time out
ok   waits: one stream written: its 61 handles say readable in the waits, no other
ok   waits: read through one of them: none says readable
ok   waits: a wait of 64 items sleeps until another process writes: the eight of that stream say readable
ok   waits: the child's handle is beyond the record's slots too
ok   waits: a wait on it says when the child ended
ok   waits: 65 items (invalid: a wait takes 64)
ok   waits: a closed handle among the items (invalid handle)
ok   waits: every handle closed
ok   places: a handle placed at slot 3000
ok   places: the next handles are in the lowest closed slots
ok   places: placed there again: another handle, and the first names nothing
ok   places: a handle placed at its own slot is that handle
ok   places: a handle placed at the last slot
ok   places: a handle placed past the table (invalid handle)
ok   places: and far past it (invalid handle)
ok   places: the table filled around them
ok   places: one more (too many)
ok   places: every handle closed
ok   linux: open's descriptor is the lowest closed slot
ok   linux: the descriptor's handle names that slot, a node
ok   linux: read by the descriptor and by its handle: the same bytes
ok   linux: dup's is the next
ok   linux: dup2 to descriptor 3000
ok   linux: dup3 to descriptor 3500
ok   linux: fcntl F_DUPFD from 1000
ok   linux: fcntl F_DUPFD_CLOEXEC from 1000
ok   linux: close-on-exec is each descriptor's own
ok   linux: their handles name those slots
ok   linux: pipe2's ends are the next two
ok   linux: write to the pipe
ok   linux: poll over descriptors up to 3000: the pipe, the file, and one that is closed
ok   linux: read from the pipe
ok   linux: poll of the pipe, read empty
ok   linux: fstat of descriptor 3500
ok   linux: close of descriptor 3000
ok   linux: and again (EBADF)
ok   linux: its handle names nothing
ok   linux: a descriptor whose handle was closed (EBADF)
ok   linux: dup2 past the table (EBADF)
ok   linux: dup2 of a closed descriptor to itself (EBADF)
ok   linux: fcntl F_DUPFD from past the table (EINVAL)
ok   linux: and from a negative number (EINVAL)
ok   linux: dup2 to the last descriptor
ok   linux: dup until the table is full, each the lowest closed descriptor
ok   linux: one more (EMFILE)
ok   linux: fcntl F_DUPFD from the last descriptor (EMFILE)
ok   linux: every descriptor closed by its number
ok   std: a directory for its files
ok   std: a file opened is descriptor 100
ok   std: written
ok   std: closed
ok   std: a read of the closed descriptor (EBADF)
ok   std: a second file made, the same descriptor
ok   std: the first opened again, the same descriptor: what was written
ok   std: 300 more opened and read, descriptors 101 to 400
ok   std: read again from the highest down
ok   std: a descriptor closed and opened behind it: the read is the new handle's
ok   std: a directory at descriptor 401 listed in several reads: four entries
ok   std: opened again at that descriptor: listed from the start
ok   std: a pipe at descriptors 402 and 403, written and read
ok   std: a copy at descriptor 2500
ok   std: read through the copy: the file's end
ok   std: the copy's handle names that slot
ok   std: a copy past the table (EBADF)
ok   std: every descriptor closed
ok   std: a close of one of them again (EBADF)
ok   std: what is left is what was opened before it
ok   mixed: 20,000 calls in a random order, native ones and the Linux layer's, as the model has it
ok   mixed: every handle closed
ok   threads: four open and close at once, some far up: each handle its own
ok   threads: the table is what it was before them
ok   threads: twelve branches while three open and close: each child has one moment's table
ok   threads: the three went on with theirs
ok   threads: the table is what it was, and fills from its lowest closed slot
ok   threads: every handle closed
ok   ends: children with four threads at the table end in the middle
ok   ends: no write end of theirs is left in the stream
ok   ends: the machine's free memory is what it was
ok   ends: the table is what it was
ok   messages: a channel and a stream beyond the record's slots
ok   messages: four handles sent
ok   messages: they are not the sender's any more
ok   messages: received
ok   messages: each in the lowest closed slot, and what it was
ok   messages: received with the table full
ok   messages: no handle came, the table is what it was
ok   messages: the stream's last write end went with them
ok   messages: a copy with the read right alone, at slot 3000
ok   messages: a copy of it (no right)
ok   messages: placed elsewhere (no right)
ok   messages: sent (no right)
ok   messages: every handle closed
ok   refused: a file of five bytes, a connection that waits to be accepted
ok   refused: the table full
ok   refused: an open that would empty the file (too_many)
ok   refused: an open that would make one (too_many)
ok   refused: the Linux layer's, O_TRUNC (EMFILE)
ok   refused: the Linux layer's, O_CREAT (EMFILE)
ok   refused: an accept (too_many)
ok   refused: the Linux layer's (EMFILE)
ok   refused: the file is what it was
ok   refused: no file was made (not_found)
ok   refused: the connection still waits, and is accepted
ok   refused: every handle closed
ok   replace: a program in the place of one with 902 handles has those that were not marked
ok   replace: the table here is what it was
handles: 0 failures
END

scale=${BRIX_HANDLES_SCALE:-100}
for n in "${counts[@]}"; do
    mkfifo "$work/input"
    : > "$work/serial.txt"
    qemu-system-x86_64 -m 512M -smp "$n" -cpu max -accel tcg,thread=multi -display none -monitor none -no-reboot -serial stdio \
        -kernel "$work/brix.img" < "$work/input" > "$work/serial.txt" 2>&1 &
    qemu_pid=$!
    exec 3> "$work/input"
    wait_for '^root@brix:[^#]*# $' 1 600
    printf 'handles %s\r' "$scale" >&3
    wait_for '^handles: [0-9]* failures$' 1 1800
    wait_for '^root@brix:[^#]*# $' 2 120
    # The same again in a process of its own: what the first left (its
    # frames given back, the system's tables) is no other start.
    printf 'handles %s orders\r' "$scale" >&3
    wait_for '^handles: [0-9]* failures$' 2 600
    wait_for '^root@brix:[^#]*# $' 3 120
    exec 3>&-
    kill "$qemu_pid" 2> /dev/null || true
    wait "$qemu_pid" 2> /dev/null || true
    qemu_pid=
    rm -f "$work/input"
    output > "$work/serial.text"
    mv "$work/serial.text" "$work/serial.txt"
    (( n == 1 )) || grep -aq "^brixOS: smp: $n processors listed, $n running\$" "$work/serial.txt" || fail "-smp $n: the other processors did not start"
    ! grep -a '^FAIL ' "$work/serial.txt" > /dev/null || fail "-smp $n: the handles tool says a case failed: $(grep -a '^FAIL ' "$work/serial.txt" | tr '\n' ';')"
    (( $(grep -ac '^handles: 0 failures$' "$work/serial.txt") == 2 )) || fail "-smp $n: the handles tool did not end with 0 failures both times"
    # The first run's lines (the tool says its name first), the second's.
    awk '/^handles$/ && !on && !done { on = 1 } on { print } on && /^handles: [0-9]+ failures$/ { on = 0; done = 1 }' "$work/serial.txt" | grep -av '^$' > "$work/first.txt"
    sed '1,/^handles: [0-9]* failures$/d' "$work/serial.txt" > "$work/second.txt"
    if (( scale >= 100 )); then
        diff "$work/expected" "$work/first.txt" > "$work/diff" || fail "-smp $n: the handles tool says otherwise (< expected, > brixOS): $(cat "$work/diff")"
    fi
    (( $(grep -ac '^ok   orders: ' "$work/second.txt") == 9 )) || fail "-smp $n: the second run's orders case has 9 lines to say, and said $(grep -ac '^ok   orders: ' "$work/second.txt")"
    ! grep -aE 'the kernel stopped|the audit of the threads found|every process waits for another|the first process ended' "$work/serial.txt" > /dev/null || fail "-smp $n: the kernel said something went wrong"
    echo "ok   -smp $n: the handles tool at $scale% ($(grep -ac '^ok   ' "$work/first.txt") lines), and its orders case again in a second process"
done
echo "PASS"
