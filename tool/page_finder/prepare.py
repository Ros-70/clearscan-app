"""Turns the downloaded data sets (see README.md) into the pickles scenes.py uses."""

import os, tarfile, io, cv2, numpy as np, pyarrow.parquet as pq, pickle, sys

P = os.environ.get("PAGE_FINDER_DATA", "data")
tex = []
for t in ("acg1.tar", "acg3.tar"):
    with tarfile.open(f"{P}/{t}") as T:
        for m in T:
            if m.name.endswith("_Color.jpg"):
                im = cv2.imdecode(np.frombuffer(T.extractfile(m).read(), np.uint8), 1)
                if im is not None:
                    tex.append(
                        (m.name.split("_")[0], cv2.resize(im, (512, 512), interpolation=cv2.INTER_AREA))
                    )
print("tex", len(tex), [t[0] for t in tex[:20]])
pickle.dump(tex, open(P + "/tex.pkl", "wb"))
ph = []
for f in ("oi0", "oi1"):
    for b in pq.ParquetFile(f"{P}/{f}.parquet").iter_batches(64, columns=["image"]):
        for r in b.to_pylist():
            d = r["image"]
            d = d["bytes"] if isinstance(d, dict) else d
            im = cv2.imdecode(np.frombuffer(d, np.uint8), cv2.IMREAD_REDUCED_COLOR_2)
            if im is None:
                continue
            k = 420 / min(im.shape[:2])
            im = cv2.resize(im, None, fx=k, fy=k, interpolation=cv2.INTER_AREA) if k < 1 else im
            ph.append(cv2.imencode(".jpg", im, [1, 88])[1])
print("photos", len(ph))
pickle.dump(ph, open(P + "/ph.pkl", "wb"))
fr = []
docs = []
seen = set()
for f in ("sd0", "sd3", "sd6"):
    F = pq.ParquetFile(f"{P}/{f}.parquet")
    k = 0
    bg = set()
    for b in F.iter_batches(64, columns=["image", "corners", "rejected", "background", "document"]):
        for r in b.to_pylist():
            k += 1
            if k % 4 or r["rejected"]:
                continue
            im = cv2.imdecode(np.frombuffer(r["image"]["bytes"], np.uint8), 1)
            c = np.array(r["corners"], np.float32)
            bg.add(r["background"])
            key = (r["document"], k // 40)
            if key not in seen:
                seen.add(key)
                o = cv2.getPerspectiveTransform(c, np.float32([[0, 1000], [0, 0], [700, 0], [700, 1000]]))
                docs.append(cv2.imencode(".jpg", cv2.warpPerspective(im, o, (700, 1000)), [1, 88])[1])
            s = 640 / 1920
            fr.append(
                (
                    r["background"],
                    cv2.imencode(
                        ".jpg", cv2.resize(im, None, fx=s, fy=s, interpolation=cv2.INTER_AREA), [1, 90]
                    )[1],
                    c * s,
                )
            )
    print(f, k, bg, len(fr), len(docs))
pickle.dump((fr, docs), open(P + "/sd.pkl", "wb"))
