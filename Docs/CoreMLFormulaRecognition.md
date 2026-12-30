# Explicit offline image-formula recognition

## Evidence and current scope

The product integration uses the independently written Swift/Core ML algorithm
that actually ran in the Build 48 isolated probe. The preserved
[`Build48-CoreML-Probe.zip`](Evidence/Build48-CoreML-Probe.zip) contains its original
receipt and six original inputs. The receipt reports macOS 27.0.1, Apple Silicon,
CPU-only Core ML, six completed end-token outputs, and no inference errors. It is
not a general OCR or handwriting acceptance result.

The four single-formula inputs produced LaTeX for `1/2`, the cube root of `8`, the
matrix `[[1,2],[3,4]]`, and the printed two-branch absolute-value function. The
ordinary-text control produced math-font text. The three disconnected formulas
in the other control produced a sequence separated by `\quad`. These controls
are why this is an explicit formula-image backend, not a replacement for the
existing Vision text OCR entry point. See
[`CoreMLFormulaProbeResults.md`](CoreMLFormulaProbeResults.md) for the probe's
independent mathematical review and its limits.

At the time this integration was written, the product library, compiled-only
resource pack, packaged CLI/MCP discovery, and new native integration tests had
**not yet executed on macOS**. The successful standalone probe is evidence for
the algorithm and model interface, not a substitute for those product checks.
The existing Vision accurate-mode and PencilKit assertions remain unchanged.

## Shared engine contract

```swift
try await AxiomRecognitionEngine.recognizeFormulaImage(
    imageData,
    options: FormulaRecognitionOptions(maxSteps: 1024, timeoutSeconds: 120),
    modelDirectory: nil
)
```

`recognizeImage(_:languages:)` continues to mean Vision text recognition.
`recognizeFormulaImage` has no language-hint parameter and does not call the
mathematical evaluator. The application and automation adapters select the
explicit backend; this library does not silently switch between prose and math.

The common `RecognitionResult` adds an optional `formula` member. Old text and
stroke JSON without this member still decodes. Formula results contain:

| Field | Meaning |
| --- | --- |
| `text`, `formula.rawLaTeX` | The actual decoded model proposal, unchanged. |
| `formula.tokenIDs`, `rawTokenStrings` | Every emitted token, including EOS or an invalid ID retained for diagnostics. |
| `termination`, `isComplete` | Actual decoder stop and successful, valid UTF-8, in-budget EOS completion. Completion is not mathematical verification. |
| `requiresCorrection` | Always true for recognition output. |
| `formula.requiresRegionSelection`, `regionSelectionReasons` | Explicit top-level spacing/line separators or multi-line environments require selection or correction of a single formula. |
| `formula.modelName`, `modelRevision`, `modelLockSHA256`, `computeUnits` | The pinned model and actual CPU-only configuration. |
| `formula.imageSHA256`, `imageByteCount` | Provenance of the supplied image bytes; the caller retains the original image. |
| `formula.preprocessing` | Actual dimensions, crop, resize stages, inversion, padding and tensor/RGB hashes. |
| `formula.encoderCallAttempted`, `encoderCallCompleted`, `decoderCallsAttempted`, `decoderStepMilliseconds` | Actual attempted/completed inference and timing, including partial failures. |
| `formula.nativeFailure`, `nativeFailures` | The original error stage, NSError identity and description when prediction or preparation fails. |

The application must not put incomplete or region-separated raw proposals into
an automatically insertable expression field. It can retain them for inspection
and allow the user to select or correct a single formula. The separator guard is
deliberately conservative and is **not** a layout detector or proof that every
unflagged image contains one expression. Matrix and cases row separators remain
inside their environments. No `\quad` output is joined into multiplication.

Model-loading failures throw a structured `RecognitionError.nativeFailure` with
stage `formula.load-local-model`. Once prediction begins, an error retains the
actual partial token stream and returns `isComplete=false`. Cancellation always
propagates `CancellationError`. No retry substitutes canned text or expected
fixture content.

## Runtime and resource ownership

One actor owns the loaded encoder/decoder. Resource verification, model loading,
and prediction are synchronous within the actor, with no suspension point that
could overlap two requests. A fresh `MLState` is created for each image. The
locked graph owns its positional offset; the caller supplies positions 0…1023
and a causal mask. Cancellation is checked before and after every prediction.
The deadline is checked between calls; an in-flight synchronous Core ML call
cannot be forcibly interrupted.

The application performs no network access, model download, Python execution or
external-process invocation. Default lookup is limited to:

1. `Bundle.main.resourceURL/FormulaRecognition`;
2. `Contents/Resources/FormulaRecognition` beside the current executable's
   `Contents/MacOS` or `Contents/Helpers` directory.

This gives the App, bundled `axiom` and `axiom-mcp` the same model directory after
relocation. A developer may pass a local `modelDirectory` explicitly; it must
pass the same full verification. No model path is inferred from the working
directory, an environment variable, a network URL or an unverified raw cache.
As with the signed App resources, an explicitly selected development pack must
remain immutable while loaded; the actor reuses its verified model objects for
that directory until the process ends or another model directory is selected.

