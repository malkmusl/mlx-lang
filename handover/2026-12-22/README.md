# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (07:13 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `audit-toolchain.commits.patch` | `wt-vk-canvas` | `ef09147ea` | 5 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `audit-toolchain.patch` | `wt-vk-canvas` | `9ad93927a` | 2 | audit fixes in mlxlibc, mlxlibcpp and mlx-ld, the one being built |
| `cc-hunt.commits.patch` | `wt-cc-hunt` | `ef09147ea` | 11 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `cc-hunt.patch` | `wt-cc-hunt` | `7750c4fdc` | 16 | mlx-cc and mlx4 miscompiles found by comparing with g++: the fix being built |
| `desk-rights.commits.patch` | `wt-vk-driver` | `ef09147ea` | 25 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `desk-rights.patch` | `wt-vk-driver` | `5ecfd1352` | 2 |  |
| `gates-g4a.commits.patch` | `wt-vk-offer` | `ef09147ea` | 22 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `ld-memory.commits.patch` | `wt-vk-shader` | `ef09147ea` | 5 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.commits.patch` | `wt-overflow` | `ef09147ea` | 211 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.patch` | `wt-overflow` | `f5c8fe7fe` | 1 |  |
| `raw-wrap.commits.patch` | `wt-raw-enforce` | `ef09147ea` | 453 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `raw-wrap.patch` | `wt-raw-enforce` | `7f1a79f6f` | 1 |  |
| `threads-kernel.commits.patch` | `wt-vk-kernel` | `ef09147ea` | 31 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-card.patch` | `wt-voyager-fast` | `d65c51f25` | 10 |  |
| `voyager-dark.commits.patch` | `wt-voyager-dark` | `ef09147ea` | 185 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-dark.patch` | `wt-voyager-dark` | `d84a9a6b4` | 6 |  |
| `voyager-load.commits.patch` | `wt-voyager-load` | `ef09147ea` | 231 | commits of this lane not merged yet (their merge conflicts): `git am` |
