"""Candidate states only. Only EVM re-execution can authorize output."""
import numpy as np,struct,math,mmap
from functools import lru_cache
def load(path):
    global blob,pages,table,exp,token,pos,gain,head,layers
    with open(path,'rb') as f:blob=mmap.mmap(f.fileno(),0,access=mmap.ACCESS_READ)
    pages=[];o=0
    while o<len(blob):
        i,n=struct.unpack_from('>IH',blob,o)
        assert i==len(pages)
        pages.append(memoryview(blob)[o+7:o+6+n]);o+=6+n
    table=b''.join(pages[2:195])
    data=np.frombuffer(table[:-1024],'>i2').astype('i8').reshape(-1,512)
    token,pos,gain=data[:4096],data[4096:4608],data[4608:]
    exp=np.frombuffer(table[-1024:],'>u4').astype('i8')
    head=matrix(571,88,512)
    layers=[(matrix(i,33,512),matrix(i+33,11,512),matrix(i+44,3,512)) for i in range(195,571,47)]
    expert.cache_clear()
@lru_cache(None)
def index(n):
    c=np.arange(n)
    return np.where(c//32<n//32,c//32*32+4*(7-c%8)+c%32//8,c//8*8+7-c%8)+5
def matrix(start,num,n):
    a=np.frombuffer(b''.join(pages[start:start+num]),'u1').reshape(-1,n+5)
    m=(a[:,:5].astype('i8')@np.array([1<<32,1<<24,1<<16,256,1]))%4194304
    w=np.ascontiguousarray(a[:,index(n)]^128).view('i1')
    return w,m
@lru_cache(96)
def expert(i):
    s,w,u,d=struct.unpack_from('>HHHH',pages[1],8*i)
    return matrix(s,u,512),matrix(s+u,d,w)
import ctypes as ct
from pathlib import Path
dot=ct.CDLL(str(Path(__file__).with_name("dot.dylib"))).dot16
dot.argtypes=[ct.c_int,ct.c_int,ct.c_void_p,ct.c_void_p,ct.c_void_p]
dot.restype=None
def mv(x,W):
    w,m=W
    rows,n=w.shape
    assert x.shape==(n,) and w.dtype==np.int8 and w.flags.c_contiguous and n%8==0
    a=np.ascontiguousarray(x,dtype=np.int16)
    if not np.array_equal(a,x):
        y=np.einsum('ij,j->i',w,x,dtype='i8')
    else:
        y=np.empty(rows,'i8')
        dot(rows,n,w.ctypes.data,a.ctypes.data,y.ctypes.data)
    return (y*m+(1<<23))>>24
def norm(x,g):
    a=x*g;r=max(1,math.isqrt(int(x@x)//512))
    return np.clip(np.sign(a)*(abs(a)//r),-32768,32767)
def soft(z):
    d=((np.max(z,axis=-1,keepdims=True)-z)*369)>>10
    return exp[d&255]>>np.minimum(62,d>>8)
def packed(k,v):
    a=k.reshape(8,4,4,4).swapaxes(-1,-2)
    b=v.reshape(8,4,2,8).swapaxes(-1,-2)[:,:,::-1,::-1]
    return (a+32768).astype('>u2').tobytes()+(b+32768).astype('>u2').tobytes()
def residual(h):
    a=np.empty((len(h),4),dtype='>i8')
    a[:,:3]=np.right_shift(h,63)[:,None]
    a[:,3]=h
    return a.tobytes()
class Predictor:
    def __init__(self):
        self.mem=np.empty((8,2,512,8,64),dtype='i8')
    def step(self,x,p,need,cuts):
        h=token[x]+pos[p]
        self.widths=[]
        kv=[];states={0:b''}
        for l,(qkv,out,router) in enumerate(layers):
            g=norm(h,gain[2*l])
            q,k,v=np.clip(mv(g,qkv),-32768,32767).reshape(3,8,64)
            kv.append(packed(k,v))
            K,V=self.mem[l]
            K[p]=k;V[p]=v
            if l==7 and not need:break
            z=np.einsum('hd,phd->hp',q,K[:p+1])
            e=soft((z+4096)>>13)
            a=(e<<16)//e.sum(axis=1,keepdims=True)
            h=h+mv(np.clip((np.einsum('hp,phd->hd',a,V[:p+1])>>16).reshape(512),-32768,32767),out)
            g=norm(h,gain[2*l+1]);z=mv(g,router)
            j=int(z.argmax());gate=(1<<32)//int(soft(z).sum())
            up,dn=expert(128*l+j)
            self.widths.append(len(up[1]))
            h=h+((mv(np.clip(mv(g,up),0,32767),dn)*gate)>>16)
            if l+1 in cuts:states[l+1]=h.copy()
        y=int(mv(norm(h,gain[16]),head).argmax()) if need else 65535
        return y,kv,states
