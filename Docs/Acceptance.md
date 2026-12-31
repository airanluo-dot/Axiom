# Axiom verification and Beta 1 trial results

[Build 79 was published as a prerelease](Evidence/Release-0.1.0-beta.1/README.md).
The release job passed the first-trial policy and its public download checks.
The original feature ledger and manual testing remain independent.

The owner revised the publication criteria on 2026-12-31. For
`v0.1.0-beta.1` only, assess whether the product is useful to try from
actual results, risks and the known limitations. The 358 entries in
`Coverage.json` remain a development reference. The release does not
require every item to pass or a physical Mac sign-off. Keep open issues
visible and never translate a prerelease into an acceptance result.

The release workflow verifies the source, real native installers, offline
packaged helpers, the typed student document round trip, immutable version
history and the notes. It then checks anonymous downloads. See
[ReleaseValidation.md](ReleaseValidation.md) for the exact publication checks.

## Automated evidence

On Linux run `swift test --parallel`; on the authorized Apple Silicon Mac run
`python3 script/native_swift_test.py --parallel` with the real formula fixtures
and app described in `FormulaImageRecognition.md`. The native wrapper retains
all original tests and verifies its identified development host was used. Then
run `python3 script/run_reference_checks.py`, which exercises every independent
CLI/MCP reference suite and retains all outcomes even when one fails. Record the
actual toolchain, source fingerprint (`python3 script/release_gate.py
--fingerprint`), test results and workflow URL. Run Xcode's real macOS app target
and `script/make_distribution.sh`. Artifact manifests must describe actual
signature/notarization state. A successful CI launch is not physical UI testing.

Mathematical checks include exact arithmetic, domain-preserving transformations,
repeated/extraneous/no/infinite solutions, non-roots near zero, singular
integrals, discontinuous limits, pole-safe plotting, complex eigenpairs,
residuals, regression, distributions, constraints and high-precision fixtures.
Transport checks execute the actual CLI and MCP binaries and exercise file
revisions; they do not merely call the same method twice in a unit test.

## Recommended physical Mac checks

Use an Apple Silicon Mac running macOS 27. Record model, RAM, OS, Xcode, display
scale/refresh, build number, source fingerprint, date, exact actions and evidence.
Use examples and synthetic data; no private classroom files are needed.

1. Launch from a clean user profile and Finder; open/save/close/reopen multiple
   documents; autosave and undo/redo across formula/table/geometry/slider edits.
2. Move the app away from its build folder; run bundled CLI/MCP and verify version
   resources. Confirm App Intents are discoverable and executable in Shortcuts.
3. Edit the same document from CLI while native UI has unsaved edits. Verify a
   conflict choice, no silent data loss, and coordinated saves.
4. Type and navigate nested fractions, radicals, scripts, matrices and cases with
   keyboard/Chinese IME. Select, replace, delete, paste LaTeX/Unicode; verify exact
   expression roundtrip and correct focus/selection after undo.
5. Check plot discontinuities, strict/non-strict inequality fill, tracing,
   trackpad pan/pinch, 3D orbit/zoom, movable geometry, slider/timer changes and
   crossings. Track errors and work cancellation under rapid edits.
6. Disable external network and keep optional local AI off. Exercise every core
   feature. Local model explanations must refer to verified results and remain
   optional. No output from a language model is a proof or numeric oracle.
7. Validate recognition against a labeled set of printed and handwritten
   fractions/matrices/cases with measured expression accuracy and correction
   workflow. Generic Vision text OCR alone does not satisfy general 2D math OCR.
8. Full keyboard use, VoiceOver reading order/labels, audio trace, reduced motion,
   reduced transparency, high contrast, Retina, light/dark, multiple windows.
9. Export/import all declared editable formats; verify any loss explicitly.
   Inspect PDF/PNG/SVG visually and confirm rendered exports are not advertised
   as editable mathematical documents.
10. Measure representative load (1000 expressions, 100k data points, 3D mesh),
    p50/p95 responsiveness, peak memory, cancellation latency and frame pacing.
    Record actual workloads and results; do not claim a frame rate from CPU-only
    sampling or CI timing.

## Full acceptance records for releases using the full policy

These records document complete feature and device acceptance. They are
optional for the first public trial. Developer ID and notarization status
always come from the inspected app. Identify ad-hoc builds explicitly.

A partial test run remains useful historical evidence. For the final decision each
accepted row also needs an object in its existing `evidence` array with
`acceptance` set to `passed`, the integer `build`, current `sourceFingerprint`,
a nonempty `scope` describing the observed work, and a local `record` path with
its file's lowercase SHA-256 in `sha256`. Several requirements may reference
the same report when its contents actually establish each claim. Keep the
original rows and diagnostics.

The final `Docs/AcceptanceEvidence.json` is created only from completed checks.
Use the canonical tag in `target`, integer `build` and the same `sourceFingerprint`.
Each of `nativeBuild`, `mathematicalTests`, `interfaces`, `physicalMac`,
`accessibility`, `performance`, `shortcutsDiscovery` and `offline` needs
`status` equal to `passed` and a nonempty `evidence` array of objects carrying
`record` and `sha256`. Use repository-relative regular files, for example
a nonprivate report in Docs/Evidence. The physicalMac section also includes an
`environment` object giving the real `model`, `architecture` (arm64), `macOS`
version and boolean `physicalHardware`. The report itself must include the
observations, hardware and actions described above. VirtualMac runs and automated
checks cannot establish human acceptance. File and metadata validation does
not assess the truth or adequacy of a report. Review the underlying records.

Use `python3 script/release_gate.py --fingerprint` after freezing release inputs.
The computation includes the installed guides, example sources and schemas.
Ordinary reports and acceptance records are outside the input digest so they
can reference a tested tree. Installer checks are described in
[ReleaseValidation.md](ReleaseValidation.md).
