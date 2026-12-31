# Offline formula image and drawing recognition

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
The formula mode has no language selector; text and PencilKit stroke recognition retain
their real language-priority controls. A separate App Intent returns the same
formula result JSON. CLI/MCP use the existing `recognize` operation with explicit
`imageMode: "formula"`; its default remains `"text"`. See `AgentAPI.md` for the
complete machine contract and source-selection rules.

For this explicit formula operation, `RecognitionResult.text` equals the exact model LaTeX; the optional `formula`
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

## Explicit formula drawing entry point

Build 51 adds a separate interpretation of open pen samples while preserving
the existing default PencilKit text path:

```swift
let result = try await AxiomRecognitionEngine.recognizeFormulaDrawing(
    drawing,
    options: FormulaRecognitionOptions(maxSteps: 1024, timeoutSeconds: 120)
)
```

`drawing` is the existing `StrokeDrawing` type, not an expected transcription or
a list of formula labels. It is validated against the same point, coordinate,
time, identifier and count requirements used by the public stroke format. The
native module creates a `PKDrawing` from these samples through the shared
factory, draws it onto a white image, and sends that actual image to the same
verified local model. It does not substitute an expected fixture formula, call
an external program or download an alternative model during recognition.

The result uses `source:"coreml-formula-drawing"`, retains `sourceDrawing`, and
keeps the same `formula` object as image recognition. Its additional
`formulaDrawing` record identifies canonical source JSON, actual native drawing
archive, source/render bounds, scale, padding, pixel dimensions, drawing
configuration, image/pixel hashes and rasterization time. Canonical JSON hashes
refer to the documented encoding of the decoded samples, not arbitrary source
file whitespace. Its `pngSHA256` must match `formula.imageSHA256`.

For CLI/MCP, keep the existing `recognize` operation and place the open drawing
object in `drawing`, then explicitly select `imageMode:"formula"`. The
historical parameter name now selects the mode for either source. Omitted/text
mode still calls `recognizeStrokes`; after no usable PencilKit mathematical
candidate, that shared operation can retain a separately identified local
formula-drawing supplement without replacing its primary text or group
evidence. See [HandwritingFormulaSupplement.md](HandwritingFormulaSupplement.md)
for the new optional provenance and review states. Explicit formula mode rejects nonempty language
hints and applies the same model step/time bounds as an image. A caller cannot
supply `modelDirectory`. The **使用 Axiom 识别手写公式** App Intent accepts a JSON
file and these two budget parameters, then calls the same asynchronous
dispatcher. All adapters preserve the returned raw proposal and provenance.

`timeoutSeconds` applies to the model call; drawing rasterization time is
reported separately. Cancellation and invalid drawing/model errors propagate.
Partial token output, explicit region separators and every correction flag
retain their original meaning. Neither adapter turns a recognized drawing into
an evaluated expression. Native inference evidence, handwriting correctness and
actual Shortcuts discovery remain distinct from passing validation/adapter tests.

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
python3 script/prepare_handwriting_formula_fixture.py --output artifacts/formula-model-probe/fixtures
python3 script/bundle_formula_model.py \
  --model-cache artifacts/formula-model-probe/model \
  --output artifacts/formula-model/compiled
