"""Local revm with a bounded number of in-flight requests, strict integer verification and ordered commits."""
from pathlib import Path
import sys,os,threading,time,struct,json,hashlib,csv,queue,subprocess as sp
from collections import Counter
from tokenizers import Tokenizer
from . import draft,packed
from .session import Session,Mismatch,check
import numpy as np
clock=time.perf_counter
here=Path(__file__).resolve().parent
def sha(f):
 h=hashlib.sha256()
 with open(f,'rb') as stream:
  for part in iter(lambda:stream.read(1<<23),b''):h.update(part)
 return h.hexdigest()
def compact_state(a):
 check(a.min()>=-2147483648 and a.max()<2147483648,'32-bit residual bound')
 return a.astype('>i4').tobytes()
class Engine:
 def __init__(self,path,workers=3,binary=False):
  self.binary=binary
  self.path=Path(path)
  f=self.path/'runtime.bin';cfg=json.load(open(self.path/'audit.json'))
  self.fast='kernels' in cfg
  self.digest=sha(f)
  check(self.digest==(self.path/'runtime.sha256').read_text().strip(),'image checksum')
  if binary:check(self.digest=='da6b65ba92b300d90cca33e641ef811900123cb2ed0b69e713e8d8f51fc6adeb','selected model')
  self.tok=Tokenizer.from_file(str(here/'tok.json'));self.eos=self.tok.token_to_id('<|eos|>')
  check(binary and self.fast, 'verified local runtime only')
  packed.load(f)
  self.vm=sp.Popen([str(here/'b3evm-par'),str(f),str(cfg['driver'])]+(['--local-pipe'] if binary else []),env={'VM_WORKERS':str(workers)},stdin=sp.PIPE,stdout=sp.PIPE)
  hello=json.loads(self.vm.stdout.readline());assert hello['contracts']==cfg['driver']+1
  self.addr=hello['driver']
  self.answers=queue.Queue()
  def collect():
   try:
    if binary:
     while True:
      h=self.vm.stdout.read(40)
      if not h:break
      i,g,u,ok,n=struct.unpack('>QQQQQ',h)
      check(n<=16777216,'response size')
      b=self.vm.stdout.read(n)
      check(len(b)==n,'response length')
      r=dict(id=i,gasUsed=g,evmUs=u,jsonrpc='2.0')
      if ok:r['result']=b
      else:r['error']='EVM failure'
      self.answers.put((clock(),r))
    else:
     for b in self.vm.stdout:self.answers.put((clock(),json.loads(b)))
   finally:self.answers.put((clock(),None))
  threading.Thread(target=collect,daemon=True).start()
  self.i=0
 def stop(self):
  self.vm.stdin.close()
  try:self.vm.wait(timeout=4)
  except sp.TimeoutExpired:self.vm.terminate();self.vm.wait()
 def request(self,raw,cap):
  self.i+=1
  if self.binary:
   self.vm.stdin.write(struct.pack('>QQQ',self.i,cap,len(raw)))
   self.vm.stdin.write(raw);self.vm.stdin.flush()
   return self.i,24+len(raw)
  head=b'{"jsonrpc":"2.0","method":"eth_call","id":%d,"params":[{"to":"%s","gas":"%s","data":"0x'%(self.i,self.addr.encode(),hex(cap).encode())
  msg=head+raw.hex().encode()+b'"},"latest"]}\n'
  self.vm.stdin.write(msg);self.vm.stdin.flush()
  return self.i,len(msg)
# Jobs are sets of (position,layer) cells. The wire encoder merges contiguous runs sharing the same history.
def groups(cells):
 layers=[[] for _ in range(8)]
 for t,l in cells:layers[l].append(t)
 groups=[]
 for l,ps in enumerate(layers):
  runs=[]
  for p in sorted(ps):
   if runs and p==runs[-1][1]:runs[-1][1]+=1
   else:runs.append([p,p+1])
  for p,end in runs:
   for g in groups:
    if g[:2]==[p,end] and g[3]==l:
     g[3]+=1;break
   else:groups.append([p,end,l,l+1])
 return groups
def predict_gas(p,l,need,widths):
 if l==7 and not need:return 2.45
 return 5.31+.05138*p+.003976*widths[l]+(9.02 if need and l==7 else 0)
def encode(job,meta,kv,need,fast=True):
 out=bytearray(struct.pack('>H',max(t for t,l in job)+1) if fast else b'')
 wanted=bytearray()
 for p,end,a,b in groups(job):
  out+=struct.pack('>HHBBB',meta[p][0],p,a,b,2*(end-p-1)+int(need))
  for j in range(p,end):
   tok,y,rows,states,_=meta[j]
   if j!=p:out+=struct.pack('>H',tok)
   if a:out+=compact_state(states[a]) if fast else draft.residual(states[a])
   wanted+=(y if b==8 and need else 65535).to_bytes(32,'big')
   if b<8:wanted+=draft.residual(states[b])
   wanted+=b''.join(rows[a:b])
  for l in range(a,b-int(fast and not need and b==8)):out+=memoryview(kv[l])[:p*2048]
 return out,wanted
def verify(expected,actual):
 check(expected==actual,'coordinator return data')
