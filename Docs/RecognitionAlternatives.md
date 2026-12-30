# Native offline formula-recognition candidates

Assessment date: **2026-12-31**. This is a source, model-metadata and license
review, not recognition acceptance. No model weights were downloaded, no new
dependency was integrated, and no Core ML/ONNX model was compiled or executed.
Only public author/upstream sources and small configuration/license files were
read. The existing Vision and PencilKit failures remain recorded in
[RecognitionVerification.md](RecognitionVerification.md); their cause is not
inferred from this assessment. The earlier Tesseract experiment was not repeated.

## Decision

| Candidate | Native route supported by the reviewed evidence | Decision for Axiom |
| --- | --- | --- |
| PP-FormulaNet_plus-L, published Core ML pack v2 | An existing Swift/Core ML encoder and stateful decoder implementation, with pinned upstream weights and converted-file hashes | **First bounded native probe candidate.** The model package and host-app source have different licenses; handwritten accuracy remains unmeasured. |
| UniMERNet tiny, implementation 0.2.3 | Official image-to-LaTeX model and printed/handwritten evaluation; the reviewed official implementation runs in Python/PyTorch | **Keep as a quality/reference candidate.** No verified native export or in-process Axiom runtime path yet. |
| RapidLaTeXOCR 0.0.9 / LaTeX-OCR ONNX models | Released encoder/decoder/resizer ONNX files; ONNX Runtime has a native macOS ARM64 C/C++ route | **Do not select the released weights now.** Upstream weight licensing differs from the code license, and the converted-weight provenance/license is insufficiently established. |

The first candidate provides the clearest existing native route. None of these
findings completes image or handwritten formula recognition. A model's LaTeX
is an unverified input proposal: it must retain provenance and remain correctable
before the shared mathematical engine evaluates it.

## 1. PP-FormulaNet_plus-L through Core ML

### Versions, source and license boundary

