# Observatory and mlx-codemap on tasks

What of Observatory ([`projects/observatory`](../../projects/observatory/README.md))
and of the code index behind `mlx-codemap` and `mlx-lsp`
([`tools/codemap`](../../tools/codemap/index.mlx)) runs in tasks of
`std.task` ([`../reference/memory-and-concurrency.md`](../reference/memory-and-concurrency.md),
"Tasks"), what was measured before and after, and what was left as it
was. The figures are of this repository (4,905 files, 686,022
declarations, 3,908,116 uses) on a machine of four processors that other
work shared at the time (a load of 2.5 to 4); they are wall times of three
runs unless said otherwise.

## Reading a tree: the files are parsed side by side

`index.addTree` walks the folders first and only notes the paths. Then
every file is read, lexed and parsed by `task.parallel_for`, one job a
file ([`ParseJob`](../../tools/codemap/index.mlx)), and after the last job
the files get their numbers, their places in the table of paths and their
file symbols one after the other in the order the walk found them. A file
that cannot be read, or that the index knows already, gets no number, as
before. So every number of a file, a declaration or a use is what it was
when each file was read where it was found, and every line `mlx-codemap`
prints is the same: its commands were held against the program of before
on this repository (57 command lines, every command and `json` among
them, each output compared whole with its exit status; `history 5` once
its counts were kept, which its first run writes), and `mlx-lsp`'s
answers on it (`workspace/symbol`, `documentSymbol`, `references`,
`definition`, `hover`).

