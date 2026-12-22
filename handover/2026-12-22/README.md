# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (16:30 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `audit-kernel.commits.patch` | `wt-audit-kernel` | `dea6dec13` | 59 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `audit-kernel.patch` | `wt-audit-kernel` | `0c0d23a75` | 3 | audit fixes in the kernel, the one being built |
| `items.patch` | `wt-items` | `e25c0cd8d` | 3 | open items: the launcher lists only apps that can start (TLS intermediates and the crash report's build id are committed) |
| `threads-kernel.patch` | `wt-threads-kernel` | `8048aecd4` | 22 | Smart Threads step 18 (K3): the part not yet committed |
| `threads-l3.commits.patch` | `wt-threads-l3` | `dea6dec13` | 6 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `threads-l3.patch` | `wt-threads-l3` | `1d91368b7` | 4 | Smart Threads step 16 (L3), head start |
| `threads-lang.patch` | `wt-threads-lang` | `8cb647e94` | 13 | Smart Threads step 14 (L0): what its review is changing |
