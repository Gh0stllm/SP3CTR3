"""Read the A10 integer state used for speculative dispatch."""
import numpy as np,struct,mmap,json
from pathlib import Path
from functools import lru_cache
from . import draft as d
def tables(x):
 ptr=np.frombuffer(x,dtype='>u4',count=4609).astype('i8')
 assert ptr[0]==4609*4 and ptr[-1]==len(x)-17408-1024
 t=np.empty((4608,512),'i8')
 for i,(a,b) in enumerate(zip(ptr,ptr[1:])):
  t[i]=np.frombuffer(x,'i1',512,a)
  q=np.frombuffer(x,'>i2',(b-a-512)//2,a+512).reshape(-1,2)
  if len(q):
   assert q[:,0].min()>=0 and q[:,0].max()<512 and not t[i,q[:,0]].any()
   t[i,q[:,0]]=q[:,1]
 return t.astype('>i2').tobytes()+x[ptr[-1]:]
def matrix(raw,n,h,p):
 a=np.frombuffer(raw,'u1').reshape(-1,n+h)
 info=np.zeros(len(a),'i8')
 for col in a[:,:h].T:info=(info<<8)|col
 m=info%2**p
 offset=1<<(8*h-p-1)
 sums=((info>>p)+offset)%(offset*2)-offset
 w=np.ascontiguousarray(a[:,d.index(n)-5+h]^128).view('i1')
 assert np.array_equal(w.sum(1),sums)
 return w,m
@lru_cache(96)
def expert(i):
 start,n,k,u,b=struct.unpack_from('>HHBBH',d.pages[1],8*i)
 h=4+(b>>15)
 rows=b&32767
 return matrix(b''.join(d.pages[start:start+u]),512,4,18),matrix(b''.join(d.pages[start+u:start+u+rows]),n,h,22 if h==5 else 16)
def load(path):
 cfg=json.loads((Path(path).parent/'audit.json').read_text())
 with open(path,'rb') as f:d.blob=mmap.mmap(f.fileno(),0,access=mmap.ACCESS_READ)
 d.pages=[];o=0
 while o<len(d.blob):
  i,n=struct.unpack_from('>IH',d.blob,o)
  assert i==len(d.pages) and 0<n<=24576
  d.pages.append(memoryview(d.blob)[o+7:o+6+n]);o+=n+6
 assert o==len(d.blob) and i==cfg['driver']
 start=cfg['shared']
 d.table=tables(b''.join(d.pages[2:start]))
 data=np.frombuffer(d.table[:-1024],'>i2').astype('i8').reshape(-1,512)
 d.token,d.pos,d.gain=data[:4096],data[4096:4608],data[4608:]
 d.exp=np.frombuffer(d.table[-1024:],'>u4').astype('i8')
 d.head=d.matrix(start+376,88,512)
 d.layers=[(d.matrix(i,33,512),d.matrix(i+33,11,512),d.matrix(i+44,3,512)) for i in range(start,start+376,47)]
 d.expert=expert;expert.cache_clear()
 return cfg