A job writes its own record and memory of its own, nothing else. The
index keeps everything in one arena whose last block grows and shrinks in
place; the token and node lists count on that (they are made with an
estimate and give back what they did not use). So each thread has a part
of the arena (`Piece`, 8 MiB at a time, a row for each thread by
`task.workerIndex()`), inside which its blocks behave as the arena's do;
a thread whose part is full takes the next one, or more room behind its
own where nothing was taken after it, by compare and exchange on the
arena's offset. `std.task` has the rows (`workerIndex`, `workerRows`) and
no arena for them; this one is the index's own because it has to be the
index's arena. Parts of 8 MiB keep the memory where it was: `mlx-codemap
stats` peaks at 1,202 MiB against 1,190 MiB before (parts of 256 KiB:
1,294 MiB).

A tree of fewer than 32 files is read one after the other: a small
project starts no thread. Files that an import brings in while the
declarations are made (`index.build`) are read one at a time, as before.

| | before | after |
|---|---|---|
| `mlx-codemap find buildIndex` | 3.30, 4.06, 4.62 s | 2.31, 2.31, 2.34 s |
| `mlx-lsp`: `initialize` to the first answer | 4.65 s | 3.32 s (one run each) |
| `mlx-codemap stats`, memory at most | 1,190 MiB | 1,202 MiB |

The test is `tests/1030_codemap_parse_side_by_side_runtime.mlx` (in
`tests/run_std_modules.sh`): a tree of 97 files indexed side by side
against the same files added one at a time, compared file by file, token
by token, declaration by declaration and use by use; the numbers against
a walk of the folders; a file of 2.6 MB whose tokens do not fit a part; a
file known before the tree is read; a folder of five files.

## The map drawn on the processor: bands of rows

Without a GPU device (the usual case on brixOS today, and
`MLX_CANVAS=cpu`) `scene.drawCpu` shades every pixel of the map from the
tiles' lists, each pixel a function of the scene alone. It does so in
bands of sixteen rows (a row of tiles; [`Band`](../../projects/observatory/scene.mlx)),
several at a time with `task.parallel_for`; the scene is sorted and
binned before, by the calling thread. A band writes its own rows and
reads the scene; the background's tile numbers, three module variables
of the map view, go into the bands as numbers. A view of fewer than
65,536 pixels is drawn by the calling thread alone. The picture is the
one a single thread draws, word for word
(`tests/1031_observatory_scene_bands_runtime.mlx`, in
`tests/run_std_modules.sh`: spheres, glows and lines at chance, drawn
both ways and compared; a short last band, a view cut off by the
picture's edge, a small and an empty one; nothing outside the view is
written), so `tools/check_observatory.sh`'s comparison of the GPU's and
the processor's pictures holds as before.

The machine was never free while this was measured (a load of 8 to 11 on
four processors, from other work), so the figures show less than four
processors give:

| | one thread | bands |
|---|---|---|
| a scene of 1,500 primitives at 1400 x 900, the least of six frames | 940 to 1,080 ms | 360 to 620 ms |
| this repository in the window, the frame log's raster time, the middle frame (7 and 11 frames) | 722 ms | 445 ms |

## Watching the disk: the look is beside the window

Every two seconds Observatory asks the file system for the time of every
file it has read and of every folder they lie in, and reads the code
again when the newest time or the number of files is another than it
saw. For this repository that is 4,921 files and 468 folders, a
status call each: 52 to 170 ms of the window's thread every two seconds
on Linux with a warm cache (the same walk, fourteen runs on the shared
machine, a load of 16); on brixOS, where each is a call to the file
service, it was not measured. The look is now a task beside the window
([`projects/observatory/disk.mlx`](../../projects/observatory/disk.mlx),
`std.task`'s `Works` and `Work`): the window's thread copies the names
(445 KB: 1.4 to 3 ms, up to 31 ms when it was put aside meanwhile, same
runs) and takes the answer at `EVENT_WORK` (`tabs.diskLooked`); itself
it asks only for the files of the open tabs. In a window on a tree of
794 files the window's thread made some 950 status calls for each look
before and none after (`strace -f`, calls counted by thread between two
readings of the code). No second look begins while one is under way; a
look that is under way when the code is read again answers nothing
(`disk.forget`), because its files are those of before; the window's
close cancels it and waits for its end. The two walks that
`buildIndex` makes itself, before and after it resolves, are part of
reading the code and stay where that is.

The works are a module variable of `disk.mlx`, as the files program has
its own: a record with owners inside `Codemap`, or a pointer to one, puts
the whole state under the rules of a record that holds owners (MLX-E6008
in every function that takes a view of it). The test is
`tests/1032_observatory_disk_look_runtime.mlx` (in
`tests/run_std_modules.sh`): the look beside against the walk on the
calling thread on a tree of 200 files with times set by hand, a file
written later, one taken away, a folder's time alone, a look forgotten,
and a close with 40,000 names under way; in the window,
`tools/check_observatory.sh`'s step 7 (nothing read again while nothing
changes, once after a file is written) now goes through the task.

## Observatory read this repository again for ever

Not a matter of tasks, but found on the way and mended first: see
[`projects/observatory/README.md`](../../projects/observatory/README.md),
"Checks", step 7. `buildIndex` remembered how many files were on disk
before `index.build` added the ones that only an import reaches
(`mlx-out/version.mlx`); every look at the disk, two seconds apart, then
counted one more and read the code again. In 40 s on this repository,
drawing on the CPU: 4 builds and 2 frames before, 1 build and 17 frames
after.

## What is still done on the window's thread

Reading a code base (`navigation.buildIndex`) still runs on the thread
of the window: the window answers nothing while it reads (this
repository: several seconds). Handing the whole of it to a task is
refused by the checker, rightly, in 74 places
(`mlx4 --report=threads projects/observatory/main.mlx` with the call
inside a task): the layout's working lists are module variables of
`layout.mlx` (22 of them), `tools/codemap/cpp.mlx` keeps its shards and
sort keys in five, `galaxy.mlx`, `galaxy_gpu.mlx` and `main.mlx` hold
switches the window writes, and `cpp.load` starts `std.turns` (MLX-E7015).
Those have to move into the records they belong to first. Beside that,
everything the window shows (index, graph, analyses) lives in one
`Codemap` record: showing the old map until the new one is ready needs a
second set of them. The index of this repository alone is about 1.2 GB,
so two at once are about 2.8 GB at the peak against 1.6 GB now; the
smaller way is to keep the old graph and scene (some tens of MB) for
showing and to build the new index into the same arena, with the
editor's and the search's answers held back while it is read.

The layout's rounds were tried in pieces (each point's push through the
octree is a sum of its own; the result was the same bit for bit) and
taken back: three rounds each way on this repository gave 2,102, 2,310
and 2,490 ms on one thread against 2,243, 2,162 and 3,247 ms in pieces
on the shared machine, no gain that could be shown.
