p='SMART-THREADS.md'
t=open(p).read()
bad=0
def R(a,b,count=1):
    global t,bad
    n=t.count(a)
    if n!=count:
        print('MISMATCH',n,'x:',a[:70].replace('\n','/')); bad+=1; return
    t=t.replace(a,b)
R('''  under ptrace, or the processor's counter where the host has one).
  Each is run on HEAD and its numbers committed.''','''  under ptrace, or the processor's counter where the host has one).
  On brixOS the script reads step 1's system-wide word of user cycles
  with `sysinfo` before and after a workload, at `-smp 1` with nothing
  else running (`process_list`'s 64-byte record has no free word; a
  thread's own figure comes with step 11). Each is run on HEAD and its
  numbers committed.''')
R('''- **Single-threaded C programs**: `check_mlxlibc.sh` and
  `check_brix_libc.sh` unchanged; (S) for `libmlxc.so.1`'s changed
  paths. This is what the WebKit port's threads wait for. Medium.''','''- **Single-threaded C programs**: `check_mlxlibc.sh` and
  `check_brix_libc.sh` unchanged; what changes is `pthread_create`'s
  and the futex call's own code, which they do not reach. This is what
  the WebKit port's threads wait for. Medium.''')
R('''    Where a host has a counter, `--count` uses it.
  - Every S step, and X0.''','''    Where a host has a counter, `--count` uses it.
  - Every S step.''')
R('''(This replaces the runtime design's "128 slots kept for user 0", which protects nothing while a session's programs run as user 0.)''','''(These two replace the runtime design's "128 slots kept for user 0": that left every other user 128 slots in all at one processor and still let user 0's own programs fill the table.)''')
open(p,'w').write(t)
print('bad',bad)
