# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (14:31 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `asm-crypto.commits.patch` | `wt-asm-crypto` | `ff1553421` | 972 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `asm-review.commits.patch` | `wt-asm-review` | `ff1553421` | 1006 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `audit-kernel.commits.patch` | `wt-asm` | `ff1553421` | 427 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `audit-toolchain.commits.patch` | `wt-vk-canvas` | `ff1553421` | 20 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `desk-rights.patch` | `HEAD` | `907354848` | 1 |  |
| `overflow.commits.patch` | `wt-overflow-join` | `ff1553421` | 372 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.patch` | `wt-overflow-join` | `8970d1238` | 1 |  |
| `raw-wrap.commits.patch` | `wt-f32-literal` | `ff1553421` | 87 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `threads-s2.commits.patch` | `wt-asm-encoder` | `ff1553421` | 437 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `unpack.commits.patch` | `wt-final-asm` | `ff1553421` | 941 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-card.patch` | `wt-voyager-fast` | `d65c51f25` | 10 |  |
| `voyager-dark.commits.patch` | `wt-voyager-dark` | `ff1553421` | 257 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-load.commits.patch` | `wt-voyager-load` | `ff1553421` | 796 | commits of this lane not merged yet (their merge conflicts): `git am` |
