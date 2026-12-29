"""The reader network, loaded from its ONNX file into PyTorch and saved back into the same file."""
import os,sys
import onnx,torch,numpy as np,torch.nn as nn,torch.nn.functional as F,yaml
from onnx import numpy_helper as nh
S=os.environ['HANDWRITING_DATA']  # see README.md
C=['']+yaml.safe_load(open(S+'/reader.yml'))['PostProcess']['character_dict']+[' ']
LAT=[i for i,c in enumerate(C) if i==0 or c==' ' or (len(c)==1 and ord(c)<0x250) or c in '–—‘’“”…•→←€£¥°√×÷≤≥≠']; CH=[C[i] for i in LAT]
def small(path):
    """the network with only Latin characters left in its last layer"""
    m=onnx.load(path); g=m.graph; I={i.name:i for i in g.initializer}
    for n in g.node:
        for x in n.input:
            if x in I and 18710 in I[x].dims:
                a=nh.to_array(I[x]); a=a.take(LAT,axis=list(a.shape).index(18710)); I[x].CopyFrom(nh.from_array(a.astype(a.dtype).copy(),x))
    for o in g.output: o.type.tensor_type.shape.dim[2].dim_value=len(LAT)
    return m
class Net(nn.Module):
    def __init__(s,m):
        super().__init__(); s.m=m; s.P=nn.ParameterDict(); s.K={}; s.key={}
        for i in m.graph.initializer:
            a=nh.to_array(i); 
            if a.dtype==np.float32 and a.size>1: k=i.name.replace('.','/'); s.P[k]=nn.Parameter(torch.tensor(a.copy())); s.key[i.name]=k
            else: s.K[i.name]=torch.tensor(a.copy()) if a.dtype==np.float32 else a
        s.N=[]
        for n in m.graph.node:
            A={a.name:onnx.helper.get_attribute_value(a) for a in n.attribute}
            if n.op_type=='Constant': s.K[n.output[0]]=(lambda a:torch.tensor(a.copy()) if a.dtype==np.float32 else a)(nh.to_array(A['value'])); continue
            s.N.append((n.op_type,list(n.input),list(n.output),A))
        s.fuse()
        for n,p in s.P.items():
            if 'mean' in n or 'variance' in n or n.endswith(('w_1','w_2')) and 'batch' in n: p.requires_grad_(False)
    def fuse(s):
        # x/sqrt2 -> erf -> +1 -> *x -> *0.5 is GELU
        s.N=[n for n in s.N]; al={}
        for n in list(s.N):
            if n[0]=='Identity': al[n[2][0]]=n[1][0]
        def root(v):
            while v in al: v=al[v]
            return v
        s.N=[(o,[root(i) for i in I],O,A) for o,I,O,A in s.N if o!='Identity']; s.out=root(s.m.graph.output[0].name)
        by={O[0]:(o,I) for o,I,O,A in s.N}; use={}
        for o,I,O,A in s.N:
            for i in I: use.setdefault(i,[]).append((o,I,O))
        drop=set(); rep={}
        for o,I,O,A in s.N:
            if o!='Erf': continue
            x=by[I[0]][1][0]; a=use[O[0]][0]; m=use[a[2][0]][0]; k=use[m[2][0]][0]
            if by[I[0]][0]=='Div' and a[0]=='Add' and m[0]=='Mul' and k[0]=='Mul' and x in m[1]: drop|={I[0],O[0],a[2][0],m[2][0]}; rep[k[2][0]]=x
        s.fused=len(rep); s.N=[('Gelu',[rep[O[0]]],O,{}) if O[0] in rep else (o,I,O,A) for o,I,O,A in s.N if O[0] not in drop]
    def forward(s,x,logits=True):
        x=x.contiguous(memory_format=torch.channels_last)
        V={'x':x}
        def g(n):
            if n in V: return V[n]
            if n in s.key: return s.P[s.key[n]]
            return s.K[n]
        T=lambda v:v if torch.is_tensor(v) else torch.as_tensor(np.asarray(v))
        for op,I,O,A in s.N:
            a=[g(i) if i else None for i in I]; num=all(not torch.is_tensor(v) for v in a if v is not None)
            if op=='Conv':
                y=a[0]; k=A['kernel_shape']
                if A.get('auto_pad')==b'SAME_UPPER': y=F.pad(y,(0,k[1]-1,0,k[0]-1)) if A['strides']==[1,1] else 1/0; pad=0
                else:
                    p=A['pads']; pad=(p[0],p[1]); assert p[:2]==p[2:]
                r=F.conv2d(y,a[1],a[2] if len(a)>2 else None,A['strides'],pad,A['dilations'],A['group'])
            elif op in('Add','Mul','Div','Sub','Pow'): 
                if num: r={'Add':np.add,'Mul':np.multiply,'Div':np.floor_divide,'Sub':np.subtract}[op](*a)
                else: r={'Add':torch.add,'Mul':torch.mul,'Div':torch.div,'Sub':torch.sub,'Pow':torch.pow}[op](T(a[0]),T(a[1]))
            elif op=='Identity': r=a[0]
            elif op=='Gelu': r=F.gelu(a[0])
            elif op=='ReduceMean': r=a[0].mean(A['axes'],keepdim=bool(A.get('keepdims',1)))
            elif op=='Erf': r=torch.erf(a[0])
            elif op=='MatMul': r=a[0]@a[1]
            elif op=='Relu': r=F.relu(a[0])
            elif op=='Transpose': r=a[0].permute(A['perm'])
            elif op=='Shape': r=np.array(a[0].shape)
            elif op=='Slice':
                ax=a[3] if len(a)>3 else np.arange(len(a[1])); st=a[4] if len(a)>4 else np.ones(len(a[1]),int); ix=[slice(None)]*a[0].ndim
                for b,e,x_,q in zip(a[1],a[2],ax,st): ix[int(x_)]=slice(int(b),int(min(e,2**40)),int(q))
                r=a[0][tuple(ix)]
            elif op=='Squeeze':
                ax=[int(i) for i in (a[1] if len(a)>1 else A['axes'])]; r=a[0].squeeze(tuple(ax)) if torch.is_tensor(a[0]) else np.squeeze(a[0],tuple(ax))
            elif op=='Unsqueeze':
                ax=[int(i) for i in (a[1] if len(a)>1 else A['axes'])]; r=np.expand_dims(a[0],tuple(ax)) if not torch.is_tensor(a[0]) else a[0].unsqueeze(ax[0])
            elif op=='Reshape': r=(a[0].reshape([a[0].shape[i] if v==0 else int(v) for i,v in enumerate(a[1])]))
            elif op=='Concat': r=np.concatenate([np.atleast_1d(v) for v in a],A['axis']) if num else torch.cat(a,A['axis'])
            elif op=='HardSigmoid': r=(a[0]*A.get('alpha',.2)+A.get('beta',.5)).clamp(0,1)
            elif op=='Sigmoid': r=torch.sigmoid(a[0])
            elif op=='Sqrt': r=torch.sqrt(a[0])
            elif op=='BatchNormalization': r=F.batch_norm(a[0],a[3],a[4],a[1],a[2],False,0,A.get('epsilon',1e-5))
            elif op=='Softmax':
                if logits and O[0]==s.out: return a[0]
                r=torch.softmax(a[0],A.get('axis',-1))
            elif op=='MaxPool': k=A['kernel_shape']; assert A['strides']==[1,1]; r=F.max_pool2d(F.pad(a[0],(0,k[1]-1,0,k[0]-1),value=-1e9),k,1)
            elif op=='AveragePool': p=A.get('pads',[0]*4); r=F.avg_pool2d(a[0],A['kernel_shape'],A['strides'],p[:2],bool(A.get('ceil_mode',0)))
            else: raise Exception(op)
            V[O[0]]=r
        return V[s.out]
    def export(s,path,state=None):
        m=onnx.ModelProto(); m.CopyFrom(s.m); P=state or {k:v.detach() for k,v in s.P.items()}
        for i in m.graph.initializer:
            if i.name in s.key: i.CopyFrom(nh.from_array(P[s.key[i.name]].cpu().numpy().astype(np.float32),i.name))
        onnx.save(m,path)
if __name__=='__main__':
    # Keep only the Latin characters: start.onnx, letters.txt
    N=Net(small(S+'/reader.onnx')); N.export(S+'/start.onnx'); open(S+'/letters.txt','w').write('\n'.join(CH[1:-1])+'\n')
