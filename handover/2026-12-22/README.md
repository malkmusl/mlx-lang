# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (10:48 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `audit-kernel.commits.patch` | `wt-asm` | `e3384f0c5` | 494 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `audit-toolchain.commits.patch` | `wt-vk-canvas` | `e3384f0c5` | 14 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `cc-hunt.commits.patch` | `wt-cc-hunt` | `e3384f0c5` | 174 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `cc-hunt.patch` | `wt-cc-hunt` | `983ec01b7` | 22 | mlx-cc and mlx4 miscompiles found by comparing with g++: the fix being built |
| `desk-rights.commits.patch` | `wt-vk-driver` | `e3384f0c5` | 34 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.commits.patch` | `wt-overflow` | `e3384f0c5` | 231 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.patch` | `wt-overflow` | `002654ec0` | 1 |  |
| `raw-wrap.commits.patch` | `wt-f32-literal` | `e3384f0c5` | 6 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `threads-s2.commits.patch` | `wt-asm-encoder` | `e3384f0c5` | 494 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-card.patch` | `wt-voyager-fast` | `d65c51f25` | 10 |  |
| `voyager-dark.commits.patch` | `wt-voyager-dark` | `e3384f0c5` | 209 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-dark.patch` | `wt-voyager-dark` | `089ffbcc3` | 2 |  |
| `voyager-load.commits.patch` | `wt-voyager-load` | `e3384f0c5` | 263 | commits of this lane not merged yet (their merge conflicts): `git am` |
