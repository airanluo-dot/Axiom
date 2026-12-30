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

The official release API was checked on 2026-12-31: Tesseract's latest release
was [5.5.6](https://github.com/tesseract-ocr/tesseract/releases/tag/5.5.6), published
2026-12-19, and Leptonica's latest release was
[1.87.0](https://github.com/DanBloomberg/leptonica/releases/tag/1.87.0).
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
