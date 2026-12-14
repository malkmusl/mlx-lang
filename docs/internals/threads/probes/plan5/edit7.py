p='SMART-THREADS.md'
t=open(p).read()
bad=0
def R(a,b,count=1):
    global t,bad
    n=t.count(a)
    if n!=count:
        print('MISMATCH',n,'x:',a[:70].replace('\n','/')); bad+=1; return
    t=t.replace(a,b)
R('''compiles in safe code when three things hold: **the tiles lie by value
in one slice, a tile holds no pointer, and the filter reads nothing but
its own tile.** For the two shapes''','''compiles in safe code when three things hold: **the tiles lie by value
in one slice, a tile holds no plain pointer, and the filter reads only
its own tile** (beside copies of plain values and data that is frozen
or behind a lock). For the two shapes''')
R('''| read the parent's local data in a task (a string, a list, a slice), not even read-only (V12) | the data as the items of `parallel_*`; the read-only source of `parallel_map`; a copy; frozen data; an `RwLock` | step 27 |''','''| read the parent's data through a slice or a std container in a task (a string, an `ArrayList`), not even read-only (V12); a `const` plain value, an array included, can be read | the data as the items of `parallel_*`; the read-only source of `parallel_map`; a copy; frozen data; an `RwLock` | step 27 for what an owner holds (`owned.List`, `Box`); a plain slice: later |''')
R('''  that crosses must be an `owned` one. Step 27 removes the commonest
  case.''','''  that crosses must be an `owned` one. Step 27 lets tasks read what
  an owner holds; a plain slice of the parent stays out.''')
R('''| 27 | L12a | tasks read an owner's contents read-only (V12 lifted) |''','''| 27 | L12a | tasks read an owner's contents read-only (V12 lifted for owners) |''')
R('''**27. L12a: a task reads its parent's owned data** (V12 lifted; LANG
L12's first item).''','''**27. L12a: a task reads its parent's owned data** (V12 lifted for
what an owner holds; a plain LOCAL slice still does not cross; LANG
L12's first item).''')
R('''which cover buffers cut in pieces and filters that read neighbours without a new rule; lift V12 in step 27, after the pool runs.''','''which cover buffers cut in pieces and filters that read neighbours without a new rule; lift V12 for owners' contents in step 27, after the pool runs.''')
open(p,'w').write(t)
print('bad',bad)
