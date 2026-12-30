# Offline formula image recognition

Build 49 adds an explicit **image-to-LaTeX proposal** path to the shared
`AxiomRecognition` module. It uses the Apache-2.0 PP-FormulaNet_plus-L Core ML
package evaluated in Build 48. The original Vision text-image and PencilKit
stroke contracts remain separate and retain their actual failures in the
verification record. This implementation is not a claim of general printed or
handwritten formula accuracy, full image orientation support, or product acceptance.

## One shared native operation

```swift
let result = try await AxiomRecognitionEngine.recognizeFormulaImage(imageData)
```

The native recognition sheet offers **数学公式** and **图片文字** for images.
The formula mode has no language selector; text and stroke recognition retain
their real language-priority controls. A separate App Intent returns the same
formula result JSON. CLI/MCP use the existing `recognize` operation with explicit
`imageMode: "formula"`; its default remains `"text"`. See `AgentAPI.md` for the
complete machine contract and source-selection rules.

`RecognitionResult.text` equals the exact model LaTeX; the optional `formula`
field retains raw token IDs/strings, termination, UTF-8 status, model revision,
lock hash, image hash, actual preprocessing, timings and native errors. No
confidence value is invented. Every proposal requires correction. Model loading
and prediction are serialized on one actor; every image receives a new zeroed
decoder state. A cached model does not share another image's decoder state.

Cancellation propagates as cancellation. The default deadline is 120 seconds
and the decoder is limited to 1024 positions. Checks occur between synchronous
Core ML operations; a prediction already running cannot be forcibly interrupted.
Incomplete output is retained with its stop reason and is never automatically
inserted by the editor. Explicit top-level region spacing or multi-line formula
environments require selecting/correcting one expression. A matrix or piecewise
function's internal rows remain part of that formula. Unflagged output is not
proof that the source contains exactly one expression.

The original six probe outputs are kept unchanged in
`Evidence/Build48-CoreML-Probe.zip`. Parser compatibility accepts optional
whitespace before a root index and an unambiguous left-braced two-column TeX
array as a piecewise function. It does not reinterpret an ordinary array, erase
conditions, fill missing branches, or join disconnected formulas. Four original
single-formula outputs are checked through actual parse/evaluate CLI and MCP
requests using `script/test_recognized_latex_reference.py`. The text control and
three separated formulas are deliberately not one calculation.

## Fixed model and installation resources

The existing `ThirdParty/formula-model-probe.lock.json` remains the canonical
fixed source inventory, now shared by the independent probe and product backend.
Its Build 49 purpose-only update leaves all ten original model-file hashes
unchanged. Historical Build 48 artifacts retain the old lock bytes and hash.
The product lock SHA256 is
`72eee716e21f5865899d434220392b40939d78362b27a264b676a270edc9011d`.
The converted source revision is
`a994339cda5fe6ba90170981219395dfb025332b`.

Preparation downloads and verifies the ten fixed files at **build time**.
The macOS packaging script compiles encoder/decoder using the selected Xcode
`coremlcompiler`. A complete app includes their compiled models, tokenizer,
configuration, publisher license/readme, exact source lock and `Manifest.json`
under `Axiom.app/Contents/Resources/FormulaRecognition`. Raw and compiled weights
are not both shipped. The manifest records the actual compiler commands,
toolchain, original hashes and every compiled file hash. Reuse re-verifies both
the original source inventory and compiled directory before copying it.

App, CLI and MCP discover that same installed directory. Runtime does not search
the current working directory, read a model-path environment variable, download
models, invoke Python or launch another process. A missing model is an explicit
installation error. The Swift API can accept an explicit already-compiled local
directory for development; the machine tool does not expose this parameter.
Runtime checks the pinned lock, complete file inventory and native Core ML
input/output/state interface before prediction.

The model's Apache-2.0 notice is shipped unchanged. The GPL-3.0 host/converter
application source was not copied or linked. Full upstream sources, metadata and
license investigation are in `CoreMLFormulaProbe.md`; model execution evidence
is in `CoreMLFormulaProbeResults.md`.

## Build and real verification

On Apple Silicon with Xcode/macOS 27:

```sh
python3 script/prepare_formula_model_probe.py
python3 script/bundle_formula_model.py \
  --model-cache artifacts/formula-model-probe/model \
  --output artifacts/formula-model/compiled
./script/package_app.sh debug
AXIOM_NATIVE_APP_BUNDLE=dist/Axiom.app \
AXIOM_FORMULA_MODEL_DIRECTORY=artifacts/formula-model/compiled \
AXIOM_FORMULA_FIXTURE_DIRECTORY=artifacts/formula-model-probe/fixtures \
AXIOM_FORMULA_RESULT_OUTPUT=artifacts/formula-recognition \
swift test --parallel
python3 script/test_recognized_latex_reference.py
python3 script/test_native_bundle.py dist/Axiom.app
python3 script/test_formula_recognition_bundle.py dist/Axiom.app
```

These environment variables belong only to test harnesses, not runtime model
discovery. Native tests preserve predictions and prepared PNGs for the six
original fixtures, repeat a prior image after other images, exercise one-step
and elapsed-time limits, cancellation, real same-size vocabulary corruption,
and non-upright image metadata. The bundle harness moves the actual app outside
the checkout and exercises installed CLI/MCP without supplying a model path.
Portable review/argument tests do not count as native model execution.

Only EXIF orientation 1 is supported by this first adapter; other orientations
produce an explicit request to rotate and save the image. The input is composited
on white and normalized according to the fixed model configuration. Core Graphics
resampling is not established pixel-identical to upstream Torchvision. Broader
printed/handwritten examples, photographic lighting, rotation, accuracy and
physical-device performance remain acceptance work. Build 48's six successful
probe predictions do not establish these outcomes for the Build 49 product.
