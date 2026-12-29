"""Halves the size of a network by storing its numbers in 16 bits; the app still computes in 32."""
import sys,onnx,numpy as np; from onnx import numpy_helper as nh,helper as h
m=onnx.load(sys.argv[1]); g=m.graph; casts=[]; keep=[]
for i in g.initializer:
    a=nh.to_array(i)
    if a.dtype==np.float32 and a.size>64: keep.append(nh.from_array(a.astype(np.float16),i.name+'_16')); casts.append(h.make_node('Cast',[i.name+'_16'],[i.name],to=1))
    else: keep.append(i)
nodes=list(g.node); del g.initializer[:]; g.initializer.extend(keep); del g.node[:]; g.node.extend(casts+nodes)
names={i.name for i in keep}; vi=[v for v in g.input if v.name=='x']; del g.input[:]; g.input.extend(vi); onnx.checker.check_model(m); onnx.save(m,sys.argv[2])
import onnxruntime as ort; r=np.random.default_rng(1); x=r.normal(0,1,(1,3,int(sys.argv[3]),int(sys.argv[4]))).astype(np.float32); a,b=[ort.InferenceSession(p).run(None,{'x':x})[0] for p in sys.argv[1:3]]; import os; print('largest difference',abs(a-b).max(),'%.1f MB'%(os.path.getsize(sys.argv[2])/1e6))
