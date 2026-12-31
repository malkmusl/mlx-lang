# branch_chain.py COUNT same|other: a function of COUNT branches in a row,
# each choosing one of two sums (all on one condition, or each on its
# own), as the text mlx-fx reads: a pass must thread the first (the
# answer is known after the first branch) and come to an end on both.
import sys
n=int(sys.argv[1]); kind=sys.argv[2]
o=["func @chain sysv (int, int) -> (int) {","b0: ; entry","  v0: i64 = param int 0","  v1: i64 = param int 1"]
v=2; b=0; cur="v1"; live=[]
for i in range(n):
    c="v0"
    if kind=="other":
        o.append("  v%d: i64 = const %d"%(v,i*7+1)); o.append("  v%d: i64 = icmp.lt v0, v%d"%(v+1,v)); c="v%d"%(v+1); v+=2
    o.append("  brif %s, b%d, b%d"%(c,b+1,b+2))
    o+=["b%d:"%(b+1),"  v%d: i64 = add %s, v0"%(v,cur),"  br b%d"%(b+3),"b%d:"%(b+2),"  v%d: i64 = sub %s, v0"%(v+1,cur),"  br b%d"%(b+3),"b%d:"%(b+3),"  v%d: i64 = phi [b%d: v%d] [b%d: v%d]"%(v+2,b+1,v,b+2,v+1)]
    cur="v%d"%(v+2); v+=3; b+=3
o+=["  ret "+cur,"}"]
print("\n".join(o))
