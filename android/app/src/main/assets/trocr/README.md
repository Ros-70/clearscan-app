# Handwriting model

TrOCR small, handwritten (Microsoft, MIT licence), converted to ONNX by Xenova.
Source: https://huggingface.co/Xenova/trocr-small-handwritten
Revision: 02bea33ca09a70e2e2d91140a7e6e1a729606a5b

| File | Original | Notes |
|---|---|---|
| encoder.onnx | onnx/encoder_model_fp16.onnx | the int8 one is smaller but much less accurate |
| decoder.onnx | onnx/decoder_model_quantized.onnx | |
| vocab.txt | tokenizer.json | token text, one per line; line number = token id |

Paper: Li et al., "TrOCR: Transformer-based Optical Character Recognition with
Pre-trained Models", 2021 (arXiv:2109.10282).
