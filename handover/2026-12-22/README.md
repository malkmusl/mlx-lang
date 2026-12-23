# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (13:59 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `asm-crypto.commits.patch` | `wt-asm-crypto` | `a19526bbb` | 970 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `asm-review.commits.patch` | `wt-asm-review` | `a19526bbb` | 968 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `audit-kernel.commits.patch` | `wt-asm` | `a19526bbb` | 427 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `audit-toolchain.commits.patch` | `wt-vk-canvas` | `a19526bbb` | 20 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `desk-rights.commits.patch` | `wt-vk-driver` | `a19526bbb` | 74 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.commits.patch` | `wt-overflow-join` | `a19526bbb` | 372 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.patch` | `wt-overflow-join` | `8970d1238` | 1 |  |
| `raw-wrap.commits.patch` | `wt-f32-literal` | `a19526bbb` | 87 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `threads-s2.commits.patch` | `wt-asm-encoder` | `a19526bbb` | 427 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `threads-s2.patch` | `wt-asm-encoder` | `6fea1b0b4` | 9 | Smart Threads step 19 (S2), head start |
| `unpack.commits.patch` | `wt-final-asm` | `a19526bbb` | 941 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-card.patch` | `wt-voyager-fast` | `d65c51f25` | 10 |  |
| `voyager-dark.commits.patch` | `wt-voyager-dark` | `a19526bbb` | 251 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-dark.patch` | `wt-voyager-dark` | `36828c190` | 6 |  |
| `voyager-load.commits.patch` | `wt-voyager-load` | `a19526bbb` | 756 | commits of this lane not merged yet (their merge conflicts): `git am` |
