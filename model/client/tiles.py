"""Plan vertical tiles of adjacent positions before packing the remaining work."""
from .coord import groups,predict_gas,check
def tiles(lo,hi,need,cap,meta,policy='vertical'):
 limit=cap/1e6
 def price(p,l):return predict_gas(p,l,need,meta[p][4])
 def weight(p,q,l):
  cnt=q-p
  cost=sum(price(t,l) for t in range(p,q))
  live=l!=7 or need
  if live:cost-=.0312*((cnt-1)*p+cnt*(cnt-1)/2)
  # Gas envelope includes packed residual input, calldata, memory expansion and per-position overhead.
  return cost+cnt*(.197 if not l else .14)+.025, 5+cnt*(2+2048*int(l>0))+p*2048*live
 def fits(cost,size):return max(cost+.68,.021+size*.00004)<limit
 chunks=[]
 for l in range(8):
  p=lo
  while p<hi:
   q=p+1
   while q<hi and fits(*weight(p,q+1,l)):q+=1
   gas,size=weight(p,q,l)
   chunks.append((gas,size,p,q,l));p=q
 # Pack large tiles first, preferring coalescing of adjacent layers of the same height.
 blocks=[]
 for gas,size,p,q,l in sorted(chunks,reverse=True):
  scores=[(any((p,q,l+d) in z[2] for d in (-1,1)),z[0],-i) for i,z in enumerate(blocks) if fits(z[0]+gas,z[1]+size)]
  if scores:b=blocks[-max(scores)[2]]
  else:b=[0,0,[]];blocks.append(b)
  b[0]+=gas;b[1]+=size;b[2].append((p,q,l))
 for _,_,parts in sorted(blocks,key=lambda b:(min(s[0] for s in b[2]),max(s[1] for s in b[2]))):
  yield [(t,l) for p,q,l in parts for t in range(p,q)]
