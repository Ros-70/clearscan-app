"""MobileNetV3 with a small U-Net style decoder. Two outputs: page, corners."""

import os, torch, torch.nn as nn, torch.nn.functional as F, timm
from safetensors.torch import load_file

P = os.environ.get("PAGE_FINDER_DATA", "data")


def sep(i, o):
    return nn.Sequential(
        nn.Conv2d(i, i, 3, 1, 1, groups=i, bias=False),
        nn.BatchNorm2d(i),
        nn.Conv2d(i, o, 1, bias=False),
        nn.BatchNorm2d(o),
        nn.ReLU(True),
    )


class Net(nn.Module):
    def __init__(s, big=True, pre=True):
        super().__init__()
        n = "mobilenetv3_large_100" if big else "mobilenetv3_small_100"
        s.e = timm.create_model(n, pretrained=False, features_only=True)
        if pre:
            s.e.load_state_dict(load_file(f'{P}/mnv3{"l" if big else "s"}.safetensors'), strict=False)
        c = s.e.feature_info.channels()
        d = [32, 48, 64, 96, 128] if big else [24, 32, 48, 64, 96]
        s.l = nn.ModuleList(
            [
                nn.Sequential(nn.Conv2d(a, b, 1, bias=False), nn.BatchNorm2d(b), nn.ReLU(True))
                for a, b in zip(c, d)
            ]
        )
        s.g = nn.Sequential(nn.AdaptiveAvgPool2d(1), nn.Conv2d(d[4], d[4], 1), nn.Sigmoid())
        s.x = sep(d[4], d[4])
        s.u = nn.ModuleList([nn.Sequential(sep(d[i + 1] + d[i], d[i]), sep(d[i], d[i])) for i in range(4)])
        s.o = nn.Conv2d(d[0], 2, 1)
        s.register_buffer("m", torch.tensor([0.485, 0.456, 0.406]).view(1, 3, 1, 1) * 255)
        s.register_buffer("s_", torch.tensor([0.229, 0.224, 0.225]).view(1, 3, 1, 1) * 255)

    def forward(s, x):
        f = [l(v) for l, v in zip(s.l, s.e((x - s.m) / s.s_))]
        y = s.x(f[4]) * s.g(f[4])
        for i in (3, 2, 1, 0):
            y = s.u[i](torch.cat([F.interpolate(y, scale_factor=2, mode="nearest"), f[i]], 1))
        return s.o(y)
