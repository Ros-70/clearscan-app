# Handwriting reader

| File | What |
|---|---|
| `finder.onnx` | marks where the writing is: PP-OCRv6 small detection, by PaddlePaddle (Apache 2.0), stored in 16 bits |
| `reader.onnx` | reads one piece of writing: PP-OCRv6 medium recognition, by PaddlePaddle (Apache 2.0), cut down to Latin letters and trained further for this app |
| `letters.txt` | the reader's letters, one per line, in order |
| `words.txt` | dictionary: SCOWL word lists; a number on its own line says how rare the words below it are. See `words-copyright.txt` |

Trained on the GNHK dataset (Lee, Chung and Lee, "GNHK: A Dataset for English Handwriting in the Wild",
ICDAR 2021; CC BY 4.0) and on lines drawn in open handwriting fonts. It contains no pictures.
`tool/handwriting/` has the training code and method.
