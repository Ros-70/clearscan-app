"""Cuts the photographed notes into pieces of writing, the way the app does."""
import sys,os,io,json,math,pickle; S=os.environ['HANDWRITING_DATA']  # see README.md
import numpy as np,cv2,pyarrow.parquet as pq,random
from PIL import Image,ImageOps
def pages(files,idx=None):
    k=0
    for f in files:
        pf=pq.ParquetFile(f)
        for b in pf.iter_batches(batch_size=8):
            for r in b.to_pylist():
                if idx is None or k in idx: yield k,r
                k+=1
def img(r): return np.array(ImageOps.exif_transpose(Image.open(io.BytesIO(r['image']['bytes']))).convert('RGB'))
def lines(r):
    L={}
    for w in json.loads(r['annotations']):
        p=w['polygon']; q=np.float32([[p['x%d'%i],p['y%d'%i]] for i in range(4)]); L.setdefault(w['line_idx'],[]).append((q,w['text'],w['type']))
    return L
def rect(im,q,pad=.12):
    """straightened crop of the smallest rotated box around points, text running left to right"""
    (cx,cy),(w,h),a=cv2.minAreaRect(q.reshape(-1,2))
    if w<h: w,h=h,w; a+=90
    a=(a+90)%180-90
    w+=h*pad*2; h*=1+pad*2; t=math.radians(a); c,s=math.cos(t),math.sin(t)
    M=np.float32([[c,s,w/2-c*cx-s*cy],[-s,c,h/2+s*cx-c*cy]]); f=min(1,128/h) if h>0 else 1
    return cv2.warpAffine(im,M*f,(max(1,int(w*f)),max(1,int(h*f))),flags=cv2.INTER_AREA if f<1 else cv2.INTER_LINEAR,borderMode=cv2.BORDER_REPLICATE)
import onnxruntime as ort
from concurrent.futures import ProcessPoolExecutor
def sess(p,th=1):
    o=ort.SessionOptions(); o.intra_op_num_threads=th; return ort.InferenceSession(p,o)
MEAN=np.float32([.485,.456,.406]); STD=np.float32([.229,.224,.225])
def det(s,im,side=1280,th=.2,bt=.45,un=1.4):
    H,W=im.shape[:2]; f=side/max(H,W); w,h=[max(32,int(round(v*f/32))*32) for v in(W,H)]
    x=cv2.resize(im,(w,h),interpolation=cv2.INTER_AREA if f<1 else cv2.INTER_LINEAR)[...,::-1].astype(np.float32)/255; x=((x-MEAN)/STD).transpose(2,0,1)[None]
    p=s.run(None,{s.get_inputs()[0].name:x})[0][0,0]; B=[]
    for c in cv2.findContours((p>th).astype(np.uint8),cv2.RETR_LIST,cv2.CHAIN_APPROX_SIMPLE)[0]:
        if len(c)<4: continue
        r=cv2.minAreaRect(c); (cx,cy),(a,b),t=r
        if min(a,b)<3: continue
        x0,y0,ww,hh=cv2.boundingRect(c); m=np.zeros((hh,ww),np.uint8); cv2.fillPoly(m,[c-[x0,y0]],1)
        if cv2.mean(p[y0:y0+hh,x0:x0+ww],m)[0]<bt: continue
        d=a*b*un/(2*(a+b)); q=cv2.boxPoints(((cx,cy),(a+2*d,b+2*d),t)); B.append(q*np.float32([W/w,H/h]))
    return B
def crop(im,q):
    return rect(im,q,0)
def frame(q):
    (cx,cy),(w,h),a=cv2.minAreaRect(q); 
    if w<h: w,h=h,w; a+=90
    return cx,cy,w,h,(a+90)%180-90
