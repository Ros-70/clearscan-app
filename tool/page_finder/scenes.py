"""Draws random scenes with a page in them, plus where the page and its corners are.

Run directly to get examples.jpg, a contact sheet.
"""

import os, cv2, numpy as np, pickle, sys, random, string, math

P = os.environ.get("PAGE_FINDER_DATA", "data")
W, H = 256, 320
CW, CH = 512, 640
cv2.setNumThreads(1)
TEX = PH = SD = None


def init():
    global TEX, PH, SD
    if TEX is None:
        TEX = [t[1] for t in pickle.load(open(P + "/tex.pkl", "rb"))]
        PH = pickle.load(open(P + "/ph.pkl", "rb"))
        SD = pickle.load(open(P + "/sd.pkl", "rb"))


R = np.random


def u(a, b):
    return R.uniform(a, b)


def ch(p):
    return R.rand() < p


def photo():
    return cv2.imdecode(PH[R.randint(len(PH))], 1)


def cover(im, w, h):
    k = max(w / im.shape[1], h / im.shape[0]) * u(1, 1.6)
    im = cv2.resize(
        im,
        (math.ceil(im.shape[1] * k) + 1, math.ceil(im.shape[0] * k) + 1),
        interpolation=cv2.INTER_AREA if k < 1 else 1,
    )
    y, x = R.randint(im.shape[0] - h + 1), R.randint(im.shape[1] - w + 1)
    return im[y : y + h, x : x + w].copy()


def tint(im, a=0.25):
    return np.clip(
        im.astype(np.float32) * R.uniform(1 - a, 1 + a, 3) * u(0.6, 1.35) + u(-25, 25), 0, 255
    ).astype(np.uint8)


F = [
    cv2.FONT_HERSHEY_SIMPLEX,
    cv2.FONT_HERSHEY_DUPLEX,
    cv2.FONT_HERSHEY_COMPLEX,
    cv2.FONT_HERSHEY_TRIPLEX,
    cv2.FONT_HERSHEY_SCRIPT_SIMPLEX,
    cv2.FONT_HERSHEY_PLAIN,
    cv2.FONT_HERSHEY_SCRIPT_COMPLEX,
]


def word():
    return "".join(
        random.choices(string.ascii_lowercase + string.ascii_letters + string.digits, k=R.randint(1, 11))
    )


def paper():
    if ch(0.72):
        v = u(205, 255)
        return np.clip(np.array([v, v, v]) + R.uniform(-12, 6, 3), 0, 255)
    if ch(0.6):
        return np.array([u(150, 235), u(190, 245), u(215, 255)])  # cream/yellow
    return R.uniform(30, 250, 3)


