# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (13:24 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `asm-crypto.commits.patch` | `wt-asm-crypto` | `e8f828353` | 890 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `asm-crypto.patch` | `wt-asm-crypto` | `a87ad9bbb` | 4 |  |
| `asm-review.commits.patch` | `wt-asm-review` | `e8f828353` | 924 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `audit-kernel.commits.patch` | `wt-asm` | `e8f828353` | 420 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `audit-toolchain.commits.patch` | `wt-vk-canvas` | `e8f828353` | 20 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `desk-rights.commits.patch` | `wt-vk-driver` | `e8f828353` | 74 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.commits.patch` | `wt-overflow-join` | `e8f828353` | 366 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.patch` | `wt-overflow-join` | `1ef7cb0e7` | 1 |  |
| `raw-wrap.commits.patch` | `wt-f32-literal` | `e8f828353` | 87 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `threads-s2.commits.patch` | `wt-asm-encoder` | `e8f828353` | 427 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `unpack.commits.patch` | `wt-final-asm` | `e8f828353` | 935 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-card.patch` | `wt-voyager-fast` | `d65c51f25` | 10 |  |
| `voyager-dark.commits.patch` | `wt-voyager-dark` | `e8f828353` | 230 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-dark.patch` | `wt-voyager-dark` | `d4ab8bf21` | 2 |  |
| `voyager-load.commits.patch` | `wt-voyager-load` | `e8f828353` | 729 | commits of this lane not merged yet (their merge conflicts): `git am` |
