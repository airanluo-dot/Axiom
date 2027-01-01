# Architecture and shared semantics

The app, command line, MCP server and App Intents call the same computation and
document components. Native controls do not contain alternative mathematical
algorithms.

| Component | Responsibility |
|---|---|
| AxiomMath | Parser and source spans; exact rationals and complex values; elementary high precision; symbolic and numerical calculus |
| AxiomNumerics | Float64 linear algebra, distributions, inference, regression and reproducible simulation; exact closed-form moments through AxiomMath |
| AxiomPlot | Adaptive 2D curves, implicit contours/regions, 3D meshes and sections with cancellation |
| AxiomGeometry | Construction graph, transformations, intersections, constraints and measurements |
| AxiomDocument | Portable workspace data, validation, revisions, coordinated file saves and history |
| AxiomRecognition | Open stroke data, native Vision/PencilKit adapters and explicit offline Core ML image-to-LaTeX proposals |
| AxiomAutomation | Typed requests, tool descriptions, workspace dependencies, sessions and format adapters |
| AxiomVersion | The single release source and numerical SemVer/channel selection |
| AxiomResources | Correct installed App/CLI/MCP resource roots, with SwiftPM fallback only for development products |
| AxiomApp | SwiftUI document windows, AppKit editing, native graphics, accessibility and optional local explanations |
| Windows/Desktop | C++/WinRT and WinUI 3. DirectWrite typesets Swift syntax trees. Direct2D projects retained curves and meshes. |
| Windows/Vision | Windows Imaging Component decodes images. Direct2D rasterizes original ink. ONNX Runtime performs offline image-to-LaTeX inference. |

## Native Windows client

The [Windows client](../Windows/Docs/Progress.md) starts one private x64 `bin/axiom.exe studio` process per window.
An explicit handle list confines its input and output streams. A worker dispatches ordered UTF-8 JSON requests and hands
responses to the window's DispatcherQueue. Swift owns the WorkspaceSessionRegistry, including undo, animation, revisions
and file conflicts. Only typed edit commands and presentation data cross this boundary. Opening a file does not start a timer.
AxiomDocument stores the editable workspace. Display coordinates, bitmap pixels and triangles are never substituted for source.

The same recognition entry points serve the native desktop, CLI and MCP. The Windows bridge resolves a bundled DLL beside
the program. It loads verified model bytes locally, with new decoder state per input. A reviewed result can be stored in
the existing DocumentAsset field with its unchanged model observation and corrected text. The portable stroke format
preserves the original timestamped points and pressure. Windows handwriting does not claim a PencilKit transcription.

## Evaluation

The workspace reserves all user function signatures before parsing their bodies.
Scalar definitions resolve dependencies independent of their visual order; cycles
and ambiguous aliases produce diagnostics. Typed exact constants remain in the
engine. A plot only injects its changing coordinates, so a large exact constant
is not silently replaced by its rounded display value.

Functions have lexical global bindings plus their own parameters. Explicit
`with` scopes temporarily override that environment. A function's caller
parameters do not become global variables for other functions.

Ordinary numerical algorithms use binary64 and return convergence/residual
information appropriate to the operation. Exact rationals preserve integer
arithmetic through immutable GMP values behind a C ABI. MPFR supplies the real
elementary functions used by the existing decimal evaluator; SymEngine supplies
exact rational polynomial powers, and FLINT supplies ordinary rational-polynomial
factorization through a typed C ABI. The factor bridge multiplies the complete
content and factors back exactly before accepting a result. Equation solving
reuses these factors with the original exact interval and domain checks and
existing linear/quadratic methods; unresolved higher-degree factors still make
the whole answer incomplete. Learning output records the verified factor identity
without inventing the backend's internal derivation. These libraries are actually linked and their
running versions are available in `capabilities.nativeMath`. They do not replace
the parser, lexical function scopes, domain restrictions or extraneous-root checks.
The exact conic path reuses those rational factors and an existing FLINT Sturm
count for excluding irreducible factors with no real roots. It constructs only
resolved linear/quadratic roots and checks both original equations exactly;
unisolated higher-degree real roots are not reported as a complete point set.
Normal quantiles use the integrated Arb `erfcinv` call with interval location
and scale transformation before final binary64 projection. Subnormal normal
tails use MPFR `erfc` without discarding a nonzero tail before scaling.
High precision resolves original source definitions using outward-rounded real
intervals. GMP preserves rational bounds; MPFR supplies directed elementary
function bounds. Working precision increases until both endpoints round to the
same requested decimal result and every executed comparison/domain decision is
resolved. Agreement between two approximate calculations is insufficient. Exact
rational and supported elementary/\(\pi\) provenance preserve known boundaries;
unresolved enclosures at the work limit produce `non_convergence`, not a guessed
branch, zero or domain error. This controls rounding for the represented input;
it does not add information to measured or previously rounded input data.