def page(w, h):
    bg = paper()
    im = np.empty((h, w, 3), np.uint8)
    im[:] = bg
    dark = bg.mean() < 110
    ink = (R.uniform(170, 255, 3) if dark else R.uniform(0, 95, 3)).tolist()
    if ch(0.18):
        ink = [u(90, 200), u(20, 70), u(10, 60)]  # blue pen
    m = int(w * u(0.03, 0.14))
    y = int(h * u(0.02, 0.12))
    fs = u(0.35, 1.0) * w / 420
    font = F[R.randint(len(F))]
    kind = R.rand()
    line = max(5, int(fs * u(24, 38)))
    if ch(0.25):  # ruled
        for yy in range(y, h, line):
            cv2.line(im, (0, yy), (w, yy), (np.array(bg) * u(0.75, 0.93)).tolist(), 1)
        if ch(0.4):
            cv2.line(im, (m, 0), (m, h), (120, 120, 230), 1)
    if ch(0.12):  # header band / logo
        cv2.rectangle(im, (0, 0), (w, int(h * u(0.05, 0.25))), R.uniform(0, 255, 3).tolist(), -1)
    end = h * (1 - u(0.02, 0.12)) if ch(0.75) else h * u(0.15, 0.8)
    while y < end:
        r = R.rand()
        if r < 0.05 and h - y > 40:
            hh = int(min(h * u(0.08, 0.35), h - y - 2))
            ww = int((w - 2 * m) * u(0.3, 1))
            if hh > 8 and ww > 8:
                x = R.randint(m, max(m + 1, w - m - ww + 1))
                im[y : y + hh, x : x + ww] = cover(photo(), ww, hh)[
                    : im[y : y + hh, x : x + ww].shape[0], : im[y : y + hh, x : x + ww].shape[1]
                ]
            y += hh + line
            continue
        if r < 0.10:
            n = R.randint(2, 7)
            c = R.randint(2, 6)
            hh = min(n * line, h - y - 2)
            for i in range(n + 1):
                cv2.line(im, (m, min(h - 1, y + i * line)), (w - m, min(h - 1, y + i * line)), ink, 1)
            for i in range(c + 1):
                x = int(m + (w - 2 * m) * i / c)
                cv2.line(im, (x, y), (x, y + hh), ink, 1)
        if r < 0.17:
            y += line
            continue
        s = fs * (u(1.4, 2.6) if r < 0.22 else 1)
        t = " ".join(word() for _ in range(R.randint(1, 14)))
        x = m if ch(0.85) else R.randint(m, max(m + 1, w // 2))
        tw = cv2.getTextSize(t, font, s, 1)[0][0]
        if tw > w - m - x:
            t = t[: max(1, int(len(t) * (w - m - x) / tw))]
        y += int(line * (s / fs) * 0.9)
        cv2.putText(im, t, (x, min(h - 3, y)), font, s, ink, 1 if ch(0.8) else 2, cv2.LINE_AA)
        y += int(line * 0.1)
    return im


def make_doc():
    r = R.rand()
    if r < 0.10:
        d = cv2.imdecode(SD[1][R.randint(len(SD[1]))], 1)
        return tint(d, 0.06) if ch(0.5) else d
    if r < 0.42:
        asp = u(1.25, 1.5)
    elif r < 0.58:
        asp = u(1.8, 4.2)  # receipts
    elif r < 0.76:
        asp = u(1.4, 1.85)  # cards
    elif r < 0.88:
        asp = 1.414
    else:
        asp = u(1, 1.3)
    w = int(u(260, 430))
    h = int(w * asp)
    if 0.58 <= r < 0.76 or ch(0.35):
        w, h = h, w
    s = 700 / max(w, h)
    w, h = int(w * s), int(h * s)
    if ch(0.09):
        d = cover(photo(), w, h)
    else:
        d = page(w, h)
    if ch(0.1):
        b = int(w * u(0.01, 0.05))
        d = cv2.copyMakeBorder(d, b, b, b, b, cv2.BORDER_CONSTANT, value=paper().tolist())
    return d


def background():
    r = R.rand()
    if r < 0.55:
        t = TEX[R.randint(len(TEX))]
        t = np.tile(t, (3, 3, 1))
        k = u(0.35, 1.6)
        n = int(1000 / k)
        n = min(n, 1536)
        y, x = R.randint(1536 - n + 1), R.randint(1536 - n + 1)
        im = t[y : y + n, x : x + n]
        q = np.float32([[0, 0], [n, 0], [n, n], [0, n]])
        d = np.float32(
            [
                [-u(20, 300), -u(20, 200)],
                [CW + u(20, 300), -u(20, 200)],
                [CW + u(20, 500), CH + u(20, 300)],
                [-u(20, 500), CH + u(20, 300)],
            ]
        )
        d = np.roll(d, R.randint(4), 0)
        im = cv2.warpPerspective(
            im, cv2.getPerspectiveTransform(q, d), (CW, CH), flags=1, borderMode=cv2.BORDER_REFLECT
        )
        im = tint(im)
        if ch(0.35):  # table edge: other scene beyond a line
            o = background_simple()
            a = u(0, math.pi * 2)
            c = np.float32([CW * u(0.05, 0.95), CH * u(0.05, 0.95)])
            yy, xx = np.mgrid[0:CH, 0:CW]
            m = ((xx - c[0]) * math.cos(a) + (yy - c[1]) * math.sin(a)) > min(CW, CH) * u(0.15, 0.45)
            im[m] = o[m]
    elif r < 0.80:
        im = tint(cover(photo(), CW, CH), 0.1)
    elif r < 0.90:
        im = np.empty((CH, CW, 3), np.uint8)
        im[:] = paper() if ch(0.6) else R.uniform(10, 240, 3)
    else:
        im = background_simple()
    return im


def background_simple():
    if ch(0.5):
        return tint(cover(photo(), CW, CH), 0.15)
    t = TEX[R.randint(len(TEX))]
    return tint(cover(t, CW, CH))


# A flat rectangle turned in 3-D and projected.
def quad_pose(w, h, size, tilt):
    a = (R.randint(4) * 90 + R.normal(0, 14) if ch(0.7) else u(0, 360)) * math.pi / 180
    t = abs(R.normal(0, tilt)) * math.pi / 180
    t = min(t, 1.0)
    d = u(0, 2 * math.pi)
    p = np.array([[-w, -h], [w, -h], [w, h], [-w, h]], np.float64) / math.hypot(w, h)
    c, s = math.cos(a), math.sin(a)
    p = p @ np.array([[c, s], [-s, c]])
    ax = np.array([math.cos(d), math.sin(d)])
    o = np.array([-ax[1], ax[0]])
    z = (p @ o) * math.sin(t)
    q = np.outer(p @ ax, ax) + np.outer((p @ o) * math.cos(t), o)
    f = u(1.6, 3.5)
    q = q * (f / (f + z))[:, None]
    e = q.max(0) - q.min(0)
    k = size * min(CW / e[0], CH / e[1])
    q = q * k
    q -= (q.max(0) + q.min(0)) / 2
    return q.astype(np.float32)


def warp(d, q, flat=True):
    h, w = d.shape[:2]
    k = max(np.linalg.norm(q[1] - q[0]) / w, np.linalg.norm(q[2] - q[1]) / h)
    if k < 0.6:
        d = cv2.resize(d, None, fx=max(k * 1.2, 0.05), fy=max(k * 1.2, 0.05), interpolation=cv2.INTER_AREA)
        h, w = d.shape[:2]
    M = cv2.getPerspectiveTransform(np.float32([[0, 0], [w, 0], [w, h], [0, h]]), q)
    im = cv2.warpPerspective(d, M, (CW, CH), flags=1, borderMode=cv2.BORDER_REPLICATE)
    m = np.zeros((CH, CW), np.uint8)
    cv2.fillConvexPoly(m, np.round(q * 16).astype(np.int32), 255, cv2.LINE_AA, 4)
    return im, m


def paste(bg, im, m):
    a = (m / 255.0)[:, :, None].astype(np.float32)
    return (bg * (1 - a) + im * a).astype(np.uint8)


def shadow(bg, m, strength):
    k = int(u(2, 28)) * 2 + 1
    s = cv2.GaussianBlur(np.roll(m, (R.randint(-14, 15), R.randint(-14, 15)), (0, 1)), (k, k), 0) / 255.0
    return (bg * (1 - strength * s)[:, :, None]).astype(np.uint8)


def light(im):
    im = im.astype(np.float32)
    yy, xx = np.mgrid[0:CH, 0:CW].astype(np.float32)
    a = u(0, 2 * math.pi)
    g = (xx / CW - 0.5) * math.cos(a) + (yy / CH - 0.5) * math.sin(a)
    im *= (1 + g * u(0, 1.1))[:, :, None]
    for _ in range(R.poisson(0.7)):  # cast shadows
        n = R.randint(3, 8)
        c = np.float32([u(-0.2, 1.2) * CW, u(-0.2, 1.2) * CH])
        r = u(0.2, 0.9) * CW
        an = np.sort(R.uniform(0, 2 * math.pi, n))
        pts = c + np.stack([np.cos(an), np.sin(an)], 1) * r * R.uniform(0.4, 1, (n, 1))
        m = np.zeros((CH, CW), np.float32)
        cv2.fillPoly(m, [pts.astype(np.int32)], 1.0)
        k = int(u(0, 30)) * 2 + 1
        m = cv2.GaussianBlur(m, (k, k), 0)
        im *= (1 - m * u(0.15, 0.62))[:, :, None]
    if ch(0.25):  # glare
        c = (u(0, CW), u(0, CH))
        g = np.exp(-(((xx - c[0]) / u(15, 120)) ** 2 + ((yy - c[1]) / u(15, 120)) ** 2))
        im += (g * u(40, 220))[:, :, None]
    return im


def finger(im, q):
    e = R.randint(4)
    t = u(0.1, 0.9)
    p = q[e] * (1 - t) + q[(e + 1) % 4] * t
    c = q.mean(0)
    d = p - c
    d /= np.linalg.norm(d) + 1e-6
    w = int(u(12, 38))
    a = p - d * u(5, 70)
    b = p + d * u(120, 500)
    m = np.zeros((CH, CW), np.uint8)
    cv2.line(m, tuple(int(v) for v in a), tuple(int(v) for v in b), 255, w * 2, cv2.LINE_AA)
    skin = np.array([u(60, 170), u(90, 200), u(130, 240)])
    t = np.empty((CH, CW, 3), np.float32)
    t[:] = skin
    t += cv2.GaussianBlur(R.normal(0, 60, (CH, CW, 3)).astype(np.float32), (0, 0), 12) * 4
    return paste(shadow(im, m, 0.3), np.clip(t, 0, 255).astype(np.uint8), m)


def sample():
    if ch(0.16):
        return real()
    bg = background()
    for _ in range(R.poisson(1.1)):  # clutter: photo cut-outs, other papers, flat objects
        s = u(0.12, 0.6)
        if ch(0.35):
            d = make_doc()
            q = quad_pose(d.shape[1], d.shape[0], s, 18)
        else:
            d = (
                cover(photo(), 200, 200)
                if ch(0.6)
                else np.full((200, 200, 3), R.uniform(0, 255, 3), np.uint8)
            )
            q = quad_pose(u(0.3, 1), u(0.3, 1), s, 18)
        side = u(0, 2 * math.pi)
        q += np.float32(
            [CW / 2 + math.cos(side) * CW * u(0.35, 0.62), CH / 2 + math.sin(side) * CH * u(0.35, 0.62)]
        )
        im, m = warp(d, q)
        if ch(0.3):  # rounded thing
            m2 = np.zeros_like(m)
            cv2.ellipse(
                m2,
                (tuple(q.mean(0).tolist()), (float(np.ptp(q[:, 0])), float(np.ptp(q[:, 1]))), u(0, 180)),
                255,
                -1,
                cv2.LINE_AA,
            )
            m = m2
        bg = paste(shadow(bg, m, u(0, 0.6)), im, m)
    if ch(0.09):
        return finish(light(bg), np.zeros((CH, CW), np.uint8), None)
    d = make_doc()
    size = (
        (u(0.45, 1.02) if ch(0.6) else u(0.85, 1.04))
        if ch(0.78)
        else (u(0.25, 0.5) if ch(0.8) else u(1.0, 1.12))
    )
    q = quad_pose(d.shape[1], d.shape[0], size, 22)
    e = np.array([CW, CH]) - np.ptp(q, 0)
    q += np.float32([CW / 2, CH / 2]) + np.float32(
        [R.normal(0, 0.22) * max(20, e[0]), R.normal(0, 0.22) * max(20, e[1])]
    ).clip(-CW * 0.33, CW * 0.33)
    im, m = warp(d, q)
    if ch(0.5):  # curl shading
        yy, xx = np.mgrid[0:CH, 0:CW]
        a = u(0, math.pi)
        im = np.clip(
            im
            * (1 + u(0.02, 0.1) * np.sin((xx * math.cos(a) + yy * math.sin(a)) / u(30, 160) + u(0, 6)))[
                :, :, None
            ],
            0,
            255,
        ).astype(np.uint8)
    if ch(0.2):  # open book: a facing page joined along one side, darker at the fold
        i = R.randint(4)
        a, b = q[i], q[(i + 1) % 4]
        out = (a + b) / 2 - q.mean(0)
        f = make_doc() if ch(0.7) else page(400, 560)
        g = u(0.25, 1.0)
        a2, b2 = a + out * 2 * g, b + out * 2 * g
        nq = np.float32([a, b, b2, a2])
        nq += R.normal(0, 4, (4, 2))
        nq[0], nq[1] = a, b
        im2, m2 = warp(
            (
                np.clip(
                    f.astype(np.float32) * 0 + np.array(d[5, 5], np.float32) * u(0.85, 1.05), 0, 255
                ).astype(np.uint8)
                if ch(0.5)
                else f
            ),
            nq.astype(np.float32),
        )
        bg = paste(shadow(bg, m2, u(0, 0.5)), im2, m2)
        n = (b - a) / np.linalg.norm(b - a)
        n = np.array([-n[1], n[0]])
        yy, xx = np.mgrid[0:CH, 0:CW]
        D = np.abs((xx - a[0]) * n[0] + (yy - a[1]) * n[1])
        fold = (1 - u(0.2, 0.6) * np.exp(-D / u(4, 28)))[:, :, None]
        im = (im * fold).astype(np.uint8)
        bg = np.where(m2[:, :, None] > 127, (bg * fold).astype(np.uint8), bg)
    if ch(0.3):  # strong light or shade falling on part of the page only
        yy, xx = np.mgrid[0:CH, 0:CW]
        a = u(0, 2 * math.pi)
        c = q.mean(0) + R.normal(0, 0.25, 2) * np.ptp(q, 0)
        e = ((xx - c[0]) * math.cos(a) + (yy - c[1]) * math.sin(a)) / u(2, 60)
        im = np.clip(
            im * (1 - u(0.1, 0.45) / (1 + np.exp(-e)))[:, :, None] * 1.0
            + (R.uniform(-1, 1, 3) * 18) / (1 + np.exp(-e))[:, :, None],
            0,
            255,
        ).astype(np.uint8)
    if ch(0.18):  # stack / book under it
        o = R.uniform(-9, 9, 2)
        for i in range(R.randint(1, 5)):
            im2 = np.empty_like(bg)
            im2[:] = np.clip(np.array(paper()) * u(0.6, 1), 0, 255)
            _, m2 = warp(
                d[:8, :8], q + np.float32(o * (1 - i * 0.2)) + R.normal(0, 1.5, (4, 2)).astype(np.float32)
            )
            bg = paste(shadow(bg, m2, 0.3), im2, m2)
    bg = paste(shadow(bg, m, u(0, 0.65) if ch(0.85) else 0), im, m)
    if ch(0.16):  # corner folded
        i = R.randint(4)
        a = q[i] * (1 - u(0.02, 0.09)) + 0
        t = u(0.03, 0.1)
        p1 = q[i] + (q[(i + 1) % 4] - q[i]) * t
        p2 = q[i] + (q[(i - 1) % 4] - q[i]) * t
        cv2.fillConvexPoly(bg, np.int32([q[i], p1, p2]), R.uniform(40, 230, 3).tolist(), cv2.LINE_AA)
    for _ in range(R.poisson(0.25)):
        bg = finger(bg, q)
    return finish(light(bg), m, q)


def real():
    b, j, c = SD[0][R.randint(len(SD[0]))]
    im = cv2.imdecode(j, 1)
    c = c.copy()
    k = R.randint(4)
    h, w = im.shape[:2]
    im = np.rot90(im, k).copy()
    x, y = c[:, 0], c[:, 1]
    c = [np.stack([x, y], 1), np.stack([y, w - x], 1), np.stack([w - x, h - y], 1), np.stack([h - y, x], 1)][
        k
    ]
    h, w = im.shape[:2]
    M = cv2.getRotationMatrix2D(c.mean(0).tolist(), R.normal(0, 12), 1)
    e = np.ptp(c, 0)
    s = u(0.5, 1.05) * min(CW / e[0], CH / e[1])
    M *= s
    M[:, 2] += 0
    M = np.vstack([M, [0, 0, 1]])
    cc = cv2.perspectiveTransform(c[None], M.astype(np.float64))[0]
    sh = np.array([CW / 2, CH / 2]) - (cc.max(0) + cc.min(0)) / 2 + R.normal(0, 25, 2)
    M[0, 2] += sh[0]
    M[1, 2] += sh[1]
    im = cv2.warpPerspective(im, M, (CW, CH), flags=1, borderMode=cv2.BORDER_REFLECT_101)
    q = cv2.perspectiveTransform(c[None].astype(np.float64), M)[0].astype(np.float32)
    m = np.zeros((CH, CW), np.uint8)
    cv2.fillConvexPoly(m, np.round(q * 16).astype(np.int32), 255, cv2.LINE_AA, 4)
    return finish(im.astype(np.float32), m, q)


def finish(im, m, q):
    im = im * u(0.5, 1.3) * R.uniform(0.88, 1.12, 3) + u(-15, 15)
    im = np.clip(im, 0, 255).astype(np.uint8)
    im = cv2.resize(im, (W, H), interpolation=cv2.INTER_AREA)
    if ch(0.3):
        im = cv2.GaussianBlur(im, (0, 0), u(0.4, 1.6))
    if ch(0.12):
        k = np.zeros((9, 9), np.float32)
        a = u(0, math.pi)
        cv2.line(
            k,
            (int(4 - 4 * math.cos(a)), int(4 - 4 * math.sin(a))),
            (int(4 + 4 * math.cos(a)), int(4 + 4 * math.sin(a))),
            1,
            1,
        )
        im = cv2.filter2D(im, -1, k / k.sum())
    if ch(0.6):
        im = np.clip(im + R.normal(0, u(1, 11), im.shape), 0, 255).astype(np.uint8)
    if ch(0.1):
        im = cv2.cvtColor(cv2.cvtColor(im, 6), 8)
    if ch(0.4):
        im = cv2.imdecode(cv2.imencode(".jpg", im, [1, int(u(35, 95))])[1], 1)
    m = cv2.resize(m, (W // 2, H // 2), interpolation=cv2.INTER_AREA)
    hm = np.zeros((H // 2, W // 2), np.float32)
    if q is not None:
        yy, xx = np.mgrid[0 : H // 2, 0 : W // 2]
        for x, y in q * np.float32([W / 2 / CW, H / 2 / CH]) - 0.5:
            hm = np.maximum(hm, np.exp(-((xx - x) ** 2 + (yy - y) ** 2) / (2 * 1.6**2)))
    return im[:, :, ::-1].copy(), m, (hm * 255).astype(np.uint8)


if __name__ == "__main__":
    init()
    R.seed(5)
    import time

    t = time.time()
    T = []
    for i in range(48):
        im, m, h = sample()
        v = im[:, :, ::-1].copy()
        mm = cv2.resize(m, (W, H))
        cs, _ = cv2.findContours((mm > 127).astype(np.uint8), 0, 2)
        cv2.drawContours(v, cs, -1, (0, 255, 0), 1)
        hh = cv2.resize(h, (W, H))
        v[hh > 120] = (0, 0, 255)
        T.append(v)
    print((time.time() - t) / 48, "s each")
    cv2.imwrite(P + "/examples.jpg", np.vstack([np.hstack(T[i : i + 8]) for i in range(0, 48, 8)]))
