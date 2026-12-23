# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (02:36 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `audit-toolchain.patch` | `HEAD` | `a80644d8d` | 4 | audit fixes in mlxlibc, mlxlibcpp and mlx-ld, the one being built |
| `cc-hunt.commits.patch` | `wt-cc-hunt` | `129532072` | 324 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `desk-rights.commits.patch` | `wt-desk-rights` | `129532072` | 69 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `gates-g4a.commits.patch` | `wt-gates-g4a` | `129532072` | 140 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `ld-memory.commits.patch` | `wt-ld-memory` | `129532072` | 411 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.commits.patch` | `wt-overflow` | `129532072` | 53 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `raw-wrap.commits.patch` | `wt-raw-wrap` | `129532072` | 229 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `raw-wrap.patch` | `wt-raw-wrap` | `29e05fbe9` | 163 |  |
| `voyager-card.commits.patch` | `wt-voyager-fast` | `129532072` | 412 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-card.patch` | `wt-voyager-fast` | `383a8b18a` | 29 |  |
| `voyager-dark.commits.patch` | `wt-voyager-dark` | `129532072` | 481 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-dark.patch` | `wt-voyager-dark` | `870012d4d` | 12 |  |
| `voyager-load.commits.patch` | `wt-voyager-load` | `129532072` | 511 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-load.patch` | `wt-voyager-load` | `1fef23421` | 23 |  |
