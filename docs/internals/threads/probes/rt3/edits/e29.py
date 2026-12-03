from ed import Doc
d = Doc('SMART-RUNTIME.md')
d.rep("""whose entries are slab records of the spawner.) So
the main or UI thread never takes a lock to spawn. A worker takes its own""",
"""whose entries are slab records of the spawner.) A spawn on the main or
UI thread takes no lock while a worker is searching, and the parked
stack's word otherwise. A worker takes its own""")
d.save()
