from ed import Doc
d = Doc('SMART-RUNTIME.md')
d.rep("""**What the pool promises about queued work:** *while a task is queued, a worker is looking for work, or a
worker runs a task and will look when it ends, or a wake or a start of a
worker is on its way, or the task was run inline at its spawn.* It is""",
"""**What the pool promises about queued work:** *while a task is queued, a
worker is looking for work, or a worker runs a task and will look when
it ends, or a wake or a start of a worker is on its way, or the task was
run inline at its spawn.* It is""")
d.rep("""  (WORK: a push set it; a worker clears it in step 1 of its park, before
  its second look, so a set bit can be stale and a clear one cannot hide
  a task).""",
"""  (WORK: a push sets it; a worker clears it in step 1 of its park, before
  its second look, and sets it again when that look finds a task; so a
  set bit can be stale, which costs a spare that finds nothing, and a
  clear one cannot hide a task).""")
d.save()
