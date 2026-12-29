# Handwriting reader training

How the files in `android/app/src/main/assets/handwriting/` were made. Nothing here is part of the app.

PP-OCRv6 (PaddlePaddle, Apache 2.0) already reads handwriting better than the model used before. Its
medium reader was cut down to Latin letters and trained further on photographed notes and on lines
drawn in handwriting fonts. Its small finder is used as it comes.

| Put in the data folder | From | Licence |
|---|---|---|
| `reader.onnx`, `reader.yml` | huggingface.co/PaddlePaddle/PP-OCRv6_medium_rec_onnx (`inference.onnx`, `.yml`) | Apache 2.0 |
| `finder.onnx` | huggingface.co/PaddlePaddle/PP-OCRv6_small_det_onnx (`inference.onnx`) | Apache 2.0 |
| `train0.parquet`, `train1.parquet` | huggingface.co/datasets/radhakrishnadeshpande/gnhk-pagelevel (`train-00000`, `-00001`) | GNHK by GoodNotes, CC BY 4.0 |
| `fonts/*.ttf` | 143 handwriting fonts from npm `@fontsource/*`, converted from woff2 with fonttools | OFL 1.1, Apache 2.0 |
| `gutenberg/*.txt` | NLTK's `gutenberg` corpus | public domain |

    export HANDWRITING_DATA=/path/to/data
    python net.py                  # start.onnx, letters.txt
    python prepare.py              # pieces of notes
    python train.py                # trained.onnx
    python blend.py start.onnx trained.onnx blend_ 0.3,0.4,0.5,0.6
    python export.py blend_0.5.onnx reader16.onnx 48 400
    python export.py finder.onnx finder16.onnx 640 640

`words.txt` comes from npm `wordlist-english` 1.2.1 (SCOWL, sizes 10 to 60, all dialects).

Needs PyTorch, OpenCV, Pillow, PyYAML, pyarrow, onnx and onnxruntime. No graphics card needed.
