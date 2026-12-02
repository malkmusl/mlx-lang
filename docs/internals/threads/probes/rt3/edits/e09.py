from ed import Doc
d = Doc('SMART-RUNTIME.md')
d.rep("""   itself** (2.5): when `active - blocked` is below the target and the
   pool's bound or grant has room, it starts a worker, counted active and
   searching before `thread_create` so that two pushes do not start two.
   When none can be had (`too_many`, the grant used up) and **no worker
   is running a task** (`active - blocked` is 0), the pusher claims the
   task it just pushed and runs it inline, at the spawn. When a worker
   is running one, the task stays queued: that worker looks when its
   task ends.""",
"""   itself** (2.5): when `active - blocked` is below the target and the
   pool's bound or grant has room, it starts a worker. The start is made
   with the stack's word held over the one `thread_create`, and the new
   worker is counted active and searching only when it exists: two pushes
   do not start two, and no push relies on a start that may still fail (a
   push that finds the word held waits for it, a `bounded` wait, and then
   sees a searcher or tries for itself).
   When none can be had (`too_many`, the grant used up) and **no worker
   is running a task** (`active - blocked` is 0), the pusher claims the
   task it just pushed and runs it inline, at the spawn. When a worker
   is running one, the task stays queued: that worker looks when its
   task ends.""")
d.save()
