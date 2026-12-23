# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (06:43 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `cc-hunt.commits.patch` | `wt-cc-hunt` | `0de3ff250` | 11 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `cc-hunt.patch` | `wt-cc-hunt` | `7750c4fdc` | 5 | mlx-cc and mlx4 miscompiles found by comparing with g++: the fix being built |
| `overflow.commits.patch` | `wt-overflow` | `0de3ff250` | 211 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.patch` | `wt-overflow` | `f5c8fe7fe` | 1 |  |
| `raw-wrap.commits.patch` | `wt-raw-enforce` | `0de3ff250` | 432 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `raw-wrap.patch` | `wt-raw-enforce` | `2ace1bde2` | 19 |  |
| `voyager-card.commits.patch` | `wt-voyager-fast` | `0de3ff250` | 81 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-card.patch` | `wt-voyager-fast` | `d65c51f25` | 10 |  |
| `voyager-dark.commits.patch` | `wt-voyager-dark` | `0de3ff250` | 164 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-dark.patch` | `wt-voyager-dark` | `c3ccea375` | 1 |  |
| `voyager-load.commits.patch` | `wt-voyager-load` | `0de3ff250` | 240 | commits of this lane not merged yet (their merge conflicts): `git am` |
