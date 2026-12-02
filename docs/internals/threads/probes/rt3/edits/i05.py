from ed import Doc
d = Doc('SMART-INTERFACE.md')
d.rep("""compiler, **O** Observatory, **N** Nebula, **X1** Linux compatibility.""",
"""compiler, **O** Observatory, **N** Nebula, **X0** raw threads for C and
C++ (mlxlibc), **X1** Linux compatibility.""")
d.save()
