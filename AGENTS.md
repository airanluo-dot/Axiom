# Axiom contributor and Agent contract

Work in this repository. Its existing `main` history is the only project base.
[Axiom 0.1.0 Beta 1](https://github.com/airanluo-dot/Axiom/releases/tag/v0.1.0-beta.1)
was published from `8b0f7b661115c3edeaa414a35258e39d5206b66d` as Build 79.
Treat that tag and its four assets as immutable. See the
[publication record](Docs/Evidence/Release-0.1.0-beta.1/README.md).
Keep the product goals in `Docs/ProductRequirements.md` and the reference ledger
intact. The owner updated the [first Beta publication policy](Docs/ContinuationAuthority-2026-12-31.md)
on 2026-12-31. This supersedes the older full-sign-off instructions in the
Build 75 history. The 358 reference items and physical Mac testing are
advisory for this trial. Keep all product goals, observed failures and checks
of the actual release files intact.

## Architecture

- `AxiomMath`: parser, source diagnostics, exact arithmetic, complex values, symbolic calculus.
- `AxiomNumerics`: linear algebra, distributions, statistics, regression and simulation.
- `AxiomPlot`: 2D sampling and 3D meshes; the UI and machine API share these algorithms.
- `AxiomGeometry`: construction dependency graph, constraints and measurements.
- `AxiomDocument`: open JSON documents, revisions, CSV/TSV, common file semantics.
- `AxiomRecognition`: asynchronous offline OS text/stroke recognition and explicit Core ML formula-image proposals.
- `AxiomResources`: shared installed-resource lookup for document and version modules.
- `AxiomAutomation`: shared operation dispatcher, workspace evaluation and format adapters.
- `AxiomApp`: macOS 27 SwiftUI/AppKit; use system controls and Liquid Glass.
- `axiom` and `axiom-mcp`: adapters over the same dispatcher, never separate solvers.

Run `python3 script/build_native_math.py --check` before the first Swift build;
it verifies locked sources and builds GMP, MPFR and SymEngine. Run
`python3 script/verify_swiftmath.py` for vendored formula sources/resources.
Use `swift test --parallel` for shared Linux correctness. On macOS use
`python3 script/native_swift_test.py --parallel`, which runs the unchanged Swift
tests through a real identified development host required by PencilKit; see
`Docs/NativeTestHost.md`. Use `python3 script/test_native_math.py`
for independent native ABI reference checks. Use `./script/build_and_run.sh` on an Apple
Silicon Mac with Xcode 27 to build an actual app bundle and launch it. The Codex
Run action points at that script. `./script/make_distribution.sh` builds real
DMG/ZIP artifacts and their checksums. A Linux/source check is not a Mac build or
physical acceptance result. CI launch proves only that a process launches.
Native recognition and document-type tests need the actual compiled formula pack
and built app. Follow `Docs/FormulaImageRecognition.md` for preparation and the
four test-only `AXIOM_*` environment variables. They do not configure product
model discovery. Preserve the Vision/PencilKit failure records when adding the
separate formula mode; never substitute expected fixture formulas into inference.
Use `python3 script/test_precision_reference.py` and
`python3 script/test_linear_algebra_reference.py` for the fixed independent
mathematical cases through the actual CLI and MCP. After building both helpers,
`python3 script/test_complex_hyperbolic_reference.py` also verifies the actual
platform C99 bridge and fixed complex cases through both machine interfaces. After native packaging, run
`python3 script/test_native_bundle.py dist/Axiom.app` to verify relocated helpers
and bundled library paths. Preserve its actual result; portable assertion checks
are not a replacement for executing the relocated app on macOS.
`script/test_formula_recognition_bundle.py dist/Axiom.app` separately checks the
real relocated formula engine through packaged CLI/MCP. Core ML runs inside the
calling process, using installed resources; no Python/process/network runtime.

## Native and offline requirements

Swift, SwiftUI, AppKit, Core Graphics, Metal, Accelerate, Vision and other Apple
frameworks are allowed. Compatible licensed native C/C++ math libraries are
allowed after recording source/license/version. No Electron, Tauri, WebView,
WKWebView, cross-platform UI, remote math API or account dependency. Optional
localhost language models explain verified computation only. No proprietary
Desmos code, assets, reverse engineering or copied branding.

## Correctness and evidence

Respect domains when simplifying or solving; distinguish identity, no solution,
finite solutions and undetermined. Numerical sampling cannot establish global
completeness or prove a limit. Report convergence, intervals, precision and
residuals. Tests should target real mathematical and integration risks.
Never replace an unsupported operation with fabricated output. Record remaining
scope in `Docs/Coverage.json`; `implemented`, `tested`, and `accepted` are separate.
Do not mark a row accepted without a reproducible evidence link.
`Docs/CoverageBaseline.json` fixes the original Build 39 identities/descriptions;
repository checks preserve all 358 reference entries while allowing additional
requirements. Run `python3 script/test_coverage_gate.py` after changing coverage
validation. Its rejected copies are test inputs, never product acceptance.

## Versions and publishing

Edit only `Sources/AxiomVersion/Resources/Version.json` for version metadata.
Run `python3 script/version.py` to generate Xcode and bundle fields.
`MARKETING_VERSION`/`CFBundleShortVersionString` contain numeric `0.1.0`.
`CURRENT_PROJECT_VERSION`/`CFBundleVersion` contain a monotonically increasing
legal numeric build. Beta metadata stays separate. Compare SemVer numerically;
Stable follows all Betas for the same core version. Never overwrite a published
tag or release, and never downgrade. Beta accepts later Betas and Stable; Stable
defaults to Stable only. Release notes compare a Beta to the preceding Beta and
a Stable to the preceding Stable. Use an initial baseline for the first release.

For `v0.1.0-beta.1`, trial readiness was assessed through actual use and relevant tests.
The 358 feature records are advisory. Per-feature sign-off and a physical Mac
run are optional for this release. Keep all results and limitations truthful.
Run `python3 script/release_gate.py --policy` to identify the applicable policy.
Publish from main using the verified ARM64 DMG, ZIP, checksums and manifest,
with accurate notes. Verify the public downloads and immutable tag. Never
claim unmeasured Developer ID, notarization, accessibility or device results.

## Agent operation

Use `axiom capabilities` or MCP `tools/list` for machine descriptions.
`axiom request '{"operation":"evaluate","arguments":{"expression":"1/3+1/6"}}'`
returns structured JSON from the shared evaluator. Files are ordinary UTF-8
`.axiom` JSON; see `Schema/workspace.schema.json`. Revision preconditions prevent
silent overwrites of outside edits. Preserve unknown future schema files and
report a version incompatibility instead of rewriting them.

`schema` exposes the complete formats through the same offline dispatcher. After
editing a canonical file in `Schema/`, run `python3 script/sync_schemas.py` and
include its generated `Sources/AxiomDocument/Resources/` mirror. Repository
verification checks equality so installed CLI/MCP and source docs cannot drift.

Routine technical decisions and parallel agent work are authorized. Coordinate
file ownership; keep a single coherent build. Preserve all user work. Do not
send messages or post comments on behalf of the user without authorization.

Read `Docs/DevelopmentProgress.md` when resuming. Update it and the affected
coverage evidence after each verified module; preserve failures and missing
acceptance. Record source and CI identifiers, and commit checkpoints to this
same project. A checkpoint is not a release. Coordinate a single Swift build
when agents share limited memory or temporary disk space.

