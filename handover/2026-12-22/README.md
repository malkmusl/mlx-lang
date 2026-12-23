# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (04:08 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `ld-memory.commits.patch` | `wt-ld-memory` | `74fd62b63` | 30 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.commits.patch` | `wt-overflow` | `74fd62b63` | 159 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.patch` | `wt-overflow` | `ea4cb4818` | 3089 |  (left out, too large: test-56/files/sizes/s08.png, test-56/files/sizes/s09.png, test-56/files/sizes/s10.png, test-56/files/sizes/s11.png, test-56/files/sizes/s12.png, test-56/files/sizes/s13.png, test-56/files/sizes/s14.png) |
| `raw-wrap.commits.patch` | `wt-raw-enforce` | `74fd62b63` | 409 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `raw-wrap.patch` | `wt-raw-enforce` | `8e035eaf9` | 1 |  |
| `voyager-card.commits.patch` | `wt-voyager-fast` | `74fd62b63` | 53 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-card.patch` | `wt-voyager-fast` | `26263a366` | 11 |  |
| `voyager-dark.commits.patch` | `wt-voyager-dark` | `74fd62b63` | 143 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-load.commits.patch` | `wt-voyager-load` | `74fd62b63` | 179 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-load.patch` | `wt-voyager-load` | `749d1ff3b` | 32 |  |
