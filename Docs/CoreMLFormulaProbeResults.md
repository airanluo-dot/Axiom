# Build 48: actual Core ML formula probe results

## What this run establishes

The independent Swift probe compiled, loaded the fixed encoder and stateful
decoder, and completed inference on all six requested images on a macOS
27.0.1 ARM64 CI runner. Each image produced nonempty valid UTF-8 and reached
the model's end token within its configured time budget. This establishes an
actual native inference path for this model package, beyond source download
or interface inspection.

The six inputs have different purposes: **four single formulas, one ordinary
text control, and one image containing three spatially separate formulas**.
They are not six interchangeable formula-accuracy cases. The four single
outputs agree with the visible mathematical structures in these particular
images, but this small selected set does not establish an overall accuracy
rate, handwriting quality, product integration, or complete recognition
acceptance.

This report records the first successful probe and an independent review of
its unchanged outputs and prepared images. The implementation and earlier
pre-execution assessment are in
[CoreMLFormulaProbe.md](CoreMLFormulaProbe.md).

## Source and preserved evidence

- Source commit:
  [a5629aafde2b4f268e07ed038d50521d536dae20](https://github.com/airanluo-dot/Axiom/commit/a5629aafde2b4f268e07ed038d50521d536dae20).
- Workflow:
  [52854799716](https://github.com/airanluo-dot/Axiom/actions/runs/52854799716);
  successful job:
  [163621195447](https://github.com/airanluo-dot/Axiom/actions/runs/52854799716/job/163621195447).
- Original artifact ID: **18283387760**.
- Preserved archive:
  [Build48-CoreML-Probe.zip](Evidence/Build48-CoreML-Probe.zip),
  **374291 bytes**, SHA256
  **c1c8ac9b09bab954d5a7335b3fc1a8ab786de421d9468ee552897d1a6c074f41**.
- The archive contains the original six images, six prepared PNGs,
  preparation.json and result.json. All 14 extracted members were compared
  byte for byte with this preserved archive during review.
- result.json SHA256:
  **47381325a43c8526e6444d5310ecac501e0925ab6edb6f436685aa529c2423bd**.
- preparation.json SHA256:
  **a5e64d3863c80928269d203ff7b9b3c6dfa9d2768f7d44eb9a2ad0113e0e34fa**.

The result records execution from **2026-12-31 06:44:53 to 06:45:09,
Asia/Shanghai**; its original UTC timestamps are
2026-12-30T22:44:53Z and 2026-12-30T22:45:09Z. The reported system is
**Version 27.0.1 (Build 26A434)**, architecture **arm64**, compute units
**cpuOnly**. This is evidence from the CI runner, not a claimed physical
user-device acceptance session.

Both preparation and inference verified the ten selected model files,
**184932894 bytes** in total. The result's lock SHA256 is
**715936830867e072648cc22f7dc2d1957f3c1a2c781cdaf0145dae78cb5e56f2**;
it matches the reviewed
[formula-model-probe.lock.json](../ThirdParty/formula-model-probe.lock.json).
The preparation receipt records the actual Swift probe source hash as
**dfc69f5bee9d7d1d59d3374cbbf020b78ba6207496e7e35728d907197779c8ae**.
The model revision remains
**a994339cda5fe6ba90170981219395dfb025332b**. The Apache model notice is retained;
the separately licensed GPL host/converter code is not linked into this probe.

## Runtime interface and execution checks

The model descriptions returned by Core ML were compared with the locked
interfaces. Independent review of the saved result found all encoder and
decoder input, output and state groups consistent with that lock:

| Feature | Type | Runtime shape |
| --- | --- | --- |
| Encoder image input | Float16 | 1 × 3 × 768 × 768 |
| Encoder outputs / decoder cross-attention keys and values | Float16 | 8 × 1 × 16 × 144 × 32 |
| Decoder token | Int32 | 1 × 1 |
| Decoder position | Int32 | 1 |
| Decoder mask | Float16 | 1 × 1 × 1 × 1024 |
| Decoder next token | Int32 | 1 × 1 |
| Decoder logits | Float16 | 1 × 1 × 50000 |
| Each decoder state buffer | Float16 | 8 × 1 × 16 × 1024 × 32 |

There were six completed encoder calls and **211 completed decoder calls**,
including the six EOS outputs. Attempted and completed decoder call counts
agree for every image. All six outputs have valid UTF-8, no unexpected special
token IDs, termination reason **end-token**, and a true time-budget result.
The maximum-step, repeated-suffix, deadline and exception paths were not
exercised by these six successful inputs.

Every result retains **requiresCorrection: true** and
**mathematicallyVerified: false**. The run itself records
**acceptanceClaim: false**, **productDependency: false**, and
**referenceComparisonPerformed: false**. Completion therefore means that the
native decoding protocol finished. The independent observations below do not
rewrite those original fields or convert model text into a verified result.
All proposals still require review and an opportunity for correction.

## Prepared images: direction, structure and bounds

All six original files and all six prepared PNGs were opened directly with
the image viewer; no image was edited for this analysis. The prepared images
are RGB, 768 × 768. Their decoded RGB bytes were independently hashed and
matched the corresponding preparedRGBSHA256 values in result.json. Thus the
visual review concerns the saved preprocessing output associated with the
inference receipt.

The prepared images remain upright and readable from left to right. The
fraction numerator is above its denominator, the root index is above and to
the left of the radical, the matrix rows remain in their original order, and
each piecewise value remains beside its corresponding condition. No visible
vertical reversal or row/column transposition was found in this set.

| Prepared image | Source dimensions | Final content dimensions inside 768-square input | Visible observations |
| --- | --- | --- | --- |
| prepared/input-1.png | 1240 × 420 | 768 × 99 | Upright ordinary text, Axiom followed by 12345; horizontal white content band and black padding |
| prepared/input-2.png | 1240 × 420 | 768 × 146 | Fraction, squared term and radical remain three separate items with substantial horizontal gaps |
| prepared/input-3.png | 53 × 130 | 188 × 768 | A single vertical fraction; 1 above the bar and 2 below it |
| prepared/input-4.png | 102 × 71 | 768 × 678 | Index 3 at the upper left of the radical and radicand 8; upper-edge contact requires caution |
| prepared/input-5.png | 198 × 122 | 768 × 537 | Bracketed 2 × 2 matrix with first row 1, 2 and second row 3, 4 |
| prepared/input-6.png | 483 × 140 | 768 × 220 | Left brace; first row −(x) beside x < 0, second row x beside x ≥ 0 |

The crops are tight to the ink. In the indexed-root input, the visible index
touches the top edge of the white content area. The receipt's crop starts at
source y = 0, and inspection of the original image's alpha/color values
confirms visible dark pixels on its top row. This is objective edge contact,
not proof of how much, if any, intended glyph content was lost. The correct
token proposal does not establish that the renderer's original image bounds
or all preprocessing margins are adequate. Preserve this case for a separate
rendering-bounds check.

### Source follow-up on the indexed-root edge

A read-only audit of the probe commit found a concrete omission in the
rendering metrics. In
[MTAtomTokenizer.swift at that commit](https://github.com/airanluo-dot/Axiom/blob/a5629aafde2b4f268e07ed038d50521d536dae20/Vendor/SwiftMath/Sources/SwiftMath/MathRender/Tokenization/MTAtomTokenizer.swift),
the radical degree is passed the original font with script style; that
tokenization path's ordinary-text renderer uses the supplied font directly.
The degree is therefore not explicitly given the reduced font used by the
separate script-rendering helper. In
[MTRadicalDisplay.setDegree](https://github.com/airanluo-dot/Axiom/blob/a5629aafde2b4f268e07ed038d50521d536dae20/Vendor/SwiftMath/Sources/SwiftMath/MathRender/MTMathListDisplay.swift),
the degree's position and the radical's width are updated, but the degree's
raised ascent is not included in the radical's reported ascent.
[MTMathImage](https://github.com/airanluo-dot/Axiom/blob/a5629aafde2b4f268e07ed038d50521d536dae20/Vendor/SwiftMath/Sources/SwiftMath/MathRender/MTMathImage.swift)
uses that reported ascent/descent to size the image; Axiom adds only two
points of inset on each side.

Reading the bundled Latin Modern glyph outlines and MATH constants gives a
useful source-level cross-check for this 30-point fixture: reported radical
ascent 28.68 points, descent 2.52, degree raise 15.696, and an unscaled digit
ascent of 19.98. The resulting image height is 35.2 points, whose 2× ceiling
is the observed 71 pixels. Under those metrics, the degree extends about
4.996 points beyond the image's upper bound. This is a calculation from the
fixed font and source, **not a new Core Text execution or a measured count
of lost pixels**. The missing metrics contribution is established by source
inspection; a native oversized-canvas regression should verify the actual
ink extent before and after a targeted fix. Merely increasing a fixed inset
would not establish containment for arbitrarily tall degree expressions.

All six originals were upright, had white or transparent backgrounds, and
used the non-inverted path. This run does not exercise other EXIF orientations,
dark-image inversion, photographs, paper perspective, noise or handwriting.
The four small SwiftMath fixtures have been substantially enlarged; their
success is not evidence that enlargement recovers missing image detail.

## Per-image raw output and interpretation

The following code blocks preserve the raw decoded strings, including spaces.
No normalized or repaired replacement has been substituted for the model
output.

### 1. Ordinary text control: printed-text.png

~~~latex
\mathsf { A x i o m } 1 2 3 4 5
~~~

The visible letters and digits are represented, but in mathematical typography
with separated tokens. The input is ordinary text, **Axiom 12345**, rather than
a mathematical expression. This output is useful for character and orientation
inspection; it is not evidence of faithful ordinary-text formatting and must
not be interpreted as a product of variables or automatically submitted to
the calculator. The formula model does not replace the ordinary Vision text
OCR path on the strength of this control.

### 2. Three separate formulas: printed-two-dimensional.png

~~~latex
\frac { x + 1 } { 2 } \quad x ^ { 2 } \quad \sqrt { x + 1 }
~~~

The output includes the three reference items, (x + 1)/2, x² and √(x + 1), in
the visible left-to-right order. The original image has no operator joining
them. The model's spacing commands preserve a visual gap, not a mathematical
relation. It would be incorrect to silently infer multiplication, an equation
or one shared expression from this output.

The optional layout detector was not loaded. A future workflow must retain
the separate regions or obtain an explicit user selection/correction before
calculating. This image is a layout and ambiguity control, not a single-formula
accuracy case.

### 3. Single fraction: swiftmath-fraction.png

~~~latex
\frac { 1 } { 2 }
~~~

The numerator, denominator and division structure agree with the rendered
reference 1/2. The subsequent Build 48 CLI and MCP checks accepted this unchanged
string, produced a division AST and returned the exact rational value 1/2.

### 4. Single indexed radical: swiftmath-indexed-root.png

~~~latex
\sqrt [ 3 ] { 8 }
~~~

The output identifies a cube root of 8, consistent with the visible index and
radicand and with the source reference root(8,3). This is a structurally
appropriate LaTeX proposal. Its spaces between the macro and optional index
exposed a downstream Axiom input-compatibility defect: the first Build 48 CLI
and MCP checks rejected the unchanged string. That rejection is separate
from the model's recognition of the index. The top-edge contact described
above remains a separate image-bounds limitation.

### 5. Single matrix: swiftmath-matrix.png

~~~latex
\begin{bmatrix} 1 & 2 \\ 3 & 4 \end{bmatrix}
~~~

The bracket type, two rows, two columns and row-major element ordering agree
with the reference matrix [[1,2],[3,4]]. The subsequent Build 48 CLI and MCP
checks accepted this unchanged string and returned the expected typed matrix
with exact entries.

### 6. Single piecewise expression: swiftmath-cases.png

~~~latex
\left\{ \begin{array} { l l } { - \left( x \right) } & { \left( x < 0 \right) } \\ { x } & { \left( x \geq 0 \right) } \end{array} \right.
~~~

The raw string uses a left brace and a two-column array rather than the
reference's cases environment. Its visible row structure describes −x for
x < 0 and x for x ≥ 0, matching the rendered piecewise expression. This is
a different LaTeX representation of the observed structure, not a token-for-token
match to the reference source. The first Build 48 CLI and MCP checks rejected
the array environment; that parser limitation must be addressed before this
proposal can enter the shared calculation path unchanged.

### First downstream engine check

[CoreML-LaTeX-Build48-Before.json](Evidence/CoreML-LaTeX-Build48-Before.json)
preserves the actual CLI/MCP requests and responses against the unchanged
model outputs. Each protocol received ten requests across the four single
formulas: **four requests passed and six failed**. Fraction and matrix
parsing/evaluation passed; indexed-root and piecewise parsing/evaluation did
not. The two non-single-expression controls were deliberately excluded from
calculation. These request counts are not formula-model accuracy statistics.

This is a historical before-repair observation. Subsequent normalizer changes
and their exact protocol results require their own validation record. Visual
agreement, parseability, typed mathematical evaluation and product correction
behavior are distinct checks.

## Measured timings

The values below are taken from result.json and rounded to three decimal
places. Decoder time is the sum of the saved individual step durations;
token counts include EOS. Total time includes the image's reading,
preprocessing, inference and small surrounding costs, so it need not equal
only encoder plus decoder time.

| Input | Preprocessing ms | Encoder ms | Decoder sum ms | Image total ms | Decoder calls |
| --- | ---: | ---: | ---: | ---: | ---: |
| Ordinary text | 426.997 | 1414.324 | 491.221 | 2336.118 | 22 |
| Three separate formulas | 160.133 | 999.816 | 1139.365 | 2302.018 | 45 |
| Fraction | 126.926 | 915.126 | 368.551 | 1411.933 | 15 |
| Indexed root | 68.364 | 646.705 | 386.193 | 1113.687 | 15 |
| Matrix | 50.356 | 675.013 | 534.514 | 1262.899 | 26 |
| Piecewise expression | 56.923 | 578.239 | 1640.615 | 2278.954 | 88 |

Model compilation/loading was recorded separately:

| Model | Compile ms | Load ms |
| --- | ---: | ---: |
| Encoder | 276.961 | 2038.837 |
| Decoder | 140.162 | 1656.971 |

The entire probe reports **15575.362 ms**. This was one sequential run with
one model load and one inference per image. There is no controlled cold/warm
comparison, latency distribution, throughput benchmark, memory measurement,
energy measurement, GPU/Neural Engine comparison or physical-device
performance acceptance. In particular, the first image's longer encoder
time must not be turned into a warm-up or hardware-performance claim without
a separate measured experiment.

## Remaining product and acceptance work

The practical result is that this fixed package can produce inspectable
formula proposals using native Core ML on the target architecture. Product
use still needs the separately validated local-resource integration, bounded
and cancellable work, original-image provenance, an editable correction step,
and a shared-engine parse/evaluate path that preserves mathematical meaning.
The probe itself is not a product dependency or a completed OCR feature.

The model's predictions are not an explanation, a proof or a numeric oracle.
The correction interface must preserve the original image and raw proposal,
make unresolved syntax and layout ambiguity visible, and let the user or
agent confirm the intended expression before execution. Recognition must not
silently merge the three-formula control or calculate the ordinary-text
control.

Broader acceptance still needs a labeled, independently reviewed corpus
covering varied printed notation, handwriting, nested structures, long
expressions, multiple regions, low resolution, color/contrast and other
orientations. It must measure meaningful expression/structure outcomes and
record real failures. The 1024-step cache and repetition/deadline limits
remain observable limits. Core Graphics sampling remains unverified against
the fixed upstream antialiased preprocessing, as recorded by every result's
false torchvisionPixelParityVerified field.

No broad accuracy percentage, handwriting success, full native UI acceptance
or Beta release readiness follows from these six examples.
