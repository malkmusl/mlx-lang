from ed import Doc
d = Doc('SMART-RUNTIME.md')
d.rep("""  (256 MiB of them at most), and only a free past that bound is an""",
"""  (64 MiB of them, or 2 MiB a thread), and only a free past that bound is an""")
d.save()
i = Doc('SMART-INTERFACE.md')
i.rep("""`interrupted` (**an event the process can take now, brought to its event thread where it is sent**: kill, interrupt, terminate, a stop, a claimed event's upcall, a signal of the Linux view;""",
"""`interrupted` (**an event the process can take now, brought to its event thread where it is sent, or pending when the call is made**: kill, interrupt, terminate, a stop, a claimed event's upcall, a signal of the Linux view;""")
i.save()
