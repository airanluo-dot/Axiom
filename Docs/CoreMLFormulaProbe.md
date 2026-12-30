# Isolated native Core ML formula probe

Status on **2026-12-31**: Build48's fixed Swift probe actually compiled and ran
on ARM64 macOS 27.0.1. All six original images completed with EOS: six encoder
and 211 decoder calls. `CoreMLFormulaProbeResults.md` and the unchanged evidence
ZIP retain complete outputs, timing, image review and downstream parser failures.
This does not establish broad accuracy, handwriting, physical-device performance
or product acceptance. Build49's separate product adapter is documented in
`FormulaImageRecognition.md` and needs its own execution evidence.

The original experiment is separate from `AxiomRecognition`; Build49 selects
its fixed model for a distinct explicit formula-image operation. The original Vision/PencilKit failures remain unresolved until
actual evidence establishes an effective implementation. The probe cannot
satisfy the full recognition acceptance gate by itself.

## Model, bytes and license

The source of truth is
[`ThirdParty/formula-model-probe.lock.json`](../ThirdParty/formula-model-probe.lock.json).
It records a URL, size and SHA256 for every required file and the real model
input/output/state declarations.

- Converted Apache-2.0 package: [`MoraxCheng/ohmyshot-ppformulanet-plus-l-coreml`](https://huggingface.co/MoraxCheng/ohmyshot-ppformulanet-plus-l-coreml/tree/a994339cda5fe6ba90170981219395dfb025332b),
  revision `a994339cda5fe6ba90170981219395dfb025332b`, configuration format 2.
- Original Paddle formula model: [`PaddlePaddle/PP-FormulaNet_plus-L_safetensors`](https://huggingface.co/PaddlePaddle/PP-FormulaNet_plus-L_safetensors/tree/6cc004a8e91ea3f3819b05317f40b290cbe99c2b),
  revision `6cc004a8e91ea3f3819b05317f40b290cbe99c2b`.
- Exact publisher notice:
  [`pp-formulanet-coreml-LICENSE.txt`](../ThirdParty/Licenses/pp-formulanet-coreml-LICENSE.txt),
  13357 bytes, SHA256
  `ba28caa1f2207e9975828cd4e3f657ca0f61399dde7de4b2ee7ec18aa35fa6c8`.

All **10 selected files, 184932894 bytes in total**, were downloaded and their
actual bytes hashed on the Linux development host. The encoder weight file is
101601728 bytes with SHA256
`3c298327ddbbf36e713c5f11422121098eff897abd28918d978b3d2dc161b694`;
the decoder weight file is 82426720 bytes with SHA256
`7e3e7ea8340e989d2e0c2b0d0b81955e6c3a2a6da47a83c17bef2f7ed49d712c`.
These are locally recomputed hashes, not merely LFS pointer metadata. The full
original 727633048-byte safetensors weights were **not** downloaded or executed;
the lock labels their published hash separately. The optional layout detector
is not part of this probe.

The published model notice identifies the Apache-2.0 upstream models and the
conversion/quantization changes. The OhMyShot host and conversion repository
has a separate GPL-3.0 code license. This probe does not copy or link its Swift
reader, converter or host code. The adapter is independently written using
model/configuration data, the Apache upstream preprocessing contract and Apple
framework APIs. Model notice retention does not relicense host-app source.

## Actual interface inspection

Both downloaded `model.mlmodel` files were parsed as protobuf specifications:
they are specification version 9, `mlProgram` models. This is file inspection,
not Core ML execution. The inspection used the isolated development-only
`coremltools==9.0` protobuf declarations and `protobuf==4.25.5`.

| Model/feature | Actual type | Actual shape |
| --- | --- | --- |
| Encoder `pixel_values` | Float16 | `[1, 3, 768, 768]` |
| Encoder outputs / decoder inputs `cross_k`, `cross_v` | Float16 | `[8, 1, 16, 144, 32]` |
| Decoder `ids` | Int32 | `[1, 1]` |
| Decoder `pos` | Int32 | `[1]` |
| Decoder `mask` | Float16 | `[1, 1, 1, 1024]` |
| Decoder `next` | Int32 | `[1, 1]` |
| Decoder `logits` | Float16 | `[1, 1, 50000]` |
| Decoder states `k_cache`, `v_cache` | Float16 | `[8, 1, 16, 1024, 32]` |

The Swift program compares the loaded model's complete input/output/state
contract against the lock before predicting. Apple declares
[`MLStateConstraint.bufferShape`](https://developer.apple.com/documentation/coreml/mlstateconstraint/buffershape-4zb3w)
as `[Int]` in Swift; it differs from the NSNumber shape API on ordinary
multiarray constraints.

The actual vocabulary contains 50000 tokens. The graph's `next` output is the
argmax of logits. Decoding starts with token 2 at position 0; the graph applies
its own positional embedding offset. Each image gets a fresh
[`makeState()`](https://developer.apple.com/documentation/coreml/mlmodel/makestate())
state, whose buffers Core ML initializes to zero. Calls using that state are
strictly serialized, as required by Apple's
[`MLState`](https://developer.apple.com/documentation/coreml/mlstate) contract.

The program sends position values only from 0 through 1023. The mask is zero
through the current position and negative infinity afterward. Every returned
token ID and token string is retained, including EOS/special tokens. Tokens
below 23 are omitted only from the decoded text, according to the model's
tokenizer configuration. Non-special tokens are reversed through the GPT-2
byte mapping, joined as one byte stream, and decoded as UTF-8 once; decoding
individual token fragments would break characters spanning token boundaries.
Unexpected special tokens and invalid UTF-8 remain visible in the result.

EOS, maximum steps, repeated suffixes, deadlines and thrown errors are recorded
separately. Repetition detection uses the published threshold of eight repeated
suffix blocks, with block lengths up to 64. Partial output is retained without
trimming it into an apparently complete formula.

## Preprocessing and its remaining parity limitation

The fixed original model's `processor_config.json`, `tokenizer_config.json`
and `generation_config.json` were fetched and hashed. Their references are in
the lock. The preprocessing order was independently checked against the
Apache-2.0 [Transformers 5.18.0 implementation](https://github.com/huggingface/transformers/blob/v5.18.0/src/transformers/models/pp_formulanet/image_processing_pp_formulanet.py)
and its [image transformations](https://github.com/huggingface/transformers/blob/v5.18.0/src/transformers/image_transforms.py),
plus the fixed Torchvision 0.29.1
[color](https://github.com/pytorch/vision/blob/v0.29.1/torchvision/transforms/v2/functional/_color.py)
and [geometry](https://github.com/pytorch/vision/blob/v0.29.1/torchvision/transforms/v2/functional/_geometry.py)
implementations.

The native probe performs these observable steps:

1. Decode the actual input with Image I/O, composite transparency over white,
   and accept only upright EXIF orientation 1. The original file is untouched.
2. Inspect border luminance and invert dark-background pixels when it falls
   below the model configuration's 128 threshold.
3. Compute UInt8 grayscale for the crop mask. Normalize that mask using its
   actual minimum/maximum, and retain pixels below 200. A constant image keeps
   its full bounds instead of dividing by zero or producing an empty crop.
4. Preserve aspect ratio while scaling the short edge to 768, then make a
   second thumbnail pass so the long edge is at most 768. Positive dimensions
   use integer truncation, matching the upstream dimension rules.
5. Center the result on a 768-square image with **raw pixel value zero** padding.
   Odd unused pixels go to the bottom/right. Rescale and apply per-channel
   mean `0.7931` and standard deviation `0.1738`, then store the NCHW input as
   Float16. Padding after normalization would be a different input and is not
   used.

**Core Graphics medium/high interpolation is not asserted to equal the
upstream antialiased bilinear/bicubic kernels.** It is the native sampling
implementation chosen for this first execution probe. Color conversion,
grayscale rounding, alpha handling and sampling can affect model predictions.
The result therefore reports `torchvisionPixelParityVerified: false`, every
crop/resize dimension, tensor layout and hashes of the actual RGB/tensor
storage. It also writes a PNG of each prepared input. Check these images for
orientation, crop, fraction bars and padding on the first Mac run. A wrong
prediction does not, by itself, distinguish model quality from preprocessing
differences. A subsequent controlled reference comparison must resolve that
question before product selection or acceptance.

## Six unchanged Build45 inputs

The preparation program verifies and extracts these exact members of
[`Native-Build45-Fixtures.zip`](Evidence/Native-Build45-Fixtures.zip). The archive
is 107368 bytes with SHA256
`f041bbdbe018fac0f14dcad26131bc94a2a1543cfa89e8896d619eae049c0863`.
Its evidence originates from workflow `52837681674`, job `163564471107`,
artifact `18278527208`, commit `67fbec61a188e167b0658f22d75001e2324423a6`.
Every selected member's original hash is pinned in the probe lock.

| Input | Independent reference / role |
| --- | --- |
| `printed-text.png` | Text control: `Axiom 12345`; not a single mathematical formula |
| `printed-two-dimensional.png` | Three unconnected items: `(x+1)/2`, `x^2`, `sqrt(x+1)`; not one expression with an implied joining operator |
| `swiftmath-fraction.png` | Single formula: `1/2` |
| `swiftmath-indexed-root.png` | Single formula: `root(8,3)` |
| `swiftmath-matrix.png` | Single formula: `matrix([[1,2],[3,4]])` |
| `swiftmath-cases.png` | Single formula: `{x<0:-x,x>=0:x}` |

The latter four references are the expressions used by the original real
SwiftMath rendering test. The first two are the unchanged images on which
Vision failed. No new source image is generated for the probe. Reference
expressions are copied into the receipt for independent review and are never
passed into preprocessing, inference, stopping or tokenizer decoding.
The Swift program does not claim mathematical equivalence of LaTeX strings;
the shared Axiom engine and structural review must inspect actual outputs
separately. A formula image model is also not automatically a replacement for
ordinary text OCR or PencilKit stroke recognition.

## Reproduce preparation and native execution

Run from the existing repository root. Preparation uses only the Python
standard library and downloads into the already ignored `artifacts/` tree:

```sh
python3 script/prepare_formula_model_probe.py \
  --cache artifacts/formula-model-probe/model \
  --fixtures artifacts/formula-model-probe/fixtures \
  --output artifacts/formula-model-probe/preparation.json
```

Existing files are hashed before reuse. A wrong size or checksum fails instead
of being accepted. Add `--verify-only` to prohibit all network downloads and
require an already populated model cache. The archive extraction remains local
and retains the original bytes. Success means preparation only; its receipt
explicitly sets `nativeInferenceExecuted` and `acceptanceClaim` to false.

On macOS 27 with Apple Silicon and Xcode 27, compile this independent executable
without building the Axiom package:

```sh
xcrun --sdk macosx swiftc -parse-as-library -O -swift-version 6 \
  -target arm64-apple-macos27.0 \
  script/probe_coreml_formula.swift -o artifacts/formula-model-probe/probe

artifacts/formula-model-probe/probe \
  --model-dir artifacts/formula-model-probe/model \
  --lock ThirdParty/formula-model-probe.lock.json \
  --image artifacts/formula-model-probe/fixtures/printed-text.png \
  --image artifacts/formula-model-probe/fixtures/printed-two-dimensional.png \
  --image artifacts/formula-model-probe/fixtures/swiftmath-fraction.png \
  --image artifacts/formula-model-probe/fixtures/swiftmath-indexed-root.png \
  --image artifacts/formula-model-probe/fixtures/swiftmath-matrix.png \
  --image artifacts/formula-model-probe/fixtures/swiftmath-cases.png \
  --output artifacts/formula-model-probe/result.json \
  --max-steps 1024 --timeout-seconds 120
```

The executable uses framework model compilation/loading, `.cpuOnly` and
in-process encoder/stateful decoder calls. It requires no Python runtime,
network service or external process during inference. Apple documents
[`compileModel(at:)`](https://developer.apple.com/documentation/coreml/mlmodel/compilemodel(at:))
and synchronous
[`prediction(from:using:)`](https://developer.apple.com/documentation/coreml/mlmodel/prediction(from:using:)-97bu1).

The result includes actual loaded interfaces, file/image hashes, raw IDs and
token strings, raw decoded LaTeX, UTF-8 validity, individual decoder step times,
encoder/preparation/model compile/load timings, termination reason and native
error domain/code/text. Images under `prepared/` show the real preprocessing
output. A normal process exit of zero means every requested inference ended
with EOS and nonempty valid UTF-8 inside its time budget; **it is not an accuracy
or product acceptance result**. Other exits preserve a failed/incomplete receipt
when possible. A synchronous Core ML call cannot be preempted by the between-call
deadline; CI or a supervising developer must also apply a process/job timeout.
There is no claim that compilation is uncached or that these timings establish
physical-device cold/warm performance.

## Verification performed here

- The 10 model files were actually downloaded and SHA256 checked; a subsequent
  `prepare_formula_model_probe.py ... --verify-only` completed with exit 0,
  184932894 verified model bytes and all six original fixture hashes matching.
- Python syntax compilation succeeded. Focused preparation checks accepted
  matching bytes, rejected same-size corrupted bytes and rejected an absent
  offline cache file before any network request.
- Actual protobuf inspection established the table above; the native adapter
  was independently checked against Apple state and Float16 buffer APIs.
- The Linux-only unsupported-platform branch was compiled with Swift 6 and
  actually exited 78 with its explicit message. This does not type-check the
  Core ML branch against the macOS SDK.
- **No native Core ML compilation, inference or handwriting test was run in
  this Linux session.** Persist the first real native receipt,
  compiler/runtime logs and prepared images before drawing a quality conclusion.

The inspector wheels were development-only, not runtime dependencies:
`coremltools-9.0-cp312-none-manylinux1_x86_64.whl`, SHA256
`99a101085a7919de9f1c18e514c17d2b3e6a06ad4f7a35aae9515ad47f5a843f`,
and `protobuf-4.25.5-cp37-abi3-manylinux2014_x86_64.whl`, SHA256
`fe14e16c22be926d3abfcb500e60cab068baf10b542b8c858fa27e098123e331`.
They are not needed to prepare or run the probe.
