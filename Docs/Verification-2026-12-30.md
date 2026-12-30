# Recorded verification: 30 December 2026

This is development evidence, not complete first-Beta acceptance. Every result
below belongs to its stated commit. Later working-tree changes require their own
run; a successful earlier run is not evidence for untested additions.

## Build 11

- Commit: [`b9f4b6585eaaffbf130c5ef44cfa1edf6ccdff27`](https://github.com/airanluo-dot/Axiom/commit/b9f4b6585eaaffbf130c5ef44cfa1edf6ccdff27).
- [Workflow run 52771129046](https://github.com/airanluo-dot/Axiom/actions/runs/52771129046).
- Portable job 163335895296: **passed**, Swift 6.2.4, x86_64 Linux,
  official `swift:6.2-noble` container.
- 124 XCTest cases and 4 Swift Testing recognition-contract cases passed.
- Actual CLI/MCP subprocess checks passed: exact rational evaluation, a 50-place
  square-root fixture, structured domain failure, revision-controlled disk save,
  MCP initialization/tool discovery/calculation/error response and clean stdout.
- [Portable xUnit artifact](https://github.com/airanluo-dot/Axiom/actions/runs/52771129046/artifacts/18248433386)
  is subject to the workflow's 14-day retention.
- Native job 163335895821: **failed during build** while opening
  `axiom-p.build/Objects-normal/arm64/main.d`. It did not reach a completed native
  test suite, bundle build, installer or launch verification.

Build 12 renames the SwiftPM app product to `AxiomApp`, eliminating its
case-insensitive name collision with `axiom`. The actual Xcode app remains
`Axiom.app`. Its native result must be recorded after the run finishes.

## Build 14

- Commit: [`e09a8301dafa059ab4b55e7be4cc966ae597817d`](https://github.com/airanluo-dot/Axiom/commit/e09a8301dafa059ab4b55e7be4cc966ae597817d).
- [Workflow run 52774251862](https://github.com/airanluo-dot/Axiom/actions/runs/52774251862).
- Portable job 163346584557: **passed**, 163 XCTest cases and 5 Swift Testing
  cases. This includes exact typed matrices and system classification, structured
  values in professional precision mode, extension hosts, table-name conflicts,
  note tokenization, arithmetic boundary corrections and elementary derivatives.
- The actual CLI/MCP harness passed, including equation-system invocation and
  cancellation of a running mesh request while a ping remains responsive.
- [Portable xUnit artifact](https://github.com/airanluo-dot/Axiom/actions/runs/52774251862/artifacts/18250856487)
  has the workflow's 14-day retention.
- This run did not yet establish native rendering, native recognition, packaging
  or physical UI acceptance. Build 15's later changes are not covered by it.

Build 13 compiled its shared additions but failed three assertions in one
rounding test: the expected fractions accidentally represented the unrounded
inputs. The returned values were 1.01, -1.01 and 2.68, which matched the intended
two-decimal rounding convention. Build 14 corrected the fixtures and reran the
complete shared suite; the calculation implementation was unchanged.

## Meaning of partial coverage evidence

`Coverage.json` may mark `automatedVerification: partial_pass` where the above
run executed relevant regression cases. This means that specific cases passed,
not that every input, UI route, mathematical behavior or public reference feature
is covered. Implementation and acceptance remain separate. Native interactions,
general two-dimensional math recognition, accessibility, actual frame pacing,
Shortcuts discovery and physical Mac acceptance have not been established by
these portable tests. No Beta release or installer has been published.

## Builds 15 and 16

- Build 15, commit `28932b6361bcc43a3b2ecdf91998dcb7fa8d19a6`, passed 179 XCTest
  and 11 Swift Testing cases, plus the actual CLI/MCP harness.
  [Run 52775188451](https://github.com/airanluo-dot/Axiom/actions/runs/52775188451),
  [portable artifact](https://github.com/airanluo-dot/Axiom/actions/runs/52775188451/artifacts/18251945007).
- Build 16, commit `12f0a8a43ca4bbab4574fe0d12662488addfc178`, passed 197 XCTest
  and 11 Swift Testing cases, plus the actual CLI/MCP harness. Added verified
  cases include exact stepped ranges and comprehensions, cooperative math
  cancellation, algebra/linear/quadratic derivations, statistical SVG scenes,
  and bundled schema lookup.
  [Run 52777591556](https://github.com/airanluo-dot/Axiom/actions/runs/52777591556),
  [portable artifact](https://github.com/airanluo-dot/Axiom/actions/runs/52777591556/artifacts/18252102990).
- Native jobs for earlier queued builds, including build 15, were cancelled
  without native execution. At 23:21 Beijing on 30 December, build 16's native
  job was still queued. It has not established native acceptance or an installer.
- Newer typed statistical objects, adaptive ODEs and native IME changes require
  their own CI results and are not counted in the above passing cases.

## Build 17 and its identified defect

Commit `3d3a28b8158e911472d6b88209f2931a808d9ba2` compiled and executed 228
XCTest cases plus 11 Swift Testing cases. One XCTest assertion failed: the
independent NIST pooled t fixture (statistic approximately −12.620585, 326 degrees
of freedom) returned zero instead of a two-sided probability approximately
5.273218316047391e−30. The old t CDF subtracted a central area from 0.5 and lost
that tail. The reference value and required tolerance are retained. The other
new ODE, statistical-object, seed and summary cases passed. The CLI/MCP step was
skipped after the failed suite; this run is not an overall pass.

[Run 52780452490](https://github.com/airanluo-dot/Axiom/actions/runs/52780452490).
Build 18 replaces cancellation-prone tail subtraction with direct tail formulas
and adds independent tail/interval fixtures. Its results must be recorded after
actual execution. Build 16's first native attempt was cancelled while unassigned
(no native build log); it was retried. Subsequent native jobs run independently
of branch concurrency, after portable correctness succeeds.

## Build 21: verified tail repair and shared form inputs

Commit `56dd6e61602482b5a898ced562a3a27ff07d3eb5` passed **251 XCTest
cases and 16 Swift Testing cases**, followed by the actual CLI/MCP subprocess
harness. This includes the unchanged NIST small-tail reference, nine additional
tail/interval regressions, summary and mixed raw/summary inference, nonzero-null
two-proportion inference, prime derivative domain/override cases, and portable
native-form request construction.

[Run 52784536852](https://github.com/airanluo-dot/Axiom/actions/runs/52784536852),
[portable xUnit artifact](https://github.com/airanluo-dot/Axiom/actions/runs/52784536852/artifacts/18254976361).
At 23:52 Beijing, its native job 163382573437 remained queued. This portable pass
does not establish native view rendering, recognition, installation or physical
acceptance. Builds 18–20 stopped on test compilation issues (an ambiguous `exp`,
a missing test-only `try`, and an oversized Swift Testing macro expression);
their expectations were preserved and the complete suite ran successfully in 21.

Build 22 adds construction claim certificates and numerical witnesses, actual
null-distribution diagrams, and data-derived linear-regression slope inference.
Those additions require their own run and are not covered by the build 21 pass.


## Build 22: geometry claims, inference diagrams and regression uncertainty

Commit `ddb9f4f4bfbc12225999955276fba8b2c33734ea` passed **274 XCTest
cases and 17 Swift Testing cases**, followed by the actual CLI/MCP subprocess
harness. New passing cases include eight construction-claim regressions, ten
null-distribution diagram and machine-route cases, and six regression inference
and form-input cases. Numerical geometry witnesses are distinguished from
replayable construction certificates. Regression uncertainty uses paired data,
residual degrees of freedom and independent reference values.

[Run 52785704686](https://github.com/airanluo-dot/Axiom/actions/runs/52785704686),
[portable xUnit artifact](https://github.com/airanluo-dot/Axiom/actions/runs/52785704686/artifacts/18254518839).

Build 21's native job and build 22's first native job were cancelled while still
unassigned, with no native execution steps. Build 22's failed-job retry was
queued at 00:19 Beijing on **31 December 2026**. The official `xcode-27` standard
Apple Silicon label remains configured. These queue results establish neither a
native source failure nor successful native acceptance. No installer or release
has been published.

Build 23 adds real color values, shared formula-driven plot rendering, geometric
claim controls, precise clipping, and domain-aware sampling changes. Their new
Swift cases are pending execution; Python reference checks and source review
are not substituted for a Swift or macOS test result. Internal build numbers do
not advance the target Beta number, which remains `v0.1.0-beta.1`.


## Build 24: color, clipping and sampling cases verified

Commit `dd00f7a9b640249b35f24b46d848c01001892f35` passed **308 XCTest
cases and 22 Swift Testing cases**, followed by the actual CLI/MCP subprocess
harness. This runs the unchanged color reference values, huge-coordinate and
subnormal clipping cases, curve/surface pole and jump exclusions, large finite
continuous controls, independent color-list mapping and original parametric
syntax integration. Build 23 stopped during compilation because a test's raw
JSON string delimiter collided with its hex-color text; build 24 fixes only
that delimiter and advances the internal build number.

[Run 52791205764](https://github.com/airanluo-dot/Axiom/actions/runs/52791205764),
[portable xUnit artifact](https://github.com/airanluo-dot/Axiom/actions/runs/52791205764/artifacts/18255769941).
At 00:31 Beijing on 31 December its native job remained queued.

## Build 22: actual native retry exposed failures

The retried native job **163396132306** eventually ran on the official
`xcode-27-arm64` image, Xcode 27.1 and Apple Swift 6.4 targeting macOS 27. It
compiled the native modules and executed their tests. Four PDF tests failed on
text preservation or script-position checks; two native image fixtures and one
IME undo test also failed. Consequently, CLI/MCP verification, distribution
packaging and process-launch steps for this native job were skipped.

[Actual native job](https://github.com/airanluo-dot/Axiom/actions/runs/52785704686/job/163396132306).
This is native execution evidence, not native acceptance. Later fixes need a new
run. PDF output, extracted character bounds and preview images are now retained
by the workflow to distinguish actual rendering defects from measurement errors.
No native tests are removed and no failed mathematical reference is loosened.

## Build 25: shared regressions and screen geometry verified

Commit `704a0a82b872c0e8fd835f9510342413fb111695` passed **322 XCTest
cases and 28 Swift Testing cases**, followed by the actual CLI/MCP subprocess
harness. New passing cases cover function redefinition during symbolic
integration (eight kernel and two automation cases), four independent linear
model design/offset/uncertainty cases, and six portable screen-space ribbon
geometry cases. Native SceneKit projection and pixel fixtures still require
their separate macOS execution.

[Run 52792790155](https://github.com/airanluo-dot/Axiom/actions/runs/52792790155),
[portable xUnit artifact](https://github.com/airanluo-dot/Axiom/actions/runs/52792790155/artifacts/18257692681).
At 00:46 Beijing on 31 December, build 24's native job had been cancelled while
unassigned and build 25's native job was still queued. Build 25 includes PDF
diagnostic output collection while retaining the original failed assertions.
Uncommitted regression-expression, typed calculus, IME, Vision and ODE changes
are not covered by this passing run. The first release target remains unchanged.

### Build 25 native execution and retained artifacts

Native job **163411040253** subsequently ran on the official macOS 27 arm64
image and completed its native compilation. Its xUnit report contains 337
XCTest cases: 333 passed and four PDF cases failed. The Swift Testing output
also retains two failing real-image recognition cases and one failing IME undo
case. This native job failed overall; its packaging and app-launch steps were
therefore skipped.

The new native SceneKit camera/resize projection tests and the real color/alpha
rendering fixture passed. This is automated renderer evidence, not physical
trackpad, VoiceOver or display-frame-pacing acceptance.

[Native run](https://github.com/airanluo-dot/Axiom/actions/runs/52792790155/job/163411040253),
[native evidence archive](https://github.com/airanluo-dot/Axiom/actions/runs/52792790155/artifacts/18258144691).
The downloaded archive's SHA256 was independently checked against GitHub's
reported digest: `c1d192e55593e8dd0f1c5c00a1744a7b1b28b87016478a6e8d7afb56d7cae767`.

Actual previews show complete underscore markers and correctly lowered
subscripts. PDFKit extraction reordered underscore glyphs onto separate lines,
which affects reusable/accessibility text and requires a production fix.
For the script fixture, actual character bounds place the base R at midY
688.8587 and the subscript 7 at 677.0228; the failed test instead measured the
same line-selection rectangle for both. Its measurement needs correction while
retaining the original script-position requirement. These observations do not
make the failed run a pass, and subsequent repairs require another native run.

## Builds 26–29: shared calculus, regressions and ODE documents

Builds 26 and 27 stopped during compilation. The first exposed a Swift type
checker timeout in a compound numerical-limit predicate. The second exposed
the same compiler limit in an ODE status-table expression and an incorrect
document-validation method name. The repairs split those expressions into
typed statements and call the existing `validated()` document operation;
mathematical reference values and assertion tolerances were unchanged.

Build 28 compiled and ran 373 XCTest cases and 30 Swift Testing cases. One
XCTest case failed because its fixed-color SVG fixture expected identifiers
that belong only to the formula-gradient rendering path. The corrected test
parses the actual SVG and independently verifies exactly three ordered points,
their viewport coordinates, connected topology, and fixed stroke properties.
It does not weaken the geometry or export requirement.

Commit `e4645c2c5384790c042bdf005c37722dd8aad53a` (build 29) passed all
**373 XCTest cases and 30 Swift Testing cases**, then ran the actual CLI and
MCP executable harness successfully. These include inline regression scheduling
and coefficient provenance, domain-aware limit classifications, separately
converged improper-integral components, shared ODE document insertion and
point/polyline export. The harness also exercises the new regression, limit
and improper-integration operations through real subprocesses.

[Build 26](https://github.com/airanluo-dot/Axiom/actions/runs/52797173347),
[build 27](https://github.com/airanluo-dot/Axiom/actions/runs/52797694126),
[build 28](https://github.com/airanluo-dot/Axiom/actions/runs/52798343069),
[passing build 29 shared job](https://github.com/airanluo-dot/Axiom/actions/runs/52799486580/job/163432988170),
[portable evidence](https://github.com/airanluo-dot/Axiom/actions/runs/52799486580/artifacts/18260967088).
At 01:13 Beijing on 31 December, native job 163434210501 was queued. Portable
success does not verify the pending PDF, IME or real-image recognition repairs.
The next parameter-color and infinite-series work is not covered by this run.
No release or installer is represented as complete.


### Build 29 native execution: rendering, editing and recognition evidence

Native job **163434210501** subsequently compiled and ran on macOS 27.0.1,
Xcode 27.1 and Apple Swift 6.4. Its 389 XCTest cases included **385 passes
and four failing PDF cases**. The fractional-layout and script-position test
passed using actual glyph bounds. Literal underscores, complete long-note
markers and oversized-formula source still failed PDFKit text extraction.
The retained PDF visibly includes those glyphs: its structure-tree `ActualText`
did not make PDFKit extract the intended logical sequence. This remains an
export/accessibility defect, not a waived assertion.

The original IME commit/undo/redo case passed. A separate real deletion and
undo case failed to restore the expected model/view string. Two real PNG
recognition cases failed at `accurate.perform`, Vision request revision 3,
with `Foundation._GenericObjCError.nilError`. The reported CPU/GPU inventory
is supported hardware evidence, not proof of which device the failed request
actually used. No lower-quality recognition result is substituted for an
accurate request. Native CLI/package/launch steps were skipped after failure.

[Native job](https://github.com/airanluo-dot/Axiom/actions/runs/52799486580/job/163434210501),
[retained native archive](https://github.com/airanluo-dot/Axiom/actions/runs/52799486580/artifacts/18261801478).
The downloaded archive's SHA256 matches the reported artifact digest:
`0b3832323c402e06b0b17ef5aacbdd00aae4920312ea66824ab4dd52b9deaf1c`.

## Builds 30–31: series and parameter provenance; native repair verification

Build 30 (`1c559a191024232a8983758db1238de8977745b0`) compiled and executed
407 XCTest cases: 406 passed and one API fixture failed with
`unknownOperation("plot.2d")`. It used an incorrect operation name; the public
operation is `plot2d`. All 30 Swift Testing cases passed. The series proofs,
finite-observation classifications, original-domain checks, exact remainder
certificates, original t/theta/r/u/v provenance and portable color consumers
ran without other failures. This is still a failed overall run; CLI/MCP and
native jobs did not proceed past the failed gate.

[Build 30](https://github.com/airanluo-dot/Axiom/actions/runs/52800653898),
[portable job](https://github.com/airanluo-dot/Axiom/actions/runs/52800653898/job/163436980972),
[portable artifact](https://github.com/airanluo-dot/Axiom/actions/runs/52800653898/artifacts/18261112409).

Build 31 (`a400867573766673b27501c8d44d147c667c9374`) fixes that fixture's
operation name, applies the actual AppKit transaction boundary to deletion,
cut, paste and standard editing commands, and retries a failed Vision request
once on CPU only if every reported compute stage explicitly supports CPU.
The retry retains the same original image, recognition level and revision;
success or failure retains evidence of the initial native failure and actual
requested compute-device configuration. These changes require a fresh native
run; neither repair is counted as accepted merely because it is implemented.

[Build 31](https://github.com/airanluo-dot/Axiom/actions/runs/52803688954).
No installer, signature, notarization, physical test or Release is claimed.


### Build 31 portable result and build 32 PDF repair candidate

The build 31 shared job passed **407 XCTest cases and 31 Swift Testing cases**,
then passed the actual CLI/MCP subprocess harness. Its native job was still
queued when this entry was written. The native retry and editing repairs are
therefore not yet accepted.

[Passing shared job](https://github.com/airanluo-dot/Axiom/actions/runs/52803688954/job/163447398578),
[portable evidence](https://github.com/airanluo-dot/Axiom/actions/runs/52803688954/artifacts/18262427930).

Build 32 copies generated PDF source text into the existing marked-content
`ActualText` properties using public Core Graphics PDF object APIs. It retains
the original drawing operators, fonts and resources, and removes only nested
replacement-text properties already covered by a complete outer replacement.
It does not add hidden duplicate text or alter visible source characters.
The repair adds native two-page pixel equality, full logical-text extraction,
unique search results and repeat-processing checks alongside the original
failed PDF cases. Portable tests cover token boundaries, nested replacements,
Unicode bytes and valid PDF number serialization. A separate parser experiment
on build 29's retained files supported this approach but is not PDFKit or
Swift execution evidence. Native acceptance still requires a passing run.

The same snapshot checks structured formula navigation before an AppKit edit
transaction begins, preserving existing slot navigation while retaining the
new undo transaction boundary. Actual command-dispatch tests cover navigation
without creating text changes or spurious undo registrations.

### Build 32 actual results

Build 32 (`34e3d56847dce9f7b2ebfd1e6464139767ac2ca9`) passed all **411 XCTest
cases and 31 Swift Testing cases** in the shared job, followed by the actual CLI
and MCP subprocess harness. Native job 163451592064 then compiled successfully
on macOS 27.0.1/Xcode 27.1/Swift 6.4 in 127.67 seconds. Its xUnit artifact
contains **430 XCTest cases: 424 passed and six failed**. Five failures concern
PDF logical text/search, including the new rewrite fixture. The sixth is the
actual pixel-color fixture for coincident three-dimensional parameter points.
The PDF rewrite did not satisfy PDFKit extraction, so its passing lexical tests
and unchanged pixels are not sufficient acceptance.

All **35 native app Swift Testing cases passed**, including the actual IME
commit, marked text, deletion/undo/redo, Unicode arrow selections and structural
command transaction tests. This verifies those specific AppKit fixtures; it is
not physical Chinese-input or accessibility acceptance. Of 16 recognition
Swift Testing cases, the two real-image cases still failed. Both the original
accurate Vision request and the explicitly selected CPU retry returned
`Foundation._GenericObjCError.nilError`; the retry output now records
`VNComputeStageMain:cpu` as the actual requested assignment and preserves the
preceding failure. Recognition remains unresolved. The one math-note token
Swift Testing case passed separately.

The failed native test step prevented native CLI, distribution packaging and
app-launch steps from running. Build 31's queued native job was subsequently
reported cancelled with no executed steps. No successful installer, signature,
notarization, physical test or GitHub Release is asserted.

[Build 32 shared job](https://github.com/airanluo-dot/Axiom/actions/runs/52804544633/job/163450319686),
[native job](https://github.com/airanluo-dot/Axiom/actions/runs/52804544633/job/163451592064),
[native evidence archive](https://github.com/airanluo-dot/Axiom/actions/runs/52804544633/artifacts/18264088893).
The downloaded native archive was independently checked against GitHub's digest:
`c265f1e46b5faa62d3e839f12def4f7643a4d7a995c6c9fd17ad5754e644bfe6`.
It retains the original recognition PNGs/failure JSON, PDF/PNG/text-bound fixtures
and native xUnit report. These observations were recorded at approximately
02:05 Beijing on 31 December.

## Build 33 candidate: shared components and native structural editing

The next coherent snapshot adds the shared mathematical component planner,
independent list plots, complete component-path color mapping, typed spatial
primitives with retained boundaries and fills, primitive API/export/native
consumers, structural formula selection/templates/clipboard, and simultaneous
typed/indexed/table actions. Its new tests include actual CLI/MCP list and
primitive requests, exact typed disk actions, geometry topology, extreme-range
clipping, object colors and native editable structure interactions.

At preparation time, repository metadata, schema synchronization, Python syntax
and whitespace checks pass locally. This Linux editor has no Swift compiler or
macOS SDK. New Swift compilation, mathematics, AppKit and Metal assertions must
run in the corresponding CI jobs before any pass is recorded. The preceding
build's pass counts do not cover this snapshot. Known shape-planning, timer and
recognition limits remain part of the same unreleased first-Beta target.

### Build 33 compilation and build 34 repair

[Build 33](https://github.com/airanluo-dot/Axiom/actions/runs/52809538030)
stopped during shared Swift compilation. `BuiltinFunctions` retained one old
`scalarNames` reference after exposing its shared broadcast metadata as
`scalarUnaryNames`. A slice-planning integer-array concatenation was inferred
as Foundation `IndexPath` rather than `[Int]`. Build 34 fixes that name and
explicitly annotates the integer array. No Swift tests, CLI/MCP harness, native
job or packaging step passed in build 33; no assertions were changed.

### Build 34 compilation and build 35 native repair candidates

[Build 34](https://github.com/airanluo-dot/Axiom/actions/runs/52810355280)
compiled the mathematical and automation additions, but the Swift compiler
timed out inferring one six-array warning concatenation in the native primitive
bridge. Build 35 replaces the chain with separately typed appends. The failed
build did not run its complete tests or executable interface harness.

Build 35 also includes two evidence-driven native repair candidates. The
coincident-point test now reads actual RGBA after explicit sRGB CGContext
conversion and records the original image/color profiles and previous sample
values. The expected source order, alpha formulas and 0.035 tolerance are
unchanged. Build 32's erroneous green in opaque blue closely matches a Generic
RGB-to-sRGB conversion; a successful next fixture is still required to confirm
the measurement repair. No renderer topology was changed for this hypothesis.

Vision preserves legacy automatic/CPU failures, records request-completion
errors, and then attempts the official Swift RecognizeTextRequest accurate
path on the same original image. Its fast request only supplies separate layout
evidence. Actual API, revision, quality and failure chains are retained; no
fast text is relabeled as accurate. Existing real-image assertions remain,
with an additional accurate-primary check. This code is not evidence that the
machine's recognition failure has been resolved.

### Build 35 test results and build 36 repairs

[Build 35](https://github.com/airanluo-dot/Axiom/actions/runs/52811009994)
compiled successfully in 60.73 seconds and ran **500 XCTest cases: 495 passed,
five failed**. All **32 Swift Testing cases passed**. The shared component,
spatial arithmetic, plot-family, primitive geometry, color mapping and native
portable-consumer cases ran without failures. The complete run still failed;
CLI/MCP and native jobs were skipped.

The five failing cases identified three concrete issues. Typed actions removed
existing scalar-variable mirrors even when an exactly representable result
could retain them, and rejected an explicitly declared `i` binding as though
it were the unshadowed built-in constant. The new plot-series schema omitted
the common top-level object type. Finally, a formula fixture replaced an entire
node with a new UUID and then expected its old UUID to survive. The actual
text-editing route preserves the original node, so the fixture now performs
that same text edit and retains its later focus-identity requirement.

Build 36 preserves scalar mirrors only for actual binary64 values or exact
rationals representable without rounding, permits explicitly declared constant
names, adds the schema object type, and corrects the fixture input operation.
The original assertions remain. [Build 35 xUnit artifact](https://github.com/airanluo-dot/Axiom/actions/runs/52811009994/artifacts/18264954246)
has reported SHA256 `ce13180ce4e209a1d0c7a971b967a485e7a26018f936195564ff2f25c3e98262`.

The same snapshot replaces the unsuccessful outer PDF replacement-text
strategy with normalization of compatible visible glyph runs. Font widths,
matrices and spacing reconstruct a single TJ sequence without adding glyphs;
original per-character Core Text ActualText and the complete structure-tree
source are retained. Relative placement, clipping, incompatible baselines or
styles, and singular transforms are not merged. The reference parser experiment
on seven build 29 PDFs (13 pages) produced byte-identical 2× rasters and retained
the long-note markers. That experiment is not Swift/PDFKit acceptance. Existing
native text/search assertions remain, and new native 1×/2× pixel checks await
the actual Mac run.

### Build 36 actual portable and native results

[Build 36](https://github.com/airanluo-dot/Axiom/actions/runs/52811942708),
commit `a95e1a7f30e2bb1cb49faf8d326639db1af39438`, completed the portable
job with **506 XCTest cases and 32 Swift Testing cases passing**. The actual
CLI/MCP executable checks also passed, including typed disk actions, independent
plot families and primitive objects.

The native job compiled in **127.58 seconds** on macOS **27.0.1 (26A434)**.
Its xUnit artifact contains **528 cases, zero failures, zero errors and zero
skips**. All prior PDF text/search failures, the new SF-font 1×/2× pixel and
searchability checks, and the actual graphics color assertions passed.
The Swift Testing output reports **40 App tests and one note test passing**.
Recognition ran **17 tests: 15 passed, two real PNG tests failed**. This is
successful execution of the named test groups, not complete native acceptance.

The two recognition failures remain genuine failures. The new Swift accurate
request exposes `TextRecognition.CRImageReaderError.e5rtError` with
`e5rt_e5_compiler_compile call failed` and code 11. Previous legacy automatic
and explicit-CPU accurate attempts are retained in the error chain. No fast
recognition result was substituted for the requested accurate result.
Native CLI, distribution packaging and launch were skipped by the existing
failed-test gate. No installer, tag or Release was published.

[Native evidence](https://github.com/airanluo-dot/Axiom/actions/runs/52811942708/artifacts/18266706847)
was downloaded and its SHA256 verified as
`757a4bda706a2b252afc0ac99eff82427d13e3c109e485e1a430f8e1b5f3b886`.
It includes the xUnit record, original recognition PNGs with full failure JSON,
PDF/PNG rendering evidence and color-profile measurements. The portable
artifact `18266492531` reports SHA256
`56b03e17f9fa34c5a734869537afff92d8cc1ec4bb1af89e25c4e722c8ca7d2f`.

### Build 37 candidate changes

The next snapshot adds measured monotonic timer elapsed time, persistent
reproducible action-event state, parameterized and conditional actions,
scope-aware function/domain analysis, exact rational holes and asymptotes,
and typed key-point/intersection reports in the native inspector and Agent API.
Exact roots near poles are verified at their rational values; numerical
projection failure cannot become a proof of no solutions. Original eager
arithmetic domain checks are shared by solve and limit analysis, and numerical
verification now propagates cancellation and exhausted budgets.

Natural-language dispatch retains the same document, variables, functions,
angles, decimal precision and explicit calculation bounds as ordinary requests.
Additional focused regression cases and real CLI/MCP checks cover these new
paths. They have passed static diff checks only at the time of this entry;
their Swift and native results must be recorded after the actual run.
The release target remains `v0.1.0-beta.1`, build 37. No acceptance scope was
removed and no release was created by increasing the build counter.

### Build 37 actual results and build 38 candidate

[Build 37](https://github.com/airanluo-dot/Axiom/actions/runs/52814788152)
compiled in **38.70 seconds** and ran **563 XCTest cases: 560 passed, three
failed**, with all **32 Swift Testing cases passing**. The new original-domain,
near-pole exact-root, captured-scope, event-state and timer cases executed.
The three failures were fixture mistakes: an optional `.none` resolved to nil
instead of `EquationSolution.Status.none`, and two numerical-root assertions
required exact binary64 equality with 1 rather than their solver's 1e-9 accuracy.
Build 38 uses the explicit enum and checks root count, that accuracy, the valid
original domain and the original residual. It changes no algorithm to round a
candidate into an expected answer. The failed run did not proceed to native.

The build 37 evidence artifact `18267941065` reports SHA256
`e88246c408ba7c104f3a457903a334d0a635bc329ecd72c2b0534fd4dcaf936d`.

Build 38 also adds bounded recovery through genuinely supported earlier
**accurate** Vision revisions after the existing requests fail, using the same
decoded image/orientation and recording actual revision, languages, quality
and all failures. Language support is checked per revision. Unsupported
explicit language hints are not replaced, and older revisions that cannot
reliably auto-detect languages are not silently forced to English. Native
language selection, original-image retry and diagnostic export make that
choice explicit. The two actual PNG fixtures retain their accuracy assertions.
The underlying model compiler failure has not yet been shown resolved.

The same candidate extends the offline bilingual grammar with explicit
variables, bounded integrals, limits, solve intervals, statistics, matrix
operations and units. `natural.interpret` and the native preview display the
actual structured request, sharing parameter resolution and document context
with execution. New recognition and grammar tests are source additions until
the actual build 38 run completes. Version remains `v0.1.0-beta.1` with build 38;
no Release or installer is published.

### Build 38 actual results

[Build 38](https://github.com/airanluo-dot/Axiom/actions/runs/52816173880),
commit `e672574878753a717c1de2a380f3d1937dcce8fa`, passed **569 portable
XCTest cases and 37 portable Swift Testing cases** plus the actual CLI/MCP
executable checks. Native compilation succeeded in **134.28 seconds** on
macOS 27.0.1 (26A434). The native xUnit artifact has **591 cases, no failures,
errors or skips**. Native Swift Testing reports **41 App cases and one note
case passing**, and **21 recognition cases with 19 passing and two failing**.

Both real PNG failures remain OS recognition failures. Supported accurate
revisions 1 and 2, including explicit CPU attempts, returned the preserved
`Foundation._GenericObjCError.nilError`; the modern revision 3 attempt still
records `CRImageReaderError.e5rtError("e5rt_e5_compiler_compile call failed",11)`.
The tests were not skipped, weakened or replaced with supplied text.

Both artifact archives were downloaded and independently hashed. Native
artifact `18267793933` has SHA256
`a88dd78cbc892546a728588f74489675e399ced17bbde13be442f592bb96a4ba`;
portable artifact `18268256539` has SHA256
`3c141c13494ad790c465df09b7bae4b3c8beef74c208cc47411f6ce153a26ee6`.

The next workflow will also collect real packaging, CLI and launch evidence
after an OS integration test fails. Such a run remains failed, its artifacts
remain explicitly unreleased, and the complete release acceptance gate is
unchanged. This separates missing build evidence from a known test failure;
it does not turn failed recognition into acceptance.

### Build 39 candidate and native-kernel reassessment

This snapshot connects typed planar geometry to the shared variable/function/fit
dependency graph, graph dragging/click actions, dynamic-range slider animation,
and real stroke-level handwriting layout. It adds a persisted camera model
and shared camera API; the native 3D camera gesture consumer remains pending.
The focused new tests have not run at the time this candidate is recorded.
Native integration and physical acceptance are still required.

The user's December 31 kernel directive retains this entire Beta goal and all
existing native UI/document/Agent work. The next internal work replaces mature
algorithm duplicates where verified native C/C++ libraries provide a better
implementation. SymEngine, GMP, MPFR, Boost.Math and existing Accelerate paths
are being checked with fixed-source builds and unchanged mathematical-domain
regressions. This build is the integration baseline before that replacement,
not a reduced release or a declaration of complete feature coverage.
