"""python export.py TAG l|s OUTPUT.onnx: writes the model the app uses, and checks it."""

import torch, sys
from net import *

tag, big, out = sys.argv[1], sys.argv[2] == "l", sys.argv[3]


class E(torch.nn.Module):
    def __init__(s, n):
        super().__init__()
        s.n = n

    def forward(s, image):
        return torch.sigmoid(s.n(image))


n = Net(big, False)
n.load_state_dict(torch.load(f"{P}/{tag}.pt"))
n.eval()
torch.onnx.export(
    E(n).eval(),
    torch.rand(1, 3, 320, 256) * 255,
    out,
    input_names=["image"],
    output_names=["page"],
    opset_version=17,
    dynamo=False,
)
import onnxruntime as o, numpy as np

x = np.random.rand(1, 3, 320, 256).astype("f") * 255
a = o.InferenceSession(out).run(None, {"image": x})[0]
b = E(n).eval()(torch.from_numpy(x)).detach().numpy()
print("diff", abs(a - b).max())
