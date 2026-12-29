"""python blend.py start.onnx trained.onnx out_ 0.3,0.5: part original, part trained, which beats both."""
import sys,onnx; from onnx import numpy_helper as nh
a,b=onnx.load(sys.argv[1]),onnx.load(sys.argv[2]); B={i.name:nh.to_array(i) for i in b.graph.initializer}
for w in map(float,sys.argv[4].split(',')):
    m=onnx.ModelProto(); m.CopyFrom(a)
    for i in m.graph.initializer:
        x=nh.to_array(i)
        if x.dtype.kind=='f' and x.size>1: i.CopyFrom(nh.from_array((x*(1-w)+B[i.name]*w).astype(x.dtype),i.name))
    onnx.save(m,f'{sys.argv[3]}{w}.onnx')
