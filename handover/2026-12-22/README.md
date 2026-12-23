# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (11:50 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `audit-kernel.commits.patch` | `wt-asm` | `743e58fe8` | 284 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `audit-kernel.patch` | `wt-asm` | `266034f4b` | 1 | audit fixes in the kernel, the one being built |
| `audit-toolchain.commits.patch` | `wt-vk-canvas` | `743e58fe8` | 18 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `cc-hunt.commits.patch` | `wt-cc-hunt` | `743e58fe8` | 200 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `desk-rights.commits.patch` | `wt-vk-driver` | `743e58fe8` | 59 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `desk-rights.patch` | `wt-vk-driver` | `30e86b1f4` | 3 |  |
| `overflow.commits.patch` | `wt-overflow-join` | `743e58fe8` | 312 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.patch` | `wt-overflow-join` | `ba3d843e1` | 6 |  |
| `raw-wrap.commits.patch` | `wt-f32-literal` | `743e58fe8` | 21 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `raw-wrap.patch` | `wt-f32-literal` | `23452b344` | 3 |  |
| `threads-s2.commits.patch` | `wt-asm-encoder` | `743e58fe8` | 247 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `threads-s2.patch` | `wt-asm-encoder` | `74e195e8f` | 15 | Smart Threads step 19 (S2), head start |
| `voyager-card.patch` | `wt-voyager-fast` | `d65c51f25` | 10 |  |
| `voyager-dark.commits.patch` | `wt-voyager-dark` | `743e58fe8` | 211 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-dark.patch` | `wt-voyager-dark` | `14add2069` | 3 |  |
