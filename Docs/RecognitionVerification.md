# Recognition evidence and remaining native blocker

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
  supplies no new OCR accuracy or recovery result. A new native CI run must
  compile the corrected assertion and execute the existing image/stroke cases.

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

## Source audit

`ImageRecognitionOperation` validates input size, decodes the original pixels
once, retains EXIF orientation, and creates a fresh request and handler for each
retry. It assigns a CPU only when Vision advertises a CPU for every stage.
Recovery retains accurate quality, requested language scripts and the original
failures. `ModernImageRecognition` uses the Swift request API as an independent
accurate attempt. Fast observations are used only for optional glyph rectangles.

Apple's documentation distinguishes fast character recognition and accurate
neural-network recognition. It documents compute-device assignment as request
configuration; it does not promise that an advertised CPU can execute a model
whose runtime compiler failed. No verified Apple guidance was found that would
make another identical retry a justified fix for the recorded error. The
current tests therefore remain strict failures on that environment.

Primary references checked on 2026-12-31:

- [Apple: Recognizing Text in Images](https://developer.apple.com/documentation/vision/recognizing-text-in-images)
- [Apple: VNRequest compute stages and devices](https://developer.apple.com/documentation/vision/vnrequest)
- [Apple: supportedComputeStageDevices](https://developer.apple.com/documentation/vision/vnrequest/supportedcomputestagedevices)
- [Apple: setComputeDevice](https://developer.apple.com/documentation/vision/vnrequest/setcomputedevice(_:for:))
- [Apple: completionHandler](https://developer.apple.com/documentation/vision/vnrequest/completionhandler)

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

Recognition of general printed and handwritten fractions, matrices, cases and
roots still needs a labeled corpus, measured expression accuracy, and the actual
native correction workflow. The existing two synthetic image fixtures and one
pen-path fixture do not establish that entire capability or physical usability.
