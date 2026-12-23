# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (09:47 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `audit-toolchain.commits.patch` | `wt-vk-canvas` | `4b49bf95f` | 314 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `audit-toolchain.patch` | `wt-vk-canvas` | `f7df5b8ea` | 6 | audit fixes in mlxlibc, mlxlibcpp and mlx-ld, the one being built |
| `cc-hunt.commits.patch` | `wt-cc-hunt` | `4b49bf95f` | 171 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `cc-hunt.patch` | `wt-cc-hunt` | `1d3a361a4` | 3 | mlx-cc and mlx4 miscompiles found by comparing with g++: the fix being built |
| `desk-rights.commits.patch` | `wt-vk-driver` | `4b49bf95f` | 309 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `gates-g4a.commits.patch` | `wt-vk-offer` | `4b49bf95f` | 215 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `ld-memory.commits.patch` | `wt-vk-shader` | `4b49bf95f` | 249 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.commits.patch` | `wt-overflow` | `4b49bf95f` | 215 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.patch` | `wt-overflow` | `cb0db0ba7` | 1 |  |
| `threads-kernel.commits.patch` | `wt-vk-kernel` | `4b49bf95f` | 209 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-card.patch` | `wt-voyager-fast` | `d65c51f25` | 10 |  |
| `voyager-dark.commits.patch` | `wt-voyager-dark` | `4b49bf95f` | 203 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-dark.patch` | `wt-voyager-dark` | `9f6c56691` | 2 |  |
| `voyager-load.commits.patch` | `wt-voyager-load` | `4b49bf95f` | 262 | commits of this lane not merged yet (their merge conflicts): `git am` |
