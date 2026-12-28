from . import draft
class Mismatch(ValueError):pass
def check(ok,label):
    if not ok:raise Mismatch('EVM verification stopped at '+label+'. Start a new chat to retry.')
class Session:
    def __init__(self):
        self.pred=draft.Predictor()
        self.reset()
    def reset(self):
        self.ids=[];self.kv=[bytearray() for _ in range(8)]
    def match(self,ids):
        n=0
        for old,new in zip(self.ids,ids[:-1]):
            if old!=new:break
            n+=1
        del self.ids[n:]
        for k in self.kv:del k[n*2048:]
        return n
