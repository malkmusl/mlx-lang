# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (23:17 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `audit-user.commits.patch` | `wt-audit-user` | `2252ac687` | 52 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `cc-hunt.commits.patch` | `wt-cc-hunt` | `2252ac687` | 320 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `gates-g4a.commits.patch` | `wt-gates-g4a` | `2252ac687` | 140 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `threads-kernel.patch` | `wt-threads-kernel` | `9db5e7aca` | 12 | Smart Threads step 18 (K3): the part not yet committed |
| `unpack.commits.patch` | `wt-unpack` | `2252ac687` | 6 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-card.commits.patch` | `wt-voyager-fast` | `2252ac687` | 42 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-card.patch` | `wt-voyager-fast` | `b6332a6f8` | 14 |  |
