p='SMART-THREADS.md'
t=open(p).read()
bad=0
def R(a,b,count=1):
    global t,bad
    n=t.count(a)
    if n!=count:
        print('MISMATCH',n,'x:',a[:70].replace('\n','/')); bad+=1; return
    t=t.replace(a,b)
R('''    lastCpu: usize
    cpuTime: usize
    // K2 adds:''','''    lastCpu: usize
    cpuTime: usize
    userCycles: usize             // step 1's count, now a thread's
    // K2 adds:''')
R('''`Process` loses those ten fields and its `running`/`blocked` states''','''`Process` loses those fields and its `running`/`blocked` states''')
R('''taken waits in the kernel where it spun (with one thread that is its
  own lock taken again from an upcall: it hung before and hangs now);''','''taken waits in the kernel where it spun (with one thread a taken
  lock can only be its own, taken again from an upcall: it spun for
  ever before and waits for ever now);''')
R('''(c) Accept (a) but without the always-on counters |''','''(c) Accept (a) but with the counters in a measuring build of the kernel only: no clock reads on a normal system, and Observatory cannot show how long the lock is held there |''')
open(p,'w').write(t)
print('bad',bad)
