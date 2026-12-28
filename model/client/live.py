from .coord import *
from .tiles import tiles
class LiveTurn:
 def __init__(self,e,session,profile,delay=False,window=12,emit=None,cancel=None,mode="local",bandwidth=5000000):
  self.emit=emit;self.cancel=cancel;self.mode=mode;self.bandwidth=bandwidth;self.layout=(5,9,2,5)
  self.shown='';self.first_text=None;self.last_text=None;self.previous=0
  check(not delay and e.binary and mode=="local" and e.fast,"local EVM transport")
  self.e=e;self.s=session;self.profile=profile;self.delay=delay;self.window=window
  self.cap=64000000 if profile in ('PublicNode','dRPC') else 120000000
  self.log=[];self.flight={};self.active={};self.outcomes={};self.answers=[];self.new=[]
  self.accepted={};self.ready={};self.meta={};self.at=0
 def show(self,done=False):
  if not self.answers:return
  s=self.e.tok.decode(self.answers)
  for stop in ['User:', '\nAssistant:']:
   if stop in s:s=s.split(stop,1)[0]
  if not done:
   s=s.rstrip('\ufffd')
   for stop in ['User:', '\nAssistant:']:
    for i in range(len(stop)-1,0,-1):
     if s.endswith(stop[:i]):s=s[:-i];break
  s=s.strip()
  check(s.startswith(self.shown),'stream prefix')
  if len(s)>len(self.shown):
   now=clock()-self.start
   if self.first_text is None:self.first_text=now
   self.last_text=now
   if self.emit:self.emit(s[len(self.shown):],len(self.answers),len(self.log),now)
   self.shown=s
 def flush(self,wait=False):
  if self.cancel and self.cancel():raise InterruptedError('Stopped')
  now=clock()
  for k in list(self.active):
   job,want,due,rec=self.active[k]
   if k in self.outcomes and due<=now:
    t,r=self.outcomes.pop(k)
    self.active.pop(k)
    check(r['id']==k and r['jsonrpc']=='2.0','RPC ID')
    rec.update(gas=r.get('gasUsed',0),evm_ms=r.get('evmUs',0)/1000,success='result' in r,arrival=max(due,t)-self.start)
    if 'result' not in r:
     if not self.e.fast or len(job)<=1:raise RuntimeError(str(r)[:160])
     m=len(job)//2
     self.send(job[:m],rec['decode']);self.send(job[m:],rec['decode']);return
    check(0<r['gasUsed']<=self.cap,'cap')
    verify(want,r['result'] if self.e.binary else bytes.fromhex(r['result'][2:]))
    for t0,l in job:
     check(not self.accepted.get(t0,0)&1<<l,'duplicate layer')
     self.accepted[t0]=self.accepted.get(t0,0)|(1<<l)
  before=len(self.answers)
  while self.accepted.get(self.at)==255:
   x,y,q,h,w=self.meta[self.at]
   self.s.ids.append(x)
   for l,z in enumerate(q):self.s.kv[l].extend(z)
   if self.at>=len(self.ids)-1:
    self.answers.append(y);self.ready[self.at]=clock()-self.start
   self.at+=1
  if len(self.answers)!=before:self.show()
  if wait and self.active:
   if len(self.outcomes)==len(self.active):
    time.sleep(min(.04,max(0,min(item[2] for item in self.active.values())-clock())))
   else:
    timeout=min([max(0,self.active[j][2]-clock()) for j in self.outcomes]+[30.])
    try:
     t,r=self.e.answers.get(timeout=min(.05,timeout))
     check(r is not None and r['id'] in self.active and r['id'] not in self.outcomes,'VM response')
     self.outcomes[r['id']]=(t,r)
    except queue.Empty:
     if clock()-self.start-min(item[3]['start'] for item in self.active.values())>=30:raise TimeoutError('local EVM')
 def pump(self):
  # Consume complete jobs while drafting or uploading. Do not hold back the head of the answer.
  while True:
   try:t,r=self.e.answers.get_nowait()
   except queue.Empty:break
   check(r is not None and r['id'] in self.active and r['id'] not in self.outcomes,'VM response')
   self.outcomes[r['id']]=(t,r)
  if self.outcomes:self.flush()
 def send(self,job,need):
  self.pump()
  while len(self.active)>=self.window:self.flush(True)
  raw,want=encode(job,self.meta,self.kv,need,self.e.fast)
  t=clock();k,n=self.e.request(raw,self.cap)
  p=max(t0 for t0,l in job)
  dt=0.
  due=t
  rec=dict(p=p,start=t-self.start,decode=need,request=n,cells=len(job),result_bytes=len(want),sim_ms=round(dt*1000),groups=groups(job))
  self.log.append(rec);self.active[k]=(job,want,due,rec)
 def run(self,msgs,limit=32):
  try:return self._run(msgs,limit)
  except Exception:
   self.s.reset();raise
 def _run(self,msgs,limit):
  e=self.e;self.start=self.upload=clock()
  text='\n'.join(('User' if j%2==0 else 'Assistant')+': '+m for j,m in enumerate(msgs))+'\nAssistant:'
  self.ids=ids=e.tok.encode(text).ids
  if not 0<len(ids)<=512 or limit<1:raise ValueError('Context must fit 512 tokens')
  limit=min(limit,513-len(ids))
  self.at=reuse=self.s.match(ids)
  self.kv=[bytearray(k) for k in self.s.kv]
  planned=[];stop=False;cut=None;last=len(ids)+limit-1
  lo=reuse
  while lo<last and not stop:
   need=lo>=len(ids)-1
   if self.cancel and self.cancel():raise InterruptedError('Stopped')
   if self.mode=='local':
    size=self.layout[2 if lo==len(ids)-1 else 3] if need else self.layout[int(lo!=reuse)]
   else:
    size=(30 if self.cap>64000000 else 24) if need else 24
    if need and lo==len(ids)-1:size=5
    if self.mode=='legacy':size=5 if need else 14
   hi=min(lo+size,last if need else len(ids)-1)
   for p in range(lo,hi):
    if p%3==0:self.pump()
    x=ids[p] if p<len(ids) else planned[-1]
    y,rows,h=self.s.pred.step(x,p,need,set(range(1,8)))
    self.meta[p]=(x,y,rows,h,self.s.pred.widths)
    for k,v in enumerate(rows):self.kv[k]+=v
    if need:
     planned.append(y)
     s=e.tok.decode(planned);cut=min((s.find(m) for m in ('User:','\nAssistant:') if m in s),default=-1)
     if y==e.eos or cut>=0:stop=True;hi=p+1;break
   for job in tiles(lo,hi,need,self.cap,self.meta):self.send(job,need)
   lo=hi
  while self.active:self.flush(True)
  check(self.at==lo==len(self.s.ids) and self.answers==planned,'ordered completion')
  self.show(True)
  dt=clock()-self.start
  first=min(self.ready.values())
  dec=[q for q in self.log if q['decode']];n=len(planned)
  s=e.tok.decode(planned)
  if cut is not None and cut>=0:s=s[:cut]
  return dict(answer=s,first_text=self.first_text,last_text=self.last_text,times=list(self.ready.values()),ids=planned,prompt=len(ids),new=lo-reuse,decode=n,reused=reuse,first=first,seconds=dt,interval=(max(self.ready.values())-first)/(n-1) if n>1 else None,calls=len(self.log),decode_calls=len(dec),gas=sum(q['gas'] for q in dec)/n,bytes=sum(q['request'] for q in self.log),maxgas=max(q['gas'] for q in self.log),retries=sum(not q['success'] for q in self.log),kv=[hashlib.sha256(k).hexdigest() for k in self.s.kv],trace=self.log)
