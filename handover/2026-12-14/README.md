# Work in progress, saved as patches (2026-12-14)

Nothing here is applied to the tree, and none of it is verified. Each
patch is the state of a piece of work when it was stopped.

| File | What | Against | State |
|---|---|---|---|
| room.patch, then programs.patch | eleven desktop programs draw their canvas on the card through our driver; the kernel's arena 96 MiB | 05d25d8e1 | delivered by its author, the check of it was not finished |
| wf6-canvas.worktree.patch | the same work's tree with what its checker had changed | 05d25d8e1 | unfinished |
| stats.patch | the card's work record after /devices/gpuN's 136 bytes, std.gpucard, vkinfo's line | 05d25d8e1 | delivered by its author, not checked |
| wf6-pulsar.worktree.patch | stats.patch and Pulsar's GPU tab on it (gpu-tab-en.png, gpu-tab-de.png) | 05d25d8e1 | the tab's tests unfinished |
| wf7-boot.worktree.patch | the card's engines start without a digit, after the boot screen, no log on the screen (native call, init's part) | 6ec718017 | tests unfinished |
| wf7-direct.worktree.patch | the compositor's frames written into the picture on the card (no readback) | 6ec718017 | unfinished |
| bootstrap.patch | the Zig stage 0 compiler (mlx0) taught the language the compiler's sources use | 7089e95b0 | first round; ./mlx build bootstrap still fails. progress.md says where it stands, survey.md what is left |

6ec718017 and 7089e95b0 have the same tree. Apply with
`git apply --3way FILE` on a branch of its own, build, and run the
checks before anything goes further.

Not begun beyond its design: klogsave following the kernel log and the
compositor logs onto the brixfs volumes (compositor.NAME.log beside
boot.log, the boot before's kept, appended and synced every two seconds).
