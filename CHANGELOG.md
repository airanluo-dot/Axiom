# Changelog

## Axiom 0.1.0 Beta 2

Mac Build 87, compared with [Mac Beta 1, Build 79](https://github.com/airanluo-dot/Axiom/releases/tag/v0.1.0-beta.1).

- Enter systems one equation per row. Detect unknowns using active workspace bindings, preserve manual order and keep advanced drafts separate for each operation.
- Improve compact-window layout for the formula editor, plots and inspector.
- Invalidate obsolete handwriting and math results. Refresh plots and intersections after content changes even when the document revision is unchanged.
- Preserve professional precision through learning-mode changes. Protect note edits, reordered rows, cancelled exports and no-overwrite writes.
- Account for the separate Windows tag namespace without changing Mac release ordering or replacing any previous downloads.

[Installation, verification and trial limitations](Docs/ReleaseNotes/v0.1.0-beta.2.md)

## Axiom 0.1.0 Beta 1

First public trial for Apple Silicon and macOS 27. The workspace keeps oversized
restored windows inside the visible display. Xcode intermediates no longer
claim automatic document opening. The packaged app declares its workspace
type and remains an alternate editor for ordinary JSON files.

The initial baseline includes
offline exact and numerical mathematics, structured formula editing, 2D and
3D graphing, geometric constructions, statistical plots, local document
management, printed and handwritten formula suggestions with correction, and
shared CLI and MCP interfaces. The app includes an editable graph example,
offline guides and source schemas. Complex determinants, inverses and row reduction keep
exact real fractions through elimination. Matrix inversion distinguishes
singularity, rounding limits and resource bounds. Centered planar transformations
retain coordinates even when the intermediate offset is outside binary64 range.
Area and perimeter calculations handle real ellipses in implicit quadratic form.
Named rotations preserve explicit ellipse semiaxes and glider directions,
including extreme scales where a quadratic coefficient can overflow.
Complex matrices support rank and bases for the row, column and null spaces.
Finite Student t intervals retain narrow probability masses by rounding once
after evaluating the full interval with FLINT/Arb.

See the [release notes](Docs/ReleaseNotes/v0.1.0-beta.1.md) for installation,
signature status, supported workflows and trial limitations.

## Internal development history

The following entries describe individual engineering builds and the evidence
available at the time. They were not separately published.

## Axiom 0.1.0 Beta 1 development (unreleased)

- Keep inserted radicals distinct from custom function names, including
  subscripts and Unicode primes. Preserve exact coordinates across graph edits.
- Support statistical graph expressions, saved display options, SVG export,
  exact bin membership and box-plot fences. Retain conics under extreme scales.
- Add searchable local guidance and editable examples. Keep directory results
  inside the selected workspace and support revealing a saved file in Finder.
- Inspect the actual mounted DMG and extracted ZIP before publication. A
  development build or automated check does not constitute a release.

## 0.1.0 Beta 1 development — Build 63 candidate (unreleased, verification pending)

- Preserve both parallel histories, including the existing native setup,
  scientific/matrix, collection-shape and centered-conic repairs.
- Use the general exact-rational projection for normal bounds/probabilities,
  retaining the original domain and collapsed-endpoint rules.
- Verify source observation and raster provenance when selecting a local
  handwriting formula candidate; retain explicit correction and original strokes.
- Keep the canonical version generator in both CI jobs and expose the FLINT
  installation identity receipt in the native log.
- No new local Swift, native, UI or physical acceptance is claimed. The executor
  disconnected during integration; source-specific CI must verify this candidate.
  All 358 original final acceptance states remain pending.

## 0.1.0 Beta 1 development — cloud integration (unreleased)

- Preserve the domain of exact inputs near trigonometric poles, integer arguments
  and logarithm bases. Evaluate roots and small hyperbolic tails with native libraries.
- Plot typed or corrected equations together. Inspect their intersections using
  the selected block in the native inspector, App Intent, CLI or MCP.
- Use MPFR enclosures to subtract normal probabilities before rounding. Preserve
  representable interval masses and reject collapsed exact endpoints.
- Keep original PencilKit observations when recognition returns no text. Offer a
  separately sourced local formula suggestion for stacked handwritten fractions
  and let the user inspect, select and correct it.
- Check the relocated CLI and MCP fraction candidates, source drawing, actual
  native calls and evaluation before and after a simulated manual correction.

## 0.1.0 Beta 1 development — Build 61 (unreleased)

- Preserve complete exact rational inputs through existing GMP/MPFR projections and supported whole-function rounding, including representable small components and domain boundaries. Actual new CLI/MCP references pass45/45 each and C ABI checks61/61.
- Retain original PencilKit evidence while adding separately sourced real local formula candidates from the same original strokes. Keep raw LaTeX, explicit correction, incomplete-output and source diagnostics. New native recognition results remain pending.
- Add a real native student XCUITest target for typing, plotting, intersections, native saving/reopening and read-only helper verification. Wire independent mathematical, recognition and UI diagnostics without treating a failed step as acceptance.
- Complete Linux verification passes977 XCTest+65 Swift Testing and24 executable reference suites. Both initial test compilation failures remain archived. Mac/UI/physical and all358 final requirement acceptances remain pending; no release has been published.

## 0.1.0 Beta 1 development — Build 60 (unreleased)

- Add bounded exact conic intersections using the existing native factors and FLINT Sturm-zero predicates; preserve arc membership, distinct points, exact incidence and unresolved-case diagnostics.
- Preserve subnormal normal tail probabilities and two-sided z probabilities before final rounding; use locked Arb erfcinv for enclosed normal quantiles and affine transforms.
- Repair the factor verification script's Git metadata access under the container's observed ownership mismatch, preserving the original failed CI record.
- Actual shared verification passes965 XCTest+58 Swift Testing and23 independent executable suites. New conic and normal fixed cases pass25/25 and50/50 per CLI/MCP respectively. Native Mac, UI, physical and complete358-requirement acceptance remain pending.

## 0.1.0 Beta 1 development — Build 59 (unreleased)

- Reuse verified FLINT rational factors in equation solving while preserving
  original-domain, exact interval, multiplicity and candidate validation rules.
- Retain all sibling branches in learning derivations; expose the actual factor
  identity without inventing backend-internal steps. Higher-degree unresolved
  branches remain incomplete.
- Preserve the original missing/incomplete Build58 outputs. Actual shared
  validation passes 35 targeted tests, CLI/MCP each 17/17 new references, and the
  complete 945 XCTest + 58 Swift Testing / 21-suite run. Native and physical
  acceptance remain pending, and all original 358 requirements are retained.

## Internal Build 58 — same unreleased Beta 1 target

- Integrated fixed FLINT 3.6.0 ordinary rational-polynomial factorization through
  the existing shared engine. Exact products, domain exclusions, variables and
  learning-step boundaries are retained. Actual CLI/MCP references pass 21/21;
  the installed native ABI passes 18 factors, 12 boundaries and 54 concurrent calls.
- Retained stable axes in nested list-controlled if/piecewise plots without
  evaluating unselected branches. Six new CLI/MCP plot references pass, alongside
  all original 32 list controls and seven shape cases.
- Passed 937 XCTest, 58 Swift Testing and all 20 independent executable suites
  on Linux. Fixed the stale continuation build metadata that its gate rejected;
  the original failure and subsequent source-specific reruns remain archived.
- Preserved the two different Build 57 native outcomes: hosted-runner dispatch
  failure before execution, then a focused retry's missing CoreFoundation SDK
  headers before tests. The host now explicitly selects the macOS SDK sysroot;
  Build 58 actual Mac validation and all final product acceptance remain pending.

## Internal Build 57 — same unreleased Beta 1 target

- Preserved near-unit complex logarithm components with compensated native
  arithmetic, retaining all original 140 reference values and tolerances.
  Existing GMP/MPFR now protects risky complex arithmetic, exact conic incidence
  and small matrix eigenpairs; probability densities retain their final scale.
- Passed 925 XCTest, 58 Swift Testing and all 18 independent executable suites
  in the shared Linux environment. Original failures and complete raw evidence
  are archived in `Docs/Evidence/Build57-ReferenceResults.json` and its ZIP.
- Added generated CLI/MCP bundle identities and an identified development host
  for unchanged native Swift Testing bundles, following the real Build 56
  PencilKit preference crash stacks. Actual Darwin execution remains pending.
- Preserved the completed Build 56 native failure and corrected its former
  running-status record. All 358 requirements remain pending final acceptance;
  no release, tag, physical acceptance or validated installer is claimed.

## Internal Build 56 — same unreleased Beta 1 target

- Recovered source-preserving circular arcs, corrected conditional list plot
  shapes and retained lazy unselected branches. Added typed student save/reopen
  and CLI/MCP graph/SVG roundtrip verification.
- Shared verification passed 909 XCTest, 58 Swift Testing and 14 independent
  executable suites. Actual Mac hyperbolic references passed C 98/98 and
  CLI/MCP 94/94, fixing the two original Darwin defects.
- Actual Mac CI still failed: three near-unit complex logarithms failed and
  PencilKit test/helper processes trapped. Printed formulas passed 12 protocol
  and 20 mathematical checks across six images; handwriting remained failed.
  Complete original CI archives and logs are retained in Build56-CIResults.json.

## Internal Build 55 — same unreleased Beta 1 target

- Added shared per-position lazy list Boolean/conditional evaluation, retaining
  eager ordinary arguments, whole-list reducers, scopes, caches and budgets.
- Passed59 focused tests,864 XCTest/58 Swift Testing and all existing references.
  32 fixed CLI/MCP cases each now pass; all25 previous failures remain archived.
- Added actual reference checks to portable/native/release workflows, preserved
  Build54 portable CI and updated obsolete current native-blocker descriptions.
  Fixed-shape graph limits, native/physical acceptance and original recognition
  failures remain explicit. No release or tag is created.

## Internal Build 54 — same unreleased Beta 1 target

- Repaired formula model-pack root/inventory alias handling using canonical path
  components while preserving original size/hash, inventory and symlink checks.
- Passed839 XCTest/58 Swift Testing and actual CLI/MCP protocol/reference checks.
  Added unchanged-fixture Darwin alias and real compiled-pack checks for Mac CI.
- Retained Build53 successful portable CI and both queued native job snapshots.
  Original recognition signal5/PencilKit failures and physical acceptance remain
  open; no installer, tag or release is published.

## Internal Build 53 — same unreleased Beta 1 target

- Added native C99 complex hyperbolic/inverse/reciprocal evaluation with branch,
  signed-zero and representable-range handling; preserved ordinary real domains.
- Verified833 XCTest/58 Swift Testing and real CLI/MCP74 complex references,
  alongside all existing independent regression suites. Kept original failed runs.
- Preserved Build52 actual native evidence: app distribution/relocation/launch,
  855 XCTest and66App+1Document Swift Testing passed; original Vision images passed.
  PencilKit fraction, recognition signal5 and packaged formula path still block acceptance.
- Added source-bound developer-reference provenance and native crash report retention.
  No release, tag, notarization or physical acceptance is claimed.

## Axiom 0.1.0 Beta 1 — UNRELEASED

Target tag: `v0.1.0-beta.1`; no release/tag is created until full acceptance.

- Introduced modular native mathematical, numerical, plotting, geometry,
  document and Agent source implementations from the initial repository README.
- Added a native macOS document workspace and shared CLI/MCP/App Intents adapters.
- Established one version source, numeric SemVer update selection, native build
  and distribution scripts, open schemas, requirement coverage and release gates.
- Added focused mathematical and interoperability test sources. Actual test and
  physical acceptance outcomes belong to the evidence records, not this draft.

- Integrated fixed native GMP/MPFR/SymEngine arithmetic and native SwiftMath
  formula display; retained Axiom domains, editor semantics and shared adapters.
- Connected persisted 3D camera gestures, typed graph actions and an explicit
  coordinate-variable definition control. Added durable continuation/evidence.
- Replaced high-precision convergence-by-agreement with propagated real interval
  bounds; preserved exact boundary/domain semantics and corrected all 40 recorded
  independent precision cases through CLI and MCP. Prevented an upstream
  SymEngine zero-exponent loop at the validated native adapter boundary.
- Added checksum-locked official native-library mirrors and actual source URL
  receipts; corrected read-only evidence collection in container-owned checkouts.
- Repaired symmetric eigensystem and least-squares scaling at extreme finite
  magnitudes while preserving previously valid diagonal cases, numerical rank
  and regression uncertainty. Added native DSYEV/QR paths and independent
  executable references; actual ARM64 references also passed, with deployment
  and physical acceptance tracked separately.
- Added actual relocated-bundle verification and CI coverage for mathematical
  reference fixture changes.
- Reused the existing bounded rational-factor algorithm in equation solving,
  retaining original-domain holes, exact interval membership and incomplete
  status for unresolved higher-degree remainders. Corrected quadratic algebraic
  root and denominator-hole interval decisions at adjacent floating endpoints.
- Corrected the actual SceneKit node-identity and Swift Testing compilation
  failures; native verification remains recorded separately from these edits.
- Connected learning derivations to the actual shared solve trace, including
  original-domain exclusions, rational factors and unresolved remainders. The
  native learning panel retains actual numerical solutions when a verified
  explanation is unavailable, without hiding other errors.
- Reused existing exact polynomial GCD reduction for repeated irrational roots;
  kept zero-set equivalence distinct from polynomial identity, exact interval
  checks and the original bounded factor search.
- Added native geometry parameter/name controls and conic/glider creation with
  fixed or linked expressions, explicit angle units and preserved edit drafts.
- Corrected the custom document type's App Intents input filter after actual
  Xcode metadata extraction rejected it; packaged verification remains pending.
- Preserved user-function identity throughout literal mathematical input, native
  formula display, structural edits and editable LaTeX/MathML interchange. Native
  presentation no longer turns a named user function into a standard radical.
- Reused GMP/MPFR for closed-form distribution moments with independent output
  ranges and standard deviation computed before variance narrowing. Added native
  high-precision inverse hyperbolic functions while retaining original domains.
- Queued accepted import batches during active work and routed namespaced XML-only
  MathML clipboard data through the existing strict importer.
- Preserved full executable references, test XML/logs, actual format exports and
  earlier native recognition/rendering fixtures in durable repository archives.
- Exposed whole-structure formula selections through AppKit accessibility help,
  named actions and announcements while preserving real atomic text ranges,
  Chinese composition and existing clipboard/undo semantics. Native and physical
  accessibility results remain separate from the new implementation.
- Added an isolated Swift/Core ML formula-model probe with fixed permitted model
  bytes, six original native images, runtime interface checks and raw prediction
  receipts. The isolated ARM64 probe completed all six original images; evidence
  is preserved separately from product and broad recognition acceptance.
- Locked the original 358 requirement identities/descriptions into a checked
  coverage baseline. Repository/release validation prevents silent removal or
  replacement and rejects accepted rows with recorded automated failures.
- Added the selected offline Core ML formula-image backend with shared native
  App/CLI/MCP/App Intents entry points, compiled installed resources, raw token
  provenance and explicit correction of incomplete or separated outputs.
- Accepted spaced LaTeX root indices and unambiguous braced two-column arrays
  for piecewise functions while preserving conditions and user-function scope.
- Corrected the pinned typesetter's actual root-index font size and vertical
  extent with reversible, source-verified local patches and native ink tests.
- Moved native resource lookup into Contents/Resources and registered the real
  built app for document-type verification. Actual signing, relocation and
  formula execution are verified by the native pipeline, not inferred from code.
- Preserved original eager argument domains over whole affine solution families,
  exposing conditional/guarded sets and a machine-readable output contract.
- Corrected tangent membership and normal scaling with the shared GMP/MPFR
  precision engine, including tiny normal components and negative power bases.
- Added exact rational roots and directed reciprocal hyperbolics to high-precision
  evaluation, retaining domain, user-function and resource semantics.
- Shared exact list moments and quantiles across evaluators/statistics; standard
  deviation no longer narrows through an unrepresentable intermediate variance.
- Made linear/affine unit conversions exact until final rounding and added table
  column headers to shared full-text search. Preserved all original scope rows
  and independent executable evidence for the corrected counterexamples.
- Added independent native fast text recovery after accurate Vision failures,
  preserving true recognition quality, original errors and character evidence.
- Connected formula handwriting from original native PKDrawing rasterization to
  the same offline Core ML image engine, with raw source/render/model provenance
  and shared UI, CLI/MCP and App Intent access. Added original-stroke native and
  relocated-bundle checks; their actual macOS results remain required.
- Reused GMP/MPFR for elementary intersection topology and final coordinates,
  preserving exact source coefficients, closed path domains and explicit
  overlap/representation errors; repaired the typed line shortcut and spatial
  final rounding instead of retaining the old leading-digit approximation.
- Preserved exact keys in stable sorting and exact-versus-binary64 comparisons;
  corrected cross-section world-axis bounds and actual section/revolution budgets.
- Preserved foreign LaTeX declarations and standard builtin notation, kept
  Markdown code literal, and repaired the observed existing multiline code-span
  regression without weakening its test. Complete workspace reads now reject
  unknown fields using their bundled schema before any file or inline API write
  can discard data. Existing optional-null and variable-dictionary semantics stay.
- Added independent executable geometry/ordering and imported-scope references,
  plus focused native recognition diagnostics. Original failures and every
  requirement remain in durable evidence; code checkpoints are not releases.
- Native/physical acceptance and the remaining full-scope requirements still
  block this unreleased target; see the current development record.

This is a development record. Full requirement coverage and Mac acceptance remain
mandatory for this same first Beta. Later Beta notes compare with the previous
Beta, and Stable notes with the previous Stable.
