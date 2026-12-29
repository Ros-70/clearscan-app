"""Endless practice lines: real pieces of notes, and lines drawn in handwriting fonts, both roughed up."""
from net import *; import json,random,cv2,glob,re,math; from PIL import Image,ImageFont,ImageDraw; cv2.setNumThreads(1)
IX={c:i for i,c in enumerate(CH)}
def enc(t):
    t=' '.join(t.replace('\u00a0',' ').split()); return [IX[c] for c in t] if t and all(c in IX for c in t) else None
FONTS=sorted(glob.glob(S+'/fonts/*.ttf')); TXT=[]
def texts():
    global TXT
    if not TXT:
        for f in sorted(glob.glob(S+'/gutenberg/*.txt')):
            if any(k in f for k in('bible','shakespeare','milton','blake')): continue
            TXT+=re.sub(r'[_*\[\]]+|--',' ',open(f,encoding='latin1').read()).split()
    return TXT
def phrase(r):
    k=r.random(); W=texts()
    if k<.72:
        i=r.randrange(len(W)-12); w=W[i:i+r.choice((1,1,2,3,4,5,6,8,10))]; w=[x.capitalize() if r.random()<.06 else x.upper() if r.random()<.02 else x for x in w]
        t=' '.join(w); return t.upper() if r.random()<.07 else (r.choice(('- ','• ','* ','1. ','2) ','3. ','a) ','-> ','# ')) + t if r.random()<.1 else t)
    if k<.8: return r.choice(('%02d/%02d/%d','%d-%d-%d','%d.%d.%02d'))%(r.randint(1,31),r.randint(1,12),r.randint(1990,2030))
    if k<.87: return r.choice(('$','£','€','','','Rs. '))+f'{r.randint(1,99999):,}'+r.choice(('','.%02d'%r.randint(0,99),'%',' kg',' ml'))
    if k<.93: return r.choice(('+%d ','0%d ','(%d) '))%r.randint(1,99)+' '.join(str(r.randint(100,9999)) for _ in range(r.randint(1,3)))
    return ' '.join(r.choice((r.choice(W),str(r.randint(0,500)),r.choice(('=','+','&','/','x','@',':','→'))) ) for _ in range(r.randint(2,6)))
def synth(r):
    while True:
        t=phrase(r); f=ImageFont.truetype(r.choice(FONTS),r.randint(44,84)); 
        if enc(t) is None or len(t)>70: continue
        try: x0,y0,x1,y1=f.getbbox(t)
        except Exception: continue
        if x1-x0<8 or y1-y0<8: continue
        if '→' in t or '•' in t or '€' in t or '£' in t: t=re.sub('[→•€£]','',t).strip(); 
        if not t: continue
        p=[int((y1-y0)*r.uniform(0,.25)) for _ in range(4)]; W,H=x1-x0+p[0]+p[2],y1-y0+p[1]+p[3]; m=Image.new('L',(W,H),0); d=ImageDraw.Draw(m); x=p[0]-x0
        for w in re.split('( )',t):
            d.text((x,p[1]-y0+r.uniform(-2,2)),w,255,font=f); x+=d.textlength(w,font=f)*(r.uniform(.6,1.8) if w==' ' else 1)
        m=np.array(m); 
        if r.random()<.4: m=cv2.dilate(m,np.ones((2,2),np.uint8),iterations=r.randint(1,2))
        elif r.random()<.2: m=cv2.erode(m,np.ones((2,2),np.uint8))
        a=(m/255.)[...,None]*r.uniform(.6,1); paper=np.array([r.uniform(170,255)]*3)-np.array([0,r.uniform(0,12),r.uniform(0,35)]); ink=np.array(r.choice(((20,20,25),(30,40,130),(50,50,60),(20,60,150),(150,30,40),(70,70,75)))); im=np.ones((H,W,3))*paper
        if r.random()<.45:
            g=r.uniform(.45,1.2)*H; y=r.uniform(0,g); lc=np.array(r.choice(((150,170,210),(170,170,170),(210,160,160))))
            while y<H: im[int(y):int(y)+r.randint(1,3)]=lc; y+=g
        return (im*(1-a)+ink*a).clip(0,255).astype(np.uint8),t
