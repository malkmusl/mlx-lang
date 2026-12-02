p='SMART-THREADS.md'
t=open(p).read()
bad=0
def R(a,b,count=1):
    global t,bad
    n=t.count(a)
    if n!=count:
        print('MISMATCH',n,'x:',a[:70].replace('\n','/')); bad+=1; return
    t=t.replace(a,b)
R('''All four are in this folder. **How to read it**: section 1 (three
pages), the step table of 4.1, section 5 and section 6 are what the
owner approves (about twenty-five minutes); 2 and 3 are the rules and
the interfaces; 4.2 to 4.5 are what the engineers build from.''','''All four are in this folder. **How to read it.** The owner: section 1
(three pages), the step table of 4.1, sections 5 and 6: about half an
hour. An hour takes in the rules (2), the ground rules (4.0) and phase
A (4.2) as well. Section 3 is reference (the calls, the API, what was
decided between the designs); 4.3 to 4.5 are read step by step by who
builds them; 4.6 and 4.7 say where each critic's finding went.''')
R('''the start stack fails with `no_memory`, and `system_info` has more
words. Nothing else: no change of results, addresses or output.''','''the start stack fails with `no_memory`, the limits of 256 regions and
32 memory objects rise, and `system_info` has more words. Nothing
else is intended; the three checks of 4.0 exist to catch what was
not.''')
R('''byte-identical. Large.

**22. L6b with S2b: Safe Threads.**''','''byte-identical. *Files*: `sema/blocks.mlx`, `sema/thread_table.mlx`,
`ir/lowering/blocks.mlx`, `ir/thread_check.mlx`, `ir/function_dce.mlx`
and `driver/pipeline.mlx` (where the check runs and how its errors
are reported), `std/src/task.mlx` and `task/` (new). Large.

**22. L6b with S2b: Safe Threads.**''')
open(p,'w').write(t)
print('bad',bad)
# table sanity
import re
lines=t.split('\n'); cols=None; start=None
for n,l in enumerate(lines,1):
    if l.startswith('|'):
        c=len(re.findall(r'(?<!\\)\|',l))
        if cols is None: cols=c; start=n
        elif c!=cols: print('table column mismatch at line',n,'expected',cols,'got',c,':',l[:60])
    else: cols=None
