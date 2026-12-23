# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (12:52 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `audit-kernel.commits.patch` | `wt-asm` | `40b33338d` | 373 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `audit-toolchain.commits.patch` | `wt-vk-canvas` | `40b33338d` | 20 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `desk-rights.commits.patch` | `wt-vk-driver` | `40b33338d` | 74 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.commits.patch` | `wt-overflow-join` | `40b33338d` | 349 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.patch` | `wt-overflow-join` | `b3054b964` | 14 |  |
| `raw-wrap.commits.patch` | `wt-f32-literal` | `40b33338d` | 86 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `threads-s2.commits.patch` | `wt-asm-encoder` | `40b33338d` | 279 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `threads-s2.patch` | `wt-asm-encoder` | `ccc51d145` | 8 | Smart Threads step 19 (S2), head start |
| `unpack.commits.patch` | `wt-final` | `40b33338d` | 294 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `unpack.patch` | `wt-final` | `d871cc9b1` | 109 | brixOS: packed boot-archive files unpacked piece by piece |
| `voyager-card.patch` | `wt-voyager-fast` | `d65c51f25` | 10 |  |
| `voyager-dark.commits.patch` | `wt-voyager-dark` | `40b33338d` | 215 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-dark.patch` | `wt-voyager-dark` | `9359d1ada` | 2 |  |