def white(c):
    g=c.astype(np.float32); s=max(3,int(c.shape[0]*.6)|1); b=cv2.GaussianBlur(cv2.dilate(g,np.ones((s//3|1,)*2)),(0,0),max(1,s/3)); return np.clip(g/np.maximum(b,1)*255*1.04,0,255).astype(np.uint8)
def aug(im,r,strong=1):
    h,w=im.shape[:2]
    if r.random()<.75:
        sh=r.gauss(0,.13); sx=math.exp(r.gauss(0,.16)); an=math.radians(r.gauss(0,1.2)); py=r.uniform(-.09,.12)*h; px=r.uniform(-.1,.25)*h; H=h+2*py; W=w*sx+2*px+abs(sh)*h
        M=np.float32([[sx,sh,px+max(0,-sh*h)],[math.tan(an),1,py-math.tan(an)*w/2]]); im=cv2.warpAffine(im,M,(max(8,int(W)),max(8,int(H))),borderMode=cv2.BORDER_REPLICATE)
    if r.random()<.25:
        H,W=im.shape[:2]; A=r.uniform(.01,.05)*H; X,Y=np.meshgrid(np.arange(W,dtype=np.float32),np.arange(H,dtype=np.float32)); im=cv2.remap(im,X+A*np.sin(Y/H*r.uniform(2,6)).astype(np.float32),Y+A*np.sin(X/H*r.uniform(.5,3)+r.random()*6).astype(np.float32),1,borderMode=cv2.BORDER_REPLICATE)
    if r.random()<.35: im=white(im)
    x=im.astype(np.float32)
    if r.random()<.3: gx=np.linspace(r.uniform(.6,1),r.uniform(.6,1.1),x.shape[1])[None,:,None]; x=x*gx
    if r.random()<.5: x=(x-128)*r.uniform(.6,1.3)+128+r.uniform(-45,35)
    if r.random()<.15: x=np.repeat(x.mean(2,keepdims=True),3,2)
    x=x.clip(0,255).astype(np.uint8)
    if r.random()<.25: x=cv2.GaussianBlur(x,(0,0),r.uniform(.3,1.1)*x.shape[0]/48)
    if r.random()<.25: f=r.uniform(20,44)/x.shape[0]; x=cv2.resize(x,None,fx=min(1,f),fy=min(1,f),interpolation=cv2.INTER_AREA)
    if r.random()<.3: x=(x+np.random.default_rng(r.randrange(2**31)).normal(0,r.uniform(2,12),x.shape)).clip(0,255).astype(np.uint8)
    if r.random()<.3: x=cv2.imdecode(cv2.imencode('.jpg',x,[1,r.randint(25,85)])[1],1)
    return x
def fit(im,H=48,mx=1200):
    w=int(round(im.shape[1]*H/im.shape[0])); w=min(mx,max(24,w)); return cv2.resize(im,(w,H),interpolation=cv2.INTER_AREA if im.shape[0]>H else cv2.INTER_LINEAR)
class Lines(torch.utils.data.IterableDataset):
    def __init__(s,seed,bw=16*480,real=.68): s.seed=seed; s.bw=bw; s.real=real; s.rows=[(n,enc(t),k) for n,t,k in json.load(open(S+'/rows.json'))]; s.rows=[x for x in s.rows if x[1]]
    def __iter__(s):
        i=torch.utils.data.get_worker_info(); r=random.Random(s.seed*100+(i.id if i else 0)); D=[x for x in s.rows if x[2]=='d']; G=[x for x in s.rows if x[2]=='g']; pool=[]
        while True:
            while len(pool)<256:
                if r.random()<s.real:
                    n,l,_=r.choice(D if r.random()<.65 else G); im=cv2.imread(f'{S}/pieces/{n}.jpg')[...,::-1]
                else: im,t=synth(r); l=enc(t); 
                if l is None: continue
                x=fit(aug(im,r)); need=len(l)+sum(a==b for a,b in zip(l,l[1:]))
                if x.shape[1]//8<need+1: 
                    if x.shape[1]*1.6//8<need+1: continue
                    x=cv2.resize(x,(int((need+2)*8.5),48))
                pool.append((x,l))
            pool.sort(key=lambda a:a[0].shape[1]); j=r.randrange(len(pool)); w=pool[j][0].shape[1]; b=[]; 
            while j>=0 and len(b)<64 and (len(b)+1)*max(w,40)<=s.bw and pool: b.append(pool.pop(j)); j-=1
            yield batch(b)
def batch(b):
    W=max(x.shape[1] for x,_ in b); W=(W+63)//64*64; X=np.full((len(b),48,W,3),0,np.float32)
    for i,(x,_) in enumerate(b): X[i,:,:x.shape[1]]=x[...,::-1]/127.5-1; X[i,:,x.shape[1]:]=X[i,:,x.shape[1]-1:x.shape[1]]
    return torch.from_numpy(X.transpose(0,3,1,2).copy()),torch.tensor([min(W//8,x.shape[1]//8+1) for x,_ in b]),torch.tensor(sum((l for _,l in b),[])),torch.tensor([len(l) for _,l in b])