Explicit complex hyperbolic calls use the platform C99 math runtime through a
small C ABI, with a bounded adapter for reciprocals and principal branch cuts.
Ordinary real inputs and the MPFR real contract keep their existing paths.
These binary64 complex operations do not claim arbitrary complex precision.
Actual native symbols and CLI/MCP references are recorded in `ComplexHyperbolic.md`;
no downloaded or external-process runtime is added.

AxiomNumerics depends on AxiomMath for exact closed-form distribution moments.
GMP retains the supplied binary64 parameters and intermediate rational values;
MPFR narrows each final moment independently. Standard deviation is computed
from the original exact variance, so an unrepresentable Double variance does
not discard a representable deviation. The existing weighted-data, CDF and
quantile paths remain separate; see `DistributionMomentsAndInverseHyperbolic.md`.

Native sources, versions, hashes and license choices are locked in
`ThirdParty/native-math.lock.json`; build and installed-library receipts record
actual toolchains, ABI checks and relocations. GMP/MPFR/FLINT shared libraries and
their corresponding sources accompany the app. Python is a development/reference
tool only. App/CLI/MCP calculations do not launch it or any other process.

AxiomGeometry also uses AxiomMath directly for exact elementary intersection
predicates. Typed inputs enter the shared point/line/segment/ray/circle path
before numerical rendering conversion. GMP determines topology and closed-path
membership; existing MPFR projection narrows only final irrational or numerical
coordinates. Direct numerical geometry calls use their actual binary64 input
values. General conics retain their existing separate numerical backend; arcs
are not silently replaced by their supporting circles. See
`ElementaryGeometryIntersections.md` for the boundaries and actual evidence.

List ordering and mixed exact/real scalar comparisons preserve exact rationals
and the actual stored binary64 values, sharing the existing bounded conversion.
Spatial final projection uses the same certified rational rounding instead of
a leading-decimal approximation. See `ScientificComparisonAndScope.md`.

## Native documents and Agent sessions

The macOS 27 document model delegates OS file presentation/autosave to SwiftUI's
native document APIs. User edits register UndoManager operations. Continuous
slider/action changes form a single undoable session while still marking document
changes for autosave.

Agent sessions are process-local and use DocumentHistory with the same workspace
model. Timers use the same simultaneous action evaluator. CLI `serve` and MCP
enable these sessions; one-shot CLI invocations do not advertise persistent state.
Sessions remain unsaved until an explicit session.save.

Complete workspace reads use one codec for files, imports and inline Agent
arguments. After existing Codable/type/version/value validation, the codec
rejects unknown original fields using an immutable field shape compiled from
the bundled canonical schema. Known optional nulls and the open variable
dictionary retain their semantics; this is not a second general schema engine.
Foreign LaTeX preserves declarations and standard builtin identity through the
existing parser. Markdown imports and math notes share source-ordered literal
code regions. See `ForeignDocumentImport.md` for original failure and rerun
evidence and the limits of these format adapters.

## Native rendering and recognition

2D drawing uses Canvas/Core Graphics and shared sampled geometry. The 3D scene
uses native SceneKit with its Metal renderer. The source contains no embedded
browser or cross-platform UI framework. Camera coordinates are normalized for
rendering without rewriting the mathematical document.

Formula display and note attachments call the fixed native SwiftMath/Core Text
typesetter. Its font sources and licenses are vendored, verified, and included
with the native resources. Axiom retains its structural editor and shared AST;
the typesetter performs no mathematical evaluation.

Formula presentation carries the engine's custom-function identities separately
from its set of known names. A user-defined `sqrt` displays as a named call;
literal roots retain the standard operation. Native presentation can show an
explicit builtin as a radical while interchange preserves its exact binding and
alias. This choice applies to one call at a time, so nested user calls keep their
meaning. See `FormulaFunctionSemantics.md`.

