# Recognition evidence and remaining native acceptance

## Latest independently reread native methods: Build 72

The completed [native job 164057117809](https://github.com/airanluo-dot/Axiom/actions/runs/52986161482/job/164057117809) executed clean source `a9ec8d0e41e5ac36bc374acd9987d6a0e6af19bb`, fingerprint `7992c024eb6a154b8064598b7e8d97acc8bcd1a4dfe020c513c6c65ab03fd63d`, on ARM64 macOS 27.0.1 / Xcode 27.1. Root reread the original XML bytes and unique identities. The original native handwritten-fraction assertion, source-coordinate rasterization, actual image-character provenance, and missing-model correction-preservation methods passed. The fraction test source blob is unchanged between this checkout and main Build 75.

This is one retained drawing with three strokes and 27 original points. Its recognized candidate is checked before the test simulates an explicit denominator edit; the original candidate and source are retained. This is not physical handwriting UI acceptance or a general OCR accuracy result. Exact method IDs and original archive hashes are in [ModuleMethodReadback.json](Evidence/NativeBuild72-a9ec8d0/ModuleMethodReadback.json). Whole-job outcome remains **failure** because protocol and Finder steps failed; the 358 final acceptances remain pending. The in-progress Build 75 and unexecuted Build 76 must produce their own complete results.

The historical reports below retain the actual earlier failures. Their “pending” statements describe those source checkpoints, not a new current run.

## Historical executed checkpoint: Build 58

[The actual native job](https://github.com/airanluo-dot/Axiom/actions/runs/52898681523/job/163767874247) ran source `1d0745ae81c70933db1561661dfa92bdc8ed5745` on ARM64 macOS27.0.1, Xcode27.1 and SDK27.0. Its967 XCTest methods passed. Swift Testing ran109 methods:108 passed and the original handwriting-fraction candidate assertion failed. Both original image/Vision test methods passed in this run. The complete job still failed.

The identified test host actually loaded all test entry points; its bundle identity and explicit SDK are recorded. Independent rasterization placed ink at all27 original stroke coordinates. The real derived image reached the offline model and produced the actual LaTeX fraction. PencilKit text recognition separately returned nil for the whole drawing and all three subsets, leaving the original stroke-text result with no fraction candidate. These are different results; the successful model path does not make the original assertion pass.

Relocated checks passed12/12 protocol checks for six printed images,20/20 structure/evaluation checks for four single-formula images,2/2 recognition and4/4 mathematical checks for one three-stroke handwriting fixture. Two truncated-output checks correctly performed no evaluation. Six isolated helper processes completed, but two were empty PencilKit text results; six completed processes are not six recognized formulas. No broad handwriting, general OCR or physical UI acceptance is inferred.

`Evidence/Build58-NativeCIResults.json` indexes the original native ZIP (207 members), raw job log and metadata ZIP (5 members), exact hashes, host receipts, original stroke/PNG/model data, test counts and every independent protocol suite. The candidate-path repair is a new source change and must run in a new native job. Earlier observations below remain historical evidence.

Selected original Build 45 XML, image/stroke inputs and raw recognition
responses are retained in `Evidence/Native-Build45-Fixtures.zip`, with member
hashes in `Evidence/Native-Build45-Fixtures.json`. Each member was checked
byte-for-byte against artifact `18278527208`; this preserves evidence beyond
Actions retention without creating a new recognition result.

This record keeps recognition failures distinct from implementation claims.
The source uses the operating system's offline engines; it contains no supplied
fixture transcript, lower-quality replacement disguised as accurate recognition,
or external recognition service.

## Recovered CI evidence

- [Build 39 / a13a8a1](https://github.com/airanluo-dot/Axiom/actions/runs/52820608243)
  failed in its portable compilation job before any native test could run. The
  compiler reported the missing `MathValue.geometry` switch case in
  `SimulationExpressions.swift`. The native job was skipped. This run provides
  no new OCR result.
- [Build 38 native job](https://github.com/airanluo-dot/Axiom/actions/runs/52816173880/job/163491336703)
  compiled on macOS 27.0.1 (26A434). Its 591 XCTest cases passed; the recognition
  Swift Testing run had 19 passes and two real-image failures. The failing cases
  were `nativeImageRecognitionPreservesItsActualTextAndCharacterProvenance` and
  `nativeTwoDimensionalFixtureRetainsUnverifiedLayoutEvidence`.
- [Build 41 native job](https://github.com/airanluo-dot/Axiom/actions/runs/52825307412/job/163524624586)
  identified an ARM64 runner and Xcode 27.1, then failed before Swift compilation:
  downloading the pinned `gmp-6.3.0.tar.xz` from `gmplib.org` timed out on four
  connection attempts (`curl` exit 28). Native tests, CLI interoperability,
  distribution and app launch were skipped. This run supplies no new OCR,
  SceneKit or formula-rendering result; the source-download failure must be
  resolved before those tests can execute.
- [Build 43 native job](https://github.com/airanluo-dot/Axiom/actions/runs/52829338484/job/163537119635)
  passed native dependency and ABI checks, then stopped during test compilation.
  Xcode 27.1 / Swift 6.4 / Testing 2084 expanded
  `#expect(layout.groups.allSatisfy(\.recognitionAttempted))` at
  `NativeStrokeRecognitionTests.swift:47` into a throwing closure without `try`.
  The source now uses the equivalent explicit nonthrowing closure
  `{ $0.recognitionAttempted }`; the assertion that every group attempted real
  recognition is unchanged. No recognition test executed in Build 43, so it
  supplies no new OCR accuracy or recovery result. A new native CI run was
  required to compile the corrected assertion and execute the existing
  image/stroke cases; Build 45's actual results are recorded below.

## Build 45: executed native results

[Run 52837681674](https://github.com/airanluo-dot/Axiom/actions/runs/52837681674),
[native job 163564471107](https://github.com/airanluo-dot/Axiom/actions/runs/52837681674/job/163564471107),
executed commit `67fbec61a188e167b0658f22d75001e2324423a6` on ARM64 macOS
27.0.1 (26A434), Xcode 27.1 (27A9275), Swift 6.4. The corrected stroke assertion
compiled, and the original native recognition tests actually ran.

| Recorded test scope | Executed | Passed | Failed | Evidence |
| --- | ---: | ---: | ---: | --- |
| XCTest across the package | 677 | 677 | 0 | `artifacts/native-tests.xml`; no failures, errors or skipped cases |
| AxiomApp Swift Testing | 54 | 54 | 0 | Native job log; includes the actual camera and SwiftMath cases |
| AxiomDocument Swift Testing | 1 | 1 | 0 | Native job log |
| AxiomRecognition Swift Testing | 29 | 26 | 3 | Native job log and original recognition result/failure JSON |

The 84 Swift Testing cases are separate from the 677 XCTest cases in the XML.
An XML report with zero XCTest failures does **not** make the complete native
correctness step pass: its three recognition failures remain real failures.
App compilation and linking also reached App Intents metadata extraction, which
failed separately; packaging, relocated-bundle execution and launch were not
verified by this run.

Artifact `18278527208`, named
`Axiom-native-evidence-67fbec61a188e167b0658f22d75001e2324423a6`, was downloaded
from the run and inspected without rerunning recognition. The ZIP was 857602
bytes, SHA256
`314d7971edad400aae31aae4ef7c888fa434c155ffa47294d8aad262fcbc8e75`.
The compact [native result record](Evidence/Recognition-Build45-NativeResults.json)
retains the artifact API URL, every recognition-file size/SHA256, XML counts,
actual job-log summary lines, and the observed result fields. It is a derived
evidence summary, not a new execution receipt or a replacement transcript.

The two image failures were:

- `nativeImageRecognitionPreservesItsActualTextAndCharacterProvenance`
- `nativeTwoDimensionalFixtureRetainsUnverifiedLayoutEvidence`

Their separate failure JSON files were byte-identical, each with SHA256
`c2ec369bb852e68442afbe149b1fb58d0762b4998e432483cbef9a2ef0efe5c2`.
Each records seven actual calls: Objective-C Vision revision 3 automatic/CPU,
Swift Vision revision 3, revision 2 automatic/CPU, and revision 1 automatic/CPU.
All retained accurate quality and disabled language correction. Requested
`en-US` was retained, with the Swift API reporting its corresponding `en` code.

Both PNG cases failed during execution of Apple's accurate recognizer. The
modern Swift API supplied this actual error:

```text
TextRecognition.CRImageReaderError.e5rtError(
  "e5rt_e5_compiler_compile call failed", 11)
```

The Objective-C interface reported `Foundation._GenericObjCError.nilError` for
the automatic and explicit CPU attempts at supported revisions 3, 2 and 1. The
failure payload retained the actual settings, requested stages, callbacks and
previous errors. The recorded Core ML inventory contained `gpu` and `cpu`, with
no `neuralEngine` entry. This inventory is not proof that either device executed
the failed recognition successfully, nor sufficient proof that virtualization
caused the error.

The third failure was
`nativeHandwrittenFractionRetainsRealStrokeEvidenceThroughExplicitCorrection`.
Its real `PencilKit.PKStrokeRecognizer 9` result recorded actual language priority
`en`, `wholeTextReturned:false`, and three geometric ink groups with
`recognitionAttempted:true`. Each group query returned nil; `text` was empty,
`lines` and `layoutCandidates` were empty. All three original stroke IDs and
point samples were preserved exactly in `sourceDrawing`. The fraction-candidate
requirement at `NativeStrokeRecognitionTests.swift:52` failed, so the subsequent
explicit-correction and shared-engine evaluation checks did **not** execute.

The original result, `artifacts/recognition/handwriting-fraction.result.json`,
has SHA256 `c4da6020dd4abe2cb478919d78f291921e42be22b215da4ca98a8ad103c3efd5`;
the original input, `handwriting-fraction.strokes.json`, has SHA256
`1d6d0394b290b6b5e860cea7f7425f8660e895dbd5059a88e54a4dd6ccfbeebf`.
This establishes a native nil-result blocker, not its cause. It does not prove
that the input contains no handwriting or that recognition would fail on every
physical Mac.

## Source audit at the Build 45 evidence checkpoint

`ImageRecognitionOperation` validates input size, decodes the original pixels
once, retains EXIF orientation, and creates a fresh request and handler for each
retry. It assigns a CPU only when Vision advertises a CPU for every stage.
At that checkpoint, recovery retained accurate quality, requested language scripts and the original
failures. `ModernImageRecognition` uses the Swift request API as an independent
accurate attempt. Fast observations were then used only for optional glyph rectangles.

Apple's documentation distinguishes fast character recognition and accurate
neural-network recognition. It documents compute-device assignment as request
configuration; it does not promise that an advertised CPU can execute a model
whose runtime compiler failed. No verified Apple guidance was found that would
make another identical retry a justified fix for the recorded error. The
recorded tests therefore remain strict failures on that environment.

Primary references checked on 2026-12-31:

- [Apple: Recognizing Text in Images](https://developer.apple.com/documentation/vision/recognizing-text-in-images)
- [Apple: VNRequest compute stages and devices](https://developer.apple.com/documentation/vision/vnrequest)
- [Apple: supportedComputeStageDevices](https://developer.apple.com/documentation/vision/vnrequest/supportedcomputestagedevices)
- [Apple: setComputeDevice](https://developer.apple.com/documentation/vision/vnrequest/setcomputedevice(_:for:))
- [Apple: completionHandler](https://developer.apple.com/documentation/vision/vnrequest/completionhandler)

## PencilKit call audit after Build 45

The read-only review checked `AxiomRecognitionEngine.recognizeStrokes`,
`NativeStrokeRecognition.recognize`, language selection and Apple's published
API on 2026-12-31. No additional native call was executed for this review.

| Requirement or behavior | Existing call path and conclusion |
| --- | --- |
| Language availability and priority | Reads `PKStrokeRecognizer.supportedLanguages`, chooses a compatible supported language, and passes `preferredLanguages`. The result records actual `recognizer.languages` as `en`; the language parameter was not omitted. |
| Drawing submission | Awaits `updateDrawing(native)` before the whole-drawing query. |
| Lifetime and ordering | One recognizer is strongly retained by the worker through every awaited call. The original drawing and the same actor remain available for the later subset queries. |
| Stroke subsets | Actual input UUIDs become native `PKStroke.id` values and are passed back as the requested subsets. No fabricated character IDs replace them. |
| Nil handling | The optional result is retained as nil in group evidence. No transcript, confidence, model error or successful correction is invented. |

Apple's [recognition article](https://developer.apple.com/documentation/pencilkit/recognizing-handwriting-and-converting-to-text)
requires submitting the current drawing before requesting text and recommends
keeping a recognizer with an open interactive drawing. This request's strong
lifetime covers all its queries. The [WWDC26 example](https://developer.apple.com/videos/play/wwdc2026/203/)
directly creates the recognizer, awaits `updateDrawing`, then awaits the text.
No required extra start, prepare, model-download call or fixed delay was found
in the reviewed API and examples. The existing point-to-Bézier-to-PencilKit
conversion is an officially supported input route, but that does not establish
recognition accuracy for these particular pen paths.

The [initializer](https://developer.apple.com/documentation/pencilkit/pkstrokerecognizer/init(preferredlanguages:))
honors languages on a best-effort basis; the
[actual-language property](https://developer.apple.com/documentation/pencilkit/pkstrokerecognizer/languages)
is therefore retained as evidence. The
[text method](https://developer.apple.com/documentation/pencilkit/pkstrokerecognizer/recognizedtext(strokeids:))
returns `String?`, without a confidence or diagnostic error. A nil response alone
does not distinguish input shape, conversion, model limitations or environment.

Apple says the offline model is included in the OS. Its statement about
Simulator supporting Latin-script languages does not identify this macOS
runner's cause. The physical Apple Pencil requirement belongs to Apple's
[iOS/iPadOS sample project](https://developer.apple.com/documentation/pencilkit/building-a-handwriting-recognition-experience-with-pencilkit);
the [recognizer API](https://developer.apple.com/documentation/pencilkit/pkstrokerecognizer)
itself lists macOS 27 availability. Neither statement proves a VM or missing
Neural Engine explanation for this result.

**Decision:** keep the nil result as an unresolved native recognition blocker.
The review identified no evidence-supported call correction. Do not add
unverified waits/retries, supply the known fraction answer, or relax the
fraction-candidate assertion.

## Mature native fallback assessment

The official release API was checked on 2026-12-31: its upstream candidates were
Tesseract [5.5.6](https://github.com/tesseract-ocr/tesseract/releases/tag/5.5.6),
published 2026-12-19, and Leptonica
[1.87.0](https://github.com/DanBloomberg/leptonica/releases/tag/1.87.0). Those
versions were not built or measured in the experiment below. The actual local
probe used the installed **Tesseract 5.5.0 and Leptonica 1.84.1** libraries.
Tesseract is a C++17 library with a C API; an in-process Swift bridge is compatible
with the native/offline architecture. The upstream engine uses Apache-2.0 and
Leptonica uses a BSD-style license; any selected model and optional image codec
still needs its own pinned source, hash, notice and reproducible build record.

The upstream API exposes recognized lines/words/symbols, confidence and real
bounding boxes. Those could feed the existing reviewable layout/correction model
without inventing glyph rectangles. Official `tessdata_best` models use LSTM
only and trade additional processing time for improved recognition on the
upstream evaluation data; those upstream measurements are not Axiom accuracy
measurements. The model bytes must be bundled and addressed by a local path;
neither an external `tesseract` process nor an on-demand network model is needed.

This is a viable candidate for **printed-text** recovery from an unusable OS
recognizer, but it has not been integrated or accepted. The official FAQ says
handwriting is not its strength. The `equ.traineddata` asset detects equations;
it does not provide general 2D formula-to-LaTeX recognition. A complete math OCR
implementation still needs measured fraction/root/matrix/case reconstruction
and a separate strategy for handwritten images. Selecting Tesseract would not
close those requirements merely because a simple printed string passed.

Sources:

- [Tesseract source and license](https://github.com/tesseract-ocr/tesseract)
- [Official compilation guide](https://tesseract-ocr.github.io/tessdoc/Compiling.html)
- [Official C++ API examples](https://tesseract-ocr.github.io/tessdoc/APIExample)
- [Official model comparison and equation-detection description](https://tesseract-ocr.github.io/tessdoc/Data-Files)
- [Official handwriting FAQ](https://tesseract-ocr.github.io/tessdoc/FAQ)

## Actual printed fallback experiment, 2026-12-31

The [retained evidence archive](Evidence/OCR-PrintedFallback-2026-12-31.tar.gz)
contains the original Build 38 PNGs, native C probe source, official public
headers, licenses, exact raw JSON results, per-run timing, source/model hashes,
and reproduction scripts. Its SHA256 is
`0f04374c0fd441c0e5b03b07214c08b8eb31337bb22296bf6d893e7c1489d092`.
The archive excludes compiled binaries and model bytes; its model download
script uses fixed commits and verifies the saved SHA256 values.

The C program was compiled with GCC 14.2.0 on Linux x86_64 and directly linked
and invoked Tesseract **5.5.0** and Leptonica **1.84.1**. It calls the real
recognition and result-iterator C APIs for UTF-8 text, line/word/symbol confidence
and bounding boxes. It does not invoke an external OCR process or Python for
recognition. Python only validates the recorded development evidence. The
original 1240 × 420 PNGs were not redrawn, cropped or supplied with a transcript.

| English model | Fixed upstream commit | SHA256 |
| --- | --- | --- |
| `tessdata_fast` | `88169441a5a6de8aa40939d709b3db1ab4270774` | `7d4322bd2a7749724879683fc3912cb542f19906c83bcc1a52132556427170b2` |
| `tessdata_best` | `62367fe704461011109aafb29855b0ebb74b6f3d` | `8280aed0782fe27257a68ea10fe7ef324ca0f8d85bd2fd145d1c2b560bcb66ba` |

The installed English model exactly matched the pinned fast model bytes. Both
models ran with `OEM_LSTM_ONLY`, page segmentation modes 3, 6 and 11, one
requested OpenMP thread, no whitelist, no input-specific pattern, and disabled
adaptive learning/dictionary loading. The precise requested/read-back settings
are retained with each result.

There were **60 controlled executions of two unique fixtures**, five fresh
processes per model/image/segmentation configuration; one additional pilot is
recorded separately. All controlled API calls returned success and their real
boxes were within the original image. Output and boxes were identical within
each configuration's five repeats. This is repeatability evidence, not a
60-image accuracy corpus:

- **30 ordinary-text executions were correct:** each returned exactly
  `Axiom 12345\n`, two words and ten non-whitespace symbol records.
- **30 mathematical-image executions contained errors:** every model/mode
  combination lost or misread mathematical information. For example, best/PSM6
  returned `X+ 1 2\nX+1\n2 X Vx\n`. It read the root sign as `V` with
  **98.150970%** symbol confidence, omitted the fraction bar, and did not mark
  the raised `2` as superscript. Case changes and overlapping reading regions
  also occurred. All six exact transcripts remain in the archive.

For PSM6, ordinary-text recognition excluding initialization had a five-run
median of 17.672 ms with fast and 26.069 ms with best; whole-process maximum RSS
was 31,168 KiB and 56,328 KiB respectively. These Linux measurements include
potentially warm filesystem caches and concurrent development load. They are
not Apple Silicon latency, native UI performance, or broad accuracy results.

**Decision:** retain this as a measured printed-text fallback candidate; do not
add a new product dependency based only on these two fixtures. A native ARM64
build, cancellation/resource limits, complete dependency notices, explicit
backend/model metadata and exact UTF-16 text-range mapping remain unverified.
Existing native tests require Vision-specific source and quality provenance;
Tesseract must not be mislabeled as Vision or Apple's `accurate` mode, and the
original Vision failure must remain visible if fallback is later implemented.

The experiment does not complete formula structure. The shared layout proposer
requires observed bar/root tokens; missing bars and a root misread as `V`
cannot be repaired by inventing tokens or inserting the known fixture answer.
No handwritten image or general matrices/cases corpus was tested, and neither
of the two original failing native tests was repaired or rerun by this Linux
probe. Core image-to-formula and handwriting acceptance remains open.

## Build 51 implementation and relocated-bundle checks: native execution pending

The new Vision recovery path runs a separately identified fast request only
after the existing accurate routes fail. It retains the original failure tree,
validates languages against fast capabilities, and records the actual request
quality, revision, configuration and observations. Runtime default languages
are recorded as the actual recognition languages, without inventing user
language hints. The successful request's own observations supply both primary
text and character rectangles; no second fast layout request is needed. An
empty fast result does not resolve the accurate failure. These changes do not
establish that fast recognition succeeds on the original runner or a physical
Mac. The original native image tests retain their provenance and layout checks
and now also check the complete printed control text and the fast recovery
failure history when that path is actually used.

The separate formula drawing mode sends the original pen samples through
native PencilKit drawing, then through the same locked local Core ML formula
backend used for images. It preserves `sourceDrawing`, uses
`source: "coreml-formula-drawing"`, and returns `formula` plus `formulaDrawing`
metadata. This does not change the original `PKStrokeRecognizer` text path or
erase its nil result. No expected transcript is supplied to rendering or model
prediction.

`ValidationCases/HandwritingFraction.strokes.json` preserves the original
**2885 bytes**, SHA256
`1d6d0394b290b6b5e860cea7f7425f8660e895dbd5059a88e54a4dd6ccfbeebf`.
Its provenance file identifies the original member in
`Evidence/Build48-Native-CI.zip`; all three stroke UUIDs and 27 point samples
remain unchanged. Any PNG newly drawn from these samples is a derived native
input, not an image that existed in the old archive. The six original image
fixtures and their hashes remain separate and unchanged.

The packaged verifier now checks the drawing through both actual relocated
public helpers:

```sh
python3 script/test_formula_recognition_bundle.py dist/Axiom.app \
  --output artifacts/formula-recognition-bundle/Results.json
```

It copies the real application outside the checkout, preserves `HOME`, removes
loader overrides, and uses default bundled model discovery without a runtime
model directory override. The original six-image checks, four printed-formula
AST/value checks and one-step incomplete inference checks remain in place.
The additional drawing request contains only the original drawing, explicit
formula mode and inference budgets. After an actual complete, single-region
prediction, its unchanged raw LaTeX is parsed and evaluated through the same
CLI/MCP to check the independent fraction structure and exact value `2/3`.
Neither the plain-text control nor the separated multi-formula image is
silently converted to a single expression.

The receipt retains requests, stdout/stderr, raw tokens, raw text, native
failures, timings and mathematical results. Drawing checks retain both the
original file hash and the distinct canonical JSON hash, verify original
source equality and stroke identities, and cross-check the rasterized PNG hash
and size against the image actually identified by inference. The protocol does
not return PNG or PKDrawing bytes; these byte-level records are saved and
checked separately by the native drawing test. The bundle verifier does not
claim to have inspected bytes that the protocol did not return. If either
public drawing entry fails, its actual error is retained, the other entry is
still attempted, and the combined check fails.

At this implementation checkpoint, only Python syntax and source/fixture
checks have run for the extended verifier. The new native renderer, fast
recovery and packaged drawing inference still require actual macOS execution.
No Build 45/48 recognition failure is reclassified as passed, and no general
handwriting accuracy or physical correction-workflow acceptance is established
by adding these checks.

## Reproduction and acceptance still required

Run the same original PNG tests on an Apple Silicon Mac with the recorded OS
and Xcode versions, then repeat on the latest available target SDK/OS if needed:

```sh
mkdir -p artifacts/recognition
AXIOM_RECOGNITION_FIXTURE_OUTPUT=artifacts/recognition \
  swift test --filter AxiomRecognitionTests
```

Keep the emitted PNG, result/failure JSON, exact test log, source SHA, model,
RAM, OS and Xcode versions together. A successful physical run is needed before
attributing the CI failure to its runner environment. If the same model compiler
error recurs physically, retain a minimal standalone Vision reproduction and
system diagnostic report for investigation; do not manufacture a transcript.

For the Build 45 stroke blocker, first run the unchanged fixture on a physical
Apple Silicon Mac, preferably matching macOS 27.0.1 (26A434) and Xcode 27.1.
Prepare the pinned dependencies according to `AGENTS.md`, keep the source commit
explicit, and capture the original strict test and its exit status:

```sh
mkdir -p artifacts/recognition-physical
git rev-parse HEAD > artifacts/recognition-physical/source-commit.txt
sw_vers > artifacts/recognition-physical/environment.txt
xcodebuild -version >> artifacts/recognition-physical/environment.txt
swift --version >> artifacts/recognition-physical/environment.txt
uname -m >> artifacts/recognition-physical/environment.txt
recognition_status=0
AXIOM_RECOGNITION_FIXTURE_OUTPUT=artifacts/recognition-physical \
  swift test --filter nativeHandwrittenFractionRetainsRealStrokeEvidenceThroughExplicitCorrection \
  > artifacts/recognition-physical/test.log 2>&1 || recognition_status=$?
printf '%s\n' "$recognition_status" > artifacts/recognition-physical/exit-status.txt
test "$recognition_status" -eq 0
```

Also record a short independently handwritten English word or digits through
the same backend, retaining the real source paths and output as a health
control. This does not replace the fraction fixture. If the unchanged fixture
passes physically but fails in CI, record the environment correlation without
assigning a VM/ANE cause. If real handwriting succeeds while the fixture fails,
investigate input shape, path conversion and model limits separately. Both
comparisons remain unexecuted at this evidence checkpoint.

Recognition of general printed and handwritten fractions, matrices, cases and
roots still needs a labeled corpus, measured expression accuracy, and the actual
native correction workflow. The existing two synthetic image fixtures and one
pen-path fixture do not establish that entire capability or physical usability.