fs=[S+'/train0.parquet',S+'/train1.parquet']; dev=set(random.Random(5).sample(range(515),50)); os.makedirs(S+'/pieces',exist_ok=True)
BAD=('%SC%','%NA%','%math%')
def save(im,q,pad,name): cv2.imwrite(f'{S}/pieces/{name}.jpg',rect(im,q,pad)[...,::-1],[1,92])
def job(p):
    d=sess(S+'/finder.onnx'); rows=[]; r=random.Random(p)
    for k,x in pages(fs,{i for i in range(515) if i%4==p and i not in dev}):
        im=img(x); f=min(1,2600/max(im.shape[:2])); im=cv2.resize(im,None,fx=f,fy=f,interpolation=cv2.INTER_AREA) if f<1 else im; L=lines(x)
        W=[(q*f,t,l) for l in L for q,t,y in L[l]]; c=np.array([w[0].mean(0) for w in W])
        for side in(960,1400):
            for i,q in enumerate(det(d,im,side)):
                cx,cy,w,h,a=frame(q); t=math.radians(a); R=np.array([[math.cos(t),math.sin(t)],[-math.sin(t),math.cos(t)]]); G=[]; ok=True
                for (wq,wt,l),wc in zip(W,c):
                    u=(wq-[cx,cy])@R.T; lo=u.min(0); hi=u.max(0); ix=min(hi[0],w/2)-max(lo[0],-w/2); iy=min(hi[1],h/2)-max(lo[1],-h/2)
                    if ix<=0 or iy<=0: continue
                    s=ix*iy/max(1,(hi[0]-lo[0])*(hi[1]-lo[1])); 
                    if s>.6: G.append(((lo[0]+hi[0])/2,wt,(hi-lo)))
                    elif iy>.45*min(h,hi[1]-lo[1]) and ix>.25*h: ok=False
                if not ok or not G or any(b in g[1] for g in G for b in BAD): continue
                G.sort(key=lambda g:g[0])
                if sum(g[2][0] for g in G)<.55*w or np.median([g[2][1] for g in G])<.3*h: continue
                n=f'{k}_{side}_{i}'; save(im,q,0,n); rows.append((n,' '.join(g[1] for g in G),'d'))
        # hand-marked lines, cut into runs of words
        for l in L:
            Z=[(q*f,t) for q,t,y in L[l]]; P=np.array([z[0].mean(0) for z in Z]); D=sum(z[0][1]-z[0][0] for z in Z); Z=[Z[i] for i in np.argsort(P@D)]; i=0
            while i<len(Z):
                n=r.choice((1,2,3,4,6,9,12)); run=Z[i:i+n]; i+=n
                if any(b in t for _,t in run for b in BAD): continue
                q=np.concatenate([z[0] for z in run]).astype(np.float32); (_,_),(a,b),_=cv2.minAreaRect(q)
                if min(a,b)<10 or max(a,b)/min(a,b)>40 or min(a,b)>2.6*np.median([cv2.minAreaRect(z[0].astype(np.float32))[1][0:2] and min(cv2.minAreaRect(z[0].astype(np.float32))[1]) for z in run]): continue
                nme=f'{k}_g{l}_{i}'; save(im,q,r.uniform(0,.15),nme); rows.append((nme,' '.join(t for _,t in run),'g'))
    return rows
def held_out():
    """50 pages kept out of training, to watch progress"""
    M=[]; O=[]; d=sess(S+'/finder.onnx',3)
    for k,x in pages(fs,dev):
        im=img(x); L=lines(x); f=min(1,2600/max(im.shape[:2])); im=cv2.resize(im,None,fx=f,fy=f,interpolation=cv2.INTER_AREA) if f<1 else im
        M.append(dict(k=k,lines=[[[(q*f).tolist(),t,y] for q,t,y in L[i]] for i in sorted(L)])); B=det(d,im); O.append((k,[q.tolist() for q in B],[crop(im,q) for q in B]))
    json.dump(M,open(S+'/dev_meta.json','w')); pickle.dump(O,open(S+'/dev.pkl','wb'))
if __name__=='__main__':
    held_out()
    with ProcessPoolExecutor(4) as ex: R=sum(ex.map(job,range(4)),[])
    json.dump(R,open(S+'/rows.json','w'))
