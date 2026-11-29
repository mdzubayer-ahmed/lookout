# ADR-0002: Samsung LittleBit (sub-1-bit LLM compression): evaluated, not shipped

Status: accepted (2026-11-29). Owner: on-device-ai-engineer.

## What it is
Samsung Research's **LittleBit** (NeurIPS 2025, arXiv 2506.13771) and **LittleBit-2** (ICML 2026, arXiv
2603.00042). Each weight matrix is factorised into low-rank latent factors, which are then binarised;
learned row/column/latent scales ("multi-scale compensation") restore magnitude. It is trained with QAT
(Dual-SVID initialisation, residual compensation; LittleBit-2 adds an internal latent rotation with
Joint-ITQ). Headline result: ~0.1 bits per weight, Llama2-13B in under 0.9 GB, Llama2-70B under 2 GB;
claimed potential 11.6x speed-up over FP16. Code: github.com/SamsungLabs/LittleBit (CC BY-NC 4.0).

## Why we do not ship it in Lookout (deadline Dec 7)
1. **No mobile runtime.** The repo is PyTorch/Hugging Face training and evaluation only. There is no
   LiteRT, MediaPipe, llama.cpp/GGUF or Android kernel. Running it on a phone would need custom binary
   GEMM kernels and a new runtime, which is a research project of its own.
2. **Compression needs GPU training.** QAT for several epochs on a CUDA GPU (DeepSpeed for multi-GPU).
   Our cloud agents have no GPU.
3. **Small models lose the most.** Published results are on 7B–70B models. At 0.1 bpp quality is clearly
   degraded (reported perplexity ~23.7). For a 0.27–0.6B model, int4 already gives a 345 MB file, so
   sub-1-bit would save ~300 MB at a large accuracy cost.
4. **License:** non-commercial. Fine for coursework, but it rules it out as a default dependency.

## What we take from it
The idea that matters for us is "spend bits where they matter and keep the runtime simple". We apply it
with what the supported runtime can run: int4 weights, a tiny specialised model (FunctionGemma 270M),
and a cascade so most requests never touch the model (ADR-0001).

## Optional research spike (only if every core feature is done)
`tools/ai/littlebit_spike.md`: run LittleBit on Qwen3-0.6B in a free Colab/Kaggle GPU for 1 epoch at 1.0
and 0.55 bpp, measure perplexity and our fixture accuracy against the int4 baseline, and report the
numbers. Not wired into the app.
