from ed import Doc
d = Doc('SMART-RUNTIME.md')
d.rep("""   processor in T. Each is sent `Vector.FLUSH`, **after the lock is
   released**: at the end of `brix_trap`, where this processor waits for
   the item anyway when its thread is held (below). The item notes that
   the interrupts went; a completion in place (below), which cannot wait
   for that, sends what is missing.""",
"""   processor in T. Each is sent `Vector.FLUSH`, **after the lock is
   released**: `smp.unlock` sends what this processor has noted to send,
   right after it let the lock go, so every way out of the kernel comes
   by it (the end of `brix_trap`, where the processor waits for the item
   anyway when its thread is held; the idle loop before its halt). They
   cannot be left to the other processors' next entry: one that runs a
   thread in user mode ends its time slices without the lock while
   nothing waits (`trap.mlx:108-112`) and would not answer. The item
   notes that the interrupts went; a completion in place (below), which
   cannot wait for that, sends what is missing.""")
d.save()
