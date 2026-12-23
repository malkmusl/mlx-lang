# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (10:17 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `audit-toolchain.commits.patch` | `wt-vk-canvas` | `4cd149506` | 314 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `audit-toolchain.patch` | `wt-vk-canvas` | `f7df5b8ea` | 8 | audit fixes in mlxlibc, mlxlibcpp and mlx-ld, the one being built |
| `cc-hunt.commits.patch` | `wt-cc-hunt` | `4cd149506` | 174 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `desk-rights.commits.patch` | `wt-vk-driver` | `4cd149506` | 335 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `desk-rights.patch` | `wt-vk-driver` | `886f51e78` | 2 |  |
| `gates-g4a.commits.patch` | `wt-vk-offer` | `4cd149506` | 215 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `ld-memory.commits.patch` | `wt-vk-shader` | `4cd149506` | 249 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.commits.patch` | `wt-overflow` | `4cd149506` | 231 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.patch` | `wt-overflow` | `002654ec0` | 1 |  |
| `raw-wrap.patch` | `wt-f32-literal` | `4cd149506` | 5 |  |
| `threads-kernel.commits.patch` | `wt-vk-kernel` | `4cd149506` | 209 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `unpack.patch` | `HEAD` | `a61cb5ad1` | 1 | brixOS: packed boot-archive files unpacked piece by piece |
| `voyager-card.patch` | `wt-voyager-fast` | `d65c51f25` | 10 |  |
| `voyager-dark.commits.patch` | `wt-voyager-dark` | `4cd149506` | 203 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-dark.patch` | `wt-voyager-dark` | `9f6c56691` | 8 |  |
| `voyager-load.commits.patch` | `wt-voyager-load` | `4cd149506` | 263 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-load.patch` | `wt-voyager-load` | `42534d4fb` | 641 |  |
