# tar

Archives (POSIX ustar, `std.tar`) made, listed and extracted, plain or
gzip (read by `std.flate.gzip`, written by `std.flate.blocks`), on Linux
and brixOS:

    tar -cf ARCHIVE [-z] [-C DIR] PATH...   PATHs into ARCHIVE (directories
                                            with everything in them, in
                                            name order; files, directories
                                            and symbolic links)
    tar -xf ARCHIVE [-z] [-C DIR]           ARCHIVE's members into the
                                            current (or DIR) directory
    tar -tf ARCHIVE [-z]                    the member names

The letters go together, with or without the dash (`tar -czf out.tar.gz
std`, `tar xzf out.tar.gz`); `-v` names each member as it is handled, `-z`
makes a gzip archive (reading, a gzip archive is told from a plain one by
itself); ARCHIVE `-` is standard output or input (`tar -cf - std | tar -xf
- -C /volumes/disk1`).

What is kept: names (ustar's prefix field when longer than 100 bytes; GNU
tar's long names are read), modes of files and directories, link targets.
What is not: owners, times, hard links, devices. Extracting, a name that
leaves the directory (`..`, a leading slash) is passed over with a
message, as a safety against an archive from elsewhere.

`-z` compresses on every processor: the archive is cut into blocks of
128 KiB, tasks deflate them, and they are written in their order as one
gzip member, which gzip, GNU tar and this tar read as any other. The
bytes are the same on every machine, whatever its processors; they are
not the bytes of a compressor that works in one piece (the archive of
this repository's std and compiler, 131 MiB, came to 44,790,966 bytes
against 44,772,028 in one piece). An archive of 128 KiB or less is compressed in one
piece without a task.

`std.tar` (`std/src/tar.mlx`) is the format: `parseHeader` and
`writeHeader` for the 512-byte header blocks, and `reader`/`next` over an
archive in memory (regular files only). Built as `mlx-out/bin/tar` and,
for brixOS, `mlx-out/bin/brix/tar` (in the boot image);
tools/check_brix_selfhost.sh moves the compiler's sources into brixOS
with it.
