"""python train.py TAG l|s MINUTES BATCH RATE POOL[,POOL] [START_FROM_TAG]

Saves a running average of the weights as TAG.pt. Runs on an ordinary processor.
"""

import torch, torch.nn.functional as F, numpy as np, sys, time, math
from net import *

tag, big, mins, bs, lr, pools = (
    sys.argv[1],
    sys.argv[2] == "l",
    float(sys.argv[3]),
    int(sys.argv[4]),
    float(sys.argv[5]),
    sys.argv[6].split(","),
)
init = sys.argv[7] if len(sys.argv) > 7 else None
torch.set_num_threads(4)
torch.manual_seed(0)
rng = np.random.default_rng(int(time.time()))
D = [[np.load(f"{P}/{p}_{k}.npy", mmap_mode="r") for k in "xmk"] for p in pools]
N = [len(d[0]) for d in D]
idx = [(a, b) for a in range(len(D)) for b in range(N[a])]
n = Net(big)
if init:
    n.load_state_dict(torch.load(f"{P}/{init}.pt"))
n = n.to(memory_format=torch.channels_last)
ema = {k: v.clone() for k, v in n.state_dict().items()}
o = torch.optim.AdamW(n.parameters(), lr=lr, weight_decay=0.02)
T0 = time.time()
step = 0
seen = 0
L = []
last = T0
while True:
    el = (time.time() - T0) / 60
    if el > mins:
        break
    p = el / mins
    cur = lr * min(1, (step + 1) / 150) * (0.5 * (1 + math.cos(math.pi * p)) * 0.98 + 0.02)
    for g in o.param_groups:
        g["lr"] = cur
    B = [idx[i] for i in rng.integers(0, len(idx), bs)]
    X = np.stack([D[a][0][b] for a, b in B])
    M = np.stack([D[a][1][b] for a, b in B])
    K = np.stack([D[a][2][b] for a, b in B])
    x = torch.from_numpy(X).permute(0, 3, 1, 2).float()
    m = torch.from_numpy(M).float()[:, None] / 255
    k = torch.from_numpy(K).float()[:, None] / 255
    if rng.random() < 0.5:
        x, m, k = x.flip(3), m.flip(3), k.flip(3)
    if rng.random() < 0.5:
        x, m, k = x.flip(2), m.flip(2), k.flip(2)
    x = (
        (x * (torch.rand(bs, 1, 1, 1) * 0.6 + 0.7) + torch.rand(bs, 3, 1, 1) * 20 - 10)
        .clamp(0, 255)
        .contiguous(memory_format=torch.channels_last)
    )
    y = n(x)
    pm = torch.sigmoid(y[:, :1])
    bce = F.binary_cross_entropy_with_logits(y[:, :1], m, reduction="none")
    edge = (F.avg_pool2d(m, 7, 1, 3) - m).abs() * 4 + 1
    lb = (bce * edge).mean()
    dice = 1 - ((2 * (pm * m).sum((1, 2, 3)) + 50) / (pm.sum((1, 2, 3)) + m.sum((1, 2, 3)) + 50)).mean()
    pk = torch.sigmoid(y[:, 1:])
    lk = (F.binary_cross_entropy_with_logits(y[:, 1:], k, reduction="none") * ((pk - k).abs() ** 2)).sum(
        (1, 2, 3)
    ).mean() * 0.02
    l = lb + dice + lk
    o.zero_grad()
    l.backward()
    torch.nn.utils.clip_grad_norm_(n.parameters(), 2)
    o.step()
    step += 1
    seen += bs
    L.append((lb.item(), dice.item(), lk.item()))
    d = min(0.999, (1 + step) / (20 + step))
    with torch.no_grad():
        for kk, v in n.state_dict().items():
            if v.dtype.is_floating_point:
                ema[kk].mul_(d).add_(v, alpha=1 - d)
            else:
                ema[kk].copy_(v)
    if time.time() - last > 480:
        last = time.time()
        print(
            f"{el:.0f}m step {step} seen {seen} {seen/(time.time()-T0):.1f}/s loss",
            np.mean(L[-200:], 0).round(4),
            flush=True,
        )
        torch.save(ema, f"{P}/{tag}.pt")
torch.save(ema, f"{P}/{tag}.pt")
print("done", step, seen, flush=True)
