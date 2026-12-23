# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (08:15 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `audit-toolchain.commits.patch` | `wt-vk-canvas` | `94a382d1a` | 27 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `audit-toolchain.patch` | `wt-vk-canvas` | `097dfb7f4` | 5 | audit fixes in mlxlibc, mlxlibcpp and mlx-ld, the one being built |
| `cc-hunt.commits.patch` | `wt-cc-hunt` | `94a382d1a` | 147 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `cc-hunt.patch` | `wt-cc-hunt` | `7b09e22bd` | 9 | mlx-cc and mlx4 miscompiles found by comparing with g++: the fix being built |
| `desk-rights.commits.patch` | `wt-vk-driver` | `94a382d1a` | 176 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `desk-rights.patch` | `wt-vk-driver` | `662bf5913` | 1 |  |
| `gates-g4a.commits.patch` | `wt-vk-offer` | `94a382d1a` | 172 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `gates-g4a.patch` | `wt-vk-offer` | `47bccb824` | 1 | gate G4 follow-up |
| `ld-memory.commits.patch` | `wt-vk-shader` | `94a382d1a` | 147 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `ld-memory.patch` | `wt-vk-shader` | `db35b4d1c` | 4 |  |
| `overflow.commits.patch` | `wt-overflow` | `94a382d1a` | 215 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.patch` | `wt-overflow` | `f37952345` | 1 |  |
| `threads-kernel.commits.patch` | `wt-vk-kernel` | `94a382d1a` | 176 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-card.patch` | `wt-voyager-fast` | `d65c51f25` | 10 |  |
| `voyager-dark.commits.patch` | `wt-voyager-dark` | `94a382d1a` | 199 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-dark.patch` | `wt-voyager-dark` | `25410aa70` | 1 |  |
| `voyager-load.commits.patch` | `wt-voyager-load` | `94a382d1a` | 244 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-load.patch` | `wt-voyager-load` | `0801a84b6` | 4 |  |
