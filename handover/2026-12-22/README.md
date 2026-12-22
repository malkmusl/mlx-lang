# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (22:41 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `cc-hunt.commits.patch` | `wt-cc-hunt` | `c2e72b887` | 317 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `gates-g4a.commits.patch` | `wt-gates-g4a` | `c2e72b887` | 140 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `items.patch` | `wt-items` | `00f77f1aa` | 3 | open items: the launcher lists only apps that can start (TLS intermediates and the crash report's build id are committed) |
| `priv.commits.patch` | `wt-priv` | `c2e72b887` | 29 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `priv.patch` | `wt-priv` | `e73eb4038` | 3 |  |
| `threads-kernel.patch` | `wt-threads-kernel` | `a3397ff0b` | 2 | Smart Threads step 18 (K3): the part not yet committed |
| `unpack.patch` | `wt-unpack` | `c43788899` | 2 | brixOS: packed boot-archive files unpacked piece by piece |
| `voyager-card.commits.patch` | `wt-voyager-fast` | `c2e72b887` | 20 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-card.patch` | `wt-voyager-fast` | `0fe43f3fb` | 10 |  |
