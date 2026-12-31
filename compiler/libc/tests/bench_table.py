#!/usr/bin/env python3
# bench_table.py OURS GLIBC [LIMIT]: rows ns ours, glibc, ratio; only those above LIMIT
import sys,math
def r(p): return {tuple(l.split('\t')[:2]):float(l.split('\t')[2]) for l in open(p) if l.count('\t')==2}
x,y=r(sys.argv[1]),r(sys.argv[2]); lim=float(sys.argv[3]) if len(sys.argv)>3 else 0
rs=[]
for k in x:
    if k not in y: continue
    q=x[k]/max(y[k],1e-3); rs.append(q)
    if q>=lim: print('%-22s %8s %12.2f %12.2f  x%.2f'%(k[0],k[1] if k[1]!='0' else '',x[k],y[k],q))
print('rows %d, above 1.3x: %d, geomean %.2f'%(len(rs),sum(q>1.3 for q in rs),math.exp(sum(map(math.log,rs))/len(rs))))
