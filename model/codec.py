"""Lossless external reconstruction. Recovery data is never read by the EVM inference path."""
import numpy as np,struct,zlib,ctypes as c
from pathlib import Path
lib=c.CDLL(str(Path(__file__).resolve().with_name('entropy.so')))
ptr=c.c_void_p
lib.encode.argtypes=[ptr,c.c_size_t,ptr,ptr]
lib.encode.restype=c.c_size_t
lib.decode.argtypes=[ptr,c.c_size_t,ptr,ptr,c.c_size_t]
import lzma
def codes(rows,cols,div):
 return np.minimum(47,((rows.astype('i4')[:,None]*cols[None,:]+div//2)//div)).astype('u1')
def decode(b):
 count,n=struct.unpack_from('>II',b)
 meta=lzma.decompress(b[8:8+n]);pos=8+n;pieces=[]
 for i in range(48):
  size=struct.unpack_from('>I',b,pos)[0];pos+=4
  if not size:pieces.append(np.empty(0,'i1'));continue
  z=struct.unpack_from('>I',b,pos)[0];pos+=4
  f=np.frombuffer(b,'>u2',256,pos);pos+=512
  assert 0<z<=500000000 and 0<f.min() and f.sum()==65536 and pos+size<=len(b)
  t=np.r_[0,f.cumsum()].astype('u4')
  out=np.empty(z,dtype='i1')
  assert lib.decode(b[pos:pos+size],size,t.ctypes.data,out.ctypes.data,z)==1
  pos+=size;pieces.append(out)
 assert pos==len(b)
 p=0;ptr=np.zeros(48,'i8')
 for i in range(count):
  h,w,d=struct.unpack_from('>IHH',meta,p);p+=8
  r=np.frombuffer(meta,'u1',h,p);p+=h
  a=np.frombuffer(meta,'u1',w,p);p+=w
  ctx=codes(r,a,d).ravel();idx=np.argsort(ctx,kind='stable')
  x=np.empty(len(ctx),'i1');off=0
  for j,n in enumerate(np.bincount(ctx,minlength=48)):
   if n:x[idx[off:off+n]]=pieces[j][ptr[j]:ptr[j]+n];off+=n;ptr[j]+=n
  assert off==h*w
  yield x.reshape(h,w)
 assert p==len(meta) and list(ptr)==[len(x) for x in pieces]
