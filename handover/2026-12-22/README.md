# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (08:45 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `audit-toolchain.commits.patch` | `wt-vk-canvas` | `aa23dd9d2` | 33 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `audit-toolchain.patch` | `wt-vk-canvas` | `17f256bc4` | 12 | audit fixes in mlxlibc, mlxlibcpp and mlx-ld, the one being built |
| `cc-hunt.commits.patch` | `wt-cc-hunt` | `aa23dd9d2` | 171 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `desk-rights.commits.patch` | `wt-vk-driver` | `aa23dd9d2` | 219 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `desk-rights.patch` | `wt-vk-driver` | `d4be0cfed` | 1 |  |
| `gates-g4a.commits.patch` | `wt-vk-offer` | `aa23dd9d2` | 215 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `ld-memory.commits.patch` | `wt-vk-shader` | `aa23dd9d2` | 208 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `ld-memory.patch` | `wt-vk-shader` | `98fe705f9` | 5 |  |
| `overflow.commits.patch` | `wt-overflow` | `aa23dd9d2` | 215 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.patch` | `wt-overflow` | `cb0db0ba7` | 1 |  |
| `threads-kernel.commits.patch` | `wt-vk-kernel` | `aa23dd9d2` | 209 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-card.patch` | `wt-voyager-fast` | `d65c51f25` | 10 |  |
| `voyager-dark.commits.patch` | `wt-voyager-dark` | `aa23dd9d2` | 199 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-dark.patch` | `wt-voyager-dark` | `25410aa70` | 4 |  |
| `voyager-load.commits.patch` | `wt-voyager-load` | `aa23dd9d2` | 254 | commits of this lane not merged yet (their merge conflicts): `git am` |
