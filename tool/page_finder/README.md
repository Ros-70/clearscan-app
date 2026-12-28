# Page finder training

How `android/app/src/main/assets/page_finder/model.onnx` was made. Nothing here is part of the app.

The network learns from random drawn scenes: a page, card or receipt in a random position on a random
surface, with clutter, shadows, glare, fingers, folds, blur and noise. The exact corners are known
because the scene was drawn. About one scene in six is a real video frame instead.

| Put in the data folder | From | Licence |
|---|---|---|
| `acg1.tar`, `acg3.tar` | huggingface.co/datasets/nyuuzyou/ambientcg (`dataset_01`, `dataset_03`) | ambientCG, CC0 |
| `oi0.parquet`, `oi1.parquet` | huggingface.co/datasets/Fhrozen/openimages-narratives-v2 (`train_0-00000`, `-00001`) | Open Images, CC BY 4.0 / CC BY 2.0 |
| `sd0.parquet`, `sd3.parquet`, `sd6.parquet` | huggingface.co/datasets/dronefreak/SmartDoc2015-Page-Detection (`test-00000`, `-00003`, `-00006`) | SmartDoc 2015, CC BY 4.0 |
| `mnv3l.safetensors`, `mnv3s.safetensors` | huggingface.co/timm (`mobilenetv3_large_100.ra_in1k`, `mobilenetv3_small_100.lamb_in1k`) | Apache 2.0 |

    export PAGE_FINDER_DATA=/path/to/data
    python prepare.py
    python scenes.py                      # examples.jpg, to look at
    python make_pool.py p1 24000 1
    python make_pool.py p2 14000 2
    python train.py page l 85 24 0.0025 p1,p2
    python export.py page l model.onnx

`p1` was drawn before open books and part-shaded pages were added to `scenes.py`, so redoing it gives a
slightly different mix. Expect a similar model, not an identical one.

Needs PyTorch, timm, OpenCV, pyarrow, onnx and onnxruntime. No graphics card needed.
