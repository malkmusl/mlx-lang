# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (05:11 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `ld-memory.commits.patch` | `wt-ld-memory` | `d00450246` | 46 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.commits.patch` | `wt-overflow` | `d00450246` | 172 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.patch` | `wt-overflow` | `460878d86` | 1 |  |
| `raw-wrap.commits.patch` | `wt-raw-enforce` | `d00450246` | 430 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `raw-wrap.patch` | `wt-raw-enforce` | `d7cbd3c97` | 1 |  |
| `unpack.patch` | `HEAD` | `1ccdf6a95` | 1 | brixOS: packed boot-archive files unpacked piece by piece |
| `voyager-card.commits.patch` | `wt-voyager-fast` | `d00450246` | 76 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-card.patch` | `wt-voyager-fast` | `f51b0f133` | 12 |  |
| `voyager-dark.commits.patch` | `wt-voyager-dark` | `d00450246` | 144 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-dark.patch` | `wt-voyager-dark` | `1b954abb9` | 10 |  |
| `voyager-load.commits.patch` | `wt-voyager-load` | `d00450246` | 216 | commits of this lane not merged yet (their merge conflicts): `git am` |