The compiled resource directory contains `encoder.mlmodelc`, `decoder.mlmodelc`,
`config.json`, `tokens.txt`, the publisher's exact `LICENSE.txt` and `README.md`,
`Model.lock.json`, and `Manifest.json`. Original and compiled weights are not
both shipped. Before compilation, all ten original files, totaling
184,932,894 bytes, are verified against the fixed source URLs, sizes and SHA256
values. The manifest records all ten source hashes, compiler commands and
toolchain, and every shipped compiled-file hash. The runtime checks the pinned
lock, complete file inventory, source manifest, hashes, and actual Core ML input,
output and state interfaces before accepting the pack.

The fixed converted model revision is
`MoraxCheng/ohmyshot-ppformulanet-plus-l-coreml@a994339cda5fe6ba90170981219395dfb025332b`.
Its publisher's model license is Apache-2.0. The original model is
`PaddlePaddle/PP-FormulaNet_plus-L_safetensors@6cc004a8e91ea3f3819b05317f40b290cbe99c2b`.
The GPL host/converter code is not copied or linked. See the exact
[publisher notice](../ThirdParty/Licenses/pp-formulanet-coreml-LICENSE.txt) and
[source lock](../ThirdParty/formula-model-probe.lock.json).

Only the lock's explanatory `purpose` changed when adopting the model for the
explicit product backend. Its ten source hashes are unchanged. The new lock
SHA256 is `72eee716e21f5865899d434220392b40939d78362b27a264b676a270edc9011d`.
The preserved Build 48 probe correctly records the older lock SHA256
`715936830867e072648cc22f7dc2d1957f3c1a2c781cdaf0145dae78cb5e56f2`;
historical evidence was not rewritten.

## Build and reproduce

Development acquisition is separate from product execution. On an Apple Silicon
Mac with Xcode 27:

```sh
python3 script/prepare_formula_model_probe.py \
  --cache artifacts/formula-model-probe/model \
  --fixtures artifacts/formula-model-probe/fixtures \
  --output artifacts/formula-model/source-preparation.json

python3 script/bundle_formula_model.py \
  --model-cache artifacts/formula-model-probe/model \
  --output artifacts/formula-model/compiled

python3 script/bundle_formula_model.py \
  --model-cache artifacts/formula-model-probe/model \
  --output artifacts/formula-model/compiled --verify-only

AXIOM_FORMULA_MODEL_DIRECTORY="$PWD/artifacts/formula-model/compiled" \
AXIOM_FORMULA_FIXTURE_DIRECTORY="$PWD/artifacts/formula-model-probe/fixtures" \
AXIOM_FORMULA_RESULT_OUTPUT="$PWD/artifacts/formula-model/product-results" \
swift test --filter 'nativeFormula'
```

The packaging stage can reuse the verified compiled output without compiling
again. Set `AXIOM_APP_CONTENTS` to the actual staging App's `Contents` directory:

```sh
python3 script/bundle_formula_model.py \
  --model-cache artifacts/formula-model-probe/model \
  --reuse-compiled artifacts/formula-model/compiled \
  --output "$AXIOM_APP_CONTENTS/Resources/FormulaRecognition"
```

Both source files and the reusable compiled pack are verified before copying;
the copied pack is verified again before replacing its destination. The original
compilation manifest remains intact. `--verify-only` checks bytes and inventory;
it is not inference or mathematical acceptance.

New native tests use the six original image hashes. They save real product
results before assertions, keep prepared PNGs, check the four single-formula
mathematical references only after inference, reject the multi-region control
for automatic insertion, and exercise request limits, cancellation, fresh-state
reuse, same-size vocabulary corruption and EXIF orientation rejection.

The local Linux preparation verified all ten original files and the six original
images under the new lock. Python syntax checking passed. An actual attempt to
compile the product pack on Linux exited 1 with the explicit Apple Silicon/macOS
requirement and created no compiled directory. Its local receipt is
`artifacts/formula-model/linux-platform-check.json`; source preparation is
`artifacts/formula-model/source-preparation.json`. These are portable checks,
not macOS product execution.

## Remaining limitations

- The native Core Graphics medium/high resampling is the algorithm exercised by
  Build 48; pixel parity with torchvision's antialiased bilinear/bicubic pipeline
  is not established. Padding is raw zero before normalization, and the decoder
  reconstructs the entire byte stream before UTF-8 conversion.
- Only upright EXIF orientation 1 inputs are supported. Orientation 6/8 photos
  receive an explicit preparation error requesting a rotated and saved image;
  no unverified orientation transform is applied.
- Four fixed printed mathematical examples do not establish general two-
  dimensional formula recognition, arbitrary layouts, handwritten mathematics,
  confidence calibration, or physical-device acceptance.
- The text Vision and stroke PencilKit failures retain their independent open
  status. This backend does not conceal them or change their tests.

The underlying API contracts are documented by Apple for
[model state creation](https://developer.apple.com/documentation/coreml/mlmodel/makestate()),
[stateful prediction](https://developer.apple.com/documentation/coreml/mlmodel/prediction(from:using:)-97bu1),
and [state buffers](https://developer.apple.com/documentation/coreml/mlstateconstraint/buffershape-4zb3w).
The original image processing is documented in the fixed
[Transformers implementation](https://github.com/huggingface/transformers/blob/v5.18.0/src/transformers/models/pp_formulanet/image_processing_pp_formulanet.py).