- Published converted model: [OhMyShot formula pack v2](https://huggingface.co/MoraxCheng/ohmyshot-ppformulanet-plus-l-coreml/tree/a994339cda5fe6ba90170981219395dfb025332b),
  revision `a994339cda5fe6ba90170981219395dfb025332b`.
- Original formula model: PaddlePaddle
  [`PP-FormulaNet_plus-L_safetensors`](https://huggingface.co/PaddlePaddle/PP-FormulaNet_plus-L_safetensors/tree/6cc004a8e91ea3f3819b05317f40b290cbe99c2b),
  revision `6cc004a8e91ea3f3819b05317f40b290cbe99c2b`.
- Optional formula-region detector: PaddlePaddle
  [`PP-DocLayoutV3_safetensors`](https://huggingface.co/PaddlePaddle/PP-DocLayoutV3_safetensors/tree/e4f489dc536556fc1be02b973ba06756e0d4a2ac),
  revision `e4f489dc536556fc1be02b973ba06756e0d4a2ac`.
- Reviewed conversion/runtime source: [OhMyShot](https://github.com/MMFoundation/OhMyShot/tree/7daa8fbe92b5fff61188f232c6b65641c2b6ef25),
  commit `7daa8fbe92b5fff61188f232c6b65641c2b6ef25`.

The model publisher's [LICENSE.txt](https://huggingface.co/MoraxCheng/ohmyshot-ppformulanet-plus-l-coreml/blob/a994339cda5fe6ba90170981219395dfb025332b/LICENSE.txt)
explicitly identifies the Paddle models and their Apache-2.0 terms, original
revisions, quantization, conversion changes, tokenizer and configuration. The
Paddle organization also labels the original formula weights Apache-2.0.
The **OhMyShot application/conversion repository is GPL-3.0**, a separate license
from its published model package. Its Swift reader must not be copied into
Axiom under an assumed permissive code license. A future probe can use the
documented model interface with an independently implemented native adapter;
any redistribution of upstream source must retain its actual applicable terms.

### Actual native path and reproducibility evidence

The reviewed [FormulaReader.swift](https://github.com/MMFoundation/OhMyShot/blob/7daa8fbe92b5fff61188f232c6b65641c2b6ef25/Packages/OhMyShotKit/Sources/OMSOCR/FormulaReader.swift)
imports Core ML, invokes the image encoder using `MLModel.prediction`, creates
decoder state, and repeatedly calls the decoder with that state. The published
configuration selects `cpuOnly`. This is a concrete in-process native API path;
it does not demonstrate that Axiom has loaded or run those models.

The author's [conversion program](https://github.com/MMFoundation/OhMyShot/blob/7daa8fbe92b5fff61188f232c6b65641c2b6ef25/Tools/model-packs/formula_pack.py)
splits the encoder/decoder, converts ML programs for macOS 15+, and checks
intermediate outputs against its PyTorch reference. Its
[development environment instructions](https://github.com/MMFoundation/OhMyShot/blob/7daa8fbe92b5fff61188f232c6b65641c2b6ef25/Tools/l3-spike/README.md)
pin `torch==2.14.1`, `torchvision==0.29.1`, `transformers==5.18.0` and
`coremltools==9.0`, with a dependency-resolution date cutoff. The conversion
uses Python during development; the reviewed Swift inference path does not.
These instructions are a reproducibility starting point, not an Axiom-verified
rebuild: a complete transitive dependency lock, conversion execution, output
hash comparison and actual target-OS compilation are still required.

The author's [model manifest](https://github.com/MMFoundation/OhMyShot/blob/7daa8fbe92b5fff61188f232c6b65641c2b6ef25/Packages/OhMyShotKit/Sources/OMSCore/ModelPacks/ModelPack.swift)
lists 13 files totalling **218602440 bytes**. Excluding the three layout-package
files gives **184932894 bytes** for formula recognition and its accompanying
metadata. This arithmetic describes published file sizes, not peak RAM, and
the subset is not itself a verified ready-to-run Axiom package.

| Published weight file | Bytes | Published SHA256 |
| --- | ---: | --- |
| `encoder.mlpackage/Data/com.apple.CoreML/weights/weight.bin` | 101601728 | `3c298327ddbbf36e713c5f11422121098eff897abd28918d978b3d2dc161b694` |
| `decoder.mlpackage/Data/com.apple.CoreML/weights/weight.bin` | 82426720 | `7e3e7ea8340e989d2e0c2b0d0b81955e6c3a2a6da47a83c17bef2f7ed49d712c` |
| `layout.mlpackage/Data/com.apple.CoreML/weights/weight.bin` | 33164480 | `6c86ccbdef3ff798bd6c3507a115c0f04469afaa48f8ca4b0365070153b595a8` |

These weight hashes were checked against the publisher's manifest and the
[Hugging Face metadata API](https://huggingface.co/api/models/MoraxCheng/ohmyshot-ppformulanet-plus-l-coreml?blobs=true),
not recomputed from downloaded weights. Two small files **were** fetched at the
fixed revision and their bytes hashed locally:

- `config.json`, 1068 bytes, SHA256
  `4c3cb1ebce4f5c5278abf381dd7bec0822c7cec1047bd88329df713d9346e1e2`.
- `LICENSE.txt`, 13357 bytes, SHA256
  `ba28caa1f2207e9975828cd4e3f657ca0f61399dde7de4b2ee7ec18aa35fa6c8`.

### Coverage and material limits

The publisher's [model card](https://huggingface.co/MoraxCheng/ohmyshot-ppformulanet-plus-l-coreml)
reports testing 40 LaTeX-rendered formulas across resolution, color and font
variants. Its [actual corpus list](https://github.com/MMFoundation/OhMyShot/blob/7daa8fbe92b5fff61188f232c6b65641c2b6ef25/Tools/l3-spike/formulas.txt)
contains fractions, indexed roots, matrices, cases, integrals and sums. That is
useful evidence of the tested structures, but it is neither Axiom measurement
nor a handwritten-image corpus. No handwritten performance is accepted here.

The checked configuration takes a 768-by-768 RGB image and has a **1024-step
decoder cache**. Paddle's [module documentation](https://github.com/PaddlePaddle/PaddleOCR/blob/main/docs/version3.x/module_usage/formula_recognition.en.md)
describes plus-M/L support for Chinese formulas and an upstream maximum of
2560 predicted tokens. The converted cache is consequently a real narrower
limit; cache exhaustion, repetition stopping and deadline expiry must remain
visible failures/incomplete proposals, never successful truncated formulas.
Quantization, preprocessing of faint fraction bars, multiple formulas, long
arrays and arbitrary handwriting require independent target-device tests.

## 2. UniMERNet tiny

The official [UniMERNet repository](https://github.com/opendatalab/UniMERNet/tree/5a2c80d96b1d2dba447ff18d873e5fb73ba03c35)
was reviewed at commit `5a2c80d96b1d2dba447ff18d873e5fb73ba03c35`.
Its package version is **0.2.3**, with Apache-2.0 code. The authors' linked
[`wanderkid/unimernet_tiny`](https://huggingface.co/wanderkid/unimernet_tiny/tree/3f09ac4b1cd583be47ea20a7d7daef839473028a)
model revision is `3f09ac4b1cd583be47ea20a7d7daef839473028a`, also labelled
Apache-2.0. The Hub metadata records `unimernet_tiny.pth` as 430075701 bytes,
LFS SHA256 `6f7608624e2d7549c7f0f05fcfbe073ae521328cf70f1d46374d96f9881d7371`.
This is a published hash; the weight file was not downloaded or executed.

The authors' [paper, revision 2](https://arxiv.org/abs/2404.15254v2), describes
evaluation across simple/complex printed, screen-captured and handwritten
expressions. This makes it a more relevant handwriting quality candidate than
a generic line-text recognizer. It does not establish Axiom accuracy.

The reviewed official runtime is Python/PyTorch, including a Transformers
decoder; its project pins Transformers 4.42.4 but leaves several dependencies
as version ranges. No official Core ML package or verified native C/C++ export
was established in this review. A conversion would need encoder and iterative
decoder parity, preprocessing/tokenizer parity, actual ARM64 execution, complete
dependency locking and license notices. **Do not embed the current Python
runtime or claim that an export automatically supplies this native path.**
Keep this candidate for an independent quality comparison if the first probe's
handwritten recognition is insufficient.

## 3. RapidLaTeXOCR / LaTeX-OCR through ONNX Runtime

[RapidLaTeXOCR 0.0.9](https://github.com/RapidAI/RapidLaTeXOCR/tree/d3d55c791bf082cb08c2ea8b1fe8a56f5ada4309)
is commit `d3d55c791bf082cb08c2ea8b1fe8a56f5ada4309`, with MIT code. Its
[model-asset release v0.0.0](https://github.com/RapidAI/RapidLaTeXOCR/releases/tag/v0.0.0)
contains encoder, decoder, resizer ONNX files and a tokenizer. The release API
reported no asset digest for these older files; no weight SHA256 was verified
in this review. The Python wrapper itself does not meet Axiom's runtime rule.

A native runtime route exists independently:
[ONNX Runtime's official build instructions](https://onnxruntime.ai/docs/build/inferencing.html)
describe a shared library for macOS ARM64 and C/C++ APIs. At the review date,
[release 1.32.0](https://github.com/microsoft/onnxruntime/releases/tag/v1.32.0)
publishes `onnxruntime-osx-arm64-1.32.0.tgz` with release SHA256
`8ddca23f532b9d4fbb279ba9b08dab6c0ac94fdc9aec2eb44a1db7049216c043`.
No archive was downloaded, linked or called here. A native decoder and the
actual graph/operator support would still need verification.

The decisive unresolved issue is **weight licensing**. The original LaTeX-OCR
author's [weights release v0.0.1](https://github.com/lukas-blecher/LaTeX-OCR/releases/tag/v0.0.1)
explicitly labels those weights **CC BY-NC-SA 4.0**, although the project's
software is MIT. RapidLaTeXOCR identifies its models as conversions of
LaTeX-OCR. Its MIT source license does not establish a different license for
derived weights. Until exact converted-weight provenance and applicable terms
are established, these assets do not satisfy the project's requirement for a
clearly compatible redistributable dependency. This is a rejection of the
currently evidenced weight route, not a claim that ONNX Runtime cannot execute
formula models. Handwritten accuracy was also not established.

## Next bounded verification

The recommended next experiment is one isolated **native Core ML** probe of
candidate 1, with its pinned model bytes and notices verified before loading.
It must retain actual model/version/compute-unit provenance, raw LaTeX and
termination reason, and compare the unchanged Build45 images plus an independent
printed/handwritten set containing fractions, roots, scripts, matrices and
cases. Measure cold/warm latency and peak memory on physical Apple Silicon;
compare the converted model against the pinned upstream reference on the same
inputs. A successful load or model conversion is not an accuracy result.

No candidate should silently turn an image-model prediction into verified
mathematics. Keep original pixels/strokes, explicit correction, uncertainty,
resource limits and the existing shared-engine domain checks. This experiment,
model redistribution and product integration have **not** been performed.
