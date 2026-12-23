# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (11:19 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `audit-kernel.commits.patch` | `wt-asm` | `bd487d725` | 494 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `audit-kernel.patch` | `wt-asm` | `19e7c4364` | 1 | audit fixes in the kernel, the one being built |
| `audit-toolchain.commits.patch` | `wt-vk-canvas` | `bd487d725` | 15 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `audit-toolchain.patch` | `wt-vk-canvas` | `bad2ba79e` | 1 | audit fixes in mlxlibc, mlxlibcpp and mlx-ld, the one being built |
| `cc-hunt.commits.patch` | `wt-cc-hunt` | `bd487d725` | 199 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `desk-rights.commits.patch` | `wt-vk-driver` | `bd487d725` | 47 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.commits.patch` | `wt-overflow-join` | `bd487d725` | 498 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.patch` | `wt-overflow-join` | `15df2223c` | 15 |  |
| `raw-wrap.commits.patch` | `wt-f32-literal` | `bd487d725` | 6 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `threads-s2.commits.patch` | `wt-asm-encoder` | `bd487d725` | 494 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-card.patch` | `wt-voyager-fast` | `d65c51f25` | 10 |  |
| `voyager-dark.commits.patch` | `wt-voyager-dark` | `bd487d725` | 211 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-dark.patch` | `wt-voyager-dark` | `14add2069` | 2 |  |
| `voyager-load.commits.patch` | `wt-voyager-load` | `bd487d725` | 263 | commits of this lane not merged yet (their merge conflicts): `git am` |
