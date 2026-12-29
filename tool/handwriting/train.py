"""Trains the reader further on handwriting. A few hours on four processor cores."""
from data import *; import time,pickle
steps,lr,bw,every=7000,6e-5,4096,500; torch.set_flush_denormal(True)
from collections import Counter
words=lambda t:re.findall(r"[a-z0-9]+(?:'[a-z]+)?",t.lower().replace('’',"'"))
DEV=pickle.load(open(S+'/dev.pkl','rb')); META={m['k']:m for m in json.load(open(S+'/dev_meta.json'))}
def evaluate(N,state=None):
    if state: keep={k:v.data.clone() for k,v in N.P.items()}; [N.P[k].data.copy_(v) for k,v in state.items()]
    J=[(k,fit(c)) for k,_,C_ in DEV for c in C_ if min(c.shape[:2])>3]; J.sort(key=lambda j:j[1].shape[1]); T={}
    with torch.no_grad():
        for i in range(0,len(J),8):
            X,L,_,_=batch([(x,[0]) for _,x in J[i:i+8]])
            with torch.autocast('cpu',torch.bfloat16): P=N(X)
            P=P.float().argmax(-1)
            for (k,_),p,l in zip(J[i:i+8],P,L): p=p[:l]; p=p[(p!=0)&torch.cat([torch.tensor([True]),p[1:]!=p[:-1]])]; T.setdefault(k,[]).append(''.join(CH[c] for c in p))
    g=p=h=0
    for k,m in META.items():
        G=Counter(x for l in m['lines'] for w in l if not w[1].startswith('%') for x in words(w[1])); Q=Counter(words(' '.join(T.get(k,[])))); h+=sum((G&Q).values()); g+=sum(G.values()); p+=sum(Q.values())
    if state: [N.P[k].data.copy_(v) for k,v in keep.items()]
    return 'words found %.1f%% right %.1f%%'%(100*h/g,100*h/p)
if __name__=='__main__':
    N=Net(onnx.load(S+'/start.onnx')); print('start',evaluate(N),flush=True)
    ps=[p for p in N.P.values() if p.requires_grad]; opt=torch.optim.AdamW([dict(params=[p for p in ps if p.ndim>1],weight_decay=.02),dict(params=[p for p in ps if p.ndim<=1],weight_decay=0)],lr=lr,betas=(.9,.98))
    E={k:v.detach().clone() for k,v in N.P.items()}; dl=iter(torch.utils.data.DataLoader(Lines(int(time.time())%9999,bw),batch_size=None,num_workers=1,prefetch_factor=8,multiprocessing_context='spawn')); t0=time.time(); run=None; n=0; gn=0
    for i in range(1,steps+1):
        for g in opt.param_groups: g['lr']=lr*min(1,i/240)*(.03+.97*(1+math.cos(math.pi*i/steps))/2)
        X,XL,Y,YL=next(dl); n+=len(X)
        with torch.autocast('cpu',torch.bfloat16): O=N(X)
        l=F.ctc_loss(O.float().log_softmax(-1).transpose(0,1),Y,XL,YL,reduction='none',zero_infinity=True); w=(1-torch.exp(-l/YL.clamp(min=1)))**.5; loss=(l*w.detach()/YL.clamp(min=2)**.5).mean()
        (loss/4).backward()
        if i%4==0: gn=torch.nn.utils.clip_grad_norm_(ps,10.); opt.step(); opt.zero_grad()
        c=float((l/YL).mean().detach()); run=c if run is None else run*.98+c*.02
        d=min(.99,(4+i)/(40+i)) if i%4==0 else 1
        if i%4==0:
         with torch.no_grad(): [E[k].lerp_(v,1-d) for k,v in N.P.items()]
        if i%50==0: print(i,'loss %.3f gn %.1f %d lines %.0fs'%(run,gn,n,time.time()-t0),flush=True)
        if i%every==0 or i==steps: N.export(S+'/trained.onnx',E); print('   EVAL',i,evaluate(N,E),flush=True)
