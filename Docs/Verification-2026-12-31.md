# Continuation verification — 2026-12-31 (Asia/Shanghai)

## Build 51 recognition continuation checkpoint

Prepared from Build50 `6a05d5e77d3d742c0791e9f83662c8d4db13ca0b` on existing
`main`; numeric build **51**, unreleased first Beta. Actual local parallel
compilation/testing passed **776 XCTest +58 Swift Testing**, zero failures or
errors, in 35.039 seconds including compilation. Stable fingerprint:
`2fc85fe4d93c218a9837e80838447357cb780ec955709265f2306550abb7d572`. Actual CLI/MCP shared protocol checks passed, including 8 solver
and 7 derivation cases per protocol. Thirteen actual CLI drawing/mode/limit and
unsupported-host checks passed; Linux MCP correctly reports no native recognition
tool. This is not a native recognition success.

The exact archived handwritten input, original six images and existing PencilKit
fixture remain unchanged. New formula drawing uses the same original native
stroke conversion and actual PKDrawing rendering before the existing Core ML
backend. A separate fast Vision recovery preserves accurate failures and reports
its true quality/configuration. Native tests and the relocated bundle harness
retain the new derived image, original stroke/archive provenance and raw model
result, checking the independent mathematical reference only after inference.
Actual macOS execution is pending.

`Evidence/Build51-ReferenceResults.json` indexes the unchanged 15-member
`Evidence/Build51-Validation.zip`, SHA256
`6e070c014f10bb5da42edfc35ef4ce134691607a49a5f8226da3e6b40c9debfe`. It preserves the first fixture-preparation failure caused
by a missing unified-diff EOF marker, its exact-byte restoration, and independent
full-file application checks. No expected hash or accuracy assertion was weakened.
The Build50 portable CI artifact now confirms 774 XCTest/55 Swift Testing and all
references; its native job is still queued in the recorded snapshot.

## Build 50 scope-correctness checkpoint

Prepared on existing `main` from `7c12e21d58511340d5b60eb2d6e86c4b4e2a354b`,
numeric build **50**, same unreleased `v0.1.0-beta.1`. Shared compilation and full
sequential tests passed **774 XCTest +55 Swift Testing**. A separate actual
CI-mode parallel run also passed, with XML recording 774/55 and zero failures
or errors. The first run's 2/771 XCTest failures revealed negative power-base
serialization; the shared correction and three added regressions retain all
original mathematical assertions. The failed log and actual CLI probes remain.

| Actual executable reference | Passed cases |
| --- | ---: |
| High precision, each CLI/MCP | 95 |
| Scope boundaries, each CLI/MCP | 51 |
| Returned solution-family domain guards, each CLI/MCP | 12 |
| Solver / derivations, each CLI/MCP | 8 / 7 |
| Matrix / distribution moments, each CLI/MCP | 16 / 30 |
| Named-function context, each CLI/MCP | 10 |
| Four original recognized single-formula outputs, requests per protocol | 10 |
| Native ABI integer / elementary / polynomial / interval / binary64 | 647 / 15 / 6 / 42 / 34 |
| Coverage metadata cases, original 358 rows retained | 16 |

All ten recorded final verification commands exited zero while source fingerprint
`12f8c2ec27f3c8838da463ee3b8000ed2f5deb55b08f0996565277d7940e90c5` remained unchanged.
`Evidence/Build50-ReferenceResults.json` records binaries and limitations. The
unchanged 30-member `Evidence/Build50-Validation.zip` has SHA256
`2691ce801dead66f7b1b995b5de5873dac98d4d8c0da999e08c3a9fdc3a625bc`. It includes initial failures, including the reference
checker's MCP scalar/array wrapper mistake, corrected without changing the product
contract. The system output-schema audit used an explicitly recorded earlier
Build50 binary; it is not relabeled as the final serializer-corrected executable.

The previous Build49 portable CI passed 728 XCTest/55 Swift Testing. Its full
native job cancelled with runner ID 0/no steps and unavailable logs; underlying
cause remains unknown. The separate six-image native model probe succeeded with
unchanged raw LaTeX/tokens. `Evidence/Build49-CIResults.json` and both unchanged
artifact ZIPs preserve those exact outcomes. Build50 native product, signing,
relocation and physical results remain pending. No accepted installer/tag/Release.

## Build 49 formula recognition and resource integration checkpoint

Prepared from `607dbbbfc39f52a0c87e8e58d08840061723e14a` on `main`; canonical
numeric build **49**, target still unreleased `v0.1.0-beta.1`. Actual local shared
compilation passed, followed by **728 XCTest with zero failures/errors** and
**55 Swift Testing**. The initial Linux XCTest actor-discovery failure and its
async-method correction are preserved in the validation archive; assertions
were not removed. Actual CLI/MCP references passed 8 solver, 7 derivation,
57 precision, 16 matrix, 30 moment and 10 function-binding cases. Four original
single-formula model outputs passed 10 AST/value requests through each protocol.
All six raw outputs are preserved; the two non-single inputs are not evaluated.
Native ABI references and 16 coverage-gate checks also passed.

