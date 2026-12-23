# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (07:44 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `audit-toolchain.commits.patch` | `wt-vk-canvas` | `54845c354` | 15 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `audit-toolchain.patch` | `wt-vk-canvas` | `0e998d950` | 9 | audit fixes in mlxlibc, mlxlibcpp and mlx-ld, the one being built |
| `cc-hunt.commits.patch` | `wt-cc-hunt` | `54845c354` | 11 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `cc-hunt.patch` | `wt-cc-hunt` | `7750c4fdc` | 94 | mlx-cc and mlx4 miscompiles found by comparing with g++: the fix being built |
| `desk-rights.commits.patch` | `wt-vk-driver` | `54845c354` | 70 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `desk-rights.patch` | `wt-vk-driver` | `8d516b46f` | 3 |  |
| `gates-g4a.commits.patch` | `wt-vk-offer` | `54845c354` | 82 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `gates-g4a.patch` | `wt-vk-offer` | `fed751ba9` | 2 | gate G4 follow-up |
| `ld-memory.commits.patch` | `wt-vk-shader` | `54845c354` | 77 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.commits.patch` | `wt-overflow` | `54845c354` | 214 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.patch` | `wt-overflow` | `dc11dcbf2` | 1 |  |
| `raw-wrap.commits.patch` | `wt-raw-enforce` | `54845c354` | 455 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `threads-kernel.commits.patch` | `wt-vk-kernel` | `54845c354` | 36 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `threads-kernel.patch` | `wt-vk-kernel` | `63f242687` | 14 | Smart Threads step 18 (K3): the part not yet committed |
| `unpack.patch` | `HEAD` | `54845c354` | 411 | brixOS: packed boot-archive files unpacked piece by piece |
| `voyager-card.patch` | `wt-voyager-fast` | `d65c51f25` | 10 |  |
| `voyager-dark.commits.patch` | `wt-voyager-dark` | `54845c354` | 199 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-dark.patch` | `wt-voyager-dark` | `25410aa70` | 1 |  |
| `voyager-load.commits.patch` | `wt-voyager-load` | `54845c354` | 244 | commits of this lane not merged yet (their merge conflicts): `git am` |
