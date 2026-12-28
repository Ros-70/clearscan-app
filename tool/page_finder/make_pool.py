"""python make_pool.py NAME COUNT SEED: pre-draws scenes, on four processes."""

import sys, cv2, numpy as np, scenes as gen, multiprocessing as mp

name, N, seed = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
P = gen.P


def job(a):
    i0, i1 = a
    gen.init()
    gen.R.seed(seed * 1000003 + i0)
    gen.random.seed(seed * 7 + i0)
    X, M, K = [np.load(f"{P}/{name}_{k}.npy", mmap_mode="r+") for k in "xmk"]
    for i in range(i0, i1):
        while True:
            try:
                X[i], M[i], K[i] = gen.sample()
                break
            except (cv2.error, ValueError, ZeroDivisionError):
                pass


if __name__ == "__main__":
    for k, s in (("x", (N, 320, 256, 3)), ("m", (N, 160, 128)), ("k", (N, 160, 128))):
        np.lib.format.open_memmap(f"{P}/{name}_{k}.npy", "w+", np.uint8, s).flush()
    gen.init()
    with mp.get_context("fork").Pool(4) as p:
        for n, _ in enumerate(p.imap_unordered(job, [(i, min(N, i + 200)) for i in range(0, N, 200)])):
            if n % 20 == 0:
                print(n * 200, flush=True)
    print("DONE")
