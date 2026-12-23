# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (12:21 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `audit-kernel.commits.patch` | `wt-asm` | `9e5fc361e` | 325 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `audit-kernel.patch` | `wt-asm` | `48a63b0da` | 2 | audit fixes in the kernel, the one being built |
| `audit-toolchain.commits.patch` | `wt-vk-canvas` | `9e5fc361e` | 20 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `cc-hunt.commits.patch` | `wt-cc-hunt` | `9e5fc361e` | 200 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `desk-rights.commits.patch` | `wt-vk-driver` | `9e5fc361e` | 74 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.commits.patch` | `wt-overflow-join` | `9e5fc361e` | 328 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.patch` | `wt-overflow-join` | `60322fb35` | 19 |  |
| `raw-wrap.commits.patch` | `wt-f32-literal` | `9e5fc361e` | 86 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `threads-s2.commits.patch` | `wt-asm-encoder` | `9e5fc361e` | 269 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `threads-s2.patch` | `wt-asm-encoder` | `39793eaee` | 2 | Smart Threads step 19 (S2), head start |
| `voyager-card.patch` | `wt-voyager-fast` | `d65c51f25` | 10 |  |
| `voyager-dark.commits.patch` | `wt-voyager-dark` | `9e5fc361e` | 211 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-dark.patch` | `wt-voyager-dark` | `14add2069` | 4 |  |
| `voyager-load.commits.patch` | `wt-voyager-load` | `9e5fc361e` | 200 | commits of this lane not merged yet (their merge conflicts): `git am` |