./script/package_app.sh debug
AXIOM_NATIVE_APP_BUNDLE=dist/Axiom.app \
AXIOM_FORMULA_MODEL_DIRECTORY=artifacts/formula-model/compiled \
AXIOM_FORMULA_FIXTURE_DIRECTORY=artifacts/formula-model-probe/fixtures \
AXIOM_FORMULA_RESULT_OUTPUT=artifacts/formula-recognition \
python3 script/native_swift_test.py --parallel
python3 script/test_recognized_latex_reference.py
python3 script/test_native_bundle.py dist/Axiom.app
python3 script/test_formula_recognition_bundle.py dist/Axiom.app
python3 script/diagnose_native_handwriting.py dist/Axiom.app
```

The native test wrapper uses an actual embedded bundle identifier and records
which host ran each unchanged Swift Testing bundle; see `NativeTestHost.md`.
The CLI and MCP also carry generated executable identities. A successful host
identity check is not handwriting or model accuracy evidence.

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


## Native handwriting diagnostics after Build 55

The archived Build55 PNG is vertically inverted relative to its original pen
coordinates. `Evidence/HandwritingRasterOrientation-Build55-Before.json` records
an independent decoded-pixel check: with a six-pixel neighborhood, only 20/27
original point positions contain ink, while all 27/27 reflected positions do.
The source JSON and PNG are unchanged native artifacts, identified by SHA256.
The caller's additional vertical CTM flip has been removed. A native regression
now verifies ink at every original pen position before model interpretation;
this correction still requires the next actual Mac execution.

This does **not** establish the reason for PencilKit's nil text, the native test
process signal 5, or the packaged helpers' signal 5. These remain separate
failures until their corresponding calls succeed with preserved evidence.

Set `AXIOM_RECOGNITION_DIAGNOSTICS=1` in development tests to synchronously emit
`AXIOM_RECOGNITION_TRACE` JSON events to stderr at native boundaries. Events
record process, thread, stage, begin/end, and sizes/counts, not source content or
model paths. They do not alter model discovery, input, candidates, or stdout
protocol messages. The ordinary product path leaves these diagnostics off.

Run the isolated raster test before the packaged diagnostic harness:

```sh
python3 script/native_swift_test.py --skip-build \
  --filter nativeHandwritingRasterizationRetainsSourceCoordinateOrientation \
  --xunit-output artifacts/recognition-check/raster-tests.xml
python3 script/diagnose_native_handwriting.py dist/Axiom.app
python3 script/collect_native_crash_reports.py \
  --since artifacts/native-crashes/job-start
```

Use the model/fixture/output environment from the native test instructions above
and enable stage diagnostics. The raster test does not load Core ML. It saves a
real PNG, native archive, raster metadata, and point-by-point pixel registration.
The diagnostic harness separately calls each packaged CLI and MCP with original
pen samples in text/formula modes and then the actual derived PNG in formula
mode. A process signal triggers one original-input LLDB rerun with all thread
stacks. The debugger result is never counted as passing recognition. Missing
images, debugger restrictions, process output and stage traces remain visible.
The crash collector matches both `Axiom*` native tests and lowercase
`axiom`/`axiom-mcp`; collecting zero reports still does not establish a cause.

The six original printed-image fixtures, original PencilKit fraction assertion,
and original handwriting structure/value assertions remain unchanged. No
recognized formula is supplied in the input and no failed result is accepted.

## Handwritten fractions when PencilKit has no text

On [Build 58](https://github.com/airanluo-dot/Axiom/actions/runs/52898681523/job/163767874247)
the identified host ran and all 27 original pen positions registered ink.
PencilKit returned nil for the full drawing and for each of its three groups.
No glyph tokens could be derived, so the layout step produced no candidate.
Both moved helpers also returned zero candidates in text mode. The explicit
drawing mode independently recognized a fraction and evaluated correctly from
the same strokes. The [original archive](Evidence/Build58-Native-CI.zip)
preserves these separate outcomes and raw model tokens.

When the primary transcript and layout contain no parseable mathematics,
the shared stroke path calls the installed drawing renderer and Core ML
pack once. [The supplementary result](HandwritingFormulaSupplement.md)
keeps all PencilKit groups and raw model tokens. A complete single-region
prediction must match the original drawing, identifiers, image hash and
native decoder counts. The shared parser classifies its raw LaTeX without
evaluating it. A measured horizontal stroke between upper and lower groups
provides additional evidence for a fraction. Neither geometry nor a fixture
can supply the predicted characters. The user can select and edit the proposal.

The two files in `Tests/Fixtures/StrokeFormula` are unmodified Build 58
observations, checked against the ZIP by `script/test_handwriting_diagnostics.py`.
Replaying them tests selection and provenance only. `--binary-dir .build/debug`
also runs the mathematical checks on the archived prediction and a simulated
manual denominator edit. Only a new native run can establish live inference.
`script/diagnose_native_handwriting.py` requires both relocated text endpoints
to preserve the original samples, provide a sourced fraction, and independently
parse and evaluate the candidate before and after the edit. A completed process
with zero candidates fails this check.
