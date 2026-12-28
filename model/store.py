"""Portable archive. Decode once to normal EVM pages. Never decode an entropy stream within a token."""
from pathlib import Path
import json,hashlib,struct,sys,lzma,os
import numpy as np
if __package__:
 from .codec import decode
 from .client import draft as d
else:
 from codec import decode
 from client import draft as d
def take(f,cap=128<<20):
 n=struct.unpack('>I',f.read(4))[0]
 assert 0<n<=cap
 b=f.read(n);assert len(b)==n
 return b
def record(i,b):return struct.pack('>IH',i,len(b))+b
def fullmatrix(q,m,h,p):
 s=q.sum(1,dtype='i8')
 z=np.empty((len(q),q.shape[1]+h),'u1')
 z[:,:h]=((s<<p)|m.astype('i8')).astype('>i8').view('u1').reshape(-1,8)[:,8-h:]
 z[:,d.index(q.shape[1])-5+h]=q.view('u1')^128
 return z
def hfile(p):
 h=hashlib.sha256()
 with open(p,'rb') as f:
  while b:=f.read(4<<20):h.update(b)
 return h.hexdigest()
def restore(path,out):
 if not __debug__:raise RuntimeError('Run without -O')
 if not path.is_file() or path.stat().st_size!=1064481567 or hfile(path)!='d6ccee4945e7071d11aff881841c91dd4994fa3b38760bb1d5d44a3a1723421e':
  raise ValueError('Expected the exact A10.spz archive')
 out.mkdir(exist_ok=False)
 with path.open('rb') as f,(out/'runtime.bin').open('xb') as rt:
  assert f.read(5)==b'A10L1'
  desc=json.loads(take(f));meta=desc['audit']
  src=lzma.decompress(take(f))
  directory=src[struct.unpack_from('>H',src,4)[0]+13:][:8192]
  rt.write(src)
  for i in range(0,1024,64):
   mm=np.frombuffer(lzma.decompress(take(f)),'>u4')
   a,b=list(decode(take(f))),list(decode(take(f)))
   assert len(a)==len(b)==64
   ptr=0
   for k,(up,dn) in enumerate(zip(a,b)):
    num,n,kind,u,count=struct.unpack_from('>HHBBH',directory,(i+k)*8)
    assert up.shape==(n,512) and dn.shape==(512,n)
    for q,h,p in ((up,4,18),(dn,4+(count>>15),22 if count>>15 else 16)):
     m=mm[ptr:ptr+len(q)];ptr+=len(q)
     x=fullmatrix(q,m,h,p);per=24575//x.shape[1]
     for j in range(0,len(x),per):
      rt.write(record(num,b'\0'+x[j:j+per].tobytes()));num+=1
   assert ptr==len(mm)
  rt.write(take(f))
  with (out/'archive.pages').open('xb') as s:
   while b:=f.read(4<<20):s.write(b)
 assert hfile(out/'runtime.bin')==meta['runtime'] and hfile(out/'archive.pages')==desc['append']
 (out/'runtime.sha256').write_text(meta['runtime'])
 (out/'audit.json').write_text(json.dumps(meta,indent=1))
 (out/'cost.json').write_text(json.dumps(desc['cost'],indent=2))
 if meta['runtime']!='da6b65ba92b300d90cca33e641ef811900123cb2ed0b69e713e8d8f51fc6adeb' or hfile(out/'audit.json')!='2db2686828b8d59479d6995031b3a1987ec17f7354ed24c10bfcbc426306dbc6':
  raise RuntimeError('Unexpected image')
 print('verified',meta['runtime'],desc['append'])
if __name__=='__main__':
 if len(sys.argv)!=4 or sys.argv[1]!='unpack':raise SystemExit('Use python3 store.py unpack /path/to/A10.spz /new/runtime-folder')
 restore(Path(sys.argv[2]),Path(sys.argv[3]))