Verified executable-reference source fingerprint:
`211484d6807bf36679449316794fc44577a07b6e8e0a215450a21216b94623e9`.
`Evidence/Build49-ReferenceResults.json` indexes actual commands, binaries and
original logs/receipts in the unchanged 23-member validation ZIP, SHA256
`f2d5d01db68151ab192ed4e0c444f9727f2001adeeb0b68756cd330184855dba`.
Product Core ML compilation/inference, new radical raster tests, installed
resource loading, signatures, relocation, GUI and physical checks are **pending**.
They are not inferred from the earlier standalone probe.

A separate actual-CLI scope audit found defects not covered by those passing
suites. Its three raw transcripts and precise examples are preserved in
`KnownLimits.md`; equation-system domains, tangent scaling, finite unit conversions,
precision function coverage, table-header search and extreme-scale list statistics
remain unresolved. No complete acceptance or installer publication is claimed.

## Build 48 accessibility and independent Core ML probe checkpoint

Implementation `a5629aafde2b4f268e07ed038d50521d536dae20` follows
`01fef1c49c9308a0d5e11ee7a6a98995edd5373c` on the existing `main`, numeric
build **48**, unchanged unreleased target
`0.1.0-beta.1`. It adds structural AX help/actions, four macOS regression
sources, a locked independent native recognition probe and durable evidence.
[Verification CI 52854799510](https://github.com/airanluo-dot/Axiom/actions/runs/52854799510)
portable job `163621194980` passed **717 XCTest +49 Swift Testing**, the 16
scope/status checks and every actual CLI/MCP reference. Its unchanged downloaded
artifact is `Evidence/Build48-Portable-CI.zip`, 231795 bytes, SHA256
`a94a0e06e1fdacabf282cf8c36864ddc8a75740b27239c03812efe5c826d47a5`.
Native job `163622341661` completed with **741 XCTest passed**, **61/62 App
Swift Testing**, **1/1 Document**, and **26/29 Recognition**. All four new AX
structural tests passed. Two Vision images, the PencilKit fraction candidate,
and the SwiftPM test host's unregistered custom UTType failed. The actual Xcode
App and App Intents metadata **built successfully**; packaging then failed at
codesign with `unsealed contents present in the bundle root`. Relocation and
launch did not run. The unchanged 58-member native evidence ZIP is
`Evidence/Build48-Native-CI.zip`, SHA256
`ed5afc73a95947657319a66cfc7a15056b314a6250c3179fa8f93d55b782ff63`.

[Model probe CI 52854799716](https://github.com/airanluo-dot/Axiom/actions/runs/52854799716)
job `163621195447` **passed** on ARM64 macOS 27.0.1 with actual Swift/Core ML
compilation, model loading, six encoder and 211 decoder calls. Six unchanged
fixtures returned complete UTF-8 LaTeX and EOS. `CoreMLFormulaProbeResults.md`
distinguishes four single-formula structures from the text and multi-formula
controls, records original downstream parser failures, and documents the root
index boundary finding. The complete unchanged 14-member artifact is
`Evidence/Build48-CoreML-Probe.zip`, SHA256
`c1c8ac9b09bab954d5a7335b3fc1a8ab786de421d9468ee552897d1a6c074f41`.
`Evidence/Build48-CIResults.json` preserves the completed metadata and excerpts.

| Check | Actual local result |
| --- | --- |
| App/version regression selection | 60 XCTest, zero failures/errors; 24 Swift Testing passed |
| New AppKit accessibility tests | Four test sources; not executed on Linux |
| Fixed formula model preparation | 10 files, 184932894 bytes and all six original image hashes verified; exit 0 |
| Real same-size corrupted model-package file | Full verification-only CLI rejected it with exit 1 and a checksum error; nine other files verified and the original cache unchanged |
| Probe platform guard | Linux branch compiled and exited 78 with an explicit unsupported-platform message; no Core ML compilation or inference |
| Coverage preservation / state contradictions | 16/16 focused metadata checks passed; actual repository check exit 0, release gate exit 1 for all 358 pending requirements |
| Native probe workflow | YAML parsed; uses actual locked files and six original inputs on `xcode-27`; execution result pending |

`Evidence/Build48-ReferenceResults.json` indexes the exact original local logs,
XML and preparation/guard/checksum receipts. These checks do not claim the
complete mathematical suite was re-executed locally for Build 48. The prior
Build 47 complete local and portable CI results remain separately recorded.
The subsequent real native evidence is above. Physical VoiceOver, Shortcuts,
broad recognition accuracy and complete product acceptance remain pending.

Scope preservation now has a fixed Build 39 baseline, shared validation and
focused checks in `script/test_coverage_gate.py`. The baseline is included in
the source fingerprint and verification workflow paths. Exact command outputs,
accepted additions, rejected removals/replacements/status contradictions and
the still-blocked real release are retained in
`Evidence/CoverageGate-Build48-Results.json`. No production acceptance row was
changed to passed while exercising the checker.

At Build48 the model probe is not a product dependency or a substitute for failed Vision
or PencilKit tests. It records all raw proposals, stopping causes, interfaces,
timings and prepared PNGs, and never supplies reference expressions to the
model. Core Graphics interpolation is explicitly not verified pixel-equivalent
to upstream Torchvision. See `CoreMLFormulaProbe.md` and `FormulaAccessibility.md`.

## Build 47 formula binding, exact moments and import checkpoint

Implementation `25bf16ea327dbb3601a0cb70cd17f28f40bf2966` follows
`68e4ce37793ac4611a960d98408f964575393432` on `main`, with canonical numeric
build **47** and unchanged unreleased target `0.1.0-beta.1`.
[CI 52850198309](https://github.com/airanluo-dot/Axiom/actions/runs/52850198309)
portable job `163605640129` passed all 717 XCTest, 49 Swift Testing and actual
reference suites below; native job `163606790757` cancelled after 15 minutes
and 1 second with no assigned runner or executed steps. The underlying reason
is not established. Completed log
excerpts and artifact provenance are in `Evidence/Build47-CIResults.json`.
Verified local source fingerprint:
`f64333bd54e1d6f0da2af012aa338fb23adb55d2cda7ba99de3797656c9665f7`.

| Check | Actual final result |
| --- | --- |
| Targeted shared tests | 74 XCTest, zero failures/errors |
| Full shared suite | 717 XCTest, zero failures/errors; 49 Swift Testing passed |
| Actual CLI/MCP interoperability | Existing document/plot/cancellation checks, 8 solver cases, 7 derivations and typed unsupported derivation passed |
| Independent high precision | 57/57 cases through each CLI and MCP passed, including 17 new inverse-hyperbolic references |
| Independent matrix references | 16/16 through each executable passed |
| Independent distribution moments | 30/30 through each executable passed; nearest binary64 values and true zero/omission states agree |
| Formula binding and interchange | 10/10 through each executable passed; 7 cases also complete both editable format round trips and independent presentation checks |
| Actual C/C++ ABI | 629 integer, 15 elementary, 6 polynomial, 21 interval and 34 rational conversion/sqrt checks passed |
| New macOS code and fixtures | Static API review completed; actual native compilation, PDF/SwiftMath/pasteboard tests and physical interaction remain pending |

`Evidence/Build47-ReferenceResults.json` contains test counts, binary and reference
hashes, and an index of the complete `Evidence/Build47-Validation.zip` archive.
The archive contains 44 original result/log/export files with byte-for-byte
verification, including every actual CLI/MCP formula transcript. It is test
evidence, not an installation package. Its SHA256 is
`1939180f471df6fcdf3f49b9e42f97132227543bec9ae59e624dc9fa5301f93f`.

The new formula path preserves user/native overrides, literal notation, explicit
builtin/alias identity, nested context and disabled-definition scope. Native
presentation and interchange have explicit purposes so beautiful display does
not silently change persistence semantics. All existing strict AST assertions
remain. The import correction retains batches received while work is active and
routes generic XML through the existing strict MathML parser.

Distribution moments retain exact binary64 inputs in GMP rationals, then use
outward MPFR bounds for each final field. Standard deviation is taken directly
from exact variance. The independent reference covers 11 families; it does not
validate their CDF, quantile, median or weighted-discrete branches. Omission
checks establish an absent field plus a nonempty note, not semantic validation
of every note's wording. Fifteen new mathematical XCTest and four import-queue
XCTest passed; all sixteen new portable formula XCTest passed.

Three corrected development failures are kept separately in the archive:
AxiomNumerics initially lacked its newly required AxiomMath dependency; an indexed
root test expected the string `2` while the established real value serializes as
`2.0`; and the initial formula protocol harness expected the internal enum shape
instead of the public `kind`-tagged AST. The corrections respectively declared
the dependency, retained strict numeric equality to 2, and fixed only response
decoding. No independent expected value/AST or product acceptance threshold was
relaxed. Final results above were executed after those corrections.

Build 46 native jobs `163585240263` and `163594379275` each cancelled after 15
minutes and 1 second, with no runner and no executed steps. The exact metadata is
`Evidence/Build46-CIResults.json`; no source failure or native success is inferred.
The retry's shared job entry has the same original timestamps and is not counted
as a second shared run. The latest actually executed native evidence remains
Build 45, including its three recognition failures and App Intents packaging
failure. Its original XML/rendering/recognition fixtures are now persisted in
`Evidence/Native-Build45-Fixtures.zip` with a complete member manifest.

## Build 46 shared derivations and native geometry checkpoint

Implementation `8d4852983365914b7a448392412654f7dea841c8` follows
`14ecac63bbb9250bec9b611ffef17ce9caf99cc3` on `main`; the target remains
unreleased `0.1.0-beta.1`, numeric build 46.
[CI 52843701971](https://github.com/airanluo-dot/Axiom/actions/runs/52843701971)
portable job `163583541935` passed the complete shared suite and actual executable
checks. Native job `163585240263` and retry `163594379275` were both cancelled without a runner or executed steps; there is no Build 46 native result. See `Evidence/Build46-CIResults.json`.

| Check | Actual result |
| --- | --- |
| Focused modules and domain boundaries | 57 XCTest passed, zero failures/errors |
| Full shared suite | 682 XCTest passed, zero failures/errors; 49 Swift Testing passed |
| Actual CLI and MCP | Existing interoperability plus 8 solver cases, 7 derivations and typed unsupported derivation passed |
| Independent precision references | 40/40 through each executable passed |
| Independent matrix references | 16/16 through each executable passed |
| Native geometry integration | 8 actual shared-API regressions passed on Linux; macOS View type-checking/interaction pending |
| App Intents metadata correction | Framework-defined `.json` input filter implemented; native conformance test and real Xcode packaging pending |

`Evidence/Build46-ReferenceResults.json` preserves full CLI/MCP responses,
analytic expectations, binary hashes, test XML hash, reference receipt hashes
and source fingerprint
`cc664644fbd8ec6fd1293a2c852d38d995681716f6bb03da34af933c816281c6`.
CI now uploads its independently generated `artifacts/protocol/InterfaceResults.json`.

The shared solver records its actual rational-form/domain/factor/remainder
operations for learning mode. A reused exact `gcd(P,P′)` reduction reaches the
existing quadratic path for repeated irrational factors, while retaining
original restrictions and unresolved higher-degree status. The before cases are
`Evidence/LearningSolve-Before.json` and `Evidence/RepeatedQuadratic-Before.json`.
`NativeGeometryEditing.md`, `NativeLearningSolve.md` and `LearningDerivations.md`
describe the real native adapters and their limits.

The first learning-only compilation attempt found a property-name typo in the
new geometry helper (`angleUnit` versus the existing `angleMode`). It is retained
in `artifacts/continuation/build46-learning-compile-failure.log`. The corrected
42-case learning run preceded the final 57-case and 682-case runs; it is not
claimed as verification of the subsequently added repeated-root/geometry cases.

## Build 45 solver and native compilation checkpoint

Implementation `67fbec61a188e167b0658f22d75001e2324423a6` follows
`b4f20eaca5204d2a6a2d3a3521371b26e13ef4c9` on `main`. The canonical version is
still the unreleased `0.1.0-beta.1`, with numeric build 45.
[CI 52837681674](https://github.com/airanluo-dot/Axiom/actions/runs/52837681674)
portable job `163563047029` passed the shared suite and actual executable checks.
Native job `163564471107` completed with failed recognition and App Intents
metadata extraction. The actual native XCTest XML records **677 tests, zero
failures/errors**. Separate Swift Testing processes passed **54 App tests** and
**1 Document test**; Recognition ran **29 tests, with 3 failures**. Thus 81/84
Swift Testing cases passed; native verification as a whole did not pass.

The SceneKit identity/camera and four actual SwiftMath typesetter tests passed.
Both accurate Vision image fixtures still failed, and PencilKit returned nil
for the whole drawing and its three real subsets. App Swift compilation passed
but metadata extraction rejected `UTType.axiomWorkspace` at AxiomIntents.swift:93.
The distribution step exited 65, so relocation and launch were skipped.
Artifact `18278527208` contains original XML, rendering and recognition evidence;
ZIP SHA256 is `314d7971edad400aae31aae4ef7c888fa434c155ffa47294d8aad262fcbc8e75`.
See `Evidence/Native-Build45-Log-Excerpts.txt`, `RecognitionVerification.md` and
`FormulaTechnology.md`. This does not establish physical Mac acceptance.

| Check | Actual result |
| --- | --- |
| Final full shared suite | 654 XCTest, zero failures/errors; 49 Swift Testing passed |
| New solver regressions | All 16 methods included in that full suite |
| Actual executable interoperability | Original checks plus 8 solver cases passed through both CLI and MCP |
| Independent precision references | 40/40 through each CLI and MCP passed again |
| Independent matrix references | 16/16 through each CLI and MCP passed again |
| Repository/dependency/schema/workflow validation | Passed; all 358 requirements retained |
| SceneKit and Testing compiler corrections | Actual native Build 45 compilation and relevant tests passed; separate recognition/metadata failures remain |

The final source fingerprint is
`f82e448e5f43dc986b15e6fe2684e83a386632fb6722602621609f62e93122e2`.
`Evidence/Solver-Build45-ReferenceResults.json` records full actual solver
responses, binary hashes, version, test counts and the matching precision/matrix
receipt hashes. The complete local test receipts are
`artifacts/continuation/build45-verified-tests.xml` and its log; CI runs the same
suite and preserves its independently generated receipts.

The solver now reuses its existing bounded rational-factor search and exact
division before the linear/quadratic remainder. It preserves original-domain
holes, repeated-root uniqueness, exact interval decisions and truthful
incompleteness for unresolved higher-degree or unverified candidates. No search
bound was expanded and no general algebraic completeness claim was added.

Independent review caught two additional problems during this implementation.
First, the earlier quadratic path accepted a display coordinate when the exact
root lay outside the interval; linear/quadratic denominator exclusions had the
same issue. Four actual CLI failures remain in
`Evidence/QuadraticInterval-Before.json`. Exact algebraic comparisons now decide
membership before display projection. Second, a proposed local product scale
could conceal a near-pole residual elsewhere in the original equation. Its
actual response remains in `Evidence/PolynomialResidualScale-Before.json`.
The scale extension now requires both entire original sides to be globally
defined polynomials. The original-domain, cancellation and near-pole assertions
were retained, including equivalent reciprocal and moved-side expressions.

The initial 49/54 targeted and 648/653 full-suite passes were intermediate
results; they did not establish the later fixes. Only the final 654-case suite
and subsequent real executable checks above correspond to this checkpoint.

The native workflow now saves a dependency cache immediately after the actual
library build and ABI checks pass, so a later UI compile failure does not discard
that verified cache. Cache-save failure alone is nonfatal; native compilation,
mathematical assertions and relocation remain strict. Ordinary verification
uploads test/build evidence only. DMG/ZIP files and their checksums are published
only by the existing release workflow after complete acceptance.

## Build 44 mathematical and deployment verification

Source checkpoint: Build 44,
`b4f20eaca5204d2a6a2d3a3521371b26e13ef4c9`, parent evidence revision
`a43b0b5b8bca871c58bc3ce199b4ee5dc13127c3`.
[CI 52832790995](https://github.com/airanluo-dot/Axiom/actions/runs/52832790995)
portable job `163546473313` also passed the full shared suite and actual
CLI/MCP reference checks. Native job `163548220710` passed its dependency/ABI and
actual CLI/MCP steps, including the 16 matrix references on Apple Silicon. Its
test and App compilation failed on the same Testing macro and `SCNNode.userData`
errors recorded for Build 43. The completed log contains no additional blocking
SwiftMath/editor/matrix compile error. Relocation and App launch were skipped.
It predates the Build 45 native compilation fixes.

| Check | Actual result |
| --- | --- |
| Matrix/numerical/automation targeted suite | 90 tests passed |
| Full shared Swift suite | 638 XCTest, 0 failures/errors; 49 Swift Testing passed |
| Original actual CLI/MCP checks | Passed |
| Independent linear algebra references | 16/16 CLI and 16/16 MCP passed, including independent Decimal100 residual/orthogonality/stationarity checks |
| Independent high-precision references | 40/40 CLI and 40/40 MCP passed again |
| Native bundle verifier | Python syntax and real portable request assertions passed; macOS relocation not executed yet |
| New DSYEV/QR native branch | Build 44 ARM64 executable references passed; see the original native receipt below |

The original scale failures remain in
`Evidence/LinearAlgebraScalingBefore.json`; full fixed outputs, input fixtures,
binary hashes and tested source fingerprint are retained in
`Evidence/LinearAlgebra-Build44-ReferenceResults.json`. Valid previously working
mixed-magnitude diagonal cases remain valid. The fixed mathematical expectations
were not changed to accept a new unsupported result.

The unchanged original ARM64 matrix receipt is
`Evidence/LinearAlgebra-Build44-NativeResults.json` (SHA256
`082dce3ea2d5159f509ad38b18d13fc6f1ffd688f22a2d5bea2ac8ccdbfbf831`).
It records a clean Build 44 source tree, Darwin/arm64, both executable hashes and
16/16 passes on each interface. Three default non-diagonal spectrum cases
explicitly report `Apple Accelerate LAPACK DSYEV; scaled input`, with no invented
iteration count. Four non-diagonal least-squares results pass independent
stationarity/value checks. Their public output is an array; the native QR
backend is supported by the actual result plus the platform-specific source
path, not by a separately recorded symbol-call trace. Legacy Accelerate CLAPACK
deprecation warnings remain nonblocking and are not performance measurements.

The native bundle check is now part of CI and the release workflow. It must
execute a real copied app on ARM64 before relocation is described as passed.
`KnownLimits.md` records the observed higher-degree exact-root limitation found
while validating its requests. No fabricated result replaced that incomplete
solver result. The mathematical shared-suite successes here do not close those
remaining product requirements or physical Mac acceptance.

## Build 43 environment correction

Implementation `f6758c8734336124905c85d224525f78c988925f`: [CI 52829338484](https://github.com/airanluo-dot/Axiom/actions/runs/52829338484), portable job `163534744243`, completed successfully. Its log records 631 XCTest, 49 Swift Testing, original executable checks, and all 40 independent precision cases through CLI and MCP. Native job `163537119635` completed with failure after passing the locked dependency build/ABI and actual CLI/MCP checks, including all 40 precision cases on ARM64.

The actual native compiler was Swift 6.4 / Xcode 27.1 on macOS 27.0.1,
Apple Silicon. Test compilation failed at
`NativeStrokeRecognitionTests.swift:47`: Testing 2084 expanded the key-path
`allSatisfy` assertion into a throwing closure without `try`. App compilation
failed because `SCNNode` has no `userData` member in `NativeSceneCamera.swift`.
The Build 45 source preserves the first assertion with an explicit nonthrowing
closure and stores node identity in a main-actor-isolated Objective-C associated
object, preserving scene role names. Neither correction is described as native
verified until the subsequent job compiles and runs it. Build 43 did not run
the native test executable, build a complete app, or launch it; it supplies no
new OCR/SwiftMath/trackpad acceptance result.

Build 42 CI (`52828171458`, portable job `163530784513`) passed all 631 XCTest,
49 Swift Testing and original executable-interface checks. The newly added
precision script then hit Git's checkout ownership check while collecting
`rev-parse HEAD` metadata; it exited 128 and its native job was skipped. This was
an evidence-collection failure, not a failed numerical assertion. Build 43 scopes
Git trust to the exact selected checkout for those read-only metadata calls;
global Git configuration and other directories remain unchanged.
The correction was locally checked using Git's `GIT_TEST_ASSUME_DIFFERENT_OWNER=1`: an ordinary metadata query failed with the same ownership diagnostic, while both source/status queries succeeded with the explicit selected-path trust.

Build 43 also addresses the Build 41 native source-download failure recorded
below. GNU official HTTPS mirror archives were downloaded and matched the
unchanged GMP/MPFR hashes. Real transfer failure/fallback and checksum-rejection
results are in `Evidence/NativeSourceMirrorReview.json`. This does not establish
that the subsequent macOS build passes; its actual result remains to be collected.

## Build 42 mathematical validation

Source: the Build 42 checkpoint on the existing `main`, parent
`be2a8e079dba32c441f6a235ea78ac23cfa5be9f`. Resolve the exact implementation
commit using `git log -1 --format=%H -- Sources`. No release was published.

| Check | Actual result |
| --- | --- |
| Full shared Swift suite | 631 XCTest cases, 0 failures/errors; 49 Swift Testing cases passed |
| Actual CLI and MCP | Original transport, document, domain and capability checks passed |
| Independent precision transport | 40/40 CLI and 40/40 MCP cases passed, with full decimal/error-code equality |
| Native ABI checks | 629 integer, 15 elementary, 6 polynomial, 8 interval checks passed |
| Additional independent interval/polynomial review | 31 interval cases; 8 polynomials with 190 coefficients; 4 zero-exponent calls passed |
| Native macOS 27 / physical use | Pending; Linux results do not establish this |

The precision repair uses outward-rounded real intervals, resolves predicates
before branches and requires both bounds to round to the same requested decimal.
Exact rational and supported elementary/π origins preserve genuine boundaries.
Actual CLI/MCP results and the source/fixture fingerprints are retained in
`Evidence/HighPrecision-Build42-ReferenceResults.json`. Detailed independent native
results and reproduction are in `Evidence/NativeArithmeticIndependentReview.json`.
The fixed reference fixture is `ValidationCases/HighPrecisionCancellation.json`.

The first full run detected one misleading generic note mentioning binary64 even
when exact source definitions were used. The text was corrected; the original
source-provenance assertion remains and the subsequent complete suite passed.
The SymEngine 0.16.1 polynomial exponent-zero loop was independently reproduced
with a subprocess timeout, then repaired in the adapter after input validation.
Actual zero-polynomial and nonzero-polynomial cases now return the unit polynomial
promptly; the expression evaluator still rejects undefined `0^0`.

The original Build 41 failures and their actual responses remain below and in
`Evidence/HighPrecision-Build41-Counterexamples.json`, preserving the full audit
trail. All 358 requirements remain mandatory; this is selected mathematical and
integration verification, not complete product acceptance.

## Build 41 historical checkpoint

The preceding implementation checkpoint was Build 41 of unreleased
`0.1.0-beta.1`, on the existing `main` history. Its implementation commit is
`51a4b30bfd8ae28340aba49ecb0d801c6aaef297`, with parent
`b19d07e694f0f09d7d312a28446509ea024a1623` (Build 40). Resolve the exact
implementation commit with `git log -1 --format=%H -- Sources/CNativeMath`.
This record does not establish complete Beta acceptance.

## Actual local results

Environment: Linux x86_64, official Swift 6.2 release toolchain; C/C++ compiler
versions and source hashes are recorded in the native build receipt. A Linux
run does not type-check AppKit, SwiftUI, SceneKit, Vision or Apple Silicon paths.

| Check | Measured result |
| --- | --- |
| Integrated Swift tests | 624 XCTest cases passed; 49 Swift Testing cases passed |
| Actual CLI/MCP executables | Passed: versioned capabilities, actual library versions, exact rational and 50-place arithmetic, typed disk actions, dynamic slider save/reopen/MCP result equality, plots, domain analysis and cancellation |
| Independent C ABI arithmetic | 629 integer/edge/concurrent-read checks passed against Python integers and GCD |
| Independent MPFR checks | 15 checks passed against Decimal at 300 significant digits and domain-error expectations |
| Independent SymEngine checks | 2 checks passed: exact polynomial coefficients and bounded-work rejection |
| GMP upstream make check | 177 passed, 1 skipped, 0 failed |
| MPFR upstream make check | 198 passed, 0 failed |
| SymEngine upstream suite | Not run; real build and the downstream ABI/Swift checks above ran |
| SwiftMath 1.8.1 | 39 pinned files hashed; mapped upstream source/resource bytes matched |
| Repository metadata, schema mirrors, YAML and shell syntax | Passed |

Commands and output are retained under `artifacts/continuation/`,
`artifacts/native-math/`, and `.native-math/`; CI now uploads the test XML,
independent-reference JSON, dependency build receipt and upstream logs.
The latest native ABI reference library SHA256 recorded locally is
`ef29a5fdea104b9a1dcb80a09e8e9eb5fd8837a4b99f4d3ae477308c5e696f7b`.
Python is used only as a development-time reference, not by any application
calculation path.

The same 624 XCTest + 49 Swift Testing cases and executable checks also passed
in [Build 41 portable CI](https://github.com/airanluo-dot/Axiom/actions/runs/52825307412),
job `163521055677`. Native job `163524624586` has started; its completed result is still pending.

## Build 41 defect, fixed by the Build 42 interval checkpoint

Independent review and a second actual CLI reproduction found a gap in the
existing adaptive fixed-point evaluator. At 20 requested decimal places:

```text
if(1-cos(1e-100)=0,1,2)       -> 1.00000000000000000000 (incorrect)
1/(1-cos(1e-100))             -> division_by_zero (incorrect)
(1-cos(1e-100))/1e-200         -> 0.50000000000000000000
```

For the exact positive input `1e-100`, `cos(x) < 1`; the conditional must choose
2. The first expression reported agreement at 191 working decimal places, but
the difference is of order `1e-200`. Agreement of two insufficient-precision
runs cannot certify zero or a branch predicate. This was a release-blocking
correctness issue. The Build 42 interval implementation and preserved reference
fixtures above fix the recorded failures without loosening their expected values. The expanded independent fixture contains
40 cases; actual CLI and MCP each passed 16 and failed 24 on Build 41. Raw
results and precise version/source identity are in
`Evidence/HighPrecision-Build41-Counterexamples.json`; the fixed expected values
and analytic basis are in `ValidationCases/HighPrecisionCancellation.json`.

## Previously failing fixtures and the preserved contracts

Build 39's missing `MathValue.geometry` seed case was fixed in Build 40.
[Build 40 CI](https://github.com/airanluo-dot/Axiom/actions/runs/52822453260)
compiled and then exposed four geometry fixtures and one slider transport
fixture. The geometry fixtures omitted `isValueDefinition=true` for `r=2`;
ordinary coordinate equations intentionally remain plots. The corrected fixtures
retain exact values, cycle and collision assertions. The native Inspector now
also exposes the real coordinate-definition choice, with portable logic tests.
The slider fixture incorrectly expected an extra `result` wrapper inside MCP
`structuredContent`. Its replacement checks the documented object schema, exact
maximum/value/block identity, and equality of structured and text output. An
actual CLI-to-file-to-MCP test independently checks this same transport.

The initial new typesetting test exposed needless TeX base braces that became
piecewise AST nodes on reimport. Serialization now uses visible parentheses when
mathematically needed and retains strict AST/value equality tests.

## Native and physical acceptance still required

Run the new actual ARM64 workflow on the implementation commit. Verify Xcode's
local package linkage, SwiftMath resource loading and rendered PNG fixtures,
SceneKit pose/hit testing, dynamic-library relocation and launching away from the
build tree. Previous Vision accurate OCR failed with an E5 model compilation
error; no fabricated OCR result or weakened assertion has replaced it. See
`RecognitionVerification.md` for the exact evidence and alternative evaluation.

Physical macOS 27 trackpad/IME/VoiceOver, autosave/external editing, OCR accuracy,
Shortcuts discovery, offline use and performance are still unaccepted. All 358
coverage requirements remain in the same first-Beta scope. No release/tag or
accepted installation package was created by this checkpoint.

## Build 41 native result: source download blocked before compilation

The completed result supersedes the earlier pending status in this record.
[Workflow 52825307412, native job 163524624586](https://github.com/airanluo-dot/Axiom/actions/runs/52825307412/job/163524624586)
ran source `51a4b30bfd8ae28340aba49ecb0d801c6aaef297` and concluded **failure**
on 2026-12-31 at approximately 03:55 Asia/Shanghai. The decoded job log records:

| Environment field | Actual reported value |
| --- | --- |
| Architecture | `arm64` |
| Operating system | macOS `27.0.1`, build `26A434` |
| Runner image | `xcode-27-arm64`, version `20261216.0451.1` |
| Xcode | `27.1`, build `27A9275` |
| macOS SDK | `27.0` |
| Swift | Apple Swift `6.4`, `swiftlang-6.4.0.34.1`, `clang-2100.3.34.1` |
| Swift driver / target | `1.168.6` / `arm64-apple-macosx27.0.0` |

Version/schema checks passed, including verification of the 39 pinned SwiftMath
source/resource files. The native-math cache was absent. The environment step
then attempted to download the pinned GMP 6.3.0 archive from
`https://gmplib.org/download/gmp/gmp-6.3.0.tar.xz`; all four connection attempts
timed out. Selected exact error lines, with their original UTC timestamps:

```text
2026-12-30T19:51:18.4255230Z curl: (28) Failed to connect to gmplib.org port 443 after 75016 ms: Couldn't connect to server
2026-12-30T19:52:34.5164410Z curl: (28) Failed to connect to gmplib.org port 443 after 75009 ms: Couldn't connect to server
2026-12-30T19:53:51.5650300Z curl: (28) Failed to connect to gmplib.org port 443 after 75008 ms: Couldn't connect to server
2026-12-30T19:55:10.6307220Z curl: (28) Failed to connect to gmplib.org port 443 after 75014 ms: Couldn't connect to server
```

`script/build_native_math.py:103` propagated `subprocess.CalledProcessError`
from `curl --fail --location --retry 3 ...` with exit code 28; the environment
step exited 1. No archive bytes were successfully obtained by those attempts.
The later native arithmetic reference script, Swift test compilation/execution,
CLI/MCP, distribution and app launch did not run. Artifact upload reported that
none of its requested native evidence files existed, so it uploaded no native
artifact.

This failure does not establish a SceneKit, Inspector, SwiftMath or OCR result.
It requires a reliable pinned-source download path, bounded connection/transfer
timeouts and unchanged SHA256 verification before a subsequent ARM64 run can
reach those native tests. Existing source/UI tests and acceptance thresholds
remain unchanged; the shared portable Build 41 success remains valid evidence
only for the modules that actually ran there.


## Build60 same-source shared verification

Source `d82c75e45ccd6cf960161f88afd803dd7b28cc7c`, fingerprint `ee2411cc2437a2fbdc9421588ad637ae8e7ee1e28c79a1efed4686cbc0c61364`, passed965 XCTest,58 Swift Testing and23 independent executable reference suites on Linux x86_64. The eleven command groups include actual native C ABI and selected upstream calls. `Evidence/Build60-ReferenceResults.json` records exact commands, binary/resources and raw archive hashes. The complete sequence began and ended at the same fingerprint.

Original358 requirements are retained; all remain pending final acceptance. Build58 native full-test failure, independent raster success and still-running subsequent diagnostics belong to that earlier source. No native UI, physical acceptance, release-gate pass, tag or published installer is inferred from this shared run.


## Build61 same-source shared verification

Clean local source `4d43219f1fb40c28121b6be009de2cb322ba2bc9` maps to the exact same Git tree
as remote `c42e6c5a22e276947599c12fa30ebf33bd7a2f78`. Fingerprint `8e2f602b8349658ad68cd7ed6cf3159dc4273ce1ebb1bb17dcaf2359667fabb2`
was unchanged across all12 command groups:977 XCTest,65 Swift Testing,24 actual
executable reference suites and native dependency/ABI/upstream checks passed.
`Evidence/Build61-ReferenceResults.json` preserves the raw archive, commands,
binary hashes and scope. The new rational cases pass45/45 per CLI/MCP and61/61
at the direct C ABI; the seven handwriting composition tests do not invoke a
new native model. Original native handwriting absence remains failed/pending.
All358 original requirements remain pending final acceptance; the release gate
still blocks publication. New-source Mac/UI/physical results have not run.
