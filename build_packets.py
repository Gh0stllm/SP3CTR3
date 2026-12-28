"""Rebuild the full five-part collection from the pinned A10 files. Never signs or broadcasts."""
from pathlib import Path
import mmap,sys,struct,hashlib,json,os
def digest(path):
 h=hashlib.sha256()
 with open(path,'rb') as f:
  while chunk:=f.read(1<<20):h.update(chunk)
 return h.hexdigest()
def layout(i):
 rows=[[i,i+5000],[i+10000,i+15000],[i+20000,i+25000],[i+30000],[38608+i,43608+i]]
 if i<3608:rows[3].append(35000+i)
 elif i<3614:rows[3].append(49014+i-3608)
 elif i>=4594:rows[3].append(48608+i-4594)
 return rows
if __name__=='__main__':
 if not __debug__:raise ValueError('enable assertions')
 a=Path(sys.argv[1]).resolve()
 os.chdir(Path(__file__).resolve().parent)
 src=Path('support');out=Path('local');out.mkdir(exist_ok=True)
 m=json.loads((src/'image.json').read_text())
 for f,prop in [(a/'runtime.bin','runtime'),(a/'archive.pages','archivePages'),(src/'driver.bin','driver'),(src/'sources.tar.xz','sources')]:
  if digest(f)!=m[prop]:raise ValueError("Unexpected bytes in "+str(f))
 bundle=(src/'sources.tar.xz').read_bytes()
 extras=[(src/'driver.bin').read_bytes()]+[b'\0'+bundle[i:i+24575] for i in range(0,len(bundle),24575)]
 assert len(extras)==6
 sup=b''.join(struct.pack('>IH',49014+i,len(x))+x for i,x in enumerate(extras))
 records=[];h=hashlib.sha256()
 for p in [a/'runtime.bin',a/'archive.pages',None]:
  if p:
   with p.open('rb') as f: data=mmap.mmap(f.fileno(),0,access=mmap.ACCESS_READ)
  else:data=sup
  h.update(data);i=0
  while i<len(data):
   k,n=struct.unpack_from('>IH',data,i)
   assert k==len(records) and 0<n<=24576
   records.append(memoryview(data)[i:i+6+n]);i+=6+n
  assert i==len(data)
 assert h.hexdigest()==m['sha256']=='5c6b4deece9227af42320389fa6d40c3bbe66e3a19b8ead3dcef160df21d9b13'
 ix=struct.unpack('>25001I',(src/'offsets.bin').read_bytes())
 seen=set()
 tmp=out/'parts.bin.tmp'
 with tmp.open('xb') as f:
  for i in range(5000):
   for p,row in enumerate(layout(i)):
    assert f.tell()==ix[5*i+p]
    for k in row:
     assert k not in seen
     seen.add(k);f.write(records[k])
  assert len(seen)==49020 and f.tell()==ix[-1]==m['encodedBytes']
 os.replace(tmp,out/'parts.bin')
 print("Verified all 49,020 records and assembled 25,000 packets.")