Recognition is asynchronous, cancellable and offline through Apple frameworks.
The explicit formula-image path loads the fixed compiled Core ML resources,
serializes predictions on one actor and creates fresh decoder state per image.
It returns raw LaTeX/tokens, stop status and model provenance, without evaluating
them. Incomplete and explicitly separated multi-region outputs stay in the
review inspector instead of automatically entering the calculation draft.
The explicit formula-drawing path reuses the original PencilKit stroke factory,
renders that actual drawing into a bounded white sRGB image using native
`PKDrawing.draw`, and calls the same formula-image backend. Original strokes,
native archive identity, render bounds and pixel/PNG hashes remain in the result
provenance. It does not substitute text for the separate PencilKit recognizer.
The UI exposes the same formula/text choice for images and drawings; CLI/MCP
retain the explicit mode and App Intents use the same native service.
Vision text recognition can attempt a separately labeled fast request after the
accurate recovery attempts fail. That request supplies both its actual text and
approximate character evidence; the preceding accurate failures remain visible.
Native success and physical acceptance are recorded separately from this source
architecture. Corrected formulas enter the same parser and evaluation path.
See `FormulaImageRecognition.md` and `RecognitionVerification.md`.
Optional localhost language models receive computed results for explanation; they
cannot provide substitute numeric answers to the math API. External redirects
from the local explanation endpoint are rejected.

## Build and verification

Swift Package Manager builds the decoupled libraries and command-line adapters.
The Xcode project builds the real Apple Silicon app and App Intents metadata.
CI checks the portable engine separately from the macOS 27 SDK and actual app
bundle. A portable executable named Axiom is not accepted as a Mac app.

The 358-row reference ledger tracks implementation, automated results and full
acceptance independently. The first public trial permits publication before
individual feature sign-off and physical Mac testing. Its release workflow
verifies the actual ARM64 application and installation archives, packaged
helper results, version, checksums, signature disclosures and public downloads.
See [ReleaseValidation.md](ReleaseValidation.md) for the applicable policy.

## Structural accessibility and recognition evidence

Composite formula selection is independent of each atomic NSTextView text range.
AppKit help, custom actions and announcements expose the selected node without
replacing its real AX value/range; actions reuse the existing structural edit,
clipboard and undo paths. See `FormulaAccessibility.md` for native test and
physical acceptance boundaries.

The original PP-FormulaNet developer probe remains outside product targets and
retains its actual Build48 output archive. Build49 separately integrates the
selected model in AxiomRecognition; build-time Python only acquires/verifies and
packages assets. Installed inference uses native Core ML in the requesting process.
The normal build compiles models once, copies verified resources, and records
the complete source/compiled inventory. Neither the probe nor product integration
silently replaces failed Vision/PencilKit results or full acceptance evidence.

All installed SwiftPM resources live in `Contents/Resources`. AxiomResources and
the controlled SwiftMath resource adapter resolve that path for app and helper
processes. Packaged processes never fall back to absolute development checkout
paths. No resource symlinks are placed at the app root or in Helpers; the actual
relocated executables exercise version, schema, native math and formula resources.

## Evaluation lifetime and optional local explanations

Each window owns a single SwiftUI task keyed by its document inputs and
explicit refresh token. It publishes a computed snapshot only when its
original input is still current. A file editor that preserved the revision
but changed a variable must not leave the old result available for a new
explanation.

After opt-in and a separate button click the app sends the chosen source and
verified result with its engine notes. The request follows the local
[LM Studio compatible API](https://lmstudio.ai/docs/developer/openai-compat).
An empty model field requests the local models list before sending the
completion. The conventional localhost name is pinned to IPv4 loopback.
Use an explicit IPv6 literal for an IPv6-only listener. Credentials and URL
query components are not part of this interface. A
[URLSession redirect delegate](https://developer.apple.com/documentation/foundation/urlsessiontaskdelegate)
declines every redirect. The native client checks the actual response
address, bounds received data at 1 MiB and displays suggestion text separately
from transport errors. An explanation never enters the evaluation engine,
undo history or workspace encoding. The local service is a separately
configured application whose own behavior is outside Axiom.
